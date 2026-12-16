# frozen_string_literal: true

# The OIDC client for one screen of GM2 against the Keycloak realm (spec §6), on the standard
# openid_connect gem: authorization URL, code exchange with PKCE, refresh, and ID token checks are
# the library's. What is left here is what OIDC libraries do not cover: RP-Initiated Logout's URL,
# Back-Channel Logout token checks, and sorting errors into "the login is over" vs "Keycloak is down".
#
# Browsers reach Keycloak at KC_PUBLIC_URL (that is also the issuer in every token); this server
# reaches it at KC_INTERNAL_URL. The endpoints this server calls itself (discovery, token, jwks) are
# rewritten to the internal URL. A real deployment where both are the same URL needs no rewriting.
#
# One instance per screen is shared by all Puma threads: its only state (discovery document, keys)
# is behind a mutex, and each token request uses a fresh library client.
class OidcClient
  # Keycloak said no: the login is over. End the session.
  class Refused < StandardError; end
  # Keycloak could not be reached or answered something unexpected. Keep the session.
  class Unavailable < StandardError; end
  # A token that does not verify.
  class InvalidToken < StandardError; end

  BACKCHANNEL_LOGOUT_EVENT = 'http://schemas.openid.net/event/backchannel-logout'
  JWKS_REFETCH_INTERVAL = 60.seconds
  # Keycloak signs with RS256; refusing anything else rules out algorithm confusion ("none", HS256).
  ALGORITHMS = [:RS256].freeze
  # A logout token is acted on only this long after Keycloak issued it, and its jti only once.
  LOGOUT_TOKEN_MAX_AGE = 2.minutes
  CLOCK_SKEW = 30.seconds

  NETWORK_ERRORS = [Faraday::Error, SystemCallError, SocketError, Timeout::Error, IOError,
                    OpenSSL::SSL::SSLError].freeze

  CLIENTS_LOCK = Mutex.new

  def self.for(key)
    CLIENTS_LOCK.synchronize do
      @clients ||= {}
      @clients[key] ||= new(key)
    end
  end

  attr_reader :key, :client_id, :issuer, :home

  def initialize(key)
    cfg = Rails.configuration.x.oidc
    screen = cfg[:screens].fetch(key)
    @key = key
    @client_id = screen[:client_id]
    @client_secret = screen[:client_secret]
    @home = screen[:home]
    @public_base = cfg[:public_url].chomp('/')
    @internal_base = cfg[:internal_url].chomp('/')
    @app_url = cfg[:app_url].chomp('/')
    @issuer = "#{@public_base}/realms/#{cfg[:realm]}"
    @lock = Mutex.new           # jwks
    @discovery_lock = Mutex.new
  end

  def redirect_uri
    "#{@app_url}/auth/#{key}/callback"
  end

  def post_logout_redirect_uri
    "#{@app_url}/auth/#{key}/logged_out"
  end

  def authorization_url(state:, nonce:, code_challenge:)
    library_client.authorization_uri(scope: [:openid], state: state, nonce: nonce,
                                     code_challenge: code_challenge, code_challenge_method: 'S256')
  end

  # RP-Initiated Logout 1.0 (AUTH-7); not part of the library.
  def end_session_url(id_token_hint:)
    query = { id_token_hint: id_token_hint, post_logout_redirect_uri: post_logout_redirect_uri, client_id: client_id }
    "#{discovery.fetch('end_session_endpoint')}?#{query.to_query}"
  end

  def exchange_code(code:, code_verifier:)
    request_tokens do |c|
      c.authorization_code = code
      c.access_token!(code_verifier: code_verifier)
    end
  end

  def refresh(refresh_token)
    request_tokens do |c|
      c.refresh_token = refresh_token
      c.access_token!
    end
  end

  # ID token: signature (RS256, Keycloak's keys), iss, aud, exp, and the nonce of this login.
  def verify_id_token(token, nonce:)
    raise InvalidToken, 'no ID token in the token response' if token.blank?

    claims = decode(token)
    OpenIDConnect::ResponseObject::IdToken.new(claims.symbolize_keys)
                                          .verify!(issuer: issuer, client_id: client_id, nonce: nonce)
    claims
  rescue OpenIDConnect::ResponseObject::IdToken::InvalidToken, OpenIDConnect::ValidationFailed,
         AttrRequired::AttrMissing => e
    raise InvalidToken, e.message
  end

  # Back-Channel Logout 1.0 §2.6: signature, iss, aud, a recent iat, the logout event, sid or sub,
  # a jti, no nonce. Replays (the same jti again) are refused by LogoutToken.use!, which the
  # controller calls with these claims.
  def verify_logout_token(token)
    claims = decode(token)
    raise InvalidToken, 'issuer does not match' unless claims['iss'] == issuer
    raise InvalidToken, 'audience does not match' unless Array(claims['aud']).include?(client_id)
    raise InvalidToken, 'not a logout token' unless claims['events'].is_a?(Hash) && claims['events'].key?(BACKCHANNEL_LOGOUT_EVENT)
    raise InvalidToken, 'logout token must not have a nonce' if claims.key?('nonce')
    raise InvalidToken, 'logout token names neither sid nor sub' if claims['sid'].blank? && claims['sub'].blank?
    raise InvalidToken, 'logout token has no jti' if claims['jti'].blank?

    iat = Time.zone.at(claims['iat'].to_i)
    raise InvalidToken, 'logout token has no iat' if claims['iat'].blank?
    raise InvalidToken, 'logout token is too old' if iat < (LOGOUT_TOKEN_MAX_AGE + CLOCK_SKEW).ago
    raise InvalidToken, 'logout token is from the future' if iat > CLOCK_SKEW.from_now
    raise InvalidToken, 'logout token has expired' if claims['exp'].present? && Time.zone.at(claims['exp'].to_i) < CLOCK_SKEW.ago

    claims
  end

  # When a jti seen once may be forgotten: after that, verify_logout_token refuses the token as too old.
  def logout_token_remember_until(claims)
    Time.zone.at(claims['iat'].to_i) + LOGOUT_TOKEN_MAX_AGE + (CLOCK_SKEW * 2)
  end

  private

  # A fresh library client per request: it carries the grant (code or refresh token) as state.
  def library_client
    d = discovery
    OpenIDConnect::Client.new(
      identifier: client_id, secret: @client_secret, redirect_uri: redirect_uri,
      authorization_endpoint: d.fetch('authorization_endpoint'),
      token_endpoint: internal(d.fetch('token_endpoint'))
    )
  end

  def request_tokens
    token = yield library_client
    { 'access_token' => token.access_token, 'refresh_token' => token.refresh_token,
      'id_token' => token.id_token, 'expires_in' => token.expires_in }
  rescue Rack::OAuth2::Client::Error => e
    # invalid_grant: the refresh token or code is no longer good (disabled user, logout, expiry).
    raise Refused, e.message if e.status == 400 && e.response.is_a?(Hash) && e.response[:error].to_s == 'invalid_grant'

    raise Unavailable, "token endpoint answered #{e.status} #{e.message}"
  rescue *NETWORK_ERRORS => e
    raise Unavailable, e.message
  end

  # Verifies the signature with Keycloak's keys, RS256 only. A key id we do not know yet means
  # Keycloak rotated its keys: fetch them again, but not more than once a minute.
  def decode(token)
    JSON::JWT.decode(token, jwks, ALGORITHMS).to_h.stringify_keys
  rescue JSON::JWK::Set::KidNotFound
    raise InvalidToken, 'unknown signing key' unless refetch_jwks

    retry
  rescue JSON::JWT::Exception => e
    raise InvalidToken, e.message
  end

  def jwks
    @lock.synchronize do
      @jwks ||= fetch_jwks
    end
  end

  def refetch_jwks
    @lock.synchronize do
      return false if @jwks_fetched_at && @jwks_fetched_at > JWKS_REFETCH_INTERVAL.ago

      @jwks = fetch_jwks
      true
    end
  end

  def fetch_jwks
    set = JSON::JWK::Set.new(get_json(internal(discovery.fetch('jwks_uri'))))
    @jwks_fetched_at = Time.current
    set
  end

  def discovery
    @discovery || @discovery_lock.synchronize do
      @discovery ||= begin
        doc = get_json("#{internal(issuer)}/.well-known/openid-configuration")
        raise Unavailable, "discovery issuer #{doc['issuer']} is not #{issuer}" unless doc['issuer'] == issuer

        doc
      end
    end
  end

  def get_json(url)
    res = OpenIDConnect.http_client.get(url)
    raise Unavailable, "#{url} answered #{res.status}" unless res.status == 200

    res.body.is_a?(String) ? JSON.parse(res.body) : res.body
  rescue *NETWORK_ERRORS, JSON::ParserError => e
    raise Unavailable, "#{url}: #{e.message}"
  end

  def internal(url)
    url.start_with?(@public_base) ? @internal_base + url.delete_prefix(@public_base) : url
  end
end

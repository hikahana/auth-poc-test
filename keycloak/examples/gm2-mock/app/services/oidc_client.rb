# frozen_string_literal: true

require 'net/http'

# A standard OIDC client for one screen of GM2 against the Keycloak realm (spec §6), with only the standard library and jwt.
#
# Browsers reach Keycloak at KC_PUBLIC_URL (that is also the issuer in every token); this server
# reaches it at KC_INTERNAL_URL. Endpoints come from Discovery, and the ones this server calls
# itself (token, jwks) are rewritten to the internal URL. A real deployment where both are the
# same URL needs no rewriting.
class OidcClient
  # Keycloak said no: the login is over. End the session.
  class Refused < StandardError; end
  # Keycloak could not be reached or answered something unexpected. Keep the session.
  class Unavailable < StandardError; end
  # A token that does not verify.
  class InvalidToken < StandardError; end

  BACKCHANNEL_LOGOUT_EVENT = 'http://schemas.openid.net/event/backchannel-logout'
  JWKS_REFETCH_INTERVAL = 60.seconds

  def self.for(key)
    @clients ||= {}
    @clients[key] ||= new(key)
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
  end

  def redirect_uri
    "#{@app_url}/auth/#{key}/callback"
  end

  def post_logout_redirect_uri
    "#{@app_url}/auth/#{key}/logged_out"
  end

  def authorization_url(state:, nonce:, code_challenge:)
    query = { client_id: client_id, redirect_uri: redirect_uri, response_type: 'code', scope: 'openid',
              state: state, nonce: nonce, code_challenge: code_challenge, code_challenge_method: 'S256' }
    "#{discovery.fetch('authorization_endpoint')}?#{query.to_query}"
  end

  def end_session_url(id_token_hint:)
    query = { id_token_hint: id_token_hint, post_logout_redirect_uri: post_logout_redirect_uri, client_id: client_id }
    "#{discovery.fetch('end_session_endpoint')}?#{query.to_query}"
  end

  def exchange_code(code:, code_verifier:)
    post_token(grant_type: 'authorization_code', code: code, code_verifier: code_verifier, redirect_uri: redirect_uri)
  end

  def refresh(refresh_token)
    post_token(grant_type: 'refresh_token', refresh_token: refresh_token)
  end

  # ID token: signature, iss, aud, exp, iat, and the nonce of this login.
  def verify_id_token(token, nonce:)
    claims = decode(token)
    raise InvalidToken, 'nonce does not match' unless ActiveSupport::SecurityUtils.secure_compare(claims['nonce'].to_s, nonce.to_s)

    claims
  end

  # Back-Channel Logout 1.0 §2.6: signature, iss, aud, iat, the logout event, sid or sub, no nonce.
  def verify_logout_token(token)
    claims = decode(token, verify_exp: false)
    raise InvalidToken, 'not a logout token' unless claims['events'].is_a?(Hash) && claims['events'].key?(BACKCHANNEL_LOGOUT_EVENT)
    raise InvalidToken, 'logout token must not have a nonce' if claims.key?('nonce')
    raise InvalidToken, 'logout token names neither sid nor sub' if claims['sid'].blank? && claims['sub'].blank?

    claims
  end

  private

  def decode(token, verify_exp: true)
    claims, = JWT.decode(token, nil, true,
                         algorithms: ['RS256'], jwks: method(:jwks),
                         iss: issuer, verify_iss: true, aud: client_id, verify_aud: true,
                         verify_iat: true, verify_expiration: verify_exp)
    claims
  rescue JWT::DecodeError => e
    raise InvalidToken, e.message
  end

  # jwt calls this with kid_not_found when Keycloak has rotated its key; refetch then, not too often.
  def jwks(options = {})
    if @jwks.nil? || (options[:kid_not_found] && @jwks_fetched_at < JWKS_REFETCH_INTERVAL.ago)
      @jwks = get_json(internal(discovery.fetch('jwks_uri')))
      @jwks_fetched_at = Time.current
    end
    @jwks
  end

  def discovery
    @discovery ||= begin
      doc = get_json("#{internal(issuer)}/.well-known/openid-configuration")
      raise Unavailable, "discovery issuer #{doc['issuer']} is not #{issuer}" unless doc['issuer'] == issuer

      doc
    end
  end

  def post_token(form)
    uri = URI(internal(discovery.fetch('token_endpoint')))
    req = Net::HTTP::Post.new(uri)
    req.basic_auth(ERB::Util.url_encode(client_id), ERB::Util.url_encode(@client_secret.to_s))
    req.set_form_data(form)
    res = http(uri) { |h| h.request(req) }
    body = JSON.parse(res.body) rescue {}
    return body if res.is_a?(Net::HTTPOK)
    # invalid_grant: the refresh token or code is no longer good (disabled user, logout, expiry).
    raise Refused, body['error_description'] || body['error'] if res.code == '400' && body['error'] == 'invalid_grant'

    raise Unavailable, "token endpoint answered #{res.code} #{body['error']}"
  end

  def get_json(url)
    uri = URI(url)
    res = http(uri) { |h| h.request(Net::HTTP::Get.new(uri)) }
    raise Unavailable, "#{url} answered #{res.code}" unless res.is_a?(Net::HTTPOK)

    JSON.parse(res.body)
  end

  def http(uri, &block)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 3, read_timeout: 5, &block)
  rescue SystemCallError, SocketError, Timeout::Error, IOError, OpenSSL::SSL::SSLError => e
    raise Unavailable, e.message
  end

  def internal(url)
    url.start_with?(@public_base) ? @internal_base + url.delete_prefix(@public_base) : url
  end
end

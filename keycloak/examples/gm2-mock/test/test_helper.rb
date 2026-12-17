# frozen_string_literal: true

ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
require 'rails/test_help'

# Lets tests sign tokens as "Keycloak" with a key of their own: the OIDC client is given a
# discovery document and that key instead of fetching them, so no Keycloak is needed.
module FakeKeycloak
  KEY = OpenSSL::PKey::RSA.new(2048)
  KID = 'test-key'

  def fake_keycloak!(screen)
    OidcClient.instance_variable_set(:@clients, nil)
    client = OidcClient.for(screen)
    base = client.issuer
    client.instance_variable_set(:@discovery, {
      'issuer' => base, 'authorization_endpoint' => "#{base}/protocol/openid-connect/auth",
      'token_endpoint' => "#{base}/protocol/openid-connect/token",
      'end_session_endpoint' => "#{base}/protocol/openid-connect/logout",
      'jwks_uri' => "#{base}/protocol/openid-connect/certs"
    })
    jwk = JSON::JWK.new(KEY.public_key, kid: KID, alg: 'RS256', use: 'sig')
    client.instance_variable_set(:@jwks, JSON::JWK::Set.new(jwk))
    client.instance_variable_set(:@jwks_fetched_at, Time.current)
    client
  end

  def sign(claims, key: KEY, kid: KID, alg: :RS256)
    jwt = JSON::JWT.new(claims)
    jwt.kid = kid
    jwt.sign(key, alg).to_s
  end
end

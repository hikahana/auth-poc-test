# frozen_string_literal: true

require 'test_helper'

# ID token checks the library does for the login (spec §6).
class IdTokenTest < ActiveSupport::TestCase
  include FakeKeycloak

  setup { @client = fake_keycloak!('admin') }

  def claims(**over)
    { iss: @client.issuer, aud: @client.client_id, sub: 'kc-user-1', iat: Time.current.to_i,
      exp: 5.minutes.from_now.to_i, nonce: 'n1', sid: 'sid-1' }.merge(over)
  end

  test 'a good ID token gives its claims' do
    c = @client.verify_id_token(sign(claims), nonce: 'n1')
    assert_equal 'kc-user-1', c['sub']
    assert_equal 'sid-1', c['sid']
  end

  test 'wrong nonce, issuer, audience, expired, other key, HS256 are refused' do
    bad = {
      'nonce' => [sign(claims), 'other'],
      'issuer' => [sign(claims(iss: 'http://evil/realms/nutfes')), 'n1'],
      'audience' => [sign(claims(aud: 'gm2-user')), 'n1'],
      'expired' => [sign(claims(exp: 1.minute.ago.to_i)), 'n1'],
      'other key' => [sign(claims, key: OpenSSL::PKey::RSA.new(2048)), 'n1'],
      'HS256' => [sign(claims, key: 'secret', alg: :HS256), 'n1']
    }
    bad.each do |what, (token, nonce)|
      assert_raises(OidcClient::InvalidToken, what) { @client.verify_id_token(token, nonce: nonce) }
    end
  end
end

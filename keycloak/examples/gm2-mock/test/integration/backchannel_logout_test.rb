# frozen_string_literal: true

require 'test_helper'

# Back-Channel Logout (AUTH-4): GM2 ends the sessions a valid logout token names, once.
class BackchannelLogoutTest < ActionDispatch::IntegrationTest
  include FakeKeycloak

  setup do
    @client = fake_keycloak!('admin')
    @user = User.create!(oidc_issuer: @client.issuer, oidc_subject: 'kc-user-1', email: 'x@example.com')
    @session = AppSession.create!(user: @user, screen: 'admin', keycloak_sid: 'sid-1', id_token: 'i',
                                  access_token: 'a', refresh_token: 'r', access_token_expires_at: 5.minutes.from_now)
  end

  def logout_claims(**over)
    { iss: @client.issuer, aud: @client.client_id, iat: Time.current.to_i, exp: 2.minutes.from_now.to_i,
      jti: SecureRandom.uuid, sid: 'sid-1', sub: 'kc-user-1',
      events: { OidcClient::BACKCHANNEL_LOGOUT_EVENT => {} } }.merge(over)
  end

  def post_logout(token)
    post '/auth/admin/backchannel_logout', params: { logout_token: token }
  end

  test 'a valid logout token ends the sessions of that sid' do
    post_logout(sign(logout_claims))
    assert_response :ok
    assert_equal 'backchannel_logout', @session.reload.end_reason
  end

  test 'the same logout token sent again is refused' do
    token = sign(logout_claims)
    post_logout(token)
    assert_response :ok
    other = AppSession.create!(user: @user, screen: 'admin', keycloak_sid: 'sid-1', id_token: 'i',
                               access_token: 'a', refresh_token: 'r', access_token_expires_at: 5.minutes.from_now)
    post_logout(token)
    assert_response :bad_request
    assert other.reload.active?, 'a replayed token must not end a newer session'
  end

  test 'an old logout token is refused even if its jti is new' do
    post_logout(sign(logout_claims(iat: 10.minutes.ago.to_i, exp: nil)))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'a logout token without jti is refused' do
    post_logout(sign(logout_claims.except(:jti)))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'a logout token signed by another key is refused' do
    post_logout(sign(logout_claims, key: OpenSSL::PKey::RSA.new(2048)))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'an HS256 token (algorithm confusion) is refused' do
    post_logout(sign(logout_claims, key: 'shared-secret', alg: :HS256))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'a token for another client is refused' do
    post_logout(sign(logout_claims(aud: 'gm2-user')))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'an ID token (no logout event) is refused' do
    post_logout(sign(logout_claims.except(:events).merge(nonce: 'n')))
    assert_response :bad_request
    assert @session.reload.active?
  end

  test 'old used jtis are forgotten' do
    LogoutToken.create!(jti: 'old', remember_until: 1.minute.ago)
    post_logout(sign(logout_claims))
    assert_not LogoutToken.exists?(jti: 'old')
  end
end

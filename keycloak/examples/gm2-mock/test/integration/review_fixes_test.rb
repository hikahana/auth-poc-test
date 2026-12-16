# frozen_string_literal: true

require 'test_helper'

# Login, logout and refresh edge cases: races between two screens or requests, Keycloak being
# unreachable, and malformed callbacks.
class ReviewFixesTest < ActionDispatch::IntegrationTest
  include FakeKeycloak

  setup do
    @client = fake_keycloak!('admin')
  end

  def new_session(user, **over)
    AppSession.create!({ user: user, screen: 'admin', keycloak_sid: 'sid-1', id_token: 'i', access_token: 'a',
                         refresh_token: 'r', access_token_expires_at: 5.minutes.from_now }.merge(over))
  end

  def stub_method(obj, name, impl)
    original = obj.method(name)
    obj.define_singleton_method(name, &impl)
    yield
  ensure
    obj.singleton_class.send(:remove_method, name)
    obj.define_singleton_method(name, original) if original.owner == obj.singleton_class
  end

  # Logs in to the admin screen through the real callback, with Keycloak's token endpoint stubbed.
  def log_in!(sub: 'kc-1')
    get '/auth/admin/login'
    query = Rack::Utils.parse_query(URI(response.location).query)
    id_token = sign({ iss: @client.issuer, aud: @client.client_id, sub: sub, sid: 'sid-1', nonce: query['nonce'],
                      iat: Time.current.to_i, exp: 5.minutes.from_now.to_i })
    tokens = { 'access_token' => 'a', 'refresh_token' => 'r', 'id_token' => id_token, 'expires_in' => 300 }
    stub_method(@client, :exchange_code, ->(**) { tokens }) do
      get '/auth/admin/callback', params: { state: query['state'], code: 'c' }
    end
    assert_response :redirect
    AppSession.order(:created_at).last
  end

  test 'a first login that loses the race to another screen finds the row the other one created' do
    claims = { 'iss' => @client.issuer, 'sub' => 'kc-new', 'email' => 'n@example.com', 'name' => 'N' }
    original = User.method(:find_by)
    raced = false
    # The other screen inserts between our lookup and our insert.
    stub_method(User, :find_by, lambda { |*args|
      next original.call(*args) if raced

      raced = true
      User.insert_all!([{ oidc_issuer: claims['iss'], oidc_subject: claims['sub'],
                          created_at: Time.current, updated_at: Time.current }])
      nil
    }) do
      user = User.from_id_token!(claims)
      assert_equal 'n@example.com', user.email
    end
    assert_equal 1, User.where(oidc_subject: 'kc-new').count
  end

  test 'logout keeps the GM2 session when Keycloak cannot be reached, so it can be retried' do
    app_session = log_in!
    stub_method(@client, :end_session_url, ->(**) { raise OidcClient::Unavailable, 'down' }) do
      post '/auth/admin/logout'
    end
    assert_response :service_unavailable
    assert app_session.reload.active?

    # Keycloak is back: the retry logs out of both.
    post '/auth/admin/logout'
    assert_response :redirect
    assert_match %r{/protocol/openid-connect/logout\?}, response.location
    assert_equal 'logout', app_session.reload.end_reason
  end

  test 'a callback without code gives the login-failed page, not a 500' do
    get '/auth/admin/login'
    state = Rack::Utils.parse_query(URI(response.location).query)['state']
    get '/auth/admin/callback', params: { state: state }
    assert_response :bad_request
  end

  test 'a token response without an ID token is refused as an invalid token' do
    assert_raises(OidcClient::InvalidToken) { @client.verify_id_token(nil, nonce: 'n') }
  end

  test 'a refresh refused because another process already rotated the token keeps the session' do
    user = User.create!(oidc_issuer: @client.issuer, oidc_subject: 'kc-1')
    app_session = new_session(user, access_token_expires_at: 1.minute.ago)
    stub_method(@client, :refresh, lambda { |_|
      AppSession.where(id: app_session.id).update_all(refresh_token: 'r2', access_token_expires_at: 5.minutes.from_now)
      raise OidcClient::Refused, 'invalid_grant'
    }) do
      app_session.ensure_fresh!(@client)
    end
    assert app_session.reload.active?
    assert_equal 'r2', app_session.refresh_token
  end

  test 'requests that find the token running out at once refresh it only once' do
    user = User.create!(oidc_issuer: @client.issuer, oidc_subject: 'kc-1')
    app_session = new_session(user, access_token_expires_at: 1.minute.ago)
    calls = Concurrent::AtomicFixnum.new
    stub_method(@client, :refresh, lambda { |_|
      calls.increment
      sleep 0.2
      { 'access_token' => 'a2', 'refresh_token' => 'r2', 'id_token' => nil, 'expires_in' => 300 }
    }) do
      threads = 2.times.map do
        Thread.new { ActiveRecord::Base.connection_pool.with_connection { AppSession.find(app_session.id).ensure_fresh!(@client) } }
      end
      threads.each(&:join)
    end
    assert_equal 1, calls.value
  end

  test 'a session ended while waiting for the refresh lock is refused' do
    user = User.create!(oidc_issuer: @client.issuer, oidc_subject: 'kc-1')
    app_session = new_session(user, access_token_expires_at: 1.minute.ago)
    stale = AppSession.find(app_session.id)
    app_session.end!('backchannel_logout')
    assert_raises(OidcClient::Refused) { stale.ensure_fresh!(@client) }
  end
end

# Not in a test transaction: what is checked is that the controller's own transaction rolls back.
class BackchannelLogoutAtomicityTest < ActionDispatch::IntegrationTest
  include FakeKeycloak
  self.use_transactional_tests = false

  setup { @client = fake_keycloak!('admin') }

  teardown do
    [LogoutToken, AppSession, User].each(&:delete_all)
  end

  test 'a back-channel logout that fails halfway does not use up its jti' do
    user = User.create!(oidc_issuer: @client.issuer, oidc_subject: 'kc-1')
    app_session = AppSession.create!(user: user, screen: 'admin', keycloak_sid: 'sid-1', id_token: 'i', access_token: 'a',
                                     refresh_token: 'r', access_token_expires_at: 5.minutes.from_now)
    claims = { iss: @client.issuer, aud: @client.client_id, iat: Time.current.to_i, jti: 'jti-1', sid: 'sid-1',
               events: { OidcClient::BACKCHANNEL_LOGOUT_EVENT => {} } }
    token = sign(claims)
    AppSession.class_eval { alias_method :orig_end!, :end!; define_method(:end!) { |_| raise ActiveRecord::StatementInvalid, 'locked' } }
    begin
      begin
        post '/auth/admin/backchannel_logout', params: { logout_token: token }
        assert_response :internal_server_error
      rescue ActiveRecord::StatementInvalid
        # raised through when the test environment does not render exceptions
      end
    ensure
      AppSession.class_eval { alias_method :end!, :orig_end!; remove_method :orig_end! }
    end
    assert_not LogoutToken.exists?(jti: 'jti-1')
    post '/auth/admin/backchannel_logout', params: { logout_token: token }
    assert_response :ok
    assert_not app_session.reload.active?
  end
end

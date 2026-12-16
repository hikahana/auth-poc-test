# frozen_string_literal: true

class AuthController < ApplicationController
  skip_forgery_protection only: :backchannel_logout

  # Logins in progress at once in one browser (e.g. both screens opened in two tabs). Older ones
  # are dropped so the cookie stays small.
  MAX_PENDING_LOGINS = 5

  # GET /auth/:screen/login?return_to=/admin/groups/1
  # The page to come back to is kept on the server with the state, not passed through Keycloak:
  # the redirect URI registered in Keycloak is fixed (AUTH-6). Each login in progress is kept
  # under its own state, so two tabs logging in at once do not overwrite each other.
  def login
    client = OidcClient.for(params[:screen])
    verifier = SecureRandom.urlsafe_base64(48)
    login = { 'screen' => client.key, 'state' => SecureRandom.urlsafe_base64(24), 'nonce' => SecureRandom.urlsafe_base64(24),
              'verifier' => verifier, 'return_to' => safe_return_to(params[:return_to], client.home) }
    pending = (session[:oidc_logins] || {}).to_a.last(MAX_PENDING_LOGINS - 1).to_h
    session[:oidc_logins] = pending.merge(login['state'] => login)
    challenge = Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(verifier), padding: false)
    redirect_to client.authorization_url(state: login['state'], nonce: login['nonce'], code_challenge: challenge)
  rescue OidcClient::Unavailable
    respond_unavailable
  end

  # GET /auth/:screen/callback?code=...&state=...
  def callback
    client = OidcClient.for(params[:screen])
    # Only the login this callback belongs to is taken out; others in progress stay.
    pending = session[:oidc_logins] || {}
    login = pending.find { |state, _| ActiveSupport::SecurityUtils.secure_compare(state, params[:state].to_s) }&.last
    session[:oidc_logins] = pending.except(login['state']) if login
    unless login && login['screen'] == client.key
      return render_error(:bad_request, 'ログインの途中で状態が失われました。もう一度ログインしてください。')
    end
    return render_error(:forbidden, "ログインできませんでした（#{params[:error]}）。") if params[:error].present?
    return render_error(:bad_request, 'ログインできませんでした。もう一度お試しください。') if params[:code].blank?

    tokens = client.exchange_code(code: params[:code], code_verifier: login['verifier'])
    claims = client.verify_id_token(tokens['id_token'], nonce: login['nonce'])
    user = User.from_id_token!(claims)
    app_session = AppSession.start!(user: user, screen: client.key, tokens: tokens, id_claims: claims)
    remember_app_session(client.key, app_session)
    redirect_to login['return_to']
  rescue OidcClient::Refused, OidcClient::InvalidToken => e
    logger.warn("login failed (#{params[:screen]}): #{e.message}")
    render_error(:unauthorized, 'ログインできませんでした。もう一度お試しください。')
  rescue OidcClient::Unavailable
    respond_unavailable
  end

  # POST /auth/:screen/logout: end GM2's session, then Keycloak's (RP-Initiated Logout, AUTH-7).
  # Keycloak's logout URL is built first: if Keycloak cannot be reached, GM2's session is kept so
  # the user can try again, instead of looking logged out while Keycloak's SSO session lives on.
  def logout
    client = OidcClient.for(params[:screen])
    app_session = load_app_session(client.key)
    return redirect_to(root_path) unless app_session

    url = client.end_session_url(id_token_hint: app_session.id_token)
    forget_app_session(client.key)
    app_session.end!('logout')
    redirect_to url
  rescue OidcClient::Unavailable
    respond_unavailable
  end

  def logged_out; end

  # POST /auth/:screen/backchannel_logout (from Keycloak, server to server)
  # Sent when the user logs out elsewhere or an admin disables them (AUTH-4). Ends every GM2
  # session of that Keycloak session (sid), or of the user when only sub is given.
  # Each logout token is acted on once and only while fresh (replays get 400).
  def backchannel_logout
    client = OidcClient.for(params[:screen])
    claims = client.verify_logout_token(params.require(:logout_token))
    # One transaction: the jti counts as used only if the sessions were really ended, so a
    # notice that failed halfway can be sent again.
    ended = ActiveRecord::Base.transaction do
      LogoutToken.use!(jti: claims['jti'], remember_until: client.logout_token_remember_until(claims))
      scope = AppSession.active.where(screen: client.key)
      scope = if claims['sid'].present?
                scope.where(keycloak_sid: claims['sid'])
              else
                scope.joins(:user).where(users: { oidc_issuer: claims['iss'], oidc_subject: claims['sub'] })
              end
      scope.to_a.each { |s| s.end!('backchannel_logout') }.size
    end
    logger.info("back-channel logout (#{client.key}) sid=#{claims['sid']} sub=#{claims['sub']}: ended #{ended} session(s)")
    response.headers['Cache-Control'] = 'no-store'
    head :ok
  rescue OidcClient::InvalidToken, LogoutToken::Replayed, ActionController::ParameterMissing => e
    logger.warn("back-channel logout rejected (#{params[:screen]}): #{e.message}")
    response.headers['Cache-Control'] = 'no-store'
    head :bad_request
  rescue OidcClient::Unavailable
    head :service_unavailable
  end

  private

  # Only a path inside this app. "//evil.example" or "/\evil.example" would leave it (open redirect).
  def safe_return_to(value, fallback)
    path = value.to_s
    return fallback unless path.start_with?('/') && !path.start_with?('//', '/\\') && !path.match?(/[\r\n]/)

    path
  end

  def render_error(status, message)
    @message = message
    render 'errors/show', status: status
  end
end

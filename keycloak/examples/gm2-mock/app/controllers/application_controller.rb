# frozen_string_literal: true

class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception

  helper_method :current_user, :current_app_session, :screen

  attr_reader :current_app_session, :screen

  def current_user
    current_app_session&.user
  end

  private

  # B案 (AUTH-8): GM2 lets a request through only while Keycloak still accepts the login.
  #  - no session         -> log in, then come back to this page
  #  - token running out  -> refresh it; refused -> end the session and log in again
  #  - Keycloak down      -> say so, keep the session (it is not over, Keycloak just cannot tell)
  def require_login!(key)
    @screen = key
    @current_app_session = load_app_session(key)
    return start_login(key) unless current_app_session

    current_app_session.ensure_fresh!(OidcClient.for(key))
  rescue OidcClient::Refused => e
    logger.info("login ended for user #{current_app_session.user_id} (#{key}): refresh refused: #{e.message}")
    current_app_session.end!('refresh_refused')
    forget_app_session(key)
    @current_app_session = nil
    start_login(key)
  rescue OidcClient::Unavailable => e
    logger.warn("Keycloak unavailable (#{key}): #{e.message}")
    respond_unavailable
  end

  def load_app_session(key)
    id = (session[:app_sessions] || {})[key]
    s = id && AppSession.find_by(id: id)
    return s if s&.active?

    forget_app_session(key) if id
    nil
  end

  def remember_app_session(key, app_session)
    session[:app_sessions] = (session[:app_sessions] || {}).merge(key => app_session.id)
  end

  def forget_app_session(key)
    session[:app_sessions] = (session[:app_sessions] || {}).except(key)
  end

  def start_login(key)
    if request.format.json?
      render json: { error: 'login_required', login_url: auth_login_path(key) }, status: :unauthorized
    else
      redirect_to auth_login_path(key, return_to: request.fullpath)
    end
  end

  def respond_unavailable
    if request.format.json?
      render json: { error: 'auth_platform_unavailable' }, status: :service_unavailable
    else
      render 'errors/unavailable', status: :service_unavailable
    end
  end
end

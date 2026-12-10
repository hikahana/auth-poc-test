# frozen_string_literal: true

module Api
  module V1
    # GET /api/v1/:screen/me: what an SPA front end would call. Same session cookie, but a 401 JSON
    # instead of a redirect when the login has ended, so the front end can send the user to log in.
    class MeController < ApplicationController
      before_action { request.format = :json }
      before_action { require_login!(params[:screen]) }

      def show
        s = current_app_session
        render json: {
          user: current_user.slice(:id, :email, :name, :oidc_issuer, :oidc_subject),
          session: { id: s.id, screen: s.screen, keycloak_sid: s.keycloak_sid,
                     access_token_expires_at: s.access_token_expires_at.iso8601,
                     refresh_count: s.refresh_count, last_refreshed_at: s.last_refreshed_at&.iso8601 }
        }
      end
    end
  end
end

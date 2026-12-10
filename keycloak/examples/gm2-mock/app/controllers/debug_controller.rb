# frozen_string_literal: true

# Local checks only (the route exists in development only). Marks the access token as expired so
# the next request refreshes it now, instead of waiting the 5 minutes of AUTH-8.
class DebugController < ApplicationController
  def expire_access_token
    s = load_app_session(params[:screen])
    return head(:not_found) unless s

    s.update!(access_token_expires_at: 1.minute.ago)
    redirect_back fallback_location: OidcClient.for(params[:screen]).home
  end
end

# frozen_string_literal: true

class AppSession < ApplicationRecord
  # Refresh a little early so a token never runs out in the middle of a request.
  REFRESH_MARGIN = 10.seconds

  belongs_to :user

  scope :active, -> { where(ended_at: nil) }

  before_create { self.id ||= SecureRandom.urlsafe_base64(32) }

  def self.start!(user:, screen:, tokens:, id_claims:)
    create!(user: user, screen: screen, keycloak_sid: id_claims['sid'],
            id_token: tokens.fetch('id_token'), access_token: tokens.fetch('access_token'),
            refresh_token: tokens.fetch('refresh_token'),
            access_token_expires_at: Time.current + tokens.fetch('expires_in').to_i)
  end

  def active?
    ended_at.nil?
  end

  # Raises OidcClient::Refused when Keycloak says the login is over (disabled, logged out, SSO
  # session expired), OidcClient::Unavailable when Keycloak cannot be reached.
  def ensure_fresh!(client)
    return if access_token_expires_at > REFRESH_MARGIN.from_now

    tokens = client.refresh(refresh_token)
    update!(access_token: tokens.fetch('access_token'),
            refresh_token: tokens['refresh_token'] || refresh_token,
            id_token: tokens['id_token'] || id_token,
            access_token_expires_at: Time.current + tokens.fetch('expires_in').to_i,
            last_refreshed_at: Time.current,
            refresh_count: refresh_count + 1)
  end

  def end!(reason)
    update!(ended_at: Time.current, end_reason: reason) if active?
  end
end

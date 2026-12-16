# frozen_string_literal: true

class AppSession < ApplicationRecord
  # Refresh a little early so a token never runs out in the middle of a request.
  REFRESH_MARGIN = 10.seconds
  # Serialises refreshes of one session among the threads of this process (striped, so no per-session state).
  REFRESH_LOCKS = Array.new(64) { Mutex.new }.freeze
  private_constant :REFRESH_LOCKS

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
  #
  # Requests of one session that find the token running out at the same time refresh it once:
  # the others wait, then use the tokens the first one stored. (If Keycloak rotates refresh tokens,
  # a second refresh with the same token would be refused and end a login that is fine.)
  # The lock covers the threads of one process; across processes, a refusal is ignored when another
  # request has already stored a newer refresh token.
  def ensure_fresh!(client)
    return if fresh?

    REFRESH_LOCKS[id.hash % REFRESH_LOCKS.size].synchronize do
      reload
      # Ended while waiting (e.g. a back-channel logout): the login is over.
      raise OidcClient::Refused, "session ended (#{end_reason})" unless active?
      return if fresh?

      refresh!(client)
    end
  end

  def end!(reason)
    update!(ended_at: Time.current, end_reason: reason) if active?
  end

  private

  def fresh?
    access_token_expires_at > REFRESH_MARGIN.from_now
  end

  def refresh!(client)
    used = refresh_token
    tokens = begin
      client.refresh(used)
    rescue OidcClient::Refused
      reload
      return if active? && refresh_token != used # another process refreshed first

      raise
    end
    update!(access_token: tokens.fetch('access_token'),
            refresh_token: tokens['refresh_token'] || used,
            id_token: tokens['id_token'] || id_token,
            access_token_expires_at: Time.current + tokens.fetch('expires_in').to_i,
            last_refreshed_at: Time.current,
            refresh_count: refresh_count + 1)
  end
end

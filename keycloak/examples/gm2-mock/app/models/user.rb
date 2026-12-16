# frozen_string_literal: true

class User < ApplicationRecord
  has_many :app_sessions, dependent: :destroy

  validates :oidc_issuer, :oidc_subject, presence: true

  # Never deletes or merges by email: a row is one (iss, sub). Every screen logs in through the
  # same realm, so one person is one row whichever screen they came through.
  def self.from_id_token!(claims)
    key = { oidc_issuer: claims.fetch('iss'), oidc_subject: claims.fetch('sub') }
    # Two screens of a new person can call back at the same moment (the second rides the SSO
    # cookie): create_or_find_by! lets the unique index decide, so the loser finds the winner's row.
    user = find_by(key) || create_or_find_by!(key)
    # Kept up to date from Google through Keycloak (sync_mode FORCE); display only.
    user.update!(email: claims['email'], name: claims['name'])
    user
  end
end

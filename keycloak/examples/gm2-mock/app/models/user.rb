# frozen_string_literal: true

class User < ApplicationRecord
  has_many :app_sessions, dependent: :destroy

  validates :oidc_issuer, :oidc_subject, presence: true

  # Never deletes or merges by email: a row is one (iss, sub). Every screen logs in through the
  # same realm, so one person is one row whichever screen they came through.
  def self.from_id_token!(claims)
    user = find_or_initialize_by(oidc_issuer: claims.fetch('iss'), oidc_subject: claims.fetch('sub'))
    # Kept up to date from Google through Keycloak (sync_mode FORCE); display only.
    user.email = claims['email']
    user.name = claims['name']
    user.save!
    user
  end
end

require_relative 'boot'

require 'rails'
require 'active_model/railtie'
require 'active_record/railtie'
require 'action_controller/railtie'
require 'action_view/railtie'

Bundler.require(*Rails.groups)

module Gm2Mock
  class Application < Rails::Application
    config.load_defaults 6.0
    config.time_zone = 'Tokyo'

    # The browser holds only this (encrypted) cookie. Tokens stay on the server (app_sessions).
    config.session_store :cookie_store, key: '_gm2_mock', same_site: :lax, httponly: true

    # One OIDC client per screen, both in the one realm (spec §4): a person is one account and one
    # GM2 user whichever screen they open. MVP: only 実行委員 can log in at all (Keycloak's AUTH-2).
    #   admin - 管理画面,     client gm2-admin
    #   user  - ユーザー画面, client gm2-user
    realm = ENV.fetch('KC_REALM', 'nutfes')
    config.x.oidc = {
      public_url: ENV.fetch('KC_PUBLIC_URL', 'http://localhost:8080'),
      internal_url: ENV.fetch('KC_INTERNAL_URL', 'http://keycloak:8080'),
      app_url: ENV.fetch('APP_URL', 'http://localhost:3100'),
      realm: realm,
      screens: {
        'admin' => {
          client_id: ENV.fetch('GM2_ADMIN_CLIENT_ID', 'gm2-admin'),
          client_secret: ENV['GM2_ADMIN_CLIENT_SECRET'],
          home: '/admin'
        },
        'user' => {
          client_id: ENV.fetch('GM2_USER_CLIENT_ID', 'gm2-user'),
          client_secret: ENV['GM2_USER_CLIENT_SECRET'],
          home: '/user'
        }
      }
    }
  end
end

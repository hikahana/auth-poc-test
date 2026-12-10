Rails.application.routes.draw do
  root 'home#index'

  # One OIDC client per screen, both in the realm nutfes.
  screens = { screen: /admin|user/ }
  scope 'auth/:screen', constraints: screens do
    get 'login', to: 'auth#login', as: :auth_login
    get 'callback', to: 'auth#callback', as: :auth_callback
    post 'logout', to: 'auth#logout', as: :auth_logout
    get 'logged_out', to: 'auth#logged_out', as: :auth_logged_out
    # Keycloak POSTs a logout_token here (only the admin client registers it; see README).
    post 'backchannel_logout', to: 'auth#backchannel_logout'
  end

  # 管理画面 (client gm2-admin)
  get 'admin', to: 'admin#index'
  get 'admin/groups/:id', to: 'admin#group', as: :admin_group

  # ユーザー画面 (client gm2-user)
  get 'user', to: 'user#index'
  get 'user/applications/:id', to: 'user#application', as: :user_application

  # What an SPA would call: 401 JSON instead of a redirect when the login has ended.
  get 'api/v1/:screen/me', to: 'api/v1/me#show', constraints: screens

  # Local checks only: make the access token look expired so the next request refreshes it now
  # instead of in 5 minutes. Never drawn outside development.
  if Rails.env.development?
    post 'debug/:screen/expire_access_token', to: 'debug#expire_access_token', constraints: screens, as: :debug_expire
  end
end

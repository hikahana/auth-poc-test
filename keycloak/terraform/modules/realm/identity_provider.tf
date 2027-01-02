locals {
  # Part of the redirect URI registered at Google; do not change.
  google_alias = "google"
  use_mock     = var.mock_upstream != null

  # Google shows its account chooser on every login that reaches it. Otherwise a browser with one
  # Google account is signed straight back in after a logout and can never switch to another.
  # Someone with a Keycloak session does not get as far as Google, so single sign-on is unchanged.
  google_extra_config = { prompt = "select_account" }
}

# Google as the only upstream IdP (AUTH-1). The address check happens in the flows (flows.tf),
# because Google offers no way to limit personal gmail.com accounts.
resource "keycloak_oidc_google_identity_provider" "google" {
  count = local.use_mock ? 0 : 1

  realm         = keycloak_realm.this.id
  alias         = local.google_alias
  display_name  = "Google"
  client_id     = var.google_client_id
  client_secret = var.google_client_secret

  default_scopes = "openid profile email"
  # Copy Google's email_verified to the account (AUTH-5), and refresh name/email on each login.
  trust_email  = true
  sync_mode    = "FORCE"
  store_token  = false
  extra_config = local.google_extra_config

  first_broker_login_flow_alias = keycloak_authentication_flow.first_broker_login.alias
  post_broker_login_flow_alias  = keycloak_authentication_flow.post_broker_login.alias

  lifecycle {
    precondition {
      condition     = var.google_client_id != null && var.google_client_secret != null
      error_message = "Set google_client_id and google_client_secret."
    }
  }

  depends_on = [
    keycloak_authentication_execution.first_broker_create_user,
    keycloak_authentication_execution_config.first_broker_email_policy,
    keycloak_authentication_execution_config.post_broker_email_policy,
  ]
}

# TESTS ONLY: see var.mock_upstream.
resource "keycloak_oidc_identity_provider" "mock_upstream" {
  count = local.use_mock ? 1 : 0

  realm              = keycloak_realm.this.id
  alias              = local.google_alias
  display_name       = "Google (mock)"
  issuer             = var.mock_upstream.issuer
  authorization_url  = "${var.mock_upstream.issuer}/protocol/openid-connect/auth"
  token_url          = "${var.mock_upstream.issuer}/protocol/openid-connect/token"
  user_info_url      = "${var.mock_upstream.issuer}/protocol/openid-connect/userinfo"
  jwks_url           = "${var.mock_upstream.issuer}/protocol/openid-connect/certs"
  validate_signature = true
  client_id          = var.mock_upstream.client_id
  client_secret      = var.mock_upstream.client_secret

  default_scopes = "openid profile email"
  trust_email    = true
  sync_mode      = "FORCE"
  store_token    = false
  extra_config   = local.google_extra_config

  first_broker_login_flow_alias = keycloak_authentication_flow.first_broker_login.alias
  post_broker_login_flow_alias  = keycloak_authentication_flow.post_broker_login.alias

  lifecycle {
    precondition {
      condition     = can(regex("^http://(localhost|127\\.0\\.0\\.1)(:[0-9]+)?/?$", var.keycloak_url))
      error_message = "mock_upstream replaces Google and is for local tests only."
    }
  }

  depends_on = [
    keycloak_authentication_execution.first_broker_create_user,
    keycloak_authentication_execution_config.first_broker_email_policy,
    keycloak_authentication_execution_config.post_broker_email_policy,
  ]
}

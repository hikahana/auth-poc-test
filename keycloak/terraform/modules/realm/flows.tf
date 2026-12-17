# --- Browser login: Google only (AUTH-1) -------------------------------------------------
# An existing Keycloak session is reused; otherwise the user goes straight to Google. There is
# no username/password form in this realm.

resource "keycloak_authentication_flow" "browser" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-browser"
  description = "Existing session, otherwise straight to Google. No password form."
}

resource "keycloak_authentication_execution" "browser_cookie" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.browser.alias
  authenticator     = "auth-cookie"
  requirement       = "ALTERNATIVE"
  priority          = 10
}

resource "keycloak_authentication_execution" "browser_google" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.browser.alias
  authenticator     = "identity-provider-redirector"
  requirement       = "ALTERNATIVE"
  priority          = 20

  depends_on = [keycloak_authentication_execution.browser_cookie]
}

resource "keycloak_authentication_execution_config" "browser_google" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.browser_google.id
  alias        = "nutfes-redirect-to-google"
  config = {
    defaultProvider = local.google_alias
  }
}

# --- First login through Google (AUTH-2, AUTH-3) -----------------------------------------
# The address check runs before anything is created, so a rejected person gets no Keycloak
# account. Then the account is created without asking for anything.

resource "keycloak_authentication_flow" "first_broker_login" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-first-broker-login"
  description = "Address check, then create the account without asking anything."
}

resource "keycloak_authentication_execution" "first_broker_email_policy" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.first_broker_login.alias
  authenticator     = "nutfes-email-policy"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "first_broker_email_policy" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.first_broker_email_policy.id
  alias        = "nutfes-email-policy-first-login"
  config = {
    emailPattern = var.email_pattern
  }
}

# Fails (rather than linking) if an account with the same email already exists without a
# Google link, e.g. one an admin made by hand; that never happens in normal operation.
resource "keycloak_authentication_execution" "first_broker_create_user" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.first_broker_login.alias
  authenticator     = "idp-create-user-if-unique"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.first_broker_email_policy]
}

# --- Every later login through Google (AUTH-2) -------------------------------------------
# The same check on each login, so tightening email_pattern also applies to existing accounts.

resource "keycloak_authentication_flow" "post_broker_login" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-post-broker-login"
  description = "Address check on every login through Google."
}

resource "keycloak_authentication_execution" "post_broker_email_policy" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.post_broker_login.alias
  authenticator     = "nutfes-email-policy"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "post_broker_email_policy" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.post_broker_email_policy.id
  alias        = "nutfes-email-policy-every-login"
  config = {
    emailPattern = var.email_pattern
  }
}

resource "keycloak_authentication_bindings" "this" {
  realm_id                = keycloak_realm.this.id
  browser_flow            = keycloak_authentication_flow.browser.alias
  first_broker_login_flow = keycloak_authentication_flow.first_broker_login.alias

  # Bind only once the flows are complete, so a half-built flow is never live.
  depends_on = [
    keycloak_authentication_execution_config.browser_google,
    keycloak_authentication_execution.first_broker_create_user,
    keycloak_authentication_execution_config.first_broker_email_policy,
  ]
}

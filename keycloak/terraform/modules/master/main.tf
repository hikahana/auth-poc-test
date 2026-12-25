# The master realm: where administrators and Terraform log in. Keycloak creates it; Terraform
# imports it (import block in ../../main.tf) and keeps it locked down. Nothing here is for the
# products: they only ever see realm nutfes.

resource "keycloak_realm" "master" {
  realm        = "master"
  enabled      = true
  display_name = "Keycloak"

  # Administrators are made here (var.admins), never by sign-up, and reset their own password
  # only through another administrator.
  registration_allowed   = false
  reset_password_allowed = false
  remember_me            = false
  verify_email           = false
  edit_username_allowed  = false

  ssl_required = "external"

  # Shorter than realm nutfes: an admin console left open is worth more to an attacker.
  sso_session_idle_timeout = var.sso_session_idle_timeout
  sso_session_max_lifespan = var.sso_session_max_lifespan

  password_policy = "length(12) and notUsername and notEmail and passwordHistory(3)"

  # The login, TOTP setup and console in Japanese for the administrators.
  internationalization {
    supported_locales = ["ja", "en"]
    default_locale    = "ja"
  }

  security_defenses {
    # Guessing an administrator's password: 5 misses lock the account, for 1 minute at first,
    # growing to 15 minutes. Temporary, so an attacker cannot lock every administrator out for good.
    brute_force_detection {
      permanent_lockout                = false
      max_login_failures               = 5
      wait_increment_seconds           = 60
      max_failure_wait_seconds         = 15 * 60
      failure_reset_time_seconds       = 12 * 60 * 60
      quick_login_check_milli_seconds  = 1000
      minimum_quick_login_wait_seconds = 60
    }
  }

  # Deleting the master realm deletes every administrator.
  terraform_deletion_protection = true
}

resource "keycloak_realm_events" "master" {
  realm_id = keycloak_realm.master.id

  # Who logged in to the admin console, and what every administrator (and Terraform) changed.
  events_enabled               = true
  events_expiration            = 90 * 24 * 60 * 60
  admin_events_enabled         = true
  admin_events_details_enabled = false
  events_listeners             = ["jboss-logging"]
}

data "keycloak_role" "admin" {
  realm_id = keycloak_realm.master.id
  name     = "admin"
}

# --- Terraform's own client ---------------------------------------------------------------
# Replaces the bootstrap client (KC_BOOTSTRAP_ADMIN_CLIENT_ID), which Keycloak marks temporary.
# Apply once with the bootstrap client, switch keycloak_admin_client_id/secret to this one, then
# remove the bootstrap admin and client with scripts/retire-bootstrap-admin.sh (README).

locals {
  terraform_client = nonsensitive(var.terraform_client_secret != null)
}

resource "keycloak_openid_client" "terraform" {
  count = local.terraform_client ? 1 : 0

  realm_id    = keycloak_realm.master.id
  client_id   = var.terraform_client_id
  name        = "Terraform"
  description = "Applies keycloak/terraform. Managed by Terraform itself; do not edit."
  enabled     = true

  access_type                               = "CONFIDENTIAL"
  service_accounts_enabled                  = true
  standard_flow_enabled                     = false
  implicit_flow_enabled                     = false
  direct_access_grants_enabled              = false
  oauth2_device_authorization_grant_enabled = false
  standard_token_exchange_enabled           = false

  client_secret_wo         = var.terraform_client_secret
  client_secret_wo_version = sha256(var.terraform_client_secret)

  # As Keycloak's own bootstrap client: no roles in the token (the admin API looks them up).
  extra_config = {
    "client.use.lightweight.access.token.enabled" = "true"
  }

  lifecycle {
    # Terraform logs in with this client; destroying it would leave no way back but the console.
    prevent_destroy = true
  }
}

# kc-admin-api puts the admin API in the token's audience; without it the API answers 401.
resource "keycloak_openid_client_default_scopes" "terraform" {
  count = local.terraform_client ? 1 : 0

  realm_id       = keycloak_realm.master.id
  client_id      = keycloak_openid_client.terraform[0].id
  default_scopes = ["basic", "service_account", "kc-admin-api"]
}

resource "keycloak_openid_client_optional_scopes" "terraform" {
  count = local.terraform_client ? 1 : 0

  realm_id        = keycloak_realm.master.id
  client_id       = keycloak_openid_client.terraform[0].id
  optional_scopes = []
}

resource "keycloak_openid_client_service_account_realm_role" "terraform_admin" {
  count = local.terraform_client ? 1 : 0

  realm_id                = keycloak_realm.master.id
  service_account_user_id = keycloak_openid_client.terraform[0].service_account_user_id
  role                    = data.keycloak_role.admin.name
}

# --- Administrators -------------------------------------------------------------------------
# Adding or removing someone is a PR to var.admins. Each starts with a one-time password and must
# change it and set up an authenticator app (TOTP) at the first login. The password is given only
# in the apply that creates the admin; a forgotten one is reset by another admin in the console.

resource "keycloak_user" "admin" {
  for_each = var.admins

  realm_id       = keycloak_realm.master.id
  username       = each.key
  email          = each.value.email
  email_verified = true
  first_name     = each.value.first_name
  last_name      = each.value.last_name
  enabled        = true

  required_actions = ["CONFIGURE_TOTP"]

  dynamic "initial_password" {
    for_each = contains(nonsensitive(keys(var.admin_initial_passwords)), each.key) ? [1] : []
    content {
      value_wo = var.admin_initial_passwords[each.key]
      # Fixed, not a hash of the password: nothing about the password reaches the state.
      value_wo_version = "1"
      temporary        = true
    }
  }

  lifecycle {
    # Keycloak clears the required actions once they are done, and the password is the admin's
    # own from the first login on: neither is drift. So later applies need no password.
    ignore_changes = [required_actions, initial_password]
  }
}

resource "keycloak_user_roles" "admin" {
  for_each = var.admins

  realm_id   = keycloak_realm.master.id
  user_id    = keycloak_user.admin[each.key].id
  role_ids   = [data.keycloak_role.admin.id]
  exhaustive = false
}

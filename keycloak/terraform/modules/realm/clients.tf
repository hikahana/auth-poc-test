# One OIDC client per product screen (AUTH-6): Authorization Code + PKCE (S256) only, exact
# redirect URIs, RP-initiated logout (AUTH-7) and back-channel logout when the product gives a URL.
#
# staff_only (the default): only the 実行委員 group gets in (access.tf), the login goes straight to
# Google, and nobody else gets an account through it. staff_only = false: open to general users
# too; the login page offers Google and an email address with a password, and sign-up.

resource "keycloak_openid_client" "product" {
  for_each = var.clients

  realm_id    = keycloak_realm.this.id
  client_id   = each.key
  name        = each.value.name
  description = each.value.description
  enabled     = true

  access_type                               = upper(each.value.type)
  standard_flow_enabled                     = true
  implicit_flow_enabled                     = false
  direct_access_grants_enabled              = false
  service_accounts_enabled                  = false
  oauth2_device_authorization_grant_enabled = false
  standard_token_exchange_enabled           = false
  pkce_code_challenge_method                = "S256"
  consent_required                          = false

  # Written to Keycloak but never stored in the state. The version is what makes Terraform push
  # a changed secret; the secret is >= 32 random characters, so its hash gives nothing away.
  client_secret_wo         = each.value.type == "confidential" ? lookup(var.client_secrets, each.key, null) : null
  client_secret_wo_version = each.value.type == "confidential" ? sha256(lookup(var.client_secrets, each.key, "")) : null

  # "Back to <name>" on Keycloak's error pages (themes/nutfes).
  base_url = each.value.home_url != "" ? each.value.home_url : null

  # Read by the NUTFes extensions: whether general users may get an account through this screen.
  # Always written, so turning a screen back to staff only closes it again.
  extra_config = {
    "nutfes.general_users" = each.value.staff_only ? "false" : "true"
  }

  dynamic "authentication_flow_binding_overrides" {
    for_each = each.value.staff_only ? [] : [keycloak_authentication_flow.browser_general.id]
    content {
      browser_id = authentication_flow_binding_overrides.value
    }
  }

  valid_redirect_uris             = each.value.redirect_uris
  valid_post_logout_redirect_uris = each.value.post_logout_redirect_uris
  web_origins                     = each.value.web_origins

  # No role mappings in tokens (AUTH-5).
  full_scope_allowed = false

  frontchannel_logout_enabled                = false
  backchannel_logout_url                     = each.value.backchannel_logout_url
  backchannel_logout_session_required        = true
  backchannel_logout_revoke_offline_sessions = true

  # Bound to nutfes-browser-general only once that flow is complete.
  depends_on = [keycloak_authentication_execution_config.browser_general_staff_google_only]

  lifecycle {
    precondition {
      condition     = each.value.type == "public" || contains(keys(var.client_secrets), each.key)
      error_message = "Confidential client ${each.key} needs client_secrets[\"${each.key}\"]."
    }
    precondition {
      condition     = each.value.type == "confidential" || !contains(keys(var.client_secrets), each.key)
      error_message = "Public client ${each.key} must not have a client secret."
    }
  }
}

resource "keycloak_openid_client_default_scopes" "product" {
  for_each = var.clients

  realm_id       = keycloak_realm.this.id
  client_id      = keycloak_openid_client.product[each.key].id
  default_scopes = local.client_default_scopes
}

resource "keycloak_openid_client_optional_scopes" "product" {
  for_each = var.clients

  realm_id        = keycloak_realm.this.id
  client_id       = keycloak_openid_client.product[each.key].id
  optional_scopes = []
}

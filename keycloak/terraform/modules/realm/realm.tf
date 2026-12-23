locals {
  # What every client gets (AUTH-5): sub (basic), email and email_verified (email), name
  # (profile). No "roles", so no realm_access / resource_access; roles come from HR.
  client_default_scopes = ["basic", "email", "profile"]
}

resource "keycloak_realm" "this" {
  realm        = var.name
  enabled      = true
  display_name = var.display_name
  # themes/nutfes: says the page is NUTMEG's and leads back to the product (client home_url).
  login_theme = "nutfes"

  # Accounts come only from Google (AUTH-1, AUTH-3): no sign-up form, no passwords to reset.
  registration_allowed   = false
  reset_password_allowed = false
  remember_me            = false
  verify_email           = false
  edit_username_allowed  = false

  ssl_required                = "external"
  default_signature_algorithm = "RS256"

  # AUTH-8: whether a login goes on is decided here only. Products keep no expiry of their own and
  # end their session when a refresh is refused, so these are what users feel.
  sso_session_idle_timeout = var.sso_session_idle_timeout
  sso_session_max_lifespan = var.sso_session_max_lifespan
  access_token_lifespan    = var.access_token_lifespan

  internationalization {
    supported_locales = ["ja", "en"]
    default_locale    = "ja"
  }

  # Deleting the realm deletes every account and the signing keys.
  terraform_deletion_protection = true
}

# What clients created later (outside Terraform too) start with. Set through these resources: the
# realm's own default_*_client_scopes arguments are not applied when the realm is created.
resource "keycloak_realm_default_client_scopes" "this" {
  realm_id       = keycloak_realm.this.id
  default_scopes = local.client_default_scopes
}

resource "keycloak_realm_optional_client_scopes" "this" {
  realm_id        = keycloak_realm.this.id
  optional_scopes = []
}

# Google provides the name and email; a first login must not stop to ask for anything (AUTH-3),
# so first/last name are optional (new realms require them by default) and only admins edit.
resource "keycloak_realm_user_profile" "this" {
  realm_id                   = keycloak_realm.this.id
  unmanaged_attribute_policy = "ADMIN_VIEW"

  attribute {
    name         = "username"
    display_name = "$${username}"
    permissions {
      view = ["admin", "user"]
      edit = ["admin"]
    }
    validator {
      name   = "length"
      config = { min = "3", max = "255" }
    }
    validator { name = "username-prohibited-characters" }
    validator { name = "up-username-not-idn-homograph" }
  }

  attribute {
    name               = "email"
    display_name       = "$${email}"
    required_for_roles = ["user"]
    permissions {
      view = ["admin", "user"]
      edit = ["admin"]
    }
    validator { name = "email" }
    validator {
      name   = "length"
      config = { max = "255" }
    }
  }

  attribute {
    name         = "firstName"
    display_name = "$${firstName}"
    permissions {
      view = ["admin", "user"]
      edit = ["admin"]
    }
    validator {
      name   = "length"
      config = { max = "255" }
    }
    validator { name = "person-name-prohibited-characters" }
  }

  attribute {
    name         = "lastName"
    display_name = "$${lastName}"
    permissions {
      view = ["admin", "user"]
      edit = ["admin"]
    }
    validator {
      name   = "length"
      config = { max = "255" }
    }
    validator { name = "person-name-prohibited-characters" }
  }

  group {
    name                = "user-metadata"
    display_header      = "User metadata"
    display_description = "Attributes, which refer to user metadata"
  }
}

# Would otherwise ask for missing profile fields right after the first login.
resource "keycloak_required_action" "verify_profile" {
  realm_id = keycloak_realm.this.id
  alias    = "VERIFY_PROFILE"
  enabled  = false
}

resource "keycloak_realm_events" "this" {
  realm_id = keycloak_realm.this.id

  # Login events: who logged in to which product (kept 90 days).
  events_enabled    = true
  events_expiration = 90 * 24 * 60 * 60

  admin_events_enabled         = true
  admin_events_details_enabled = false

  # nutfes-disabled-user-logout ends a user's sessions the moment they are disabled (AUTH-4).
  events_listeners = ["jboss-logging", "nutfes-disabled-user-logout"]
}

locals {
  # What every client gets (AUTH-5): sub (basic), email and email_verified (email), name
  # (profile). No "roles", so no realm_access / resource_access; roles come from HR.
  client_default_scopes = ["basic", "email", "profile"]

  # Screens open to general users (参加団体 and others) besides staff. With none, the realm is the
  # MVP's: Google only, staff only, no sign-up.
  general_clients = { for id, c in var.clients : id => c if !c.staff_only }
  staff_clients   = { for id, c in var.clients : id => c if c.staff_only }
  general_users   = length(local.general_clients) > 0
}

resource "keycloak_realm" "this" {
  realm        = var.name
  enabled      = true
  display_name = var.display_name
  # themes/nutfes: says the page is NUTMEG's and leads back to the product (client home_url).
  login_theme = "nutfes"

  # Staff come only through Google (AUTH-1, AUTH-3). Once a screen is open to general users, they
  # may also sign up with an email address: Keycloak sends a link to confirm it, and the password is
  # set after that. Sign-up is refused on staff-only screens and for staff addresses
  # (nutfes-registration-policy in flows.tf). The username is always the email address.
  registration_allowed           = local.general_users
  registration_email_as_username = true
  login_with_email_allowed       = true
  duplicate_emails_allowed       = false
  reset_password_allowed         = local.general_users
  verify_email                   = local.general_users
  remember_me                    = false
  edit_username_allowed          = false
  password_policy                = var.password_policy

  dynamic "smtp_server" {
    for_each = var.smtp == null ? [] : [var.smtp]
    content {
      host              = smtp_server.value.host
      port              = smtp_server.value.port
      from              = smtp_server.value.from
      from_display_name = smtp_server.value.from_display_name
      starttls          = smtp_server.value.starttls
      ssl               = smtp_server.value.ssl

      dynamic "auth" {
        for_each = smtp_server.value.username == null ? [] : [smtp_server.value.username]
        content {
          username = auth.value
          password = var.smtp_password
        }
      }
    }
  }

  security_defenses {
    # Guessing a general user's password: 10 misses lock the account for 1 minute at first, growing
    # to 15 minutes. Temporary, so nobody can lock someone else out for good. Staff have no password.
    brute_force_detection {
      permanent_lockout                = false
      max_login_failures               = 10
      wait_increment_seconds           = 60
      max_failure_wait_seconds         = 15 * 60
      failure_reset_time_seconds       = 12 * 60 * 60
      quick_login_check_milli_seconds  = 1000
      minimum_quick_login_wait_seconds = 60
    }
  }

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

  lifecycle {
    precondition {
      condition     = !local.general_users || var.smtp != null
      error_message = "A client with staff_only = false lets people sign up, which needs smtp (the confirmation email)."
    }
    precondition {
      condition     = var.smtp == null || (var.smtp.username == null) == (var.smtp_password == null)
      error_message = "Set smtp_password together with smtp.username (or neither)."
    }
  }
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

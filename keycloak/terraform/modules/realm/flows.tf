# --- Browser login on staff-only screens: Google only (AUTH-1) ---------------------------
# An existing Keycloak session is reused; otherwise the user goes straight to Google, with no
# Keycloak page in between. The realm's default, so Keycloak's own pages (account console) too.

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

# --- Browser login on screens open to general users ---------------------------------------
# An existing session, or the login page: "Google でログイン", or an email address and a password
# (and a link to sign up). kc_idp_hint=google still goes straight to Google. Bound per client
# (clients.tf). Staff use Google here too: a staff address is sent back from the password form.

resource "keycloak_authentication_flow" "browser_general" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-browser-general"
  description = "Existing session, or the login page: Google, or email and password."
}

resource "keycloak_authentication_execution" "browser_general_cookie" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.browser_general.alias
  authenticator     = "auth-cookie"
  requirement       = "ALTERNATIVE"
  priority          = 10
}

# Without a configured default it redirects only when the product asks (kc_idp_hint).
resource "keycloak_authentication_execution" "browser_general_idp_hint" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.browser_general.alias
  authenticator     = "identity-provider-redirector"
  requirement       = "ALTERNATIVE"
  priority          = 20

  depends_on = [keycloak_authentication_execution.browser_general_cookie]
}

resource "keycloak_authentication_subflow" "browser_general_forms" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.browser_general.alias
  alias             = "nutfes-browser-general-forms"
  description       = "The login page."
  requirement       = "ALTERNATIVE"
  priority          = 30

  depends_on = [keycloak_authentication_execution.browser_general_idp_hint]
}

resource "keycloak_authentication_execution" "browser_general_password" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.browser_general_forms.alias
  authenticator     = "auth-username-password-form"
  requirement       = "REQUIRED"
  priority          = 10
}

# Even with the right password (one set by an admin or in the account console), staff go back to
# the login page with "use Google" (AUTH-1).
resource "keycloak_authentication_execution" "browser_general_staff_google_only" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.browser_general_forms.alias
  authenticator     = "nutfes-staff-google-only"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.browser_general_password]
}

resource "keycloak_authentication_execution_config" "browser_general_staff_google_only" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.browser_general_staff_google_only.id
  alias        = "nutfes-staff-google-only-login"
  config = {
    emailPattern = var.email_pattern
  }
}

# --- First login through Google (AUTH-2, AUTH-3) -----------------------------------------
# The address check runs before anything is created: on a staff-only screen nobody but staff gets
# an account, so a refused person leaves nothing behind. Then the account is created without asking
# for anything. If an account with the same address exists already (someone who signed up with a
# password), it is linked only after Keycloak emails that address and the link is opened: never
# automatically, since anyone could have signed up with someone else's address.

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
    staffGroup   = "/${var.staff_group}"
  }
}

resource "keycloak_authentication_subflow" "first_broker_create_or_link" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.first_broker_login.alias
  alias             = "nutfes-first-broker-login-create-or-link"
  description       = "A new account, or the existing one with the same address."
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.first_broker_email_policy]
}

resource "keycloak_authentication_execution" "first_broker_create_user" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.first_broker_create_or_link.alias
  authenticator     = "idp-create-user-if-unique"
  requirement       = "ALTERNATIVE"
  priority          = 10
}

resource "keycloak_authentication_subflow" "first_broker_link" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.first_broker_create_or_link.alias
  alias             = "nutfes-first-broker-login-link"
  description       = "Link the existing account after confirming by email."
  requirement       = "ALTERNATIVE"
  priority          = 20

  depends_on = [keycloak_authentication_execution.first_broker_create_user]
}

resource "keycloak_authentication_execution" "first_broker_confirm_link" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.first_broker_link.alias
  authenticator     = "idp-confirm-link"
  requirement       = "REQUIRED"
  priority          = 10
}

# Without a mail server (no screen open to general users) it cannot run, and the login fails, as
# before: such an account is one an admin made by hand.
resource "keycloak_authentication_execution" "first_broker_verify_by_email" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.first_broker_link.alias
  authenticator     = "idp-email-verification"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.first_broker_confirm_link]
}

# --- Every login through Google, the first included (AUTH-2) ----------------------------
# Google must vouch for the address each time, and staff addresses join the staff group, which
# is what lets them into staff-only screens (access.tf).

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
    staffGroup   = "/${var.staff_group}"
  }
}

# --- Sign-up with an email address (general users) ---------------------------------------
# Keycloak's registration form with one more check before anyone is created: no sign-up from a
# staff-only screen (the endpoint takes any client_id), and none with a staff address (staff use
# Google). With verify_email on, the form asks only for the address; the password is set after
# the emailed link is opened.

resource "keycloak_authentication_flow" "registration" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-registration"
  description = "Sign-up of general users, from screens open to them only."
}

resource "keycloak_authentication_subflow" "registration_form" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.registration.alias
  alias             = "nutfes-registration-form"
  provider_id       = "form-flow"
  authenticator     = "registration-page-form"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution" "registration_policy" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.registration_form.alias
  authenticator     = "nutfes-registration-policy"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution_config" "registration_policy" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.registration_policy.id
  alias        = "nutfes-registration-policy"
  config = {
    emailPattern = var.email_pattern
  }
}

resource "keycloak_authentication_execution" "registration_user_creation" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.registration_form.alias
  authenticator     = "registration-user-creation"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.registration_policy]
}

resource "keycloak_authentication_execution" "registration_password" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_subflow.registration_form.alias
  authenticator     = "registration-password-action"
  requirement       = "REQUIRED"
  priority          = 50

  depends_on = [keycloak_authentication_execution.registration_user_creation]
}

# --- Forgot password (general users) ----------------------------------------------------
# Keycloak's reset flow (the address, a mail with a link, a new password; then signed in) with one
# more step: a staff address gets no mail but "use Google", whether or not the account exists, so
# staff never get a password to sign in with instead of Google.

resource "keycloak_authentication_flow" "reset_credentials" {
  realm_id    = keycloak_realm.this.id
  alias       = "nutfes-reset-credentials"
  description = "Password reset by email, except for staff addresses."
}

resource "keycloak_authentication_execution" "reset_choose_user" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.reset_credentials.alias
  authenticator     = "reset-credentials-choose-user"
  requirement       = "REQUIRED"
  priority          = 10
}

resource "keycloak_authentication_execution" "reset_staff_google_only" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.reset_credentials.alias
  authenticator     = "nutfes-staff-google-only"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.reset_choose_user]
}

resource "keycloak_authentication_execution_config" "reset_staff_google_only" {
  realm_id     = keycloak_realm.this.id
  execution_id = keycloak_authentication_execution.reset_staff_google_only.id
  alias        = "nutfes-staff-google-only-reset"
  config = {
    emailPattern = var.email_pattern
  }
}

resource "keycloak_authentication_execution" "reset_email" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.reset_credentials.alias
  authenticator     = "reset-credential-email"
  requirement       = "REQUIRED"
  priority          = 30

  depends_on = [keycloak_authentication_execution.reset_staff_google_only]
}

resource "keycloak_authentication_execution" "reset_password" {
  realm_id          = keycloak_realm.this.id
  parent_flow_alias = keycloak_authentication_flow.reset_credentials.alias
  authenticator     = "reset-password"
  requirement       = "REQUIRED"
  priority          = 40

  depends_on = [keycloak_authentication_execution.reset_email]
}

resource "keycloak_authentication_bindings" "this" {
  realm_id                = keycloak_realm.this.id
  browser_flow            = keycloak_authentication_flow.browser.alias
  first_broker_login_flow = keycloak_authentication_flow.first_broker_login.alias
  registration_flow       = keycloak_authentication_flow.registration.alias
  reset_credentials_flow  = keycloak_authentication_flow.reset_credentials.alias

  # Bind only once the flows are complete, so a half-built flow is never live.
  depends_on = [
    keycloak_authentication_execution_config.browser_google,
    keycloak_authentication_execution.first_broker_verify_by_email,
    keycloak_authentication_execution_config.first_broker_email_policy,
    keycloak_authentication_execution_config.registration_policy,
    keycloak_authentication_execution.registration_password,
    keycloak_authentication_execution_config.reset_staff_google_only,
    keycloak_authentication_execution.reset_password,
  ]
}

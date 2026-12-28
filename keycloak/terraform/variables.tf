variable "keycloak_url" {
  description = "Base URL Terraform reaches Keycloak at (directly, not through the public proxy)."
  type        = string
  default     = "http://localhost:8080"
}

variable "public_url" {
  description = "KC_HOSTNAME: the public base URL products see. Defaults to keycloak_url. Only used for outputs."
  type        = string
  default     = null
}

variable "keycloak_admin_client_id" {
  description = "Master-realm client with admin rights (KC_BOOTSTRAP_ADMIN_CLIENT_ID at first)."
  type        = string
  default     = "terraform"
}

variable "keycloak_admin_client_secret" {
  type      = string
  sensitive = true
}

variable "realm_name" {
  description = "The realm. Part of the issuer URL; changing it later breaks every product."
  type        = string
  default     = "nutfes"
}

# AUTH-8. Products follow the Keycloak session: they refresh the access token when it runs out and
# end their own session when Keycloak refuses. Users log in again when the SSO session ends.
variable "sso_session_idle_timeout" {
  description = "How long a login lasts without use."
  type        = string
  default     = "24h"
}

variable "sso_session_max_lifespan" {
  description = "How long a login lasts at most."
  type        = string
  default     = "24h"
}

variable "access_token_lifespan" {
  description = "Worst-case delay before a disabled user is locked out of a product that missed the back-channel logout."
  type        = string
  default     = "5m"
}

variable "email_pattern" {
  description = <<-EOT
    Java regex of a staff (実行委員) address, matched against the whole Google address, ignoring
    case (AUTH-2). Staff get an account from any screen and join staff_group; anyone else only from
    a screen with staff_only = false. The default is the Firebase PoC's rule: any address ending in
    .nutfes@gmail.com. To require the two-digit entry year, use
    "^\\d{2}\\.[^@\\s]+\\.nutfes@gmail\\.com$".
  EOT
  type        = string
  default     = "^[^@\\s]+\\.nutfes@gmail\\.com$"
}

variable "staff_group" {
  description = <<-EOT
    The group that gets into staff-only screens. Staff addresses (email_pattern) join it on every
    Google login; until HR fills it, that is the only way in. scripts/disable-users.py works on it.
  EOT
  type        = string
  default     = "実行委員"
}

variable "password_policy" {
  description = "For general users who sign up with a password (staff use Google and have none)."
  type        = string
  default     = "length(12) and notUsername and notEmail"
}

variable "smtp" {
  description = <<-EOT
    Mail server for sign-up confirmation, linking an existing account and password reset. Required
    once a client has staff_only = false. The password goes in smtp_password. E.g. Gmail:
    { host = "smtp.gmail.com", from = "…@gmail.com", username = "…@gmail.com" } with an app password.
  EOT
  type = object({
    host              = string
    port              = optional(number, 587)
    from              = string
    from_display_name = optional(string, "NUTMEG 共通認証基盤")
    username          = optional(string)
    starttls          = optional(bool, true)
    ssl               = optional(bool, false)
  })
  default = null
}

variable "smtp_password" {
  description = "Password of smtp.username (for Gmail, an app password). Kept in the state, like the Google client secret."
  type        = string
  sensitive   = true
  default     = null
}

variable "google_client_id" {
  description = "OAuth client ID from Google Cloud (a Web application client)."
  type        = string
  default     = null
}

variable "google_client_secret" {
  type      = string
  sensitive = true
  default   = null
}

variable "mock_upstream" {
  description = <<-EOT
    TESTS ONLY. Puts an arbitrary OIDC provider (another Keycloak realm) in Google's place, under
    the same alias, so the whole login can be exercised without Google. Refused unless
    keycloak_url is localhost.
  EOT
  type = object({
    issuer        = string
    client_id     = string
    client_secret = string
  })
  # Not sensitive: it decides count, and its secret is a throwaway test value.
  default = null
}

variable "clients" {
  description = <<-EOT
    One OIDC client per product screen (AUTH-6), keyed by client_id. All share the realm, so a
    person logged in on one screen opens the others without logging in again, as the same
    account. Screens are for staff only unless staff_only = false. "confidential" for products with a server (needs an entry in client_secrets),
    "public" for browser-only ones. URIs are matched exactly; wildcards are rejected.
  EOT
  type = map(object({
    name                      = string
    description               = optional(string, "")
    type                      = string
    redirect_uris             = list(string)
    post_logout_redirect_uris = optional(list(string), [])
    web_origins               = optional(list(string), [])
    backchannel_logout_url    = optional(string, "")
    # Where "back to …" on Keycloak's error pages (refused address, disabled account) leads.
    home_url = optional(string, "")
    # true: only staff_group gets in, straight through Google. false: general users too; the login
    # page offers Google and an email address with a password, and sign-up (needs smtp).
    staff_only = optional(bool, true)
  }))
  default = {}

  validation {
    condition     = alltrue([for c in values(var.clients) : contains(["confidential", "public"], c.type)])
    error_message = "Each client's type must be \"confidential\" or \"public\"."
  }
  validation {
    condition     = alltrue([for c in values(var.clients) : length(c.redirect_uris) > 0])
    error_message = "Each client needs at least one redirect URI."
  }
  validation {
    condition = alltrue([
      for c in values(var.clients) : alltrue([
        for u in concat(c.redirect_uris, c.post_logout_redirect_uris, c.web_origins) : !strcontains(u, "*")
      ])
    ])
    error_message = "Redirect URIs, post-logout redirect URIs and web origins must not contain wildcards."
  }
  validation {
    condition     = alltrue([for c in values(var.clients) : c.home_url == "" || can(regex("^https?://[^*\\s]+$", c.home_url))])
    error_message = "home_url must be an http(s) URL without wildcards."
  }
}

variable "client_secrets" {
  description = "client_secret of each confidential client, keyed by client_id. Never put these in a file in git."
  type        = map(string)
  sensitive   = true
  default     = {}

  validation {
    condition     = alltrue([for s in values(var.client_secrets) : length(s) >= 32])
    error_message = "Client secrets must be at least 32 characters (openssl rand -base64 32)."
  }
}

# --- Master realm (administrators and Terraform itself) ----------------------------------

variable "terraform_client_id" {
  description = "Permanent master-realm client Terraform uses once the bootstrap one is retired."
  type        = string
  default     = "nutmeg-terraform"

  validation {
    condition     = var.terraform_client_id != "terraform"
    error_message = "\"terraform\" is the bootstrap client's name (KC_BOOTSTRAP_ADMIN_CLIENT_ID); pick another."
  }
}

variable "terraform_client_secret" {
  description = "Secret of terraform_client_id (TF_VAR_terraform_client_secret, >= 32 random characters). null: not created."
  type        = string
  sensitive   = true
  default     = null

  validation {
    condition     = var.terraform_client_secret == null || length(coalesce(var.terraform_client_secret, "")) >= 32
    error_message = "terraform_client_secret must be at least 32 characters."
  }
}

variable "admins" {
  description = <<-EOT
    Permanent administrators of Keycloak, keyed by username. Each logs in to the admin console with
    a password and TOTP.
  EOT
  type = map(object({
    email      = string
    first_name = string
    last_name  = string
  }))
  default = {}

  validation {
    condition     = !contains(keys(var.admins), "admin")
    error_message = "\"admin\" is the bootstrap administrator's name (KC_BOOTSTRAP_ADMIN_USERNAME); pick another."
  }
}

variable "admin_initial_passwords" {
  description = <<-EOT
    One-time password per admin (TF_VAR_admin_initial_passwords), changed at the first login. Only
    needed in the apply that creates the admin; otherwise leave it out (it changes nothing then).
  EOT
  type        = map(string)
  sensitive   = true
  default     = {}
}

variable "admin_session_idle_timeout" {
  description = "How long the admin console stays logged in without use."
  type        = string
  default     = "30m"
}

variable "admin_session_max_lifespan" {
  description = "How long the admin console stays logged in at most."
  type        = string
  default     = "10h"
}

variable "name" {
  description = "Realm name. Part of the issuer URL; changing it later breaks every product."
  type        = string
}

variable "display_name" {
  type = string
}

variable "email_pattern" {
  description = <<-EOT
    Java regex of a staff (実行委員) address, matched against the whole address, ignoring case
    (AUTH-2). Staff get an account from any screen and join staff_group on every Google login;
    anyone else only from a screen open to general users. Google must also say the address is
    verified, whatever the pattern.
  EOT
  type        = string
}

variable "staff_group" {
  description = "Group holding the restricted-access roles of the staff-only clients. Staff addresses join it on login."
  type        = string
}

variable "password_policy" {
  description = "Passwords of general users who sign up (staff use Google and have none)."
  type        = string
}

variable "smtp" {
  description = "Mail server for sign-up confirmation and password reset. Required once a client is open to general users."
  type = object({
    host              = string
    port              = number
    from              = string
    from_display_name = string
    username          = string
    starttls          = bool
    ssl               = bool
  })
  default = null
}

variable "smtp_password" {
  type      = string
  sensitive = true
  default   = null
}

variable "google_client_id" {
  type    = string
  default = null
}

variable "google_client_secret" {
  type      = string
  sensitive = true
  default   = null
}

variable "mock_upstream" {
  description = "TESTS ONLY. See the root variable of the same name."
  type = object({
    issuer        = string
    client_id     = string
    client_secret = string
  })
  default = null
}

variable "keycloak_url" {
  description = "Only used to refuse mock_upstream anywhere but localhost."
  type        = string
}

variable "clients" {
  description = "This realm's clients, keyed by client_id (validated by the root module)."
  type = map(object({
    name                      = string
    description               = string
    type                      = string
    redirect_uris             = list(string)
    post_logout_redirect_uris = list(string)
    web_origins               = list(string)
    backchannel_logout_url    = string
    home_url                  = string
    staff_only                = bool
  }))
  default = {}
}

variable "client_secrets" {
  type      = map(string)
  sensitive = true
  default   = {}
}

variable "sso_session_idle_timeout" {
  description = "AUTH-8: how long a Keycloak login lasts without use."
  type        = string
}

variable "sso_session_max_lifespan" {
  description = "AUTH-8: how long a Keycloak login lasts at most."
  type        = string
}

variable "access_token_lifespan" {
  description = "AUTH-8: products refresh after this; the worst-case delay before a disabled user is locked out."
  type        = string
}

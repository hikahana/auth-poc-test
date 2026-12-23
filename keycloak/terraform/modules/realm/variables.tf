variable "name" {
  description = "Realm name. Part of the issuer URL; changing it later breaks every product."
  type        = string
}

variable "display_name" {
  type = string
}

variable "email_pattern" {
  description = <<-EOT
    Java regex the whole Google address must match, ignoring case (AUTH-2), checked on the first
    and every later login. Google must also say the address is verified, whatever the pattern.
  EOT
  type        = string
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

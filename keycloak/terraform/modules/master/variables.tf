variable "terraform_client_id" {
  description = "Permanent master-realm service-account client Terraform switches to (replaces the bootstrap one)."
  type        = string
}

variable "terraform_client_secret" {
  description = "Its secret. null: the client is not created (local stacks that keep the bootstrap client)."
  type        = string
  sensitive   = true
  default     = null
}

variable "admins" {
  description = "Permanent administrators (master realm users with the admin role), keyed by username."
  type = map(object({
    email      = string
    first_name = string
    last_name  = string
  }))
}

variable "admin_initial_passwords" {
  description = "One-time password per admin username: only needed when the admin is created."
  type        = map(string)
  sensitive   = true
}

variable "sso_session_idle_timeout" {
  type = string
}

variable "sso_session_max_lifespan" {
  type = string
}

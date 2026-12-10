locals {
  # Keycloak builds its URLs from KC_HOSTNAME, which is not necessarily the URL Terraform uses.
  base_url = trimsuffix(coalesce(var.public_url, var.keycloak_url), "/")
  issuer   = "${local.base_url}/realms/${module.nutfes.name}"
}

output "issuer" {
  description = "Give every product this issuer. Accounts are keyed on (iss, sub)."
  value       = local.issuer
}

output "discovery_url" {
  value = "${local.issuer}/.well-known/openid-configuration"
}

output "google_redirect_uri" {
  description = "Register as an authorized redirect URI of the Google OAuth client."
  value       = "${local.issuer}/broker/${module.nutfes.google_alias}/endpoint"
}

output "clients" {
  description = "Type of each client."
  value       = { for id, c in var.clients : id => c.type }
}

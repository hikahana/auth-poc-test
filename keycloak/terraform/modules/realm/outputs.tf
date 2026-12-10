output "name" {
  value = keycloak_realm.this.realm
}

output "google_alias" {
  value = local.google_alias
}

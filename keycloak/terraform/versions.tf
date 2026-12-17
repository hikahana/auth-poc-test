terraform {
  # 1.11+ for write-only arguments (client secrets that never reach the state).
  required_version = ">= 1.11"

  required_providers {
    keycloak = {
      # Maintained by the Keycloak project (formerly mrparkers/keycloak).
      source  = "keycloak/keycloak"
      version = "5.10.0"
    }
  }

  # Where the state lives is undecided (spec §10). Until then it stays local
  # (terraform.tfstate, git-ignored). It contains the Google client secret, so do not
  # put it on a shared drive; move it with `terraform init -migrate-state` once decided.
}

provider "keycloak" {
  url           = var.keycloak_url
  realm         = "master"
  client_id     = var.keycloak_admin_client_id
  client_secret = var.keycloak_admin_client_secret
}

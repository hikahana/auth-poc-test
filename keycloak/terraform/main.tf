# One realm (spec §4): one person is one Keycloak account, whichever product or screen they open.
# Staff (….nutfes@gmail.com, 実行委員) come through Google, and their accounts are created on first
# login (AUTH-2, AUTH-3); disabling ends every session. Every product screen is a client of this
# realm, for staff only unless staff_only = false: then general users (参加団体 and others) get in
# too, through Google or by signing up with an email address.

locals {
  # Fill the optional fields so the module gets one object type.
  clients = {
    for id, c in var.clients : id => {
      name                      = c.name
      description               = c.description
      type                      = c.type
      redirect_uris             = c.redirect_uris
      post_logout_redirect_uris = c.post_logout_redirect_uris
      web_origins               = c.web_origins
      backchannel_logout_url    = c.backchannel_logout_url
      home_url                  = c.home_url
      staff_only                = c.staff_only
    }
  }
}

module "nutfes" {
  source = "./modules/realm"

  name          = var.realm_name
  display_name  = "NUTMEG 共通認証基盤"
  email_pattern = var.email_pattern
  staff_group   = var.staff_group

  password_policy = var.password_policy
  smtp            = var.smtp
  smtp_password   = var.smtp_password

  google_client_id     = var.google_client_id
  google_client_secret = var.google_client_secret
  mock_upstream        = var.mock_upstream
  keycloak_url         = var.keycloak_url

  clients        = local.clients
  client_secrets = var.client_secrets

  sso_session_idle_timeout = var.sso_session_idle_timeout
  sso_session_max_lifespan = var.sso_session_max_lifespan
  access_token_lifespan    = var.access_token_lifespan
}

# Keycloak creates the master realm itself; take it over instead of creating it.
import {
  to = module.master.keycloak_realm.master
  id = "master"
}

module "master" {
  source = "./modules/master"

  terraform_client_id     = var.terraform_client_id
  terraform_client_secret = var.terraform_client_secret
  admins                  = var.admins
  admin_initial_passwords = var.admin_initial_passwords

  sso_session_idle_timeout = var.admin_session_idle_timeout
  sso_session_max_lifespan = var.admin_session_max_lifespan
}

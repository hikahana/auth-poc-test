# E2E only. mock_upstream, keycloak_admin_client_secret, client_secrets and smtp_password come
# from test/e2e.sh.
keycloak_url = "http://localhost:18080"

clients = {
  "e2e-confidential" = {
    name                      = "E2E confidential"
    type                      = "confidential"
    redirect_uris             = ["http://localhost:9999/callback"]
    post_logout_redirect_uris = ["http://localhost:9999/logged-out"]
    backchannel_logout_url    = "http://host.docker.internal:9999/backchannel-logout"
    home_url                  = "http://localhost:9999/"
  }
  # Open to general users (staff_only = false): Google or email and password, and sign-up.
  "e2e-general" = {
    name                      = "E2E general"
    type                      = "confidential"
    redirect_uris             = ["http://localhost:9999/general-callback"]
    post_logout_redirect_uris = ["http://localhost:9999/general-logged-out"]
    home_url                  = "http://localhost:9999/general"
    staff_only                = false
  }
  "e2e-public" = {
    name                      = "E2E public"
    type                      = "public"
    redirect_uris             = ["http://localhost:9999/spa-callback"]
    post_logout_redirect_uris = ["http://localhost:9999/spa-logged-out"]
    web_origins               = ["http://localhost:9999"]
  }
}

# A permanent administrator (module master). The one-time password comes from test/e2e.sh.
admins = {
  "e2e-admin" = {
    email      = "e2e-admin@example.org"
    first_name = "E2E"
    last_name  = "Admin"
  }
}

# Mailpit (test/compose.e2e.yaml), with a login like Gmail's.
smtp = {
  host     = "mailpit"
  port     = 1025
  from     = "nutmeg-auth@example.org"
  username = "e2e"
  starttls = false
}

# Who gets into a staff-only screen: members of the staff group (実行委員) only, by
# keycloak-restrict-client-auth (Dockerfile). A client with a client role named "restricted-access"
# admits only holders of that role, and the staff group holds the role of every staff-only client.
# Checked at the end of every login, whatever the path (Google, single sign-on, password), and on
# every token refresh, so someone taken out of the group loses access at their next refresh.
#
# Getting an account at all is decided earlier, by nutfes-email-policy (flows.tf): on a staff-only
# screen, nobody but staff gets one. The role is never put in tokens (full_scope_allowed = false).

resource "keycloak_group" "staff" {
  realm_id = keycloak_realm.this.id
  name     = var.staff_group
}

resource "keycloak_role" "restricted_access" {
  for_each = local.staff_clients

  realm_id    = keycloak_realm.this.id
  client_id   = keycloak_openid_client.product[each.key].id
  name        = "restricted-access"
  description = "Only holders may log in (keycloak-restrict-client-auth). Held by the ${var.staff_group} group."
}

resource "keycloak_group_roles" "staff" {
  realm_id = keycloak_realm.this.id
  group_id = keycloak_group.staff.id
  role_ids = [for r in keycloak_role.restricted_access : r.id]
}

# Registered by the extension on startup; managed here for its error page, which says no more
# than a refused address sees (AUTH-2). Last, after other required actions.
resource "keycloak_required_action" "restrict_client_auth" {
  realm_id = keycloak_realm.this.id
  alias    = "restrict-client-auth-enforce"
  name     = "Restrict user authentication on clients"
  enabled  = true
  priority = 1000
  config = {
    restrictClientAuthErrorMessage = "nutfesEmailRefused"
  }
}

# The same check whenever tokens are issued, refresh included.
resource "keycloak_realm_client_policy_profile" "restrict_client_auth" {
  realm_id    = keycloak_realm.this.id
  name        = "nutfes-restrict-client-auth"
  description = "Refuse tokens for staff-only clients to anyone without their restricted-access role."

  executor {
    name = "restrict-client-auth-enforce"
  }
}

resource "keycloak_realm_client_policy_profile_policy" "restrict_client_auth" {
  realm_id    = keycloak_realm.this.id
  name        = "nutfes-restrict-client-auth"
  description = "Every client: restricted ones are checked, the others pass."
  profiles    = [keycloak_realm_client_policy_profile.restrict_client_auth.name]

  condition {
    name = "any-client"
  }
}

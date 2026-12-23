#!/usr/bin/env bash
# Starts everything for a local check of the GM2 mock, logging in with the real Google:
#   1. Keycloak + PostgreSQL (compose project nutmeg-auth-dev, http://localhost:8180)
#   2. Terraform (workspace gm2-mock): the nutfes realm with the GM2 clients gm2-admin and gm2-user
#   3. the GM2 mock (http://localhost:3100)
# Google OAuth client (the one the Firebase PoC uses), from the repository's .env (git-ignored):
#   GOOGLE_OAUTH_CLIENT_ID=...       GOOGLE_OAUTH_CLIENT_SECRET=GOCSPX-...
# or from the environment (GOOGLE_OAUTH_CLIENT_ID / GOOGLE_CLIENT_SECRET), which wins.
#   examples/gm2-mock/dev-up.sh
#   examples/gm2-mock/dev-down.sh [--purge]
# Register the redirect URI printed at the end on that client in Google Cloud.
# Other secrets are generated once into .dev.env / .gm2.env and reused, so the database survives restarts.
# (test.sh runs this with GM2MOCK_* set: a second stack with the mock Google; see _env.sh.)
set -euo pipefail
# shellcheck source=_env.sh
. "$(cd "$(dirname "$0")" && pwd)/_env.sh"
cd "$kc_dir"

kc_url="http://localhost:$kc_port"
app_url="http://localhost:$gm2_port"

if [ "$google_upstream" = google ]; then
  repo_env="$kc_dir/../.env"
  # Reads KEY from the repository's .env without sourcing the whole file.
  from_repo_env() {
    [ -f "$repo_env" ] || return 0
    sed -n "s/^$1=//p" "$repo_env" | tail -n 1 | tr -d '"\r '
  }
  google_client_id="${GOOGLE_OAUTH_CLIENT_ID:-$(from_repo_env GOOGLE_OAUTH_CLIENT_ID)}"
  google_client_secret="${GOOGLE_CLIENT_SECRET:-$(from_repo_env GOOGLE_OAUTH_CLIENT_SECRET)}"
  google_client_secret="${google_client_secret:-$(from_repo_env GOOGLE_CLIENT_SECRET)}"
  if [ -z "$google_client_id" ]; then
    echo "FAIL: GOOGLE_OAUTH_CLIENT_ID is not set (looked in the environment and $repo_env)" >&2
    exit 1
  fi
  if [ -z "$google_client_secret" ]; then
    echo "FAIL: no Google client secret. Put GOOGLE_OAUTH_CLIENT_SECRET=... in $repo_env, or:" >&2
    echo "  read -rs GOOGLE_CLIENT_SECRET && export GOOGLE_CLIENT_SECRET" >&2
    exit 1
  fi
fi

if [ ! -f "$stack_env" ]; then
  mkdir -p "$state_dir"
  umask 077
  {
    echo "POSTGRES_PASSWORD=$(openssl rand -hex 24)"
    echo "KC_BOOTSTRAP_ADMIN_PASSWORD=$(openssl rand -hex 24)"
    echo "KC_BOOTSTRAP_ADMIN_CLIENT_SECRET=$(openssl rand -hex 24)"
    echo "GM2_ADMIN_CLIENT_SECRET=$(openssl rand -hex 32)"
    echo "GM2_USER_CLIENT_SECRET=$(openssl rand -hex 32)"
    echo "MOCK_GOOGLE_CLIENT_SECRET=$(openssl rand -hex 32)"
  } >"$stack_env"
fi
set -a
# shellcheck disable=SC1090
. "$stack_env"
set +a
umask 077
printf 'GM2_ADMIN_CLIENT_SECRET=%s\nGM2_USER_CLIENT_SECRET=%s\n' \
  "$GM2_ADMIN_CLIENT_SECRET" "$GM2_USER_CLIENT_SECRET" >"$gm2_env"

export KC_HOSTNAME=$kc_url
export KC_BOOTSTRAP_ADMIN_USERNAME=admin
export KC_BOOTSTRAP_ADMIN_CLIENT_ID=terraform

echo "== Keycloak (project $auth_project, $kc_url)"
"${kc_compose[@]}" up -d --build --wait

# On a new database Keycloak answers 503 ("Bootstrap in progress") until the admin client exists.
echo "== waiting for the admin client"
for _ in $(seq 1 300); do
  code="$(curl -s -o /dev/null -w '%{http_code}' -d grant_type=client_credentials \
    -d "client_id=$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --data-urlencode "client_secret=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" \
    "$kc_url/realms/master/protocol/openid-connect/token" || true)"
  [ "$code" = 200 ] && break
  sleep 1
done
[ "$code" = 200 ] || { echo "FAIL: Keycloak admin client not ready (HTTP $code)"; exit 1; }

export TF_VAR_keycloak_admin_client_secret=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET
if [ "$google_upstream" = mock ]; then
  echo "== mock Google (realm mock-google)"
  E2E_KC_URL=$kc_url E2E_ADMIN_CLIENT_ID=$KC_BOOTSTRAP_ADMIN_CLIENT_ID \
    E2E_ADMIN_CLIENT_SECRET=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET E2E_MOCK_CLIENT_SECRET=$MOCK_GOOGLE_CLIENT_SECRET \
    python3 -I test/e2e.py setup-mock
  export TF_VAR_mock_upstream="{\"issuer\":\"$kc_url/realms/mock-google\",\"client_id\":\"nutfes-broker\",\"client_secret\":\"$MOCK_GOOGLE_CLIENT_SECRET\"}"
else
  export TF_VAR_google_client_id=$google_client_id
  export TF_VAR_google_client_secret=$google_client_secret
fi

# Both GM2 screens are clients of the one realm. The admin screen registers a back-channel
# logout; the user screen deliberately does not, to show the other path of AUTH-8: its session
# still ends, at the next refresh (within the 5-minute access token).
export TF_VAR_keycloak_url=$kc_url
export TF_VAR_clients="{
  \"gm2-admin\": {\"name\": \"Group Manager 管理画面 (mock)\", \"type\": \"confidential\",
    \"home_url\": \"$app_url/\",
    \"redirect_uris\": [\"$app_url/auth/admin/callback\"],
    \"post_logout_redirect_uris\": [\"$app_url/auth/admin/logged_out\"],
    \"backchannel_logout_url\": \"http://gm2-mock:3000/auth/admin/backchannel_logout\"},
  \"gm2-user\": {\"name\": \"Group Manager ユーザー画面 (mock)\", \"type\": \"confidential\",
    \"home_url\": \"$app_url/\",
    \"redirect_uris\": [\"$app_url/auth/user/callback\"],
    \"post_logout_redirect_uris\": [\"$app_url/auth/user/logged_out\"]}
}"
export TF_VAR_client_secrets="{\"gm2-admin\":\"$GM2_ADMIN_CLIENT_SECRET\",\"gm2-user\":\"$GM2_USER_CLIENT_SECRET\"}"

echo "== Terraform (workspace $tf_workspace)"
scripts/terraform.sh init -input=false >/dev/null
scripts/terraform.sh workspace new "$tf_workspace" >/dev/null 2>&1 || true
# "workspace new" also selects it, and that is saved; leave the default selected for anyone running
# Terraform by hand here (production), and pick ours through TF_WORKSPACE instead.
scripts/terraform.sh workspace select default >/dev/null
export TF_WORKSPACE=$tf_workspace
[ "$(scripts/terraform.sh workspace show)" = "$tf_workspace" ] || { echo "FAIL: not in the $tf_workspace workspace"; exit 1; }
# Our values only: a production terraform/terraform.tfvars in this checkout must not be loaded.
export TF_ISOLATE_VARS=1
scripts/terraform.sh apply -input=false -auto-approve >/dev/null
echo "  applied"

echo "== GM2 mock (project $gm2_project, $app_url)"
"${gm2_compose[@]}" up -d --build --force-recreate
for _ in $(seq 1 60); do
  curl -fsS -o /dev/null "$app_url/" 2>/dev/null && break
  sleep 1
done
curl -fsS -o /dev/null "$app_url/" || { echo "FAIL: GM2 mock did not start"; exit 1; }

cat <<EOF

ready
  GM2 mock         $app_url   (管理画面 /admin, ユーザー画面 /user)
  Keycloak admin   $kc_url/admin/   (admin / KC_BOOTSTRAP_ADMIN_PASSWORD in $stack_env)
EOF
if [ "$google_upstream" = google ]; then
  cat <<EOF

Authorized redirect URI that must be on the Google OAuth client:
  $kc_url/realms/nutfes/broker/google/endpoint

MVP: only ….nutfes@gmail.com gets in, on both screens, as one account.
EOF
fi

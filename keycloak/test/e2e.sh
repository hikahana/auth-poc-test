#!/usr/bin/env bash
# Builds and starts an isolated stack (project nutmeg-auth-e2e, port 18080, fresh database),
# applies the Terraform config with a mock Google, and runs test/e2e.py against it.
#   test/e2e.sh          # leaves the stack running for a look at http://localhost:18080
#   test/e2e.sh --down   # removes it afterwards
set -euo pipefail
cd "$(dirname "$0")/.."

project=nutmeg-auth-e2e
plan_out=$(mktemp)
trap 'rm -f "$plan_out"' EXIT
compose=(docker compose -p "$project" -f compose.yaml -f test/compose.e2e.yaml)

POSTGRES_PASSWORD=e2e-$(openssl rand -hex 16)
KC_BOOTSTRAP_ADMIN_PASSWORD=e2e-$(openssl rand -hex 16)
export KC_BOOTSTRAP_ADMIN_CLIENT_ID=terraform
KC_BOOTSTRAP_ADMIN_CLIENT_SECRET=e2e-$(openssl rand -hex 16)
export KC_HOSTNAME=http://localhost:18080

export E2E_KC_URL=$KC_HOSTNAME
export E2E_ADMIN_CLIENT_ID=$KC_BOOTSTRAP_ADMIN_CLIENT_ID
export E2E_ADMIN_CLIENT_SECRET=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET
E2E_MOCK_CLIENT_SECRET=$(openssl rand -hex 32)
E2E_CONFIDENTIAL_SECRET=$(openssl rand -hex 32)
E2E_GENERAL_SECRET=$(openssl rand -hex 32)
E2E_SMTP_PASSWORD=e2e-$(openssl rand -hex 8)
export E2E_MAILPIT_URL=http://localhost:18025
# The permanent Terraform client and administrator (module master) that replace the bootstrap ones.
export E2E_TERRAFORM_CLIENT_ID=nutmeg-terraform
E2E_TERRAFORM_CLIENT_SECRET=$(openssl rand -hex 32)
export E2E_ADMIN_USERNAME=e2e-admin
E2E_ADMIN_PASSWORD=e2e-$(openssl rand -hex 16)
# Assigned first, exported here: "export X=$(...)" would hide a failing openssl from set -e.
export POSTGRES_PASSWORD KC_BOOTSTRAP_ADMIN_PASSWORD KC_BOOTSTRAP_ADMIN_CLIENT_SECRET E2E_MOCK_CLIENT_SECRET E2E_CONFIDENTIAL_SECRET E2E_GENERAL_SECRET E2E_SMTP_PASSWORD E2E_TERRAFORM_CLIENT_SECRET E2E_ADMIN_PASSWORD

echo "== starting a fresh stack"
"${compose[@]}" down -v --remove-orphans >/dev/null 2>&1 || true
"${compose[@]}" up -d --build --wait

echo "== mock Google"
python3 -I test/e2e.py setup-mock

echo "== terraform apply (workspace e2e)"
rm -rf terraform/terraform.tfstate.d/e2e
scripts/terraform.sh init -input=false >/dev/null
scripts/terraform.sh workspace new e2e >/dev/null 2>&1 || true
scripts/terraform.sh workspace select default >/dev/null
export TF_WORKSPACE=e2e
# Never touch the default workspace's (real) state from here.
[ "$(scripts/terraform.sh workspace show)" = e2e ] || { echo "FAIL: not in the e2e workspace"; exit 1; }
# Only test/e2e.tfvars and TF_VAR_*: a production terraform/terraform.tfvars must not be loaded.
export TF_ISOLATE_VARS=1
export TF_VAR_keycloak_admin_client_secret=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET
export TF_VAR_mock_upstream="{\"issuer\":\"$KC_HOSTNAME/realms/mock-google\",\"client_id\":\"nutfes-broker\",\"client_secret\":\"$E2E_MOCK_CLIENT_SECRET\"}"
export TF_VAR_client_secrets="{\"e2e-confidential\":\"$E2E_CONFIDENTIAL_SECRET\",\"e2e-general\":\"$E2E_GENERAL_SECRET\"}"
export TF_VAR_smtp_password=$E2E_SMTP_PASSWORD
export TF_VAR_terraform_client_secret=$E2E_TERRAFORM_CLIENT_SECRET
export TF_VAR_admin_initial_passwords="{\"$E2E_ADMIN_USERNAME\":\"$E2E_ADMIN_PASSWORD\"}"
scripts/terraform.sh apply -input=false -auto-approve -var-file=../test/e2e.tfvars

echo "== terraform plan shows no drift"
set +e
scripts/terraform.sh plan -input=false -detailed-exitcode -var-file=../test/e2e.tfvars >"$plan_out" 2>&1
plan_status=$?
set -e
if [ "$plan_status" -ne 0 ]; then
  cat "$plan_out"
  echo "FAIL: plan after apply is not empty (exit $plan_status)"
  exit 1
fi
echo "  PASS  no changes"

echo "== switch Terraform to its permanent client and retire the bootstrap admin"
export TF_VAR_keycloak_admin_client_id=$E2E_TERRAFORM_CLIENT_ID
export TF_VAR_keycloak_admin_client_secret=$E2E_TERRAFORM_CLIENT_SECRET
export TF_VAR_keycloak_url=$KC_HOSTNAME
# A routine apply has no admin passwords: they are only for creating an admin or a reset.
unset TF_VAR_admin_initial_passwords
set +e
scripts/terraform.sh plan -input=false -detailed-exitcode -var-file=../test/e2e.tfvars >"$plan_out" 2>&1
plan_status=$?
set -e
if [ "$plan_status" -ne 0 ]; then
  cat "$plan_out"
  echo "FAIL: plan with the permanent client is not empty (exit $plan_status)"
  exit 1
fi
echo "  PASS  the permanent client plans with no changes (and without the admin passwords)"
python3 -I scripts/retire-bootstrap-admin.py | sed 's/^/  /'
python3 -I scripts/retire-bootstrap-admin.py --yes | sed 's/^/  /'
code="$(curl -s -o /dev/null -w '%{http_code}' -d grant_type=client_credentials \
  -d "client_id=$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --data-urlencode "client_secret=$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" \
  "$KC_HOSTNAME/realms/master/protocol/openid-connect/token")"
if [ "$code" = 200 ]; then echo "FAIL: the bootstrap client still logs in"; exit 1; fi
echo "  PASS  the bootstrap client is gone (HTTP $code)"
# Nor does a different one: an existing admin's password is theirs.
other_password=other-$(openssl rand -hex 16)
export TF_VAR_admin_initial_passwords="{\"$E2E_ADMIN_USERNAME\":\"$other_password\"}"
set +e
scripts/terraform.sh plan -input=false -detailed-exitcode -var-file=../test/e2e.tfvars >"$plan_out" 2>&1
plan_status=$?
set -e
if [ "$plan_status" -ne 0 ]; then
  cat "$plan_out"
  echo "FAIL: plan after retiring the bootstrap admin is not empty (exit $plan_status)"
  exit 1
fi
echo "  PASS  and Terraform still plans with no changes (even given another admin password)"
export E2E_ADMIN_CLIENT_ID=$E2E_TERRAFORM_CLIENT_ID
export E2E_ADMIN_CLIENT_SECRET=$E2E_TERRAFORM_CLIENT_SECRET

echo "== terraform rejects a wildcard redirect URI"
if scripts/terraform.sh plan -input=false -var-file=../test/e2e.tfvars \
    -var 'clients={"x"={name="x",type="public",redirect_uris=["http://localhost:9999/*"]}}' >"$plan_out" 2>&1; then
  echo "FAIL: wildcard accepted"; exit 1
fi
# Terraform wraps long messages, so look for the start only.
if grep -q "must not contain" "$plan_out"; then
  echo "  PASS  wildcard refused"
else
  cat "$plan_out"; echo "FAIL: refused for another reason"; exit 1
fi

echo "== e2e"
python3 -I test/e2e.py run

if [ "${1:-}" = "--down" ]; then
  "${compose[@]}" down -v --remove-orphans
fi

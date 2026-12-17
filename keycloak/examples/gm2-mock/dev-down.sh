#!/usr/bin/env bash
# Stops what dev-up.sh started. --purge also deletes the Keycloak database, the Terraform
# workspace and the generated secrets, so the next dev-up.sh starts from nothing.
set -euo pipefail
# shellcheck source=_env.sh
. "$(cd "$(dirname "$0")" && pwd)/_env.sh"

"${gm2_compose[@]}" down --remove-orphans
if [ "${1:-}" = "--purge" ]; then
  "${kc_compose[@]}" down -v --remove-orphans
  rm -rf "$kc_dir/terraform/terraform.tfstate.d/$tf_workspace"
  rm -f "$stack_env" "$gm2_env"
else
  "${kc_compose[@]}" down --remove-orphans
fi

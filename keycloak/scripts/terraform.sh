#!/usr/bin/env bash
# Runs Terraform (pinned version) in Docker against keycloak/terraform, so nothing needs
# installing. Uses the host network to reach Keycloak at localhost. Pass-through args:
#   scripts/terraform.sh init
#   scripts/terraform.sh plan -var-file=prod.tfvars
# TF_VAR_* in the environment are passed through (secrets go there, not in files).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
env_args=()
while IFS='=' read -r name _; do
  env_args+=(-e "$name")
done < <(env | grep -E '^TF_(VAR_[A-Za-z0-9_]+|WORKSPACE|LOG|IN_AUTOMATION|CLI_ARGS[A-Za-z0-9_]*)=' || true)
tty_args=()
[ -t 0 ] && [ -t 1 ] && tty_args=(-it)
exec docker run --rm "${tty_args[@]}" --network host \
  -u "$(id -u):$(id -g)" -e HOME=/tmp \
  "${env_args[@]}" \
  -v "$here:/work" -w /work/terraform \
  hashicorp/terraform:1.17.1@sha256:a5d5a5a892c98f60fcbfa81eac2a40fc19e7b3fa7719bccae10ff6111d22524a "$@"

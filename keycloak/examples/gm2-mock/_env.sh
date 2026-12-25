# shellcheck shell=bash disable=SC2034  # sourced: the variables are used by the scripts that source it
# Sourced by dev-up.sh, dev-down.sh and test.sh. The defaults are the local stack people use
# (real Google, ports 8180/3100). test.sh overrides them to run a second, throwaway stack with
# the mock Google next to it, so a test never touches the local stack.
mock_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
kc_dir="$(cd "$mock_dir/../.." && pwd)"

auth_project="${GM2MOCK_AUTH_PROJECT:-nutmeg-auth-dev}"     # compose project of Keycloak + PostgreSQL
gm2_project="${GM2MOCK_GM2_PROJECT:-nutmeg-gm2-mock}"       # compose project of the GM2 mock
kc_port="${GM2MOCK_KC_PORT:-8180}"
gm2_port="${GM2MOCK_GM2_PORT:-3100}"
state_dir="${GM2MOCK_STATE_DIR:-$mock_dir}"                 # where .dev.env / .gm2.env live
tf_workspace="${GM2MOCK_TF_WORKSPACE:-gm2-mock}"
google_upstream="${GM2MOCK_GOOGLE:-google}"                 # google | mock (test.sh only)

stack_env="$state_dir/.dev.env"
gm2_env="$state_dir/.gm2.env"

# Read by the compose files.
export GM2MOCK_AUTH_PROJECT="$auth_project" GM2MOCK_KC_PORT="$kc_port" GM2MOCK_GM2_PORT="$gm2_port" GM2MOCK_ENV_FILE="$gm2_env"

kc_compose=(docker compose -p "$auth_project" -f "$kc_dir/compose.yaml" -f "$mock_dir/compose.keycloak.yaml")
gm2_compose=(docker compose -p "$gm2_project" -f "$mock_dir/compose.yaml")

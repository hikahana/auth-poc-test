#!/usr/bin/env bash
# Automatic check of the GM2 mock against Keycloak, with the mock Google instead of the real one.
# Runs its own throwaway stack (Keycloak :18180, GM2 :13100, fresh database) next to the local one
# from dev-up.sh, which it never touches, and removes it afterwards.
#   examples/gm2-mock/test.sh            # check.py (including a Keycloak stop/start), then GM2's own tests
#   examples/gm2-mock/test.sh --keep     # leave the test stack running for a look
set -euo pipefail
mock_dir="$(cd "$(dirname "$0")" && pwd)"

export GM2MOCK_AUTH_PROJECT=nutmeg-auth-gm2test
export GM2MOCK_GM2_PROJECT=nutmeg-gm2-mock-test
export GM2MOCK_KC_PORT=18180
export GM2MOCK_GM2_PORT=13100
export GM2MOCK_TF_WORKSPACE=gm2-mock-test
export GM2MOCK_GOOGLE=mock
GM2MOCK_STATE_DIR="$(mktemp -d)"
export GM2MOCK_STATE_DIR

cleanup() {
  if [ "${1:-}" != --keep ]; then
    "$mock_dir/dev-down.sh" --purge >/dev/null 2>&1 || true
    rm -rf "$GM2MOCK_STATE_DIR"
  fi
}
trap 'cleanup "${1:-}"' EXIT

# Start from nothing, even if an earlier run was interrupted.
"$mock_dir/dev-down.sh" --purge >/dev/null 2>&1 || true
"$mock_dir/dev-up.sh"

echo "== check.py"
python3 -I "$mock_dir/check.py" --restart

echo "== GM2 tests (token checks with a test key: logout token replay, ID token)"
docker exec -e RAILS_ENV=test "$GM2MOCK_GM2_PROJECT-gm2-mock-1" sh -c 'bin/rails db:prepare >/dev/null && bin/rails test'

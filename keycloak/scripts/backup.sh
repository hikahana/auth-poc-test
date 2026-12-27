#!/usr/bin/env bash
# Dumps the Keycloak database (accounts, configuration, and the realm's signing keys) to
# backups/keycloak-<UTC time>.dump and keeps the newest $KEEP (default 14).
# Run it from cron on the server, then copy backups/ to another machine (spec §8).
#   0 3 * * *  /path/to/keycloak/scripts/backup.sh && rsync -a /path/to/keycloak/backups/ backup-host:nutmeg-auth/
# Restore into a stopped Keycloak. With two nodes, stop and start both: in the first and last line,
# "docker compose -f compose.yaml -f compose.https.yaml -f compose.ha.yaml stop keycloak keycloak-2".
#   docker compose stop keycloak
#   docker compose exec -T postgres pg_restore -U keycloak -d keycloak --clean --if-exists < backups/<file>.dump
#   docker compose start keycloak
set -euo pipefail
cd "$(dirname "$0")/.."
keep=${KEEP:-14}
mkdir -p backups
chmod 700 backups
out="backups/keycloak-$(date -u +%Y%m%dT%H%M%SZ).dump"
trap 'rm -f "$out.partial"' EXIT
docker compose exec -T postgres pg_dump -U keycloak -d keycloak -Fc >"$out.partial"
mv "$out.partial" "$out"
chmod 600 "$out"
ls -1t backups/keycloak-*.dump | tail -n +"$((keep + 1))" | xargs -r rm --
echo "$out"

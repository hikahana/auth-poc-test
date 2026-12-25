#!/usr/bin/env python3
"""Disables staff accounts (members of the 実行委員 group) of realm nutfes at once: by entrance year,
by registration date, or both. General users (参加団体 and others) are never touched.

  python3 -I scripts/disable-users.py --year 22                         # shows who would be disabled
  python3 -I scripts/disable-users.py --year 22 --yes                   # disables them
  python3 -I scripts/disable-users.py --registered-before 2026-04-01 --yes
  python3 -I scripts/disable-users.py --year 22 --registered-before 2026-04-01 --yes   # both must match

--year is the two digits at the start of the address (22.taro.nutfes@gmail.com). Addresses without
them never match --year. Only members of the group count (--group, default 実行委員, which staff
addresses join on login), so a general user whose address happens to start with 22. is left
alone. --registered-before compares the day the account was made (the first login), in JST.
Each account is disabled through the admin API one by one, so its sessions in every product end
at once, as when it is disabled in the console (a bulk import would not do that).
Disabled, not deleted: a deleted account would be made again at the next login.
Environment: TF_VAR_keycloak_url (default http://localhost:8080), TF_VAR_keycloak_admin_client_id
(default nutmeg-terraform), TF_VAR_keycloak_admin_client_secret, KC_REALM (default nutfes).
"""

import argparse
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

KC = os.environ.get("TF_VAR_keycloak_url", "http://localhost:8080").rstrip("/")
REALM = os.environ.get("KC_REALM", "nutfes")
JST = datetime.timezone(datetime.timedelta(hours=9))


def call(method, url, token=None, form=None, body=None):
    data, headers = None, {"Accept": "application/json"}
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw) if raw else None
        except ValueError:
            return e.code, raw.decode("utf-8", "replace")


def token():
    client_id = os.environ.get("TF_VAR_keycloak_admin_client_id", "nutmeg-terraform")
    secret = os.environ.get("TF_VAR_keycloak_admin_client_secret")
    if not secret:
        sys.exit("Set TF_VAR_keycloak_admin_client_secret (and TF_VAR_keycloak_admin_client_id if not nutmeg-terraform).")
    status, body = call("POST", f"{KC}/realms/master/protocol/openid-connect/token", form={
        "grant_type": "client_credentials", "client_id": client_id, "client_secret": secret})
    if status != 200:
        sys.exit(f"FAIL: cannot log in as {client_id}: {status} {body}")
    return body["access_token"]


def group_members(tok, group):
    status, g = call("GET", f"{KC}/admin/realms/{REALM}/group-by-path/{urllib.parse.quote(group)}", tok)
    if status != 200:
        sys.exit(f"FAIL: no group {group} in {REALM}: {status} {g}")
    users, first = [], 0
    while True:
        status, page = call("GET", f"{KC}/admin/realms/{REALM}/groups/{g['id']}/members?" + urllib.parse.urlencode(
            {"first": first, "max": 200, "briefRepresentation": "true"}), tok)
        if status != 200:
            sys.exit(f"FAIL: list members of {group}: {status} {page}")
        users += page
        if len(page) < 200:
            return users
        first += 200


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--year", help="entrance year: the two digits at the start of the address, e.g. 22")
    ap.add_argument("--registered-before", metavar="YYYY-MM-DD", help="accounts made before this day (JST)")
    ap.add_argument("--group", default="実行委員", help="only members of this group (default 実行委員)")
    ap.add_argument("--yes", action="store_true", help="disable them (without it, only shows who)")
    args = ap.parse_args()
    if not args.year and not args.registered_before:
        ap.error("give --year, --registered-before, or both")
    if args.year and not re.fullmatch(r"\d{2}", args.year):
        ap.error("--year is two digits, e.g. 22")
    before_ms = None
    if args.registered_before:
        try:
            day = datetime.date.fromisoformat(args.registered_before)
        except ValueError:
            ap.error("--registered-before is YYYY-MM-DD")
        before_ms = int(datetime.datetime(day.year, day.month, day.day, tzinfo=JST).timestamp() * 1000)

    def matches(u):
        email = (u.get("email") or "").lower()
        if args.year and not email.startswith(f"{args.year}."):
            return False
        if before_ms is not None and not (u.get("createdTimestamp") or 0) < before_ms:
            return False
        return True

    tok = token()
    users = group_members(tok, args.group)
    targets = [u for u in users if u.get("enabled") and matches(u)]
    already = sum(1 for u in users if not u.get("enabled") and matches(u))

    for u in sorted(targets, key=lambda u: u.get("email") or ""):
        made = datetime.datetime.fromtimestamp((u.get("createdTimestamp") or 0) / 1000, JST).date()
        print(f"{u.get('email')}  (registered {made})")
    print(f"{len(targets)} to disable, {already} already disabled, {len(users)} members of {args.group} in {REALM}")
    if not targets:
        return
    if not args.yes:
        print("Dry run. Pass --yes to disable the above.")
        return

    failed = 0
    for u in targets:
        # Only "enabled": Keycloak leaves the fields a PUT does not name as they are.
        status, body = call("PUT", f"{KC}/admin/realms/{REALM}/users/{u['id']}", tok, body={"enabled": False})
        if status not in (200, 204):
            failed += 1
            print(f"FAIL: {u.get('email')}: {status}", file=sys.stderr)
    print(f"Disabled {len(targets) - failed}." + (f" {failed} failed." if failed else ""))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    # The group name is Japanese, also where the locale is not UTF-8 (-I ignores PYTHONIOENCODING).
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    main()

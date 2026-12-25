#!/usr/bin/env python3
"""Deletes the temporary administrator and client Keycloak made on its first start.

Run after Terraform has created the permanent ones (var.terraform_client_secret, var.admins) and
you have switched keycloak_admin_client_id/secret to the permanent client:

  export TF_VAR_keycloak_admin_client_id=nutmeg-terraform
  export TF_VAR_keycloak_admin_client_secret=...      # = TF_VAR_terraform_client_secret
  python3 -I scripts/retire-bootstrap-admin.py         # shows what it would delete
  python3 -I scripts/retire-bootstrap-admin.py --yes   # deletes

Keycloak marks what it made with the attribute is_temporary_admin=true; only those are touched.
Refuses when it is logged in with a temporary client itself, or when no permanent administrator
could log in to the console afterwards.
Environment: TF_VAR_keycloak_url (default http://localhost:8080), TF_VAR_keycloak_admin_client_id,
TF_VAR_keycloak_admin_client_secret.
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

KC = os.environ.get("TF_VAR_keycloak_url", "http://localhost:8080").rstrip("/")
ADMIN = f"{KC}/admin/realms/master"


def call(method, url, token=None, form=None):
    data, headers = None, {"Accept": "application/json"}
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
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


def get(path, token):
    status, body = call("GET", f"{ADMIN}{path}", token)
    if status != 200:
        sys.exit(f"FAIL: GET {path}: {status} {body}")
    return body


def temporary(obj):
    return "true" in (obj.get("attributes") or {}).get("is_temporary_admin", [])


def main():
    yes = sys.argv[1:] == ["--yes"]
    if sys.argv[1:] not in ([], ["--yes"]):
        sys.exit(__doc__)
    client_id = os.environ.get("TF_VAR_keycloak_admin_client_id")
    secret = os.environ.get("TF_VAR_keycloak_admin_client_secret")
    if not client_id or not secret:
        sys.exit("Set TF_VAR_keycloak_admin_client_id and TF_VAR_keycloak_admin_client_secret (the permanent client).")

    status, body = call("POST", f"{KC}/realms/master/protocol/openid-connect/token", form={
        "grant_type": "client_credentials", "client_id": client_id, "client_secret": secret})
    if status != 200:
        sys.exit(f"FAIL: cannot log in as {client_id}: {status} {body}")
    token = body["access_token"]

    # Clients carry attributes only in the full representation; the list has them.
    clients = get("/clients?first=0&max=1000", token)
    me = next((c for c in clients if c["clientId"] == client_id), None)
    if me is None or temporary(me):
        sys.exit(f"FAIL: {client_id} is the temporary client itself. Switch to the permanent one first.")

    doomed_clients = [c for c in clients if temporary(c)]
    users = get("/users?" + urllib.parse.urlencode({"q": "is_temporary_admin:true", "briefRepresentation": "false"}), token)
    doomed_users = [u for u in users if temporary(u)]

    # Someone must still be able to open the console: a permanent, enabled member of the admin role.
    members = get("/roles/admin/users?first=0&max=1000&briefRepresentation=false", token)
    people = [u for u in members
              if u.get("enabled") and not temporary(u) and not u["username"].startswith("service-account-")]
    if not people:
        sys.exit("FAIL: no permanent administrator would be left (set var.admins and apply first).")

    if not doomed_clients and not doomed_users:
        print("Nothing to do: no temporary administrator or client left.")
        return

    for c in doomed_clients:
        print(f"client  {c['clientId']}")
    for u in doomed_users:
        print(f"user    {u['username']}")
    print(f"(kept: {', '.join(sorted(u['username'] for u in people))} and client {client_id})")
    if not yes:
        print("Dry run. Pass --yes to delete the above.")
        return

    for c in doomed_clients:
        status, body = call("DELETE", f"{ADMIN}/clients/{c['id']}", token)
        if status != 204:
            sys.exit(f"FAIL: delete client {c['clientId']}: {status} {body}")
    for u in doomed_users:
        status, body = call("DELETE", f"{ADMIN}/users/{u['id']}", token)
        if status != 204:
            sys.exit(f"FAIL: delete user {u['username']}: {status} {body}")
    print("Deleted.")


if __name__ == "__main__":
    main()

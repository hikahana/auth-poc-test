#!/usr/bin/env python3
"""Checks, against the dev-up.sh stack (real Google), what a person just did in the browser.

The Google login itself has to be done by a person (password, 2-step verification). This script
looks at everything else: Keycloak's accounts, links to Google, sessions and login events, and
GM2's users and sessions. Run each step right after doing it in the browser:

  real_google_check.py staff      # after: /admin/groups/12 → log in with a .nutfes account → /user/applications/34
  real_google_check.py outsider   # after: /admin and /user with a non-.nutfes account (private window)
  real_google_check.py disabled    # after: drive.js disabled (logs in, runs "disable", then reloads /admin,
                                   # expires /user's access token and reloads, tries /admin again)
  real_google_check.py enable      # enables the staff account again
  real_google_check.py logout      # after: log in again, then press logout on /admin

Tokens are never printed. Email addresses are masked.
"""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
KC_DIR = HERE.parent.parent
STATE = Path(os.environ.get("GM2MOCK_STATE_DIR", HERE))
KC = f"http://localhost:{os.environ.get('GM2MOCK_KC_PORT', '8180')}"
GM2_CONTAINER = f"{os.environ.get('GM2MOCK_GM2_PROJECT', 'nutmeg-gm2-mock')}-gm2-mock-1"
ISSUER = f"{KC}/realms/nutfes"
MARK = STATE / ".real-google-check.json"  # remembers the staff account and where each step started

env = dict(line.split("=", 1) for line in (STATE / ".dev.env").read_text().split() if "=" in line)
os.environ.update(E2E_KC_URL=KC, E2E_ADMIN_CLIENT_ID="terraform",
                  E2E_ADMIN_CLIENT_SECRET=env["KC_BOOTSTRAP_ADMIN_CLIENT_SECRET"])
sys.path.insert(0, str(KC_DIR / "test"))
import e2e  # noqa: E402
from e2e import Admin, check, section  # noqa: E402

admin = Admin()


def mask(email):
    if not email or "@" not in email:
        return email
    local, domain = email.split("@", 1)
    return f"{local[:2]}...{local[-7:] if local.endswith('.nutfes') else ''}@{domain}"


def kc(path):
    status, body, _ = admin.call("GET", f"/nutfes{path}")
    assert status == 200, f"{path}: {status} {body}"
    return body


def kc_users():
    return kc("/users?max=100")


def gm2():
    """GM2's users and sessions, without tokens."""
    ruby = (
        "require 'json'; puts JSON.generate("
        "users: User.order(:id).map { |u| u.slice(:id, :oidc_issuer, :oidc_subject, :email) },"
        "sessions: AppSession.order(:created_at).map { |s| s.slice(:id, :user_id, :screen, :keycloak_sid,"
        " :refresh_count, :ended_at, :end_reason, :created_at) })"
    )
    out = subprocess.run(["docker", "exec", GM2_CONTAINER, "bin/rails", "runner", ruby],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out.strip().splitlines()[-1])


def gm2_log(since):
    return subprocess.run(["docker", "logs", "--since", since, GM2_CONTAINER],
                          capture_output=True, text=True).stdout


def events(since_ms):
    evs = kc("/events?max=200")
    return [e for e in evs if e["time"] >= since_ms]


def load():
    return json.loads(MARK.read_text()) if MARK.exists() else {}


def save(**kw):
    data = {**load(), **kw}
    MARK.write_text(json.dumps(data))
    return data


def staff_user():
    mark = load()
    assert "staff_id" in mark, "run the staff step first"
    return kc(f"/users/{mark['staff_id']}")


def active(sessions, **kw):
    return [s for s in sessions if s["ended_at"] is None and all(s[k] == v for k, v in kw.items())]


def step_staff():
    section("Staff account: admin screen, then user screen (real Google)")
    users = kc_users()
    check("Keycloak has exactly one account", len(users) == 1, [mask(u.get("email")) for u in users])
    if not users:
        return
    u = users[0]
    save(staff_id=u["id"], staff_email=u["email"])
    check(f"its address is a .nutfes address ({mask(u['email'])})", u["email"].endswith(".nutfes@gmail.com"))
    check("Keycloak took email_verified=true from Google", u.get("emailVerified") is True, u.get("emailVerified"))
    links = kc(f"/users/{u['id']}/federated-identity")
    check("the account is linked to Google through the google provider (not the mock)",
          [l["identityProvider"] for l in links] == ["google"]
          and kc("/identity-provider/instances/google")["providerId"] == "google", links)
    check("linked by Google's own user id (a number), with the same address",
          bool(re.fullmatch(r"\d+", links[0]["userId"])) and links[0]["userName"].lower() == u["email"].lower())

    sessions = kc(f"/users/{u['id']}/sessions")
    check("there is one Keycloak session", len(sessions) == 1, len(sessions))
    clients = set(sessions[0]["clients"].values()) if sessions else set()
    check("and it covers both screens (gm2-admin and gm2-user)", {"gm2-admin", "gm2-user"} <= clients, clients)

    logins = [e for e in events(0) if e["type"] == "LOGIN" and e.get("userId") == u["id"]]
    by_client = {e.get("clientId"): e.get("details") or {} for e in reversed(logins)}
    check("the admin screen's login came through Google",
          by_client.get("gm2-admin", {}).get("identity_provider") == "google", by_client)
    check("the user screen's login did not go to Google (Keycloak's SSO session was reused)",
          "gm2-user" in by_client and "identity_provider" not in by_client["gm2-user"], by_client)

    g = gm2()
    check("GM2 has exactly one user, keyed by the nutfes issuer and the Keycloak id",
          len(g["users"]) == 1 and g["users"][0]["oidc_issuer"] == ISSUER and g["users"][0]["oidc_subject"] == u["id"],
          g["users"])
    adm, usr = active(g["sessions"], screen="admin"), active(g["sessions"], screen="user")
    check("GM2 has a live session on each screen", len(adm) == 1 and len(usr) == 1, g["sessions"])
    if adm and usr:
        check("both point at that one user", adm[0]["user_id"] == usr[0]["user_id"] == g["users"][0]["id"])
        check("both belong to the same Keycloak session (sid)",
              adm[0]["keycloak_sid"] == usr[0]["keycloak_sid"] == (sessions[0]["id"] if sessions else None))

    log = gm2_log("2h")
    check("after logging in, GM2 sent the browser back to /admin/groups/12",
          "Redirected to http://localhost:3100/admin/groups/12" in log)
    user_logins = [m.start() for m in re.finditer(r'Started GET "/auth/user/callback', log)]
    check("the user screen's login went to Keycloak and back (callback seen)", bool(user_logins))


def step_outsider():
    section("Non-.nutfes account (real Google): refused on both screens")
    mark = load()
    users = kc_users()
    check("Keycloak still has only the staff account (no account for the outsider)",
          [x["id"] for x in users] == [mark["staff_id"]], [mask(x.get("email")) for x in users])
    refused = [e for e in events(0) if (e.get("details") or {}).get("reason") == "not_nutfes_email"]
    for e in refused:
        print(f"      event {e['type']} client={e.get('clientId')} via={e['details'].get('identity_provider')}"
              f" reason={e['details']['reason']}")
    clients = {e.get("clientId") for e in refused if e["details"].get("identity_provider") == "google"}
    check("Keycloak refused the Google login on each screen (reason not_nutfes_email)",
          {"gm2-admin", "gm2-user"} <= clients, clients)
    g = gm2()
    check("GM2 still has only the staff user", len(g["users"]) == 1 and g["users"][0]["oidc_subject"] == mark["staff_id"],
          g["users"])


def step_disable():
    u = staff_user()
    g = gm2()
    # The sessions of the browser that is still open: the newest one on each screen.
    newest = [max(active(g["sessions"], screen=x), key=lambda s: s["created_at"]) for x in ("admin", "user")
              if active(g["sessions"], screen=x)]
    save(before_disable=[s["id"] for s in newest], disabled_at=time.strftime("%Y-%m-%d %H:%M:%S %z"))
    status, body, _ = admin.call("PUT", f"/nutfes/users/{u['id']}", body={"enabled": False})
    assert status == 204, f"{status} {body}"
    time.sleep(1)
    section("Disabled the staff account")
    check("Keycloak's sessions for it are gone", kc(f"/users/{u['id']}/sessions") == [])
    g = gm2()
    adm = [s for s in g["sessions"] if s["screen"] == "admin" and s["id"] in load()["before_disable"]]
    check("GM2's admin session ended at once (back-channel logout)",
          adm and all(s["ended_at"] and s["end_reason"] == "backchannel_logout" for s in adm),
          [(s["screen"], s["end_reason"]) for s in adm])
    usr = [s for s in g["sessions"] if s["screen"] == "user" and s["id"] in load()["before_disable"]]
    check("GM2's user session is still open (no back-channel logout there) until its next refresh",
          usr and all(s["ended_at"] is None for s in usr))


def step_disabled():
    section("While disabled")
    g = gm2()
    usr = [s for s in g["sessions"] if s["screen"] == "user" and s["id"] in load().get("before_disable", [])]
    check("the user screen's session ended at its refresh (refused by Keycloak)",
          usr and all(s["end_reason"] == "refresh_refused" for s in usr), [(s["end_reason"]) for s in usr])
    since = load().get("disabled_at", "")
    made = [s for s in g["sessions"] if s["created_at"] >= since and s["id"] not in load().get("before_disable", [])]
    check("no GM2 session was made while disabled", since and not made, made)
    refused = [e for e in events(0) if e.get("error") == "user_disabled"]  # the event carries no userId
    for e in refused:
        print(f"      event {e['type']} client={e.get('clientId')} error={e.get('error')}")
    check("Keycloak refused the login of the disabled account", bool(refused))


def step_enable():
    u = staff_user()
    status, body, _ = admin.call("PUT", f"/nutfes/users/{u['id']}", body={"enabled": True})
    assert status == 204, f"{status} {body}"
    print("enabled again")


def step_logout():
    section("Logout")
    u = staff_user()
    g = gm2()
    adm = [s for s in g["sessions"] if s["screen"] == "admin"]
    sid = adm[-1]["keycloak_sid"] if adm else None
    check("the Keycloak session of that login is gone",
          sid and sid not in [x["id"] for x in kc(f"/users/{u['id']}/sessions")])
    check("GM2's latest admin session ended by logout",
          adm and adm[-1]["end_reason"] == "logout", [(s["end_reason"]) for s in adm[-1:]])
    check("no GM2 session is left open on the admin screen", not active(g["sessions"], screen="admin"))


STEPS = {"staff": step_staff, "outsider": step_outsider, "disable": step_disable, "disabled": step_disabled,
         "enable": step_enable, "logout": step_logout}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in STEPS:
        sys.exit(__doc__)
    STEPS[sys.argv[1]]()
    print()
    if e2e.FAILURES:
        print(f"{len(e2e.FAILURES)} check(s) failed")
        sys.exit(1)
    print("all checks passed")

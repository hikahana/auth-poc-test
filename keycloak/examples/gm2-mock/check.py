#!/usr/bin/env python3
"""Drives the GM2 mock like a browser and checks what GM2 relies on (spec §6, AUTH-8):
one person is one account and one GM2 user on both screens, MVP lets only 実行委員 in, the B案
session, return-to, logout, disabling.

Run through test.sh (its own stack, mock Google). Add --restart to also stop Keycloak for a moment.
Standard library only; reuses the HTTP helpers of test/e2e.py.
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

HERE = Path(__file__).resolve().parent
KC_DIR = HERE.parent.parent

STATE = Path(os.environ.get("GM2MOCK_STATE_DIR", HERE))
KC = f"http://localhost:{os.environ.get('GM2MOCK_KC_PORT', '8180')}"
APP = f"http://localhost:{os.environ.get('GM2MOCK_GM2_PORT', '3100')}"
KC_CONTAINER = f"{os.environ.get('GM2MOCK_AUTH_PROJECT', 'nutmeg-auth-dev')}-keycloak-1"
ISSUER = f"{KC}/realms/nutfes"

# Settings for test/e2e.py's Admin helper, from the secrets dev-up.sh generated.
env = dict(line.split("=", 1) for line in (STATE / ".dev.env").read_text().split() if "=" in line)
os.environ.update(E2E_KC_URL=KC, E2E_ADMIN_CLIENT_ID="terraform",
                  E2E_ADMIN_CLIENT_SECRET=env["KC_BOOTSTRAP_ADMIN_CLIENT_SECRET"])
sys.path.insert(0, str(KC_DIR / "test"))
import e2e  # noqa: E402
from e2e import GOOGLE_USERS, MOCK_REALM, PASSWORD, Admin, Browser, check, form_action, section  # noqa: E402


class Visit:
    def __init__(self, url, resp, hops):
        self.url, self.resp, self.hops = url, resp, hops

    @property
    def saw_google(self):
        return any(f"/realms/{MOCK_REALM}/" in h for h in self.hops)


def visit(browser, url, google_user=None, method="GET", form=None):
    """Follows redirects through GM2, Keycloak and the mock Google, logging in as google_user
    when the mock Google asks."""
    hops = [url]
    resp = browser.request(method, url, form=form)
    for _ in range(30):
        if resp.status in (301, 302, 303, 307) and resp.location:
            url = urllib.parse.urljoin(url, resp.location)
            hops.append(url)
            resp = browser.request("GET", url)
            continue
        action = form_action(resp.body, "kc-form-login") if resp.status == 200 else None
        if action and f"/realms/{MOCK_REALM}/" in action and google_user:
            url = urllib.parse.urljoin(url, action)
            hops.append(url)
            resp = browser.request("POST", url, form={"username": google_user, "password": PASSWORD, "credentialId": ""})
            google_user = None
            continue
        return Visit(url, resp, hops)
    raise AssertionError("too many redirects")


def me(browser, screen):
    resp = browser.request("GET", f"{APP}/api/v1/{screen}/me", headers={"Accept": "application/json"})
    try:
        return resp.status, json.loads(resp.body)
    except ValueError:
        return resp.status, resp.body


def post_form(browser, page_url, action_path):
    """Submits the button_to form for action_path found on page_url (with its CSRF token)."""
    page = visit(browser, page_url).resp
    m = re.search(r'<form[^>]*action="' + re.escape(action_path) + r'"[^>]*>(.*?)</form>', page.body, re.S)
    assert m, f"no form for {action_path} on {page_url}"
    token = re.search(r'name="authenticity_token" value="([^"]+)"', m.group(1)).group(1)
    return visit(browser, APP + action_path, method="POST", form={"authenticity_token": token})


def expire(browser, screen):
    """Presses the screen's "expire access token" button (with its CSRF token), without following
    the redirect, so the refresh happens on the next request."""
    page = browser.request("GET", f"{APP}/{screen}")
    assert page.status == 200, f"/{screen}: {page.status}"
    action = f"/debug/{screen}/expire_access_token"
    m = re.search(r'<form[^>]*action="' + re.escape(action) + r'"[^>]*>(.*?)</form>', page.body, re.S)
    assert m, f"no expire button on /{screen}"
    token = re.search(r'name="authenticity_token" value="([^"]+)"', m.group(1)).group(1)
    resp = browser.request("POST", APP + action, form={"authenticity_token": token})
    assert resp.status in (302, 303), resp.status


def set_enabled(admin, email, enabled):
    user = admin.user_by_email(email)
    status, body, _ = admin.call("PUT", f"/nutfes/users/{user['id']}", body={"enabled": enabled})
    assert status == 204, f"{status} {body}"
    return user


def accounts_for(admin, email):
    status, users, _ = admin.call("GET", f"/nutfes/users?exact=true&email={urllib.parse.quote(email)}")
    assert status == 200, users
    return users


def run(restart):
    admin = Admin()
    taro, hanako, outsider = (GOOGLE_USERS[u][0] for u in ("taro", "hanako", "outsider"))

    section("Login, and back to the page that asked for it")
    b = Browser()
    v = visit(b, f"{APP}/admin/groups/12", "taro")
    check("opening /admin/groups/12 ends up on it after logging in",
          v.url == f"{APP}/admin/groups/12" and 'data-page="admin-group-12"' in v.resp.body, v.url)
    status, admin_me = me(b, "admin")
    check("GM2 keys the user by the nutfes issuer and the Keycloak sub",
          status == 200 and admin_me["user"]["oidc_issuer"] == ISSUER
          and admin_me["user"]["oidc_subject"] == admin.user_by_email(taro)["id"], admin_me)

    section("Admin screen, then user screen: one person, one account, one GM2 user")
    v = visit(b, f"{APP}/user/applications/34")
    check("the user screen opens without going through Google again (same Keycloak session)",
          v.url == f"{APP}/user/applications/34" and 'data-page="user-application-34"' in v.resp.body and not v.saw_google,
          f"{v.url} hops={v.hops}")
    status, user_me = me(b, "user")
    check("it is the same GM2 user (users.id) as on the admin screen",
          status == 200 and user_me["user"]["id"] == admin_me["user"]["id"], f"{admin_me['user']} / {user_me}")
    check("with the same Keycloak session (sid)",
          status == 200 and user_me["session"]["keycloak_sid"] == admin_me["session"]["keycloak_sid"])
    status, again = me(b, "admin")
    check("and the admin screen's session is still there, unchanged",
          status == 200 and again["session"]["id"] == admin_me["session"]["id"], again)
    check("Keycloak has exactly one account for that address", len(accounts_for(admin, taro)) == 1)

    section("User screen, then admin screen: the same in reverse")
    b2 = Browser()
    visit(b2, f"{APP}/user", "hanako")
    _, h_user = me(b2, "user")
    v = visit(b2, f"{APP}/admin")
    _, h_admin = me(b2, "admin")
    check("the admin screen opens without Google, as the same GM2 user",
          v.url == f"{APP}/admin" and not v.saw_google and h_admin.get("user", {}).get("id") == h_user["user"]["id"],
          f"{v.url} {h_user} {h_admin}")
    check("Keycloak has exactly one account for hanako", len(accounts_for(admin, hanako)) == 1)

    section("MVP: only staff (.nutfes) get in, on either screen")
    for screen in ("admin", "user"):
        o = Browser()
        v = visit(o, f"{APP}/{screen}", "outsider")
        check(f"{outsider} is refused by Keycloak on the {screen} screen",
              v.resp.status == 403 and v.url.startswith(f"{KC}/realms/nutfes/"), f"{v.resp.status} {v.url}")
        check(f"and has no GM2 session there", me(o, screen)[0] == 401)
    check(f"{outsider} has no Keycloak account", accounts_for(admin, outsider) == [])

    section("Two tabs logging in at once (one login per state)")
    t = Browser()
    first = t.request("GET", f"{APP}/auth/admin/login?return_to=/admin/groups/7")
    second = t.request("GET", f"{APP}/auth/user/login?return_to=/user/applications/8")
    v1 = visit(t, urllib.parse.urljoin(APP, first.location), "hanako")
    v2 = visit(t, urllib.parse.urljoin(APP, second.location))
    check("the tab that started first still finishes its login (the second did not overwrite it)",
          v1.url == f"{APP}/admin/groups/7", v1.url)
    check("and the second tab finishes too", v2.url == f"{APP}/user/applications/8", v2.url)
    v = visit(t, f"{APP}/auth/admin/callback?code=x&state=" + "A" * 32)
    check("a callback with an unknown state is refused", v.resp.status == 400, v.resp.status)

    section("Return-to stays inside the app")
    v = visit(Browser(), f"{APP}/auth/admin/login?return_to=//evil.example/x", "hanako")
    check("return_to //evil.example is ignored (lands on /admin)", v.url == f"{APP}/admin", v.url)
    v = visit(Browser(), f"{APP}/auth/admin/login?return_to=https://evil.example/", "hanako")
    check("an absolute return_to is ignored too", v.url == f"{APP}/admin", v.url)
    status, body = me(Browser(), "admin")
    check("an API call without a session gets 401 JSON with where to log in",
          status == 401 and body.get("login_url") == "/auth/admin/login", body)

    section("Refresh (AUTH-8)")
    _, before = me(b, "admin")
    expire(b, "admin")
    status, after = me(b, "admin")
    check("an expired access token is refreshed on the next request, and the session goes on",
          status == 200 and after["session"]["refresh_count"] == before["session"]["refresh_count"] + 1,
          f"{status} {after}")

    section("Disabling the one account ends both screens")
    set_enabled(admin, taro, False)
    time.sleep(1)
    check("admin screen (back-channel logout registered): ended at once", me(b, "admin")[0] == 401)
    check("user screen (no back-channel logout): still open until its access token runs out", me(b, "user")[0] == 200)
    expire(b, "user")
    check("then its refresh is refused and the session ends (within 5 minutes)", me(b, "user")[0] == 401)
    v = visit(b, f"{APP}/admin")
    check("logging in again is refused while disabled (Keycloak's error page)",
          v.resp.status >= 400 and v.url.startswith(f"{KC}/realms/nutfes/") and me(b, "admin")[0] == 401,
          f"{v.resp.status} {v.url}")
    set_enabled(admin, taro, True)

    section("Logout (AUTH-7) ends the one Keycloak session")
    _, body = me(b2, "admin")
    sid = body["session"]["keycloak_sid"]
    v = post_form(b2, f"{APP}/admin", "/auth/admin/logout")
    check("logout goes through Keycloak and back to GM2", v.url == f"{APP}/auth/admin/logged_out" and v.resp.status == 200, v.url)
    check("GM2's admin session is gone", me(b2, "admin")[0] == 401)
    h = admin.user_by_email(hanako)
    _, sessions, _ = admin.call("GET", f"/nutfes/users/{h['id']}/sessions")
    check("Keycloak's session is gone", sid not in [s["id"] for s in sessions], sessions)
    expire(b2, "user")
    check("the user screen of that login ends at its next refresh", me(b2, "user")[0] == 401)
    v = visit(b2, f"{APP}/user")
    check("and opening it again means logging in with Google again", v.saw_google, v.hops)

    if restart:
        section("Keycloak unreachable: GM2 keeps the session")
        r = Browser()
        visit(r, f"{APP}/user", "taro")
        expire(r, "user")
        subprocess.run(["docker", "stop", KC_CONTAINER], check=True, capture_output=True)
        try:
            status, body = me(r, "user")
            check("a refresh that cannot reach Keycloak gives 503, not a logout", status == 503, f"{status} {body}")
        finally:
            subprocess.run(["docker", "start", KC_CONTAINER], check=True, capture_output=True)
        for _ in range(120):
            status, body = me(r, "user")
            if status != 503:
                break
            time.sleep(1)
        check("once Keycloak is back, the same session goes on", status == 200, f"{status} {body}")

    print()
    if e2e.FAILURES:
        print(f"{len(e2e.FAILURES)} check(s) failed")
        sys.exit(1)
    print("all checks passed")


if __name__ == "__main__":
    run("--restart" in sys.argv[1:])

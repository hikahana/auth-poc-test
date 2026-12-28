#!/usr/bin/env python3
"""End-to-end check of the realm against the spec (AUTH-1..8), with a mock Google.

A second realm, "mock-google", stands in for Google: Terraform points the "google" identity
provider of the nutfes realm at it (var.mock_upstream). Each test drives a real browser-style
login with a fresh cookie jar: product -> Keycloak (nutfes) -> mock Google login form -> back -> product.
e2e-confidential and e2e-public are for staff only; e2e-general is open to general users, who may
also sign up with an email address. Mailpit (test/compose.e2e.yaml) catches the mail Keycloak sends.

Standard library only. Run through test/e2e.sh, which starts the stack and applies Terraform:
  python3 -I test/e2e.py setup-mock   # before terraform apply
  python3 -I test/e2e.py run          # after
Environment: E2E_KC_URL, E2E_ADMIN_CLIENT_ID, E2E_ADMIN_CLIENT_SECRET, E2E_MOCK_CLIENT_SECRET,
E2E_CONFIDENTIAL_SECRET, E2E_GENERAL_SECRET, E2E_MAILPIT_URL.
"""

import base64
import hashlib
import html
import http.cookiejar
import http.server
import json
import re
import os
import secrets
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

KC = os.environ.get("E2E_KC_URL", "http://localhost:18080").rstrip("/")
REALM = "nutfes"
MOCK_REALM = "mock-google"
ISSUER = f"{KC}/realms/{REALM}"
OIDC = f"{ISSUER}/protocol/openid-connect"
ADMIN = f"{KC}/admin/realms"

CONFIDENTIAL = "e2e-confidential"
CONFIDENTIAL_REDIRECT = "http://localhost:9999/callback"
CONFIDENTIAL_LOGGED_OUT = "http://localhost:9999/logged-out"
PUBLIC = "e2e-public"
PUBLIC_REDIRECT = "http://localhost:9999/spa-callback"
# Open to general users (staff_only = false).
GENERAL = "e2e-general"
GENERAL_REDIRECT = "http://localhost:9999/general-callback"

STAFF_GROUP = "実行委員"
MAILPIT = os.environ.get("E2E_MAILPIT_URL", "http://localhost:18025").rstrip("/")

# AUTH-8, in seconds (Terraform's defaults).
SSO_IDLE = 24 * 60 * 60
SSO_MAX = 24 * 60 * 60
ACCESS_TOKEN = 5 * 60

PASSWORD = "mock-google-password"

# People who exist at "Google". name -> (email, email_verified, first, last)
GOOGLE_USERS = {
    "taro": ("22.taro.nutfes@gmail.com", True, "Taro", "Yamada"),
    "hanako": ("23.hanako.nutfes@gmail.com", True, "Hanako", "Sato"),
    "noyear": ("iinchou.nutfes@gmail.com", True, "Iin", "Chou"),
    "outsider": ("taro@gmail.com", True, "Out", "Sider"),
    "unverified": ("24.jiro.nutfes@gmail.com", False, "Jiro", "Suzuki"),
    "lookalike": ("22.evil.nutfes@gmail.com.example.com", True, "Evil", "Twin"),
    # A general user who signs up with a password first, then comes through Google (linking).
    "sanka": ("sanka@example.org", True, "Sanka", "Dantai"),
}

# A refused address is only told it cannot sign in: nothing hints at which addresses are allowed.
MSG_REFUSED = "このメールアドレスではログインできません"
# Staff on the login page of an open screen (password, forgotten password).
MSG_USE_GOOGLE = "このメールアドレスは「Google でログイン」から入ってください"


# --- HTTP plumbing ---------------------------------------------------------------------------

class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class _LocalhostCookiePolicy(http.cookiejar.DefaultCookiePolicy):
    # Keycloak marks its cookies Secure; browsers send them to http://localhost anyway.
    def return_ok_secure(self, cookie, request):
        return True

    def set_ok(self, cookie, request):
        return True


class Response:
    def __init__(self, status, headers, body):
        self.status = status
        self.headers = headers
        self.body = body

    @property
    def location(self):
        return self.headers.get("Location")

    def json(self):
        return json.loads(self.body)


class Browser:
    """One user agent with its own cookies; never follows redirects by itself."""

    def __init__(self):
        jar = http.cookiejar.CookieJar(policy=_LocalhostCookiePolicy())
        self.opener = urllib.request.build_opener(_NoRedirect, urllib.request.HTTPCookieProcessor(jar))

    def request(self, method, url, form=None, headers=None):
        data = urllib.parse.urlencode(form).encode() if form is not None else None
        req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
        if data is not None:
            req.add_header("Content-Type", "application/x-www-form-urlencoded")
        try:
            with self.opener.open(req, timeout=30) as r:
                return Response(r.status, r.headers, r.read().decode("utf-8", "replace"))
        except urllib.error.HTTPError as e:
            return Response(e.code, e.headers, e.read().decode("utf-8", "replace"))


def http_json(method, url, token=None, body=None, form=None, basic=None):
    headers = {}
    data = None
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if basic:
        headers["Authorization"] = "Basic " + base64.b64encode(f"{basic[0]}:{basic[1]}".encode()).decode()
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None), r.headers
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            parsed = json.loads(raw) if raw else None
        except ValueError:
            parsed = raw.decode("utf-8", "replace")
        return e.code, parsed, e.headers


class Admin:
    def __init__(self):
        self.client_id = os.environ["E2E_ADMIN_CLIENT_ID"]
        self.secret = os.environ["E2E_ADMIN_CLIENT_SECRET"]

    def token(self):
        # Right after start Keycloak answers 503 "Bootstrap in progress" for a moment.
        for _ in range(180):
            status, body, _ = http_json("POST", f"{KC}/realms/master/protocol/openid-connect/token", form={
                "grant_type": "client_credentials", "client_id": self.client_id, "client_secret": self.secret})
            if status != 503:
                break
            time.sleep(1)
        assert status == 200, f"admin token: {status} {body}"
        return body["access_token"]

    def call(self, method, path, body=None):
        return http_json(method, f"{ADMIN}{path}", token=self.token(), body=body)

    def user_by_email(self, email, realm=REALM):
        status, users, _ = self.call("GET", f"/{realm}/users?" + urllib.parse.urlencode({"email": email, "exact": "true"}))
        assert status == 200, users
        return users[0] if users else None


class _FormFinder(HTMLParser):
    def __init__(self, form_id):
        super().__init__()
        self.form_id = form_id
        self.action = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "form" and a.get("id") == self.form_id:
            self.action = a.get("action")


def form_action(html, form_id):
    f = _FormFinder(form_id)
    f.feed(html)
    return f.action


def jwt_claims(token):
    payload = token.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))


def pkce_pair():
    verifier = secrets.token_urlsafe(48)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    return verifier, challenge


# --- Login driver ------------------------------------------------------------------------------

class LoginResult:
    def __init__(self):
        self.code = None
        self.error = None
        self.redirect = None
        self.page = None
        self.status = None
        self.hops = []  # every URL visited, in order
        self.verifier = None


def login(google_user, client_id, redirect_uri, pkce=True, browser=None, extra=None):
    """Runs the whole browser login. Stops at the product's redirect URI or at a page that is
    neither a redirect nor the mock Google login form (an error, or an unexpected form). On the
    login page of a screen open to general users, it presses "Google でログイン"."""
    browser = browser or Browser()
    result = LoginResult()
    params = {"client_id": client_id, "redirect_uri": redirect_uri, "response_type": "code",
              "scope": "openid", "state": secrets.token_urlsafe(8), "nonce": secrets.token_urlsafe(8)}
    if pkce:
        result.verifier, challenge = pkce_pair()
        params.update(code_challenge=challenge, code_challenge_method="S256")
    params.update(extra or {})
    url = f"{OIDC}/auth?" + urllib.parse.urlencode(params)
    resp = browser.request("GET", url)
    result.hops.append(url)
    submitted = clicked = False
    for _ in range(30):
        if resp.status in (301, 302, 303, 307) and resp.location:
            nxt = urllib.parse.urljoin(url, resp.location)
            if nxt.startswith(redirect_uri):
                q = urllib.parse.parse_qs(urllib.parse.urlparse(nxt).query)
                result.redirect = nxt
                result.code = q.get("code", [None])[0]
                result.error = q.get("error", [None])[0]
                return result
            url = nxt
            result.hops.append(url)
            resp = browser.request("GET", url)
            continue
        action = form_action(resp.body, "kc-form-login") if resp.status == 200 else None
        if action and f"/realms/{MOCK_REALM}/" in action and not submitted and google_user:
            submitted = True
            url = urllib.parse.urljoin(url, action)
            result.hops.append(url)
            resp = browser.request("POST", url, form={"username": google_user, "password": PASSWORD, "credentialId": ""})
            continue
        google = re.search(r'id="social-google"[^>]*href="([^"]+)"', resp.body) if resp.status == 200 else None
        if google and not clicked and google_user:
            clicked = True
            url = urllib.parse.urljoin(url, html.unescape(google.group(1)))
            result.hops.append(url)
            resp = browser.request("GET", url)
            continue
        result.status, result.page = resp.status, resp.body
        return result
    raise AssertionError("too many redirects")


def auth_url(client_id, redirect_uri, challenge, extra=None):
    params = {"client_id": client_id, "redirect_uri": redirect_uri, "response_type": "code", "scope": "openid",
              "state": secrets.token_urlsafe(8), "code_challenge": challenge, "code_challenge_method": "S256"}
    params.update(extra or {})
    return f"{OIDC}/auth?" + urllib.parse.urlencode(params)


def walk(browser, url, form=None, stop=None):
    """One request (POST if form), then its redirects. Returns (url, response, redirect): redirect
    is set, and nothing more is fetched, once a redirect goes to stop (the product). url may be a
    path (Keycloak writes some links without the host)."""
    url = urllib.parse.urljoin(KC, url)
    resp = browser.request("GET" if form is None else "POST", url, form=form)
    for _ in range(20):
        if resp.status in (301, 302, 303, 307) and resp.location:
            nxt = urllib.parse.urljoin(url, resp.location)
            if stop and nxt.startswith(stop):
                return url, resp, nxt
            url = nxt
            resp = browser.request("GET", url)
            continue
        return url, resp, None
    raise AssertionError("too many redirects")


def link_in(page, pattern):
    m = re.search(r'href="([^"]*' + pattern + r'[^"]*)"', page or "")
    return html.unescape(m.group(1)) if m else None


def code_of(redirect):
    return urllib.parse.parse_qs(urllib.parse.urlparse(redirect or "").query).get("code", [None])[0]


# --- Mail (Mailpit) ------------------------------------------------------------------------

def mail_ids(to):
    status, found, _ = http_json("GET", f"{MAILPIT}/api/v1/search?" + urllib.parse.urlencode({"query": f'to:"{to}"'}))
    assert status == 200, f"mailpit: {status} {found}"
    return {m["ID"] for m in found.get("messages", [])}


def new_mail_link(to, seen, timeout=20):
    """The Keycloak link in the first mail to `to` that is not in `seen` (mail_ids before the action)."""
    end = time.time() + timeout
    while time.time() < end:
        fresh = mail_ids(to) - seen
        if fresh:
            status, msg, _ = http_json("GET", f"{MAILPIT}/api/v1/message/{sorted(fresh)[0]}")
            assert status == 200, f"mailpit message: {status}"
            m = re.search(r'(https?://[^\s"<>]+/login-actions/action-token\?[^\s"<>]+)', msg.get("Text") or "")
            return html.unescape(m.group(1)) if m else None
        time.sleep(0.5)
    return None


def exchange(client_id, redirect_uri, code, verifier=None, secret=None):
    form = {"grant_type": "authorization_code", "code": code, "redirect_uri": redirect_uri, "client_id": client_id}
    if verifier:
        form["code_verifier"] = verifier
    if secret:
        form["client_secret"] = secret
    return http_json("POST", f"{OIDC}/token", form=form)


def refresh(client_id, refresh_token, secret=None):
    form = {"grant_type": "refresh_token", "refresh_token": refresh_token, "client_id": client_id}
    if secret:
        form["client_secret"] = secret
    return http_json("POST", f"{OIDC}/token", form=form)


# --- Back-channel logout receiver --------------------------------------------------------------

class BackchannelReceiver:
    def __init__(self, port=9999):
        self.received = []
        receiver = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
                form = urllib.parse.parse_qs(body)
                if "logout_token" in form:
                    receiver.received.append(jwt_claims(form["logout_token"][0]))
                self.send_response(200)
                self.end_headers()

            def log_message(self, *args):
                pass

        self.server = http.server.ThreadingHTTPServer(("0.0.0.0", port), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def wait_for(self, sub, timeout=10):
        end = time.time() + timeout
        while time.time() < end:
            if any(t.get("sub") == sub for t in self.received):
                return True
            time.sleep(0.2)
        return False


# --- Checks -----------------------------------------------------------------------------------

FAILURES = []


def check(name, ok, detail=""):
    print(f"  {'PASS' if ok else 'FAIL'}  {name}" + (f"  -- {detail}" if detail and not ok else ""))
    if not ok:
        FAILURES.append(name)
    return ok


def section(title):
    print(f"\n{title}")


def login_ok(google_user, client_id=CONFIDENTIAL, redirect_uri=CONFIDENTIAL_REDIRECT, secret=None):
    r = login(google_user, client_id, redirect_uri)
    assert r.code, f"login of {google_user} failed: status={r.status} error={r.error} page={(r.page or '')[:300]}"
    status, tokens, _ = exchange(client_id, redirect_uri, r.code, r.verifier, secret)
    assert status == 200, f"code exchange for {google_user}: {status} {tokens}"
    return tokens


def run():
    admin = Admin()
    secret = os.environ["E2E_CONFIDENTIAL_SECRET"]
    receiver = BackchannelReceiver()

    status, disco, _ = http_json("GET", f"{ISSUER}/.well-known/openid-configuration")
    assert status == 200, disco

    section("Discovery")
    check("issuer is <KC_HOSTNAME>/realms/nutfes", disco["issuer"] == ISSUER, disco["issuer"])
    check("end_session_endpoint is advertised (AUTH-7)", disco.get("end_session_endpoint") == f"{OIDC}/logout")
    check("back-channel logout is supported", disco.get("backchannel_logout_supported") is True)

    section("AUTH-1 Google only")
    b = Browser()
    v, c = pkce_pair()
    first = b.request("GET", f"{OIDC}/auth?" + urllib.parse.urlencode({
        "client_id": CONFIDENTIAL, "redirect_uri": CONFIDENTIAL_REDIRECT, "response_type": "code", "scope": "openid",
        "code_challenge": c, "code_challenge_method": "S256"}))
    check("the login goes straight to Google (no Keycloak login page)",
          first.status in (302, 303) and f"/realms/{REALM}/broker/google/login" in (first.location or ""),
          f"{first.status} {first.location}")
    status, body, _ = http_json("POST", f"{OIDC}/token", form={
        "grant_type": "password", "client_id": CONFIDENTIAL, "client_secret": secret,
        "username": "22.taro.nutfes@gmail.com", "password": PASSWORD})
    check("password grant is refused", status in (400, 401) and body.get("error") == "unauthorized_client", f"{status} {body}")

    section("AUTH-2 address check on staff-only screens (refused people get no account)")
    for user in ("outsider", "lookalike", "unverified"):
        email = GOOGLE_USERS[user][0]
        r = login(user, CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
        check(f"{email} is rejected with 403 and only told this address cannot sign in", r.code is None and r.status == 403
              and MSG_REFUSED in (r.page or ""), f"status={r.status} code={r.code} redirect={r.redirect}")
        check("and the page does not say which addresses are allowed",
              not re.search(r"\.nutfes|実行委員|委員会|committee", re.sub(r"<[^>]+>", " ", r.page or ""), re.I))
        check("and it says it is NUTMEG's sign-in (theme nutfes)", "NUTMEG" in (r.page or "") and 'id="nutfes-about"' in (r.page or ""))
        check("and leads back to the product's home_url",
              re.search(r'id="backToApplication"[^>]*href="http://localhost:9999/"|href="http://localhost:9999/"[^>]*id="backToApplication"', r.page or "")
              is not None)
        check(f"{email} has no Keycloak account", admin.user_by_email(email) is None)

    section("AUTH-3 account created on first login, nothing asked")
    tokens = login_ok("taro", secret=secret)
    taro = admin.user_by_email(GOOGLE_USERS["taro"][0])
    check("account exists and is enabled", taro is not None and taro["enabled"])
    check("email is verified (from Google)", taro and taro.get("emailVerified") is True)
    check("no required actions pending", taro and not taro.get("requiredActions"))
    status, links, _ = admin.call("GET", f"/{REALM}/users/{taro['id']}/federated-identity")
    check("linked to the google identity provider", status == 200 and [l["identityProvider"] for l in links] == ["google"], links)
    noyear = login("noyear", CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
    check("an address without the two-digit year is allowed, as in the PoC", noyear.code is not None)

    section("AUTH-5 token contents")
    idt, at = jwt_claims(tokens["id_token"]), jwt_claims(tokens["access_token"])
    check("iss", idt.get("iss") == ISSUER, idt.get("iss"))
    check("aud is the client", idt.get("aud") == CONFIDENTIAL or CONFIDENTIAL in (idt.get("aud") or []), idt.get("aud"))
    check("sub is the Keycloak user ID", idt.get("sub") == taro["id"], idt.get("sub"))
    check("email", idt.get("email") == GOOGLE_USERS["taro"][0])
    check("email_verified", idt.get("email_verified") is True)
    check("name", idt.get("name") == "Taro Yamada", idt.get("name"))
    for claim in ["realm_access", "resource_access", "groups", "roles"]:
        check(f"no {claim} in the ID token or access token", claim not in idt and claim not in at)
    again = login_ok("taro", secret=secret)
    check("a later login (post broker login flow) keeps the same sub", jwt_claims(again["id_token"])["sub"] == taro["id"])

    section("AUTH-6 clients")
    r = login("hanako", PUBLIC, PUBLIC_REDIRECT)
    status, pub_tokens, _ = exchange(PUBLIC, PUBLIC_REDIRECT, r.code, r.verifier)
    check("public client: code + PKCE, no secret", status == 200 and "id_token" in pub_tokens, f"{status} {pub_tokens}")
    r = login("hanako", PUBLIC, PUBLIC_REDIRECT)
    status, body, _ = exchange(PUBLIC, PUBLIC_REDIRECT, r.code)
    check("code without code_verifier is refused", status == 400 and body.get("error") == "invalid_grant", f"{status} {body}")
    r = login("hanako", PUBLIC, PUBLIC_REDIRECT, pkce=False)
    check("authorization request without PKCE is refused", r.code is None and r.error == "invalid_request", f"{r.error} {r.status}")
    r = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
    status, body, _ = exchange(CONFIDENTIAL, CONFIDENTIAL_REDIRECT, r.code, r.verifier)
    check("confidential client without its secret is refused", status == 401, f"{status} {body}")
    r = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT + "/extra")
    check("redirect URI must match exactly", r.code is None and r.status == 400 and "redirect_uri" in (r.page or ""), f"{r.status}")
    r = login("hanako", CONFIDENTIAL, "http://localhost:9999/callback?x=1")
    check("redirect URI with an extra query is refused", r.code is None and r.status == 400, f"{r.status}")

    section("AUTH-7 RP-initiated logout")
    b = Browser()
    r = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT, browser=b)
    status, h_tokens, _ = exchange(CONFIDENTIAL, CONFIDENTIAL_REDIRECT, r.code, r.verifier, secret)
    out = b.request("GET", f"{OIDC}/logout?" + urllib.parse.urlencode({
        "id_token_hint": h_tokens["id_token"], "post_logout_redirect_uri": CONFIDENTIAL_LOGGED_OUT, "state": "bye"}))
    check("logout redirects to the registered post-logout URI", out.status == 302 and (out.location or "").startswith(CONFIDENTIAL_LOGGED_OUT + "?state=bye"),
          f"{out.status} {out.location}")
    status, body, _ = refresh(CONFIDENTIAL, h_tokens["refresh_token"], secret)
    check("the session is gone: refresh fails", status == 400 and body.get("error") == "invalid_grant", f"{status} {body}")
    b = Browser()
    r = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT, browser=b)
    status, h_tokens, _ = exchange(CONFIDENTIAL, CONFIDENTIAL_REDIRECT, r.code, r.verifier, secret)
    out = b.request("GET", f"{OIDC}/logout?" + urllib.parse.urlencode({
        "id_token_hint": h_tokens["id_token"], "post_logout_redirect_uri": "http://localhost:9999/elsewhere"}))
    check("an unregistered post-logout URI is refused", out.status == 400, f"{out.status} {out.location}")

    section("AUTH-4 disabling a user ends their sessions")
    conf = login_ok("taro", secret=secret)
    pub = login_ok("taro", PUBLIC, PUBLIC_REDIRECT)
    status, sessions, _ = admin.call("GET", f"/{REALM}/users/{taro['id']}/sessions")
    check("taro has live sessions before", status == 200 and len(sessions) >= 1, sessions)
    receiver.received.clear()
    status, body, _ = admin.call("PUT", f"/{REALM}/users/{taro['id']}", body={"enabled": False})
    check("admin disables taro", status == 204, f"{status} {body}")
    status, sessions, _ = admin.call("GET", f"/{REALM}/users/{taro['id']}/sessions")
    check("all of taro's sessions are gone at once", status == 200 and sessions == [], sessions)
    check("the product got a back-channel logout for taro", receiver.wait_for(taro["id"]), receiver.received)
    status, body, _ = refresh(CONFIDENTIAL, conf["refresh_token"], secret)
    check("refresh fails (confidential)", status == 400 and body.get("error") == "invalid_grant", f"{status} {body}")
    status, body, _ = refresh(PUBLIC, pub["refresh_token"])
    check("refresh fails (public)", status == 400 and body.get("error") == "invalid_grant", f"{status} {body}")
    status, body, _ = http_json("GET", f"{OIDC}/userinfo", token=conf["access_token"])
    check("the old access token is refused at userinfo", status == 401, f"{status}")
    status, body, _ = http_json("POST", f"{OIDC}/token/introspect", form={"token": conf["access_token"]}, basic=(CONFIDENTIAL, secret))
    check("the old access token introspects as inactive", status == 200 and body.get("active") is False, body)
    r = login("taro", CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
    check("a new login is refused", r.code is None, f"redirect={r.redirect}")
    check("taro was not re-created", admin.user_by_email(GOOGLE_USERS["taro"][0])["id"] == taro["id"])
    status, _, _ = admin.call("PUT", f"/{REALM}/users/{taro['id']}", body={"enabled": True})
    r = login("taro", CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
    check("re-enabled taro can log in again", status == 204 and r.code is not None)

    section("AUTH-8 session lengths")
    for realm in (REALM,):
        status, rep, _ = admin.call("GET", f"/{realm}")
        check(f"SSO session idle {SSO_IDLE}s, max {SSO_MAX}s, access token {ACCESS_TOKEN}s",
              status == 200 and (rep.get("ssoSessionIdleTimeout"), rep.get("ssoSessionMaxLifespan"), rep.get("accessTokenLifespan"))
              == (SSO_IDLE, SSO_MAX, ACCESS_TOKEN),
              f"{rep.get('ssoSessionIdleTimeout')} {rep.get('ssoSessionMaxLifespan')} {rep.get('accessTokenLifespan')}")
    t = login_ok("hanako", secret=secret)
    at, rt = jwt_claims(t["access_token"]), jwt_claims(t["refresh_token"])
    check("the access token lasts 5 minutes", at["exp"] - at["iat"] == ACCESS_TOKEN, at["exp"] - at["iat"])
    check("the refresh token lasts as long as the SSO session (1 day)", rt["exp"] - rt["iat"] == SSO_IDLE, rt["exp"] - rt["iat"])
    status, body, _ = refresh(CONFIDENTIAL, t["refresh_token"], secret)
    check("a refresh within the session gives a new access token", status == 200 and "access_token" in body, f"{status} {body}")

    section("One account across clients (screens) of the realm")
    b = Browser()
    r1 = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT, browser=b)
    status1, t1, _ = exchange(CONFIDENTIAL, CONFIDENTIAL_REDIRECT, r1.code, r1.verifier, secret)
    r2 = login(None, PUBLIC, PUBLIC_REDIRECT, browser=b)
    status2, t2, _ = exchange(PUBLIC, PUBLIC_REDIRECT, r2.code, r2.verifier) if r2.code else (None, {}, None)
    check("logged in on one client, the same browser gets into another without seeing Google (SSO)",
          status1 == 200 and status2 == 200 and not any(f"/realms/{MOCK_REALM}/" in h for h in r2.hops),
          f"{status1} {status2} hops={r2.hops}")
    hanako = admin.user_by_email(GOOGLE_USERS["hanako"][0])
    sub1, sub2 = jwt_claims(t1["id_token"])["sub"], jwt_claims(t2.get("id_token", "e30.e30."))["sub"] if status2 == 200 else None
    check("both clients see the same account (same iss and sub)", sub1 == sub2 == hanako["id"], f"{sub1} {sub2}")
    check("and the same Keycloak session (sid)",
          jwt_claims(t1["id_token"]).get("sid") == jwt_claims(t2["id_token"]).get("sid") if status2 == 200 else False)
    status, users, _ = admin.call("GET", f"/{REALM}/users?email={urllib.parse.quote(GOOGLE_USERS['hanako'][0])}&exact=true")
    check("there is exactly one account for that address", status == 200 and len(users) == 1, users)
    status, sessions, _ = admin.call("GET", f"/{REALM}/users/{hanako['id']}/sessions")
    s = [x for x in sessions if x["id"] == jwt_claims(t1["id_token"]).get("sid")]
    check("that one session lists both clients", s and set(s[0]["clients"].values()) >= {CONFIDENTIAL, PUBLIC}, sessions)
    r = login("outsider", PUBLIC, PUBLIC_REDIRECT)
    check("an address outside the pattern is refused on every staff-only client", r.code is None and r.status == 403, f"{r.status}")
    admin.call("PUT", f"/{REALM}/users/{hanako['id']}", body={"enabled": False})
    s_conf, _, _ = refresh(CONFIDENTIAL, t1["refresh_token"], secret)
    s_pub, _, _ = refresh(PUBLIC, t2["refresh_token"]) if status2 == 200 else (None, None, None)
    check("disabling the one account locks out every client", s_conf == 400 and s_pub == 400, f"{s_conf} {s_pub}")
    admin.call("PUT", f"/{REALM}/users/{hanako['id']}", body={"enabled": True})

    section("Accounts")
    status, users, _ = admin.call("GET", f"/{REALM}/users?max=100")
    emails = sorted(u.get("email") for u in users)
    expected = sorted(GOOGLE_USERS[u][0] for u in ["taro", "hanako", "noyear"])
    check("only the allowed people have accounts", emails == expected, emails)

    master_realm(admin)
    bulk_disable(admin, secret)
    general_users(admin, secret)

    print()
    if FAILURES:
        print(f"{len(FAILURES)} check(s) failed")
        sys.exit(1)
    print("all checks passed")


def master_realm(admin):
    """Module master: Terraform's own client and the permanent administrators replace the bootstrap ones."""
    section("Master realm (administrators)")
    status, realm, _ = admin.call("GET", "/master")
    check("brute-force detection is on: 5 misses, temporary lockout",
          status == 200 and realm.get("bruteForceProtected") is True and realm.get("failureFactor") == 5
          and realm.get("permanentLockout") is False, f"{status}")
    check("the admin console session is short (30 minutes idle, 10 hours at most)",
          realm.get("ssoSessionIdleTimeout") == 30 * 60 and realm.get("ssoSessionMaxLifespan") == 10 * 60 * 60,
          f"{realm.get('ssoSessionIdleTimeout')} {realm.get('ssoSessionMaxLifespan')}")
    check("sign-up and password reset are off", realm.get("registrationAllowed") is False
          and realm.get("resetPasswordAllowed") is False)
    status, events, _ = admin.call("GET", "/master/events/config")
    check("login and admin events are recorded", status == 200 and events.get("eventsEnabled") is True
          and events.get("adminEventsEnabled") is True, events)

    username = os.environ["E2E_ADMIN_USERNAME"]
    status, found, _ = admin.call("GET", "/master/users?" + urllib.parse.urlencode(
        {"username": username, "exact": "true", "briefRepresentation": "false"}))
    person = found[0] if status == 200 and found else None
    check("the permanent administrator exists and is enabled", person is not None and person["enabled"], found)
    if person is None:
        return
    status, roles, _ = admin.call("GET", f"/master/users/{person['id']}/role-mappings/realm")
    check("and has the admin role", status == 200 and "admin" in [r["name"] for r in roles], roles)
    check("and must change the one-time password and set up TOTP at the first login",
          {"UPDATE_PASSWORD", "CONFIGURE_TOTP"} <= set(person.get("requiredActions") or []),
          person.get("requiredActions"))

    status, users, _ = admin.call("GET", "/master/users?" + urllib.parse.urlencode(
        {"q": "is_temporary_admin:true", "briefRepresentation": "false"}))
    status2, clients, _ = admin.call("GET", "/master/clients?first=0&max=1000")
    temp = lambda o: "true" in (o.get("attributes") or {}).get("is_temporary_admin", [])
    check("no temporary (bootstrap) administrator or client is left",
          status == 200 and status2 == 200 and not [u for u in users if temp(u)] and not [c for c in clients if temp(c)],
          f"{[u['username'] for u in users]} {[c['clientId'] for c in clients if temp(c)]}")

    # Guessing a password. A throwaway user without required actions, so the right password works
    # before (e2e-admin's pending actions would make every password grant fail anyway). admin-cli
    # is the console's own client and allows the password grant.
    probe, probe_pw = "e2e-lockout-probe", "probe-" + secrets.token_hex(12)
    status, _, headers = admin.call("POST", "/master/users", {
        "username": probe, "enabled": True, "email": "probe@example.org", "emailVerified": True,
        "firstName": "Probe", "lastName": "User",
        "credentials": [{"type": "password", "value": probe_pw, "temporary": False}]})
    probe_id = (headers.get("Location") or "").rsplit("/", 1)[-1] if status == 201 else None

    def grant(password):
        return http_json("POST", f"{KC}/realms/master/protocol/openid-connect/token", form={
            "grant_type": "password", "client_id": "admin-cli", "username": probe, "password": password})

    status, body, _ = grant(probe_pw)
    check("a master user logs in with the right password", status == 200, f"{status} {body}")
    for _ in range(5):
        grant("wrong-guess-" + secrets.token_hex(4))
    status, bf, _ = admin.call("GET", f"/master/attack-detection/brute-force/users/{probe_id}")
    check("5 wrong passwords lock the user out", status == 200 and bf.get("disabled") is True, bf)
    status, body, _ = grant(probe_pw)
    check("even the right password is refused while locked",
          status == 400 and isinstance(body, dict) and body.get("error") == "invalid_grant", f"{status} {body}")
    status, _, _ = admin.call("DELETE", f"/master/attack-detection/brute-force/users/{probe_id}")
    check("another administrator can lift the lockout", status == 204, f"{status}")
    status, body, _ = grant(probe_pw)
    check("and the right password works again", status == 200, f"{status} {body}")
    admin.call("DELETE", f"/master/users/{probe_id}")


def run_script(*args):
    """scripts/disable-users.py with these arguments: (exit code, output)."""
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts", "disable-users.py")
    r = subprocess.run([sys.executable, "-I", script, *args], capture_output=True, encoding="utf-8", timeout=120)
    return r.returncode, r.stdout + r.stderr


def bulk_disable(admin, secret):
    """scripts/disable-users.py: everyone of one entrance year at once, and nobody else."""
    section("Bulk disable by entrance year (scripts/disable-users.py)")
    hanako = admin.user_by_email(GOOGLE_USERS["hanako"][0])
    taro = admin.user_by_email(GOOGLE_USERS["taro"][0])
    noyear = admin.user_by_email(GOOGLE_USERS["noyear"][0])
    tokens = login_ok("hanako", secret=secret)

    code, out = run_script("--year", "23")
    still = admin.user_by_email(GOOGLE_USERS["hanako"][0])
    check("a dry run lists the 23 entrants only and changes nothing",
          code == 0 and GOOGLE_USERS["hanako"][0] in out and GOOGLE_USERS["taro"][0] not in out
          and still["enabled"], out)

    code, out = run_script("--year", "22", "--registered-before", "2000-01-01")
    check("--registered-before narrows it down (nobody registered before 2000)", code == 0 and "0 to disable" in out, out)
    tomorrow = (time.strftime("%Y-%m-%d", time.localtime(time.time() + 2 * 86400)))
    code, out = run_script("--year", "22", "--registered-before", tomorrow)
    check("both must match (22 entrants registered before the day after tomorrow)",
          code == 0 and GOOGLE_USERS["taro"][0] in out and GOOGLE_USERS["hanako"][0] not in out, out)

    code, out = run_script("--year", "23", "--yes")
    after = {k: admin.user_by_email(GOOGLE_USERS[k][0])["enabled"] for k in ("hanako", "taro", "noyear")}
    check("--yes disables the 23 entrants", code == 0 and after["hanako"] is False, f"{after} {out}")
    check("and nobody else (22 entrants, addresses without a year)", after["taro"] and after["noyear"], after)
    status, sessions, _ = admin.call("GET", f"/{REALM}/users/{hanako['id']}/sessions")
    check("their sessions end at once, as when disabled in the console", status == 200 and sessions == [], sessions)
    status, body, _ = refresh(CONFIDENTIAL, tokens["refresh_token"], secret)
    check("and their refresh is refused", status == 400 and body.get("error") == "invalid_grant", f"{status} {body}")
    code, out = run_script("--year", "23", "--yes")
    check("running it again finds nothing to do", code == 0 and "0 to disable, 1 already disabled" in out, out)
    admin.call("PUT", f"/{REALM}/users/{hanako['id']}", body={"enabled": True})


def general_users(admin, secret):
    """Screens open to general users (staff_only = false), and what stays closed everywhere else."""
    general_secret = os.environ["E2E_GENERAL_SECRET"]
    status, group, _ = admin.call("GET", f"/{REALM}/group-by-path/{urllib.parse.quote(STAFF_GROUP)}")
    assert status == 200, f"group {STAFF_GROUP}: {status} {group}"

    def staff_emails():
        status, members, _ = admin.call("GET", f"/{REALM}/groups/{group['id']}/members?max=1000")
        assert status == 200, members
        return {m.get("email") for m in members}

    def accounts(email):
        status, users, _ = admin.call("GET", f"/{REALM}/users?" + urllib.parse.urlencode({"email": email, "exact": "true"}))
        assert status == 200, users
        return users

    def idp_links(user):
        status, links, _ = admin.call("GET", f"/{REALM}/users/{user['id']}/federated-identity")
        return [l["identityProvider"] for l in links] if status == 200 else None

    def login_page():
        b = Browser()
        verifier, challenge = pkce_pair()
        page = b.request("GET", auth_url(GENERAL, GENERAL_REDIRECT, challenge))
        return b, verifier, page

    def password_login(username, password):
        """(code, last page): the email address and password on the login page of e2e-general."""
        b, verifier, page = login_page()
        action = form_action(page.body, "kc-form-login")
        if not action:
            return None, page
        _, page, redirect = walk(b, action, form={"username": username, "password": password, "credentialId": ""},
                                 stop=GENERAL_REDIRECT)
        return code_of(redirect), page

    def ask_reset(address):
        """The forgotten-password form of e2e-general: (page after sending, mail IDs before)."""
        b, _, page = login_page()
        url, page, _ = walk(b, link_in(page.body, "login-actions/reset-credentials"))
        seen = mail_ids(address)
        _, page, _ = walk(b, urllib.parse.urljoin(url, form_action(page.body, "kc-reset-password-form")), form={"username": address})
        return b, page, seen

    section("Screens open to general users: the login page")
    b, _, page = login_page()
    body = page.body if page.status == 200 else ""
    check("shows NUTMEG's login page instead of going straight to Google",
          form_action(body, "kc-form-login") is not None and "NUTMEG" in body and 'id="nutfes-about"' in body,
          f"{page.status} {page.location}")
    check("「Google でログイン」 first, then the email address and the password",
          0 <= body.find('id="social-google"') < body.find('id="kc-form-login"')
          and re.search(r'id="social-google".*?でログイン', body, re.S) is not None)
    check("with sign-up and a forgotten password", link_in(body, "login-actions/registration") is not None
          and link_in(body, "login-actions/reset-credentials") is not None)
    icon = re.search(r'<img src="([^"]+/img/social/google\.svg)"', body)
    logo = b.request("GET", urllib.parse.urljoin(KC, icon.group(1))) if icon else None
    check("the Google logo loads", logo is not None and logo.status == 200 and "<svg" in logo.body, icon and logo and logo.status)
    _, challenge = pkce_pair()
    hint = Browser().request("GET", auth_url(GENERAL, GENERAL_REDIRECT, challenge, {"kc_idp_hint": "google"}))
    check("a product may still go straight to Google (kc_idp_hint=google)",
          hint.status in (302, 303) and f"/realms/{REALM}/broker/google/login" in (hint.location or ""), f"{hint.status} {hint.location}")

    section("Screens open to general users: Google")
    out_email = GOOGLE_USERS["outsider"][0]
    b = Browser()
    r = login("outsider", GENERAL, GENERAL_REDIRECT, browser=b)
    check(f"{out_email} (not a staff address) gets in through Google, asked nothing", r.code is not None,
          f"status={r.status} error={r.error} page={(r.page or '')[:300]}")
    status, tokens, _ = exchange(GENERAL, GENERAL_REDIRECT, r.code, r.verifier, general_secret) if r.code else (None, {}, None)
    outsider = admin.user_by_email(out_email)
    check("and gets an account: email verified by Google, nothing pending",
          outsider is not None and outsider.get("emailVerified") is True and not outsider.get("requiredActions"), outsider)
    check("not in 実行委員", out_email not in staff_emails())
    idt = jwt_claims(tokens["id_token"]) if status == 200 else {}
    check("its tokens are like staff's: the email, no roles or groups",
          idt.get("email") == out_email and not {"realm_access", "resource_access", "groups", "roles"} & set(idt), idt)
    status, body, _ = refresh(GENERAL, tokens.get("refresh_token", ""), general_secret)
    check("refresh works on the open screen", status == 200, f"{status} {body}")
    r = login("unverified", GENERAL, GENERAL_REDIRECT)
    check("an address Google has not verified is refused here too (403), and gets no account",
          r.code is None and r.status == 403 and MSG_REFUSED in (r.page or "")
          and admin.user_by_email(GOOGLE_USERS["unverified"][0]) is None, f"{r.status}")

    section("Staff-only screens keep general users out")
    r = login(None, CONFIDENTIAL, CONFIDENTIAL_REDIRECT, browser=b)
    check("signed in on an open screen, the same browser is refused on a staff-only screen (SSO)",
          r.code is None and MSG_REFUSED in (r.page or ""), f"status={r.status} redirect={r.redirect}")
    check("and only told this address cannot sign in, with the way back to the product",
          'id="backToApplication"' in (r.page or "") and not re.search(r"\.nutfes|実行委員|restricted", re.sub(r"<[^>]+>", " ", r.page or ""), re.I))
    r = login("outsider", PUBLIC, PUBLIC_REDIRECT)
    check("a new Google login on a staff-only screen is refused too", r.code is None and MSG_REFUSED in (r.page or ""),
          f"status={r.status} redirect={r.redirect}")
    check("and makes no second account", len(accounts(out_email)) == 1)

    section("Staff: 実行委員, on both kinds of screens")
    check("staff who signed in through Google are in 実行委員",
          {GOOGLE_USERS[k][0] for k in ("taro", "hanako", "noyear")} <= staff_emails(), staff_emails())
    r = login("hanako", GENERAL, GENERAL_REDIRECT)
    check("staff get into open screens too, through Google", r.code is not None, f"{r.status}")
    hanako = admin.user_by_email(GOOGLE_USERS["hanako"][0])
    tokens = login_ok("hanako", secret=secret)
    status, _, _ = admin.call("DELETE", f"/{REALM}/users/{hanako['id']}/groups/{group['id']}")
    status_r, body, _ = refresh(CONFIDENTIAL, tokens["refresh_token"], secret)
    check("taken out of 実行委員, their next refresh on a staff-only screen is refused",
          status == 204 and status_r == 400 and isinstance(body, dict) and body.get("error") == "invalid_grant", f"{status} {status_r} {body}")
    r = login("hanako", CONFIDENTIAL, CONFIDENTIAL_REDIRECT)
    check("their next Google login puts a staff address back in (membership follows the address for now)",
          r.code is not None and GOOGLE_USERS["hanako"][0] in staff_emails(), f"{r.status}")

    section("Sign-up with an email address")
    email, password = GOOGLE_USERS["sanka"][0], "Sanka-" + secrets.token_hex(8)
    b, verifier, page = login_page()
    url, page, _ = walk(b, link_in(page.body, "login-actions/registration"))
    body = page.body
    check("the sign-up page asks only for the email address",
          form_action(body, "kc-register-form") is not None and 'name="email"' in body
          and 'name="password"' not in body and 'name="firstName"' not in body, f"{page.status}")
    check("and points to Google, in the NUTMEG theme", 'id="nutfes-register-google"' in body and 'id="nutfes-about"' in body)
    seen = mail_ids(email)
    url, page, _ = walk(b, urllib.parse.urljoin(url, form_action(body, "kc-register-form") or ""), form={"email": email})
    user = admin.user_by_email(email)
    status, creds, _ = admin.call("GET", f"/{REALM}/users/{user['id']}/credentials") if user else (None, None, None)
    check("sending it makes the account, unverified and without a password yet",
          user is not None and user.get("emailVerified") is False and status == 200 and creds == []
          and {"VERIFY_EMAIL", "UPDATE_PASSWORD"} <= set(user.get("requiredActions") or []), f"{user} {creds}")
    check("and says a confirmation email was sent", "login-verify-email.ftl" in page.body, f"{page.status} {page.body[:300]}")
    link = new_mail_link(email, seen)
    check("the email arrives with a link", link is not None)
    url, page, redirect = walk(b, link or url)
    action = form_action(page.body, "kc-passwd-update-form")
    check("the link leads to choosing the password", action is not None, f"{page.status} {redirect} {page.body[:300]}")
    url, page, redirect = walk(b, urllib.parse.urljoin(url, action or ""), form={"password-new": password, "password-confirm": password},
                               stop=GENERAL_REDIRECT)
    code = code_of(redirect)
    status, tokens, _ = exchange(GENERAL, GENERAL_REDIRECT, code, verifier, general_secret) if code else (None, {}, None)
    check("then they are signed in to the screen", status == 200, f"{page.status} {redirect} {tokens}")
    user = admin.user_by_email(email)
    check("the address is verified, nothing pending, the username is the address, not in 実行委員",
          user["emailVerified"] is True and not user.get("requiredActions") and user["username"] == email
          and email not in staff_emails(), user)
    code, page = password_login(email, password)
    check("they sign in with the email address and the password", code is not None, f"{page.status}")
    code, page = password_login(email, "wrong-" + password)
    check("a wrong password is refused", code is None and form_action(page.body, "kc-form-login") is not None
          and "無効なユーザー名またはパスワードです" in page.body, f"{page.status}")

    section("Sign-up refused, leaving no account")
    for client_id, redirect_uri, address, expected, what in (
            (CONFIDENTIAL, CONFIDENTIAL_REDIRECT, "closed@example.org", "この画面からは登録できません", "from a staff-only screen (prompt=create)"),
            (GENERAL, GENERAL_REDIRECT, "25.shinnyu.nutfes@gmail.com", "「Google でログイン」から入ってください", "with a staff address")):
        b = Browser()
        _, challenge = pkce_pair()
        url, page, _ = walk(b, auth_url(client_id, redirect_uri, challenge, {"prompt": "create"}))
        action = form_action(page.body, "kc-register-form")
        url, page, _ = walk(b, urllib.parse.urljoin(url, action), form={"email": address}) if action else (url, page, None)
        check(f"{what}: {expected}", action is not None and expected in page.body and admin.user_by_email(address) is None,
              f"{page.status} {page.body[:300]}")

    section("Google for an account made with a password: linked only after an email")
    b = Browser()
    r = login("sanka", GENERAL, GENERAL_REDIRECT, browser=b)
    page = r.page or ""
    action = form_action(page, "kc-register-form")
    check("Google with the same address: Keycloak asks first, and only offers to link",
          r.code is None and action is not None and 'id="linkAccount"' in page and 'id="updateProfile"' not in page
          and 'id="nutfes-link-intro"' in page, f"status={r.status} redirect={r.redirect} {page[:300]}")
    seen = mail_ids(email)
    url, page, redirect = walk(b, urllib.parse.urljoin(r.hops[-1], action or ""), form={"submitAction": "linkAccount"}, stop=GENERAL_REDIRECT)
    check("pressing it sends an email and links nothing yet",
          redirect is None and 'id="instruction1"' in page.body and idp_links(user) == [], f"{page.status} {redirect}")
    link = new_mail_link(email, seen)
    url, page, redirect = walk(b, link, stop=GENERAL_REDIRECT) if link else (url, page, None)
    code = code_of(redirect)
    status, tokens, _ = exchange(GENERAL, GENERAL_REDIRECT, code, r.verifier, general_secret) if code else (None, {}, None)
    check("the emailed link links Google and signs them in", status == 200, f"{link} {page.status} {redirect} {page.body[:300]}")
    check("to the same account, still one", status == 200 and jwt_claims(tokens["id_token"])["sub"] == user["id"]
          and idp_links(user) == ["google"] and len(accounts(email)) == 1)
    check("and the next Google login goes straight in", login("sanka", GENERAL, GENERAL_REDIRECT).code is not None)

    section("Forgotten password")
    new_password = "Sanka-" + secrets.token_hex(8)
    b, page, seen = ask_reset(email)
    check("the reset form says an email is on its way", "詳細な手順を記載したメール" in page.body, f"{page.status} {page.body[:300]}")
    link = new_mail_link(email, seen)
    url, page, redirect = walk(b, link) if link else (None, page, None)
    action = form_action(page.body, "kc-passwd-update-form")
    check("its link leads to a new password", action is not None, f"{link} {page.status} {page.body[:300]}")
    url, page, redirect = walk(b, urllib.parse.urljoin(url, action or ""), form={"password-new": new_password, "password-confirm": new_password},
                               stop=GENERAL_REDIRECT)
    check("then into the screen", code_of(redirect) is not None, f"{page.status} {redirect} {page.body[:300]}")
    check("the new password works and the old one no longer",
          password_login(email, new_password)[0] is not None and password_login(email, password)[0] is None)

    section("Staff never sign in with a password (AUTH-1)")
    for address in (GOOGLE_USERS["taro"][0], "26.nobody.nutfes@gmail.com"):
        _, page, seen = ask_reset(address)
        time.sleep(1)
        check(f"forgotten password for {address}: no email, told to use Google (the same whether or not the account exists)",
              MSG_USE_GOOGLE in page.body and form_action(page.body, "kc-form-login") is not None and mail_ids(address) == seen,
              f"{page.status} {page.body[:300]}")
    staff_password = "Staff-" + secrets.token_hex(8)
    status, _, _ = admin.call("PUT", f"/{REALM}/users/{hanako['id']}/reset-password",
                              {"type": "password", "value": staff_password, "temporary": False})
    code, page = password_login(GOOGLE_USERS["hanako"][0], staff_password)
    check("even with a password an admin set, staff are sent back to use Google",
          status == 204 and code is None and MSG_USE_GOOGLE in page.body and form_action(page.body, "kc-form-login") is not None,
          f"{status} {page.status} {page.body[:300]}")
    status, creds, _ = admin.call("GET", f"/{REALM}/users/{hanako['id']}/credentials")
    for cred in creds or []:
        admin.call("DELETE", f"/{REALM}/users/{hanako['id']}/credentials/{cred['id']}")

    section("Realm settings for general users")
    status, rep, _ = admin.call("GET", f"/{REALM}")
    check("sign-up, password reset and email verification are on; the username is the email address",
          status == 200 and rep.get("registrationAllowed") and rep.get("resetPasswordAllowed") and rep.get("verifyEmail")
          and rep.get("registrationEmailAsUsername"), rep)
    check("guessing passwords: 10 misses lock the account for a while (not for good)",
          rep.get("bruteForceProtected") is True and rep.get("failureFactor") == 10 and rep.get("permanentLockout") is False)
    check("passwords: at least 12 characters, not the address", "length(12)" in (rep.get("passwordPolicy") or "")
          and "notEmail" in (rep.get("passwordPolicy") or ""), rep.get("passwordPolicy"))

    section("Bulk disable leaves general users alone")
    r = login("lookalike", GENERAL, GENERAL_REDIRECT)
    code, out = run_script("--year", "22")
    check("a general user whose address starts with 22. is not listed for --year 22, staff are",
          r.code is not None and code == 0 and GOOGLE_USERS["taro"][0] in out and GOOGLE_USERS["lookalike"][0] not in out, out)

    section("Accounts")
    status, users, _ = admin.call("GET", f"/{REALM}/users?max=100")
    emails = sorted(u.get("email") for u in users)
    expected = sorted(GOOGLE_USERS[u][0] for u in ["taro", "hanako", "noyear", "outsider", "lookalike", "sanka"])
    check("staff, and general users who came through an open screen; nobody refused", emails == expected, emails)


def setup_mock():
    """(Re)creates the mock Google realm with the people in GOOGLE_USERS."""
    admin = Admin()
    admin.call("DELETE", f"/{MOCK_REALM}")
    status, body, _ = admin.call("POST", "", body={"realm": MOCK_REALM, "enabled": True, "displayName": "Mock Google"})
    assert status == 201, f"create realm: {status} {body}"
    status, body, _ = admin.call("POST", f"/{MOCK_REALM}/clients", body={
        "clientId": "nutfes-broker", "publicClient": False, "secret": os.environ["E2E_MOCK_CLIENT_SECRET"],
        "standardFlowEnabled": True, "directAccessGrantsEnabled": False,
        "redirectUris": [f"{ISSUER}/broker/google/endpoint"]})
    assert status == 201, f"create client: {status} {body}"
    for username, (email, verified, first, last) in GOOGLE_USERS.items():
        status, body, _ = admin.call("POST", f"/{MOCK_REALM}/users", body={
            "username": username, "email": email, "emailVerified": verified, "firstName": first, "lastName": last,
            "enabled": True, "credentials": [{"type": "password", "value": PASSWORD, "temporary": False}]})
        assert status == 201, f"create user {username}: {status} {body}"
    print(f"mock Google realm ready at {KC}/realms/{MOCK_REALM}")


if __name__ == "__main__":
    # Japanese in the output, also where the locale is not UTF-8 (-I ignores PYTHONIOENCODING).
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    {"setup-mock": setup_mock, "run": run}[sys.argv[1]]()

"""Sign in to a running Home Assistant through a running Dex, the way a browser does."""

import base64
import html
import http.cookiejar
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HA = "http://127.0.0.1:8123"
CLIENT_ID = f"{HA}/"
REDIRECT = f"{HA}/?auth_callback=1"
OWNER = "owner@example.com"
STRANGER = "stranger@example.com"


class Browser:
    """Keeps cookies and follows redirects."""

    def __init__(self):
        jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))

    def open(self, url, *, form=None, body=None, token=None):
        headers, data = {}, None
        if form is not None:
            data = urllib.parse.urlencode(form).encode()
        if body is not None:
            data = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        if token:
            headers["Authorization"] = f"Bearer {token}"
        request = urllib.request.Request(url, data=data, headers=headers)
        try:
            response = self.opener.open(request, timeout=30)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            return response.status, response.geturl(), response.read().decode()


def check(condition, message):
    if not condition:
        sys.exit(f"FAILED: {message}")
    print(f"ok: {message}")


def wait(url, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            if Browser().open(url)[0] == 200:
                return
        except OSError:
            pass
        time.sleep(1)
    sys.exit(f"FAILED: {url} did not answer within {seconds} seconds")


def dex_login(browser, email):
    """Go from Home Assistant's login page through Dex and back. Returns the last status and address."""
    query = urllib.parse.urlencode(
        {"response_type": "code", "client_id": CLIENT_ID, "redirect_uri": REDIRECT}
    )
    start = base64.b64encode(f"{HA}/auth/authorize?{query}".encode()).decode()
    status, url, page = browser.open(
        f"{HA}/auth/oidc/welcome?{urllib.parse.urlencode({'redirect_uri': start})}"
    )
    target = re.search(r'decodeURIComponent\("([^"]+)"\)', page)
    check(status == 200 and target, f"Home Assistant sends {email} to Dex ({status} {url})")
    status, url, page = browser.open(urllib.parse.unquote(target.group(1)))
    form = re.search(r'<form method="post" action="([^"]+)"', page)
    check(status == 200 and form, f"Dex shows its login form ({status})")
    action = urllib.parse.urljoin(url, html.unescape(form.group(1)))
    status, url, _ = browser.open(action, form={"login": email, "password": "password"})
    return status, url


def main():
    # Home Assistant answers before its integrations are loaded, so wait for the sign-in page itself.
    wait(f"{HA}/auth/oidc/welcome", 180)

    if "--first-start" in sys.argv:
        status, _, page = Browser().open(
            f"{HA}/api/onboarding/users",
            body={
                "client_id": CLIENT_ID,
                "name": "Owner",
                "username": OWNER,
                "password": "only-for-this-test",
                "language": "en",
            },
        )
        check(status == 200, f"the owner account accepts an email as its username ({status} {page[:200]})")

    status, url = dex_login(Browser(), STRANGER)
    check(status == 403, f"someone without a Home Assistant user is refused ({status} {url})")

    browser = Browser()
    status, url = dex_login(browser, OWNER)
    check(status == 200 and "/auth/authorize" in url, f"the owner returns from Dex ({status})")

    providers = json.loads(browser.open(f"{HA}/auth/providers")[2])
    providers = providers["providers"] if isinstance(providers, dict) else providers
    oidc = next((p for p in providers if p["type"] == "auth_oidc"), None)
    check(oidc, "Home Assistant offers the Dex sign-in")
    status, _, page = browser.open(
        f"{HA}/auth/login_flow",
        body={
            "client_id": CLIENT_ID,
            "handler": [oidc["type"], oidc["id"]],
            "redirect_uri": REDIRECT,
        },
    )
    step = json.loads(page) if status == 200 else {}
    check(step.get("type") == "create_entry", f"the owner is signed in ({status} {step.get('type')} {step.get('reason')})")
    status, _, page = browser.open(
        f"{HA}/auth/token",
        form={"grant_type": "authorization_code", "code": step["result"], "client_id": CLIENT_ID},
    )
    check(status == 200, f"Home Assistant issues a session ({status})")
    # Only an administrator may call this, so it also shows that Dex linked to the owner's user.
    status, _, page = browser.open(
        f"{HA}/api/config/core/check_config", body={}, token=json.loads(page)["access_token"]
    )
    check(status == 200 and json.loads(page)["result"] == "valid", f"it is the owner's account, and the configuration is valid ({status})")


main()

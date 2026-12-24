# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Windows OAuth public client. Only short-lived access tokens reach the renderer."""
import base64
import ctypes
import hashlib
import hmac
import http.client
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import sys
import time
from urllib.parse import parse_qs, urlencode, urlsplit


SCOPE = "openid pilot/play"
LOOPBACK = "127.0.0.1"


class InvalidGrant(Exception):
    pass


def emit(event, **fields):
    # stdout is the private pipe to the parent game. Never log this stream.
    print(json.dumps({"event": event, **fields}, separators=(",", ":")), flush=True)


# What the sign-in may open: the provider's https pages or this PC's loopback callback, never a path. ShellExecute
# (os.startfile) runs whatever it is given, unlike a browser's argument list.
SIGN_IN_URL = re.compile(r"(?:https://[a-z0-9.-]+|http://127\.0\.0\.1:[0-9]{1,5})/[A-Za-z0-9/._~%&=+-]*(?:\?[A-Za-z0-9._~%&=+-]*)?")
# The desktop's own variables, without the game's: a default browser started here may be the player's everyday one
# and keeps this environment, as does whatever it opens later. No TRIGGER_ON_ variable is among them.
DESKTOP_ENVIRONMENT = {"SYSTEMROOT", "WINDIR", "SYSTEMDRIVE", "COMSPEC", "PATH", "PATHEXT", "USERPROFILE", "TEMP", "TMP",
                       "PROGRAMFILES", "PROGRAMFILES(X86)", "PROGRAMDATA", "USERNAME", "USERDOMAIN",
                       "USERDOMAIN_ROAMINGPROFILE", "COMPUTERNAME", "LOGONSERVER", "SESSIONNAME", "HOMEDRIVE", "HOMEPATH",
                       "ALLUSERSPROFILE", "PUBLIC", "COMMONPROGRAMFILES", "COMMONPROGRAMFILES(X86)", "COMMONPROGRAMW6432",
                       "PROGRAMW6432", "OS", "NUMBER_OF_PROCESSORS", "PROCESSOR_ARCHITECTURE", "PROCESSOR_IDENTIFIER",
                       "PROCESSOR_LEVEL", "PROCESSOR_REVISION", "DRIVERDATA", "ONEDRIVE"}


def launch_browser(url, directory, desktop_paths, *, private=False):
    # The browser belongs to the desktop, while the game has a
    # per-seat AppData profile. Only this single-threaded helper changes its environment.
    if not SIGN_IN_URL.fullmatch(url):
        raise ValueError("Unexpected sign-in address")
    saved = os.environ.copy()
    allowed = DESKTOP_ENVIRONMENT
    desktop = {k: v for k, v in saved.items() if k.upper() in allowed}
    for key in ("APPDATA", "LOCALAPPDATA"):
        path = desktop_paths.get(key, "")
        if not os.path.isabs(path) or not os.path.isdir(path):
            raise ValueError("Missing desktop profile")
        desktop[key] = path
    bundle = getattr(sys, "_MEIPASS", None)
    if bundle:
        # PyInstaller's private DLL directory must not propagate to an external program.
        set_directory = ctypes.WinDLL("kernel32", use_last_error=True).SetDllDirectoryW
        set_directory.argtypes = [ctypes.c_wchar_p]
        if not set_directory(None):
            raise ctypes.WinError(ctypes.get_last_error())
    try:
        os.environ.clear()
        os.environ.update(desktop)
        # Only the test harness needs a separate browser profile for each account on one PC.
        if saved.get("TRIGGER_ON_TEST_BROWSER_PROFILE") != "1":
            os.startfile(url)
            return

        browsers = ("Google/Chrome/Application/chrome.exe", "Microsoft/Edge/Application/msedge.exe")
        candidates = [Path(root) / suffix for suffix in (browsers if private else reversed(browsers))
                      for key in ("PROGRAMFILES", "PROGRAMFILES(X86)") if (root := saved.get(key))]
        browser = next((candidate for candidate in candidates if candidate.is_file()), None)
        if browser is None:
            raise ValueError("Install Chrome or Edge to sign in.")
        privacy = ["--incognito"] if private else []
        subprocess.Popen([str(browser), f"--user-data-dir={directory}", "--no-first-run", "--disable-sync", *privacy, url],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, close_fds=True)
    finally:
        os.environ.clear()
        os.environ.update(saved)
        if bundle and not set_directory(bundle):
            raise ctypes.WinError(ctypes.get_last_error())


class CallbackHandler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        valid = False
        if len(self.path) <= 2048 and self.headers.get_all("Host") == [self.server.authority]:
            location = urlsplit(self.path)
            if self.path.startswith("/callback?") and location.path == "/callback" and not location.fragment:
                query = parse_qs(location.query, keep_blank_values=True)
                state, code = query.get("state", []), query.get("code", [])
                valid = (query.keys() == {"state", "code"} and len(state) == len(code) == 1
                         and state[0].isascii() and hmac.compare_digest(state[0], self.server.state)
                         and re.fullmatch(r"[A-Za-z0-9_-]{20,256}", code[0]) is not None
                         and self.server.code is None)
                if valid:
                    self.server.code = code[0]
        body = b"Return to Trigger On Online." if valid else b"Invalid sign-in callback."
        self.send_response(200 if valid else 400)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Callback(HTTPServer):
    allow_reuse_address = False

    def __init__(self, state, *, port=0, handler=CallbackHandler):
        self.state = state
        self.code = None
        super().__init__((LOOPBACK, port), handler)
        self.authority = f"{LOOPBACK}:{self.server_port}"
        self.timeout = 0.5

    def server_bind(self):
        if os.name == "nt":
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()

    def get_request(self):
        sock, address = super().get_request()
        sock.settimeout(2)
        return sock, address

    def handle_error(self, *_):
        # An abandoned browser connection cannot authorize a login.
        pass


class OAuth:
    oauth = "/oauth2"

    def post(self, path, form):
        connection = http.client.HTTPSConnection(self.host, self.port, context=self.trust, timeout=5)
        headers = {"Content-Type": "application/x-www-form-urlencoded"}
        try:
            connection.request("POST", path, body=urlencode(form).encode("ascii"), headers=headers)
            reply = connection.getresponse()
            raw = reply.read(16385)
            if path == "/oauth2/revoke" and reply.status == 200 and not raw:
                return {}
            if len(raw) > 16384 or reply.headers.get_content_type() != "application/json":
                raise ValueError("Unexpected identity response")
            value = json.loads(raw)
            if not isinstance(value, dict):
                raise ValueError("Invalid identity response")
            if reply.status == 400 and value.get("error") == "invalid_grant":
                raise InvalidGrant
            if reply.status != 200:
                raise ValueError("Identity service unavailable")
            return value
        finally:
            connection.close()

    def authorize(self):
        state = secrets.token_urlsafe(32)
        verifier = secrets.token_urlsafe(48)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        with Callback(state) as listener:
            redirect = f"http://{listener.authority}/callback"
            form = dict(response_type="code", client_id=self.client_id, redirect_uri=redirect,
                        scope=SCOPE, code_challenge_method="S256",
                        code_challenge=challenge, state=state)
            self.authorize_browser(form)
            deadline = time.monotonic() + self.consent_seconds
            while listener.code is None and time.monotonic() < deadline:
                listener.handle_request()
            if listener.code is None:
                raise TimeoutError
            return self.post(self.oauth + "/token", dict(client_id=self.client_id, grant_type="authorization_code",
                             code=listener.code, redirect_uri=redirect, code_verifier=verifier))

    def store(self, handle, revoking):
        raw = json.dumps(dict(issuer=self.issuer, refresh=handle, revoking=revoking)).encode("ascii")
        self.vault.write(raw)

    def saved_grant(self):
        raw = self.vault.read()
        record = json.loads(raw) if raw else {}
        handle = record.get("refresh") if record.get("issuer") == self.issuer else None
        if handle and not re.fullmatch(r"[A-Za-z0-9_.+/=-]{20,2400}", handle):
            raise ValueError("Invalid refresh handle")
        return handle, bool(record.get("revoking"))

    def apply(self, operation):
        handle, revoking = self.saved_grant()
        if operation == "logout" or (handle and revoking):
            if handle:
                self.store(handle, True)
                try:
                    self.post(self.oauth + "/revoke", dict(client_id=self.client_id, token=handle))
                except InvalidGrant:
                    # The pinned local issuer has already expired this grant.
                    pass
                self.end_browser_session()
                self.vault.delete()
            emit("signed_out")
            return
        if operation == "signin":
            tokens = self.authorize()
        elif handle:
            try:
                tokens = self.post(self.oauth + "/token", dict(client_id=self.client_id, grant_type="refresh_token",
                                   refresh_token=handle))
            except InvalidGrant:
                self.vault.delete()
                emit("signed_out")
                return
        else:
            emit("signed_out")
            return
        access, refresh, expires = (tokens.get(k) for k in ("access_token", "refresh_token", "expires_in"))
        if operation in ("restore", "renew") and "refresh_token" not in tokens:
            refresh = handle  # Without rotation the provider returns only new access and ID tokens.
        if (tokens.get("token_type", "").lower() != "bearer" or not isinstance(access, str)
                or not re.fullmatch(r"[A-Za-z0-9_.-]{20,3000}", access) or not isinstance(refresh, str)
                or not re.fullmatch(r"[A-Za-z0-9_.+/=-]{20,2400}", refresh)
                or type(expires) is not int or not 1 <= expires <= 86400):
            raise ValueError("Invalid token response")
        try:
            if operation == "signin" or refresh != handle:
                self.store(refresh, False)
        except (OSError, ValueError):
            self.post(self.oauth + "/revoke", dict(client_id=self.client_id, token=refresh))
            raise
        emit("access", access=access, expires_in=expires)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Distribution entry point. All network operations require the pack's binding digest."""
import hashlib
import http.client
from http.server import BaseHTTPRequestHandler
import os
from pathlib import Path
import ssl
import sys
import time
from urllib.parse import urlencode, urlsplit

import certifi

from player_binding import Binding
from player_oauth import Callback, InvalidGrant, OAuth, emit, launch_browser
from windows_credential import WindowsCredential


class SignedOut(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path != "/signed-out" or self.headers.get_all("Host") != ["127.0.0.1:28463"]:
            self.send_error(404)
            return
        body = b"Signed out. Return to Trigger On Online."
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)
        self.server.done = True


class PlayerIdentity(OAuth):
    consent_seconds = 600

    def __init__(self, binding, digest, language=None):
        endpoint = urlsplit(binding.issuer if binding.local else binding.login)
        self.host, self.port = endpoint.hostname, endpoint.port or 443
        self.client_id = binding.client_id
        self.issuer = binding.issuer
        self.login = binding.login
        self.local = binding.local
        # The managed login pages' language. The local issuer has none.
        self.language = None if self.local else language
        self.trust = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        if self.local:
            self.trust.minimum_version = ssl.TLSVersion.TLSv1_3
            self.trust.load_verify_locations(cadata=binding.issuer_ca)
        else:
            self.trust.load_verify_locations(cafile=certifi.where())
        device = os.path.normcase(os.path.abspath(os.environ["APPDATA"]))
        profile = hashlib.sha256(device.encode()).hexdigest()
        self.vault = WindowsCredential(f"TriggerOnOnline/player/{digest}/{profile}", persist_on_device=True)
        self.browser = Path(os.environ["LOCALAPPDATA"]) / "sign-in-browser"

    def authorize_browser(self, form):
        path = "/authorize?" if self.local else "/oauth2/authorize?"
        if self.language:
            form = dict(form, lang=self.language)
        launch_browser(self.login + path + urlencode(form), self.browser, os.environ, private=self.local)

    def end_browser_session(self):
        if not self.local:
            # Register an exact, non-personal return URL for browser logout.
            with Callback(None, port=28463, handler=SignedOut) as listener:
                listener.done = False
                query = urlencode(dict(client_id=self.client_id, logout_uri=f"http://{listener.authority}/signed-out"))
                launch_browser(self.login + "/logout?" + query, self.browser, os.environ)
                deadline = time.monotonic() + 7
                while not listener.done and time.monotonic() < deadline:
                    listener.handle_request()
                if not listener.done:
                    raise TimeoutError("Browser sign-out did not finish")


def main(args):
    language = None
    # Only a hosted sign-in names a language. The provider keeps the last one in a cookie, so the game always sends one.
    if len(args) == 6 and args[2:5] == ["--identity", "signin", "--lang"] and args[5] in ("en", "ja"):
        args, language = args[:4], args[5]
    if len(args) not in (3, 4) or args[0] != "--binding":
        return 2
    try:
        binding = Binding.load(Path(__file__).with_name("service.json"), args[1])
    except (ValueError, OSError):
        return 2
    command = args[2:]
    if command == ["--squad-studio"]:
        from squad_studio import main as photograph
        return photograph()
    if command == ["--rank-seat"]:
        from rank_seat import main as transfer
        return transfer(binding)
    if len(command) != 2 or command[0] != "--identity" or command[1] not in ("signin","restore","renew","logout"):
        return 2
    operation = command[1]
    try:
        if operation == "restore":
            from studio_shaders import seed_canvas
            seed_canvas()
        # Logout must still revoke at the bound issuer during a game outage.
        if operation != "logout":
            binding.check_service()
        PlayerIdentity(binding, args[1], language).apply(operation)
    except (OSError, ValueError, http.client.HTTPException, InvalidGrant):
        emit("unavailable")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

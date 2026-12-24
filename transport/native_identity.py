# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Windows development identity for a launcher-selected loopback issuer."""
import hashlib
import http.client
import os
from pathlib import Path
import re
import ssl
import sys
from urllib.parse import urlencode

from player_oauth import InvalidGrant, LOOPBACK, OAuth, emit, launch_browser
from windows_credential import WindowsCredential


CLIENT_ID = "trigger-on-windows"


class Identity(OAuth):
    consent_seconds = 120

    def __init__(self):
        self.host = LOOPBACK
        self.client_id = CLIENT_ID
        origin = os.environ.get("TRIGGER_ON_ISSUER_URL", "")
        server = re.fullmatch(r"https://127\.0\.0\.1:([1-9][0-9]{0,4})", origin)
        self.consent_origin = os.environ.get("TRIGGER_ON_CONSENT_ORIGIN", "")
        consent = re.fullmatch(r"http://127\.0\.0\.1:([1-9][0-9]{0,4})", self.consent_origin)
        if not server or int(server[1]) > 65535 or not consent or int(consent[1]) > 65535:
            raise ValueError("Invalid development launcher")
        pem = os.environ.get("TRIGGER_ON_ISSUER_CA_PEM", "")
        if not 1 <= len(pem) <= 8192:
            raise ValueError("Invalid development issuer")
        self.port = int(server[1])
        self.trust = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        self.trust.minimum_version = ssl.TLSVersion.TLSv1_3
        self.trust.load_verify_locations(cadata=pem)
        self.issuer = hashlib.sha256((origin + "\n" + pem).encode("ascii")).hexdigest()
        profile = os.path.normcase(os.path.abspath(os.environ["APPDATA"]))
        profile_key = hashlib.sha256((profile + "\n" + self.issuer).encode()).hexdigest()
        self.vault = WindowsCredential("TriggerOnOnline/dev/" + profile_key)

    def authorize_browser(self, form):
        url = self.consent_origin + "/authorize?" + urlencode(form)
        folders = {key: os.environ.get("TRIGGER_ON_SYSTEM_" + key, "")
                   for key in ("APPDATA", "LOCALAPPDATA")}
        directory = Path(os.environ["LOCALAPPDATA"]) / "sign-in-browser"
        launch_browser(url, directory, folders, private=True)

    def end_browser_session(self):
        # The local issuer has no hosted browser session.
        pass


def main(operation):
    if operation not in ("restore", "renew", "signin", "logout", "forget-issued-profile") or sys.platform != "win32":
        return 2
    try:
        identity = Identity()
        if operation == "forget-issued-profile":
            identity.vault.delete()
        else:
            identity.apply(operation)
    except (OSError, ValueError, http.client.HTTPException, InvalidGrant):
        emit("unavailable")
        return 1
    return 0

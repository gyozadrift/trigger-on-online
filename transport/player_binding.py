# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Public, build-selected identity and service endpoints for one distribution."""
from dataclasses import dataclass
import hashlib
import ipaddress
import json
import re
import socket
import ssl
from urllib.parse import urlsplit


@dataclass(frozen=True)
class Binding:
    service: str
    pins: str
    issuer: str
    issuer_ca: str
    login: str
    client_id: str

    @property
    def host(self):
        return urlsplit(self.service).hostname

    @property
    def local(self):
        return self.host == "127.0.0.1"

    @property
    def ports(self):
        # The local Windows allocator lets the OS choose a free ephemeral port. A hosted match takes one of these, which
        # keeps room for more match processes without
        # a new download.
        return range(1024, 65536) if self.local else range(28470, 28534)

    def runs_match(self, host):
        """A match may run on another host than the service's, named by the service over its pinned
        connection. Never one inside the player's own network."""
        if self.local or host == self.host:
            return host == self.host
        try:
            address = ipaddress.IPv4Address(host)
        except ValueError:
            return False
        return isinstance(host, str) and address.is_global and not address.is_multicast

    def __post_init__(self):
        if not all(isinstance(item, str) for item in vars(self).values()):
            raise ValueError("Expected public strings")
        host = str(ipaddress.IPv4Address(self.host))
        if self.local:
            valid = (self.service == "https://127.0.0.1:28460" and self.issuer == "https://127.0.0.1:28461"
                     and self.login == "http://127.0.0.1:28462" and self.client_id == "trigger-on-windows"
                     and self.issuer_ca.startswith("-----BEGIN CERTIFICATE-----"))
        else:
            valid = (self.service == f"https://{host}:8443" and not self.issuer_ca
                     and re.fullmatch(r"https://cognito-idp\.us-west-2\.amazonaws\.com/us-west-2_[a-zA-Z0-9]{1,48}", self.issuer)
                     and re.fullmatch(r"https://[a-z][a-z0-9-]{2,44}[a-z]\.auth\.us-west-2\.amazoncognito\.com", self.login)
                     and not re.search(r"\d{12}", self.login)
                     and re.fullmatch(r"[a-z0-9]{1,128}", self.client_id))
        if not valid or self.pins.count("-----BEGIN CERTIFICATE-----") != 2:
            raise ValueError("Invalid player binding")

    @classmethod
    def load(cls, path, digest):
        raw = path.read_bytes()
        if len(raw) > 12288 or hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError("The player and account helper have different bindings")
        data = json.loads(raw)
        if not isinstance(data, dict) or data.keys() != cls.__annotations__.keys():
            raise ValueError("Unexpected binding fields")
        return cls(**data)

    def check_service(self):
        # Verify before granting a session to the game, without sending HTTP data.
        # The pins are the two private roots: any leaf of either, for this address, in date.
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_verify_locations(cadata=self.pins)
        with socket.create_connection((self.host, urlsplit(self.service).port), timeout=4) as sock:
            with context.wrap_socket(sock, server_hostname=self.host):
                pass

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Access only the game's exact generic credential target for this dev profile."""
import ctypes
from ctypes import wintypes


class Credential(ctypes.Structure):
    _fields_ = [
        ("Flags", wintypes.DWORD), ("Type", wintypes.DWORD), ("TargetName", wintypes.LPWSTR),
        ("Comment", wintypes.LPWSTR), ("LastWritten", wintypes.FILETIME),
        ("CredentialBlobSize", wintypes.DWORD), ("CredentialBlob", ctypes.POINTER(ctypes.c_ubyte)),
        ("Persist", wintypes.DWORD), ("AttributeCount", wintypes.DWORD), ("Attributes", ctypes.c_void_p),
        ("TargetAlias", wintypes.LPWSTR), ("UserName", wintypes.LPWSTR),
    ]


class WindowsCredential:
    def __init__(self, target, *, persist_on_device=False):
        self.target = target
        self.persist = 2 if persist_on_device else 1  # LOCAL_MACHINE (current user) or SESSION
        self.api = ctypes.WinDLL("advapi32", use_last_error=True)
        pointer = ctypes.POINTER(Credential)
        self.api.CredReadW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(pointer)]
        self.api.CredWriteW.argtypes = [pointer, wintypes.DWORD]
        self.api.CredDeleteW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD]
        self.api.CredFree.argtypes = [ctypes.c_void_p]
        self.api.CredFree.restype = None

    def read(self):
        ptr = ctypes.POINTER(Credential)()
        if not self.api.CredReadW(self.target, 1, 0, ctypes.byref(ptr)):  # CRED_TYPE_GENERIC
            error = ctypes.get_last_error()
            if error == 1168:  # ERROR_NOT_FOUND
                return None
            raise ctypes.WinError(error)
        try:
            item = ptr.contents
            if not 1 <= item.CredentialBlobSize <= 2560:
                raise ValueError("Invalid stored credential")
            return ctypes.string_at(item.CredentialBlob, item.CredentialBlobSize)
        finally:
            self.api.CredFree(ptr)

    def write(self, raw):
        if not 1 <= len(raw) <= 2560:
            raise ValueError("Invalid credential size")
        buf = (ctypes.c_ubyte * len(raw)).from_buffer_copy(raw)
        value = Credential(Type=1, TargetName=self.target, Persist=self.persist,
                           CredentialBlobSize=len(raw), CredentialBlob=buf)
        if not self.api.CredWriteW(ctypes.byref(value), 0):
            raise ctypes.WinError(ctypes.get_last_error())

    def delete(self):
        if not self.api.CredDeleteW(self.target, 1, 0):
            error = ctypes.get_last_error()
            if error != 1168:
                raise ctypes.WinError(error)

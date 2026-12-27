# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Install locally prepared Godot graphics programs in a fresh worker profile."""
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import struct
import sys
import tempfile


def seed_canvas():
    studio = Path(__file__).with_name("group_studio_pin.gd").read_text(encoding="ascii")
    pin = studio.split('const SHA256 := "', 1)[1].split('"', 1)[0]
    install_for_worker(Path(sys.executable).resolve().parents[1] / "studio/group-shaders",
                       Path(os.environ["APPDATA"]), pin, canvas_only=True)


PROGRAM = re.compile(r"(Canvas|Copy|Feed|Post|Scene|Skeleton)ShaderGLES3/[0-9a-f]{64}/[0-9a-f]{40}\.cache")
LIMIT = 4 * 1024 * 1024
HEADER = b"GLSC\x03\x00\x00\x00"
# Source keys for the scene materials drawn by the pinned 0.65.53 studio
# under Godot 4.7.2's desktop OpenGL renderer. They contain no device code.
SCENE_SOURCES = (
    "21ee6a3a53af5fe157c9bde4c59c94c09059db52", "31889de242f1faca190ec38d26717b76518d4215",
    "3345110241eef05565bc66cb5fa5cbce0101bee9", "39a8dd03f42112797d8f1d8a48224b5e51f544cb",
    "5654cf10ea457652d4b07d346452d615e6f0f764", "5757009ebdc1a853c56bcb97a79a813fc49c00c2",
    "660aef2d116647d0d7216f11b1e25685a19986b5", "6bb7c9a2fd1c4a8fa77cb96555b9b4a720209981",
    "75dbda390b4d6b8d1bba67e8943ace8a4f64f756", "77047cd41f429f33ceff24e890e174f5465e755e",
    "ac01fbb81eae8c57fa52bb0fabc50620e15313fb", "e8b400a126238a2406008b003a32b3ff1a1a6b16",
    "ef6892ed774aa0a60e3e222dba15298f669e8ded", "f2e328ac8a780a17a0c65e242b0c8bc4fc063f03",
    # Not the studio's: 2 of a fighter's programs as shell/weapon_light.gd changes them. Off this list, a new PC
    # builds every variant of both, 1.8 s more in one frame before a match or a broadcast.
    "24797eac4902b421beca1805952bda59cf29e75d", "2beb44cc0d48bddbcc11abccaa34c7e775655aac",
)


def linked(path):
    return path.is_symlink() or getattr(path.lstat(), "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT


def active_scene_family(profile):
    scene = profile
    for part in ("Godot", "app_userdata", "Trigger On Online", "shader_cache", "SceneShaderGLES3"):
        scene = scene / part
        if not scene.is_dir() or linked(scene):
            return None
    family = None
    for child in scene.iterdir():
        if re.fullmatch(r"[0-9a-f]{64}", child.name) and child.is_dir() and not linked(child):
            if family is not None:
                return None
            family = child
    return family


def prepare_lazy_scene(profile, sources=SCENE_SOURCES):
    # Before the first photo, the running game has initialized its GL
    # family directory. In a GLSC v3 table a zero count for each of the
    # four scene variants means compile each specialization when drawn.
    try:
        if not profile.is_absolute() or linked(profile):
            return
        family = active_scene_family(profile)
        if family is None:
            return
        table = struct.pack("<4s6I", b"GLSC", 3, 4, 0, 0, 0, 0)
        for key in sources:
            target = family / (key + ".cache")
            if not target.exists() and not target.is_symlink():
                publish_missing(target, table)
    except OSError:
        return


def publish_missing(target, data):
    # Godot can extend any program with later lighting variants. Publish
    # complete files and preserve programs from a concurrently running seat.
    with tempfile.TemporaryDirectory(dir=target.parent) as scratch:
        temporary = Path(scratch) / "program"
        temporary.write_bytes(data)
        try:
            if os.name == "nt":
                os.rename(temporary, target)
            else:
                os.link(temporary, target)
        except FileExistsError:
            pass


def valid_program_table(data):
    # Godot 4.7.2 GLSC v3: each variant has a table of specialization
    # keys, a byte count, and (for a nonempty entry) a format and binary.
    if len(data) < 12 or not data.startswith(HEADER):
        return False
    variants = struct.unpack_from("<I", data, 8)[0]
    if not 0 < variants <= 64:
        return False
    offset = 12
    for _ in range(variants):
        if offset + 4 > len(data):
            return False
        entries = struct.unpack_from("<I", data, offset)[0]
        offset += 4
        for _ in range(entries):
            if offset + 12 > len(data):
                return False
            length = struct.unpack_from("<I", data, offset + 8)[0]
            offset += 12
            if length:
                offset += 4 + length
                if offset > len(data):
                    return False
    return offset == len(data)


def install_for_worker(seed, profile, studio_sha, *, canvas_only=False):
    # The engine will compile on demand if setup was skipped, the local cache
    # is damaged or this driver uses different program keys.
    manifest = seed / "manifest.json"
    try:
        if not manifest.is_file():
            return
        if linked(seed.parent) or linked(seed) or linked(manifest):
            return
        with manifest.open("rb") as source:
            raw = source.read(64 * 1024 + 1)
        if len(raw) > 64 * 1024:
            return
        index = json.loads(raw)
        if (not isinstance(index, dict) or index.get("version") != 1 or index.get("godot") != "4.7.2"
                or index.get("studio_sha256") != studio_sha):
            return
        files = index.get("files")
        if not isinstance(files, dict) or not 0 < len(files) <= 128:
            return
        total = 0
        for name, entry in files.items():
            if (not PROGRAM.fullmatch(name) or not isinstance(entry, dict)
                    or type(entry.get("size")) is not int or not 12 <= entry["size"] <= LIMIT
                    or not isinstance(entry.get("sha256"), str) or not re.fullmatch("[0-9a-f]{64}", entry["sha256"])):
                return
            total += entry["size"]
        if total > 48 * 1024 * 1024:
            return
        if not profile.is_absolute() or linked(profile):
            return
        # A prepared set comes from one driver. Godot includes the GL vendor,
        # renderer and version in its family dir. Keep a fresh seat's actual
        # family unambiguous so it can still receive the source-only tables.
        family = active_scene_family(profile)
        if family is not None and any(
            name.startswith("SceneShaderGLES3/") and name.split("/")[1] != family.name for name in files
        ):
            return
        for name, entry in files.items():
            if canvas_only and not name.startswith("CanvasShaderGLES3/"):
                continue
            path = profile
            for part in ("Godot", "app_userdata", "Trigger On Online", "shader_cache", *name.split("/")[:-1]):
                path = path / part
                path.mkdir(exist_ok=True)
                if linked(path):
                    return
            target = path / name.split("/")[-1]
            if target.exists() or target.is_symlink():
                continue
            blob = seed / (entry["sha256"] + ".cache")
            if linked(blob):
                return
            with blob.open("rb") as source:
                data = source.read(entry["size"] + 1)
            if (len(data) != entry["size"] or not valid_program_table(data)
                    or hashlib.sha256(data).hexdigest() != entry["sha256"]):
                return
            publish_missing(target, data)
    except (OSError, UnicodeError, ValueError, RecursionError):
        # Graphics caches are disposable. The private art is verified separately.
        return


def renderer_homes(windows_profile, *, create=False):
    """Windows driver state for the two local player windows. Contains no game records."""
    if not windows_profile.is_absolute() or not windows_profile.is_dir() or linked(windows_profile):
        return []
    try:
        parent = windows_profile
        for part in ("AppData", "Local", "TriggerOnOnline", "portrait-graphics"):
            parent = parent / part
            if create:
                parent.mkdir(exist_ok=True)
            if not parent.is_dir() or linked(parent):
                return []
        homes = []
        for name in ("first", "second"):
            home = parent / name
            path = home
            for part in ("", "AppData", "Local"):
                if part:
                    path = path / part
                if create:
                    path.mkdir(exist_ok=True)
                if not path.is_dir() or linked(path):
                    return []
            roaming = home / "AppData/Roaming"
            if create:
                roaming.mkdir(exist_ok=True)
            if not roaming.is_dir() or linked(roaming):
                return []
            homes.append(home)
        return homes
    except OSError:
        return []


@contextmanager
def renderer_guard(home):
    """Lease a single graphics directory to either setup or a running worker."""
    import msvcrt
    path = home / "renderer.lock"
    if path.is_symlink() or (path.exists() and linked(path)):
        yield False
        return
    try:
        guard = path.open("a+b")
    except OSError:
        yield False
        return
    with guard:
        try:
            guard.seek(0)
            msvcrt.locking(guard.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            yield False
            return
        yield True


@contextmanager
def claim_renderer_home(windows_profile):
    # Windows releases the lease, even if the helper dies. Additional windows
    # and read-only installs can still render using the ordinary driver cache.
    for home in renderer_homes(windows_profile):
        with renderer_guard(home) as acquired:
            if acquired:
                yield home
                return
    yield windows_profile

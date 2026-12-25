# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Is the game you downloaded built from this source? It never starts the game or changes it.

python tools/verify_release.py "path/to/Trigger On Online" "path/to/Godot_v4.7.2-stable_win64_console.exe" [PARTS]

Needs Windows, Python 3.14 and the official Godot 4.7.2 from godotengine.org. It compiles this repository's scripts with that Godot
and compares the compiled code with every script in the download, byte for byte. Separate shader files are compared as
text, and the sign-in helper's own Python modules as compiled code. Packs are searched for scripts in other places than script files.
PARTS is a folder with what the rest was made from. SOURCE.md says how to fill it. Each part is optional:
  *.whl            the Python packages. transport/build-requirements.txt names and hashes them
  cpython-*.tar.gz the Python runtime, a public build by Astral, whose hash is below
  *.exe            the engine, built by you with tools/windows_template
It says what it checked and what it did not. What the source and the parts do not explain is named, and the exit code is 1.
Never checked: shaders saved inside scenes, the project's settings and script redirects, the graphics card's shader caches in
studio/, icons, and art, sound and data.
It helps to check an official download. It is not a malware scanner: do not use it on a download you have reason to distrust.
"""
import sys

if sys.version_info[:2] != (3, 14):
    raise SystemExit(f"This check needs Python 3.14, because the game's sign-in helper is made with it. This is Python {sys.version.split()[0]}.")

import collections
import hashlib
import io
import marshal
import mmap
from pathlib import Path, PurePosixPath
import re
import struct
import subprocess
import tarfile
import tempfile
import types
import zipfile
import zlib
from compression import zstd

ROOT = Path(__file__).resolve().parents[1]
CODE = (".gd", ".gdc", ".gdshader", ".gdshaderinc")
OTHER_CODE = (".cs", ".dll", ".so", ".gdextension", ".py", ".pyc", ".exe", ".bat", ".cmd", ".ps1")
# What the game's folder holds outside account/, besides its one program.
LOOSE = (".pck", ".bin", ".rgb", ".ttf", ".json", ".cache", ".ogg", ".mp3", ".wav", ".txt", ".md", ".png")
# Tables made from bought animations. Their licence allows them in the game but not here. They are readable in the download.
TABLES = {
    "battle_frontend/arm_pose_tracks.gd": "1212beaa1823b2fb0e555c1d42177847bfc81589bc707575b26b6af71a8df0b2",
    "battle_frontend/rifle_dash_poses.gd": "d4eff95c7f52fd4c79ab86189f6afd5089031772a00f8b8a14e8fb33faa9407c",
}
PIN = "account/_internal/group_studio_pin.gd"      # The helper reads the squad pictures' digest from it.
HELPER = ("bound_helper", "player_binding", "player_oauth", "rank_seat", "squad_studio", "studio_shaders", "view_wire", "windows_credential")

STARTS = {"bound_helper", "pyiboot01_bootstrap", "pyi_rth_inspect", "pyi_rth_pkgutil", "pyi_rth_multiprocessing",
          "pyi_rth_cryptography_openssl"}               # What the helper runs at its start: ours and PyInstaller's.
# The Python runtime: github.com/astral-sh/python-build-standalone, release 20261215,
# cpython-3.14.11+20261215-x86_64-pc-windows-msvc-install_only_stripped.tar.gz. Its hash stands in that release's SHA256SUMS.
RUNTIME = "2f672c11688b2da2978d8cdad544ae6b8260e015a913f0890b57855da0d7a69d"
ENGINE = "43c66b507c637a54ebaf0e6356cbf8b37af1fc50a2e275c3ccb5781d8eabc055"     # The engine the game is exported with.
BOOTLOADER = "PyInstaller/bootloader/Windows-64bit-intel/run.exe"
PACKAGES = {"OpenSSL", "aioquic", "attr", "certifi", "cryptography", "service_identity"}


def bare(data):
    """A public file without its first line, the licence notice: the shipped file starts one line later."""
    first, _, rest = data.partition(b"\n")
    return (rest if b"LICENSE-SCOPE.md" in first else data).replace(b"\r\n", b"\n")


def packs(data):
    """Every Godot pack in a file, also one inside another: its entries as (name, start, size)."""
    at = data.find(b"GDPC")
    while at >= 0:
        try:
            version, major, minor, _, flags, base, directory = struct.unpack_from("<5I2Q", data, at+4)
            if major in (3, 4) and minor < 20 and version < 20:
                if version not in (3, 4):
                    raise SystemExit("STOP: a pack of a version this tool does not read")
                if flags & 1:
                    raise SystemExit("STOP: an encrypted pack, which cannot be read")
                here = at+directory
                count, = struct.unpack_from("<I", data, here)
                here += 4
                entries = []
                for _ in range(count):
                    size, = struct.unpack_from("<I", data, here)
                    name = bytes(data[here+4:here+4+size]).rstrip(b"\0").decode("utf8").removeprefix("res://")
                    offset, length = struct.unpack_from("<2Q", data, here+4+size)
                    if struct.unpack_from("<I", data, here+4+size+32)[0] & 1:
                        raise SystemExit(f"STOP: {name} is encrypted")
                    entries.append((name, at+base+offset, length))
                    here += 4+size+36
                yield entries
        except (struct.error, UnicodeDecodeError):
            pass            # The four letters alone, for example in the engine's own code.
        at = data.find(b"GDPC", at+4)


def plain(data):
    """A scene or resource without Godot's compression."""
    if data[:4] != b"RSCC":
        return data
    mode, block, total = struct.unpack_from("<3I", data, 4)
    if mode != 2:
        raise SystemExit("STOP: a resource in a compression this tool does not read")
    count = total//block+1
    here, out = 16+4*count, []
    for size in struct.unpack_from(f"<{count}I", data, 16):
        out.append(zstd.decompress(data[here:here+size]) if size else b"")
        here += size
    return b"".join(out)


def compiled(godot, sources):
    """name -> what the official Godot makes of each script."""
    with tempfile.TemporaryDirectory(prefix="verify-release-") as scratch:
        project = Path(scratch, "project")
        project.mkdir()
        (project / "project.godot").write_text("config_version=5\n", encoding="utf8")
        (project / "export_presets.cfg").write_text(
            '[preset.0]\nname="check"\nplatform="Windows Desktop"\nrunnable=true\nexport_filter="all_resources"\ninclude_filter=""\n'
            'exclude_filter=""\nexport_path=""\nscript_export_mode=2\n[preset.0.options]\n', encoding="utf8")
        for name, data in sources.items():
            path = project / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        pack = Path(scratch, "check.pck")
        subprocess.run([godot, "--headless", "--path", project, "--export-pack", "check", pack], capture_output=True, timeout=600)
        if not pack.exists():
            raise SystemExit("STOP: Godot made no pack")
        data = pack.read_bytes()
        return {name: data[start:start+size] for name, start, size in next(packs(data))}


def helper(path):
    """The sign-in helper's start scripts, modules and loader as compiled code, by name (PyInstaller's archive)."""
    data = path.read_bytes()
    end = data.rfind(b"MEI\014\013\012\013\016")
    length, directory, size, _ = struct.unpack_from(">4I", data, end+8)
    start = end+88-length
    here, stop, starts, out, loader, archive = start+directory, start+directory+size, {}, {}, {}, b""
    if end+88 != len(data):
        raise SystemExit("STOP: the helper has something after its archive")
    while here < stop:
        step, offset, packed, _, squeezed, kind = struct.unpack_from(">4IBc", data, here)
        name = data[here+18:here+step].rstrip(b"\0").decode()
        body = data[start+offset:start+offset+packed]
        body = zlib.decompress(body) if squeezed else body
        if kind == b"s":
            if name in starts:
                raise SystemExit(f"STOP: the helper starts {name} twice")
            starts[name] = marshal.loads(body)
        elif kind == b"m" and name not in loader:
            loader[name] = marshal.loads(body)
        elif kind == b"z" and not archive:
            archive = body
        elif (kind, name) != (b"o", "pyi-contents-directory _internal"):
            raise SystemExit(f"STOP: the helper holds {name}, which it should not have")
        here += step
    for name, (_, offset, packed) in dict(marshal.loads(archive[struct.unpack_from(">I", archive, 8)[0]:])).items():
        if packed:
            out[name] = marshal.loads(zlib.decompress(archive[offset:offset+packed]))
    return starts, out, loader


def shape(code):
    """All that a code object does, without its file's name."""
    def value(item):
        if isinstance(item, types.CodeType):
            return shape(item)
        if isinstance(item, frozenset):
            return "set", tuple(sorted(map(repr, item)))
        if isinstance(item, tuple):
            return tuple(map(value, item))
        return type(item).__name__, repr(item)
    return (code.co_name, code.co_code, code.co_names, code.co_varnames, code.co_freevars, code.co_cellvars, code.co_flags, code.co_argcount,
            code.co_posonlyargcount, code.co_kwonlyargcount, code.co_exceptiontable, tuple(map(value, code.co_consts)))


def program(data):
    """What a Windows program runs: its header without sizes and dates, and its sections as (address, rights, bytes)."""
    at, = struct.unpack_from("<I", data, 60)
    count, = struct.unpack_from("<H", data, at+6)
    size, = struct.unpack_from("<H", data, at+20)
    fields = at+24
    folders = fields+112
    resources, relocations, debug = (struct.unpack_from("<2I", data, folders+8*n) for n in (2, 5, 6))
    sections, end = {}, 0
    for row in range(fields+size, fields+size+40*count, 40):
        name = data[row:row+8].rstrip(b"\0").decode("latin1")
        length, address, stored, start = struct.unpack_from("<4I", data, row+8)
        rights, = struct.unpack_from("<I", data, row+36)
        body = bytearray(data[start:start+stored])
        if address <= debug[0] < address+length:
            for entry in range(debug[0]-address, debug[0]-address+debug[1], 28):
                body[entry+4:entry+8] = bytes(4)        # The day it was linked.
        if name in sections:
            raise SystemExit(f"STOP: a program with two sections named {name}")
        sections[name] = address, rights, bytes(body)
        end = max(end, start+stored)
    header = bytearray(data[:fields+size])
    # Another icon moves the resources and what follows them: their places, the sizes, the section count, the date, the checksum.
    for start, length in ((at+6, 2), (at+8, 4), (fields+8, 4), (fields+56, 4), (fields+64, 4), (folders+16, 8), (folders+40, 8)):
        header[start:start+length] = bytes(length)
    placed = relocations[0] == sections[".reloc"][0] and (not resources[0] or resources[0] == sections[".rsrc"][0])
    return bytes(header), sections, relocations[1], placed, end


def same_program(shipped, made, added):
    """Whether a shipped program runs the same code as the one it was made from. It may differ in its icon and in added data."""
    (header, ours, moves, placed, _), (theirs_header, theirs, theirs_moves, _, _) = program(shipped), program(made)
    if header != theirs_header or moves != theirs_moves or not placed or set(ours)-added != set(theirs)-added:
        return False
    if any(ours[name][1] & 0xA0000000 for name in added & set(ours)):       # Data that could run or be written.
        return False
    return all(ours[name][2] == theirs[name][2] and ours[name][1] == theirs[name][1]
               and (name == ".reloc" or ours[name][0] == theirs[name][0]) for name in set(ours)-added)


def read_parts(folder):
    """The public files the helper is made from: name -> contents, for the packages and for the Python runtime."""
    pins = set(re.findall(r"sha256:([0-9a-f]{64})", "".join(
        (ROOT / "transport" / name).read_text(encoding="utf8") for name in ("requirements.txt", "build-requirements.txt"))))
    packages, runtime, wheels = collections.defaultdict(list), {}, set()
    for path in sorted(folder.glob("*.whl")):
        if hashlib.sha256(path.read_bytes()).hexdigest() not in pins:
            print(f"Left out: {path.name} is not one of the packages this source names")
            continue
        wheels.add(re.sub(r"[-_.]+", "-", path.name.split("-")[0]).lower())
        with zipfile.ZipFile(path) as wheel:
            for name in wheel.namelist():
                packages[name].append(wheel.read(name))
    for path in sorted(folder.glob("cpython-*.tar.gz")):
        if hashlib.sha256(path.read_bytes()).hexdigest() != RUNTIME:
            print(f"Left out: {path.name} is not the Python runtime this source names")
            continue
        with tarfile.open(path) as archive:
            for item in archive:
                if item.isfile():
                    runtime[item.name.removeprefix("python/")] = archive.extractfile(item).read()
    needed = {re.sub(r"[-_.]+", "-", name).lower() for name in re.findall(r"^([\w.-]+)==[^;\n]*? --hash", "".join(
        (ROOT / "transport" / name).read_text(encoding="utf8") for name in ("requirements.txt", "build-requirements.txt")), re.M)}
    return packages, runtime, sorted(needed-wheels) + ([] if runtime else ["the Python runtime"])


def check_helper(account, starts, modules, loader, packages, runtime):
    """What in account/ the packages and the runtime do not explain."""
    problems = []

    def made(name, code, extra=()):
        path = name.replace(".", "/")
        texts = [text for place in (*extra, path+".py", path+"/__init__.py") for text in packages.get(place, ())]
        texts += [runtime[place] for place in ("Lib/"+path+".py", "Lib/"+path+"/__init__.py") if place in runtime]
        return any(shape(code) == shape(compile(text, name, "exec", dont_inherit=True, optimize=0)) for text in texts)

    for name, code in modules.items():
        if name not in HELPER and not made(name, code):
            problems.append(f"account/TriggerOnAccount.exe: {name}: differs from its public source")
    for name, code in (starts | loader).items():
        if name not in HELPER and not made(name, code, (f"PyInstaller/loader/{name}.py", f"PyInstaller/hooks/rthooks/{name}.py",
                                                       f"_pyinstaller_hooks_contrib/rthooks/{name}.py")):
            problems.append(f"account/TriggerOnAccount.exe: {name}: differs from its public source")
    shipped = (account / "TriggerOnAccount.exe").read_bytes()
    cookie = shipped.rfind(b"MEI\014\013\012\013\016")
    if (not same_program(shipped, packages[BOOTLOADER][0], {".rsrc"})
            or program(shipped)[4] != cookie+88-struct.unpack_from(">I", shipped, cookie+8)[0]):
        problems.append("account/TriggerOnAccount.exe: its starter differs from PyInstaller's")
    public = collections.defaultdict(set)
    for name, texts in (packages | {name: [text] for name, text in runtime.items()}).items():
        for text in texts:
            public[PurePosixPath(name).name.lower()].add(hashlib.sha256(text).digest())
    for path in sorted(account.rglob("*")):
        if not path.is_file() or not path.stat().st_size:
            continue
        where, data = path.relative_to(account).as_posix(), path.read_bytes()
        if where == "_internal/base_library.zip":
            with zipfile.ZipFile(io.BytesIO(data)) as library:
                names = library.namelist()
                for name in names:
                    module = name.removesuffix(".pyc").removesuffix("/__init__").replace("/", ".")
                    if not name.endswith(".pyc") or names.count(name) > 1 or not made(module, marshal.loads(library.read(name)[16:])):
                        problems.append(f"account/{where}: {name}: differs from its public source")
        elif hashlib.sha256(data).digest() not in public[path.name.lower()]:
            words = where.startswith("notices/") or path.name in ("RECORD", "INSTALLER", "service.json")
            if where not in ("TriggerOnAccount.exe", "_internal/group_studio_pin.gd", "_internal/rank-admission-v9.json") and (
                    not words or data[:2] in (b"MZ", b"PK")):
                problems.append(f"account/{where}: differs from its public source, or has none")
    return problems


def source_of(name):
    """The public file a shipped script comes from, as it was before its notice, or None."""
    name = name.removesuffix("c") if name.endswith(".gdc") else name
    if name.startswith("game/"):        # The squad pictures' pack: its own files, and the field's under another folder.
        own, field = ROOT / "client/studio/portraits" / name[5:], ROOT / "battle_frontend" / name[5:]
        if own.is_file():
            return bare(own.read_bytes())
        return bare(field.read_bytes()).replace(b"res://battle_frontend/", b"res://game/") if field.is_file() else None
    return bare((ROOT / name).read_bytes()) if (ROOT / name).is_file() else None


def main():
    game, godot = Path(sys.argv[1]), Path(sys.argv[2]).resolve()
    if not (game / "TriggerOnOnline.exe").is_file():
        game = game / "Trigger On Online"       # The folder around it, as "Extract all" makes it.
    if not (game / "TriggerOnOnline.exe").is_file():
        raise SystemExit("STOP: the first path must be the unzipped folder that holds TriggerOnOnline.exe")
    version = subprocess.run([godot, "--version"], capture_output=True, text=True, timeout=60).stdout.strip()
    if version != "4.7.2.stable.official.ed1daf0bf":
        raise SystemExit("STOP: the second path must be the official Godot 4.7.2. Its console program needs Godot_v4.7.2-stable_win64.exe "
                         f"next to it. It answered: {version or 'nothing'}")
    shipped, problems, tables = [], [], []
    for path in sorted(game.rglob("*")):
        if not path.is_file() or not path.stat().st_size:
            continue
        where = path.relative_to(game).as_posix()
        with path.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
            for entries in packs(data):
                for name, start, size in entries:
                    kind = name.lower()
                    if name.startswith("/") or any(part in name for part in (":", "\\", "..")):
                        problems.append(f"{where}: {name}: a name the game does not use")
                    elif kind.endswith(CODE):
                        shipped.append((where, name, data[start:start+size]))
                    elif kind.endswith(OTHER_CODE):
                        problems.append(f"{where}: {name}: code of a kind the game does not use")
                    elif b"script/source" in plain(data[start:start+size]):
                        problems.append(f"{where}: {name}: a script inside another file")
        kind = path.suffix.lower()
        if where == PIN:
            if bare((ROOT / "client/studio/group_studio_pin.gd").read_bytes()) != path.read_bytes().replace(b"\r\n", b"\n"):
                problems.append(f"{where}: differs")
        elif kind in CODE+(".py", ".pyc", ".cs", ".gdextension", ".bat", ".cmd", ".ps1"):
            problems.append(f"{where}: a loose script")
        elif where not in ("TriggerOnOnline.exe", "account/TriggerOnAccount.exe") and (
                kind == ".exe" or not where.startswith("account/") and kind not in LOOSE):
            problems.append(f"{where}: a file the game does not have")
    sources = {}
    for number, (where, name, data) in enumerate(shipped):
        text = source_of(name)
        if name in TABLES:
            if hashlib.sha256(data).hexdigest() != TABLES[name]:
                problems.append(f"{where}: {name}: differs from the table this source knows")
            tables.append(name)
        elif text is None:
            problems.append(f"{where}: {name}: not in this source")
        elif name.endswith(".gd") and b"@tool" in data:     # Godot would run it while it compiles.
            problems.append(f"{where}: {name}: a script for the editor")
        elif name.endswith((".gd", ".gdc")):
            sources[f"n{number}/a.gd"] = text       # Windows line endings change a text of several lines, so both are tried.
            sources[f"n{number}/b.gd"] = text.replace(b"\n", b"\r\n")
            if name.endswith(".gd"):
                sources[f"n{number}/shipped.gd"] = data
        elif text != data.replace(b"\r\n", b"\n"):
            problems.append(f"{where}: {name}: differs")
    made = compiled(godot, sources)
    for number, (where, name, data) in enumerate(shipped):
        if f"n{number}/a.gd" in sources:
            have = data if name.endswith(".gdc") else made.get(f"n{number}/shipped.gdc")
            if have is None or have not in (made.get(f"n{number}/a.gdc"), made.get(f"n{number}/b.gdc")):
                problems.append(f"{where}: {name}: differs")
    try:
        starts, modules, loader = helper(game / "account/TriggerOnAccount.exe")
    except (struct.error, zlib.error, ValueError, EOFError, TypeError) as error:
        raise SystemExit(f"STOP: account/TriggerOnAccount.exe is damaged or was changed: {error}")
    if (ROOT / "transport/rank-admission-v9.json").read_bytes().split() != (game / "account/_internal/rank-admission-v9.json").read_bytes().split():
        problems.append("account/_internal/rank-admission-v9.json: differs")
    for name in (set(starts) ^ STARTS) | (set(starts) & set(modules)):
        problems.append(f"account/TriggerOnAccount.exe: {name}: not a start script it should have, or missing")
    for name in modules:
        if name.split(".")[0] not in PACKAGES | set(HELPER) | set(sys.stdlib_module_names):
            problems.append(f"account/TriggerOnAccount.exe: {name}: a module it should not have")
    for name in HELPER:
        text = bare((ROOT / "transport" / (name+".py")).read_bytes())
        code = (modules | starts).get(name)
        if code is None or shape(code) != shape(compile(text, name, "exec", dont_inherit=True, optimize=0)):
            problems.append(f"account/TriggerOnAccount.exe: {name}: differs")
    checked = [f"{count} scripts and shaders in {where}" for where, count in collections.Counter(where for where, *_ in shipped).items()]
    checked.append(f"the sign-in helper's own {len(HELPER)} modules")
    skipped = []
    parts = Path(sys.argv[3]) if len(sys.argv) == 4 else None
    packages, runtime, missing = read_parts(parts) if parts else ({}, {}, ["PARTS"])
    if missing:
        skipped.append(f"Python and the packages in account/ (not given: {', '.join(missing)})")
    else:
        checked.append(f"Python, its packages and the starter in account/: {len(modules)} modules and every program file, against their public downloads")
        problems += check_helper(game / "account", starts, modules, loader, packages, runtime)
    engines = sorted(parts.glob("*.exe")) if parts else []
    if len(engines) != 1:
        skipped.append("the engine (PARTS holds no engine that you built)" if not engines else "the engine (PARTS holds more than one .exe)")
    else:
        built, ours = engines[0].read_bytes(), (game / "TriggerOnOnline.exe").read_bytes()
        checked.append("the engine, against the one in PARTS")
        if not same_program(ours, built, {".rsrc", "pck"}) or program(ours)[4] != len(ours):
            problems.append("TriggerOnOnline.exe: its engine differs from the one in PARTS")
        if hashlib.sha256(built).hexdigest() != ENGINE:
            print("The engine in PARTS is not the one this source names. A build of your own may differ without harm:", ENGINE)
    skipped.append("shaders inside scenes, project settings, script redirects, graphics card caches, icons, art, sound and data (never checked)")
    for line in checked:
        print("CHECKED:", line)
    print("KNOWN BY HASH ONLY, tables of bought animations that are not in this source:", ", ".join(tables))
    for line in skipped:
        print("NOT CHECKED:", line)
    for problem in problems:
        print("NOT EXPLAINED:", problem)
    print("RESULT: the source does not explain this download." if problems else
          f"RESULT: nothing unexplained in what is marked CHECKED. {len(skipped)} line{'s' if len(skipped) > 1 else ''} above say{'' if len(skipped) > 1 else 's'} NOT CHECKED. "
          "This tells where the code comes from, not that it is safe: for that, read the source.")
    return bool(problems)


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        raise SystemExit(__doc__)
    sys.exit(main())

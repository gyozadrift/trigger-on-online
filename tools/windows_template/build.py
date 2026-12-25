# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Build a candidate Windows release template from pinned public inputs in an isolated directory."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile


HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[1] / "build" / "win-template"
REVISION = "ed1daf0bf001b61586d9930840f2f1394092c079"
PATCHES = (HERE / "skip-unused-shader.patch", HERE / "finish-playbacks.patch", HERE / "libpng-1.6.59.patch")


def unpack(name, url, expected, work):
    cache = BUILD / "archives"
    cache.mkdir(exist_ok=True)
    path = cache / expected
    algorithm = "sha512" if len(expected) == 128 else "sha256"
    if not path.exists():
        with tempfile.NamedTemporaryFile(dir=cache, delete=False) as download:
            partial = Path(download.name)
        try:
            with urllib.request.urlopen(url, timeout=90) as response, partial.open("wb") as out:
                shutil.copyfileobj(response, out)
            with partial.open("rb") as stream:
                if hashlib.file_digest(stream, algorithm).hexdigest() != expected:
                    raise ValueError(f"Download checksum differs for {name}")
            os.replace(partial, path)
        finally:
            partial.unlink(missing_ok=True)
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, algorithm).hexdigest() != expected:
            raise ValueError(f"Cached checksum differs for {name}")
        stream.seek(0)
        with zipfile.ZipFile(stream) as archive:
            archive.extractall(work / name)


def build(work, jobs, with_control, source):
    inputs = json.loads((HERE / "inputs.json").read_bytes())
    for name, (url, expected) in inputs.items():
        print(f"Preparing {name}", flush=True)
        unpack(name, url, expected, work)
    engine = work / "engine"
    subprocess.run(["git", "-c", "credential.helper=", "-c", "core.autocrlf=false", "-c", "core.hooksPath=NUL",
                    "clone", "--depth", "1", "--branch", "4.7.2-stable",
                    source.resolve(strict=True).as_uri() if source else "https://github.com/godotengine/godot.git",
                    engine], check=True)
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=engine, text=True).strip()
    if revision != REVISION:
        raise ValueError("Godot source revision differs from the project pin")
    subprocess.run(["git", "apply", *PATCHES], cwd=engine, check=True)
    compile_template(work, jobs)
    if with_control:
        subprocess.run(["git", "apply", "--reverse", *reversed(PATCHES)],
                       cwd=engine, check=True)
        subprocess.run(["git", "diff", "--exit-code"], cwd=engine, check=True)
        compile_template(work, jobs, control=True)


def compile_template(work, jobs, *, control=False):
    engine = work / "engine"
    compiler = work / "compiler/llvm-mingw-20260616-ucrt-x86_64"
    env = {key: value for key, value in os.environ.items() if key.upper() in {
        "SYSTEMROOT", "WINDIR", "SYSTEMDRIVE", "COMSPEC", "PATH", "PATHEXT", "TMP", "TEMP",
        "USERPROFILE", "LOCALAPPDATA", "APPDATA", "NUMBER_OF_PROCESSORS"}}
    env.update(PYTHONPATH=str(work / "scons"), MINGW_PREFIX=str(compiler), BUILD_NAME="triggeron",
               PATH=str(compiler / "bin") + os.pathsep + env["PATH"])
    # WinRT embeds __FILE__ in exceptions. Map the compiler inputs to the same
    # relative names on every workstation, including checkouts containing spaces.
    (engine / "template-paths.rsp").write_text(
        f'"-ffile-prefix-map={work.as_posix()}=."\n', encoding="utf8")
    flags = ["platform=windows", "target=template_release", "arch=x86_64", "production=yes",
             "ccflags=@template-paths.rsp", "linkflags=-Wl,--no-insert-timestamp",
             "use_mingw=yes", "use_llvm=yes", "winrt=yes", "accesskit=yes", "angle=yes", "d3d12=yes",
             "vulkan=yes", "openxr=yes", "winrt_path=" + str(work / "winrt"),
             "angle_libs=" + str(work / "angle"), "mesa_libs=" + str(work / "mesa"),
             "accesskit_sdk_path=" + str(work / "accesskit/accesskit-c-0.22.3"),
             "agility_sdk_path=" + str(work / "agility")]
    print(f"Compiling in {engine}", flush=True)
    subprocess.run([sys.executable, "-m", "SCons", f"-j{jobs}", *flags], cwd=engine, env=env, check=True)
    template = engine / "bin/godot.windows.template_release.x86_64.llvm.exe"
    with template.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    target = BUILD / (digest + ".exe")
    # Publish complete bytes even if another export is using this cache while
    # SCons relinks the unpatched control in the same source tree.
    staged = work / (digest + ".exe")
    shutil.copyfile(template, staged)
    os.replace(staged, target)
    print(f"{'Control' if control else 'Candidate'} template: {target}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 1))
    parser.add_argument("--with-control", action="store_true", help="Also build the unpatched comparison template.")
    parser.add_argument("--source", type=Path, help="Clone a local Godot repository at the same pinned tag and revision.")
    args = parser.parse_args()
    if sys.platform != "win32" or sys.version_info < (3, 13) or args.jobs < 1:
        parser.error("Use native Windows, Python 3.13 or later and a positive job count.")
    BUILD.mkdir(mode=0o700, parents=True, exist_ok=True)
    powershell = Path(os.environ["SYSTEMROOT"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    subprocess.run([powershell, "-NoProfile", "-NonInteractive", "-File", HERE / "check_cache.ps1", BUILD], check=True)
    with tempfile.TemporaryDirectory(prefix="build-", dir=BUILD) as scratch:
        build(Path(scratch), args.jobs, args.with_control, args.source)

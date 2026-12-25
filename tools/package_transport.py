# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Build the Windows account and seat helper in isolation from the match service."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import venv
from importlib.metadata import distributions


PROJECT = Path(__file__).resolve().parents[1]
SOURCE = PROJECT / "transport"
BUILD = PROJECT / "build"


def copy_notices(environment, target):
    target.mkdir()
    python = environment / "Scripts/python.exe"
    prefix = subprocess.check_output([python, "-I", "-c", "import sys; print(sys.base_prefix)"], text=True).strip()
    shutil.copyfile(Path(prefix) / "LICENSE.txt", target / "Python.txt")
    for dist in distributions(path=[str(environment / "Lib/site-packages")]):
        name = dist.metadata["Name"]
        if name.lower() == "pip":
            continue
        found = False
        for member in dist.files or ():
            if not any(part.endswith(".dist-info") for part in member.parts):
                continue
            if not member.name.lower().startswith(("license", "notice", "copying")):
                continue
            dest = target / name / Path(*member.parts)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(dist.locate_file(member), dest)
            found = True
        if not found:
            raise ValueError(f"Missing distribution notice for {name}")
        if name.lower() == "certifi":
            (target / name / "SOURCE.txt").write_text(
                f"Source distribution for certifi {dist.version}: https://pypi.org/project/certifi/{dist.version}/#files\n",
                encoding="ascii", newline="\n")


def stage_sources(target):
    """The helper's own files with Unix line ends and without the public copy's licence line, which moves every line
    of code by one. So a build from the public source gives the very same bytes."""
    target.mkdir()
    for path in (*sorted(SOURCE.glob("*.py")), SOURCE / "rank-admission-v9.json", PROJECT / "client/studio/group_studio_pin.gd"):
        data = path.read_bytes().replace(b"\r\n", b"\n")
        first, _, rest = data.partition(b"\n")
        (target / path.name).write_bytes(rest if b"LICENSE-SCOPE.md" in first else data)


def main(binding, wheels, build):
    if sys.platform != "win32" or sys.version_info[:2] not in ((3, 12), (3, 13), (3, 14)):
        raise SystemExit("Build the Windows x64 development transport with CPython 3.12–3.14.")
    build.mkdir(exist_ok=True)
    (build / ".gdignore").touch()
    environment = build / "seat-build-python"
    python = environment / "Scripts/python.exe"
    if not python.is_file():
        venv.EnvBuilder(with_pip=False).create(environment)
    if wheels:
        # WMI may be unavailable to the build's account. Ask Python's
        # platform module to use its Win32 fallback in this build venv only.
        (environment / "Lib/site-packages/offline_platform.pth").write_text(
            "import platform; platform._wmi = None\n", encoding="ascii")
    if not python.with_name("pip.exe").is_file():
        subprocess.run([python, "-I", "-m", "ensurepip", "--default-pip"], check=True)
    env = {k: v for k, v in os.environ.items() if k.upper() in {
        "SYSTEMROOT", "WINDIR", "COMSPEC", "PATH", "TEMP", "TMP", "USERPROFILE", "APPDATA", "LOCALAPPDATA"}}
    env["PIP_CONFIG_FILE"] = os.devnull
    sources = (["--no-index", "--no-cache-dir", "--find-links", str(wheels.resolve(strict=True))]
               if wheels else ["--index-url", "https://pypi.org/simple"])
    subprocess.run([python, "-I", "-m", "pip", "--isolated", "--disable-pip-version-check", "install",
                    "--no-input", "--require-hashes", "--only-binary=:all:", *sources, "-r", SOURCE / "build-requirements.txt"], env=env, check=True)
    # PyInstaller bundles a C runtime it finds on PATH. Left as it was, the helper shipped the copy
    # of whichever other program came first there. Search Windows alone, which has its own.
    windows = Path(env.get("SYSTEMROOT") or env["SystemRoot"])
    env["PATH"] = os.pathsep.join((str(windows / "System32"), str(windows)))
    env.update(PYTHONHASHSEED="0", SOURCE_DATE_EPOCH="1704067200")
    package_helper(python, env, None, build)
    if binding:
        package_helper(python, env, binding, build)


def package_helper(python, env, binding, build):
    name = "TriggerOnAccount"
    destination = build / ("release-player" if binding else "player") / "account"
    destination.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as tmp:
        stage = Path(tmp)
        env["PYINSTALLER_CONFIG_DIR"] = str(stage / "cache")
        common = [python, "-s", "-P", "-m", "PyInstaller", "--onedir", "--console", "--noupx",
                  "--name", name, "--log-level", "WARN", "--distpath", stage / "dist",
                  "--workpath", stage / "work", "--specpath", stage]
        source = stage / "source"
        stage_sources(source)
        arguments = ["--add-data", str(source / "rank-admission-v9.json") + ":.",
                     "--add-data", str(source / "group_studio_pin.gd") + ":.", source / ("bound_helper.py" if binding else "account_helper.py")]
        subprocess.run([*common, *arguments], env=env, cwd=stage, check=True)
        package = stage / "dist" / name
        if binding:
            shutil.copyfile(binding, package / "_internal/service.json")
        copy_notices(python.parents[1], package / "notices")
        manifest = {f.relative_to(package).as_posix(): hashlib.sha256(f.read_bytes()).hexdigest()
                    for f in sorted(package.rglob("*")) if f.is_file()}
        backup = stage / "previous"
        if destination.exists():
            destination.rename(backup)
        try:
            package.rename(destination)
        except OSError:
            if backup.exists():
                backup.rename(destination)
            raise
        (stage / "manifest").write_text(json.dumps(manifest,sort_keys=True), encoding="ascii")
        os.replace(stage / "manifest", build / ("release-account-files.json" if binding else "account-files.json"))
    print(f"Packaged transport: {destination}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--binding", type=Path)
    parser.add_argument("--wheels", type=Path)
    parser.add_argument("--stage", type=Path, default=BUILD)
    options = parser.parse_args()
    main(options.binding, options.wheels, options.stage.resolve())

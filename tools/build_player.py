# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Build the player from a clean Godot project containing only its presentation inputs."""

import argparse
import hashlib
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


PROJECT = Path(__file__).resolve().parents[1]
VERSION = "4.7.2.stable.official.ed1daf0bf"
TEMPLATE = Path("Godot/export_templates/4.7.2.stable/windows_release_x86_64.exe")
TEMPLATE_SHA = "43c66b507c637a54ebaf0e6356cbf8b37af1fc50a2e275c3ccb5781d8eabc055"


def run(engine, args, directory, env):
    result = subprocess.run([engine, "--headless", *args], cwd=directory, env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf8", errors="replace")
    print(result.stdout, end="")
    result.check_returncode()
    if any(line.startswith(("SCRIPT ERROR:", "ERROR:")) for line in result.stdout.splitlines()):
        raise RuntimeError("Godot reported an error.")


def assign_resource_ids(project):
    # Only the clean import tree needs sidecars. A new Godot random UID on
    # each clean import would also invalidate every exported renderer seed.
    for path in project.rglob("*"):
        if path.suffix not in (".gd", ".gdshader", ".gdshaderinc"):
            continue
        sidecar = path.with_name(path.name + ".uid")
        if not sidecar.exists():
            # Godot 4.7 uses digits a-y,0-8. Twelve digits fit in 63 bits.
            digest = hashlib.sha256(path.relative_to(project).as_posix().encode()).digest()
            uid = "".join("abcdefghijklmnopqrstuvwxy012345678"[byte % 34] for byte in digest[:12])
            sidecar.write_text("uid://" + uid + "\n", encoding="ascii")


def build(engine, windows, *, stage=None, candidate=None, code_only=False, walk_pin=None, binding=None):
    if subprocess.check_output([engine, "--version"], text=True).strip() != VERSION:
        raise ValueError("Use the pinned Godot " + VERSION + " editor.")
    build_dir = PROJECT / "build" if stage is None else stage.resolve()
    if candidate and (stage is None or build_dir == (PROJECT / "build").resolve()):
        raise ValueError("Qualify candidate templates in a separate build directory.")
    build_dir.mkdir(parents=True, exist_ok=True)
    (build_dir / ".gdignore").touch()
    output = build_dir / "player"
    output.mkdir(mode=0o700, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="shell-export-", dir=build_dir) as scratch:
        work = Path(scratch)
        source = work / "project"
        source.mkdir()
        for name in ("project.godot", "export_presets.cfg", "default_bus_layout.tres"):
            shutil.copy2(PROJECT / name, source / name)
        # Godot stores a global script class cache even in a selected-resource pack.
        # Import only the active tree; an old local import must never contribute classes or art.
        (source / "shell").mkdir()
        if walk_pin and not re.fullmatch(r"[0-9a-f]{64}", walk_pin):
            raise ValueError("Invalid Cityscape presentation digest.")
        (source / "shell/city_walk.sha256").write_text(walk_pin or "", encoding="ascii")
        for path in (PROJECT / "shell").iterdir():
            if path.is_file() and path.suffix in (".gd", ".uid", ".tscn", ".json", ".svg"):
                shutil.copy2(path, source / "shell" / path.name)
        shutil.copytree(PROJECT / "shell/room_fittings", source / "shell/room_fittings")
        # The export takes listed files only, and a script left out fails first in a player's match.
        presets = (PROJECT / "export_presets.cfg").read_text(encoding="utf8")
        unlisted = [path.name for path in (PROJECT / "shell").glob("*.gd") if presets.count(f'"res://shell/{path.name}"') != 2]
        if unlisted:
            raise ValueError("Not in both export presets: " + ", ".join(sorted(unlisted)))
        shared = source / "client"
        shared.mkdir()
        for folder in ("fonts", "startup"):
            shutil.copytree(PROJECT / "client" / folder, shared / folder)
        (shared / "studio").mkdir()
        shutil.copyfile(PROJECT / "client/studio/operator_charts.res", shared / "studio/operator_charts.res")
        shutil.copyfile(PROJECT / "client/studio/group_studio_pin.gd", shared / "studio/group_studio_pin.gd")
        if windows and not code_only:
            studio = PROJECT / "client/studio/group_studio.bin"
            if not studio.is_file():
                raise ValueError("The squad portrait pack is not in the public source: use --code-only.")
            shutil.copyfile(studio, shared / "studio/group_studio.bin")
        for name in ("group_studio.gd", "group_studio_worker.gd", "squad_photo_request.gd", "studio_process.gd"):
            shutil.copyfile(PROJECT / "client" / name, shared / name)
        editor_scripts = (
            "build_choices.gd", "equipment_range.gd", "fitting_allocation.gd",
            "fitting_catalog.gd", "fitting_composite.gd", "fitting_gun.gd",
            "fitting_optics.gd", "fitting_paths.gd", "fitting_readout.gd",
            "fitting_reticle.gd", "fitting_scope_preview.gd", "fitting_text.gd",
            "menu_style.gd", "parameter_chart.gd", "trigger_set.gd",
            "viper_pad.gd", "city_field_hud.gd", "city_radar.gd",
            "hand_sign.gd", "shooter_dot.gd", "shooter_presets.gd", "hit_arcs.gd", "wear_bars.gd",
        )
        for name in editor_scripts:
            shutil.copyfile(PROJECT / "client" / name, shared / name)
        if windows and not code_only:
            shutil.copyfile(PROJECT / "client/studio/scope_lane.bin", shared / "studio/scope_lane.bin")
        for name in ("studio_wardrobe.gdshader", "portrait_depth.gdshaderinc"):
            shutil.copyfile(PROJECT / "client" / name, shared / name)
        for name in ("menu_music.gd", "menu_sound_pin.gd", "startup_cube.gd"):
            for path in (PROJECT / "client").glob(name + "*"):
                shutil.copy2(path, shared / path.name)
        env = {key: value for key, value in os.environ.items() if key.upper() in {
            "SYSTEMROOT", "WINDIR", "SYSTEMDRIVE", "COMSPEC", "PATH", "PATHEXT",
            "TEMP", "TMP", "APPDATA", "LOCALAPPDATA", "USERPROFILE", "HOME",
        }}
        if windows:
            expected = candidate.stem if candidate else TEMPLATE_SHA
            template = candidate or PROJECT / "build/win-template" / (expected + ".exe")
            if not candidate and not template.is_file():
                subprocess.run([sys.executable, PROJECT / "tools/windows_template/build.py"], check=True)
            if not template.is_file():
                raise ValueError("The build did not produce the qualified Windows template " + expected)
        env["APPDATA"] = str(work / "profile")
        env["LOCALAPPDATA"] = str(work / "profile/local")
        # Godot writes tmpproject.binary under TEMP during export.
        env["TMP"] = env["TEMP"] = str(work)
        if windows:
            target = Path(env["APPDATA"]) / TEMPLATE
            target.parent.mkdir(parents=True)
            shutil.copy2(template, target)
            if hashlib.sha256(target.read_bytes()).hexdigest() != expected:
                raise ValueError("Staged Windows template differs from its pin.")
        if windows and not code_only and not binding:
            raise ValueError("Building both players requires an explicit public binding.")
        # Each preset compiles one trust policy. A code-only CI pack has no endpoint.
        program = source / "shell/service_binding.gd"
        service = source / "shell/service.json"
        service.write_bytes(b"{}")
        assign_resource_ids(source)
        shutil.copyfile(PROJECT / "tools/disband.svg.import", source / "shell/disband.svg.import")
        run(engine, ["--path", source, "--import"], work, env)
        for preset, filename in (("Windows", "client.pck"), ("Windows Release", "release.pck")):
            development = preset == "Windows"
            shutil.copyfile(PROJECT / "tools/development_binding.gd" if development else PROJECT / "shell/service_binding.gd", program)
            if not development and binding:
                shutil.copyfile(binding, service)
            pack = work / filename
            run(engine, ["--path", source, "--export-pack", preset, pack], work, env)
            run(engine, ["--main-pack", pack, "--script", PROJECT / "tools/check_shell_pack.gd"], work, env)
            device_env = dict(env, APPDATA=str(work / (filename + "-test")))
            run(engine, ["--main-pack", pack, "--script", PROJECT / "tools/test_shell_device.gd",
                         "--", "--fresh-device-test"], work, device_env)
            os.replace(pack, build_dir / filename)
            if windows:
                game = work / "TriggerOnOnline.exe"
                destination = output if development else build_dir / "release-player"
                destination.mkdir(exist_ok=True)
                run(engine, ["--path", source, "--export-release", preset, game], work, env)
                run(engine, ["--main-pack", game, "--script", PROJECT / "tools/check_shell_pack.gd"], work, env)
                digest = hashlib.sha256(game.read_bytes()).hexdigest()
                os.replace(game, destination / game.name)
                (build_dir / (destination.name + ".sha256")).write_text(digest + "\n", encoding="ascii")
        if windows:
            for name, original in (("COPYING.txt", "startup/COPYING.txt"), ("CREDITS.txt", "startup/CREDITS.txt"),
                                   ("OFL.txt", "fonts/OFL.txt")):
                shutil.copy2(shared / original, output / name)
            print(output / game.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--windows", action="store_true")
    parser.add_argument("--code-only", action="store_true", help="Build CI artifacts without private studio assets.")
    parser.add_argument("--walk-pin", help="SHA-256 of the frozen Cityscape field presentation pack.")
    parser.add_argument("--stage", type=Path, help="Separate output directory for qualification.")
    parser.add_argument("--candidate", type=Path, help="Staged Windows template named by its SHA-256.")
    parser.add_argument("--binding", type=Path, help="The service.json of the server to play on.")
    options = parser.parse_args()
    if options.candidate and not (options.windows and options.stage):
        parser.error("--candidate requires --windows and --stage")
    build(options.godot.resolve(strict=True), options.windows, stage=options.stage,
          candidate=options.candidate, code_only=options.code_only, walk_pin=options.walk_pin, binding=options.binding)

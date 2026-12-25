# The source in this repository

This is the published part of Trigger On Online's Windows client, so that anyone can read how the game works on their PC. It is copied from the project's private repository, one commit per release.

## What is here

- `shell/`, `client/`: the game's screens, menus, field view and controls (GDScript, Godot 4.7.2).
- `battle_frontend/`: how fighters, Triggers, damage and fields are drawn.
- `transport/`: the sign-in helper and the match connection (Python).
- `shell/room_fittings/`, `client/studio/operator_charts.res`: where the fields' furniture stands, and the Operator's maps.
- `client/studio/portraits/`: how squad pictures are posed.
- `tools/`: the build scripts, the two patches to the Godot export template, and a check of your download.

## What the game does on your PC

So that nothing here surprises you or an AI that reads the code:

- **Server.** It talks to one game server, by its IP address, over HTTPS on port 8443. The address and the server's certificates are in `account/_internal/service.json` of the download, and again inside the game. It trusts only those certificates for this server, not the public ones. Before you sign in it only asks whether the server is up and which version is current.
- **Matches.** Encrypted UDP (QUIC) to ports 28470 to 28533 of the server, or of another public address that the server names.
- **Sign-in.** It opens your browser on the sign-in page, which Amazon hosts. You type your password there and the game never sees it. To get the answer back, the helper listens on your own PC only (`127.0.0.1`): on a random port while you sign in, up to 10 minutes, and on port 28463 for a few seconds when you sign out. While you stay signed in, the helper also contacts Amazon's sign-in service directly, to renew the sign-in and to end it when you sign out.
- **What it keeps.** One entry in Windows Credential Manager that keeps you signed in, removed when you sign out. If signing out fails, the entry stays until the next start tries again. Settings, clips and prepared shaders are in `%APPDATA%\Godot\app_userdata\Trigger On Online`.
- **Other programs it starts.** `account/TriggerOnAccount.exe`, the sign-in helper. The Update button opens this repository's releases page in your browser, and the clips button opens the clips folder.
- **A second, hidden copy of the game.** The helper starts `TriggerOnOnline.exe` once more on a separate, invisible Windows desktop, to draw the squad pictures without a window on your screen. It ends with the helper. The code is `transport/squad_studio.py`.
- **What it reads.** Its own files, and a picture that you choose for a squad emblem. Only the small 4-shade drawing made from it is sent.
- **What it does not have.** We put no code in it that updates it, runs anything it downloaded, or reads the registry, the clipboard, your screen outside the game, the microphone or keys typed in other programs. The Copy buttons write to the clipboard.

Not signed: Windows cannot tell you who made these files.

## Check your download

The check compares the download with this source. It never starts the game. You need Windows, Python 3.14, the official Godot 4.7.2 (both of its programs in one folder) and this repository at the release's tag. Keep the repository in a folder with a short path, such as `C:\too`, because Godot's source has long file names:

```powershell
git clone --branch v0.1.1 https://github.com/gyozadrift/trigger-on-online.git C:\too
```

Run everything below in that folder. First make a new folder `parts` and fill it. You can leave things out: the check then says NOT CHECKED for them.

1. **The Python packages**, from PyPI:

   ```powershell
   python -m pip download --require-hashes --only-binary=:all: --no-deps -d parts -r transport/build-requirements.txt
   ```

2. **The Python runtime.** The helper uses the public build by Astral, not the one from python.org. Save [`cpython-3.14.11+20261215-x86_64-pc-windows-msvc-install_only_stripped.tar.gz`](https://github.com/astral-sh/python-build-standalone/releases/tag/20261215) in `parts` without unpacking it. The packages and the runtime are checked together, so without this file the packages count as not checked too.
3. **The engine**, which you build yourself from Godot's source and the three small patches in `tools/windows_template/`. It needs Git, downloads about 330 MB and Godot's source, and took 6 to 8 minutes on a fast PC. The first line lets this one PowerShell window run a small script, `check_cache.ps1`, which makes sure that no other user of the PC can change the build's files:

   ```powershell
   Set-ExecutionPolicy -Scope Process Bypass
   python tools/windows_template/build.py
   ```

   Copy the `.exe` it makes in `build/win-template` to `parts`. Its name is its SHA-256. Two builds on the release PC, both by these instructions, gave `43c66b507c637a54ebaf0e6356cbf8b37af1fc50a2e275c3ccb5781d8eabc055`. Nobody has tried it on another PC yet, so a different result there does not by itself mean harm.

Then run the check. It makes Godot compile the scripts, which writes a few of Godot's own settings files to your user profile:

```powershell
python tools/verify_release.py "path/to/Trigger On Online" "path/to/Godot_v4.7.2-stable_win64_console.exe" parts
```

Every line says CHECKED or NOT CHECKED. Without `parts` it still checks every script, every separate shader file and the sign-in helper's own code.

**The sign-in helper, built again by GitHub.** From version 0.1.1, GitHub also builds `account/` from this source and the public packages it names, and signs the SHA-256 of each file. The files you download were built on our PC. If this command succeeds, yours is byte for byte the one GitHub built from the commit you have here. It needs [GitHub's command line](https://cli.github.com) and a free GitHub account (`gh auth login`):

```powershell
gh attestation verify "path/to/Trigger On Online/account/TriggerOnAccount.exe" --repo gyozadrift/trigger-on-online --signer-workflow gyozadrift/trigger-on-online/.github/workflows/helper.yml --source-digest (git rev-parse HEAD)
```

It checks only the file you name, so run it for each file in `account/` that you want to know about. `account/_internal/service.json` is not built there: it holds the address and public certificates of the game's server.

**What the check cannot tell you:**

- It does not compare shaders saved inside scenes, the project's settings, the prepared shaders for graphics cards, or art, sound and data. It does search all of the game's packs for scripts hidden in them.
- Two scripts are known only by their hash. They are named below, and you can read both in the download.
- It shows where the code comes from, not that the code is harmless. For that, read the source or have an AI read it. `transport/` and `shell/` are where the network, files and other programs are.
- It is not a malware scanner. If you do not trust where you got the download, do not run the check on it. Compare the zip's SHA-256 with the one on the releases page first.

## What is not here

You can read this source, but you cannot build the complete game from it. These are left out:

- Art, character models, field scenes, textures, music and sounds. Some of it is licensed to this project and may not be passed on.
- The bought animations, and two scripts that are tables made from them: `battle_frontend/arm_pose_tracks.gd` and `battle_frontend/rifle_dash_poses.gd`. You can read both in the download, in `shell-media/city-walk.pck`.
- Private packs of art, such as `client/studio/group_studio.bin`. The scripts and separate shader files in them are here; shaders saved inside scenes are not.
- The pictures shown while the game starts, `client/startup/startup.png` and `startup_first.png`, and the release's `CREDITS.txt`.
- Smaller inputs of the build: the full Japanese font, the fields' data (`fields/*.json`), `shell/city_walk.sha256` (the hash of the field pack) and `client/studio/scope_lane.bin` (the practice range in the scope preview: models and materials, no scripts).
- `shell/service.json`, the address and public certificates of the game's server, which every download holds.
- The server. It decides every hit, result and rank.
- Most tests, which need the parts above.

Comments that named private files were shortened, and so were a few lines of the build tools. The game's code itself is the code that ships, after the one-line licence notice on top of each file.

Comments also name server files, tests and clips that are not here. "Frozen" in a comment means Trigger On 0.65.53, the offline game this one is made from.

## Licence

See [LICENSE-SCOPE.md](LICENSE-SCOPE.md) and [THIRD-PARTY.md](THIRD-PARTY.md).

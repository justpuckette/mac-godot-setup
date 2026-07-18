# mac-godot-setup

Reproducible Godot mobile-game dev environment for Apple Silicon Macs.
Run one script on any Mac to get an identical toolchain (Godot, JDK 17,
Android SDK/NDK/emulator, signing keystore, and Godot wired for Android export).

## Usage

```bash
git clone https://github.com/<your-username>/mac-godot-setup.git
cd mac-godot-setup
./godot-mobile-bootstrap.sh
```

The script is **idempotent** — safe to re-run. It installs only what's missing
and reports everything already present. No `sudo`, no Homebrew required.

For iOS, install **Xcode** from the Mac App Store afterward (the script detects
its absence and prints the finishing commands).

## What it installs (all user-local)

| Component | Location |
|-----------|----------|
| Godot editor + export templates | `/Applications/Godot.app`, `~/Library/Application Support/Godot/` |
| JDK 17 (Temurin) | `~/Library/Java/JavaVirtualMachines/temurin-17.jdk` |
| Android SDK / NDK / emulator | `~/Library/Android/sdk` |
| Debug keystore + emulator AVD | `~/.android/` |

## Portability model

- **Toolchain** → reproduced by this script (pinned versions at the top of the file).
- **Game projects** → keep in their own git repos; use `templates/godot.gitignore`.
- **Release keystore** → store in a password manager, **never** commit it.

To upgrade every machine, bump the version variables at the top of the script and re-run.

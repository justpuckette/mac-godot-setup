# mac-godot-setup

Reproducible **Godot mobile game development** environment for Apple Silicon Macs.

Run one script on any Mac and get an identical toolchain: Godot, JDK 17, the full
Android SDK/NDK/emulator stack, a signing keystore, and Godot pre-wired for Android
export. Designed for developers who move between multiple Macs and want every machine
to behave the same.

- **No `sudo`** — everything installs user-local
- **No Homebrew required**
- **Idempotent** — safe to re-run; installs only what's missing
- **Pinned versions** — every machine gets the same toolchain

---

## Table of contents

- [Quick start](#quick-start)
- [What gets installed](#what-gets-installed)
- [Manual steps (iOS / Xcode)](#manual-steps-ios--xcode) ← **required for iOS**
- [Verifying your setup](#verifying-your-setup)
- [Daily workflow](#daily-workflow)
- [Exporting to Android](#exporting-to-android)
- [Exporting to iOS](#exporting-to-ios)
- [Portability model](#portability-model)
- [Upgrading versions](#upgrading-versions)
- [Troubleshooting](#troubleshooting)

---

## Quick start

```bash
git clone https://github.com/justpuckette/mac-godot-setup.git
cd mac-godot-setup
./godot-mobile-bootstrap.sh     # installs everything (Android side is fully automated)
./check-dependencies.sh         # verify — should report 0 failures
```

Then complete the [manual iOS steps](#manual-steps-ios--xcode) if you want to build for iPhone.

> **Heads-up on download size.** The bootstrap pulls ~4 GB total (Godot export
> templates alone are 1.2 GB, the Android system image + NDK another ~2.5 GB).
> On a slow connection see [Troubleshooting](#troubleshooting) — there's a known
> GitHub download failure worth knowing about.

---

## What gets installed

All paths are user-local, so nothing needs admin rights.

| Component | Version | Location |
|-----------|---------|----------|
| Godot editor | 4.7.1-stable (GDScript build) | `/Applications/Godot.app` |
| Export templates | 4.7.1.stable | `~/Library/Application Support/Godot/export_templates/4.7.1.stable/` |
| JDK (Temurin) | 17 | `~/Library/Java/JavaVirtualMachines/temurin-17.jdk` |
| Android SDK | platform 35, build-tools 35.0.0 | `~/Library/Android/sdk` |
| Android NDK | r23c (23.2.8568313) | `~/Library/Android/sdk/ndk/` |
| Emulator + system image | API 35, `arm64-v8a` (native on Apple Silicon) | `~/Library/Android/sdk/` |
| Emulator device (AVD) | `Pixel_7_API35` | `~/.android/avd/` |
| Debug keystore | `androiddebugkey` | `~/.android/debug.keystore` |

It also:

- Writes `JAVA_HOME` / `ANDROID_HOME` / `PATH` into `~/.zshrc`
- Wires the Android SDK, JDK, and keystore paths **directly into Godot's editor settings**

> **Why wire paths into Godot instead of relying on env vars?** Apps launched from
> the Dock/Finder don't read `~/.zshrc`, so Godot would never see `ANDROID_HOME`.
> Writing the paths into `editor_settings-4.7.tres` makes Android export work no
> matter how Godot is launched.

**JDK 17 specifically** — Godot 4's Android build requires JDK 17. Newer JDKs
(21, 23…) will fail the Gradle build. The script pins 17 deliberately.

---

## Manual steps (iOS / Xcode)

**The Android side is fully automated. iOS is not, and cannot be** — Xcode is only
distributed through the Mac App Store, which requires an interactive Apple ID login.
Do these once per Mac.

### 1. Install Xcode

Install **Xcode** from the **Mac App Store** (~7–10 GB). The Command Line Tools alone
are *not* sufficient — you need full Xcode for iOS builds and the Simulator.

### 2. Point the toolchain at Xcode and accept the license

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
sudo xcodebuild -runFirstLaunch
```

*(These need your password — that's why the script can't do them.)*

### 3. Install the iOS Simulator runtime

Modern Xcode ships **without** any iOS simulator runtime; it's a separate ~7 GB download.

**Recommended (resumable, shows progress):**

> **Xcode → Settings (⌘,) → Components → find `iOS` → click `Get`**

**Command-line alternative:**

```bash
xcodebuild -downloadPlatform iOS
```

On a slow connection prefer the GUI method — it resumes cleanly if interrupted.

### 4. Verify

```bash
xcrun simctl list runtimes            # should list an iOS runtime
xcrun simctl list devices available   # should list iPhone simulators
./check-dependencies.sh               # iOS section should be all green
```

### What you need an Apple Developer account for

| Task | Requirement |
|------|-------------|
| Run in the **iOS Simulator** | Nothing — no account, no signing |
| Install on **your own iPhone** | Free Apple ID (app expires after 7 days) |
| **TestFlight / App Store** | Paid Apple Developer Program ($99/yr) |

---

## Verifying your setup

```bash
./check-dependencies.sh            # full report
./check-dependencies.sh --quiet    # only problems + summary
```

Read-only — it installs nothing. It checks every component, prints versions and
paths, and suggests a fix command for anything missing. Exit code `0` = all good,
`1` = something required is missing (handy in CI or a login script).

---

## Daily workflow

```bash
# machine A
cd ~/games/mygame && git add -A && git commit -m "..." && git push

# machine B
cd ~/games/mygame && git pull      # open in Godot — export presets already there
```

Start the Android emulator any time:

```bash
$ANDROID_HOME/emulator/emulator -avd Pixel_7_API35 &
adb devices                        # confirm it appears
```

---

## Exporting to Android

1. Open your project in Godot
2. **Project → Export… → Add… → Android**
3. Set a unique **Package Name** (e.g. `com.yourname.yourgame`)
4. With the emulator running, click the **Android icon** in the top-right toolbar
   for one-click deploy — or **Export Project** to write an APK

Two project settings are required for Android and easy to miss:

| Setting | Value |
|---------|-------|
| **Rendering → Renderer** | `Mobile` (or `Compatibility`) |
| **Rendering → Textures → VRAM Compression → Import ETC2 ASTC** | ✅ enabled |
| **Application → Config → Icon** | set one (export warns without it) |

Command-line export:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless \
  --path /path/to/project --export-debug "Android" /tmp/game.apk
adb install -r /tmp/game.apk
```

**Gradle builds.** The default export uses Godot's prebuilt template — fast, and
needs no Gradle/NDK work. You only need **Project → Install Android Build Template**
(which enables `Use Gradle Build`) if you add native plugins/GDExtensions or need
custom `AndroidManifest` entries. The NDK is installed for exactly that case.

---

## Exporting to iOS

1. **Project → Export… → Add… → iOS**
2. Set the **Bundle Identifier** (e.g. `com.yourname.yourgame`)
3. Export — Godot generates an **Xcode project** (it does not produce an `.ipa` directly)
4. Open the generated `.xcodeproj` in Xcode
5. Choose an **iPhone Simulator** as the run destination → **Run** (▶)

For a physical device, select your device, then set **Signing & Capabilities → Team**
to your Apple ID and let Xcode manage signing.

---

## Portability model

The core idea: **separate your work from your toolchain.**

| Thing | How it travels | Why |
|-------|----------------|-----|
| **Toolchain** (Godot, JDK, SDK) | *Reproduced* by `godot-mobile-bootstrap.sh` | Never sync 5 GB of SDK between machines |
| **Game projects** | **git** — commit `export_presets.cfg` | Export config travels with the project |
| **Godot editor settings** | Written per-machine by the script | Paths are machine-local |
| **Debug keystore** | Generated per-machine | Debug-only, disposable |
| **Release keystore** | **Password manager — never git** | Losing it means you can never update your app |

Use `templates/godot.gitignore` as each project's `.gitignore`. It excludes the
`.godot/` cache, build output, and (critically) `*.keystore` / `*.jks`.

> ⚠️ **Don't** put Godot projects in iCloud/Dropbox/Drive. The `.godot/` cache
> generates thousands of files and cloud sync will corrupt it mid-write. Use git.

> 🔑 **The release keystore is the one irreplaceable artifact.** Google Play ties
> your app's identity to it forever. Back it up somewhere encrypted before you ship.

---

## Upgrading versions

Every version lives in one block at the top of **both** scripts:

```bash
GODOT_VERSION="4.7.1-stable"
ANDROID_BUILD_TOOLS="35.0.0"
ANDROID_PLATFORM="android-35"
ANDROID_NDK="23.2.8568313"
JDK_FEATURE="17"
```

Bump them in `godot-mobile-bootstrap.sh` **and** `check-dependencies.sh` (keep them in
sync), commit, then `git pull && ./godot-mobile-bootstrap.sh` on each machine.

---

## Troubleshooting

### `Error 618 jwt:expired` when downloading export templates

GitHub release URLs carry a **signed token that expires**. The 1.2 GB template file
takes ~35 min on a 5 Mbps connection — longer than the token lives — so the download
dies, and a browser "resume" reuses the dead link and fails again.

**Fix:** download it fresh from the canonical URL (don't resume an old one):

```
https://github.com/godotengine/godot/releases/download/4.7.1-stable/Godot_v4.7.1-stable_export_templates.tpz
```

Then install via **Godot → Editor → Manage Export Templates → Install from File**, or:

```bash
cd /tmp && unzip -q ~/Downloads/Godot_v4.7.1-stable_export_templates.tpz
mkdir -p ~/Library/Application\ Support/Godot/export_templates/4.7.1.stable
cp -R templates/. ~/Library/Application\ Support/Godot/export_templates/4.7.1.stable/
```

`curl` handles this better than a browser, since each retry re-fetches a fresh token:

```bash
curl -fL -C - --retry 8 --retry-all-errors -o templates.tpz \
  "https://github.com/godotengine/godot/releases/download/4.7.1-stable/Godot_v4.7.1-stable_export_templates.tpz"
```

### Export fails: "ETC2/ASTC texture compression is required"

Project Settings → enable **Advanced Settings** → **Rendering → Textures → VRAM
Compression → Import ETC2 ASTC**.

### Godot can't find the Android SDK

Check **Editor → Editor Settings → Export → Android**. `Android Sdk Path` should be
`~/Library/Android/sdk` and `Java Sdk Path` the Temurin 17 home. Re-running the
bootstrap script rewrites both. Note that env vars alone won't help when Godot is
launched from the Dock.

### Gradle build fails with an obscure Java error

You're almost certainly on the wrong JDK. Godot 4 requires **JDK 17**:

```bash
$JAVA_HOME/bin/java -version   # must report 17.x
```

### Emulator won't start or is extremely slow

Confirm you're using the **`arm64-v8a`** system image — an `x86_64` image forces
emulation on Apple Silicon and is unusably slow. The arm64 image boots in ~10–20 s.

```bash
adb devices                        # 'offline' just means still booting
adb -s emulator-5554 emu kill      # force stop a stuck instance
```

### `adb` not found

Open a new terminal (to pick up `~/.zshrc`), or:

```bash
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
```

---

## Repository contents

| File | Purpose |
|------|---------|
| `godot-mobile-bootstrap.sh` | Idempotent installer for the whole toolchain |
| `check-dependencies.sh` | Read-only health check; verifies everything, suggests fixes |
| `templates/godot.gitignore` | Per-project `.gitignore` for Godot mobile projects |
| `README.md` | This document |

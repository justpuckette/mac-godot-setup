#!/usr/bin/env bash
#
# godot-mobile-bootstrap.sh
# --------------------------------------------------------------------------
# Idempotent setup for Godot iOS/Android game development on Apple Silicon.
# Run it on any fresh (or existing) Mac to reproduce an identical toolchain.
# Safe to re-run: it only installs what's missing and reports what's present.
#
# Everything installs USER-LOCAL (no sudo, no Homebrew required):
#   Godot editor .............. /Applications/Godot.app  (falls back to ~/Applications)
#   Export templates .......... ~/Library/Application Support/Godot/export_templates/
#   JDK 17 (Temurin) .......... ~/Library/Java/JavaVirtualMachines/temurin-17.jdk
#   Android SDK/NDK/emulator .. ~/Library/Android/sdk
#   Debug keystore ............ ~/.android/debug.keystore
#   Emulator device (AVD) ..... ~/.android/avd/Pixel_7_API35.avd
#
# The only thing this CANNOT automate is full Xcode (Mac App Store login
# required) — it detects and tells you what to do for the iOS side.
# --------------------------------------------------------------------------
set -euo pipefail

# ======== PINNED VERSIONS (bump here to upgrade everywhere) ================
GODOT_VERSION="4.7.1-stable"          # editor + export templates
GODOT_MAJOR_MINOR="4.7"               # used for editor_settings-<X>.tres
ANDROID_BUILD_TOOLS="35.0.0"
ANDROID_PLATFORM="android-35"
ANDROID_NDK="23.2.8568313"            # Godot 4.x expected NDK (r23c)
ANDROID_SYSIMG="system-images;android-35;google_apis;arm64-v8a"
JDK_FEATURE="17"                      # Godot 4 Android builds require JDK 17
# ==========================================================================

# ---- paths ----
GODOT_APP_SYS="/Applications/Godot.app"
GODOT_APP_USER="$HOME/Applications/Godot.app"
GODOT_CFG_DIR="$HOME/Library/Application Support/Godot"
TEMPLATES_DIR="$GODOT_CFG_DIR/export_templates/${GODOT_VERSION%-*}.stable"
JAVA_DIR="$HOME/Library/Java/JavaVirtualMachines/temurin-${JDK_FEATURE}.jdk"
JAVA_HOME_PATH="$JAVA_DIR/Contents/Home"
SDK="$HOME/Library/Android/sdk"
KEYSTORE="$HOME/.android/debug.keystore"
AVD_NAME="Pixel_7_API35"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ---- pretty output ----
c_g=$'\033[32m'; c_y=$'\033[33m'; c_r=$'\033[31m'; c_b=$'\033[36m'; c_0=$'\033[0m'
ok()   { echo "${c_g}✅ $*${c_0}"; }
info() { echo "${c_b}▶  $*${c_0}"; }
warn() { echo "${c_y}⚠️  $*${c_0}"; }
err()  { echo "${c_r}❌ $*${c_0}"; }
SUMMARY=()

# ---- guard: Apple Silicon ----
[ "$(uname -m)" = "arm64" ] || { err "This script targets Apple Silicon (arm64). Detected $(uname -m)."; exit 1; }

# ==========================================================================
# 1. Godot editor
# ==========================================================================
install_godot() {
  info "Godot ${GODOT_VERSION} editor"
  local dest=""
  for a in "$GODOT_APP_SYS" "$GODOT_APP_USER"; do
    if [ -d "$a" ] && "$a/Contents/MacOS/"* --version 2>/dev/null | grep -q "${GODOT_VERSION%-*}.stable"; then
      dest="$a"; break
    fi
  done
  if [ -n "$dest" ]; then ok "Godot ${GODOT_VERSION} present ($dest)"; SUMMARY+=("Godot ${GODOT_VERSION}: $dest"); return; fi

  local url="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_macos.universal.zip"
  info "downloading Godot…"
  curl -fL# -o "$TMP/godot.zip" "$url"
  unzip -q "$TMP/godot.zip" -d "$TMP/godot"
  local app; app="$(find "$TMP/godot" -maxdepth 1 -name '*.app' | head -1)"
  if cp -R "$app" /Applications/ 2>/dev/null; then dest="$GODOT_APP_SYS"; else
    mkdir -p "$HOME/Applications"; cp -R "$app" "$HOME/Applications/"; dest="$GODOT_APP_USER"; fi
  xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true
  ok "Godot installed at $dest"; SUMMARY+=("Godot ${GODOT_VERSION}: $dest")
}

# ==========================================================================
# 2. Export templates
# ==========================================================================
install_templates() {
  info "Godot export templates ${GODOT_VERSION}"
  if [ -f "$TEMPLATES_DIR/version.txt" ]; then ok "export templates present ($TEMPLATES_DIR)"; SUMMARY+=("Export templates: installed"); return; fi
  local url="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_export_templates.tpz"
  info "downloading export templates (~1.2 GB)…"
  curl -fL# -o "$TMP/templates.tpz" "$url"
  unzip -q "$TMP/templates.tpz" -d "$TMP/tpl"
  mkdir -p "$TEMPLATES_DIR"
  cp -R "$TMP/tpl/templates/." "$TEMPLATES_DIR/"
  ok "export templates installed → $TEMPLATES_DIR"; SUMMARY+=("Export templates: installed")
}

# ==========================================================================
# 3. JDK 17
# ==========================================================================
install_jdk() {
  info "JDK ${JDK_FEATURE} (Temurin)"
  if [ -x "$JAVA_HOME_PATH/bin/java" ]; then ok "JDK present ($("$JAVA_HOME_PATH/bin/java" -version 2>&1 | head -1))"; SUMMARY+=("JDK ${JDK_FEATURE}: $JAVA_HOME_PATH"); return; fi
  local url="https://api.adoptium.net/v3/binary/latest/${JDK_FEATURE}/ga/mac/aarch64/jdk/hotspot/normal/eclipse"
  info "downloading JDK…"
  curl -fL# -o "$TMP/jdk.tar.gz" "$url"
  mkdir -p "$TMP/jdk"; tar -xzf "$TMP/jdk.tar.gz" -C "$TMP/jdk"
  local inner; inner="$(ls -d "$TMP"/jdk/*/ | head -1)"
  mkdir -p "$(dirname "$JAVA_DIR")"; rm -rf "$JAVA_DIR"; mv "$inner" "$JAVA_DIR"
  ok "JDK installed → $JAVA_HOME_PATH"; SUMMARY+=("JDK ${JDK_FEATURE}: $JAVA_HOME_PATH")
}

# ==========================================================================
# 4. Android SDK + components
# ==========================================================================
install_android() {
  info "Android SDK + NDK + emulator"
  export JAVA_HOME="$JAVA_HOME_PATH"
  local cmdbin="$SDK/cmdline-tools/latest/bin"
  if [ ! -x "$cmdbin/sdkmanager" ]; then
    info "bootstrapping command-line tools…"
    local page cturl
    page="$(curl -fsSL https://developer.android.com/studio || true)"
    cturl="$(echo "$page" | grep -oE 'https://dl.google.com/android/repository/commandlinetools-mac-[0-9]+_latest.zip' | head -1)"
    [ -n "$cturl" ] || { err "could not resolve Android command-line tools URL"; return 1; }
    curl -fL# -o "$TMP/clt.zip" "$cturl"
    mkdir -p "$SDK/cmdline-tools"
    unzip -q "$TMP/clt.zip" -d "$TMP/clt"
    rm -rf "$SDK/cmdline-tools/latest"
    mv "$TMP/clt/cmdline-tools" "$SDK/cmdline-tools/latest"
  fi
  yes | "$cmdbin/sdkmanager" --sdk_root="$SDK" --licenses >/dev/null 2>&1 || true
  local pkgs=("platform-tools" "build-tools;${ANDROID_BUILD_TOOLS}" "platforms;${ANDROID_PLATFORM}" "emulator" "ndk;${ANDROID_NDK}" "$ANDROID_SYSIMG")
  local missing=()
  for p in "${pkgs[@]}"; do
    local path="${p//;//}"
    [ -e "$SDK/$path" ] || missing+=("$p")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    info "installing: ${missing[*]}"
    "$cmdbin/sdkmanager" --sdk_root="$SDK" "${missing[@]}" >/dev/null
  fi
  # verify
  local allok=1
  for p in "${pkgs[@]}"; do [ -e "$SDK/${p//;//}" ] || { err "missing $p"; allok=0; }; done
  [ $allok -eq 1 ] && { ok "Android SDK complete ($SDK)"; SUMMARY+=("Android SDK: complete"); } || SUMMARY+=("Android SDK: INCOMPLETE — re-run script")
}

# ==========================================================================
# 5. Debug keystore
# ==========================================================================
install_keystore() {
  info "Android debug keystore"
  if [ -f "$KEYSTORE" ]; then ok "debug keystore present"; SUMMARY+=("Debug keystore: present"); return; fi
  mkdir -p "$(dirname "$KEYSTORE")"
  "$JAVA_HOME_PATH/bin/keytool" -keyalg RSA -genkeypair -alias androiddebugkey \
    -keypass android -keystore "$KEYSTORE" -storepass android \
    -dname "CN=Android Debug,O=Android,C=US" -validity 9999 -deststoretype pkcs12 >/dev/null 2>&1
  ok "debug keystore created"; SUMMARY+=("Debug keystore: created")
}

# ==========================================================================
# 6. Emulator device (AVD)
# ==========================================================================
install_avd() {
  info "Emulator device (AVD) $AVD_NAME"
  export JAVA_HOME="$JAVA_HOME_PATH"
  local avdm="$SDK/cmdline-tools/latest/bin/avdmanager"
  if "$avdm" list avd 2>/dev/null | grep -q "Name: $AVD_NAME"; then ok "AVD $AVD_NAME present"; SUMMARY+=("Emulator AVD: $AVD_NAME"); return; fi
  echo "no" | "$avdm" create avd -n "$AVD_NAME" -k "$ANDROID_SYSIMG" -d "pixel_7" >/dev/null 2>&1
  ok "AVD $AVD_NAME created"; SUMMARY+=("Emulator AVD: $AVD_NAME created")
}

# ==========================================================================
# 7. Wire Godot editor settings (SDK / JDK / keystore paths)
# ==========================================================================
wire_godot() {
  info "wiring Godot editor settings"
  local godot
  godot="$( [ -d "$GODOT_APP_SYS" ] && echo "$GODOT_APP_SYS/Contents/MacOS/Godot" || echo "$GODOT_APP_USER/Contents/MacOS/Godot" )"
  local cfg="$GODOT_CFG_DIR/editor_settings-${GODOT_MAJOR_MINOR}.tres"
  [ -f "$cfg" ] || "$godot" --headless --quit >/dev/null 2>&1 || true
  [ -f "$cfg" ] || { warn "editor settings file not generated yet; open Godot once, then re-run"; return; }
  JAVA_HOME_PATH="$JAVA_HOME_PATH" SDK="$SDK" KEYSTORE="$KEYSTORE" python3 - "$cfg" <<'PY'
import os, sys
cfg = sys.argv[1]
keys = {
 "export/android/android_sdk_path": os.environ["SDK"],
 "export/android/java_sdk_path":    os.environ["JAVA_HOME_PATH"],
 "export/android/debug_keystore":   os.environ["KEYSTORE"],
 "export/android/debug_keystore_user": "androiddebugkey",
 "export/android/debug_keystore_pass": "android",
}
lines = open(cfg).read().splitlines()
lines = [l for l in lines if not any(l.startswith(k + " ") for k in keys)]
for k, v in keys.items():
    lines.append(f'{k} = "{v}"')
open(cfg, "w").write("\n".join(lines) + "\n")
print("  wired", len(keys), "keys into", os.path.basename(cfg))
PY
  ok "Godot wired to Android SDK/JDK/keystore"; SUMMARY+=("Godot editor settings: wired")
}

# ==========================================================================
# 8. Shell environment (JAVA_HOME / ANDROID_HOME on PATH)
# ==========================================================================
wire_shell() {
  info "shell environment (~/.zshrc)"
  local zrc="$HOME/.zshrc"; touch "$zrc"
  if grep -q "# >>> godot mobile dev env >>>" "$zrc"; then ok "shell env already present"; else
    cat >> "$zrc" <<EOF

# >>> godot mobile dev env >>>
export JAVA_HOME="$JAVA_HOME_PATH"
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="\$ANDROID_HOME"
export PATH="\$JAVA_HOME/bin:\$ANDROID_HOME/platform-tools:\$ANDROID_HOME/emulator:\$ANDROID_HOME/cmdline-tools/latest/bin:\$PATH"
# <<< godot mobile dev env <<<
EOF
    ok "added env block to ~/.zshrc (open a new terminal to load)"
  fi
  SUMMARY+=("Shell env: configured")
}

# ==========================================================================
# 9. iOS / Xcode check (cannot auto-install — App Store login required)
# ==========================================================================
check_ios() {
  info "iOS toolchain (Xcode)"
  if xcode-select -p 2>/dev/null | grep -q "Xcode.app" && command -v xcodebuild >/dev/null 2>&1; then
    ok "Full Xcode present ($(xcodebuild -version 2>/dev/null | head -1))"
    SUMMARY+=("Xcode: installed")
    if xcrun simctl list runtimes 2>/dev/null | grep -qi ios; then
      ok "iOS Simulator runtime available"
    else
      warn "No iOS Simulator runtime — open Xcode ▸ Settings ▸ Components to add one"
    fi
  else
    warn "Full Xcode NOT installed (only Command Line Tools)."
    echo "     iOS builds & Simulator require full Xcode:"
    echo "       1) Install 'Xcode' from the Mac App Store (needs your Apple ID)"
    echo "       2) sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    echo "       3) sudo xcodebuild -runFirstLaunch && xcodebuild -downloadPlatform iOS"
    SUMMARY+=("Xcode: MISSING — install from App Store")
  fi
}

# ==========================================================================
main() {
  echo "${c_b}=== Godot mobile toolchain bootstrap (Apple Silicon) ===${c_0}"
  install_godot
  install_jdk
  install_templates
  install_android
  install_keystore
  install_avd
  wire_godot
  wire_shell
  check_ios
  echo
  echo "${c_b}=== SUMMARY ===${c_0}"
  printf '  • %s\n' "${SUMMARY[@]}"
  echo
  ok "Bootstrap complete. Android is fully automated; finish iOS via the Xcode steps above if needed."
  echo "   Launch emulator:  \$ANDROID_HOME/emulator/emulator -avd $AVD_NAME"
}
main "$@"

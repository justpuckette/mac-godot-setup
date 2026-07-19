#!/usr/bin/env bash
#
# check-dependencies.sh
# --------------------------------------------------------------------------
# Read-only health check for the Godot iOS/Android toolchain on Apple Silicon.
# Installs NOTHING — it only inspects and reports. Run it any time to confirm
# a machine is fully set up, or to diagnose what's missing after a fresh install.
#
#   ./check-dependencies.sh          # full report
#   ./check-dependencies.sh --quiet  # only problems + summary
#
# Exit codes:  0 = all required checks passed   1 = one or more FAILED
# --------------------------------------------------------------------------
set -uo pipefail   # NOTE: no -e; we want every check to run even if one fails

# ======== PINNED VERSIONS (keep in sync with godot-mobile-bootstrap.sh) ====
GODOT_VERSION="4.7.1-stable"
GODOT_MAJOR_MINOR="4.7"
ANDROID_BUILD_TOOLS="35.0.0"
ANDROID_PLATFORM="android-35"
ANDROID_NDK="23.2.8568313"
ANDROID_SYSIMG_PATH="system-images/android-35/google_apis/arm64-v8a"
JDK_FEATURE="17"
AVD_NAME="Pixel_7_API35"
# ==========================================================================

GODOT_TEMPLATE_DIR="$HOME/Library/Application Support/Godot/export_templates/${GODOT_VERSION%-*}.stable"
GODOT_CFG="$HOME/Library/Application Support/Godot/editor_settings-${GODOT_MAJOR_MINOR}.tres"
JAVA_HOME_PATH="$HOME/Library/Java/JavaVirtualMachines/temurin-${JDK_FEATURE}.jdk/Contents/Home"
SDK="$HOME/Library/Android/sdk"
KEYSTORE="$HOME/.android/debug.keystore"

QUIET=0
[ "${1:-}" = "--quiet" ] && QUIET=1

c_g=$'\033[32m'; c_y=$'\033[33m'; c_r=$'\033[31m'; c_b=$'\033[36m'; c_d=$'\033[2m'; c_0=$'\033[0m'
P=0; W=0; F=0
FIXES=()

pass() { P=$((P+1)); [ $QUIET -eq 1 ] || echo "  ${c_g}✅${c_0} $1${2:+  ${c_d}$2${c_0}}"; }
warn() { W=$((W+1)); echo "  ${c_y}⚠️ ${c_0} $1"; [ -n "${2:-}" ] && FIXES+=("$2"); }
fail() { F=$((F+1)); echo "  ${c_r}❌${c_0} $1"; [ -n "${2:-}" ] && FIXES+=("$2"); }
sec()  { [ $QUIET -eq 1 ] || echo; [ $QUIET -eq 1 ] || echo "${c_b}▸ $1${c_0}"; }

# ==========================================================================
sec "System"
# ==========================================================================
if [ "$(uname -m)" = "arm64" ]; then
  pass "Apple Silicon (arm64)" "macOS $(sw_vers -productVersion)"
else
  fail "Not Apple Silicon — detected $(uname -m); this toolchain targets arm64"
fi

# ==========================================================================
sec "Godot"
# ==========================================================================
GODOT_BIN=""
for app in "/Applications/Godot.app" "$HOME/Applications/Godot.app"; do
  [ -d "$app" ] || continue
  b="$app/Contents/MacOS/Godot"
  [ -x "$b" ] || b="$(find "$app/Contents/MacOS" -maxdepth 1 -type f -perm +111 2>/dev/null | head -1)"
  [ -x "$b" ] && { GODOT_BIN="$b"; break; }
done
if [ -n "$GODOT_BIN" ]; then
  v="$("$GODOT_BIN" --version 2>/dev/null | head -1)"
  if echo "$v" | grep -q "${GODOT_VERSION%-*}.stable"; then
    pass "Godot editor" "$v"
  else
    warn "Godot present but version mismatch (found $v, expected ${GODOT_VERSION})" \
         "Re-run ./godot-mobile-bootstrap.sh to install Godot ${GODOT_VERSION}"
  fi
else
  fail "Godot editor not found" "Run ./godot-mobile-bootstrap.sh"
fi

# Export templates
if [ -f "$GODOT_TEMPLATE_DIR/version.txt" ]; then
  tv="$(cat "$GODOT_TEMPLATE_DIR/version.txt" 2>/dev/null)"
  n=$(ls "$GODOT_TEMPLATE_DIR" 2>/dev/null | wc -l | tr -d ' ')
  pass "Export templates" "$tv ($n files)"
  [ -f "$GODOT_TEMPLATE_DIR/android_debug.apk" ] \
    && pass "  └ Android templates" "android_debug.apk / android_release.apk" \
    || fail "  └ Android export template missing (android_debug.apk)"
  [ -f "$GODOT_TEMPLATE_DIR/ios.zip" ] \
    && pass "  └ iOS template" "ios.zip" \
    || fail "  └ iOS export template missing (ios.zip)"
else
  fail "Export templates NOT installed ($GODOT_TEMPLATE_DIR)" \
       "Download Godot_v${GODOT_VERSION}_export_templates.tpz, then Godot ▸ Editor ▸ Manage Export Templates ▸ Install from File"
fi

# Godot ↔ Android wiring
if [ -f "$GODOT_CFG" ]; then
  miss=0
  for k in android_sdk_path java_sdk_path debug_keystore; do
    grep -q "export/android/$k" "$GODOT_CFG" || miss=1
  done
  if [ $miss -eq 0 ]; then
    sdkp="$(grep 'export/android/android_sdk_path' "$GODOT_CFG" | sed 's/.*= *"\(.*\)"/\1/')"
    if [ -d "$sdkp" ]; then pass "Godot wired to Android SDK/JDK/keystore"
    else fail "Godot android_sdk_path points to missing dir: $sdkp" "Re-run ./godot-mobile-bootstrap.sh"; fi
  else
    fail "Godot editor settings missing Android paths" "Re-run ./godot-mobile-bootstrap.sh"
  fi
else
  warn "Godot editor settings not generated yet ($GODOT_CFG)" "Open Godot once, then re-run this check"
fi

# ==========================================================================
sec "Java"
# ==========================================================================
if [ -x "$JAVA_HOME_PATH/bin/java" ]; then
  jv="$("$JAVA_HOME_PATH/bin/java" -version 2>&1 | head -1)"
  if echo "$jv" | grep -q "\"${JDK_FEATURE}\."; then
    pass "JDK ${JDK_FEATURE} (Temurin)" "$jv"
  else
    warn "JDK found but not version ${JDK_FEATURE}: $jv" "Godot 4 Android builds require JDK ${JDK_FEATURE}"
  fi
else
  fail "JDK ${JDK_FEATURE} not found at $JAVA_HOME_PATH" "Run ./godot-mobile-bootstrap.sh"
fi

# ==========================================================================
sec "Android SDK"
# ==========================================================================
if [ -d "$SDK" ]; then
  pass "SDK root" "$SDK"
  check_pkg() { # $1=relative path  $2=label  $3=extra
    if [ -e "$SDK/$1" ]; then pass "$2" "${3:-}"; else
      fail "$2 missing ($1)" "sdkmanager --sdk_root=\"$SDK\" \"${4:-$1}\""; fi
  }
  check_pkg "platform-tools/adb" "platform-tools (adb)" "$("$SDK/platform-tools/adb" --version 2>/dev/null | head -1)" "platform-tools"
  check_pkg "build-tools/$ANDROID_BUILD_TOOLS" "build-tools $ANDROID_BUILD_TOOLS" "" "build-tools;$ANDROID_BUILD_TOOLS"
  check_pkg "platforms/$ANDROID_PLATFORM" "platform $ANDROID_PLATFORM" "" "platforms;$ANDROID_PLATFORM"
  check_pkg "ndk/$ANDROID_NDK" "NDK $ANDROID_NDK" "" "ndk;$ANDROID_NDK"
  check_pkg "emulator/emulator" "emulator" "$("$SDK/emulator/emulator" -version 2>/dev/null | head -1 | cut -c1-40)" "emulator"
  check_pkg "$ANDROID_SYSIMG_PATH" "system image (arm64, API 35)" "" "system-images;android-35;google_apis;arm64-v8a"
else
  fail "Android SDK not found at $SDK" "Run ./godot-mobile-bootstrap.sh"
fi

# AVD
if [ -d "$HOME/.android/avd/${AVD_NAME}.avd" ] || [ -f "$HOME/.android/avd/${AVD_NAME}.ini" ]; then
  pass "Emulator device (AVD)" "$AVD_NAME"
else
  fail "AVD '$AVD_NAME' not found" \
       "avdmanager create avd -n $AVD_NAME -k 'system-images;android-35;google_apis;arm64-v8a' -d pixel_7"
fi

# Keystore
if [ -f "$KEYSTORE" ]; then
  if [ -x "$JAVA_HOME_PATH/bin/keytool" ] && \
     "$JAVA_HOME_PATH/bin/keytool" -list -keystore "$KEYSTORE" -storepass android 2>/dev/null | grep -q androiddebugkey; then
    pass "Debug keystore" "androiddebugkey"
  else
    warn "Debug keystore exists but 'androiddebugkey' alias not verified"
  fi
else
  fail "Debug keystore missing ($KEYSTORE)" "Run ./godot-mobile-bootstrap.sh"
fi

# ==========================================================================
sec "iOS / Xcode"
# ==========================================================================
xp="$(xcode-select -p 2>/dev/null)"
if echo "$xp" | grep -q "Xcode.app"; then
  pass "Full Xcode" "$(xcodebuild -version 2>/dev/null | head -1)"
  # iOS Simulator runtime
  if xcrun simctl list runtimes 2>/dev/null | grep -qi "iOS"; then
    rt="$(xcrun simctl list runtimes 2>/dev/null | grep -i "iOS" | head -1 | sed 's/ *(.*//')"
    pass "iOS Simulator runtime" "$rt"
    n=$(xcrun simctl list devices available 2>/dev/null | grep -ci iphone)
    [ "$n" -gt 0 ] && pass "  └ iPhone simulators available" "$n device(s)" \
                   || warn "No iPhone simulator devices — add one in Xcode ▸ Window ▸ Devices and Simulators"
  else
    fail "iOS Simulator runtime NOT installed (~7 GB)" \
         "MANUAL: Xcode ▸ Settings ▸ Components ▸ iOS ▸ Get   (or: xcodebuild -downloadPlatform iOS)"
  fi
else
  if [ -n "$xp" ]; then
    fail "Only Command Line Tools present ($xp) — full Xcode required for iOS" \
         "MANUAL: install Xcode from the Mac App Store, then: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  else
    fail "No Xcode toolchain detected" "MANUAL: install Xcode from the Mac App Store"
  fi
fi

# ==========================================================================
sec "Shell environment"
# ==========================================================================
ZRC_OK=0
if grep -q "godot mobile dev env" "$HOME/.zshrc" 2>/dev/null; then
  ZRC_OK=1
  pass "~/.zshrc env block" "JAVA_HOME, ANDROID_HOME, PATH"
else
  warn "No env block in ~/.zshrc" "Re-run ./godot-mobile-bootstrap.sh (Godot itself works regardless — it uses editor settings)"
fi
if [ -n "${ANDROID_HOME:-}" ]; then
  pass "ANDROID_HOME exported in this shell" "$ANDROID_HOME"
elif [ $ZRC_OK -eq 1 ]; then
  # Expected in non-interactive shells (they don't source ~/.zshrc) — not a problem.
  pass "ANDROID_HOME" "set via ~/.zshrc (loads in interactive shells)"
else
  warn "ANDROID_HOME not set and no ~/.zshrc block" "Re-run ./godot-mobile-bootstrap.sh, then open a new terminal"
fi

# ==========================================================================
# Summary
# ==========================================================================
echo
echo "${c_b}────────────────────────────────────────────${c_0}"
echo "  ${c_g}passed: $P${c_0}   ${c_y}warnings: $W${c_0}   ${c_r}failed: $F${c_0}"
if [ ${#FIXES[@]} -gt 0 ]; then
  echo
  echo "${c_b}Suggested actions:${c_0}"
  printf '  • %s\n' "${FIXES[@]}"
fi
echo
if [ $F -eq 0 ]; then
  echo "${c_g}✅ All required dependencies present.${c_0}"
  exit 0
else
  echo "${c_r}❌ $F required check(s) failed — see actions above.${c_0}"
  exit 1
fi

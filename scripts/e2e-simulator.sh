#!/bin/bash
# End-to-end keyboard test driver (runs on the macOS CI runner; see docs/E2E.md).
#   1. build app + keyboard extension + UI tests for the simulator
#   2. erase/boot a simulator, install the app, ENABLE the OpenBoard keyboard (AppleKeyboards), reboot
#   3. run the XCUITests that type on the real keyboard
# Usage: scripts/e2e-simulator.sh <simulator-udid>   (output in ./e2e-out)
set -uo pipefail

UDID="${1:?usage: e2e-simulator.sh <simulator-udid>}"
OUT="$PWD/e2e-out"
DD="$PWD/build-e2e"
KB_ID="com.example.openboard.keyboard"
APP_ID="com.example.openboard"
mkdir -p "$OUT"
log() { echo "[e2e $(date +%H:%M:%S)] $*"; }

# ---------------------------------------------------------------- 1. build
log "building for testing"
set -o pipefail
xcodebuild build-for-testing -project OpenBoard.xcodeproj -scheme OpenBoardUI \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DD" \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$OUT/build.log" | tail -n 5
if [ "${PIPESTATUS[0]}" -ne 0 ]; then log "BUILD FAILED"; grep -E "error:" "$OUT/build.log" | sort -u | head -30; exit 1; fi
APP="$DD/Build/Products/Debug-iphonesimulator/OpenBoard.app"
[ -d "$APP/PlugIns/OpenBoardKeyboard.appex" ] || { log "keyboard extension is not embedded in $APP"; ls "$APP" "$APP/PlugIns"; exit 1; }

# Host-side Simulator settings: never route the Mac's hardware keyboard into the simulator.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool NO || true

# ---------------------------------------------------------------- 2. simulator preparation
sim_prefs() { echo "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Preferences/.GlobalPreferences.plist"; }

# Writes the global preferences that enable the keyboard while the device is SHUT DOWN (so cfprefsd cannot
# clobber them), then boots. $1 = AppleKeyboards entry for OpenBoard.
prepare_simulator() {
  local entry="$1"
  log "preparing simulator with AppleKeyboards entry: $entry"
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  xcrun simctl erase "$UDID"
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl install "$UDID" "$APP"
  # Give pluginkit a moment to register the extension, then shut down to edit preferences safely.
  sleep 3
  xcrun simctl shutdown "$UDID"
  local plist; plist="$(sim_prefs)"
  mkdir -p "$(dirname "$plist")"
  [ -f "$plist" ] || plutil -create xml1 "$plist"
  local pb=(/usr/libexec/PlistBuddy "$plist")
  "${pb[@]}" -c "Delete :AppleKeyboards" >/dev/null 2>&1 || true
  "${pb[@]}" -c "Add :AppleKeyboards array" \
             -c "Add :AppleKeyboards:0 string $entry" \
             -c "Add :AppleKeyboards:1 string en_US@sw=QWERTY;hw=Automatic" \
             -c "Add :AppleKeyboards:2 string emoji@sw=Emoji" "$plist"
  for kv in "AppleKeyboardsExpanded:integer:1" \
            "DidShowContinuousPathIntroduction:integer:1" \
            "KeyboardDidShowGestureKeyboardIntroduction:integer:1" \
            "DidShowGestureKeyboardIntroduction:integer:1" \
            "KeyboardAutocorrection:bool:true" \
            "KeyboardPrediction:bool:true" \
            "KeyboardShowPredictionBar:bool:true" \
            "KeyboardAllowPaddle:bool:false"; do
    IFS=: read -r k t v <<<"$kv"
    "${pb[@]}" -c "Delete :$k" >/dev/null 2>&1 || true
    "${pb[@]}" -c "Add :$k $t $v" "$plist" >/dev/null 2>&1 || true
  done
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  {
    echo "== AppleKeyboards as seen by the booted simulator"
    xcrun simctl spawn "$UDID" defaults read -g AppleKeyboards 2>&1
    echo "== keyboard extensions registered (pluginkit)"
    xcrun simctl spawn "$UDID" pluginkit -mAv 2>&1 | grep -i -E "openboard|keyboard" | head -20
  } | tee -a "$OUT/enable-diagnostics.txt"
}

prepare_simulator_plain() {
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  xcrun simctl erase "$UDID"
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl install "$UDID" "$APP"
  sleep 5 # let pluginkit register the extension
  xcrun simctl spawn "$UDID" pluginkit -mAv 2>&1 | grep -i openboard | tee -a "$OUT/enable-diagnostics.txt"
}

run_tests() { # $1 = result bundle name, rest = extra xcodebuild args
  local name="$1"; shift
  rm -rf "$OUT/$name.xcresult"
  xcodebuild test-without-building -project OpenBoard.xcodeproj -scheme OpenBoardUI \
    -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DD" \
    -resultBundlePath "$OUT/$name.xcresult" -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO "$@" 2>&1 | tee "$OUT/$name.log" | grep -E "Test Case|error:|Executed|TEST (SUCCEEDED|FAILED)|XCTAssert" | tail -n 60
  return "${PIPESTATUS[0]}"
}

PROBE="OpenBoardUITests/KeyboardEndToEndTests/testKeyboardIsOpenBoardAndAllKeysAreOnScreen"
ENABLED_WITH=""

# Where does the simulator keep the keyboard list? (printed so the plist route can be built from evidence)
dump_keyboard_prefs() {
  local prefs="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Preferences"
  {
    echo "== $1: preference files mentioning AppleKeyboards"
    grep -rl "AppleKeyboards" "$prefs" 2>/dev/null | while read -r f; do echo "-- $f"; plutil -p "$f" 2>/dev/null | grep -A8 "AppleKeyboards"; done
    echo "== defaults read -g AppleKeyboards"
    xcrun simctl spawn "$UDID" defaults read -g AppleKeyboards 2>&1 | head -12
  } | tee -a "$OUT/enable-diagnostics.txt"
}

if [ -n "${E2E_PLIST_ENTRY:-}" ]; then
  # Experimental route (kept for diagnosis): write AppleKeyboards while shut down.
  prepare_simulator "$E2E_PLIST_ENTRY"
else
  prepare_simulator_plain
fi
dump_keyboard_prefs "before enabling"

# The real user flow: add the keyboard through the Settings app.
run_tests "enable-via-settings" -only-testing:"OpenBoardUITests/EnableKeyboardViaSettingsTests" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 150 -maximum-test-execution-time-allowance 200
dump_keyboard_prefs "after Settings flow"
if run_tests "probe" -only-testing:"$PROBE" \
     -test-timeouts-enabled YES -default-test-execution-time-allowance 150 -maximum-test-execution-time-allowance 200; then
  ENABLED_WITH="Settings app UI flow (General > Keyboard > Keyboards > Add New Keyboard > OpenBoard)"
fi

if [ -z "$ENABLED_WITH" ]; then
  log "COULD NOT ENABLE/SHOW THE OPENBOARD KEYBOARD IN THE SIMULATOR. See $OUT/enable-diagnostics.txt and the xcresult bundles."
  xcrun simctl io "$UDID" screenshot "$OUT/sim-final.png" 2>/dev/null || true
  exit 2
fi
echo "$ENABLED_WITH" > "$OUT/enabled-with.txt"
log "keyboard enabled via: $ENABLED_WITH"

# ---------------------------------------------------------------- 3. full suite
run_tests "e2e" -only-testing:OpenBoardUITests/KeyboardEndToEndTests \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 150
STATUS=$?
xcrun simctl io "$UDID" screenshot "$OUT/sim-final.png" 2>/dev/null || true
# Crash reports of the extension/app (a keyboard that crashes shows up here).
mkdir -p "$OUT/crashes"; cp "$HOME"/Library/Logs/DiagnosticReports/*OpenBoard* "$OUT/crashes/" 2>/dev/null || true
exit $STATUS

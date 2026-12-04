#!/bin/bash
# Runs UITests/AppScreensUITests (settings app screens, light/dark/large text; no keyboard needed) and exports the
# attached screenshots to app-out/screenshots/<attachment name>.png.  Usage: scripts/app-screens.sh <simulator-udid>
set -uo pipefail
UDID="${1:?usage: app-screens.sh <simulator-udid>}"
OUT="$PWD/app-out"
rm -rf "$OUT"; mkdir -p "$OUT/screenshots"
xcrun simctl shutdown all >/dev/null 2>&1 || true
xcrun simctl erase "$UDID"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null

xcodebuild test -project OpenBoard.xcodeproj -scheme OpenBoardUI \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$PWD/build-app" \
  -only-testing:OpenBoardUITests/AppScreensUITests -parallel-testing-enabled NO \
  -retry-tests-on-failure -test-iterations 2 \
  -resultBundlePath "$OUT/app-screens.xcresult" CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$OUT/test.log" \
  | grep -E "Test Case|error:|Executed|TEST (SUCCEEDED|FAILED)|XCTAssert" | tail -n 80
STATUS=${PIPESTATUS[0]}

raw="$OUT/raw"
xcrun xcresulttool export attachments --path "$OUT/app-screens.xcresult" --output-path "$raw" >/dev/null 2>&1 || echo "attachment export failed"
python3 -I - "$raw" "$OUT/screenshots" <<'PY'
import json, os, re, shutil, sys
raw, dest = sys.argv[1:3]
try:
    manifest = json.load(open(os.path.join(raw, "manifest.json")))
except Exception as e:
    print("no manifest:", e); sys.exit(0)
n = 0
for test in manifest:
    for att in test.get("attachments", []):
        src = os.path.join(raw, att["exportedFileName"])
        name = att.get("suggestedHumanReadableName", att["exportedFileName"])
        name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(?=\.)", "", name)          # drop "_0_<uuid>"
        name = re.sub(r"[^A-Za-z0-9._-]+", "_", name)
        if not name.lower().endswith((".png", ".jpg", ".jpeg", ".txt")):
            name += os.path.splitext(att["exportedFileName"])[1]
        shutil.copy(src, os.path.join(dest, name)); n += 1
print("exported", n, "attachments")
PY
rm -rf "$raw"
ls "$OUT/screenshots" | head -150
exit $STATUS

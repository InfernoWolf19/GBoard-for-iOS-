#!/bin/bash
# Exports the screenshots attached by the UI tests from e2e-out/*.xcresult into e2e-out/screenshots/<bundle>/ with readable names.
# Usage: scripts/e2e-export-shots.sh   (run from repo root; tolerant: never fails the job)
OUT="$PWD/e2e-out"
for b in "$OUT"/*.xcresult; do
  [ -d "$b" ] || continue
  n=$(basename "$b" .xcresult)
  raw="$OUT/raw-$n"
  rm -rf "$raw"
  xcrun xcresulttool export attachments --path "$b" --output-path "$raw" >/dev/null 2>&1 || { echo "export failed for $n"; continue; }
  dest="$OUT/screenshots/$n"; mkdir -p "$dest"
  python3 -I - "$raw" "$dest" <<'PY'
import json, os, shutil, sys, re
raw, dest = sys.argv[1:3]
try:
    manifest = json.load(open(os.path.join(raw, "manifest.json")))
except Exception as e:
    print("no manifest:", e); sys.exit(0)
for test in manifest:
    tname = re.sub(r"[^A-Za-z0-9]+", "_", test.get("testIdentifier", "test")).strip("_")
    for att in test.get("attachments", []):
        src = os.path.join(raw, att["exportedFileName"])
        human = re.sub(r"[^A-Za-z0-9._-]+", "_", att.get("suggestedHumanReadableName", att["exportedFileName"]))
        ext = os.path.splitext(att["exportedFileName"])[1]
        # suggestedHumanReadableName already carries a uuid suffix; keep test prefix for context
        shutil.copy(src, os.path.join(dest, f"{tname[-60:]}__{human}{'' if human.endswith(ext) else ext}"))
PY
  rm -rf "$raw"
done
ls -R "$OUT/screenshots" 2>/dev/null | head -80
exit 0

#!/bin/bash
# Usage: scripts/ci-wait.sh [max-lines]
# Waits for the GitHub Actions run of the CURRENT HEAD commit, then prints the result and any compiler/test errors.
# There is no Swift toolchain in this Linux sandbox: CI (macOS runner, Xcode 26.6) is the only way to compile and test.
R=InfernoWolf19/GBoard-for-iOS-
SHA=$(git rev-parse HEAD)
for i in $(seq 1 80); do
  out=$(gh api "repos/$R/actions/runs?head_sha=$SHA" --jq '.workflow_runs[0] | "\(.status) \(.conclusion) \(.id)"' 2>/dev/null)
  case "$out" in completed*) break;; esac
  sleep 15
done
echo "run: $out  (sha $SHA)"
ID=$(echo "$out" | awk '{print $3}')
J=$(gh api repos/$R/actions/runs/$ID/jobs --jq '.jobs[0].id')
gh api repos/$R/actions/runs/$ID/jobs --jq '.jobs[0].steps[] | select(.conclusion=="failure") | "FAILED STEP: \(.name)"'
gh api repos/$R/actions/jobs/$J/logs | sed 's/^[0-9T:.Z-]* //' | grep -E "error:|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)|BUILD (SUCCEEDED|FAILED)|failed -|XCTAssert" | sort -u | head -${1:-40}
echo "download screenshots: gh run download $ID -R $R -n screenshots -D /tmp/shots-\$\$"

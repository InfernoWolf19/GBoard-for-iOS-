#!/bin/bash
# Usage: scripts/ci-wait.sh [max-lines]
#        CI_JOB=build scripts/ci-wait.sh     # return as soon as that one job finishes (jobs: build = unit tests, e2e = keyboard-in-simulator)
# Waits for the GitHub Actions run of the CURRENT HEAD commit, prints every job's result, and the compiler/test errors of failed jobs.
# There is no Swift toolchain in this Linux sandbox: CI (macOS runner, Xcode 26.6) is the only way to compile and test.
R=InfernoWolf19/GBoard-for-iOS-
SHA=$(git rev-parse HEAD)
WANT="${CI_JOB:-}"
ID=""
for i in $(seq 1 120); do
  out=$(gh api "repos/$R/actions/runs?head_sha=$SHA" --jq '.workflow_runs[0] | "\(.status) \(.conclusion) \(.id)"' 2>/dev/null)
  ID=$(echo "$out" | awk '{print $3}')
  if [ -n "$ID" ] && [ "$ID" != "null" ]; then
    if [ -n "$WANT" ]; then
      js=$(gh api "repos/$R/actions/runs/$ID/jobs" --jq ".jobs[] | select(.name==\"$WANT\") | .status" 2>/dev/null)
      [ "$js" = "completed" ] && break
    else
      case "$out" in completed*) break;; esac
    fi
  fi
  sleep 15
done
echo "run: $out  (sha $SHA)   https://github.com/$R/actions/runs/$ID"
gh api "repos/$R/actions/runs/$ID/jobs" --jq '.jobs[] | "JOB \(.name): \(.status) \(.conclusion // "-")  (job id \(.id))"'
gh api "repos/$R/actions/runs/$ID/jobs" --jq '.jobs[] | select(.conclusion=="failure") | .name as $n | .steps[] | select(.conclusion=="failure") | "FAILED STEP [\($n)]: \(.name)"'
for J in $(gh api "repos/$R/actions/runs/$ID/jobs" --jq ".jobs[] | select(.conclusion==\"failure\" and (\"$WANT\"==\"\" or .name==\"$WANT\")) | .id"); do
  echo "--- errors from job $J"
  gh api repos/$R/actions/jobs/$J/logs | sed 's/^[0-9T:.Z-]* //' | grep -E "error:|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)|BUILD (SUCCEEDED|FAILED)|failed -|XCTAssert|\[e2e |Test Case .*(failed|passed)" | sort -u | head -${1:-60}
done
echo "download: gh run download $ID -R $R -n screenshots -D /tmp/shots-\$\$   (unit renders)"
echo "          gh run download $ID -R $R -n e2e-screenshots -D /tmp/e2e-\$\$ ; -n e2e-xcresult ; -n e2e-logs"

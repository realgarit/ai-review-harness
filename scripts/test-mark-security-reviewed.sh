#!/usr/bin/env bash
# scripts/test-mark-security-reviewed.sh
set -euo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/hooks/mark-security-reviewed.sh"
SESSION="test-session-$$"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/.claude/reviewed"
MARKER="$fixture/.claude/reviewed/$SESSION"
rm -f "$MARKER"

pass=0
fail=0

# 1. Non-security subagent -> no marker
echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"subagent_type\": \"general-purpose\"}}" | env HOME="$fixture" bash "$HOOK"
if [ ! -f "$MARKER" ]; then
  echo "PASS: general-purpose subagent doesn't mark reviewed"; pass=$((pass+1))
else
  echo "FAIL: general-purpose subagent incorrectly marked reviewed"; fail=$((fail+1))
fi

# 2. security-reviewer subagent -> marker created with current HEAD when in git repo
echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"subagent_type\": \"security-reviewer\"}}" | env HOME="$fixture" bash "$HOOK"
if [ -f "$MARKER" ]; then
  echo "PASS: security-reviewer subagent marks reviewed"; pass=$((pass+1))
else
  echo "FAIL: security-reviewer subagent did not mark reviewed"; fail=$((fail+1))
fi

expected_head=$(git rev-parse HEAD)
if grep -Fqx "head=$expected_head" "$MARKER"; then
  echo "PASS: marker records current git HEAD"; pass=$((pass+1))
else
  echo "FAIL: marker missing expected head=$expected_head (got: $(cat "$MARKER"))"; fail=$((fail+1))
fi
rm -f "$MARKER"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

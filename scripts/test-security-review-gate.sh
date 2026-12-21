#!/usr/bin/env bash
# scripts/test-security-review-gate.sh
# Sanity-checks hooks/security-review-gate.sh in isolation (no Claude Code
# session needed). Run from the repo root.
set -euo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/hooks/security-review-gate.sh"
SESSION="test-session-$$"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/.claude/reviewed"
MARKER="$fixture/.claude/reviewed/$SESSION"
rm -f "$MARKER"

pass=0
fail=0

check() {
  local desc="$1" expect_deny="$2" output="$3"
  if [ "$expect_deny" = "true" ]; then
    if echo "$output" | grep -q '"permissionDecision": *"deny"'; then
      echo "PASS: $desc"; pass=$((pass+1))
    else
      echo "FAIL: $desc (expected deny, got: $output)"; fail=$((fail+1))
    fi
  else
    if [ -z "$output" ]; then
      echo "PASS: $desc"; pass=$((pass+1))
    else
      echo "FAIL: $desc (expected no output/allow, got: $output)"; fail=$((fail+1))
    fi
  fi
}

# 1. Non-sensitive file -> allowed (no output)
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/foo.ts\"}}" | env HOME="$fixture" bash "$HOOK")
check "non-sensitive file allowed" false "$out"

# 2. Sensitive file, no marker -> denied
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/lib/auth.ts\"}}" | env HOME="$fixture" bash "$HOOK")
check "sensitive file denied without review marker" true "$out"

# 3. Sensitive file, fresh marker -> allowed
touch "$MARKER"
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/lib/auth.ts\"}}" | env HOME="$fixture" bash "$HOOK")
check "sensitive file allowed with fresh review marker" false "$out"

# 4. Sensitive file, expired TTL marker -> denied
python3 - "$MARKER" <<'PY'
import os, sys, time
old = time.time() - 3600
os.utime(sys.argv[1], (old, old))
PY
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/lib/auth.ts\"}}" | env HOME="$fixture" SECURITY_REVIEW_TTL_SECS=1800 bash "$HOOK")
check "sensitive file denied with expired review marker" true "$out"
rm -f "$MARKER"

# 5. Sensitive file, marker tied to a different git HEAD -> denied
printf 'head=%040d\n' 0 > "$MARKER"
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/lib/auth.ts\"}}" | env HOME="$fixture" bash "$HOOK")
check "sensitive file denied when marker HEAD differs" true "$out"
rm -f "$MARKER"

# 6. Dynamic tenant route -> denied
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/app/api/[orgId]/route.ts\"}}" | env HOME="$fixture" bash "$HOOK")
check "dynamic api route denied without review marker" true "$out"

# 7. Custom SENSITIVE_PATTERN override -> respected
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"infra/terraform.tf\"}}" | env HOME="$fixture" SENSITIVE_PATTERN='\.tf$' bash "$HOOK")
check "custom SENSITIVE_PATTERN blocks matching file" true "$out"

# 8. Invalid regex in SENSITIVE_PATTERN -> fails closed (denied)
out=$(echo "{\"session_id\": \"$SESSION\", \"tool_input\": {\"file_path\": \"src/foo.ts\"}}" | env HOME="$fixture" SENSITIVE_PATTERN='[' bash "$HOOK")
check "invalid SENSITIVE_PATTERN fails closed" true "$out"

# 9. Malformed JSON -> fails closed (denied)
out=$(printf '%s' 'not-valid-json' | env HOME="$fixture" bash "$HOOK")
check "malformed JSON fails closed" true "$out"

# 10. Empty payload -> fails closed (denied)
out=$(printf '' | env HOME="$fixture" bash "$HOOK")
check "empty payload fails closed" true "$out"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/usr/bin/env bash
# scripts/test-hook-adapters.sh
# Tests shared sensitive-path helper plus Codex CLI and Google Antigravity
# PreToolUse/PostToolUse adapters.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT

pass=0
fail=0

check() {
  local desc="$1" ok="$2"
  if [[ "$ok" == "true" ]]; then
    echo "PASS: $desc"; pass=$((pass+1))
  else
    echo "FAIL: $desc"; fail=$((fail+1))
  fi
}

# --- Shared sensitive-path checker ---
bash "$ROOT/scripts/check-sensitive-path.sh" 'src\lib\auth.ts' && ok=true || ok=false
check "check-sensitive-path normalizes Windows separators" "$ok"

if bash "$ROOT/scripts/check-sensitive-path.sh" 'src/utils/date.ts'; then
  ok=false
else
  ok=true
fi
check "check-sensitive-path ignores non-sensitive path" "$ok"

printf 'docs/readme.md\nsrc/api/stripe/webhook.ts\n' | bash "$ROOT/scripts/check-sensitive-path.sh" --stdin && ok=true || ok=false
check "check-sensitive-path --stdin matches sensitive entry" "$ok"

env SENSITIVE_PATTERN='-secret' bash "$ROOT/scripts/check-sensitive-path.sh" 'src/my-secret.ts' && ok=true || ok=false
check "check-sensitive-path handles pattern starting with dash" "$ok"

# --- Shared review-marker checker ---
HEAD_MARKER="$fixture/head-marker"
printf 'head=%040d\n' 0 > "$HEAD_MARKER"
if (cd "$fixture" && bash "$ROOT/scripts/check-review-marker.sh" "$HEAD_MARKER" >/dev/null 2>&1); then
  ok=false
else
  ok=true
fi
check "check-review-marker fails closed for head marker outside git repo" "$ok"

EMPTY_MARKER="$fixture/empty-marker"
touch "$EMPTY_MARKER"
(cd "$fixture" && bash "$ROOT/scripts/check-review-marker.sh" "$EMPTY_MARKER" >/dev/null 2>&1) && ok=true || ok=false
check "check-review-marker allows fresh empty marker outside git repo" "$ok"

# --- Codex CLI adapter ---
CODEX_GATE="$ROOT/hooks/codex-security-review-gate.sh"
CODEX_MARK="$ROOT/hooks/mark-codex-security-reviewed.sh"

set +e
printf '%s' '{"session_id":"cx1","tool_input":{"file_path":"src/lib/auth.ts"}}' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>"$fixture/cx.err"
rc=$?
set -e
check "codex gate blocks sensitive file_path with exit 2" "$([[ "$rc" -eq 2 ]] && echo true || echo false)"

set +e
printf '%s' '{"session_id":"cx1","tool_input":{"patch":"*** Begin Patch\n*** Update File: prisma/schema.prisma\n@@\n*** End Patch"}}' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>"$fixture/cx.err"
rc=$?
set -e
check "codex gate blocks sensitive apply_patch target with exit 2" "$([[ "$rc" -eq 2 ]] && echo true || echo false)"

printf '%s' '{"session_id":"cx1","tool_input":{"subagent_type":"security-reviewer"}}' \
  | env HOME="$fixture" bash "$CODEX_MARK"

set +e
printf '%s' '{"session_id":"cx1","tool_input":{"file_path":"src/lib/auth.ts"}}' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>&1
rc=$?
set -e
check "codex gate allows sensitive edit after marking reviewed" "$([[ "$rc" -eq 0 ]] && echo true || echo false)"

set +e
printf '%s' '{"session_id":"cx2","tool_input":{"file_path":"README.md"}}' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>&1
rc=$?
set -e
check "codex gate allows non-sensitive file without marker" "$([[ "$rc" -eq 0 ]] && echo true || echo false)"

set +e
printf '%s' '{"session_id":"cx2","tool_input":{"file_path":"src/foo.ts"}}' \
  | env HOME="$fixture" SENSITIVE_PATTERN='[' bash "$CODEX_GATE" >/dev/null 2>"$fixture/cx.err"
rc=$?
set -e
check "codex gate fails closed with exit 2 on invalid SENSITIVE_PATTERN" "$([[ "$rc" -eq 2 ]] && echo true || echo false)"

set +e
printf '%s' 'not-valid-json' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>"$fixture/cx.err"
rc=$?
set -e
check "codex gate fails closed with exit 2 on malformed JSON" "$([[ "$rc" -eq 2 ]] && echo true || echo false)"

set +e
printf '' \
  | env HOME="$fixture" bash "$CODEX_GATE" >/dev/null 2>"$fixture/cx.err"
rc=$?
set -e
check "codex gate fails closed with exit 2 on empty payload" "$([[ "$rc" -eq 2 ]] && echo true || echo false)"

# --- Google Antigravity adapter ---
AGY_GATE="$ROOT/hooks/antigravity-security-review-gate.sh"
AGY_MARK="$ROOT/hooks/antigravity-mark-security-reviewed.sh"

set +e
out=$(printf '%s' '{"conversationId":"ag1","toolCall":{"name":"edit_file","args":{"Path":"src/lib/auth.ts"}}}' \
  | env HOME="$fixture" bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate exits 0 and denies sensitive edit_file" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"deny"' && echo true || echo false)"

set +e
out=$(printf '%s' 'not-valid-json' | env HOME="$fixture" bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate fails closed with exit 0 on malformed JSON" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"deny"' && echo true || echo false)"

set +e
out=$(printf '%s' '{"conversationId":"ag1","toolCall":{"name":"write_file","args":{"Path":"src/components/Button.tsx"}}}' \
  | env HOME="$fixture" bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate exits 0 and continues for non-sensitive write_file" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"continue"' && echo true || echo false)"

printf '%s' '{"conversationId":"ag1","toolCall":{"name":"invoke_subagent","args":{"Role":"Security-Reviewer","TypeName":"research"}}}' \
  | env HOME="$fixture" bash "$AGY_MARK" >/dev/null

set +e
out=$(printf '%s' '{"conversationId":"ag1","toolCall":{"name":"edit_file","args":{"Path":"src/lib/auth.ts"}}}' \
  | env HOME="$fixture" bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate allows sensitive edit after security-reviewer marker" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"continue"' && echo true || echo false)"

set +e
out=$(printf '%s' '{"conversationId":"ag2","toolCall":{"name":"edit_file","args":{"Path":"src/foo.ts"}}}' \
  | env HOME="$fixture" SENSITIVE_PATTERN='[' bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate fails closed with exit 0 on invalid SENSITIVE_PATTERN" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"deny"' && echo true || echo false)"

set +e
out=$(printf '%s' '{"conversationId":"ag2","toolCall":{"name":"edit_file","args":{"Path":"src/foo.ts\nbar"}}}' \
  | env HOME="$fixture" bash "$AGY_GATE")
rc=$?
set -e
check "antigravity gate fails closed with exit 0 on path containing newline" "$([[ "$rc" -eq 0 ]] && echo "$out" | grep -q '"decision": *"deny"' && echo true || echo false)"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

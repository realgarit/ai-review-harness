#!/usr/bin/env bash
# hooks/security-review-gate.sh
# Claude Code PreToolUse hook (Edit|Write|MultiEdit). Blocks edits to
# sensitive files until a security-reviewer subagent has run recently on the
# current HEAD (see mark-security-reviewed.sh). Reads hook JSON from stdin.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_SENSITIVE="$SCRIPT_DIR/../scripts/check-sensitive-path.sh"
CHECK_MARKER="$SCRIPT_DIR/../scripts/check-review-marker.sh"
if [[ ! -f "$CHECK_SENSITIVE" && -f "$SCRIPT_DIR/check-sensitive-path.sh" ]]; then
  CHECK_SENSITIVE="$SCRIPT_DIR/check-sensitive-path.sh"
fi
if [[ ! -f "$CHECK_MARKER" && -f "$SCRIPT_DIR/check-review-marker.sh" ]]; then
  CHECK_MARKER="$SCRIPT_DIR/check-review-marker.sh"
fi

emit_deny() {
  local reason="$1"
  jq -n --arg reason "$reason" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

INPUT=$(cat)
if [[ -z "${INPUT//[[:space:]]/}" ]]; then
  emit_deny "Security review gate received empty hook payload; failing closed."
fi

if ! FILE_PATH=$(printf '%s\n' "$INPUT" | jq -r 'if type != "object" then error("expected object") else (.tool_input.file_path // empty) end' 2>/dev/null); then
  emit_deny "Security review gate could not parse hook payload JSON; failing closed."
fi

if [ -z "$FILE_PATH" ]; then
  exit 0
fi

if [[ -f "$CHECK_SENSITIVE" ]]; then
  rc=0
  bash "$CHECK_SENSITIVE" "$FILE_PATH" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq 1 ]]; then
    exit 0
  elif [[ "$rc" -ne 0 ]]; then
    emit_deny "Security review gate helper check-sensitive-path.sh failed (exit $rc); failing closed."
  fi
else
  # Fallback for standalone single-file installs.
  SENSITIVE_PATTERN='(prisma/schema\.prisma$|prisma/migrations/|(^|/)(auth|session|stripe)(/|[^/]*\.(ts|tsx|js)$)|middleware\.ts$|/api/.*webhook|/webhook|/api/.*\[[^/]+\])'
  rc=0
  printf '%s\n' "${FILE_PATH//\\//}" | grep -qiE -e "$SENSITIVE_PATTERN" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq 1 ]]; then
    exit 0
  elif [[ "$rc" -ne 0 ]]; then
    emit_deny "Security review gate fallback matcher failed (exit $rc); failing closed."
  fi
fi

SESSION_ID=$(printf '%s\n' "$INPUT" | jq -r '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))' 2>/dev/null || true)
MARKER="$HOME/.claude/reviewed/$SESSION_ID"
if [[ -n "$SESSION_ID" ]]; then
  if [[ -f "$CHECK_MARKER" ]]; then
    if bash "$CHECK_MARKER" "$MARKER"; then
      exit 0
    fi
  elif [[ -f "$MARKER" && ! -L "$MARKER" ]]; then
    exit 0
  fi
fi

emit_deny "$FILE_PATH looks security-sensitive. Run the security-reviewer subagent on this change first, then retry the edit."

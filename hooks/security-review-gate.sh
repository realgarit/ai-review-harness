#!/usr/bin/env bash
# hooks/security-review-gate.sh
# Claude Code PreToolUse hook (Edit|Write|MultiEdit). Blocks edits to
# sensitive files until a security-reviewer subagent has run recently on the
# current HEAD (see mark-security-reviewed.sh). Reads hook JSON from stdin.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_SENSITIVE="$SCRIPT_DIR/../scripts/check-sensitive-path.sh"
CHECK_MARKER="$SCRIPT_DIR/../scripts/check-review-marker.sh"
if [[ ! -x "$CHECK_SENSITIVE" && -f "$SCRIPT_DIR/check-sensitive-path.sh" ]]; then
  CHECK_SENSITIVE="$SCRIPT_DIR/check-sensitive-path.sh"
fi
if [[ ! -x "$CHECK_MARKER" && -f "$SCRIPT_DIR/check-review-marker.sh" ]]; then
  CHECK_MARKER="$SCRIPT_DIR/check-review-marker.sh"
fi

INPUT=$(cat)
FILE_PATH=$(printf '%s\n' "$INPUT" | jq -r '.tool_input.file_path // empty')

if [ -z "$FILE_PATH" ]; then
  exit 0
fi

if [[ -f "$CHECK_SENSITIVE" ]]; then
  if ! bash "$CHECK_SENSITIVE" "$FILE_PATH"; then
    exit 0
  fi
else
  # Fallback for standalone single-file installs.
  SENSITIVE_PATTERN='(prisma/schema\.prisma$|prisma/migrations/|(^|/)(auth|session|stripe)(/|[^/]*\.(ts|tsx|js)$)|middleware\.ts$|/api/.*webhook|/webhook|/api/.*\[[^/]+\])'
  if ! printf '%s\n' "${FILE_PATH//\\//}" | grep -qiE "$SENSITIVE_PATTERN"; then
    exit 0
  fi
fi

SESSION_ID=$(printf '%s\n' "$INPUT" | jq -r '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))')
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

REASON="$FILE_PATH looks security-sensitive. Run the security-reviewer subagent on this change first, then retry the edit."
jq -n --arg reason "$REASON" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'

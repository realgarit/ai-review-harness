#!/usr/bin/env bash
# hooks/mark-security-reviewed.sh
# Claude Code PostToolUse hook (Task|Agent). Marks this session as having run
# a security-reviewer subagent, temporarily unblocking security-review-gate.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRITE_MARKER="$SCRIPT_DIR/../scripts/write-review-marker.sh"
if [[ ! -f "$WRITE_MARKER" && -f "$SCRIPT_DIR/write-review-marker.sh" ]]; then
  WRITE_MARKER="$SCRIPT_DIR/write-review-marker.sh"
fi

INPUT=$(cat)
SUBAGENT_TYPE=$(printf '%s\n' "$INPUT" | jq -r '.tool_input.subagent_type // empty')

if [ "$SUBAGENT_TYPE" = "security-reviewer" ]; then
  SESSION_ID=$(printf '%s\n' "$INPUT" | jq -er '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))')
  MARKER="$HOME/.claude/reviewed/$SESSION_ID"
  if [[ -f "$WRITE_MARKER" ]]; then
    bash "$WRITE_MARKER" "$MARKER"
  else
    umask 077
    mkdir -p "$HOME/.claude/reviewed"
    touch "$MARKER"
  fi
fi

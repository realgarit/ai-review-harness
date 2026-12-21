#!/usr/bin/env bash
# hooks/mark-security-reviewed.sh
# PostToolUse hook (Task|Agent). Marks this session as having run a
# security-reviewer subagent, unblocking security-review-gate.sh.
set -euo pipefail

INPUT=$(cat)
SUBAGENT_TYPE=$(printf '%s\n' "$INPUT" | jq -r '.tool_input.subagent_type // empty')

if [ "$SUBAGENT_TYPE" = "security-reviewer" ]; then
  SESSION_ID=$(printf '%s\n' "$INPUT" | jq -er '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))')
  umask 077
  mkdir -p "$HOME/.claude/reviewed"
  touch "$HOME/.claude/reviewed/$SESSION_ID"
fi

#!/usr/bin/env bash
# hooks/mark-codex-security-reviewed.sh
# Marks a Codex CLI session as having completed a security review.
# Works as a PostToolUse hook (reads JSON on stdin) or manually with <session_id>.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRITE_MARKER="$SCRIPT_DIR/../scripts/write-review-marker.sh"
if [[ ! -f "$WRITE_MARKER" && -f "$SCRIPT_DIR/write-review-marker.sh" ]]; then
  WRITE_MARKER="$SCRIPT_DIR/write-review-marker.sh"
fi

if [[ $# -eq 1 && "$1" =~ ^[A-Za-z0-9_-]{1,128}$ ]]; then
  bash "$WRITE_MARKER" "$HOME/.codex/reviewed/$1"
  exit 0
fi

INPUT=$(cat)
AGENT_TYPE=$(printf '%s\n' "$INPUT" | jq -r '.tool_input.subagent_type // .tool_input.agent_type // empty' 2>/dev/null || true)
if [[ "$AGENT_TYPE" == "security-reviewer" ]]; then
  SESSION_ID=$(printf '%s\n' "$INPUT" | jq -er '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))')
  bash "$WRITE_MARKER" "$HOME/.codex/reviewed/$SESSION_ID"
fi

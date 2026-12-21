#!/usr/bin/env bash
# hooks/antigravity-mark-security-reviewed.sh
# Google Antigravity PostToolUse hook (invoke_subagent).
# Marks the conversation as having completed a security review. Also accepts
# a conversation ID as $1 for manual marking. Always exits 0.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRITE_MARKER="$SCRIPT_DIR/../scripts/write-review-marker.sh"
if [[ ! -f "$WRITE_MARKER" && -f "$SCRIPT_DIR/write-review-marker.sh" ]]; then
  WRITE_MARKER="$SCRIPT_DIR/write-review-marker.sh"
fi

if [[ $# -eq 1 && "$1" =~ ^[A-Za-z0-9_-]{1,128}$ ]]; then
  bash "$WRITE_MARKER" "$HOME/.gemini/reviewed/$1" >/dev/null 2>&1 || true
  printf '{}\n'
  exit 0
fi

INPUT=$(cat || true)
CONV_ID=$(printf '%s\n' "$INPUT" | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
args = (data.get("toolCall") or {}).get("args") or {}
role = str(args.get("Role") or "")
tname = str(args.get("TypeName") or "")
if "security-reviewer" not in f"{role} {tname}".lower():
    sys.exit(0)
conv = str(data.get("conversationId") or data.get("session_id") or "")
if re.fullmatch(r"[A-Za-z0-9_-]{1,128}", conv):
    print(conv)
' 2>/dev/null || true)

if [[ -n "$CONV_ID" && -f "$WRITE_MARKER" ]]; then
  bash "$WRITE_MARKER" "$HOME/.gemini/reviewed/$CONV_ID" >/dev/null 2>&1 || true
fi

printf '{}\n'
exit 0

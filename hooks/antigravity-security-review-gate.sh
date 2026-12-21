#!/usr/bin/env bash
# hooks/antigravity-security-review-gate.sh
# Google Antigravity PreToolUse hook (edit_file|write_file).
#
# CRITICAL: Antigravity user/project PreToolUse hooks FAIL OPEN on non-zero
# exit codes, crashes, or non-JSON stdout. This script therefore always emits
# a valid JSON decision on stdout and exits 0 (even when denying or when the
# input payload is malformed).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_SENSITIVE="$SCRIPT_DIR/../scripts/check-sensitive-path.sh"
CHECK_MARKER="$SCRIPT_DIR/../scripts/check-review-marker.sh"
if [[ ! -f "$CHECK_SENSITIVE" && -f "$SCRIPT_DIR/check-sensitive-path.sh" ]]; then
  CHECK_SENSITIVE="$SCRIPT_DIR/check-sensitive-path.sh"
fi
if [[ ! -f "$CHECK_MARKER" && -f "$SCRIPT_DIR/check-review-marker.sh" ]]; then
  CHECK_MARKER="$SCRIPT_DIR/check-review-marker.sh"
fi

emit_continue() {
  printf '{"decision":"continue"}\n'
  exit 0
}

emit_deny() {
  local reason="$1"
  python3 -c 'import json, sys; print(json.dumps({"decision": "deny", "reason": sys.argv[1]}))' "$reason" \
    || printf '{"decision":"deny","reason":"Security review required before editing this file."}\n'
  exit 0
}

INPUT=$(cat || true)
if [[ -z "$INPUT" ]]; then
  emit_deny "Security review gate received empty hook payload; failing closed."
fi

PARSED=$(printf '%s\n' "$INPUT" | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    print("INVALID")
    sys.exit(0)
if not isinstance(data, dict):
    print("INVALID")
    sys.exit(0)
tool_call = data.get("toolCall") or {}
args = tool_call.get("args") or {}
path = args.get("Path") or args.get("file_path") or ""
conv = data.get("conversationId") or data.get("session_id") or ""
if not isinstance(path, str):
    path = ""
if "\n" in path or "\r" in path:
    print("INVALID_PATH")
    sys.exit(0)
if not isinstance(conv, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", conv):
    conv = ""
print("OK")
print(conv)
print(path)
' 2>/dev/null || printf 'INVALID\n')

STATUS=$(printf '%s\n' "$PARSED" | sed -n '1p')
CONV_ID=$(printf '%s\n' "$PARSED" | sed -n '2p')
FILE_PATH=$(printf '%s\n' "$PARSED" | sed -n '3p')

if [[ "$STATUS" == "INVALID_PATH" ]]; then
  emit_deny "Security review gate rejected path containing newline characters; failing closed."
fi
if [[ "$STATUS" != "OK" ]]; then
  emit_deny "Security review gate could not parse hook payload; failing closed."
fi

if [[ -z "$FILE_PATH" ]]; then
  emit_continue
fi

if [[ -f "$CHECK_SENSITIVE" ]]; then
  rc=0
  bash "$CHECK_SENSITIVE" "$FILE_PATH" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq 1 ]]; then
    emit_continue
  elif [[ "$rc" -ne 0 ]]; then
    emit_deny "Security review gate helper check-sensitive-path.sh failed (exit $rc); failing closed."
  fi
else
  emit_deny "Security review gate helper check-sensitive-path.sh is missing; failing closed."
fi

if [[ -n "$CONV_ID" && -f "$CHECK_MARKER" ]]; then
  if bash "$CHECK_MARKER" "$HOME/.gemini/reviewed/$CONV_ID" >/dev/null 2>&1; then
    emit_continue
  fi
fi

emit_deny "$FILE_PATH looks security-sensitive. Run a security-reviewer subagent first, then retry the edit."

#!/usr/bin/env bash
# hooks/codex-security-review-gate.sh
# OpenAI Codex CLI PreToolUse hook (apply_patch|Edit|Write).
# Reads hook JSON from stdin. Denies edits to sensitive paths by writing the
# reason to stderr and exiting with code 2 (Codex blocks only on exit 2 or a
# JSON permissionDecision deny response).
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

INPUT=$(cat)

PATHS=$(printf '%s\n' "$INPUT" | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
tool_input = data.get("tool_input") or {}
paths = []
for key in ("file_path", "path"):
    val = tool_input.get(key)
    if isinstance(val, str) and val:
        paths.append(val)
for key in ("patch", "input"):
    val = tool_input.get(key)
    if isinstance(val, str) and val:
        for line in val.splitlines():
            m = re.match(r"^\*\*\* (?:Update File|Add File|Delete File|Move to): (.+)$", line.strip())
            if m:
                paths.append(m.group(1).strip())
for p in dict.fromkeys(paths):
    print(p)
')

if [[ -z "$PATHS" ]]; then
  exit 0
fi

SENSITIVE_PATH=""
while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  if bash "$CHECK_SENSITIVE" "$path"; then
    SENSITIVE_PATH="$path"
    break
  fi
done <<< "$PATHS"

if [[ -z "$SENSITIVE_PATH" ]]; then
  exit 0
fi

SESSION_ID=$(printf '%s\n' "$INPUT" | jq -r '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))' 2>/dev/null || true)
MARKER="$HOME/.codex/reviewed/$SESSION_ID"
if [[ -n "$SESSION_ID" ]] && bash "$CHECK_MARKER" "$MARKER"; then
  exit 0
fi

echo "$SENSITIVE_PATH looks security-sensitive. Run a security review first (then mark the session reviewed with hooks/mark-codex-security-reviewed.sh), and retry the edit." >&2
exit 2

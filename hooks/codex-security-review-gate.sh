#!/usr/bin/env bash
# hooks/codex-security-review-gate.sh
# OpenAI Codex CLI PreToolUse hook (apply_patch|Edit|Write).
# Reads hook JSON from stdin. Denies edits to sensitive paths by writing the
# reason to stderr and exiting with code 2 (Codex blocks only on exit 2 or a
# JSON permissionDecision deny response).
set -uo pipefail

fail_closed() {
  echo "$1" >&2
  exit 2
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || fail_closed "Security review gate could not resolve script directory; failing closed."
CHECK_SENSITIVE="$SCRIPT_DIR/../scripts/check-sensitive-path.sh"
CHECK_MARKER="$SCRIPT_DIR/../scripts/check-review-marker.sh"
if [[ ! -f "$CHECK_SENSITIVE" && -f "$SCRIPT_DIR/check-sensitive-path.sh" ]]; then
  CHECK_SENSITIVE="$SCRIPT_DIR/check-sensitive-path.sh"
fi
if [[ ! -f "$CHECK_MARKER" && -f "$SCRIPT_DIR/check-review-marker.sh" ]]; then
  CHECK_MARKER="$SCRIPT_DIR/check-review-marker.sh"
fi

if [[ ! -f "$CHECK_SENSITIVE" ]]; then
  fail_closed "Security review gate helper check-sensitive-path.sh is missing; failing closed."
fi
if [[ ! -f "$CHECK_MARKER" ]]; then
  fail_closed "Security review gate helper check-review-marker.sh is missing; failing closed."
fi

INPUT=$(cat) || fail_closed "Security review gate could not read hook payload; failing closed."
if [[ -z "${INPUT//[[:space:]]/}" ]]; then
  fail_closed "Security review gate received empty hook payload; failing closed."
fi

if ! PATHS=$(printf '%s\n' "$INPUT" | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(2)
if not isinstance(data, dict):
    sys.exit(2)
tool_input = data.get("tool_input")
if tool_input is None:
    tool_input = {}
elif not isinstance(tool_input, dict):
    sys.exit(2)
paths = []
for key in ("file_path", "path"):
    val = tool_input.get(key)
    if isinstance(val, str) and val:
        if "\n" in val or "\r" in val:
            sys.exit(2)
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
'); then
  fail_closed "Security review gate could not parse hook payload JSON; failing closed."
fi

if [[ -z "$PATHS" ]]; then
  exit 0
fi

SENSITIVE_PATH=""
while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  rc=0
  bash "$CHECK_SENSITIVE" "$path" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq 0 ]]; then
    SENSITIVE_PATH="$path"
    break
  elif [[ "$rc" -eq 1 ]]; then
    continue
  else
    fail_closed "Security review gate helper check-sensitive-path.sh failed (exit $rc); failing closed."
  fi
done <<< "$PATHS"

if [[ -z "$SENSITIVE_PATH" ]]; then
  exit 0
fi

SESSION_ID=$(printf '%s\n' "$INPUT" | jq -r '.session_id | strings | select(test("^[A-Za-z0-9_-]{1,128}$"))' 2>/dev/null || true)
MARKER="$HOME/.codex/reviewed/$SESSION_ID"
if [[ -n "$SESSION_ID" ]]; then
  rc=0
  bash "$CHECK_MARKER" "$MARKER" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq 0 ]]; then
    exit 0
  elif [[ "$rc" -ne 1 ]]; then
    fail_closed "Security review gate helper check-review-marker.sh failed (exit $rc); failing closed."
  fi
fi

fail_closed "$SENSITIVE_PATH looks security-sensitive. Run a security review first (then mark the session reviewed with hooks/mark-codex-security-reviewed.sh), and retry the edit."

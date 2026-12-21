#!/usr/bin/env bash
# scripts/check-review-marker.sh
# Validates a Layer 2 security-review marker file:
#   - must exist and be a regular file (never a symlink)
#   - age must be <= SECURITY_REVIEW_TTL_SECS (default 1800s = 30m)
#   - if the marker records `head=<sha>`, current HEAD must still match <sha>
#     (fails closed if git HEAD cannot be verified) so new commits re-arm the gate.
# Exits 0 if valid (unlocked), 1 otherwise (locked).
set -euo pipefail

marker="${1:-}"
if [[ -z "$marker" || ! -f "$marker" || -L "$marker" ]]; then
  exit 1
fi

ttl="${SECURITY_REVIEW_TTL_SECS:-1800}"
if [[ ! "$ttl" =~ ^[1-9][0-9]{0,6}$ ]]; then
  ttl=1800
fi

python3 - "$marker" "$ttl" <<'PY'
from pathlib import Path
import os, re, subprocess, sys, time

marker = Path(sys.argv[1])
ttl = int(sys.argv[2])

try:
    st = marker.lstat()
except OSError:
    sys.exit(1)

if not marker.is_file() or marker.is_symlink():
    sys.exit(1)

if time.time() - st.st_mtime > ttl:
    sys.exit(1)

content = marker.read_text(encoding="utf-8", errors="ignore").strip()
if content:
    match = re.fullmatch(r"head=([0-9a-fA-F]{40,64})", content)
    if match:
        recorded_head = match.group(1).lower()
        try:
            current_head = subprocess.run(
                ["git", "rev-parse", "HEAD"],
                check=True,
                capture_output=True,
                text=True,
                timeout=3,
            ).stdout.strip().lower()
        except Exception:
            sys.exit(1)
        if current_head != recorded_head:
            sys.exit(1)
PY

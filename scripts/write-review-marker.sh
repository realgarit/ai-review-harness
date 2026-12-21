#!/usr/bin/env bash
# scripts/write-review-marker.sh
# Creates or refreshes a Layer 2 security-review marker file with mode 0600.
# Records the current git HEAD SHA when available so moving to a new commit
# automatically re-arms the gate.
set -euo pipefail

marker="${1:-}"
if [[ -z "$marker" ]]; then
  echo "Usage: write-review-marker.sh <marker-file>" >&2
  exit 2
fi

umask 077
mkdir -p "$(dirname "$marker")"
rm -f -- "$marker"

head_sha=""
if head_sha=$(git rev-parse HEAD 2>/dev/null); then
  if [[ "$head_sha" =~ ^[0-9a-fA-F]{40,64}$ ]]; then
    printf 'head=%s\n' "$head_sha" > "$marker"
    exit 0
  fi
fi

: > "$marker"

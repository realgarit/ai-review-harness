#!/usr/bin/env bash
# scripts/check-sensitive-path.sh
# Single source of truth for sensitive-path matching across Layer 2 hooks
# and Layer 3 pre-commit review.
#
# Usage:
#   check-sensitive-path.sh <path>     # exit 0 if sensitive, 1 otherwise
#   check-sensitive-path.sh --stdin    # exit 0 if any stdin line is sensitive
#
# Override precedence:
#   1. SENSITIVE_PATTERN env var
#   2. SENSITIVE_PATTERN_FILE env var
#   3. <script-dir>/../config/sensitive-paths.regex (repo checkout)
#   4. <script-dir>/sensitive-paths.regex (machine-level install)
#   5. Built-in fallback regex (fail-closed if copied standalone)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_PATTERN='(prisma/schema\.prisma$|prisma/migrations/|(^|/)(auth|session|stripe)(/|[^/]*\.(ts|tsx|js)$)|middleware\.ts$|/api/.*webhook|/webhook|/api/.*\[[^/]+\])'

load_pattern() {
  if [[ -n "${SENSITIVE_PATTERN:-}" ]]; then
    printf '%s' "$SENSITIVE_PATTERN"
    return
  fi
  local candidate=""
  for candidate in \
    "${SENSITIVE_PATTERN_FILE:-}" \
    "$SCRIPT_DIR/../config/sensitive-paths.regex" \
    "$SCRIPT_DIR/sensitive-paths.regex"; do
    if [[ -n "$candidate" && -f "$candidate" && ! -L "$candidate" ]]; then
      head -n 1 "$candidate" | tr -d '\r\n'
      return
    fi
  done
  printf '%s' "$DEFAULT_PATTERN"
}

PATTERN="$(load_pattern)"
if [[ -z "$PATTERN" ]]; then
  PATTERN="$DEFAULT_PATTERN"
fi

if [[ "${1:-}" == "--stdin" ]]; then
  tr '\\' '/' | grep -qiE -e "$PATTERN"
elif [[ $# -eq 1 ]]; then
  printf '%s\n' "${1//\\//}" | grep -qiE -e "$PATTERN"
else
  echo "Usage: check-sensitive-path.sh <path>|--stdin" >&2
  exit 2
fi

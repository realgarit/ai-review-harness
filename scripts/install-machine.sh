#!/usr/bin/env bash
# scripts/install-machine.sh
# One-time setup for Layer 2 on a machine (not per-repo). Copies the Claude
# Code hook scripts and shared helpers to ~/.claude/hooks/ and merges the
# PreToolUse/PostToolUse entries into ~/.claude/settings.json without touching
# anything else already configured there.
set -euo pipefail

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLAUDE_DIR="$HOME/.claude"
mkdir -p "$CLAUDE_DIR/hooks"

cp "$HARNESS_DIR/hooks/security-review-gate.sh" "$CLAUDE_DIR/hooks/security-review-gate.sh"
cp "$HARNESS_DIR/hooks/mark-security-reviewed.sh" "$CLAUDE_DIR/hooks/mark-security-reviewed.sh"
cp "$HARNESS_DIR/scripts/check-sensitive-path.sh" "$CLAUDE_DIR/hooks/check-sensitive-path.sh"
cp "$HARNESS_DIR/scripts/check-review-marker.sh" "$CLAUDE_DIR/hooks/check-review-marker.sh"
cp "$HARNESS_DIR/scripts/write-review-marker.sh" "$CLAUDE_DIR/hooks/write-review-marker.sh"
cp "$HARNESS_DIR/config/sensitive-paths.regex" "$CLAUDE_DIR/hooks/sensitive-paths.regex"
chmod +x \
  "$CLAUDE_DIR/hooks/security-review-gate.sh" \
  "$CLAUDE_DIR/hooks/mark-security-reviewed.sh" \
  "$CLAUDE_DIR/hooks/check-sensitive-path.sh" \
  "$CLAUDE_DIR/hooks/check-review-marker.sh" \
  "$CLAUDE_DIR/hooks/write-review-marker.sh"

python3 "$HARNESS_DIR/scripts/merge-settings.py" "$CLAUDE_DIR/settings.json" "$CLAUDE_DIR/hooks"

echo "Layer 2 installed. Verify with:"
echo "  scripts/test-security-review-gate.sh"
echo "  scripts/test-mark-security-reviewed.sh"
echo "  scripts/test-hook-adapters.sh"
echo "  python3 scripts/test-hardening.py"

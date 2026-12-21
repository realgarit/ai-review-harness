#!/usr/bin/env bash
# scripts/pre-commit-review.sh
# Advisory AI review of the staged diff. Never blocks the commit.
# Reads AI_MODEL from env (default: codex/ChatGPT); delegates to
# scripts/invoke-model.sh for provider dispatch.
set -euo pipefail

PROMPT_FILE=""
trap 'rm -f "${PROMPT_FILE:-}"; exit 0' EXIT
if [[ -n "${SKIP_REVIEW:-}" ]]; then
  echo "SKIP_REVIEW set, skipping AI review."
  exit 0
fi
source "$(dirname "$0")/review-config.sh"
AI_MODEL="${AI_MODEL:-codex}"
export AI_MODEL OPENAI_MODEL ANTHROPIC_MODEL GEMINI_MODEL DEEPSEEK_MODEL MOONSHOT_MODEL \
  OPENAI_COMPAT_BASE_URL OPENAI_COMPAT_MODEL REVIEW_OUTPUT_SCHEMA SENSITIVE_PATTERN_FILE \
  SECURITY_REVIEW_TTL_SECS
set -m # Signal the provider process group on timeout.

DIFF=$(git diff --no-ext-diff --no-textconv --cached)
if [ -z "$DIFF" ]; then
  exit 0
fi

CHANGED_FILES=$(git diff --cached --name-only)
CHECK_SENSITIVE="$(dirname "$0")/check-sensitive-path.sh"
DIFF_LINES=$(echo "$DIFF" | wc -l | tr -d ' ')
SIZE_THRESHOLD="${SIZE_THRESHOLD:-400}"

IS_SENSITIVE=false
if [[ -f "$CHECK_SENSITIVE" ]]; then
  if bash "$CHECK_SENSITIVE" --stdin <<< "$CHANGED_FILES"; then
    IS_SENSITIVE=true
  fi
else
  SENSITIVE_PATTERN='(prisma/schema\.prisma$|prisma/migrations/|(^|/)(auth|session|stripe)(/|[^/]*\.(ts|tsx|js)$)|middleware\.ts$|/api/.*webhook|/webhook|/api/.*\[[^/]+\])'
  if grep -qiE "$SENSITIVE_PATTERN" <<< "$CHANGED_FILES"; then
    IS_SENSITIVE=true
  fi
fi

if [ "$IS_SENSITIVE" = false ] && [ "$DIFF_LINES" -lt "$SIZE_THRESHOLD" ]; then
  exit 0
fi

MODEL_PROVIDER="$AI_MODEL"
# Quick pre-flight: skip if the chosen provider's CLI isn't installed.
# For API-based providers, rely on curl+jq being available and API keys set —
# the dispatcher will fail with a clear error if auth is missing.
case "$MODEL_PROVIDER" in
  codex|claude)
    if ! command -v "$MODEL_PROVIDER" > /dev/null 2>&1; then
      echo "${MODEL_PROVIDER} CLI not found, skipping pre-commit review."
      exit 0
    fi
    ;;
  antigravity|agy)
    if ! command -v agy > /dev/null 2>&1; then
      echo "agy CLI not found, skipping pre-commit review."
      exit 0
    fi
    ;;
  openai|anthropic|gemini|deepseek|moonshot|openai-compat)
    if ! command -v curl > /dev/null 2>&1 || ! command -v jq > /dev/null 2>&1; then
      echo "curl or jq not found, skipping pre-commit review."
      exit 0
    fi
    ;;
esac

echo "Running advisory AI review (model=$MODEL_PROVIDER, sensitive=$IS_SENSITIVE, $DIFF_LINES diff lines)..."
PROMPT="Review this staged diff for security issues (injection, authz, secrets) and code quality issues (correctness, simplification). Be concise. If none, say 'No findings.'

$DIFF"

REVIEW_TIMEOUT_SECS="${REVIEW_TIMEOUT_SECS:-120}"
PROMPT_FILE=$(mktemp)
printf '%s' "$PROMPT" > "$PROMPT_FILE"

MODEL_DISPATCHER="$(dirname "$0")/invoke-model.sh"
"$MODEL_DISPATCHER" < "$PROMPT_FILE" 2>/dev/null &
MODEL_PID=$!
sleep "$REVIEW_TIMEOUT_SECS" &
SLEEP_PID=$!

# Poll both directly (no subshell wrapping either process, so killing the
# PID we track kills the actual command, not an orphan-prone wrapper).
while kill -0 "$MODEL_PID" 2>/dev/null && kill -0 "$SLEEP_PID" 2>/dev/null; do
  sleep 0.2
done

if kill -0 "$MODEL_PID" 2>/dev/null; then
  # Negative PID = signal the whole process group `set -m` gave this
  # background job, not just the top-level PID - catches any child
  # processes the model dispatcher spawned too.
  kill -TERM -"$MODEL_PID" 2>/dev/null || true
  echo "(AI review timed out after ${REVIEW_TIMEOUT_SECS}s, killed - commit proceeds regardless)"
  # Give it a brief grace period to exit on SIGTERM, then force-kill the
  # group unconditionally - not gated on the leader PID still being
  # alive, since the leader can exit/get reaped while a grandchild it
  # spawned keeps running and ignores SIGTERM. Killing an already-dead
  # group is harmless (just returns nonzero, which is ignored).
  for _ in 1 2 3 4 5; do
    kill -0 "$MODEL_PID" 2>/dev/null || break
    sleep 0.2
  done
  # Theoretically the OS could recycle $MODEL_PID for an unrelated new
  # process-group leader in the moment between the last check above and
  # this line, making this SIGKILL hit the wrong process. Accepted risk
  # for a short-lived, single-invocation local hook (not a long-running
  # process manager) - PID reuse within a sub-second window is
  # vanishingly unlikely, and a conditional check here would reintroduce
  # the bug this unconditional call fixed (a grandchild outliving a
  # reaped leader).
  kill -KILL -"$MODEL_PID" 2>/dev/null || true
fi
kill "$SLEEP_PID" 2>/dev/null || true
wait "$MODEL_PID" 2>/dev/null || echo "AI review unavailable. Check provider settings and local review limits." >&2
wait "$SLEEP_PID" 2>/dev/null || true

echo "(advisory only - commit proceeds regardless. Set SKIP_REVIEW=1 to skip.)"
exit 0

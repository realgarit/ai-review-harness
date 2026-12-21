#!/usr/bin/env bash
# scripts/invoke-model.sh
# Single dispatch point for all AI model invocations. Reads AI_MODEL from
# the environment (defaults to "codex" for ChatGPT-backed review) and
# delegates to the right provider CLI or API.
#
# Supported AI_MODEL values:
#   codex           OpenAI Codex CLI (ChatGPT subscription locally)
#   claude          Anthropic Claude Code CLI (local headless -p mode)
#   antigravity|agy Google Antigravity CLI (local headless -p mode)
#   openai          OpenAI Responses API (/v1/responses, API key)
#   anthropic       Anthropic Messages API (/v1/messages, API key)
#   gemini          Google Gemini API (:generateContent, API key)
#   deepseek        DeepSeek API (OpenAI-compatible /chat/completions)
#   moonshot        Moonshot/Kimi API (OpenAI-compatible /chat/completions)
#   openai-compat   Generic OpenAI-compatible endpoint (Ollama, vLLM, Azure)
#
# Optional:
#   REVIEW_OUTPUT_SCHEMA  Path to a JSON Schema file for structured output
#                         (codex, claude, antigravity/agy CLIs).
#
# Reads prompt from stdin, writes review to stdout, errors to stderr.
# Exit code reflects the underlying command's exit code.
set -euo pipefail

AI_MODEL="${AI_MODEL:-codex}"

# Limit input before invoking any model. Keep prompts out of argv.
umask 077
prompt=$(mktemp)
trap 'rm -f "$prompt"' EXIT
head -c 262145 > "$prompt"
if (( $(wc -c < "$prompt") > 262144 )); then
  echo "Review input exceeds 256 KiB. Split the change and retry." >&2
  exit 1
fi
exec < "$prompt"

schema_file=""
if [[ -n "${REVIEW_OUTPUT_SCHEMA:-}" ]]; then
  if [[ ! -f "$REVIEW_OUTPUT_SCHEMA" || -L "$REVIEW_OUTPUT_SCHEMA" ]]; then
    echo "REVIEW_OUTPUT_SCHEMA must be a readable regular file." >&2
    exit 1
  fi
  python3 - "$REVIEW_OUTPUT_SCHEMA" <<'PY'
import json, os, sys
path = sys.argv[1]
try:
    if os.path.getsize(path) > 65536:
        sys.exit("REVIEW_OUTPUT_SCHEMA exceeds 65536 bytes.")
    with open(path, "rb") as fh:
        raw = fh.read(65537)
    if len(raw) > 65536:
        sys.exit("REVIEW_OUTPUT_SCHEMA exceeds 65536 bytes.")
    data = json.loads(raw.decode("utf-8"))
except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
    sys.exit(f"REVIEW_OUTPUT_SCHEMA must be valid UTF-8 JSON: {exc}")
if not isinstance(data, dict):
    sys.exit("REVIEW_OUTPUT_SCHEMA must contain a JSON object.")
PY
  schema_file="$REVIEW_OUTPUT_SCHEMA"
fi

# Atomic reservations share one allowance across concurrent local processes.
reserve_review() {
  python3 - <<'PY'
from pathlib import Path
import os, sys, time
cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "ai-review-harness"
cache.mkdir(mode=0o700, parents=True, exist_ok=True)
window = int(time.time()) // 600
for marker in cache.glob("review-*-*"):
    parts = marker.name.split("-")
    if len(parts) == 3 and parts[1].isdigit() and int(parts[1]) < window:
        marker.unlink(missing_ok=True)
for slot in range(10):
    try:
        (cache / f"review-{window}-{slot}").touch(mode=0o600, exist_ok=False)
        break
    except FileExistsError:
        continue
else:
    sys.exit("Local review limit reached (10 per 10-minute window).")
PY
}

validate_base() {
  local target_base="$1"
  python3 - "$target_base" <<'PY'
from urllib.parse import urlsplit
import sys
url = urlsplit(sys.argv[1])
if (not url.hostname or url.username is not None or url.query or url.fragment or
    (url.scheme != "https" and (url.scheme != "http" or url.hostname not in {"localhost", "127.0.0.1", "::1"}))):
    sys.exit("Use HTTPS for a remote provider or HTTP on loopback.")
PY
}

validate_loopback_base() {
  local target_base="$1"
  python3 - "$target_base" <<'PY'
from urllib.parse import urlsplit
import sys
url = urlsplit(sys.argv[1])
if (not url.hostname or url.username is not None or url.password is not None or url.query or url.fragment or
    url.scheme not in {"http", "https"} or url.hostname not in {"localhost", "127.0.0.1", "::1"}):
    sys.exit("Official API base URL overrides must point to loopback (localhost, 127.0.0.1, or ::1).")
PY
}

check_key() {
  local val="$1"
  if [[ "$val" == *[[:cntrl:]]* ]]; then
    echo "Provider API key contains control characters." >&2
    exit 1
  fi
}

case "$AI_MODEL" in
  codex)
    reserve_review
    if [[ -n "$schema_file" ]]; then
      codex exec --ephemeral --sandbox read-only --output-schema "$schema_file" -
    else
      codex exec --ephemeral --sandbox read-only -
    fi
    exit ;;
  claude)
    reserve_review
    if [[ -n "$schema_file" ]]; then
      claude -p --permission-mode dontAsk --output-format json --json-schema "$(cat "$schema_file")"
    else
      claude -p --permission-mode dontAsk --output-format text
    fi
    exit ;;
  antigravity|agy)
    reserve_review
    if [[ -n "$schema_file" ]]; then
      agy -p --output-format json --json-schema "$schema_file" "Review the input provided on stdin."
    else
      agy -p --output-format text "Review the input provided on stdin."
    fi
    exit ;;
  openai)
    if [[ -n "${OPENAI_API_BASE_URL:-}" ]]; then
      base="$OPENAI_API_BASE_URL"
      validate_loopback_base "$base"
    else
      base="https://api.openai.com/v1"
      validate_base "$base"
    fi
    key="${OPENAI_API_KEY:?OPENAI_API_KEY required}"
    model="${OPENAI_MODEL:-gpt-6-luna}"
    check_key "$key"
    reserve_review
    jq -Rs --arg model "$model" \
      '{model:$model,input:.,max_output_tokens:4096}' |
      curl -q -fs --connect-timeout 10 --max-time 120 --proto '=http,https' \
        -H @<(printf 'Authorization: Bearer %s\n' "$key") \
        -H 'Content-Type: application/json' --data-binary @- -- "${base%/}/responses" |
      jq -er '
        if (.output_text | type == "string" and length > 0) then .output_text
        else ([.output[]?.content[]? | select(.type == "output_text" and (.text | type == "string")) | .text] | join("\n"))
        end | select(type == "string" and length > 0)
      '
    exit ;;
  anthropic)
    if [[ -n "${ANTHROPIC_API_BASE_URL:-}" ]]; then
      base="$ANTHROPIC_API_BASE_URL"
      validate_loopback_base "$base"
    else
      base="https://api.anthropic.com/v1"
      validate_base "$base"
    fi
    key="${ANTHROPIC_API_KEY:?ANTHROPIC_API_KEY required}"
    model="${ANTHROPIC_MODEL:-claude-sonnet-5-5}"
    check_key "$key"
    reserve_review
    jq -Rs --arg model "$model" \
      '{model:$model,max_tokens:4096,messages:[{role:"user",content:.}]}' |
      curl -q -fs --connect-timeout 10 --max-time 120 --proto '=http,https' \
        -H @<(printf 'x-api-key: %s\n' "$key") \
        -H 'anthropic-version: 2023-06-01' \
        -H 'Content-Type: application/json' --data-binary @- -- "${base%/}/messages" |
      jq -er '[.content[]? | select(.type == "text" and (.text | type == "string")) | .text] | join("\n") | select(length > 0)'
    exit ;;
  gemini)
    if [[ -n "${GEMINI_API_BASE_URL:-}" ]]; then
      base="$GEMINI_API_BASE_URL"
      validate_loopback_base "$base"
    else
      base="https://generativelanguage.googleapis.com/v1beta"
      validate_base "$base"
    fi
    key="${GEMINI_API_KEY:?GEMINI_API_KEY required}"
    model="${GEMINI_MODEL:-gemini-3.8-flash}"
    if [[ ! "$model" =~ ^[A-Za-z0-9._-]+$ ]]; then
      echo "Invalid Gemini model name." >&2
      exit 1
    fi
    check_key "$key"
    reserve_review
    jq -Rs \
      '{contents:[{parts:[{text:.}]}],generationConfig:{maxOutputTokens:4096}}' |
      curl -q -fs --connect-timeout 10 --max-time 120 --proto '=http,https' \
        -H @<(printf 'x-goog-api-key: %s\n' "$key") \
        -H 'Content-Type: application/json' --data-binary @- -- "${base%/}/models/${model}:generateContent" |
      jq -er '[.candidates[0].content.parts[]? | select(.text | type == "string") | .text] | join("\n") | select(length > 0)'
    exit ;;
  deepseek)
    base=https://api.deepseek.com
    key="${DEEPSEEK_API_KEY:?DEEPSEEK_API_KEY required}"
    model="${DEEPSEEK_MODEL:-deepseek-flash}" ;;
  moonshot)
    base=https://api.moonshot.cn/v1
    key="${MOONSHOT_API_KEY:?MOONSHOT_API_KEY required}"
    model="${MOONSHOT_MODEL:-kimi-k3}" ;;
  openai-compat)
    base="${OPENAI_COMPAT_BASE_URL:?OPENAI_COMPAT_BASE_URL required}"
    key="${OPENAI_COMPAT_API_KEY:?OPENAI_COMPAT_API_KEY required}"
    model="${OPENAI_COMPAT_MODEL:-gpt-6-luna}" ;;
  *) echo "Unknown AI provider." >&2; exit 1 ;;
esac

validate_base "$base"
check_key "$key"
reserve_review
# Pass prompt and credentials through file descriptors, outside process arguments.
jq -Rs --arg model "$model" \
  '{model:$model,messages:[{role:"user",content:.}],temperature:0.3,max_tokens:4096}' |
  curl -q -fs --connect-timeout 10 --max-time 120 --proto '=http,https' \
    -H @<(printf 'Authorization: Bearer %s\n' "$key") \
    -H 'Content-Type: application/json' --data-binary @- -- "${base%/}/chat/completions" |
  jq -er '.choices[0].message.content | select(type == "string" and length > 0)'

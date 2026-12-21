#!/usr/bin/env bash
# scripts/invoke-model.sh
# Single dispatch point for all AI model invocations. Reads AI_MODEL from
# the environment (defaults to "codex" for ChatGPT-backed review) and
# delegates to the right provider CLI or API.
#
# Supported AI_MODEL values:
#   openai          OpenAI API (ChatGPT models via curl + API key)
#   codex           OpenAI Codex CLI (ChatGPT subscription locally)
#   deepseek        DeepSeek API (OpenAI-compatible endpoint)
#   moonshot        Moonshot/Kimi API (OpenAI-compatible endpoint)
#   openai-compat   Generic OpenAI-compatible endpoint (bring your own base URL)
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
case "$AI_MODEL" in
  codex) reserve_review; codex exec --ephemeral --sandbox read-only -; exit ;;
  openai)
    base=https://api.openai.com/v1
    key=${OPENAI_API_KEY:?OPENAI_API_KEY required}
    model=${OPENAI_MODEL:-gpt-6-luna} ;;
  deepseek)
    base=https://api.deepseek.com
    key=${DEEPSEEK_API_KEY:?DEEPSEEK_API_KEY required}
    model=${DEEPSEEK_MODEL:-deepseek-flash} ;;
  moonshot)
    base=https://api.moonshot.cn/v1
    key=${MOONSHOT_API_KEY:?MOONSHOT_API_KEY required}
    model=${MOONSHOT_MODEL:-kimi-k3} ;;
  openai-compat)
    base=${OPENAI_COMPAT_BASE_URL:?OPENAI_COMPAT_BASE_URL required}
    key=${OPENAI_COMPAT_API_KEY:?OPENAI_COMPAT_API_KEY required}
    model=${OPENAI_COMPAT_MODEL:-gpt-6-luna} ;;
  *) echo "Unknown AI provider." >&2; exit 1 ;;
esac
python3 - "$base" <<'PY'
from urllib.parse import urlsplit
import sys
url = urlsplit(sys.argv[1])
if (not url.hostname or url.username is not None or url.query or url.fragment or
    (url.scheme != "https" and (url.scheme != "http" or url.hostname not in {"localhost", "127.0.0.1", "::1"}))):
    sys.exit("Use HTTPS for a remote provider or HTTP on loopback.")
PY
if [[ "$key" == *[[:cntrl:]]* ]]; then exit 1; fi
reserve_review
# Pass prompt and credentials through file descriptors, outside process arguments.
jq -Rs --arg model "$model" \
  '{model:$model,messages:[{role:"user",content:.}],temperature:0.3,max_tokens:4096}' |
  curl -q -fs --connect-timeout 10 --max-time 120 --proto '=http,https' \
    -H @<(printf 'Authorization: Bearer %s\n' "$key") \
    -H 'Content-Type: application/json' --data-binary @- -- "${base%/}/chat/completions" |
  jq -er '.choices[0].message.content | select(type == "string" and length > 0)'

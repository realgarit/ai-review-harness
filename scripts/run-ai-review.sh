#!/usr/bin/env bash
# scripts/run-ai-review.sh
# Renders prompts/review-prompt.md against pr.diff and runs it through the
# AI model, writing ai-review.txt. Requires pr.diff (see compute-diff.sh).
#
# Set AI_MODEL to choose the provider (default: codex/ChatGPT). Each provider
# needs its own auth env var — see scripts/invoke-model.sh for the full
# list. This script is model-agnostic; invoke-model.sh handles dispatch.
set -euo pipefail
umask 077

source "$(dirname "$0")/review-config.sh"
AI_MODEL="${AI_MODEL:-codex}"
# A value assigned by a sourced config file is not exported automatically.
# Export the dispatcher inputs explicitly so repo-level provider/model choices
# reach invoke-model.sh even when they were not already in the environment.
export AI_MODEL OPENAI_MODEL ANTHROPIC_MODEL GEMINI_MODEL DEEPSEEK_MODEL MOONSHOT_MODEL \
  OPENAI_COMPAT_BASE_URL OPENAI_COMPAT_MODEL REVIEW_OUTPUT_SCHEMA

PROMPT_TEMPLATE="$(dirname "$0")/../prompts/review-prompt.md"
python3 - "$PROMPT_TEMPLATE" << 'PYEOF'
import sys
diff = open("pr.diff").read()
template = open(sys.argv[1]).read()
from pathlib import Path
prompt = Path("prompt.txt")
prompt.unlink(missing_ok=True)
with prompt.open("x") as output:
    output.write(template.replace("{{DIFF}}", diff))
PYEOF

if [ "${RENDER_ONLY:-}" = "1" ]; then
  echo "Rendered prompt.txt; model invocation skipped."
  exit 0
fi

MODEL_DISPATCHER="$(dirname "$0")/invoke-model.sh"

rm -f -- ai-review.txt
set -C
status=0
"$MODEL_DISPATCHER" < prompt.txt > ai-review.txt 2>/dev/null || status=$?
if [[ "$status" != 0 || ! -s ai-review.txt ]]; then
  rm -f -- ai-review.txt
  printf 'AI review unavailable. Check the local provider configuration and retry.\n' > ai-review.txt
  echo "AI review unavailable (provider exit $status)." >&2
fi

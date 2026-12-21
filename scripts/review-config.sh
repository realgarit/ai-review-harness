# shellcheck shell=bash
# Read optional literal assignments from the repository configuration.
config="$(dirname "${BASH_SOURCE[0]}")/../.ai-review.conf"
if [[ -f "$config" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line=${line%$'\r'}
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    name=${line%%=*}
    value=${line#*=}
    case "$name" in
      AI_MODEL|OPENAI_MODEL|ANTHROPIC_MODEL|GEMINI_MODEL|DEEPSEEK_MODEL|MOONSHOT_MODEL|OPENAI_COMPAT_MODEL|OPENAI_COMPAT_BASE_URL) ;;
      REVIEW_OUTPUT_SCHEMA|SENSITIVE_PATTERN_FILE)
        norm=${value//\\//}
        if [[ "$value" == /* || "$value" == \\* || "$value" =~ ^[A-Za-z]: ||
              "$norm" == ".." || "$norm" == ../* || "$norm" == */.. || "$norm" == */../* ]]; then
          echo "Invalid repo-relative path for $name." >&2
          return 1
        fi ;;
      SIZE_THRESHOLD|REVIEW_TIMEOUT_SECS|SECURITY_REVIEW_TTL_SECS)
        [[ "$value" =~ ^[1-9][0-9]{0,6}$ ]] || { echo "Invalid numeric review setting." >&2; return 1; } ;;
      *) echo "Unsupported review setting." >&2; return 1 ;;
    esac
    [[ "$line" == *=* ]] || return 1
    printf -v "$name" '%s' "$value"
  done < "$config"
fi

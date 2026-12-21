# ai-review-harness

Code review for pull requests, staged changes and local edits across OpenAI
Codex, Anthropic Claude Code, and Google Antigravity.

1. **CI review** - every pull request gets a deterministic Semgrep scan,
   scoped to the diff, sorted by severity and posted as a PR comment. GitHub
   pull requests also get native Codex Code Review through the Codex
   connector (guided by `## Code review rules` in `AGENTS.md`). No AI API key
   is needed in the repository workflow.
2. **Local edit-blocking hook** - `PreToolUse` adapters block edits to
   security-sensitive paths until a `security-reviewer` subagent has run
   recently on the current git `HEAD` (default 30-minute TTL via
   `SECURITY_REVIEW_TTL_SECS`). Ready for **Claude Code**, **Codex CLI**, and
   **Google Antigravity**, all sharing one pattern file
   ([config/sensitive-paths.regex](config/sensitive-paths.regex)).
3. **Pre-commit advisory hook** - a `lefthook` pre-commit step runs an AI
   review for sensitive paths or large staged changes. Commits can proceed if
   the provider fails.

Nothing here is tied to a specific model — `scripts/run-ai-review.sh` and
`scripts/pre-commit-review.sh` delegate to `scripts/invoke-model.sh`, which
supports multiple CLI and API providers via `AI_MODEL`:

| Provider | Auth method | Transport |
|---|---|---|
| `codex` (default) | ChatGPT subscription locally or native Codex review on GitHub | `codex exec` |
| `claude` | Claude Code local login | `claude -p` |
| `antigravity` / `agy` | Antigravity CLI login or `AGY_ADC_AUTH` | `agy -p` |
| `openai` | OpenAI API key | `curl` + `jq` (`/v1/responses`) |
| `anthropic` | Anthropic API key | `curl` + `jq` (`/v1/messages`) |
| `gemini` | Google Gemini API key (`x-goog-api-key`) | `curl` + `jq` (`:generateContent`) |
| `deepseek` | DeepSeek API key | `curl` + `jq` (`/chat/completions`) |
| `moonshot` | Moonshot API key | `curl` + `jq` (`/chat/completions`) |
| `openai-compat` | API key + base URL | `curl` + `jq` (Ollama, vLLM, Azure, etc.) |

Set `AI_MODEL` in `.ai-review.conf` only when using the local dispatcher with
one of the supported providers. Optionally set `REVIEW_OUTPUT_SCHEMA` (e.g.
[prompts/review-schema.json](prompts/review-schema.json)) for structured JSON
output on `codex`, `claude`, and `antigravity`/`agy`. The GitHub workflow
never invokes a model. See [docs/setup-new-repo.md](docs/setup-new-repo.md)
for setup steps and platform-native alternatives.

## Quickstart

**Layer 2 (once per machine, Claude Code):**

```sh
scripts/install-machine.sh
```

A ready-to-use subagent template ships at
[.claude/agents/security-reviewer.md](.claude/agents/security-reviewer.md).
For **Codex CLI** and **Google Antigravity**, see the hook adapters and
example configs under `hooks/` and `hooks/examples/` (detailed in
[docs/setup-new-repo.md](docs/setup-new-repo.md)).

Verify everything works:

```sh
scripts/test-security-review-gate.sh
scripts/test-mark-security-reviewed.sh
scripts/test-codex-default.sh
scripts/test-hook-adapters.sh
python3 scripts/test-format-review-comment.py
python3 scripts/test-hardening.py
```

**Layers 1 and 3 (once per repo):** see
[docs/setup-new-repo.md](docs/setup-new-repo.md).

## Status

Personal-use tooling, made public (MIT-licensed) in case the Layer 2
pattern (an agent hook that blocks edits until a security-reviewer subagent
has run) is useful to someone else. The GitHub Actions path keeps only the
Semgrep scan plus `shellcheck`/`actionlint` tests and a weekly read-only
Semgrep image-digest check. The Gitea Actions path is unverified against a
real Gitea instance and may need adjustment.

Report bugs in [GitHub Issues](https://github.com/realgarit/ai-review-harness/issues). Report exposed credentials privately through [security advisories](https://github.com/realgarit/ai-review-harness/security/advisories/new).

Local AI review sends the selected diff to the configured provider under the operator’s account. Check staged content and the configured endpoint before review. CI sends scan findings to the pull request. The harness collects no usage analytics.

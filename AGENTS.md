# ai-review-harness — Agent instructions

> Canonical instructions for all coding agents (Claude Code, Codex, GitHub Copilot). Codex reads this directly; Claude and GitHub Copilot use pointer files when present.

Enforced AI + static-analysis code review, in three layers: native Codex Code
Review for GitHub pull requests, a deterministic Semgrep scan in CI, and an
advisory `lefthook` pre-commit review of the staged diff. A local Claude Code
`PreToolUse` hook also remains available for installations that use that
agent, but it is separate from the Codex review path. The default local review
provider is the OpenAI Codex CLI (`codex exec`) using a ChatGPT login.
Everything else (diff computation, Semgrep, comment formatting, posting) is
provider-agnostic.

- Language/stack: shell scripts (`scripts/`, `hooks/`) and Python
  (`scripts/format-review-comment.py`, `scripts/merge-settings.py`), no
  package manager/build step.
- Setup: machine-level hook install via `scripts/install-machine.sh`;
  per-repo CI/pre-commit setup documented in `docs/setup-new-repo.md`.
- Tests: `scripts/test-security-review-gate.sh`,
  `scripts/test-mark-security-reviewed.sh`, `scripts/test-codex-default.sh`,
  `scripts/test-hook-adapters.sh`, `scripts/test-format-review-comment.py`, and
  `scripts/test-hardening.py`.
- CI workflows: `.github/workflows/semgrep-review.yml` (production) and
  `.gitea/workflows/semgrep-review.yml` (unverified against a real Gitea
  instance).
- Status: personal-use tooling, MIT-licensed, maintained on a
  when-I-have-time basis.

## Code review rules

- **Security boundaries:** never weaken `scripts/invoke-model.sh` input cap (256 KiB), rate limit (10 per 10-minute window), HTTPS/loopback-only URL validation, credential passing outside `argv` (`curl -H @<(...)`), or `scripts/review-config.sh` literal-only assignment parsing (never `source` `.ai-review.conf` or allow credential-redirecting base URLs in repo config).
- **CI trust split:** review workflows must continue checking out `base.sha` for review scripts and the candidate checkout separately, keeping report outputs outside the candidate tree and failing closed on scanner errors.
- **Hook contracts:** keep `hooks/antigravity-security-review-gate.sh` always exiting `0` with a valid JSON `decision` (Antigravity fails open on non-zero exits); keep `hooks/codex-security-review-gate.sh` denying with exit code `2` + stderr; keep Claude Code `PostToolUse` matching `Task|Agent`.
- **Output escaping:** `scripts/format-review-comment.py` must HTML-escape all candidate-derived fields (paths, severities, check IDs, messages) before posting to PR comments.
- **Cross-agent files:** never duplicate `AGENTS.md` instructions into `CLAUDE.md` or `.github/copilot-instructions.md`.

<!-- agent-hybridization: v2 -->
## Cross-agent conventions

- This file (`AGENTS.md`) is the single source of truth for always-on agent instructions in this repo (AAIF open standard). Tool-specific pointer files (`CLAUDE.md`, `.github/copilot-instructions.md`, `GEMINI.md` if present) are pointers only — never duplicate content into them. Keep this file focused on **non-discoverable** facts and well under 24 KB (Antigravity per-file budget) / 32 KiB (Codex default cap).
- Shared repository skills live in `.agents/skills/` (one folder per skill with a `SKILL.md` per the `agentskills.io` open standard). Codex, GitHub Copilot, Cursor, Google Antigravity, and Gemini CLI scan `.agents/skills/`. Claude Code scans `.claude/skills/` natively — keep any `.claude/skills/` compatibility bridge pointer-only or generated from `.agents/skills/`; never maintain two independent sources. New shared skills always go in `.agents/skills/`.
- Path-scoped rules (e.g., `.claude/rules/`, `.agents/rules/`, `.github/instructions/`, `.cursor/rules/`) stay scoped to their file globs rather than being flattened into root `AGENTS.md`.
- Local/personal overrides (`AGENTS.override.md`, `CLAUDE.local.md`, `.claude/settings.local.json`) belong outside shared instructions.
- MCP server configs vary by tool (`.mcp.json`, `.cursor/mcp.json`, `.github/mcp.json`/`.vscode/mcp.json`, `.codex/config.toml`, `.gemini/settings.json`). Keep server definitions aligned when modifying them.
- Session continuity across tools: before ending substantial work in ANY tool, record durable context (decisions, gotchas, resumable state) in "Working notes" below or fold it into the relevant section above.

## Working notes

<!-- Any agent: keep at most 5–10 short dated bullets (YYYY-MM-DD — note). Prune stale notes, fold durable rules into sections above, or spill longer logs to .agents/notes/ or docs/ so AGENTS.md stays lean. -->

- 2026-12-10: CI is hosting only (owner's decision for all his repositories). Nothing changed in this repository's checks: the harness tests and the Semgrep review are required and take about 30 seconds together. Run the checks on your machine before a PR. CI will not catch a failing test. Dependabot merges every minor and patch update by itself now; major updates wait for a person.
- 2026-10-08: Dependabot alerts/security updates are enabled. Version updates run
  weekly on Monday at 06:00 Europe/Zurich for the manifests in .github/dependabot.yml.
  Minor/patch updates are grouped, majors stay separate, and merging remains review-driven.
  Routine versions have a seven-day cooldown; security updates are not delayed.
- 2026-08-27 — The default local review provider is Codex/ChatGPT. Local CLI
  use authenticates with `codex login`; GitHub pull-request review is handled
  by the native Codex connector, not an Actions API-key workflow. Local
  fallback invocation is `codex exec --ephemeral --sandbox read-only -` for
  review-only stdin.
- 2026-09-15 — The GitHub and Gitea templates are Semgrep-only. Native Codex
  handles GitHub PR review through the connected repository settings, so these
  workflows do not request model credentials or pretend a subscription login
  is available on an ephemeral runner.
- 2026-09-16 — Codex-first layout sweep: repository-local shared skills use
  `.agents/skills/` as the canonical source. Any `.claude/skills/` path is
  only a compatibility bridge or generated mirror.
- 2026-12-01 — Run scan helpers with report files outside the candidate tree in CI. Changed paths use NUL delimiters. Scanner failures must fail the check. Local provider settings are literal assignments. Copy scripts/review-config.sh with either local review entry point.
- 2026-12-01 — CI checks out the base SHA for review scripts and the candidate separately. Reports are written to a fresh runner directory. GitHub publishes fork findings in the job summary and runs local regressions in a read-only job. The Gitea template still needs live verification.
- 2026-12-01 — GitHub main requires the Actions review and tests checks, including for administrators. Secret scanning, push protection, private vulnerability reporting and approval for all external fork contributors were enabled and read back. Owner alert delivery and provider billing limits still require account-level evidence.
- 2026-12-21 — Updated Claude Code `PostToolUse` hook matcher from `Task` to `Task|Agent` (v2.1.63 rename), replaced retiring/retired API defaults (`gpt-4o` -> `gpt-6-luna`, `deepseek-chat` -> `deepseek-flash`, `moonshot-v1-8k` -> `kimi-k3`), synced Gitea `actions/checkout` SHA to `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1), and listed `scripts/test-hardening.py` in README/install docs.
- 2026-12-21 — Full modernization pass: migrated `openai` provider to `/v1/responses` (`max_output_tokens`, no `temperature`), added `anthropic` (`/v1/messages`, `claude-sonnet-5-5`), `gemini` (`:generateContent`, `gemini-3.8-flash` via `x-goog-api-key` + model-name regex guard), `claude` CLI (`-p`), and `antigravity`/`agy` CLI (`-p`) plus optional `REVIEW_OUTPUT_SCHEMA` (`prompts/review-schema.json`). Centralized `SENSITIVE_PATTERN` into `config/sensitive-paths.regex` + `scripts/check-sensitive-path.sh`, tightened Layer 2 markers with TTL (`SECURITY_REVIEW_TTL_SECS=1800`) + `head=<sha>` (`check-review-marker.sh` / `write-review-marker.sh`), added Codex (`exit 2`, `apply_patch`) and Antigravity (always exit `0`, fail-closed JSON) hook adapters + `hooks/examples/*.json`, shipped `.claude/agents/security-reviewer.md`, added `## Code review rules` above, enhanced `format-review-comment.py` (severity sort, summary counts, escaped messages), added `shellcheck` + checksum-verified `actionlint v1.7.12` to `harness-tests.yml`, and added weekly read-only `check-semgrep-digest.yml`.
- 2026-12-21 — Post-review hardening (PR #20/#21): fail-closed hook gates on bad regex/JSON/git errors, loopback-only overrides for `OPENAI_API_BASE_URL`/`ANTHROPIC_API_BASE_URL`/`GEMINI_API_BASE_URL`, 64 KiB JSON-object validation for `REVIEW_OUTPUT_SCHEMA`, and repo-relative path guards (rejecting absolute paths, drive letters, leading backslashes, and `..` traversal) for `REVIEW_OUTPUT_SCHEMA`/`SENSITIVE_PATTERN_FILE` in `scripts/review-config.sh`.

<!-- Any agent: append short dated notes here (YYYY-MM-DD — note). Prune notes when stale or once folded into the sections above. -->

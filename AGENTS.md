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
- Tests: `scripts/test-security-review-gate.sh` and
  `scripts/test-mark-security-reviewed.sh`.
- CI workflows: `.github/workflows/semgrep-review.yml` (production) and
  `.gitea/workflows/semgrep-review.yml` (unverified against a real Gitea
  instance).
- Status: personal-use tooling, MIT-licensed, maintained on a
  when-I-have-time basis.

## Cross-agent conventions

- This file (`AGENTS.md`) is the single source of truth for agent instructions in this repo. `CLAUDE.md` and `.github/copilot-instructions.md` are pointers to it — never edit them, never duplicate content into them.
- Shared repository skills live in `.agents/skills/` (one folder per skill with a `SKILL.md`). Codex scans this location natively. Keep any `.claude/skills/` compatibility bridge pointer-only or generated from this directory; never maintain two independent sources. New shared skills always go in `.agents/skills/`.
- Claude-specific subagent definitions live in `.claude/agents/`. If you are not Claude Code, you may read them as role/process guidance.
- Session continuity across tools: before ending substantial work in ANY tool (Claude Code, Codex, Copilot), record durable context — decisions made, gotchas discovered, in-progress state worth resuming — in the "Working notes" section below, or fold it into the relevant section above. This is the shared memory between agents.

## Working notes

- 2026-12-10: CI is hosting only (owner's decision for all his repositories). Nothing changed in this repository's checks: the harness tests and the Semgrep review are required and take about 30 seconds together. Run the checks on your machine before a PR. CI will not catch a failing test. Dependabot merges every minor and patch update by itself now; major updates wait for a person.

- 2026-10-08: Dependabot alerts/security updates are enabled. Version updates run
  weekly on Monday at 06:00 Europe/Zurich for the manifests in .github/dependabot.yml.
  Minor/patch updates are grouped, majors stay separate, and merging remains review-driven.
  Routine versions have a seven-day cooldown; security updates are not delayed.


<!-- Any agent: append short dated notes here (YYYY-MM-DD — note). Prune notes when stale or once folded into the sections above. -->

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

- 2026-12-21 — Updated Claude Code `PostToolUse` hook matcher from `Task` to `Task|Agent` (v2.1.63 rename), replaced retiring/retired API defaults (`gpt-4o` -> `gpt-6-luna`, `deepseek-chat` -> `deepseek-flash`, `moonshot-v1-8k` -> `kimi-k3`), synced Gitea `actions/checkout` SHA to `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1), and listed `scripts/test-hardening.py` in README/install docs. Follow-up candidates: migrate `openai` provider to `/v1/responses`, add Codex/Antigravity `PreToolUse` adapters, centralize `SENSITIVE_PATTERN`, and ship a `.claude/agents/security-reviewer.md` template.

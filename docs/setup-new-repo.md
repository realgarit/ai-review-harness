# Setting up a new repo

Layer 2 (the edit-blocking hook) is machine-level - see the main
[README](../README.md) for the one-time `scripts/install-machine.sh` setup.
This checklist is everything else, done once per repo.

## Layer 1: CI scan and native PR review

1. Copy into the new repo:
   - `.github/workflows/semgrep-review.yml` (GitHub) or
     `.gitea/workflows/semgrep-review.yml` (Gitea)
   - `scripts/compute-diff.sh`
   - `scripts/run-semgrep.sh`
   - `scripts/format-review-comment.py`
   Land the three scripts on the target branch before enabling the workflow. CI runs
   the target branch's scripts against the candidate checkout. On GitHub, fork PRs
   receive their report in the job summary. Same-repository PRs also receive a comment.
2. On GitHub, install the ChatGPT Codex Connector for the repository and
   enable native Code Review in Codex settings. Use the personal setting
   `Auto review: on` and `Review trigger: On PR open` when the review should
   cover your pull requests automatically. Add a `## Code review rules` section
   to `AGENTS.md` so native Codex PR review enforces repo-specific invariants.
   Keep exhaustive review and credit use off until you have a reason to broaden
   usage.

   For local Layer 3 reviews, install the Codex CLI and run `codex login`,
   then choose **Sign in with ChatGPT**. `codex exec` reuses that saved login.
   Do not copy `~/.codex/auth.json` into a repository or CI runner.

   See OpenAI's [Codex GitHub review documentation](https://learn.chatgpt.com/docs/third-party/github)
   and [Codex authentication documentation](https://learn.chatgpt.com/docs/auth)
   for the current setup.

3. Require the GitHub Actions `review` status check on the default branch. This
   harness also requires its own `tests` job (which runs `shellcheck`,
   `actionlint`, and all six regression test scripts). Confirm the owner
   receives workflow failure notifications in their chosen channel.
4. On GitHub, the workflow's `docker run semgrep/semgrep` step needs
   Docker on the runner - `ubuntu-latest` GitHub-hosted runners have it
   by default. On Gitea, confirm your runner has Docker before relying
   on this step.
5. For GitHub, open a test PR and confirm both the Semgrep comment and the
   native Codex review appear. Gitea users should confirm the Semgrep comment;
   native Codex review is not available through the Gitea template.

### Keeping the pinned Semgrep image digest fresh

`scripts/run-semgrep.sh` pins `semgrep/semgrep@sha256:...` because Dependabot
only updates `github-actions` in this repository. Copy
`.github/workflows/check-semgrep-digest.yml` (read-only weekly check) to get
notified when the pinned digest falls behind `semgrep/semgrep:latest`.

### Platform-native alternatives (when not to copy scripts)

- **OpenAI:** native Codex Code Review on GitHub reads `AGENTS.md` rules and
  comments directly on PRs with P0/P1 focus.
- **Anthropic:** Claude Code ships `/security-review`, the inline
  `security-guidance` plugin, and native multi-agent PR Code Review on Team
  and Enterprise plans.
- **Google:** Antigravity (`agy`) replaced the standalone Gemini CLI for
  consumer/Pro/Ultra users (and Google Jules is shutting down Dec 31, 2026).
- **Semgrep:** Semgrep's AppSec platform offers a single GitHub App with
  AI-powered business-logic detection (e.g., IDOR, broken authz) and Autofix
  inline PR suggestions alongside deterministic SAST.

## Layer 2: Multi-agent edit-blocking hooks

All three adapters share `config/sensitive-paths.regex`,
`scripts/check-sensitive-path.sh`, `scripts/check-review-marker.sh`, and
`scripts/write-review-marker.sh`. Markers expire after
`SECURITY_REVIEW_TTL_SECS` (default `1800`s / 30 min) and record the current
git `HEAD` SHA so committing or switching branches re-arms the gate.

- **Claude Code:** run `scripts/install-machine.sh` (installs hooks + shared
  helpers into `~/.claude/hooks/` and registers `PreToolUse` `Edit|Write|MultiEdit`
  and `PostToolUse` `Task|Agent`). Copy `.claude/agents/security-reviewer.md`
  to `~/.claude/agents/` or the target repo.
- **OpenAI Codex CLI:** copy `hooks/examples/codex-hooks.json` to
  `.codex/hooks.json` (or `~/.codex/hooks.json`), replace the absolute path,
  and trust the hook with `/hooks`. Blocking uses exit code `2` + stderr.
- **Google Antigravity:** copy `hooks/examples/antigravity-hooks.json` to
  `.agents/hooks.json` (or `~/.gemini/config/hooks.json`) and replace the
  absolute path. The adapter targets `edit_file|write_file` (`toolCall.args.Path`)
  and `invoke_subagent` (`PostToolUse`), always emits JSON, and exits `0`
  because Antigravity user/project hooks fail open on non-zero exits.

## Layer 3: pre-commit advisory hook

1. Copy `scripts/pre-commit-review.sh`, `scripts/invoke-model.sh`,
   `scripts/review-config.sh`, `scripts/check-sensitive-path.sh`,
   `config/sensitive-paths.regex`, and `lefthook.yml` into the repo.
2. Optionally copy `prompts/review-schema.json` and set
   `REVIEW_OUTPUT_SCHEMA=prompts/review-schema.json` in `.ai-review.conf` for
   structured JSON output on `codex`, `claude`, or `antigravity`/`agy`.
3. Install [lefthook](https://github.com/evilmartians/lefthook) and run
   `lefthook install`.
4. `SKIP_REVIEW=1 git commit ...` skips the advisory check for a single commit
   (genuine WIP, not routine skipping).

## Customizing the sensitive-file pattern

Edit `config/sensitive-paths.regex` (a single extended regex line). Both
Layer 2 hooks and Layer 3 `pre-commit-review.sh` read it through
`scripts/check-sensitive-path.sh`. You can override it with
`SENSITIVE_PATTERN` or `SENSITIVE_PATTERN_FILE` in the environment (or
`SENSITIVE_PATTERN_FILE` in `.ai-review.conf`). The shipped pattern assumes a
Next.js + Prisma + Stripe stack — adjust it for your stack's sensitive surface.

## Cost controls

The local dispatcher accepts 256 KiB per review and reserves at most ten calls
per ten-minute clock window per OS user. API completions have a 4,096-token
output limit. Failed provider calls consume a reservation. These limits apply
to this dispatcher. Configure account-level spending controls separately for
each provider and GitHub billing. Native Codex review uses the connected
account's own credit settings. Use an HTTPS endpoint for remote compatible
providers and keep its key scoped to that endpoint. Review repository settings
and hook changes before running local tools.

## Rollback

Before installing, save a private copy of any existing Claude settings and
target hook files. Record the harness commit and the consumer repository
commit. If review breaks, use `SKIP_REVIEW=1` for an urgent local commit.
Revert the rollout commit through a PR, including copied scripts and workflow
files in each consumer. For machine hooks, restore the saved files. If
settings changed since installation, remove only the two harness hook commands
from the current settings and keep other entries. Remove copied hook/helper
files only if this installation created them. Reinstall the previously working
revision if needed. Run all six README test commands, then open a disposable
PR and verify the scan result and comment before resuming merges.

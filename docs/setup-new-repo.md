# Setting up a new repo

Layer 2 (the edit-blocking hook) is machine-level - see the main
[README](../README.md) for the one-time `scripts/install-machine.sh` setup.
This checklist is everything else, done once per repo.

## Layer 1: CI scan and native Codex review

1. Copy into the new repo:
   - `.github/workflows/semgrep-review.yml` (GitHub) or
     `.gitea/workflows/semgrep-review.yml` (Gitea)
   - `scripts/compute-diff.sh`
   - `scripts/run-semgrep.sh`
   - `scripts/format-review-comment.py`
   Land the three scripts on the target branch before enabling the workflow. CI runs
   the target branch’s scripts against the candidate checkout. On GitHub, fork PRs
   receive their report in the job summary. Same-repository PRs also receive a comment.
2. On GitHub, install the ChatGPT Codex Connector for the repository and
   enable native Code Review in Codex settings. Use the personal setting
   `Auto review: on` and `Review trigger: On PR open` when the review should
   cover your pull requests automatically. Keep exhaustive review and credit
   use off until you have a reason to broaden usage.

   For local Layer 3 reviews, install the Codex CLI and run `codex login`,
   then choose **Sign in with ChatGPT**. `codex exec` reuses that saved login.
   Do not copy `~/.codex/auth.json` into a repository or CI runner.

   See OpenAI's [Codex GitHub review documentation](https://learn.chatgpt.com/docs/third-party/github)
   and [Codex authentication documentation](https://learn.chatgpt.com/docs/auth)
   for the current setup.

3. Require the GitHub Actions `review` status check on the default branch. This harness also requires its own `tests` job. Confirm the owner receives workflow failure notifications in their chosen channel.
4. On GitHub, the workflow's `docker run semgrep/semgrep` step needs
   Docker on the runner - `ubuntu-latest` GitHub-hosted runners have it
   by default. On Gitea, confirm your runner has Docker before relying
   on this step.
5. For GitHub, open a test PR and confirm both the Semgrep comment and the
   native Codex review appear. Gitea users should confirm the Semgrep comment;
   native Codex review is not available through the Gitea template.

## Layer 3: pre-commit advisory hook

1. Copy `scripts/pre-commit-review.sh`, `scripts/invoke-model.sh`, `scripts/review-config.sh`, and
   `lefthook.yml` into the repo. The pre-commit hook uses the dispatcher to
   run the local Codex CLI.
2. Install [lefthook](https://github.com/evilmartians/lefthook) (`brew
   install lefthook`, `npm install -D lefthook`, or the install script -
   whichever fits the project) and run `lefthook install`.
3. `SKIP_REVIEW=1 git commit ...` skips the advisory check for a single
   commit (genuine WIP, not routine skipping).

## Customizing the sensitive-file pattern

`SENSITIVE_PATTERN` appears in three places and should stay in sync:
`hooks/security-review-gate.sh`, `scripts/pre-commit-review.sh`, and
implicitly in what you'd want a `security-reviewer`-style subagent to
focus on. The shipped pattern assumes a Next.js + Prisma + Stripe stack
(auth/session/stripe files, Prisma schema/migrations, webhook and
dynamic-route API handlers) - adjust for your own stack's sensitive
surface (e.g. a different ORM, a different payment provider, or none).

## Cost controls

The local dispatcher accepts 256 KiB per review and reserves at most ten calls per
ten-minute clock window per OS user. API completions have a 4,096-token output limit.
Failed provider calls consume a reservation. These limits apply to this dispatcher.
Configure account-level spending controls separately for each provider and GitHub
billing. Native Codex review uses the connected account’s own credit settings.
Use an HTTPS endpoint for remote compatible providers and keep its key scoped to
that endpoint. Review repository settings and hook changes before running local tools.

## Rollback

Before installing, save a private copy of any existing Claude settings and both target
hook files. Record the harness commit and the consumer repository commit.
If review breaks, use `SKIP_REVIEW=1` for an urgent local commit. Revert the rollout
commit through a PR, including copied scripts and workflow files in each consumer.
For machine hooks, restore the saved files. If settings changed since installation,
remove only the two harness hook commands from the current settings and keep other entries.
Remove a copied hook file only if this installation created it.
Reinstall the previously working revision if needed. Run all three README test commands,
then open a disposable PR and verify the scan result and comment before resuming merges.

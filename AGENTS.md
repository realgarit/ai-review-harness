# ai-review-harness

Enforced AI + static-analysis code review in three layers: native Codex PR review on GitHub, deterministic Semgrep CI, and an advisory `lefthook` pre-commit review. Local default provider is the OpenAI Codex CLI (`codex login`; fallback `codex exec --ephemeral --sandbox read-only -`).

- **Stack:** Shell scripts (`scripts/`, `hooks/`) and Python (`scripts/format-review-comment.py`, `scripts/merge-settings.py`). No package manager or build step.
- **Setup:** Machine-level Claude Code hooks via `scripts/install-machine.sh`; per-repo CI/pre-commit setup in `docs/setup-new-repo.md`.
- **Tests:** Run before opening a PR:
  - `bash scripts/test-security-review-gate.sh`
  - `bash scripts/test-mark-security-reviewed.sh`
  - `bash scripts/test-codex-default.sh`
  - `bash scripts/test-hook-adapters.sh`
  - `python3 scripts/test-format-review-comment.py`
  - `python3 scripts/test-hardening.py`
- **CI & repo policy:** `.github/workflows/semgrep-review.yml` (production; Semgrep-only, no model credentials on runners) and `.gitea/workflows/semgrep-review.yml` (unverified against a real Gitea instance). `main` requires `harness-tests` and the Semgrep review check (~30s total). Dependabot auto-merges minor/patch updates; major updates require human review.

## Code review rules

- **Security boundaries:** Never weaken `scripts/invoke-model.sh` (256 KiB input cap, 10/10-min rate limit, HTTPS/loopback-only URL validation, credentials outside `argv` via `curl -H @<(...)`). In `scripts/review-config.sh`, keep literal-only assignment parsing (never `source` `.ai-review.conf`), loopback-only base URL overrides, 64 KiB JSON-object validation for `REVIEW_OUTPUT_SCHEMA`, and repo-relative path guards (no absolute paths, drive letters, leading backslashes, or `..`).
- **CI trust split:** Check out `base.sha` for review scripts separately from the candidate checkout. Write report outputs outside the candidate tree, use NUL-delimited changed paths, and fail closed on scanner errors. Copy `scripts/review-config.sh` alongside either local review entry point.
- **Hook contracts:** `hooks/antigravity-security-review-gate.sh` must always exit `0` with a valid JSON `decision` (Antigravity fails open on non-zero exits); `hooks/codex-security-review-gate.sh` denies with exit code `2` + stderr; Claude Code `PostToolUse` matches `Task|Agent`. All gates fail closed on bad regex, JSON, or git errors.
- **Output escaping:** `scripts/format-review-comment.py` must HTML-escape all candidate-derived fields (paths, severities, check IDs, messages) before posting to PR comments.
- **Pointers:** Keep `CLAUDE.md` a thin pointer to `AGENTS.md`.

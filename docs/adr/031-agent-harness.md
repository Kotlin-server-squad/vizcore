# ADR-031: Agent harness, as in flowwave

**Status:** Proposed (accepted when the onboarding pull request merges)

## Context

AI agents write much of vizcore's code: locally, and later unattended in an agent box of the
autonomous kit. An agent stops when its own checks look green, so "done" needs one definition
that agents, git hooks and CI all run, and the checks must be out of the agent's reach. The
kit's projects (flowwave, writewave, planwave) share one harness for this. vizcore takes it over.

## Decision

- `scripts/verify.sh` is the definition of done (Lesson 3 of `docs/ai-native/roadmap.md`), extended
  with a repo part (docs, JSON, shell, Python, workflows, the harness cases), a check that every
  changed file is covered, and a machine lock (exit 75 when busy).
- Git hooks in `.githooks/` (bootstrap sets `core.hooksPath`): pre-commit runs
  `scripts/verify.sh --changed`, commit-msg asks for a `Verified:` line, pre-push runs `--full`.
- Agent hooks (`.claude/settings.json`, `.codex/hooks.json`): a stop gate that runs
  `scripts/verify.sh --changed`, and a pre-tool guard that blocks writes to the paths in
  `scripts/protected-paths.txt`, skipped hooks and force pushes. `scripts/harness-test.py` holds their cases.
- The `gate` check (`.github/workflows/gate.yml`) adds three jobs: the repo part of verify.sh, the
  harness guard run from the base branch (`.github/guards/harness-guard.sh`: no deleted or skipped
  tests, no new sleeps, retries or lint suppressions, no harness edits without a maintainer's
  label), and a gitleaks secret scan.
- Every action reference in the workflows is pinned to a commit SHA.
- PR-Agent reviews each pull request (advisory, `.github/workflows/pr-agent.yml`).
- Third-party skills are pinned in `skills-lock.json` and restored by `scripts/bootstrap.sh`.

Deviations from flowwave, and why:

- **GitHub-hosted runners, not the homelab pools.** vizcore is a public repository in another
  organisation; the kit's runners serve only its own organisation, and public repositories get
  free minutes. The jobs download their tools with a fixed version and a checked sha256, as on the homelab.
- **The per-part CI stays.** `gate.yml` calls the existing workflows (`ci-frontend.yml`,
  `ci-backend.yml`, `ci-core.yml`, `smoke.yml`) instead of one `verify.sh --full` job, so the Java 17
  floor, the core library checks and the compose smoke test keep running as they do today.
- **Dependabot, not Renovate.** `.github/dependabot.yml` already updates dependencies and actions
  (pinned SHAs included); a second bot would open duplicate pull requests.
- **No Flyway rule.** vizcore has no database migrations, so planwave's migration guard is left out.
- **No Docker in the agent box.** verify.sh starts no container; the compose smoke test stays in CI.
- **Skills:** `.agents/skills/` stays the one tree for every agent tool, but only its README and
  skills written for vizcore are tracked; restored third-party skills are gitignored.

## Consequences

- A pull request that edits the harness, the agent instructions or a lint config fails the gate until
  a maintainer applies the `harness-change` label; one that deletes tests needs `allow-test-removal`.
  Agents never apply these labels.
- The onboarding pull request itself fails the harness guard until the owner labels it, because the
  base branch has no guard yet.
- A commit made without the hooks still has to pass the same checks in CI.
- Four frontend tests are known to be flaky under heavy load (Lesson 4 of `docs/ai-native/roadmap.md`);
  the harness guard keeps anyone from fixing them with a retry or a longer timeout.

Evidence: the onboarding pull request (branch `chore/harness-onboarding`); the template sources are
writewave PR 120 and planwave PR 1.

# AI-native roadmap

How vizcore becomes a repo where AI agents can build, change and **prove** their work.
We follow a verification-first readiness guide (14 adoption steps, 5 levels), one lesson at a time.
Rule: a check must exist and be deterministic before it is enforced, and enforced from outside the
change before any agent loop runs unattended.

Starting point (2026-11-30): Level 0. No `AGENTS.md` in git, toolchains pinned only inside CI
workflows, no single verify command, no git hooks, nine path-filtered CI workflows with no single
required check, `main` not protected, one code owner, 69 real waits in tests.

| # | Lesson | Level | State |
|---|--------|-------|-------|
| 1 | Map: `AGENTS.md`, `CLAUDE.md` shim, `.agents/skills` | 1 | done (#336) |
| 1b | git-ai: who wrote which line (notes in `refs/notes/ai`) | - | in progress |
| 2 | Pin toolchains (Java, Node, pnpm), one bootstrap | 1 | planned |
| 3 | `scripts/verify.sh` with `--changed`, `--fast`, `--full`, terse output | 1 | planned |
| 4 | Deterministic tests: virtual time, flaky quarantine, no silent skips | 2 | planned |
| 5 | App per worktree, browser tests with e2e, verify-app skill | 2 | planned |
| 6 | Local gates: agent stop hook, git hooks, `Verified:` stamp | 2 | planned |
| 7 | One required CI `gate` check, protected `main` | 3 | planned |
| 8 | Harness guard run from the base branch | 3 | planned |
| 9 | Docs checks (dead paths, links, ADR status) | 3 | planned |
| 10 | Shared contract fixtures (backend events and frontend types) | 3 | planned |
| 11 | Independent AI reviewer, CI claims with run URLs | 3 | planned |
| 12 | Logs and traces an agent can query | 4 | planned |
| 13 | Holdout scenarios outside the repo | 4 | planned |
| 14 | Unattended loop: caps, escalation, merge policy | 4 | planned |

## Decisions

- **2026-11-30 git-ai** for provenance. Limited to vizcore repos, telemetry off. vizcore is public:
  read what a note contains before notes are pushed. Squash merges need git-ai's CI workflow.
- **2026-11-30 Browser tests with [e2e](https://github.com/e2e-inc/e2e)** (Apache-2.0, pre-1.0,
  pinned version, telemetry off with `E2E_TELEMETRY_DISABLED=1`). In CI: exact locator checks and
  committed `agent.act` recordings replayed with `--strict-cache`, no model key, no `agent.assert`.
  Locally: AI steps on the developer's own subscription or Ollama; recordings reviewed like code.
  `npx e2e mcp` gives agents a live browser on vizcore. TesterArmy was rejected: it closes on
  2027-01-15.
- **2026-12-04 `.planning/` stays local.** Its 28 tracked GSD files (phases 8-15, last changed
  2026-07-10) were stale, so git stops tracking them (`git rm -r --cached`); they stay in history.
  A stale plan misleads an agent more than no plan.
- **2026-12-04 git-ai CI is pinned.** `git ai ci github install` writes a workflow that runs
  `curl https://usegitai.com/install.sh | bash` (latest version, no checksum) in a job with
  `contents: write`. `.github/workflows/git-ai.yaml` instead downloads one release binary from
  GitHub and checks its sha256; upgrade by changing the version and the checksum together.
  `.git-ai-ignore` lists vizcore's generated files so they don't count as AI or human lines.

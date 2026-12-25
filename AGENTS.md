# AGENTS.md
<!-- A map, not a manual. Keep under 100 lines. Only what an agent cannot learn by reading the repo. -->
<!-- Nested AGENTS.md files add per-directory detail; the nearest one wins. -->

vizcore: a Kotlin coroutine visualizer. `backend/` (Kotlin 2.3, Ktor 3.3, Gradle, Java 25),
`frontend/` (React 19, TypeScript, Vite, pnpm 10, Node 24), `shared/api-types/` (types generated from the
backend's OpenAPI spec). Start with `README.md`, then `ARCHITECTURE.md` (the map) and `GLOSSARY.md` (the words);
decisions are in `docs/adr/`.
Backend layers: instrumentation wrappers (VizScope, VizMutex, ...) emit events, an event store
and projections build each session, the frontend reads them over SSE.

## Commands
- First, in a fresh clone or worktree: `scripts/bootstrap.sh` (git hooks, toolchain, frontend
  dependencies, the pinned skills).
- Done means `scripts/verify.sh --changed` prints `verify: PASS`. The stop hook runs it for you; paste
  its last line as evidence. `--fast` skips tests and build, `--full` checks everything (pre-push).
  If it fails three times, stop and tell the human what fails; never weaken the check.
- Every commit message ends with `Verified: <command> exit <code>`, or `Verified: none` and the reason.
- One test while you iterate: `scripts/one-test.sh SomeTest` (or `SomeTest.'a method'`, a `.kt` path,
  or a frontend test file such as `frontend/src/lib/round-view.test.ts`). It finds the module of a backend test itself.
- Run the app on your own ports (several worktrees run at once): `source scripts/worktree-env.sh`, then
  `cd backend && PORT=$BACKEND_PORT ./gradlew :run` and
  `cd frontend && VITE_PROXY_TARGET=http://localhost:$BACKEND_PORT pnpm dev --port $FRONTEND_PORT`

## Gotchas
- Never use ports 3000, 5173, 8080, 13001 or 18081: other running apps own them.
- A build regenerates `backend/docs/index.html` (and sometimes `.swagger-codegen/VERSION`).
  Never commit those changes: `git checkout -- backend/docs` before committing.
- The `gate` check runs on every pull request, whatever its base branch. It is the one result
  that counts; the per-part workflows it calls also run on their own for pull requests into `main`.
- `scripts/verify.sh --changed` fails on a changed file no check covers. Tell the human; the
  list of files without a check (`NO_CHECK`) is theirs.
- `gh pr edit` fails on this repo (deprecated Projects field). Edit a PR body with
  `gh api -X PATCH repos/Kotlin-server-squad/vizcore/pulls/<n> -F body=@file`.
- Run Codex non-interactively with `< /dev/null`, or it waits on stdin forever.
- Every new UI must work in all four looks (Classic, A, B, C): shared markup,
  `data-look-part` hooks, per-look CSS in `frontend/src/looks/`. Check each look with `?look=`.
- `LOOK_EXPERIMENT_ENABLED` defaults to false; set it to true to see the look experiment.
- Detection and health are honest about gaps: when data is missing, say "unknown" or
  "not evaluated" rather than guess (see Part 4 and 5 designs in `docs/superpowers/specs/`).

## Rules and what enforces them
| Rule | Enforced by |
|------|-------------|
| Kotlin follows detekt and ktlint; never `GlobalScope` | detekt, ktlint (`scripts/verify.sh`, CI) |
| TypeScript strict, ESLint clean | `tsc`, ESLint (`scripts/verify.sh`, CI) |
| A change is done when `scripts/verify.sh --changed` passes | stop hook, pre-commit, the `gate` check |
| Every commit says how it was verified (`Verified:` line) | `.githooks/commit-msg` |
| Conventional commit messages (`feat:`, `fix:`, `docs:`, `test:`) | review (not yet enforced) |
| Never add sleeps, retries or longer timeouts to fix a flaky test; use virtual time (`runTest`) | harness guard (CI) |
| Never delete, skip or comment out a test, and never add a lint suppression | harness guard (CI); deleting needs the human's `allow-test-removal` label |
| Never edit the harness (`scripts/protected-paths.txt`: this file, hooks, CI, lint configs) | pre-tool guard (agent hook), harness guard (CI) |
| Never skip git hooks (`--no-verify`) or force-push | pre-tool guard (agent hook) |
| Never apply the `harness-change` or `allow-test-removal` label | review (labels are the human's) |
| Never merge a PR; the owner merges on "go" | review (not yet enforced) |
| Never claim a CI result without the run URL | review (not yet enforced) |

## Before you...
- Change the event model or the session API: read `docs/adr/` first.
- Change a frontend screen: read `docs/superpowers/specs/` for that part's design.
- Change the agent harness (this file, skills, hooks, CI gates): you cannot; describe the change to
  the human. Its design is `docs/adr/031-agent-harness.md` and `docs/ai-native/roadmap.md`.
- Start work in this repo: read `docs/lessons/READ-FIRST.md` (what went wrong before and how).
- Deploy or change Docker: read `docs/DEPLOYMENT.md` (run one backend instance only).
- Add or change a demo: follow the template of an existing demo group in
  `backend/src/main/kotlin/com/jh/proj/coroutineviz/scenarios/`.

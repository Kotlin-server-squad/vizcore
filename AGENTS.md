# AGENTS.md
<!-- A map, not a manual. Keep under 100 lines. Only what an agent cannot learn by reading the repo. -->
<!-- Nested AGENTS.md files add per-directory detail; the nearest one wins. -->

vizcore: a Kotlin coroutine visualizer. `backend/` (Kotlin 2.3, Ktor 3.3, Gradle, Java 25),
`frontend/` (React 19, TypeScript, Vite, pnpm 10, Node 24), `shared/api-types/` (types generated from the
backend's OpenAPI spec). Start with `README.md`; decisions are in `docs/adr/`.
Backend layers: instrumentation wrappers (VizScope, VizMutex, ...) emit events, an event store
and projections build each session, the frontend reads them over SSE.

## Commands
- Done means (until `scripts/verify.sh` exists): the checks for what you changed pass.
  - Backend: `cd backend && ./gradlew test detekt ktlintCheck`
  - Frontend: `cd frontend && pnpm lint && pnpm test && pnpm build`
  - Paste the command and its last lines of output as evidence.
- One backend test: `cd backend && ./gradlew :test --tests 'com.jh.proj.coroutineviz.SomeTest'`
  (module tests: `:coroutine-viz-core:test`, `:coroutine-viz-client:test`, ...)
- One frontend test: `cd frontend && pnpm vitest run src/path/to/file.test.tsx`
- Run the app on your own ports (several worktrees run at once):
  `cd backend && PORT=18xxx ./gradlew :run` and
  `cd frontend && VITE_PROXY_TARGET=http://localhost:18xxx pnpm dev --port 13xxx`

## Gotchas
- Never use ports 3000, 5173, 8080, 13001 or 18081: other running apps own them.
- A build regenerates `backend/docs/index.html` (and sometimes `.swagger-codegen/VERSION`).
  Never commit those changes: `git checkout -- backend/docs` before committing.
- CI runs only on pull requests into `main`. A PR stacked on another branch gets no CI
  until it is retargeted to `main`.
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
| Kotlin follows detekt and ktlint; never `GlobalScope` | detekt, ktlint (CI) |
| TypeScript strict, ESLint clean | `tsc`, ESLint (CI) |
| Conventional commit messages (`feat:`, `fix:`, `docs:`, `test:`) | review (not yet enforced) |
| Never add sleeps or widen timeouts to fix a flaky test; use virtual time (`runTest`) | review (not yet enforced) |
| Never edit lint configs, CI workflows or this file to make a check pass | review (not yet enforced) |
| Never merge a PR; the owner merges on "go" | review (not yet enforced) |
| Never claim a CI result without the run URL | review (not yet enforced) |

## Before you...
- Change the event model or the session API: read `docs/adr/` first.
- Change a frontend screen: read `docs/superpowers/specs/` for that part's design.
- Change the agent harness (this file, skills, hooks, CI gates): read `docs/ai-native/roadmap.md`.
- Deploy or change Docker: read `docs/DEPLOYMENT.md` (run one backend instance only).
- Add or change a demo: follow the template of an existing demo group in
  `backend/src/main/kotlin/com/jh/proj/coroutineviz/scenarios/`.

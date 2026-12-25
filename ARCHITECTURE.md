# Architecture

A map of vizcore for a new agent. It says which part owns what, how events travel, where each
part starts and where its tests live. Commands and gotchas are in `AGENTS.md`. Decisions are in
[docs/adr/README.md](docs/adr/README.md). Words are explained in [GLOSSARY.md](GLOSSARY.md).

## Parts

| Part | Path | What it owns |
|---|---|---|
| Server | `backend/src/main/kotlin/com/jh/proj/coroutineviz` | The Ktor app: HTTP routes, SSE, WebSocket ingest, auth, rate limits, built-in demos, storage, shares, observability. |
| Core library | `backend/coroutine-viz-core` | Event classes, wrappers (`VizScope`, `VizMutex`, ...), `VizSession` and its event store, projections, health derivation, validators. Published. |
| SDK client | `backend/coroutine-viz-client` | `VizcoreClient`: samples a real app's coroutines with DebugProbes and streams events to the server. Published. |
| Java agent | `backend/coroutine-viz-agent` | A `-javaagent` jar that starts `VizcoreClient` in an app with no code change. |
| CLI | `backend/coroutine-viz-cli` | Runs the core validators over an exported events JSON file and exits 0, 1 or 2. |
| Frontend | `frontend/` | React 19 SPA (Vite, TanStack Router and Query, Tailwind). Session page, gallery, compare, login. |
| Shared types | `shared/api-types/` | TypeScript event types that mirror the Kotlin events. The frontend imports them as `@vizcor/api-types`. |
| IntelliJ plugin | `intellij-plugin/` | Postponed (#130). Built only with `-Pvizcore.withPlugin=true`. |
| Docs site | `docs-site/` | Docusaurus site, deployed by `.github/workflows/deploy-docs.yml`. |
| Example | `examples/spring-vizcore-demo` | A Spring Boot app wired to the SDK, with its own Gradle build. |

The backend is one Gradle build. `backend/settings.gradle.kts` includes the four SDK modules.
The server is the root project, so run it with `./gradlew :run` (with the colon).

## How data flows

```
 demo scenario (in the server)      real app + SDK or Java agent
        | wrappers call                   | DebugProbes sample every ~150 ms
        v                                 v
   VizSession.send             WebSocket /api/sessions/{id}/ingest -> VizSession.ingest
        \________________________________/
                       v
   VizSession: EventStore append -> EventApplier -> RuntimeSnapshot
               -> summary table (health) -> EventBus
                       v
   SSE /api/sessions/{id}/stream (stored events, then live)
   REST reads: hierarchy, timeline, health, rounds, events
                       v
   frontend: use-event-stream + TanStack Query hooks -> session page
             (header, Tree or Timeline main view, dock tabs)
```

1. **Producers.** A demo runs inside the server. Its code uses the core wrappers, which emit
   events into a session. A real app uses the SDK instead: `DebugProbesSource` diffs coroutine
   snapshots and turns them into the same events. The client sends them over a WebSocket.
2. **Ingest.** `IngestRoutes.kt` resolves the session on the server. It never trusts the
   frame's `sessionId` or `seq`. `VizSession.ingest` gives each event a fresh server `seq`.
3. **Session.** `VizSession` appends to the store, updates the snapshot, updates summaries and
   broadcasts on the bus, all under one lock. So store order, `seq` order and live order match.
4. **Egress.** The SSE route in `SessionRoutes.kt` replays stored events, then sends live ones,
   and drops duplicates by `seq`. REST routes serve projections built by `ProjectionService` and
   health built by `SessionHealthDerivation`.
5. **Frontend.** `api-client.ts` opens the `EventSource`. `use-event-stream.ts` listens for
   every event kind by name. Hooks in `frontend/src/hooks/` read REST data. The session page
   draws what the server derived.

Storage: by default sessions live in memory (`SessionManager`) and are gone on restart. With
`storage.type=database` the server uses Exposed tables in
`backend/src/main/kotlin/com/jh/proj/coroutineviz/persistence` and Flyway migrations in
`backend/src/main/resources/db/migration`. Shares need the database.

## Entry points

| What | File |
|---|---|
| Server start and plugin order | `backend/src/main/kotlin/com/jh/proj/coroutineviz/Application.kt` |
| All routes | `backend/src/main/kotlin/com/jh/proj/coroutineviz/Routing.kt` |
| Session API and SSE stream | `backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/SessionRoutes.kt` |
| Ingest WebSocket | `backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/IngestRoutes.kt` |
| Health and rounds API | `backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/SessionHealthRoutes.kt` |
| Demo list for the SPA | `backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/DemoCatalog.kt` |
| Demo code | `backend/src/main/kotlin/com/jh/proj/coroutineviz/scenarios` |
| Server config | `backend/src/main/resources/application.yaml` |
| Session pipeline | `backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/session/VizSession.kt` |
| Event kinds registry | `backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/VizEventSerializersModule.kt` |
| Health rules | `backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/SessionHealthDerivation.kt` |
| SDK | `backend/coroutine-viz-client/src/main/kotlin/com/jh/proj/coroutineviz/client/VizcoreClient.kt` |
| Java agent | `backend/coroutine-viz-agent/src/main/kotlin/com/jh/proj/coroutineviz/agent/AgentBootstrap.kt` |
| CLI | `backend/coroutine-viz-cli/src/main/kotlin/com/jh/proj/coroutineviz/cli/Main.kt` |
| SPA start | `frontend/src/main.tsx`, `frontend/src/routes/__root.tsx` |
| Session page | `frontend/src/routes/sessions/$sessionId.tsx`, `frontend/src/components/SessionWorkspace.tsx` |
| Tree and Timeline views | `frontend/src/components/CoroutineTreeGraph.tsx`, `frontend/src/components/workspace/timeline/TimelineView.tsx` |
| Dock | `frontend/src/components/workspace/SessionDock.tsx`, `frontend/src/components/workspace/DockTabs.tsx` |
| Looks | `frontend/src/looks/registry.ts` |
| Frontend types | `frontend/src/types/api.ts` |

## Module boundaries and their rules

- **coroutine-viz-core**: no Ktor, no database, no OpenTelemetry. Bytecode stays at JVM 17. The
  `checkBytecode` task in `backend/build.gradle.kts` fails the build if core or client go above
  JVM 17 or core imports `io.ktor`.
- **coroutine-viz-client**: depends on core only. JVM 17 floor, Kotlin language 2.2, so apps on
  older stacks can use it. A backend it cannot reach is never a reason to throw.
- **coroutine-viz-agent**: depends on the client. It only parses its arguments and calls
  `VizcoreClient.start`. It adds no capture code of its own.
- **coroutine-viz-cli**: depends on core and reuses its validators. Do not copy rules into it.
- **Server**: the only place for Ktor server code, Exposed, Flyway and OpenTelemetry.
- **Wire enums** (`CoroutineOrigin`, `WaitKind`, ...): adding a constant breaks older readers.
  Read `docs/adr/` before you change the event model or the session API.
- **Frontend**: it shows what the server derived. Problems, rounds and health come from the API;
  there is no problem logic in the frontend. Every new UI must work in all four looks.
- **Shared types**: `shared/api-types/events.ts` must match the Kotlin events. A new event kind
  also needs a listener name in `use-event-stream.ts`, which a test checks.
  `shared/api-types/generated.ts` is generated from `shared/api-types/openapi.json`; do not edit it.
- **IntelliJ plugin**: stays out of the default build. Do not make the default build need it.

## Where tests live

| Part | Tests | Run one |
|---|---|---|
| Server | `backend/src/test/kotlin/com/jh/proj/coroutineviz` | `./gradlew :test --tests '...'` |
| SDK modules | `backend/coroutine-viz-core/src/test`, `backend/coroutine-viz-client/src/test`, `backend/coroutine-viz-agent/src/test`, `backend/coroutine-viz-cli/src/test` | `./gradlew :coroutine-viz-core:test` |
| Frontend | next to the source as `*.test.ts` and `*.test.tsx`; setup in `frontend/src/test/setup.ts`; MSW mocks in `frontend/src/mocks` | `pnpm vitest run <file>` |
| Smoke | `scripts/smoke/run-smoke.sh` boots the fat jar and drives HTTP, WebSocket and SSE | see `README.md` |
| Plugin | `intellij-plugin/src/test` | opt-in build only |

Some tests cross the line between parts. `DemoCatalogTest.kt` compares
`frontend/src/test/demo-catalog.json` with the served catalog. `GuideLabelsTest.kt` and
`StoryAnchorsTest.kt` check `frontend/src/content/gallery/will-see.json` and the story anchors
against real demo runs. So a change to those frontend files also runs the backend tests.

`scripts/verify.sh` runs the checks for the parts a branch touched. CI has one workflow per part
and `.github/workflows/gate.yml`, which runs on every pull request and calls the others.

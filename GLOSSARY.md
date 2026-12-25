# Glossary

The words the code and the UI use. Each entry names the file where the term lives. For how the
parts fit together, see [ARCHITECTURE.md](ARCHITECTURE.md).

## Sessions and events

**Session.** One recording of coroutine activity. The server holds it as a `VizSession` with an
event store, a snapshot and a bus.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/session/VizSession.kt`.
Its kind is `DEMO` (a built-in demo) or `ATTACHED` (a real app sends events); health and the
page behave differently for each.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/HealthModel.kt`

**Event (`VizEvent`) and event kind.** An event is one fact about a coroutine or a resource,
with `sessionId`, `seq`, `tsNanos` and `kind`
(`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/events/VizEvent.kt`).
The kind is its type name on the wire, such as `CoroutineCreated` or `MutexLockAcquired`. The
SSE stream names each message after it. All kinds are registered in one file:
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/VizEventSerializersModule.kt`

**seq.** The session's sequence number for an event. Only the server assigns it, so store order,
`seq` order and live order are the same. SSE replay drops duplicates by `seq`.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/events/VizEvent.kt`

**Coroutine node.** The current state of one coroutine in the session snapshot: id, parent,
label, state, thread, dispatcher.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/models/CoroutineNode.kt`.
The frontend's `CoroutineNode` type also carries the round and origin the server sends.
`frontend/src/types/api.ts`

**Coroutine state.** `CREATED`, `ACTIVE`, `SUSPENDED`, `WAITING_FOR_CHILDREN`, `COMPLETED`,
`CANCELLED`, `FAILED`. The UI says "Active", never "Running".
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/models/CoroutineState.kt`

**Wait kind.** What a suspended coroutine waits for: `MUTEX`, `SEMAPHORE`, `CHANNEL_SEND`,
`CHANNEL_RECEIVE`. A missing value means "unknown".
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/events/WaitKind.kt`

**Origin.** Who launched a coroutine: `APP`, `VIZCORE` (the SDK's own) or `UNKNOWN`. The page
hides vizcore's own coroutines unless the "vizcore connection" toggle is on.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/events/CoroutineOrigin.kt`

**Wrappers.** Instrumented versions of coroutine tools (`VizScope`, `VizMutex`, `VizSemaphore`,
`InstrumentedFlow`, `InstrumentedChannel`, ...) that emit events as they run.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/wrappers`

**DebugProbes source.** The SDK's capture path: it samples the JVM's coroutines about every
150 ms, diffs the snapshots and makes events from the changes. No code change in the app.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/session/source/debugprobes/DebugProbesSource.kt`

**Ingest.** A remote client streaming events into a session over the WebSocket
`/api/sessions/{id}/ingest`.
`backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/IngestRoutes.kt`

**Poll watermark.** A message the SDK sends after each poll (at most once a second). It carries
the app's clock and the count of lost events. It is transport state, not a stored event.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/events/PollWatermark.kt`

**Projection.** A view computed from a session's events: hierarchy, per-coroutine timeline,
metrics. `backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/session/ProjectionService.kt`

## Health and problems

**Round.** One anchor coroutine and its subtree, such as one request in a big app. Round ids are
derived, never stored. A coroutine whose parent was never captured has no round.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/RoundAnchoring.kt`

**Round view.** The main view's choice of what to show: all rounds, one round, the coroutines
in no round, or those whose round is unknown.
`frontend/src/lib/round-view.ts`, `frontend/src/components/workspace/RoundBar.tsx`

**Summary table.** Durable per-coroutine summaries kept next to the event store, so health still
works after old events are trimmed.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/SummaryTable.kt`

**Health.** What the server derives about a session's problems: failures and possibly blocked
coroutines, or "not evaluated" with a reason. Served at `GET /api/sessions/{id}/health`.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/SessionHealthDerivation.kt`

**Possibly blocked.** A coroutine last seen running for longer than 10 seconds (app clock). Not
evaluated for demos and replay.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/PossiblyBlockedIncidents.kt`

**Failure incident.** A failed round, or a failed coroutine in no round.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/FailureIncidents.kt`

**Long-lived.** An observation, not a problem: coroutines that stay alive a long time. The
Problems tab lists them below the problems.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/health/HealthParts.kt`

**Checks.** The validators (hierarchy, lifecycle, structured concurrency, sync, timing) run over a
session's events. The page shows them in the Checks dialog; the CLI runs the same ones.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/checksystem`,
`frontend/src/components/workspace/ChecksModal.tsx`

**Anti-pattern.** A known coroutine mistake the detector finds in the events, with a severity.
`backend/coroutine-viz-core/src/main/kotlin/com/jh/proj/coroutineviz/checksystem/AntiPatternDetector.kt`

## Demos and learning

**Scenario / demo.** Coroutine code that runs inside the server to show one idea. Demos are
grouped (Real life, Basics, Channels, Flow, Patterns, Sync).
`backend/src/main/kotlin/com/jh/proj/coroutineviz/scenarios`,
`backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/DemoCatalog.kt`

**demoId.** The demo a session was created for. "Run again" uses it to start a new session for
the same demo. `frontend/src/hooks/use-start-demo.ts`

**Gallery.** The page that lists demos with a "How it works" guide and the common mistakes.
`frontend/src/routes/gallery/index.tsx`, `frontend/src/content/gallery/guides.ts`

**will-see.** For each demo, the coroutines (label, state, depth) the user should see. A backend
test checks it against real runs. `frontend/src/content/gallery/will-see.json`

**Story mode / story anchor.** Learn steps through a demo's guide. Each chapter is anchored to one
event (kind, coroutine label, occurrence), and Reveal moves the page to it.
`frontend/src/content/gallery/story-anchors.ts`, `frontend/src/lib/story.ts`

**Fidelity rung.** How much vizcore can show, by how much the user changed their code: demo,
attached, instrumented. `frontend/src/lib/fidelity-rung.ts`

## The session page

**Tree.** The default main view (the upper area of the session page, rendered by
`frontend/src/components/SessionWorkspace.tsx`). It is the coroutine graph: one card per
coroutine, children under parents. `frontend/src/components/CoroutineTreeGraph.tsx`

**Timeline.** One row per coroutine over time, with lanes for lock and permit holders.
`frontend/src/components/workspace/timeline/TimelineView.tsx`

**Dock.** The resizable panel under the main view. It can be folded to its tab row or hidden by
Maximise. `frontend/src/components/workspace/SessionDock.tsx`, `frontend/src/lib/dock-layout.ts`

**Dock tabs.** Five tabs, one per question: Problems (what is wrong?), Inspector (what is this
coroutine?), Evidence (what did the resources do?), Events (what exactly happened?), Learn (how
do I read this?). `frontend/src/components/workspace/DockTabs.tsx`

**Dock parts (Part 1 to Part 10).** The ten PRs that built the dock page, from "Quick wins" to
"Timeline". Code comments cite them, such as "Part 8".
`docs/superpowers/specs/2026-11-05-session-dock-design.md`

**Selection.** The one coroutine, group or resource the page has selected. Every part reads it.
`frontend/src/lib/selection.ts`

**Moment / atSeq.** The point in time the page shows outside the live view: the replay cursor or
a shared link's cut. Server reads take `atSeq` to match it.
`frontend/src/hooks/use-moment.ts`, `backend/src/main/kotlin/com/jh/proj/coroutineviz/routes/ViewBinding.kt`

**Replay.** Stepping through a session's stored events with play, step and a time slider.
`frontend/src/hooks/use-replay.ts`

**Look.** One of four visual styles of the session page: Classic, A (compact), B (calm), C (bold).
Picked with `?look=`. Every new UI must work in all four. `frontend/src/looks/registry.ts`.
A look slot is a piece of layout a look may replace (`frontend/src/looks/types.ts`). A
`data-look-part` attribute marks markup that per-look CSS may style.

**Look experiment.** An opt-in, anonymous comparison of the looks, off by default
(`LOOK_EXPERIMENT_ENABLED`). `backend/src/main/kotlin/com/jh/proj/coroutineviz/experiment`,
`docs/guides/look-experiment.md`

## Running and sharing

**Memory mode.** The default storage: sessions live in the server process and are gone when it
stops. `storage.type=database` keeps them in H2 or PostgreSQL.
`backend/src/main/resources/application.yaml`

**Share / share token.** A read-only link to a session, served at `/api/shared/{token}`. Needs
database storage. `backend/src/main/kotlin/com/jh/proj/coroutineviz/share/ShareService.kt`

**Public demo mode.** A server mode where visitors can only watch and run the built-in demos, one
run per visitor session (`PUBLIC_DEMO_MODE`).
`backend/src/main/kotlin/com/jh/proj/coroutineviz/PublicDemo.kt`

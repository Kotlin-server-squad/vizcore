# Architecture decision records

Each file here records one decision: the context, what was decided and what follows from it.
Read the records that touch your change before you change the event model, the session API,
storage or the build. The words they use are explained in [GLOSSARY.md](../../GLOSSARY.md).

## How to add one

1. Take the next free number and add a file named `NNN-short-title.md` to this folder.
2. Give it a title line `# ADR-NNN: Title`, then the sections Context, Decision and
   Consequences.
3. Add a status line that starts with `**Status:** ` and says `Proposed`, `Accepted` or
   `Superseded by ADR-NNN`.
4. Name the evidence: the files, PRs or issues that show the decision.
5. List it in the table below, in number order.

To replace a decision, write a new record and set the old one's status to
`Superseded by ADR-NNN`. Do not delete old records.

## Records

The status is the one written in each file. Number 028 is not used.

| File | Title | Status |
|---|---|---|
| [001-monorepo-architecture.md](001-monorepo-architecture.md) | Monorepo Architecture | Accepted |
| [002-shared-api-contract.md](002-shared-api-contract.md) | Shared API Contract via OpenAPI | Accepted |
| [003-test-strategy.md](003-test-strategy.md) | Test Strategy | Accepted |
| [004-ci-cd-pipeline.md](004-ci-cd-pipeline.md) | CI/CD Pipeline | Accepted |
| [005-docker-development.md](005-docker-development.md) | Docker Development Environment | Accepted |
| [006-pr-consolidation.md](006-pr-consolidation.md) | PR Consolidation Strategy | Accepted |
| [007-frontend-visualization-expansion.md](007-frontend-visualization-expansion.md) | Frontend Visualization Expansion | Accepted |
| [008-shared-types-migration.md](008-shared-types-migration.md) | Frontend Migration to Shared Types | Accepted |
| [009-deployment-strategy.md](009-deployment-strategy.md) | Deployment Strategy | Accepted |
| [010-intellij-plugin-architecture.md](010-intellij-plugin-architecture.md) | IntelliJ Plugin Architecture | Proposed |
| [011-animation-system-design.md](011-animation-system-design.md) | Animation System Design | Accepted |
| [012-validation-engine-architecture.md](012-validation-engine-architecture.md) | Validation Engine Architecture | Accepted |
| [013-core-library-extraction.md](013-core-library-extraction.md) | Core Library Extraction | Accepted |
| [014-plugin-communication-protocol.md](014-plugin-communication-protocol.md) | Plugin Communication Protocol | Accepted |
| [015-persistence-strategy.md](015-persistence-strategy.md) | Persistence Strategy | Accepted |
| [016-authentication-architecture.md](016-authentication-architecture.md) | Authentication Architecture | Accepted |
| [017-replay-engine-design.md](017-replay-engine-design.md) | Replay Engine Design | Accepted |
| [018-export-system-design.md](018-export-system-design.md) | Export System Design | Accepted |
| [019-session-sharing.md](019-session-sharing.md) | Session Sharing | Accepted |
| [020-performance-scaling.md](020-performance-scaling.md) | Performance Scaling | Accepted |
| [021-sdk-distribution.md](021-sdk-distribution.md) | SDK Distribution | Accepted |
| [022-frontend-testing-strategy.md](022-frontend-testing-strategy.md) | Frontend Testing Strategy | Accepted |
| [023-code-quality-tooling.md](023-code-quality-tooling.md) | Code Quality Tooling (ktlint + detekt) | Accepted |
| [024-animation-color-system.md](024-animation-color-system.md) | Animation Color System | Accepted |
| [025-flow-particle-animation.md](025-flow-particle-animation.md) | Flow Particle Path Animation | Accepted |
| [026-micro-interactions-patterns.md](026-micro-interactions-patterns.md) | Micro-interactions, Pattern Animations, Thread Lanes | Accepted |
| [027-animation-performance-replay.md](027-animation-performance-replay.md) | Animation Performance and Replay Integration | Accepted |
| [029-production-hardening.md](029-production-hardening.md) | Production Hardening | Accepted |
| [030-observability-opentelemetry.md](030-observability-opentelemetry.md) | Observability — OpenTelemetry / OTLP | Accepted |
| [031-agent-harness.md](031-agent-harness.md) | Agent harness, as in flowwave | Proposed |

ADR-010 and ADR-014 describe the IntelliJ plugin, which is postponed (#130) and not part of the
default build.

## Decisions recorded elsewhere

Decisions about the agent harness: its shape is ADR-031. Smaller ones (provenance with git-ai, browser tests, `.planning/` staying
local, the pinned git-ai CI workflow) are in the Decisions table of
[docs/ai-native/roadmap.md](../ai-native/roadmap.md). Design decisions for each part of the
session page are in the specs under `docs/superpowers/specs`.

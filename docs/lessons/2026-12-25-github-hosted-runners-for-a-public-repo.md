---
id: L-20261225-github-hosted-runners-for-a-public-repo
date: 2026-12-25
type: deviation
status: resolved
area: ci
tags: [ci, runners, onboarding, kit-rule]
weight: normal
promoted_to: "docs/adr/031-agent-harness.md (Deviations)"
decided_by: "Jiri (picked 'GitHub-hosted (Recommended)' in the onboarding questions)"
cost: ""
evidence: ["docs/adr/031-agent-harness.md", ".github/workflows/gate.yml", "onboard inspector: Kotlin-server-squad has 0 self-hosted runners"]
---

# The kit's CI rule (homelab runners) does not fit vizcore: GitHub-hosted runners instead

## What happened

The onboarding check against flowwave found that the kit's rule 2 (CI runs on the homelab pools)
cannot apply: vizcore is a public repository in the Kotlin-server-squad organisation, which has no
self-hosted runners, and the homelab pools serve only the kit's own organisation.

## Why it mattered

Copying flowwave's workflows as they are (`runs-on: homelab-ci`) would leave every job queued forever,
and the gate would never report.

## How we resolved it

Jiri chose GitHub-hosted runners (public repositories get free minutes). The new gate jobs run on
`ubuntu-24.04` and still download their tools at a fixed version with a checked sha256, as on the
homelab. The deviation is written in ADR-031.

## What we learned

- When a project lives outside the kit's organisation, check its runners before copying workflows —
  because a `runs-on` label nobody serves fails silently: the job waits, it never errors.

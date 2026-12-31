---
id: L-20261231-pnpm-registry-timeouts-on-shared-machine
date: 2026-12-31
type: incident
status: resolved
area: frontend-deps
tags: [frontend-deps, pnpm, network, shared-machine]
weight: normal
promoted_to: ""
decided_by: "Claude (mechanical): rerun with a lower network concurrency, no plan change"
cost: "two pnpm add runs lost, about 15 minutes"
evidence: ["VZ-01 step 19 build (commit f76eb2c4)", "vizcore-autonomous/AUTONOMOUS-STATE.md step 19 notes"]
---

# pnpm add timed out against registry.npmjs.org under its default network concurrency

## What happened

Step 19 of the VZ-01 dependency run raised 19 frontend packages with `pnpm add`. On the shared
machine (load average about 5 to 25), two runs died after 420 to 480 s with ETIMEDOUT and ECONNRESET
from registry.npmjs.org. Nothing was wrong with the versions asked for.

## Why it mattered

Each failed run cost about eight minutes and left no lockfile, so the step could not get past build.
Retrying the same command would have failed the same way.

## How we resolved it

Rerunning with `--network-concurrency=6` finished in about 6 minutes. The step's Check, which ends with
`scripts/verify.sh --full`, then passed (`pnpm install --frozen-lockfile` included).

## What we learned

- When pnpm gets ETIMEDOUT or ECONNRESET from the registry on the shared machine, rerun with
  `--network-concurrency=6` before anything else. It caps the open sockets the registry and the busy
  network have to carry, and the default (16) is what timed out.
- Run long installs with a `timeout` and the output in a log file you tail, so a stalled fetch shows up
  in minutes, not at the end of a 10-minute run.

---
id: L-20261206-four-frontend-tests-fail-under-load
date: 2026-12-06
type: bug
status: open
area: frontend-tests
tags: [frontend-tests, flaky, wall-clock, verify]
weight: high
promoted_to: ""
decided_by: "Claude (mechanical): recorded, no retry added"
cost: "one false FAIL of scripts/verify.sh"
evidence: ["PR #340", "docs/ai-native/roadmap.md (Lesson 4)"]
---

# Four frontend tests fail when the machine is busy: they measure wall-clock time

## What happened

The first real `scripts/verify.sh` run (Lesson 3, PR #340) failed four frontend tests while the laptop
had a load average near 300 on 10 cores (another project's Vitest and the Docker VM ran at the same time):

- CoroutineTreeGraph "can fit a very broad tree" (timed out after 6075 ms)
- CoroutineTreeGraph "zooms by a factor per Ctrl + wheel notch" (8520 ms)
- round-view "stays fast…" (659 ms against a limit of 500 ms)
- a-compact look "every rule of the look matches…" (timed out)

Run alone, all four passed.

## Why it mattered

A check that fails for reasons outside the change teaches people and agents to ignore red, or to "fix"
it with a retry or a longer timeout, which hides real slowness.

## How we resolved it

Not yet. No retry was added to verify.sh on purpose; the harness guard in CI now blocks new retries,
sleeps and longer timeouts in tests. The four tests are the starting list for Lesson 4.

## What we learned

- When a test fails only under load, make it independent of wall-clock time (fake timers, a measured
  budget relative to a baseline, or a separate performance job) — because a retry turns a real slowdown
  into a pass.

## Open follow-ups

- Lesson 4 (owner of the teaching track): rewrite or quarantine the four tests.

## Recurred 2026-12-25

The pre-push hook's `verify.sh --full` failed three times on `round-view` "stays fast when the deepest
coroutines sort first" (585 ms, 526 ms, 771 ms against 500 ms) while pushing #341, at load averages 139,
26 and 16 (the last with my own pre-commit verify running beside it). Alone the file passed 3 of 3; the
push passed once nothing else of mine ran. No `--no-verify`, no change to the test. Each push now cost a
retry: VZ-01 step 1 is what removes it.

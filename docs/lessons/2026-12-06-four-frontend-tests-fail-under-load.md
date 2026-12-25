---
id: L-20261206-four-frontend-tests-fail-under-load
date: 2026-12-06
type: bug
status: resolved
area: frontend-tests
tags: [frontend-tests, flaky, wall-clock, verify]
weight: high
promoted_to: ""
decided_by: "Claude (mechanical): recorded, no retry added; fix by the approved VZ-01 plan (steps 14-17)"
cost: "one false FAIL of scripts/verify.sh, three failed pre-push runs"
evidence: ["PR #340", "docs/ai-native/roadmap.md (Lesson 4)", "PR #342", "PR #343", "PR #344", "VZ-01 step 17 PR (three runs under load)"]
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

VZ-01 (steps 14-16) took the stopwatch out of one test and made the other three much cheaper, with no
retries, sleeps or longer timeouts:

- round-view "stays fast…" (PR #342) counts every property read and Map/Set lookup on a 2 000-long
  chain (cap 50) against a bound, and checks that twice the chain is at most 2.5x the work.
- CoroutineTreeGraph fit and zoom tests (PR #343) render 100 cards into a 120 px canvas (the same
  ~0.0037 scale as 1 000 cards in 1 200 px): ~120 ms instead of ~1 s. The component did not change.
- Look A "every rule of the look matches…" (PR #344) renders a small attached app, not 200+ cards.

Proof (step 17, 2026-12-25): one `yes` per core on the 10-core laptop, other projects running too, then
`cd frontend && pnpm vitest run --testTimeout=3000` three times in a row. All exited 0 with 200 files and
2096 tests passed:

| run | load avg before (1/5/15 min) | load avg after | duration |
|---|---|---|---|
| baseline, no `yes` | 8.44 18.61 19.93 | 23.21 20.87 20.68 | 46.24 s |
| 1 | 55.65 28.85 23.57 | 172.79 70.73 39.89 | 73.35 s |
| 2 | 172.79 70.73 39.89 | 211.17 101.81 54.21 | 78.22 s |
| 3 | 211.17 101.81 54.21 | 256.74 139.37 72.22 | 71.53 s |

## What we learned

- When a test fails only under load, make it independent of wall-clock time (fake timers, a measured
  budget relative to a baseline, or a separate performance job) — because a retry turns a real slowdown
  into a pass.

## Recurred 2026-12-25

The pre-push hook's `verify.sh --full` failed three times on `round-view` "stays fast when the deepest
coroutines sort first" (585 ms, 526 ms, 771 ms against 500 ms) while pushing #341, at load averages 139,
26 and 16 (the last with my own pre-commit verify running beside it). Alone the file passed 3 of 3; the
push passed once nothing else of mine ran. No `--no-verify`, no change to the test. Each push now cost a
retry: VZ-01 step 1 is what removes it (done in PR #342).

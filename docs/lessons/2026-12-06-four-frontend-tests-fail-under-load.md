---
id: L-20261206-four-frontend-tests-fail-under-load
date: 2026-12-06
type: bug
status: resolved
area: frontend-tests
tags: [frontend-tests, flaky, wall-clock, verify]
weight: high
promoted_to: ""
decided_by: "Claude (mechanical): recorded, no retry added"
cost: "one false FAIL of scripts/verify.sh"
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

VZ-01 (steps 14-16) made each test independent of wall-clock time, without retries, sleeps or longer
timeouts:

- round-view "stays fast…" (PR #342) counts reads of `parentId` on a 4 000-long chain against a bound,
  and checks that twice the chain costs at most 2.5x the reads, instead of timing a 20 000-long chain
  against 500 ms. No `performance.now` is left in the file.
- CoroutineTreeGraph "can fit a very broad tree" and "zooms by a factor per Ctrl + wheel notch"
  (PR #343) render 100 cards into a 120 px canvas, the same ~0.0037 fitted scale as 1 000 cards in
  1 200 px, and run in ~110-130 ms instead of ~1 s. The component did not change: its cost is linear
  in the cards.
- Look A "every rule of the look matches something on the page" (PR #344) renders a small attached app
  (a 6-member round, the note from `summaryOnlyCount`) instead of 200+ cards that only pushed the
  session past the node cap.

Proof (step 17, 2026-12-25): one `yes` per core on a 10-core laptop, other projects' work running too,
then `cd frontend && pnpm vitest run --testTimeout=3000` three times in a row. All three exited 0:

| run | load avg before (1/5/15 min) | load avg after | result | duration |
|---|---|---|---|---|
| unloaded baseline | 8.44 18.61 19.93 | 23.21 20.87 20.68 | 200 files, 2096 tests passed | 46.24 s |
| 1 | 55.65 28.85 23.57 | 172.79 70.73 39.89 | 200 files, 2096 tests passed | 73.35 s |
| 2 | 172.79 70.73 39.89 | 211.17 101.81 54.21 | 200 files, 2096 tests passed | 78.22 s |
| 3 | 211.17 101.81 54.21 | 256.74 139.37 72.22 | 200 files, 2096 tests passed | 71.53 s |

The load during the runs (up to 256 on 10 cores) is close to the ~300 of the first failure.

## What we learned

- When a test fails only under load, make it independent of wall-clock time (fake timers, a measured
  budget relative to a baseline, or a separate performance job) — because a retry turns a real slowdown
  into a pass.

## Open follow-ups

None.

## Recurred 2026-12-25

The pre-push hook's `verify.sh --full` failed three times on `round-view` "stays fast when the deepest
coroutines sort first" (585 ms, 526 ms, 771 ms against 500 ms) while pushing #341, at load averages 139,
26 and 16 (the last with my own pre-commit verify running beside it). Alone the file passed 3 of 3; the
push passed once nothing else of mine ran. No `--no-verify`, no change to the test. Each push now cost a
retry: VZ-01 step 1 is what removes it.

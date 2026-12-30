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

## Recurred 2026-12-29

`SessionWorkspace.request-budget.test.tsx` "stream ON with a busy stream" ran over 30 s at load 54
on 2026-12-29, and the tests after it in the file then failed too. Its `{ timeout: 30_000 }` hid how
slow it was. Alone it took about 1.6 to 2.6 s. The test was not measuring wall time; it was simply
expensive. It ran 300 `act()` rounds, one per fake second, and React rendered the whole
SessionWorkspace again on every event (a Profiler counted 320 commits in five fake minutes, 5-8 ms of
CPU each in dev-mode React on jsdom).

What changed (VZ-02 step 1, plan step 18 as amended by Jiri on 2026-12-30, option A: 2 000 ms per
test in the Check):

- A fake `setInterval(1000)` emits the events, the `act()` rounds are 15 s long, and each stream test
  asserts that it emitted exactly 300 events. The file sets no timeout of its own any more.
- `RoundBar` renders its up to 200 round `<option>`s only when one of them, or the problem group's
  label, changes (a `memo` child that compares them by content). A real live workspace saves the same
  work: one re-render of the round list per event.
- Claude's own choice, which the amended plan did not make (it follows the file's rule "only purely
  visual children are stubbed"; reverse it by deleting the `vi.mock` line): the dock's `LearnPanel`
  is stubbed. It uses no query hook and only draws what the workspace hands it.
- `EvidencePanels` was stubbed too in the first build, because the request counts per endpoint were
  the same with and without it. The code review before the PR found that `DispatcherOverview` inside
  it reads `/threads` (`useThreadLanesByDispatcher`), so the stub broke the file's rule and would hide
  a future poll there. The stub was removed before the PR. Equal request counts today do not prove
  that a child cannot issue requests; read its hooks before you stub it.

Before and after, alternating runs of the old and the new file at load 97-102. The values are
wall time / process CPU in ms, from the second of two runs:

| test | phase | before | after |
|---|---|---|---|
| busy stream | render and first load | 95 / 100 | 65 / 99 |
| busy stream | round list to 200 (3x "more") | 98 / 112 | 70 / 86 |
| busy stream | five measured minutes | 1 986 / 2 192 | 627 / 770 |
| busy stream | assertions | 5 / 1 | 1 to 201 / 1 |
| selected coroutine | render and first load | 96 / 58 | 41 / 59 |
| selected coroutine | List and Inspect | 51 / 69 | 38 / 52 |
| selected coroutine | five measured minutes | 2 614 / 2 166 | 886 / 759 |

The "after" column was measured with `EvidencePanels` still stubbed. Without that stub (the final
file), whole stream tests took 670 to 870 ms of wall time at load 45-50, against 490 to 550 ms with it.

Five minutes of events now cost about 0.75 s of CPU instead of 2.1 s. In wall time a test still takes
0.6 to 4.5 s at load 70-120 on the 10-core laptop, depending on what else runs. An induced regression
(the stream refresh window cut from 5 s to 1 s) fails "busy stream" with "expected 189.4 to be less
than or equal to 46".

- When a test is slow because it renders a lot, count its renders before you shorten anything. One
  `act()` round per fake second multiplies every render the page does. A test that keeps the whole
  page can only cut the rounds and the purely visual work. Under heavy load, a per-test wall-time
  limit will still trip.

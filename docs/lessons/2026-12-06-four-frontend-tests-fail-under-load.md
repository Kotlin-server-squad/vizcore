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

Before and after, the final file (`EvidencePanels` real), old and new file run alternately twice at
load 19-23 (the review of round 1 asked for the final configuration and every phase; the first table
had been measured with `EvidencePanels` stubbed). Wall time / process CPU in ms, from the second
run:

| test | phase | before | after |
|---|---|---|---|
| busy stream | render and first load | 64 / 84 | 56 / 77 |
| busy stream | round list to 200 (3x "more") | 64 / 87 | 57 / 72 |
| busy stream | settle (15 s) | 8 / 12 | 11 / 18 |
| busy stream | five measured minutes | 1 111 / 1 577 | 535 / 783 |
| busy stream | assertions | 1 / 1 | 1 / 1 |
| selected coroutine | render and first load | 33 / 44 | 30 / 43 |
| selected coroutine | List and Inspect | 34 / 43 | 41 / 56 |
| selected coroutine | settle (15 s) | 7 / 13 | 4 / 4 |
| selected coroutine | five measured minutes | 1 409 / 1 602 | 717 / 830 |
| selected coroutine | assertions | 0 / 0 | 0 / 0 |

The first run gave the same picture (five minutes: 1 202 and 1 639 ms before, 542 and 698 ms after).
Five minutes of events now cost about 0.8 s of CPU instead of 1.6 to 2 s. The step's Check passed at
load 45-50 with the stream tests at 732 and 819 ms.

Under heavier load the limit trips. Single runs took up to 4.5 s at load 70-120 on the 10-core
laptop, and with 48 busy processes beside it (load 120-180) both stream tests ran past Vitest's
5 s default and the tests after them in the file failed too. A test that renders the whole workspace
for 0.8 s of CPU cannot finish in 2 s of wall time when the machine is oversubscribed five times over;
going further needed `SessionWorkspace.tsx` itself to render less, then outside the step.

The owner then widened the step (second amendment, 2026-12-30, option B) to `SessionWorkspace.tsx`.
It now renders less per event: the main view (`CoroutineCanvas`, with the round bar and the state
bar inside it) is a `memo`, and everything it is given keeps its identity while what it shows is the
same (handlers through a stable `useHandler`, the activity lines kept while every line reads the
same, the round bar, the notes and the timeline built in `useMemo`, one empty round list before the
first read). The session summary is built only when its numbers change. A hidden Problems or
Evidence panel is not drawn again until its tab is picked; it stays mounted, so its reads stay
subscribed (#124). Learn is left out: the code review found that its story's "Show chapters as the
run reaches them" passes chapters while the tab is hidden, and a frozen panel would stall it once
the live buffer shed the chapter's event. The Inspector still re-renders on each event of its coroutine, because
its timeline throttle reads that. `SessionWorkspace.render-cut.test.tsx` pins it: ten events that
change nothing shown re-render neither the main view nor the summary (red before the change:
"expected 10 to be +0"), an event does not re-render the hidden Evidence panel (red: "expected 1 to
be +0"), and an event that changes an activity line, a new snapshot, and picking the Evidence tab
still reach the page.

React's Profiler, five fake minutes in each stream test: 172 commits cost 560 and 604 ms before,
about 420 and 375 ms after; the main view rendered 172 times before and 6 after, the summary 172
times before and once after. Old and new `SessionWorkspace.tsx` run alternately three times, the
two stream tests in ms:

| load | before (busy, selected) | after (busy, selected) |
|---|---|---|
| 23-32 (other runs on the laptop) | 634-718, 812-815 | 491-520, 511-582 |
| 48-184 (24 busy processes added) | 4 147-4 357, 4 865-5 025 | 3 268-3 980, 3 418-3 773 |

One "before" run at load 146 also failed four later tests in the file; no "after" run failed a test.
The cut is about a quarter of the wall time. At load 80 and above on the 10-core laptop the two tests
still take over 2 s: what is left is the header and the Inspector (they show every event), the
query hooks in the workspace itself, and the test's own timers.

An induced regression (the stream refresh window cut from 5 s to 1 s) fails "busy stream" with
"expected 189.4 to be less than or equal to 46". A new test renders the `Inspector` alone with one
update per fake second, so its 10 s timeline throttle is checked whatever the workspace's render
cadence: at 9.9 s it fails with "expected 6.2 to be less than or equal to 6" (so does the workspace
test).

- When a test is slow because it renders a lot, count its renders before you shorten anything. One
  `act()` round per fake second multiplies every render the page does. A test that keeps the whole
  page can only cut the rounds and the purely visual work. Under heavy load, a per-test wall-time
  limit will still trip.

Review round 2 (2026-12-30) rejected the step on two counts. The owner accepted the first as a known
limit: at load 80 and above the two stream tests take 3.3-4.0 s, under Vitest's 5 s default but over
the Check's 2 s. The second was a weak guard test: the hidden-Learn test rendered no demo, so the page
built no story and the test passed even with the story removed from `LearnPanel`. It now opens the
cancellation demo, turns on "Show chapters as the run reaches them", hides Learn, emits the first
chapter's moment and drops it from the live list, then opens Learn and asserts the chapter was
recorded. It fails both with the story removed and with Learn frozen.

- A guard test for "this keeps working while hidden" has to fail when the thing it guards is gone.
  Run it red against a removal, not only against the change it was written for.

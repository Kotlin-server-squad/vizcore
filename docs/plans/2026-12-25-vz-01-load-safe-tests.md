# VZ-01: Frontend tests that do not depend on the machine's load. Implementation plan

> **For agentic workers:** the autonomous kit executes this plan one step per PR. Steps have one
> checkbox and no implementation code: write or change the test first.

Proposed on 2026-12-25 as vizcore's first phase in the kit (Lesson 4 of `docs/ai-native/roadmap.md`).
The owner approves the plan by merging it.

**Review gate:** decision

**Goal:** `scripts/verify.sh --full` gives the same answer on a busy machine as on an idle one. Four
frontend tests failed under load and passed alone (`docs/lessons/2026-12-06-four-frontend-tests-fail-under-load.md`).

**Gate check:** `scripts/verify.sh --full`

**Out of scope:** backend tests, new features, the look experiment, any change to `scripts/` or `.github/`.

## Ground rules (settled)

1. **No retries, sleeps or longer timeouts.** The harness guard blocks them; they hide real slowness.
2. **Keep what each test proves.** A test may get a smaller input, fake timers or a count of operations
   instead of milliseconds, but it must still fail on the bug it was written for. Say in the PR how you
   checked that (break the code, see red, restore).
3. **Speed is proven with margin.** Each Check runs the test file with a test timeout well under the
   default (5 s), so a test that only just passes on an idle machine fails here.

## Before the launch

- The onboarding pull request (`chore/harness-onboarding`, ADR-031) is merged.

## 1. round-view: "stays fast" without a stopwatch

**Done when:** "stays fast when the deepest coroutines sort first" in `frontend/src/lib/round-view.test.ts`
no longer reads `performance.now()`; it bounds the work done (for example a count of comparisons or
visited nodes on a large input, kept near linear), and it fails against the quadratic version it guards.

**Check:** `cd frontend && pnpm vitest run src/lib/round-view.test.ts --testTimeout=1000 && ! grep -n 'performance.now' src/lib/round-view.test.ts`
**Scope:** `frontend/src/lib/round-view.ts`, `frontend/src/lib/round-view.test.ts`
**Risk:** low

- [ ] Test changed, shown red against the slow version, code, green, then the Check.

## 2. CoroutineTreeGraph: fitting and zooming tests that finish quickly

**Done when:** "can fit a very broad tree, however small that makes it" and "zooms by a factor per Ctrl +
wheel notch, even from a very small fitted scale" in `frontend/src/components/CoroutineTreeGraph.test.tsx`
each finish in well under a second. Find where the time goes first (a profile or timing per phase in the
PR text); then shrink the rendered input or test the fitting maths directly, keeping the very small scale
both tests are about.

**Check:** `cd frontend && pnpm vitest run src/components/CoroutineTreeGraph.test.tsx --testTimeout=1500`
**Scope:** `frontend/src/components/CoroutineTreeGraph.tsx`, `frontend/src/components/CoroutineTreeGraph.test.tsx`
**Risk:** med

- [ ] Measure, change the tests (and the code if the slowness is real), then the Check.

## 3. Look A: the rule-matching test without a timeout race

**Done when:** "every rule of the look matches something on the page" in
`frontend/src/looks/a-compact/look.test.ts` finishes in well under a second and still fails when a
`data-look-part` hook is renamed (shown in the PR).

**Check:** `cd frontend && pnpm vitest run src/looks/a-compact/look.test.ts --testTimeout=1500`
**Scope:** `frontend/src/looks/a-compact/look.test.ts`, `frontend/src/looks/`
**Risk:** med

- [ ] Measure, change the test, show it red on a renamed hook, then the Check.

## 4. Proof under load

**Done when:** the whole frontend suite passes three times in a row while the machine is loaded on
purpose (every core busy), and the PR shows the three runs.

**Check:** `cd frontend && pnpm vitest run --testTimeout=3000`
**Scope:** `docs/lessons/2026-12-06-four-frontend-tests-fail-under-load.md`, `docs/lessons/INDEX.md`, `docs/lessons/READ-FIRST.md`
**Risk:** low

- [ ] Run, record the result in the lesson (status `resolved`), regenerate the lessons index.

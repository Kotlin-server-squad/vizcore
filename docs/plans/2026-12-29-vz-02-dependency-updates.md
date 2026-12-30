# VZ-02: Dependency updates the gate can check. Implementation plan

> **For agentic workers:** the autonomous kit executes this plan one step per PR. Steps have one
> checkbox and no implementation code.

Proposed on 2026-12-29 by claude-opus-5-5 from the 26 open Dependabot pull requests. The owner chose
the scope on 2026-12-29 ("1, 2, 3, 5 + I do 4") and approves the plan by merging it. Step 1 was added
on 2026-12-30 on Claude's recommendation, after a request-budget test timed out under load while this
plan was pushed; the owner approves it with the rest by merging.

**Review gate:** decision

**Goal:** the request-budget tests no longer fail on a busy machine; then the minor and patch updates, Kotlin 2.4 and three test-tool majors are on `main`, each one
through the gate. Dependabot closes its own pull requests once `main` has the versions.

**Gate check:** `scripts/verify.sh --full`

**Out of scope:**
- GitHub Actions bumps, Ktor 3.6, the server's logback and shadow: they change protected files
  (`.github/`, `backend/gradle.properties`, `backend/settings.gradle.kts`). The owner merges
  Dependabot's own pull requests with the `harness-change` label and changes `gradle.properties`.
- TypeScript 7, Vite 8, Tailwind 4, HeroUI 3, Flyway 13, HikariCP 7, `@hookform/resolvers` 7, jsdom 30+: each one
  changes code or design, and each gets its own plan later.
- `intellij-plugin/` and `examples/`: they have their own CI, which `scripts/verify.sh` does not run.

## Ground rules (settled)

1. **Fresh from `main`.** The Dependabot branches are months old. Change the versions on `main` in
   one commit per step; do not merge or cherry-pick a Dependabot branch.
2. **The versions below are the newest on 2026-12-29.** Take exactly those. If one does not build,
   stop and say which, instead of picking another version.
3. **A protected file never changes.** When a step needs a change in `scripts/protected-paths.txt`
   territory (`vitest.config.*`, `tsconfig*.json`, `eslint.config.*`, `backend/gradle.properties`, a
   lint baseline), stop and name the line for the owner.
4. **No suppressions, no skipped tests, no retries, no sleeps, no longer timeouts.** A new lint finding or a test that now fails is
   fixed in code, or the step stops.
5. **Size.** The lockfile counts toward the changed lines. A step over 600 lines gets a second
   reviewer; that is expected for steps 2 and 5 and is not a reason to split them.

6. **Installed, not only declared.** Each frontend dependency step's Check runs `pnpm install --frozen-lockfile` and
   reads the version from `node_modules`, so the lockfile and the install both have to match.
7. **Test inventory.** The harness guard in CI already fails a PR that deletes or skips a test.

## 1. Request-budget tests that finish quickly

**Done when:** "stream ON with a busy stream" and "stream ON with a selected coroutine that keeps
getting events" in `frontend/src/components/SessionWorkspace.request-budget.test.tsx` each take under
300 ms alone (today about 1.6 to 2.6 s; over 30 s at load 54 on 2026-12-29, and the tests after it
then failed too). The Check allows each of the six tests 1 000 ms, as headroom for a busy machine.

- Find where the time goes first. The PR text gives, before and after, the time of each phase of the
  two tests (render and first load, the round-list setup, the five measured minutes, the assertions).
- What the tests measure stays. No existing `expect(` line is changed or removed (new ones may be
  added): that keeps every request bound, the `limit=200` reads, the zero-request tests, the single
  history load and the single stream. The two tests still measure five fake minutes with one event
  per fake second, and each asserts that it emitted exactly 300 events, with `.toBe(300)`.
- The PR text shows one induced regression failing (for example a stream refresh window of 1 s instead
  of 5 s makes "busy stream" go over 46), and that it was then undone.
- The file sets no timeout of its own any more, and the word "timeout" does not appear in it:
  `{ timeout: 30_000 }` overrides `--testTimeout`, so today the Check below would pass on the slow
  tests. The Check reads each test's measured duration from Vitest's JSON report, so a timeout
  anywhere cannot hide a slow test.
- `docs/lessons/2026-12-06-four-frontend-tests-fail-under-load.md` gets a section
  `## Recurred 2026-12-29`: what happened, what changed, timings before and after. Regenerate
  `INDEX.md` and `READ-FIRST.md` with `python3 ~/.claude/skills/lessons-log/scripts/lessons.py index .`;
  do not edit them by hand.

**Check:** `f=frontend/src/components/SessionWorkspace.request-budget.test.tsx && ! grep -qiE '\btimeout' "$f" && d=$(git diff origin/main -- "$f") && ! printf '%s\n' "$d" | grep -E '^-[^-].*expect\(' && [ "$(grep -cF '.toBe(300)' "$f")" -ge 2 ] && o=$(mktemp) && (cd frontend && pnpm vitest run "${f#frontend/}" --reporter=json --outputFile="$o" >/dev/null) && node -e 'const t=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).testResults.flatMap(x=>x.assertionResults),bad=t.filter(a=>a.status!=="passed"||!(a.duration<1000));if(t.length<6||bad.length){console.error("slow or failing:",bad.map(a=>a.title+" "+Math.round(a.duration)+" ms").join("; ")||"fewer than 6 tests");process.exit(1)}' "$o" && grep -qF '## Recurred 2026-12-29' docs/lessons/2026-12-06-four-frontend-tests-fail-under-load.md && scripts/verify.sh --full`
**Scope:** `frontend/src/components/SessionWorkspace.request-budget.test.tsx`,
`docs/lessons/2026-12-06-four-frontend-tests-fail-under-load.md`, and the generated
`docs/lessons/INDEX.md` and `docs/lessons/READ-FIRST.md`. Production code (one file under
`frontend/src/components/` or `frontend/src/hooks/`) only when the profile puts the time there and
the same cost would slow a real workspace too; say so in the PR text. Stop if the fix needs more
than that one file.
**Size:** about 40 lines
**Risk:** med

The bounds are the point of the file (#124 / #137): a faster test that measures less is a failed step.

## 2. Frontend minor and patch updates

**Done when:** these packages are installed at exactly these versions, and `frontend/package.json`
asks for them as `^<version>`: react and react-dom 19.3.1, @types/react 19.3.4, @types/react-dom
19.3.0, react-hook-form 7.94.0, react-zoom-pan-pinch 4.4.0, @tanstack/react-query 5.109.0,
@tanstack/react-router 1.172.1, @tanstack/react-router-devtools 1.167.7,
@tanstack/router-vite-plugin 1.167.53, tailwind-merge 3.7.3, globals 17.15.1,
@typescript-eslint/parser and @typescript-eslint/eslint-plugin 8.79.0, @hookform/resolvers 5.9.2,
@testing-library/react 16.3.3, @testing-library/user-event 14.6.15, autoprefixer 10.7.1,
postcss 8.5.35.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"react":"19.3.1","react-dom":"19.3.1","@types/react":"19.3.4","@types/react-dom":"19.3.0","react-hook-form":"7.94.0","react-zoom-pan-pinch":"4.4.0","@tanstack/react-query":"5.109.0","@tanstack/react-router":"1.172.1","@tanstack/react-router-devtools":"1.167.7","@tanstack/router-vite-plugin":"1.167.53","tailwind-merge":"3.7.3","globals":"17.15.1","@typescript-eslint/parser":"8.79.0","@typescript-eslint/eslint-plugin":"8.79.0","@hookform/resolvers":"5.9.2","@testing-library/react":"16.3.3","@testing-library/user-event":"14.6.15","autoprefixer":"10.7.1","postcss":"8.5.35"},bad=Object.keys(w).filter(k=>a[k]!=="^"+w[k]||require("./frontend/node_modules/"+k+"/package.json").version!==w[k]);if(bad.length){console.error("not updated:",bad.join(" "));process.exit(1)}' && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, and source or test files only where a
new type or lint rule asks for a fix (`frontend/src/**`)
**Size:** about 20 lines in `package.json`, several hundred in the lockfile
**Risk:** low

## 3. Backend minor and patch updates

**Done when:** `backend/build.gradle.kts` uses password4j 1.8.4 and the OpenTelemetry BOM 1.69.1;
JUnit is 6.1.3 in `coroutine-viz-agent` and `coroutine-viz-cli` (the other modules have it already);
the test logback in `coroutine-viz-client` and `coroutine-viz-core` is 1.6.10.

**Check:** `grep -qF 'com.password4j:password4j:1.8.4"' backend/build.gradle.kts && grep -qF 'io.opentelemetry:opentelemetry-bom:1.69.1"' backend/build.gradle.kts && grep -qF 'org.junit.jupiter:junit-jupiter:6.1.3"' backend/coroutine-viz-agent/build.gradle.kts && grep -qF 'org.junit.jupiter:junit-jupiter:6.1.3"' backend/coroutine-viz-cli/build.gradle.kts && grep -qF 'ch.qos.logback:logback-classic:1.6.10"' backend/coroutine-viz-client/build.gradle.kts && grep -qF 'ch.qos.logback:logback-classic:1.6.10"' backend/coroutine-viz-core/build.gradle.kts && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, `backend/coroutine-viz-agent/build.gradle.kts`,
`backend/coroutine-viz-cli/build.gradle.kts`, `backend/coroutine-viz-client/build.gradle.kts`,
`backend/coroutine-viz-core/build.gradle.kts`
**Size:** about 12 lines
**Risk:** low

## 4. Kotlin 2.4

**Done when:** each of the five backend build files (`backend/build.gradle.kts` and the agent, cli,
client and core modules) declares `kotlin("jvm") version "2.4.21"` and the serialization plugin
2.4.21; the agent's literal `kotlin-reflect` and `kotlin-test-junit` are 2.4.21; kotlinx-coroutines
(core, debug, test) is 1.11.0 and kotlinx-serialization-json is 1.11.0 in every backend module, as the
agent and cli have them already. The `kotlin-test-junit:$kotlin_version` lines stay: the property is
in `backend/gradle.properties`, which is protected, so the owner raises it later.

**Check:** `for f in backend/build.gradle.kts backend/coroutine-viz-agent/build.gradle.kts backend/coroutine-viz-cli/build.gradle.kts backend/coroutine-viz-client/build.gradle.kts backend/coroutine-viz-core/build.gradle.kts; do grep -qF 'kotlin("jvm") version "2.4.21"' "$f" && grep -qF 'kotlin.plugin.serialization") version "2.4.21"' "$f" || { echo "not 2.4.21: $f"; exit 1; }; done && grep -qF 'kotlin-reflect:2.4.21"' backend/coroutine-viz-agent/build.gradle.kts && grep -qF 'kotlin-test-junit:2.4.21"' backend/coroutine-viz-agent/build.gradle.kts && kx=$(git grep -hE 'kotlinx-(coroutines-[a-z]+|serialization-json):' -- 'backend/*.kts' 'backend/**/*.kts' ':!STATE.md' ':!DASHBOARD.md') && [ -n "$kx" ] && ! printf '%s\n' "$kx" | grep -vF ':1.11.0"' && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, `backend/coroutine-viz-agent/build.gradle.kts`,
`backend/coroutine-viz-cli/build.gradle.kts`, `backend/coroutine-viz-client/build.gradle.kts`,
`backend/coroutine-viz-core/build.gradle.kts`, and Kotlin sources under `backend/` only where the new
compiler or detekt asks for a fix
**Size:** about 30 lines in build files
**Risk:** med

Detekt 2.0.0-alpha.7 targets Kotlin 2.4.21. New compiler warnings can turn into detekt findings; fix
them in code, never with a suppression or a baseline entry.

## 5. Test-tool majors: Vitest 5, msw 3, jest-dom 8

**Done when:** vitest and @vitest/coverage-v8 5.1.2, msw 3.0.13 and @testing-library/jest-dom 8.0.0 are
installed at exactly those versions and `frontend/package.json` asks for them as `^<version>`; the
whole frontend suite passes. `frontend/public/mockServiceWorker.js` is a deliberate placeholder and
stays unchanged. jsdom stays on 29 (`^29.1.1`): jsdom 30 and later need Node 24.15, and the Node pin is the
owner's (`.nvmrc`, `scripts/bootstrap.sh`).

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"vitest":"5.1.2","@vitest/coverage-v8":"5.1.2","msw":"3.0.13","@testing-library/jest-dom":"8.0.0"},bad=Object.keys(w).filter(k=>a[k]!=="^"+w[k]||require("./frontend/node_modules/"+k+"/package.json").version!==w[k]);if(a.jsdom!=="^29.1.1"||!require("./frontend/node_modules/jsdom/package.json").version.startsWith("29."))bad.push("jsdom (must stay 29)");if(bad.length){console.error("not updated:",bad.join(" "));process.exit(1)}' && git diff --quiet origin/main -- frontend/public/mockServiceWorker.js && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/src/test/setup.ts`,
`frontend/src/mocks/*.ts`, `frontend/src/lib/timeline/test-agreement.ts`, and test files under
`frontend/src/` only where an API they call changed
**Size:** about 8 lines in `package.json`, several hundred in the lockfile
**Risk:** med

Stop if `frontend/vitest.config.ts` must change: it is protected. Vitest 5 accepts the locked Vite 6.4.1.

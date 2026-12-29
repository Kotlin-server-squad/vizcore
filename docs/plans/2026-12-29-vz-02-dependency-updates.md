# VZ-02: Dependency updates the gate can check. Implementation plan

> **For agentic workers:** the autonomous kit executes this plan one step per PR. Steps have one
> checkbox and no implementation code.

Proposed on 2026-12-29 by claude-opus-5-5 from the 26 open Dependabot pull requests. The owner chose
the scope on 2026-12-29 ("1, 2, 3, 5 + I do 4") and approves the plan by merging it.

**Review gate:** decision

**Goal:** the minor and patch updates, Kotlin 2.4 and the test-tool majors are on `main`, each one
through the gate. Dependabot closes its own pull requests once `main` has the versions.

**Gate check:** `scripts/verify.sh --full`

**Out of scope:**
- GitHub Actions bumps, Ktor 3.6, the server's logback and shadow: they change protected files
  (`.github/`, `backend/gradle.properties`, `backend/settings.gradle.kts`), so one separate pull
  request carries them for the owner's `harness-change` label.
- TypeScript 7, Vite 8, Tailwind 4, HeroUI 3, Flyway 13, HikariCP 7, `@hookform/resolvers` 7: each one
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
4. **No suppressions, no skipped tests, no retries.** A new lint finding or a test that now fails is
   fixed in code, or the step stops.
5. **Size.** The lockfile counts toward the changed lines. A step over 600 lines gets a second
   reviewer; that is expected for steps 1 and 4 and is not a reason to split them.

## 1. Frontend minor and patch updates

**Done when:** `frontend/package.json` asks for at least these versions, within the same major:
react and react-dom 19.3.1, @types/react 19.3.4, @types/react-dom 19.3.0, react-hook-form 7.94.0,
react-zoom-pan-pinch 4.4.0, @tanstack/react-query 5.109.0, @tanstack/react-router 1.172.1,
@tanstack/react-router-devtools 1.167.7, @tanstack/router-vite-plugin 1.167.53, tailwind-merge 3.7.3,
globals 17.15.1, @typescript-eslint/parser and @typescript-eslint/eslint-plugin 8.79.0,
@testing-library/react 16.3.3, @testing-library/user-event 14.6.15, autoprefixer 10.7.1,
postcss 8.5.35; @hookform/resolvers 5.9.2 (the newest 5.x). The lockfile matches.

**Check:** `node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"react":"19.3.1","react-dom":"19.3.1","@types/react":"19.3.4","@types/react-dom":"19.3.0","react-hook-form":"7.94.0","react-zoom-pan-pinch":"4.4.0","@tanstack/react-query":"5.109.0","@tanstack/react-router":"1.172.1","@tanstack/react-router-devtools":"1.167.7","@tanstack/router-vite-plugin":"1.167.53","tailwind-merge":"3.7.3","globals":"17.15.1","@typescript-eslint/parser":"8.79.0","@typescript-eslint/eslint-plugin":"8.79.0","@testing-library/react":"16.3.3","@testing-library/user-event":"14.6.15","autoprefixer":"10.7.1","postcss":"8.5.35","@hookform/resolvers":"5.9.2"},n=s=>String(s||"0").replace(/^[^0-9]*/,"").split(".").map(Number),bad=Object.keys(w).filter(k=>{const x=n(a[k]),y=n(w[k]);return x[0]!==y[0]||x[1]<y[1]||(x[1]===y[1]&&x[2]<y[2])});if(bad.length){console.error("not updated:",bad.join(" "));process.exit(1)}' && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, and source or test files only where a
new type or lint rule asks for a fix (`frontend/src/**`)
**Size:** about 20 lines in `package.json`, several hundred in the lockfile
**Risk:** low

## 2. Backend minor and patch updates

**Done when:** `backend/build.gradle.kts` uses password4j 1.8.4 and the OpenTelemetry BOM 1.69.1;
JUnit is 6.1.3 in every backend module; the test logback in `coroutine-viz-client` and
`coroutine-viz-core` is 1.6.10.

**Check:** `grep -q 'password4j:1.8.4"' backend/build.gradle.kts && grep -q 'opentelemetry-bom:1.69.1"' backend/build.gradle.kts && ! git grep -n 'junit-jupiter:6.1.0' -- backend ':!STATE.md' ':!DASHBOARD.md' && ! git grep -n 'logback-classic:1.6.3' -- backend ':!STATE.md' ':!DASHBOARD.md' && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, `backend/coroutine-viz-agent/build.gradle.kts`,
`backend/coroutine-viz-cli/build.gradle.kts`, `backend/coroutine-viz-client/build.gradle.kts`,
`backend/coroutine-viz-core/build.gradle.kts`
**Size:** about 12 lines
**Risk:** low

## 3. Kotlin 2.4

**Done when:** every build file under `backend/` uses Kotlin 2.4.21 (`kotlin("jvm")`, the
serialization plugin, `kotlin-reflect`, the pinned `kotlin-test-junit`); kotlinx-coroutines is 1.11.0
and kotlinx-serialization-json is at least 1.11.0 in every backend module. `backend/gradle.properties`
(`kotlin_version`) is protected and stays; the owner changes it later.

**Check:** `! git grep -nE '2\.3\.21|serialization"\) version "2\.4\.0"|kotlin-reflect:2\.4\.0|kotlin-test-junit:2\.2\.20|kotlinx-coroutines-[a-z]+:1\.10\.|kotlinx-serialization-json:1\.(9|10)\.' -- 'backend/*.kts' 'backend/**/*.kts' ':!STATE.md' ':!DASHBOARD.md' && grep -q 'kotlin("jvm") version "2.4.21"' backend/build.gradle.kts && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, `backend/coroutine-viz-agent/build.gradle.kts`,
`backend/coroutine-viz-cli/build.gradle.kts`, `backend/coroutine-viz-client/build.gradle.kts`,
`backend/coroutine-viz-core/build.gradle.kts`, and Kotlin sources under `backend/` only where the new
compiler or detekt asks for a fix
**Size:** about 30 lines in build files
**Risk:** med

New compiler warnings can turn into detekt findings.

## 4. Test-tool majors: Vitest 5, msw 3, jest-dom 8, jsdom 31

**Done when:** `frontend/package.json` asks for vitest and @vitest/coverage-v8 5.1.2, msw 3.0.13,
@testing-library/jest-dom 8.0.0 and jsdom 31.3.0, the lockfile matches, `frontend/public/mockServiceWorker.js`
is the one msw 3 generates, and the whole frontend suite passes with no test removed or skipped.

**Check:** `node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"vitest":"5.1.2","@vitest/coverage-v8":"5.1.2","msw":"3.0.13","@testing-library/jest-dom":"8.0.0","jsdom":"31.3.0"},n=s=>String(s||"0").replace(/^[^0-9]*/,"").split(".").map(Number),bad=Object.keys(w).filter(k=>{const x=n(a[k]),y=n(w[k]);return x[0]!==y[0]||x[1]<y[1]||(x[1]===y[1]&&x[2]<y[2])});if(bad.length){console.error("not updated:",bad.join(" "));process.exit(1)}' && scripts/verify.sh --full && (cd frontend && pnpm test)`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/public/mockServiceWorker.js`,
`frontend/src/test/setup.ts`, `frontend/src/mocks/*.ts`, and test files under `frontend/src/` only
where an API they call changed
**Size:** about 10 lines in `package.json`, several hundred in the lockfile, the worker file
**Risk:** med

Stop if `frontend/vitest.config.ts` must change: it is protected.

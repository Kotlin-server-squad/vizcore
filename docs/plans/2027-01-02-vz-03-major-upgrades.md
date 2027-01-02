# VZ-03: Major upgrades without HeroUI 3. Implementation plan

> **For agentic workers:** the autonomous kit executes this plan one step per PR. Steps have one
> checkbox and no implementation code.

Proposed on 2027-01-02 by claude-opus-5-5 from the open Dependabot pull requests that VZ-02 left out
(#87, #182, #188, #192), after a research pass that tried each upgrade on a scratch copy of the
repository. The owner chose the scope on 2027-01-02 ("9 steps, HeroUI 3 later"). Two of those nine
are not builder steps: the `tsconfig.json` edit is the owner's (see "Owner, before step 7") and mockito
moved out of scope (below). The owner approves the plan by merging it.

**Review gate:** decision

**Goal:** HikariCP 7, Flyway 13, jsdom 30, Vite 8 with plugin-react-swc 4, Tailwind 4 with HeroUI 2.8
and TypeScript 7 are on `main`, each one through the gate, with no visible change to the UI that
nobody chose. Dependabot closes its own pull requests once `main` has the versions.

**Gate check:** `scripts/verify.sh --full`

**Out of scope:**
- HeroUI 3 (#187): 111 files, no codemod, a new theme model and no global reduced-motion setting. It
  gets its own plan (VZ-04), starting with decisions on the four looks and on reduced motion.
- mockito 5.24 (#183): only `intellij-plugin/` uses it, which `scripts/verify.sh` does not build and
  whose CI runs only by hand (`ci-plugin.yml`, `workflow_dispatch`). The owner merges #183 or closes it.
- jsdom 31 and Flyway 13.12 and later: jsdom 31 is another major, and Flyway 13.12 changes its H2
  support; each needs its own look. This plan takes the versions the research tried.
- ESLint 10 (pnpm says ESLint 9 is no longer supported) and GitHub Actions bumps.
- `intellij-plugin/` and `examples/`: they have their own CI, which `scripts/verify.sh` does not run.

## Ground rules (settled)

1. **Fresh from `main`.** Change the versions on `main` in one commit per step; do not merge or
   cherry-pick a Dependabot branch.
2. **Exactly these versions.** They are the ones the research built and tested on 2027-01-02. If one
   does not build, stop and say which, instead of picking another version.
3. **A protected file never changes.** When a step needs a change in `scripts/protected-paths.txt`
   territory (`tsconfig*.json`, `eslint.config.*`, `vitest.config.*`, `pnpm-workspace.yaml`,
   `.nvmrc`, `backend/gradle.properties`, `backend/settings.gradle.kts`), stop and name the line for the owner.
4. **No suppressions, no skipped tests, no retries, no sleeps, no longer timeouts.** A new lint finding
   or a test that now fails is fixed in code, or the step stops.
5. **Installed, not only declared.** Each frontend step's Check runs `pnpm install --frozen-lockfile`
   and reads the version from `node_modules`.
6. **Size.** The lockfile counts toward the changed lines. A step over 600 lines gets a second
   reviewer; that is expected for step 6 and is not a reason to split it.
7. **The box has what the Checks use.** Steps 2 and 5 start the app and use the box's global
   Playwright (`NODE_PATH="$(npm root -g)"`); each picks a free port itself and never uses 3000,
   5173, 8080, 13001 or 18081.

## Owner, before step 7

TypeScript 7 rejects two lines of `frontend/tsconfig.json` and no longer loads the Node types by
itself. The research checked that this edit passes on TypeScript 5.9.3 too, so it can merge any time
before step 7 (a PR with the `harness-change` label):

```diff
     "noEmit": true,
+    "types": ["node"],
@@
-    "baseUrl": ".",
@@
-      "@/*": ["src/*"],
+      "@/*": ["./src/*"],
```

Step 7 stops if the edit is not on `main`.

## 1. HikariCP 7

**Done when:** `backend/build.gradle.kts` asks for `com.zaxxer:HikariCP:7.1.0` and the backend passes.
The release notes list no removal; `DatabaseFactory.kt` uses only `HikariConfig` setters that 7.1
keeps.

**Check:** `grep -qF 'com.zaxxer:HikariCP:7.1.0"' backend/build.gradle.kts && ! git grep -nF 'HikariCP:6.' -- 'backend/*.kts' 'backend/**/*.kts' ':!STATE.md' ':!DASHBOARD.md' && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, and `backend/src/main/kotlin/**/persistence/DatabaseFactory.kt`
only if the compiler asks for a change
**Size:** about 2 lines
**Risk:** low

## 2. Flyway 13

**Done when:** `flyway-core` and `flyway-database-postgresql` are both 13.9.0 in
`backend/build.gradle.kts`; the fat jar still carries every `META-INF/services` entry of its runtime
classpath (`verifyFatJarServiceFiles`, #123: 13.9.0 adds `flyway-database-cockroachdb` and with it
another Flyway plugin file); and the fat jar starts in database mode on a fresh H2 file, runs its
migrations (its log says "Successfully applied") and answers `/api/ready`. Both parts of this Check passed on `main` before the change (2027-01-02, in the box).

- `./gradlew test` does not run `verifyFatJarServiceFiles` (only `check` does), and a plain
  `verify.sh` skips the PostgreSQL migration test unless `VIZCORE_PG_URL` is set; CI sets it. So the
  Check below runs the service-file task and the database-mode start itself.
- The PR text names the Flyway breaking changes between 11 and 13 that were read and why none
  touches `Flyway.configure().dataSource().locations().baselineOnMigrate().load().migrate()`.

**Check:** `grep -qF 'org.flywaydb:flyway-core:13.9.0"' backend/build.gradle.kts && grep -qF 'org.flywaydb:flyway-database-postgresql:13.9.0"' backend/build.gradle.kts && (cd backend && ./gradlew --quiet shadowJar verifyFatJarServiceFiles) && jar=$(find backend/build/libs -name '*-all.jar' | sort | head -1) && [ -n "$jar" ] && d=$(mktemp -d) && port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])') && { PORT=$port STORAGE_TYPE=database DB_URL="jdbc:h2:file:$d/db;CASE_INSENSITIVE_IDENTIFIERS=TRUE" java -jar "$jar" >"$d/log" 2>&1 & pid=$!; } && ok=0 && for i in $(seq 120); do curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port/api/ready" && ok=1 && break; sleep 1; done; kill "$pid"; wait "$pid" 2>/dev/null; [ "$ok" = 1 ] || { tail -40 "$d/log"; exit 1; }; [ -s "$d/db.mv.db" ] && grep -q "Successfully applied" "$d/log" && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, and `backend/src/main/kotlin/**/persistence/*.kt` only if the
compiler asks for a change
**Size:** about 4 lines
**Risk:** med

## 3. jsdom 30

**Done when:** jsdom 30.1.3 is installed and `frontend/package.json` asks for `^30.1.3`;
`engines.node` says `>=24.15.0`, which jsdom 30 needs (CI and the Docker image already take the newest
Node 24; `.nvmrc` stays `24`). The whole frontend suite passes.

- The owner's Mac has Node 24.3: pnpm only warns, and the research ran the suite on it, but the
  owner should move to 24.15 or later. Say so in the PR text.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),v=require("./frontend/node_modules/jsdom/package.json").version;if(p.devDependencies.jsdom!=="^30.1.3"||v!=="30.1.3"||p.engines.node!==">=24.15.0"){console.error("jsdom",p.devDependencies.jsdom,v,"engines",p.engines.node);process.exit(1)}' && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, and test files under `frontend/src/`
only where a jsdom fix changed what a test reads (say which in the PR text)
**Size:** about 2 lines in `package.json`, a few dozen in the lockfile
**Risk:** low

## 4. plugin-react-swc 4

**Done when:** `@vitejs/plugin-react-swc` 4.3.3 is installed and `frontend/package.json` asks for
`^4.3.3`, still on Vite 6 (its peer range allows it). It comes before Vite 8 because 3.11 does not
accept Vite 8.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),v=require("./frontend/node_modules/@vitejs/plugin-react-swc/package.json").version,w=require("./frontend/node_modules/vite/package.json").version;if(p.devDependencies["@vitejs/plugin-react-swc"]!=="^4.3.3"||v!=="4.3.3"||!w.startsWith("6.")){console.error("swc",v,"vite",w);process.exit(1)}' && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/vite.config.ts` only if the
plugin's options changed
**Size:** about 1 line in `package.json`, a few dozen in the lockfile
**Risk:** low

## 5. Vite 8

**Done when:** vite 8.4.6 is installed and `frontend/package.json` asks for `^8.4.6`; the production
build runs in a browser without an uncaught error and renders the app into `#root`. Vite 8 bundles
with Rolldown, whose CommonJS interop differs from Rollup's; such a break shows only in the built
bundle, never in the tests, so the Check opens the built app in Chromium.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),v=require("./frontend/node_modules/vite/package.json").version;if(p.devDependencies.vite!=="^8.4.6"||v!=="8.4.6"){console.error("vite",v);process.exit(1)}' && (cd frontend && pnpm build >/dev/null) && port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])') && { (cd frontend && exec node node_modules/vite/bin/vite.js preview --host 127.0.0.1 --port "$port" --strictPort >/dev/null 2>&1) & pid=$!; } && for i in $(seq 30); do curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port/" && break; sleep 1; done; NODE_PATH="$(npm root -g)" node -e 'const {chromium}=require("playwright");(async()=>{const b=await chromium.launch(),pg=await b.newPage(),errs=[];pg.on("pageerror",e=>errs.push(String(e)));await pg.goto("http://127.0.0.1:"+process.argv[1]+"/",{waitUntil:"load"});await pg.waitForFunction(()=>document.querySelector("#root")?.childElementCount>0,null,{timeout:15000}).catch(()=>errs.push("#root stayed empty"));await b.close();if(errs.length){console.error(errs.join("\n"));process.exit(1)}})()' "$port"; rc=$?; kill "$pid"; wait "$pid" 2>/dev/null; [ "$rc" = 0 ] && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/vite.config.ts` only if a
renamed option needs it (`build.rollupOptions` is now `rolldownOptions`; the config uses neither today)
**Size:** about 1 line in `package.json`, a few hundred in the lockfile
**Risk:** med

## 6. Tailwind 4 with HeroUI 2.8

**Done when:** tailwindcss and `@tailwindcss/postcss` 4.3.5 and `@heroui/react` 2.8.10 are installed
(`package.json`: `^4.3.5`, `^4.3.5`, `~2.8.10`); `autoprefixer` is gone from `package.json` (Tailwind 4
does its job); `postcss.config.js` uses `@tailwindcss/postcss`; `src/index.css` imports Tailwind with
`@import` and no longer has `@tailwind` directives. They land together because HeroUI 2.8 needs
Tailwind 4 and HeroUI 2.7's plugin does not load under Tailwind 4.

- Start with `npx @tailwindcss/upgrade@4.3.5` and then review its whole diff by hand. In the research
  it changed 41 files and also rewrote test titles ("focus ring" became "ring-3"): test titles
  describe behaviour and keep their wording.
- `tailwind.config.ts` may stay and be loaded with `@config`; moving it to CSS-first config is not
  part of this step.
- HeroUI 2.8's Tabs need `ResizeObserver`, which jsdom lacks (35 tests in `GalleryPage.test.tsx`
  failed in the research): add a stub in `src/test/setup.ts` next to the IntersectionObserver one.
- **The UI must look the same.** Before and after the change, take screenshots with the box's
  Playwright (a throwaway script outside the repository) of the start page, the gallery, the
  scenarios list, a compare page and the login page, each in the four looks (`?look=classic`, `a`,
  `b`, `c`) and in light and dark (`localStorage` `vizcore-theme`). The PR text has a table with the
  share of changed pixels per screenshot; anything over 1 % gets a sentence: what changed, and that it
  was fixed (Tailwind 4 changed `ring` width, the default border color and the names of the radius,
  shadow and blur sizes) or why it cannot be.
- Stop if `frontend/pnpm-workspace.yaml` or another protected file must change.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"tailwindcss":["^4.3.5","4.3.5"],"@tailwindcss/postcss":["^4.3.5","4.3.5"],"@heroui/react":["~2.8.10","2.8.10"]},bad=Object.keys(w).filter(k=>a[k]!==w[k][0]||require("./frontend/node_modules/"+k+"/package.json").version!==w[k][1]);if(a.autoprefixer)bad.push("autoprefixer still declared");if(bad.length){console.error("not right:",bad.join(" "));process.exit(1)}' && grep -qF '@tailwindcss/postcss' frontend/postcss.config.js && ! grep -qE '^\s*@tailwind\s' frontend/src/index.css && grep -qE "^@import ['\"]tailwindcss['\"]" frontend/src/index.css && ! git diff origin/main -- 'frontend/src/**/*.test.ts' 'frontend/src/**/*.test.tsx' | grep -E "^-\s*(it|test|describe)(\.each\([^)]*\))?\(" && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/postcss.config.js`,
`frontend/tailwind.config.ts`, `frontend/src/index.css`, `frontend/src/test/setup.ts`, and files under
`frontend/src/` where the upgrade tool renamed a class
**Size:** about 150 lines of source and tests, several hundred in the lockfile
**Risk:** high

The Check proves the build and the tests; only the screenshot table shows the UI. The owner reads it
before the merge.

## 7. TypeScript 7 next to TypeScript 6

**Done when:** `tsc` in `frontend/` is TypeScript 7.1.2 and `require("typescript")` is TypeScript
6.0.x, through the pair Microsoft and typescript-eslint document for this: `"typescript":
"npm:@typescript/typescript6@^6.0.2"` and `"@typescript/native": "npm:typescript@^7.1.2"`. A plain
`typescript@7` (as Dependabot's #188 proposes) stops ESLint: typescript-eslint 8.79 accepts only
TypeScript below 6.1. The build script (`tsc && vite build`) and `verify.sh`'s type check then run
TypeScript 7.

- First check that the owner's `tsconfig.json` edit (above) is on `main`; if not, stop and say so.
- TypeScript 7's DOM types add `scrollMargin` to `IntersectionObserver`: the stub in
  `src/test/setup.ts` gets `readonly scrollMargin: string = ''`.

**Check:** `grep -qF '"types": ["node"]' frontend/tsconfig.json && ! grep -qF '"baseUrl"' frontend/tsconfig.json && (cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json").devDependencies;if(p.typescript!=="npm:@typescript/typescript6@^6.0.2"||p["@typescript/native"]!=="npm:typescript@^7.1.2"){console.error("aliases:",p.typescript,p["@typescript/native"]);process.exit(1)}' && (cd frontend && pnpm exec tsc --version | grep -qF 'Version 7.1.' && node -p 'require("typescript").version' | grep -qE '^6\.0\.' && pnpm exec tsc --noEmit) && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/src/test/setup.ts`, and
source files under `frontend/src/` only where TypeScript 7 reports an error
**Size:** about 5 lines, a few dozen in the lockfile
**Risk:** med

If TypeScript 7 reports errors the research did not see, fix them in code; a change to
`tsconfig.json` beyond the owner's three lines is the owner's.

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
7. **The box has what the Checks use.** Steps 2, 5 and 6 start the app and use the box's global
   Playwright (`NODE_PATH="$(npm root -g)"`); each picks a free port itself and never uses 3000,
   5173, 8080, 13001 or 18081, and stops what it started even when it fails.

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

**Done when:** every `com.zaxxer:HikariCP:` string outside a `//` comment in
`backend/build.gradle.kts` is `com.zaxxer:HikariCP:7.1.0`, the backend's runtime
classpath resolves HikariCP to 7.1.0 and nothing else, and the backend passes. The release notes list
no removal; `DatabaseFactory.kt` uses only `HikariConfig` setters that 7.1 keeps.

**Check:** `r=$(cd backend && ./gradlew -q dependencies --configuration runtimeClasspath) && for g in com.zaxxer:HikariCP; do dl=$(sed 's|//.*||' backend/build.gradle.kts | grep -oE "\"$g:[^\"]*\"" | sort -u); if [ -z "$dl" ] || printf '%s\n' "$dl" | grep -vqxF "\"$g:7.1.0\""; then echo "build.gradle.kts asks for: ${dl:-nothing}"; exit 1; fi; l=$(printf '%s\n' "$r" | grep -oE "$g:[^ ]+( -> [^ ]+)?" | sort -u); if [ -z "$l" ] || printf '%s\n' "$l" | grep -vqE '(:| -> )7\.1\.0$'; then echo "$g resolves to: ${l:-nothing}"; exit 1; fi; done && scripts/verify.sh --full`
**Scope:** `backend/build.gradle.kts`, and `backend/src/main/kotlin/**/persistence/DatabaseFactory.kt`
only if the compiler asks for a change
**Size:** about 2 lines
**Risk:** low

## 2. Flyway 13

**Done when:** `flyway-core` and `flyway-database-postgresql` are 13.9.0 in `backend/build.gradle.kts`
and the runtime classpath resolves both to 13.9.0 and nothing else; the fat jar still carries every
`META-INF/services` entry of its runtime classpath (`verifyFatJarServiceFiles`, #123: 13.9.0 adds
`flyway-database-cockroachdb` and with it another Flyway plugin file); and the fat jar starts in
database mode on a fresh H2 file, runs its migrations (its log says "Successfully applied") and answers
`/api/ready`.

- `./gradlew test` does not run `verifyFatJarServiceFiles` (only `check` does), and a plain
  `verify.sh` skips the PostgreSQL migration test unless `VIZCORE_PG_URL` is set; CI sets it. So the
  Check runs the service-file task and the database-mode start itself. The start part passed on
  `main` (Flyway 11) in the box on 2027-01-02.
- The PR text names the Flyway breaking changes between 11 and 13 that were read and why none
  touches `Flyway.configure().dataSource().locations().baselineOnMigrate().load().migrate()`.

**Check:** `r=$(cd backend && ./gradlew -q dependencies --configuration runtimeClasspath) && for g in org.flywaydb:flyway-core org.flywaydb:flyway-database-postgresql; do dl=$(sed 's|//.*||' backend/build.gradle.kts | grep -oE "\"$g:[^\"]*\"" | sort -u); if [ -z "$dl" ] || printf '%s\n' "$dl" | grep -vqxF "\"$g:13.9.0\""; then echo "build.gradle.kts asks for: ${dl:-nothing}"; exit 1; fi; l=$(printf '%s\n' "$r" | grep -oE "$g:[^ ]+( -> [^ ]+)?" | sort -u); if [ -z "$l" ] || printf '%s\n' "$l" | grep -vqE '(:| -> )13\.9\.0$'; then echo "$g resolves to: ${l:-nothing}"; exit 1; fi; done && (cd backend && ./gradlew --quiet shadowJar verifyFatJarServiceFiles) && [ -s backend/build/libs/backend-all.jar ] && ( d=$(mktemp -d); port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'); PORT=$port STORAGE_TYPE=database DB_URL="jdbc:h2:file:$d/db;CASE_INSENSITIVE_IDENTIFIERS=TRUE" java -jar backend/build/libs/backend-all.jar >"$d/log" 2>&1 & pid=$!; trap 'kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true' EXIT; for i in $(seq 120); do curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port/api/ready" && break; kill -0 $pid 2>/dev/null || break; sleep 1; done; if curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port/api/ready" && [ -s "$d/db.mv.db" ] && grep -q 'Successfully applied' "$d/log"; then exit 0; fi; tail -40 "$d/log"; exit 1 ) && scripts/verify.sh --full`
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
`^4.3.3`, still on Vite 6 (its peer range allows it). It comes before Vite 8 because 3.11 accepts Vite
only up to 7.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),v=require("./frontend/node_modules/@vitejs/plugin-react-swc/package.json").version,w=require("./frontend/node_modules/vite/package.json").version;if(p.devDependencies["@vitejs/plugin-react-swc"]!=="^4.3.3"||v!=="4.3.3"||!w.startsWith("6.")){console.error("swc",v,"vite",w);process.exit(1)}' && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/vite.config.ts` only if the
plugin's options changed
**Size:** about 1 line in `package.json`, a few dozen in the lockfile
**Risk:** low

## 5. Vite 8

**Done when:** vite 8.4.6 is installed and `frontend/package.json` asks for `^8.4.6`; the production
build runs in a browser without an uncaught error and renders the start page (its hero title,
`#home-hero-title`, appears). Vite 8 bundles
with Rolldown, whose CommonJS interop differs from Rollup's; such a break shows only in the built
bundle, never in the tests, so the Check opens the built app in Chromium. That part passed on `main`
(Vite 6) in the box on 2027-01-02.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),v=require("./frontend/node_modules/vite/package.json").version;if(p.devDependencies.vite!=="^8.4.6"||v!=="8.4.6"){console.error("vite",v);process.exit(1)}' && (cd frontend && pnpm build >/dev/null) && ( port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'); cd frontend || exit 1; node node_modules/vite/bin/vite.js preview --host 127.0.0.1 --port "$port" --strictPort >/dev/null 2>&1 & pid=$!; trap 'kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true' EXIT; ok=0; for i in $(seq 30); do curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port/" && ok=1 && break; sleep 1; done; [ "$ok" = 1 ] || { echo "vite preview never answered"; exit 1; }; NODE_PATH="$(npm root -g)" node -e 'const {chromium}=require("playwright");(async()=>{const b=await chromium.launch(),pg=await b.newPage(),errs=[];pg.on("pageerror",e=>errs.push(String(e)));await pg.goto("http://127.0.0.1:"+process.argv[1]+"/",{waitUntil:"load"});await pg.waitForSelector("#home-hero-title",{timeout:15000}).catch(()=>errs.push("the start page never rendered (no #home-hero-title)"));await b.close();if(errs.length){console.error(errs.join("\n"));process.exit(1)}})()' "$port" ) && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/vite.config.ts` only if a
renamed option needs it (`build.rollupOptions` is now `rolldownOptions`; the config uses neither
today), and an import in `frontend/src/` that the browser check shows broken by the new CommonJS
interop (name each one and the error in the PR text)
**Size:** about 1 line in `package.json`, a few hundred in the lockfile
**Risk:** med

## 6. Tailwind 4 with HeroUI 2.8

**Done when:** tailwindcss and `@tailwindcss/postcss` 4.3.5 and `@heroui/react` 2.8.10 are installed
(`package.json`: `^4.3.5`, `^4.3.5`, `~2.8.10`); `autoprefixer` is gone from `package.json` (Tailwind 4
does its job); the `plugins` object of `postcss.config.js` enables
`@tailwindcss/postcss` and neither `tailwindcss` nor `autoprefixer`; `src/index.css` imports Tailwind with the
single `@import 'tailwindcss'` the upgrade tool writes (not its three parts one by one) and no
longer has `@tailwind` directives; the built CSS has Tailwind's utilities and
HeroUI's own light and dark theme (`[data-theme=light]`, `[data-theme=dark]`), not only the looks'
overrides of its variables. They land together because HeroUI 2.8 is built for Tailwind 4.

- Start with `npx @tailwindcss/upgrade@4.3.5` and then review its whole diff by hand. In the research
  it changed 41 files and also rewrote test titles ("focus ring" became "ring-3"): test titles
  describe behaviour and keep their wording. The Check compares every quoted test title (escapes decoded) with `main`.
- `tailwind.config.ts` may stay and be loaded with `@config`; moving it to CSS-first config is not
  part of this step.
- HeroUI 2.8's Tabs need `ResizeObserver`, which jsdom lacks (35 tests in `GalleryPage.test.tsx`
  failed in the research): add a stub in `src/test/setup.ts` next to the IntersectionObserver one.
- **The UI must look the same, and the owner does not merge without proof.** Before and after the
  change, take screenshots with the box's Playwright (a throwaway script outside the repository,
  against the fat jar in memory mode and `vite preview` with `VITE_PROXY_TARGET` on free ports):
  - the start page, the gallery and the login page, each in light and dark;
  - one session page that has run a demo (create it the way `scripts/smoke/golden_path.py` does),
    in each of the four looks (`?look=classic`, `a`, `b`, `c`) and in light and dark. Looks apply only
    on session pages, and `?look=` works without the look experiment. Before each capture the script
    asserts `document.documentElement.dataset.look` (none for Classic, else the id) and the `light` or
    `dark` class on `<html>`; a capture whose look or theme is wrong is an error, not a picture.

  The PR text has a table of the 14 pairs with the share of changed pixels for each. Anything over 1 %
  gets a sentence: what changed, and that it was fixed (Tailwind 4 changed the `ring` width, the
  default border color and the names of the radius, shadow and blur sizes) or why it cannot be.
- Stop if `frontend/pnpm-workspace.yaml` or another protected file must change.

**Check:** `(cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const p=require("./frontend/package.json"),a={...p.dependencies,...p.devDependencies},w={"tailwindcss":["^4.3.5","4.3.5"],"@tailwindcss/postcss":["^4.3.5","4.3.5"],"@heroui/react":["~2.8.10","2.8.10"]},bad=Object.keys(w).filter(k=>a[k]!==w[k][0]||require("./frontend/node_modules/"+k+"/package.json").version!==w[k][1]);if(a.autoprefixer)bad.push("autoprefixer still declared");if(bad.length){console.error("not right:",bad.join(" "));process.exit(1)}' && node -e 'const r=f=>require("fs").readFileSync("frontend/"+f,"utf8").replace(/\/\*[\s\S]*?\*\//g,"").replace(/^\s*\/\/.*$/gm,""),css=r("src/index.css"),bad=[];if(!/^\s*@import\s+["\x27]tailwindcss["\x27]/m.test(css))bad.push("index.css does not import tailwindcss");if(/^\s*@tailwind\s/m.test(css))bad.push("index.css still has @tailwind");if(bad.length){console.error(bad.join("\n"));process.exit(1)}' && node --input-type=module -e 'const c=(await import(process.cwd()+"/frontend/postcss.config.js")).default,k=c&&c.plugins&&!Array.isArray(c.plugins)?Object.keys(c.plugins).filter(n=>c.plugins[n]!==false):[];if(!k.includes("@tailwindcss/postcss")||k.includes("tailwindcss")||k.includes("autoprefixer")){console.error("postcss.config.js plugins:",k.join(", ")||"not an object");process.exit(1)}' && (cd frontend && pnpm build >/dev/null) && node -e 'const fs=require("fs"),d="frontend/dist/assets/",css=fs.readdirSync(d).filter(f=>f.endsWith(".css")).map(f=>fs.readFileSync(d+f,"utf8")).join("\n"),rules=[...css.matchAll(/([^{}]*)\{([^{}]*)\}/g)].filter(m=>!/data-look/.test(m[1])&&/--heroui-background\s*:/.test(m[2])).map(m=>m[1]),miss=["light","dark"].filter(t=>!rules.some(s=>new RegExp("\\[data-theme=[\"\x27]?"+t+"[\"\x27]?\\]").test(s)));if(!/\.flex\s*\{\s*display\s*:\s*flex\s*(!important\s*)?[;}]/.test(css))miss.push("Tailwind utilities (.flex)");if(miss.length){console.error("built CSS lacks HeroUI theme or Tailwind output:",miss.join(", "));process.exit(1)}' && base=$(git merge-base origin/main HEAD) && node -e 'const {execFileSync:x}=require("child_process"),fs=require("fs"),b=process.argv[1],g=a=>x("git",a,{encoding:"utf8",maxBuffer:1<<26}),re=/\b(?:it|test|describe)(?:\.each\([\s\S]*?\))?\(\s*(["\x27])((?:\\.|(?!\1)[^\\])*)\1/g,t=s=>[...s.matchAll(re)].map(m=>m[2].replace(/\\(.)/g,"$1")),files=g(["ls-tree","-r","--name-only",b,"--","frontend/src"]).split("\n").filter(f=>/\.test\.tsx?$/.test(f)),gone=[];if(!files.length){console.error("no test files at "+b);process.exit(1)}for(const f of files){if(!fs.existsSync(f)){gone.push(f+" (file gone)");continue}const have=new Set(t(fs.readFileSync(f,"utf8")));for(const s of t(g(["show",b+":"+f])))if(!have.has(s))gone.push(f+": "+s)}if(gone.length){console.error("test titles changed or gone:\n"+gone.join("\n"));process.exit(1)}' "$base" && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/postcss.config.js`,
`frontend/tailwind.config.ts`, `frontend/src/index.css`, `frontend/src/test/setup.ts`, files under
`frontend/src/` where the upgrade tool renamed a class, and files under `frontend/src/` (including
`frontend/src/looks/`) changed to fix a difference the screenshot table names
**Size:** about 150 lines of source and tests, several hundred in the lockfile
**Risk:** high

The Check proves the packages, the CSS pipeline, the test titles, the build and the tests; only the
screenshot table shows the UI. The owner reads it before the merge.

## 7. TypeScript 7 next to TypeScript 6

**Done when:** `tsc` in `frontend/` is TypeScript 7.1.2 and `require("typescript")` is TypeScript
6.0.2, through the pair Microsoft and typescript-eslint document for this: `"typescript":
"npm:@typescript/typescript6@^6.0.2"` (its command is `tsc6`, so it does not clash) and
`"@typescript/native": "npm:typescript@^7.1.2"`. A plain `typescript@7` (as Dependabot's #188
proposes) stops ESLint: typescript-eslint 8.79 accepts only TypeScript below 6.1 and names
`@typescript/native` as its TypeScript 7 slot. The build script (`tsc && vite build`) and
`verify.sh`'s type check then run TypeScript 7.

- First check that the owner's `tsconfig.json` edit (above) is on `main`; if not, stop and say so.
  The Check reads `tsconfig.json` from the commit the branch starts from.
- TypeScript 7's DOM types add `scrollMargin` to `IntersectionObserver`: the stub in
  `src/test/setup.ts` gets `readonly scrollMargin: string = ''`.

**Check:** `base=$(git merge-base origin/main HEAD) && node -e 'const t=require("child_process").execFileSync("git",["show",process.argv[1]+":frontend/tsconfig.json"],{encoding:"utf8"}),bad=[];if(!/"types"\s*:\s*\[\s*"node"\s*\]/.test(t))bad.push("no types node");if(/"baseUrl"/.test(t))bad.push("baseUrl still there");if(!/"@\/\*"\s*:\s*\[\s*"\.\/src\/\*"\s*\]/.test(t))bad.push("@/* is not ./src/*");if(bad.length){console.error("the owner tsconfig edit is not on main:",bad.join(", "));process.exit(1)}' "$base" && (cd frontend && pnpm install --frozen-lockfile >/dev/null) && node -e 'const d=require("./frontend/package.json").devDependencies,a=require("./frontend/node_modules/typescript/package.json"),n=require("./frontend/node_modules/@typescript/native/package.json"),bad=[];if(d.typescript!=="npm:@typescript/typescript6@^6.0.2"||d["@typescript/native"]!=="npm:typescript@^7.1.2")bad.push("package.json: "+d.typescript+" / "+d["@typescript/native"]);if(a.name!=="@typescript/typescript6"||a.version!=="6.0.2")bad.push("typescript is "+a.name+"@"+a.version);if(n.name!=="typescript"||n.version!=="7.1.2")bad.push("@typescript/native is "+n.name+"@"+n.version);if(bad.length){console.error(bad.join("\n"));process.exit(1)}' && (cd frontend && [ "$(pnpm exec tsc --version)" = "Version 7.1.2" ] && node -p 'require("typescript").version' | grep -qx '6\.0\.2' && pnpm exec tsc --noEmit) && scripts/verify.sh --full`
**Scope:** `frontend/package.json`, `frontend/pnpm-lock.yaml`, `frontend/src/test/setup.ts`, and
source files under `frontend/src/` only where TypeScript 7 reports an error
**Size:** about 5 lines, a few dozen in the lockfile
**Risk:** med

If TypeScript 7 reports errors the research did not see, fix them in code; a change to
`tsconfig.json` beyond the owner's three lines is the owner's.

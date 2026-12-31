---
id: L-20261231-editor-type-error-after-router-bump
date: 2026-12-31
type: incident
status: resolved
area: frontend-deps
tags: [frontend-deps, typescript, editor, stale-types]
weight: normal
promoted_to: ""
decided_by: "Claude (mechanical): checked with the repo's own tsc, no code change"
cost: "one extra check during self_check"
evidence: ["VZ-01 step 19 self_check: frontend tsc --noEmit exit 0 (TS 5.9.3)", "frontend/src/routes/__root.test.tsx"]
---

# After the TanStack Router bump, the editor reported a type error that tsc does not

## What happened

Step 19 raised @tanstack/react-router to 1.172.1. Its router-core (1.173.1) types a route error as
`unknown` (`DefaultErrorBoundaryTypes.error: unknown`). `__root.tsx` was changed to take
`ErrorComponentProps`, and `__root.test.tsx` passes an `unknown` to it. The owner's editor then showed
"Type 'unknown' is not assignable to type 'Error'" on line 12 of the test. The repo's own
`tsc --noEmit -p frontend` (TypeScript 5.9.3) exits 0 with that file included, and the full
`scripts/verify.sh --full` passed. `node_modules/.pnpm` still holds an orphan
`@tanstack+router-core@1.139.0` (not in the lockfile), where the error was still typed as `Error`.

## Why it mattered

Acting on the editor would have put a cast or a looser type into a test that is correct, and it would
have hidden the very change the test guards.

## How we resolved it

No code change. We confirmed with the repo's tsc and verify.sh, and the editor needs its TypeScript
server restarted, using the workspace TypeScript version.

## What we learned

- When the editor and the repo's `tsc` disagree right after a dependency bump, trust
  `pnpm exec tsc --noEmit` and `scripts/verify.sh`, then restart the editor's TS server on the workspace
  version. Editors keep stale declaration files and may bundle an older TypeScript.
- pnpm leaves old package folders in `node_modules/.pnpm` after an upgrade. Read the lockfile, not the
  folder list, to see which version is really used.

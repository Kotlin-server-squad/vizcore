#!/usr/bin/env bash
# Tests for scripts/verify.sh: which parts a set of changed files selects.
# Runs verify.sh --dry-run with a fixed file list, so nothing is built. Usage: scripts/verify.test.sh
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
fails=0

# expect <description> <expected parts> <changed file>...
expect() {
  local name=$1 want=$2
  shift 2
  local got
  got=$(printf '%s\n' "$@" | "$here/verify.sh" --dry-run --files - | sed -n 's/^parts: //p')
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: want '$want', got '$got'"
    fails=$((fails + 1))
  fi
}

expect "frontend file only"        "frontend"              frontend/src/App.tsx
expect "backend file only"         "backend"               backend/src/main/kotlin/Foo.kt
expect "core module is backend"    "backend"               backend/coroutine-viz-core/src/Foo.kt
expect "demo catalog feeds both"   "frontend backend repo" frontend/src/test/demo-catalog.json
expect "compose file is backend"   "backend"               docker-compose.yml
expect "node version is frontend"  "frontend"              .nvmrc
expect "shared api types are frontend" "frontend"           shared/api-types/index.ts
expect "the pnpm pin is frontend"   "frontend repo"         package.json
expect "workflow change runs all"  "frontend backend repo" .github/workflows/ci-frontend.yml
expect "verify.sh change runs all" "frontend backend repo" scripts/verify.sh
expect "docs only runs repo"       "repo"                  README.md docs/ai-native/roadmap.md
expect "a guard runs repo"         "repo"                  .github/guards/harness-guard.sh
# A tsconfig outside frontend/ has no tsc run: the JSON check must read it (it scheduled nothing before).
# In a throwaway repository, so the probe can never touch a file in this checkout.
probe=$(mktemp -d)
git init -q "$probe" && mkdir "$probe/scripts" && cp "$here/verify.sh" "$probe/scripts/" && printf '{}\n' > "$probe/tsconfig.json"
probe_out=$(cd "$probe" && printf 'tsconfig.json\n' | scripts/verify.sh --dry-run --files -)
# The same repository has no origin/main: --full must still run (the pre-push hook in such a clone).
full_out=$(cd "$probe" && scripts/verify.sh --full --dry-run 2>&1)
rm -rf "$probe"
if ! printf '%s\n' "$probe_out" | grep 'would run: repo json' >/dev/null; then
  echo "FAIL a root tsconfig.json gets the JSON check"; fails=$((fails + 1))
else
  echo "ok   a root tsconfig.json gets the JSON check"
fi
if printf '%s\n' "$full_out" | grep '^parts: frontend backend repo$' >/dev/null; then
  echo "ok   --full runs without origin/main"
else
  echo "FAIL --full without origin/main: $full_out"; fails=$((fails + 1))
fi
# A long list whose first line matches: grep -q would stop reading, the writer would get SIGPIPE and,
# under pipefail, the match would count as none (the frontend part silently skipped).
many=(frontend/src/App.tsx)
for i in $(seq 1 20000); do many+=("frontend/src/gen/f$i.ts"); done
expect "a long list still selects" "frontend"              "${many[@]}"
if "$here/verify.sh" --dry-run --files /nonexistent/list >/dev/null 2>&1; then
  echo "FAIL an unreadable --files list passed"; fails=$((fails + 1))
else
  echo "ok   an unreadable --files list fails"
fi
expect "no-check files run nothing" "none"                 LICENSE .git-ai-ignore docs-site/sidebars.js docs/assets/a.png
expect "no changes runs nothing"   "none"

# expect_uncovered <description> <changed file>...: verify.sh must fail and name the file
expect_uncovered() {
  local name=$1 out rc
  shift
  out=$(printf '%s\n' "$@" | "$here/verify.sh" --dry-run --files -)
  rc=$?
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "no step checks these files" && printf '%s\n' "$out" | grep -qF "$1"; then
    echo "ok   $name"
  else
    echo "FAIL $name: want exit 1 naming $1, got exit $rc: $out"
    fails=$((fails + 1))
  fi
}
expect_uncovered "an unknown top-level file fails" data/extra.csv
expect_uncovered "a yaml file in docs fails"       docs/x.yaml
expect_uncovered "a look-alike directory fails"    frontends/a.ts

if [ "$fails" -ne 0 ]; then
  echo "$fails failed"
  exit 1
fi
echo "all passed"

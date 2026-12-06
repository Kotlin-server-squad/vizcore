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

expect "frontend file only"        "frontend"         frontend/src/App.tsx
expect "backend file only"         "backend"          backend/src/main/kotlin/Foo.kt
expect "core module is backend"    "backend"          backend/coroutine-viz-core/src/Foo.kt
expect "demo catalog feeds both"   "frontend backend" frontend/src/test/demo-catalog.json
expect "compose file is backend"   "backend"          docker-compose.yml
expect "workflow change runs all"  "frontend backend" .github/workflows/ci-frontend.yml
expect "verify.sh change runs all" "frontend backend" scripts/verify.sh
expect "docs only runs nothing"    "none"             README.md docs/ai-native/roadmap.md
expect "no changes runs nothing"   "none"

if [ "$fails" -ne 0 ]; then
  echo "$fails failed"
  exit 1
fi
echo "all passed"

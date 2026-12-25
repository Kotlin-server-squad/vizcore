#!/usr/bin/env bash
# scripts/one-test.sh <target>: run one test while you iterate. scripts/verify.sh stays the
# definition of done; this is the fast inner step before it.
#   SessionRoutesTest (or its .kt path)           -> ./gradlew :test --tests '*.SessionRoutesTest'
#   SessionRoutesTest.'returns 404'               -> one method (quote it for the shell; * works too)
#   a class in an SDK module (coroutine-viz-core) -> ./gradlew :coroutine-viz-core:test --tests ...
#   frontend/src/lib/foo.test.ts                  -> vitest run on that file
# Takes the machine lock of verify.sh, so it waits for a running verify instead of competing with it.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
target=${1:?usage: scripts/one-test.sh <TestClass[.method] | path/to/FooTest.kt | frontend/src/x.test.ts(x)>}

lock="${TMPDIR:-/tmp}"
lock="${lock%/}/verify-$(id -u).lock"
exec 9>>"$lock"
if command -v flock >/dev/null; then flock 9
else perl -MFcntl=:flock -e 'open(my $f, ">&=", 9) or exit 2; exit(flock($f, LOCK_EX) ? 0 : 1)'; fi

case $target in
  *.test.ts|*.test.tsx)
    f=${target#frontend/}
    [[ -f frontend/$f ]] || { echo "ERROR one-test: frontend/$f does not exist"; exit 1; }
    # No exec: this shell keeps fd 9, and with it the lock, until the run ends.
    (cd frontend && pnpm exec vitest run "$f") 9>&-
    exit ;;
  *)
    # A path (has a / or ends in .kt) names a class; otherwise Class.method splits at the first dot.
    if [[ $target == */* || $target == *.kt ]]; then class=$target; method=""
    else class=${target%%.*}; method=${target#"$class"}; method=${method#.}; fi
    name=$(basename "$class" .kt)
    # The class must exist exactly once, so the run can never pass having tested nothing.
    # A read loop, not mapfile: stock macOS bash is 3.2.
    hits=()
    while IFS= read -r hit; do hits+=("$hit"); done \
      < <(find backend -path '*/build' -prune -o -path '*/src/test/*' -name "$name.kt" -print | sort)
    if (( ${#hits[@]} != 1 )); then
      echo "ERROR one-test: ${#hits[@]} files named $name.kt in a backend src/test/ (need exactly one)"
      if (( ${#hits[@]} )); then printf '  %s\n' "${hits[@]}"; fi
      exit 1
    fi
    # backend/src/test -> the root project (:test); backend/<module>/src/test -> :<module>:test
    module=${hits[0]#backend/}; module=${module%%/src/test/*}
    if [[ ${hits[0]} == backend/src/test/* ]]; then task=":test"; else task=":${module}:test"; fi
    filter="*.$name"
    [[ -n $method ]] && filter="$filter.${method//\'/}"
    (cd backend && ./gradlew "$task" --tests "$filter" --console=plain) 9>&-
    exit ;;
esac

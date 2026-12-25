#!/usr/bin/env bash
# One command that says whether a change is done. Prints one line per check, the end of the log
# only for a failed check, and a last line `verify: PASS` or `verify: FAIL`. Exit code 0 or 1.
#
#   scripts/verify.sh            --changed: the checks for the parts this branch touched (default)
#   scripts/verify.sh --fast     lint and type checks of the touched parts, no tests, no build
#   scripts/verify.sh --full     every check of every part, whatever changed
#   scripts/verify.sh --dry-run  print what would run, run nothing
#   --base <ref>                 compare with <ref> instead of origin/main
#   --files <file|->             read the changed files from a file or stdin instead of git
#   --only <part>                run only that part (frontend, backend or repo): CI's repo job
#
# Parts: frontend, backend, and repo (docs, JSON, shell, Python, workflows, the harness cases).
# Which part a path belongs to follows the gate (.github/workflows/gate.yml): keep them in step.
# Every changed file needs a check or a place on the NO_CHECK list below, so --changed never
# says PASS for a file nothing looked at. Exit 75: another verify.sh holds the machine lock.
set -uo pipefail
# Paths as they are, not quoted with octal escapes: a name with diacritics must match the patterns.
git() { command git -c core.quotePath=false "$@"; }
export NO_COLOR=1 FORCE_COLOR=0  # plain text: agents and grep read the output

mode=changed
dry_run=false
base_ref=origin/main
files_from=""
only=""

while [ $# -gt 0 ]; do
  case $1 in
    --changed) mode=changed ;;
    --fast) mode=fast ;;
    --full) mode=full ;;
    --dry-run) dry_run=true ;;
    --base) base_ref=${2:?--base needs a ref}; shift ;;
    --files) files_from=${2:?--files needs a file or -}; shift ;;
    --only)
      only=${2:?--only needs a part}; shift
      case $only in frontend | backend | repo) ;; *) echo "verify: --only takes frontend, backend or repo" >&2; exit 2 ;; esac
      ;;
    -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "verify: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "verify: not inside a git repository" >&2; exit 2; }
cd "$root" || exit 2

# --- which files changed ---------------------------------------------------------------------
if [ -n "$files_from" ]; then
  # An unreadable list must not become an empty one: nothing checked would read as PASS.
  if [ "$files_from" = "-" ]; then files=$(cat) || exit 2; else files=$(cat -- "$files_from") || { echo "verify: cannot read $files_from" >&2; exit 2; }; fi
  base_desc="file list"
elif [ "$mode" = full ]; then
  # --full selects every part and reads the tracked files itself: it needs no base, so a clone
  # without origin/main (another remote name, a single-branch clone) can still push.
  files=""
  base_desc="all tracked files"
else
  base=$(git merge-base HEAD "$base_ref" 2>/dev/null) || { echo "verify: cannot find $base_ref (try git fetch)" >&2; exit 2; }
  # Committed since the base, plus uncommitted edits, plus new untracked files. --no-renames: a
  # move lists both paths. Each git call must succeed: a short list would report PASS.
  # --cached as well: an edit that is staged but undone in the working copy is still committed.
  if ! diff_out=$(git diff --name-only --no-renames "$base") || ! staged=$(git diff --cached --name-only --no-renames "$base") \
    || ! untracked=$(git ls-files --others --exclude-standard); then
    echo "verify: git could not list the changed files (see the message above)" >&2; exit 2
  fi
  files=$(printf '%s\n%s\n%s\n' "$diff_out" "$staged" "$untracked" | sed '/^$/d' | sort -u)
  base_desc="$base_ref ($(git rev-parse --short "$base"))"
fi

# Not grep -q: under pipefail it can exit at the first match before printf is done, and the
# writer's SIGPIPE turns a match into "no match" (a part skipped on a large change).
has() { printf '%s\n' "$files" | grep -E "$1" >/dev/null; }

# A change to CI or to this script changes the checks themselves, so everything runs.
all='^\.github/workflows/|^scripts/verify\.sh$'
# shared/api-types: frontend/tsconfig.json includes it and maps @vizcor/api-types to it. The root
# package.json pins pnpm (packageManager), which the frontend install uses.
FRONTEND_RE="^frontend/|^\.nvmrc$|^package\.json$|^shared/api-types/"
BACKEND_RE="^backend/|^frontend/src/test/demo-catalog\.json$|^frontend/src/content/gallery/will-see\.json$|^docker-compose(\.prod)?\.yml$"
# The repo part: docs, config and scripts, workflows, and the harness (its cases read the build file).
DOCS_RE='\.md$'
JSON_RE='\.json$'
SH_RE='\.sh$|^\.githooks/'
PY_RE='\.py$'
WORKFLOW_RE='^\.github/(workflows/|actionlint\.yaml$)'
HARNESS_RE='^(scripts/(agent-|harness-test|protected-paths)|\.github/guards/|backend/build\.gradle\.kts$)'
VERIFY_RE='^scripts/verify(\.test)?\.sh$'
REPO_RE="$DOCS_RE|$JSON_RE|$SH_RE|$PY_RE|$WORKFLOW_RE|$HARNESS_RE"
# Files no check looks at, on purpose (the owner's list): ignore files, licences, templates GitHub
# renders, pictures and pages in docs/, and the parts with their own CI (intellij-plugin: on demand,
# docs-site: deploy-docs, examples/, shared/api-types: generated, scripts/fresh-consumer: release).
NO_CHECK='^(\.(gitignore|dockerignore|git-ai-ignore|gitleaksignore)|\.editorconfig|LICENSE|NOTICE|\.claude/skills|otel-collector-config\.yaml|docker-compose\.observability\.yml|scripts/protected-paths\.txt|scripts/smoke/requirements\.txt|\.github/(CODEOWNERS|dependabot\.yml|ISSUE_TEMPLATE/.+)|docs/.+\.(png|jpe?g|webp|svg|gif|html|mjs)|(intellij-plugin|docs-site|examples|scripts/fresh-consumer)/.+)$'

if [ "$mode" != full ]; then
  # Only paths that are part of the tree: a deleted path has nothing left to check (the docs check
  # still runs for it, below), and a gitignored local copy is not part of the change.
  if [ -n "$files_from" ]; then present=$files; else present=$( { git ls-files; git ls-files --others --exclude-standard; } | sort -u); fi
  uncovered=$(printf '%s\n' "$files" | sed '/^$/d' | grep -vE "$FRONTEND_RE|$BACKEND_RE|$REPO_RE|$all" | grep -vE "$NO_CHECK" | grep -Fx -f <(printf '%s\n' "$present"))
  if [ -n "$uncovered" ]; then
    echo "verify: FAIL: no step checks these files. Add a check or a NO_CHECK entry to scripts/verify.sh (owner):"
    printf '%s\n' "$uncovered" | sed 's/^/      /'
    exit 1
  fi
fi

parts=""
if [ "$mode" = full ] || has "$FRONTEND_RE|$all"; then
  parts="frontend"
fi
if [ "$mode" = full ] || has "$BACKEND_RE|$all"; then
  parts="${parts:+$parts }backend"
fi
# A deleted file of any kind runs the docs check too: a document may still name it.
deleted=""
if [ -z "$files_from" ]; then
  deleted=$(printf '%s\n' "$files" | while IFS= read -r f; do [ -z "$f" ] || [ -e "$f" ] || [ -L "$f" ] || printf '%s\n' "$f"; done)
fi
if [ "$mode" = full ] || has "$REPO_RE|$all" || [ -n "$deleted" ]; then
  parts="${parts:+$parts }repo"
fi

if [ -n "$only" ]; then
  case " $parts " in *" $only "*) parts=$only ;; *) parts="" ;; esac
fi

# The files of the repo part a check reads: the changed ones, or every tracked one with --full.
repo_files() {
  local list
  if [ "$mode" = full ]; then list=$(git ls-files); else list=$files; fi
  printf '%s\n' "$list" | grep -E "$1" | while IFS= read -r f; do [ -f "$f" ] && printf '%s\n' "$f"; done
}
want() { [ "$mode" = full ] || has "$1|$all"; }
# Exactly one JSON value per file: `jq empty` alone accepts an empty file or two objects.
# frontend/**/tsconfig*.json is JSON with comments: tsc reads it in frontend types. A tsconfig
# anywhere else has no tsc run, so it must be plain JSON like any other file.
check_json() {
  local f bad=0
  while IFS= read -r f; do
    jq -e -s 'length == 1' "$f" >/dev/null 2>&1 || { echo "ERROR $f: not exactly one JSON value"; bad=1; }
  done <<<"$json_files"
  return $bad
}
check_shell() {
  local a=() f
  while IFS= read -r f; do a+=("$f"); done <<<"$sh_files"
  shellcheck -x "${a[@]}"
}
check_python() {
  local f bad=0
  while IFS= read -r f; do
    python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1])' "$f" || bad=1
  done <<<"$py_files"
  return $bad
}

# --- which checks ----------------------------------------------------------------------------
# One check per line: <part>|<name>|<directory>|<command>
checks=""
add() { checks="${checks}$1|$2|$3|$4"$'\n'; }
for part in $parts; do
  case $part in
    frontend)
      [ -d frontend/node_modules ] || add frontend install frontend "pnpm install --frozen-lockfile"
      add frontend lint frontend "pnpm lint"
      add frontend types frontend "pnpm exec tsc --noEmit"
      if [ "$mode" != fast ]; then
        add frontend test frontend "pnpm test"
        add frontend build frontend "pnpm build"
      fi
      ;;
    backend)
      if [ "$mode" = fast ]; then
        add backend lint backend "./gradlew --quiet ktlintCheck detekt"
      else
        add backend "lint+test" backend "./gradlew --quiet ktlintCheck detekt test"
      fi
      ;;
    repo)
      if want "$DOCS_RE" || [ -n "$deleted" ]; then add repo docs . "scripts/check-docs.sh"; fi
      json_files=$(repo_files "$JSON_RE" | grep -vE '^frontend/(.+/)?tsconfig[^/]*\.json$')
      [ -z "$json_files" ] || add repo json . "check_json"
      sh_files=$(repo_files "$SH_RE")
      [ -z "$sh_files" ] || add repo shell . "check_shell"
      py_files=$(repo_files "$PY_RE")
      [ -z "$py_files" ] || add repo python . "check_python"
      if want "$VERIFY_RE"; then add repo verify-test . "scripts/verify.test.sh"; fi
      if want "$HARNESS_RE"; then add repo harness . "python3 -I scripts/harness-test.py"; fi
      if want "$WORKFLOW_RE"; then add repo actionlint . "actionlint"; fi
      ;;
  esac
done

echo "mode: $mode, base: $base_desc"
echo "parts: ${parts:-none}"

if [ -z "$parts" ]; then
  echo "verify: PASS (nothing to check: only files on the NO_CHECK list changed)"
  exit 0
fi

if [ "$dry_run" = true ]; then
  printf '%s' "$checks" | while IFS='|' read -r part name dir cmd; do
    echo "would run: $part $name: (cd $dir && $cmd)"
  done
  exit 0
fi

# --- one heavy run per machine ---------------------------------------------------------------
# Parallel agents otherwise exhaust a laptop. A kernel lock on fd 9, released when this script
# exits or is killed: flock(1) on Linux, perl's flock on macOS. Checks run with fd 9 closed.
# --changed (the stop hook, pre-commit) waits up to VERIFY_LOCK_WAIT seconds, then exits 75 (busy).
lock="${TMPDIR:-/tmp}"
lock="${lock%/}/verify-$(id -u).lock"
exec 9>>"$lock"
take_lock() {  # take_lock nb = do not wait
  if command -v flock >/dev/null; then flock ${1:+-n} 9
  else perl -MFcntl=:flock -e 'open(my $f, ">&=", 9) or exit 2; exit(flock($f, LOCK_EX | ($ARGV[0] ? LOCK_NB : 0)) ? 0 : 1)' "${1:-}"; fi
}
if [ "$mode" = changed ]; then
  waited=0
  until take_lock nb; do
    if [ "$waited" -ge "${VERIFY_LOCK_WAIT:-180}" ]; then
      echo "verify: BUSY: another verify.sh holds the machine lock ($lock); rerun when it finishes"
      exit 75
    fi
    sleep 5; waited=$((waited + 5))
  done
else
  take_lock || { echo "verify: could not take the lock $lock" >&2; exit 2; }
fi

# --- run -------------------------------------------------------------------------------------
logs="${TMPDIR:-/tmp}"
logs="${logs%/}/vizcore-verify"   # macOS TMPDIR ends in a slash
mkdir -p "$logs"
failed=""
count=0
started=$(date +%s)

while IFS='|' read -r part name dir cmd; do
  [ -n "$part" ] || continue
  count=$((count + 1))
  log="$logs/$part-${name//+/-}.log"
  t0=$(date +%s)
  if (cd "$dir" && eval "$cmd") >"$log" 2>&1 </dev/null 9>&-; then
    printf 'PASS  %-9s %-10s %4ss\n' "$part" "$name" "$(( $(date +%s) - t0 ))"
  else
    printf 'FAIL  %-9s %-10s %4ss  (cd %s && %s)\n' "$part" "$name" "$(( $(date +%s) - t0 ))" "$dir" "$cmd"
    tail -n 40 "$log" | sed 's/^/      /'
    echo "      full log: $log"
    failed="${failed:+$failed, }$part $name"
  fi
done <<EOF
$checks
EOF

took=$(( $(date +%s) - started ))
if [ -n "$failed" ]; then
  echo "verify: FAIL ($failed) in ${took}s"
  exit 1
fi
echo "verify: PASS ($count checks, mode $mode) in ${took}s"

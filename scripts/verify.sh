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
#
# Which part a path belongs to follows the gate (.github/workflows/gate.yml): keep them in step.
set -uo pipefail

mode=changed
dry_run=false
base_ref=origin/main
files_from=""

while [ $# -gt 0 ]; do
  case $1 in
    --changed) mode=changed ;;
    --fast) mode=fast ;;
    --full) mode=full ;;
    --dry-run) dry_run=true ;;
    --base) base_ref=${2:?--base needs a ref}; shift ;;
    --files) files_from=${2:?--files needs a file or -}; shift ;;
    -h | --help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "verify: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "verify: not inside a git repository" >&2; exit 2; }
cd "$root" || exit 2

# --- which files changed ---------------------------------------------------------------------
if [ -n "$files_from" ]; then
  if [ "$files_from" = "-" ]; then files=$(cat); else files=$(cat "$files_from"); fi
  base_desc="file list"
else
  base=$(git merge-base HEAD "$base_ref" 2>/dev/null) || { echo "verify: cannot find $base_ref (try git fetch)" >&2; exit 2; }
  # Committed since the base, plus uncommitted edits, plus new untracked files.
  files=$( { git diff --name-only "$base"; git ls-files --others --exclude-standard; } | sort -u)
  base_desc="$base_ref ($(git rev-parse --short "$base"))"
fi

has() { printf '%s\n' "$files" | grep -qE "$1"; }

# A change to CI or to this script changes the checks themselves, so everything runs.
all='^\.github/workflows/|^scripts/verify\.sh$'
parts=""
if [ "$mode" = full ] || has "^frontend/|$all"; then
  parts="frontend"
fi
if [ "$mode" = full ] || has "^backend/|^frontend/src/test/demo-catalog\.json$|^frontend/src/content/gallery/will-see\.json$|^docker-compose(\.prod)?\.yml$|$all"; then
  parts="${parts:+$parts }backend"
fi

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
  esac
done

echo "mode: $mode, base: $base_desc"
echo "parts: ${parts:-none}"

if [ -z "$parts" ]; then
  echo "verify: PASS (nothing to check: no frontend or backend files changed)"
  exit 0
fi

if [ "$dry_run" = true ]; then
  printf '%s' "$checks" | while IFS='|' read -r part name dir cmd; do
    echo "would run: $part $name: (cd $dir && $cmd)"
  done
  exit 0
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
  if (cd "$dir" && eval "$cmd") >"$log" 2>&1 </dev/null; then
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

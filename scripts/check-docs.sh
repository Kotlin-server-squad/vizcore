#!/usr/bin/env bash
# scripts/check-docs.sh
# Docs are checked like code: one ERROR line per problem, with the fix.
# Called by scripts/verify.sh when *.md or docs/ changed.
set -uo pipefail
# Paths as they are, not quoted with octal escapes: a name with diacritics must match the patterns below.
git() { command git -c core.quotePath=false "$@"; }
cd "$(git rev-parse --show-toplevel)" || exit 1
ADR_DIR=docs/adr
ADR_INDEX=docs/adr/README.md
# Records of what was (lessons, old notes, finished plans and todo lists) and plans of what is yet
# to be: they name files that existed or will exist, so the path and link checks skip them.
# ADRs and the superpowers designs and handoffs are written at a point in time too.
HISTORY_RE='^(docs/lessons/|docs/plans/|docs/old/|docs/planning/|docs/todos/|docs/superpowers/|docs/adr/[0-9])'
# The Docusaurus site links pages without the .md ending; Docusaurus checks its own links when it builds.
LINK_SKIP_RE='^docs-site/'
# Tracked and new (untracked, not ignored) Markdown: the stop hook checks a document before it is staged.
# Deleted (not yet staged) files are left out: there is nothing left to check in them.
md_files() {
  { git ls-files '*.md'; git ls-files --others --exclude-standard '*.md'; } | sort -u \
    | while IFS= read -r f; do if [ -e "$f" ]; then printf '%s\n' "$f"; fi; done
}
roots=$(git ls-tree -d --name-only HEAD | paste -sd'|' -)
# Top-level files are also paths an agent follows (AGENTS.md, docker-compose.yaml, ...).
files_re=$(git ls-tree --name-only HEAD | grep -vxE "$roots" | sed 's/\./\\./g' | paste -sd'|' -)

errs=$(
  # 1. Backticked repo paths that do not exist
  md_files | grep -vE "$HISTORY_RE" | while read -r f; do
    grep -oE "\`(($roots)/[^\` ]+|($files_re))\`" "$f" | tr -d '`' | sort -u | while read -r p; do
      case $p in *'*'*|*'<'*|*'{'*|*'…'*) continue ;; esac
      case $p in *'...'*) echo "ERROR $f: shorthand path $p; write the full path"; continue ;; esac
      p=${p%%#*}; p=${p%%:*}
      # Generated, gitignored paths (installed skills, build output) exist only after setup.
      # (a directory pattern such as ".claude/skills/" only matches with the trailing slash)
      { git check-ignore -q "$p" 2>/dev/null || git check-ignore -q "${p%/}/" 2>/dev/null; } && continue
      [ -e "$p" ] || echo "ERROR $f: $p does not exist; fix the path or drop the reference"
    done
  done

  # 2. ADRs: a "**Status:**" line, listed in the decision index
  [ -f "$ADR_INDEX" ] || echo "ERROR $ADR_INDEX is missing (the decision index AGENTS.md points to)"
  for a in "$ADR_DIR"/[0-9][0-9][0-9]-*.md; do
    [ -e "$a" ] || continue
    base=$(basename "$a")
    grep -qF "$base" "$ADR_INDEX" 2>/dev/null || echo "ERROR $ADR_INDEX does not list $base"
    # "**Status:** Accepted", or a "## Status" heading with the value on the next non-empty line
    grep -qE '^\*\*Status:\*\* *[^ ]' "$a" \
      || awk '/^#+ *Status *$/ { s = 1; next } s && NF { found = 1; exit } END { exit !found }' "$a" \
      || echo "ERROR $a: no '**Status:** <Proposed|Accepted|Superseded by …>' line or '## Status' section"
  done

  # 3. Tracked files that .gitignore says must stay local
  git ls-files -ci --exclude-standard | sed 's/^/ERROR tracked but gitignored: /'

  # 4. Relative links to files that do not exist (web addresses are not checked)
  md_files | grep -vE "$HISTORY_RE" | grep -vE "$LINK_SKIP_RE" | while IFS= read -r f; do
    # shellcheck disable=SC2016  # backticks are Markdown here
    sed -E 's/`[^`]*`//g' "$f" | grep -oE '\]\([^)]+\)' | sed -E 's/^\]\(<?//; s/>?\)$//; s/ +"[^"]*"$//' | sort -u \
      | while IFS= read -r l; do
        case $l in *://*|mailto:*|\#*) continue ;; esac
        l=${l%%#*}; l=${l//%20/ }
        case $l in /*) t=.$l ;; *) t=$(dirname "$f")/$l ;; esac
        [ -e "$t" ] || echo "ERROR $f: broken link $l"
      done
  done
)
[ -z "$errs" ] && { echo "ok docs"; exit 0; }
printf "%s\n" "$errs"
exit 1

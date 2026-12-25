#!/usr/bin/env bash
# scripts/agent-stop-gate.sh
# Tool-neutral stop gate: the agent is not done until scripts/verify.sh --changed passes.
# Blocks by printing {"decision":"block","reason":...} on stdout and exiting 0, the
# convention Claude Code (Stop) and Codex (Stop) both accept.
# Gives up after 3 failing rounds so a human takes over. Without jq it blocks with a fixed text.
set -uo pipefail
in=$(cat)
sid=$(jq -r '.session_id // .sessionId // "default"' <<<"$in" 2>/dev/null || echo default)
block() {
  if command -v jq >/dev/null; then jq -n --arg r "$1" '{decision: "block", reason: $r}'
  # Without jq the output cannot be quoted safely: a fixed text, never silence.
  else printf '%s\n' '{"decision":"block","reason":"scripts/verify.sh --changed did not pass, and jq is missing, so its output cannot be shown here. Install jq, run scripts/verify.sh --changed and fix what it reports."}'; fi
}
# Resolve the repo from git, not from a tool-specific variable such as $CLAUDE_PROJECT_DIR
# (it may be a linked worktree); outside this project, fall back to the checkout the hook lives in.
top=$(git rev-parse --show-toplevel 2>/dev/null)
[ -n "$top" ] && [ -x "$top/scripts/verify.sh" ] || top=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$top" || exit 0
counter="$(git rev-parse --git-dir)/stop-gate-${sid//[^A-Za-z0-9_-]/_}"
n=$(cat "$counter" 2>/dev/null || echo 0)

out=$(scripts/verify.sh --changed 2>&1); rc=$?
busy="$counter-busy"
if [ "$rc" -eq 0 ]; then rm -f "$counter" "$busy"; exit 0; fi
if [ "$rc" -eq 75 ]; then
  # Busy, not failed: block without spending a failure round, at most three times.
  b=$(cat "$busy" 2>/dev/null || echo 0)
  if [ "$b" -ge 3 ]; then
    rm -f "$busy"; exit 0
  elif [ "$b" -eq 2 ]; then
    echo 3 >"$busy"
    block "verify.sh could not run: another run has held the machine lock for three rounds. Tell the human the change is unverified and that a verify run may be stuck, then finish."
  else
    echo $((b + 1)) >"$busy"
    block "scripts/verify.sh is busy: another run holds the machine lock (busy round $((b + 1)) of 3). Run scripts/verify.sh --changed yourself (it waits for the lock), fix anything it reports, then finish again."
  fi
  exit 0
fi
rm -f "$busy"
if [ "$n" -ge 3 ]; then
  # Stop blocking. AGENTS.md tells the agent to report the failure and ask a human.
  rm -f "$counter"; exit 0
fi
echo $((n + 1)) >"$counter"
block "scripts/verify.sh --changed failed (round $((n + 1)) of 3). Fix the cause; do not weaken the check, skip the test or widen a timeout.
$(printf '%s\n' "$out" | tail -n 60)"

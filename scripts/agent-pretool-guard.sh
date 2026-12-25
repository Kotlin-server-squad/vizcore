#!/usr/bin/env bash
# scripts/agent-pretool-guard.sh
# PreToolUse guard (Claude Code: Bash and the edit tools; Codex: shell and apply_patch). Reads the
# hook JSON on stdin; exit 2 with a reason on stderr blocks the call. The rules are in
# agent-pretool-guard.py, their cases in harness-test.py.
set -uo pipefail
command -v python3 >/dev/null || {
  echo "Blocked by scripts/agent-pretool-guard.sh: python3 is missing, so this call cannot be checked. Install python3." >&2
  exit 2
}
# Any end other than "allowed" blocks: a crash of the guard must not open the door.
python3 -I "$(dirname "${BASH_SOURCE[0]}")/agent-pretool-guard.py" || exit 2

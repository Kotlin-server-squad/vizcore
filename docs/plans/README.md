# Plans

Plans of the autonomous kit, one file per phase. Each step has a number, `**Done when:**`, `**Check:**`
and `**Scope:**` (see `~/.claude/autonomous/plan.py`). Lint a plan with
`AUTONOMOUS_PLAN_FILE=docs/plans/<plan>.md python3 ~/.claude/autonomous/plan.py lint` (a path given as an
argument is ignored) and merge it before the launch. The owner approves a plan by merging it.

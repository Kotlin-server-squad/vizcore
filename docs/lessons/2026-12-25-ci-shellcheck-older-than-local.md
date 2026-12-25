---
id: L-20261225-ci-shellcheck-older-than-local
date: 2026-12-25
type: bug
status: resolved
area: ci
tags: [ci, tool-versions, shellcheck, onboarding]
weight: normal
promoted_to: ""
decided_by: "Claude (mechanical)"
cost: "two red gate runs on #341"
evidence: [".github/workflows/gate.yml (repo job)", "gate runs 51774434473 and 51776240664 on #341"]
---

# The gate's shellcheck was older than the local one, so scripts that passed locally failed in CI

## What happened

`scripts/verify.sh --full` passed locally with shellcheck 0.11.0. In the gate's repo job, which used
the shellcheck that comes with the ubuntu-24.04 image, it failed twice on existing scripts: first SC2317
on a trap-only function (0.11.0 calls it SC2329), then SC2015 on `[ -n "$PID" ] && kill … || true`, which
0.11.0 no longer reports.

## Why it mattered

The point of verify.sh is that agents, hooks and CI give the same answer. With two shellcheck versions,
a local PASS did not predict CI, and fixing one version's findings would only reveal the other's.

## How we resolved it

The repo job downloads shellcheck 0.11.0 with a checked sha256, like actionlint. jq and python3 still
come from the image; their results do not depend on the version for our checks.

## What we learned

- When CI runs a linter that verify.sh also runs locally, pin its version in CI to the local one —
  because linters add, rename and drop warnings between releases, and the image's copy changes without notice.

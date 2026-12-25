---
id: L-20261225-docs-check-on-years-of-old-docs
date: 2026-12-25
type: process
status: resolved
area: docs
tags: [docs, check-docs, onboarding, history]
weight: normal
promoted_to: ""
decided_by: "Claude (mechanical), within the onboarding plan Jiri approved with 'go'"
cost: ""
evidence: ["scripts/check-docs.sh (HISTORY_RE, LINK_SKIP_RE)", "docs/adr/README.md"]
---

# The docs check found 223 errors in vizcore's existing docs: most were history, not mistakes

## What happened

planwave's `scripts/check-docs.sh`, run on vizcore, printed 223 errors. Most came from old notes and
plans (`docs/old/`, `docs/planning/`, `docs/todos/`, `docs/superpowers/plans/`) that name files as they
were or were meant to be, from the Docusaurus site (links without `.md`), from 29 ADRs with a `## Status`
heading instead of a `**Status:**` line, and from the missing ADR index.

## Why it mattered

A check that fails on day one for old text gets switched off. Rewriting years of notes to satisfy it
would change records that describe the past.

## How we resolved it

Old notes, plans, ADRs and designs count as history (skipped by the path and link checks); the
Docusaurus pages skip the link check (Docusaurus checks its own links); the ADR check accepts both
status forms; `docs/adr/README.md` now lists every ADR. One current design doc named a file that never
existed and was corrected (`docs/topics/FLATMAP_DESIGN.md`). The check now passes.

## What we learned

- When a docs check comes to a repo with old docs, sort the errors by folder first and mark the
  history folders — because only the documents agents follow today need to be exact.

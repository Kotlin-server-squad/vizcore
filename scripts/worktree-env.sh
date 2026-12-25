#!/usr/bin/env bash
# source scripts/worktree-env.sh
# Ports for running the app, so parallel git worktrees on one machine, and the Hetzner agent boxes
# (they share one network namespace), do not collide, and never meet the ports other apps own
# (3000, 5173, 8080, 13001, 18081: AGENTS.md).
#   Main checkout: shift 0 (backend 18100, frontend 13100).
#   Linked worktree: a stable shift of 10..1000 derived from its path.
#   VIZCORE_PORT_SHIFT set by the caller (a box's environment) wins over both.
# A variable the caller already set is kept as it is. Sourced: never exits the caller's shell.
# Use: source scripts/worktree-env.sh
#      (cd backend && PORT=$BACKEND_PORT ./gradlew :run)
#      (cd frontend && VITE_PROXY_TARGET=http://localhost:$BACKEND_PORT pnpm dev --port $FRONTEND_PORT)

_vz_top=$(git rev-parse --show-toplevel 2>/dev/null) || _vz_top=$PWD
_vz_gd=$(git -C "$_vz_top" rev-parse --absolute-git-dir 2>/dev/null)
_vz_cd=$(git -C "$_vz_top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)

if [[ -n ${VIZCORE_PORT_SHIFT:-} ]]; then
  _vz_shift=$VIZCORE_PORT_SHIFT
elif [[ -z $_vz_gd || $_vz_gd == "$_vz_cd" ]]; then
  _vz_shift=0
else
  _vz_sum=$(printf '%s' "$_vz_top" | cksum | cut -d' ' -f1)
  _vz_shift=$(( (_vz_sum % 100 + 1) * 10 ))
fi

export VIZCORE_PORT_SHIFT=$_vz_shift
# 18100 and 13100 + a shift up to 1000 (a box may set up to 2000) stay clear of 18081 and 13001.
export BACKEND_PORT=${BACKEND_PORT:-$((18100 + _vz_shift))}
export FRONTEND_PORT=${FRONTEND_PORT:-$((13100 + _vz_shift))}
unset _vz_top _vz_gd _vz_cd _vz_shift _vz_sum

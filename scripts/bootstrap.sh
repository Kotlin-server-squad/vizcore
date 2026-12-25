#!/usr/bin/env bash
# scripts/bootstrap.sh: one command from a fresh clone or worktree to a working scripts/verify.sh.
# Git hooks, the toolchain, the frontend dependencies, the repo-pinned skills (skills-lock.json).
# No Docker needed: verify.sh runs no container (the compose smoke test is CI's smoke.yml).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
fail() { echo "ERROR $*"; exit 1; }

git config core.hooksPath .githooks
echo "ok git hooks (.githooks: pre-commit, commit-msg, pre-push)"

# Java: Gradle's daemon asks for the JDK in backend/gradle/gradle-daemon-jvm.properties (25).
# There is no toolchain download: that JDK must be installed where Gradle detects it (SDKMAN,
# Homebrew, JAVA_HOME_25 on a CI runner).
java=$(sed -n 's/^toolchainVersion=//p' backend/gradle/gradle-daemon-jvm.properties)
java -version >/dev/null 2>&1 || fail "no JDK on the PATH (Gradle needs 17+ to start, and a JDK $java for its daemon)."
(cd backend && ./gradlew -q javaToolchains 2>/dev/null) | grep -E "Language Version:[[:space:]]+$java\$" >/dev/null \
  || fail "Gradle finds no JDK $java (./gradlew javaToolchains lists what it sees). Install one: sdk install java $java-tem, or brew install --cask temurin@$java."
echo "ok java (Gradle sees a JDK $java)"

# Node (.nvmrc or newer) and pnpm 10 (the root package.json pins pnpm@10.28.0 for CI and corepack).
node=$(cat .nvmrc)
node_major=$(node -v 2>/dev/null | sed -E 's/^v([0-9]+).*/\1/') || true
[[ "${node_major:-0}" -ge $node ]] || fail "Node $node+ required (found ${node_major:-none})."
pnpm_major=$(pnpm -v 2>/dev/null | cut -d. -f1) || true
[[ "${pnpm_major:-0}" -ge 10 ]] || fail "pnpm 10+ required (found ${pnpm_major:-none}): npm install -g pnpm@10.28.0"
(cd frontend && pnpm install --frozen-lockfile >/dev/null)
echo "ok node $(node -v), pnpm $(pnpm -v), frontend dependencies"

# Third-party skills pinned in skills-lock.json, installed into .agents/skills (gitignored;
# .claude/skills links there, Codex reads .agents/skills itself). The skills CLI version is pinned
# here; each skill is pinned to a commit and a content hash in the lock. To add one (owner):
#   DISABLE_TELEMETRY=1 npx -y skills@1.11.0 add <owner/repo> -s <skill> -a claude-code codex -y
if [[ ${BOOTSTRAP_SKILLS:-1} == 1 ]]; then
  DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 npx -y skills@1.11.0 install --frozen-lockfile -a claude-code codex </dev/null >/dev/null 2>&1 \
    || fail "skills install from skills-lock.json failed (network?). BOOTSTRAP_SKILLS=0 skips it."
  echo "ok skills ($(find .agents/skills -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ') from skills-lock.json)"
fi

command -v jq >/dev/null || fail "jq missing (verify.sh and the agent stop gate need it): brew install jq"
command -v shellcheck >/dev/null || fail "shellcheck missing (verify.sh checks shell scripts): brew install shellcheck"
command -v actionlint >/dev/null || fail "actionlint missing (verify.sh checks workflows): brew install actionlint"
command -v python3 >/dev/null || fail "python3 missing (the agent guard and the harness cases need it)."
echo "ok jq, shellcheck, actionlint, python3"
echo "ok bootstrap. Next: scripts/verify.sh --fast"

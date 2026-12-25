#!/usr/bin/env bash
# .github/guards/harness-guard.sh
# Executed from the BASE branch checkout against the PR head, so a pull request cannot
# weaken the script that judges it. Each failure prints one ERROR line with the fix.
# Labels (allow-test-removal, harness-change) are applied by a human only.
# Copied from planwave's guard (PR 1, after writewave PR 120). vizcore has backend/ with its SDK
# modules (JUnit, kotlin-test, detekt, ktlint), intellij-plugin/ and frontend/ (Vitest, ESLint).
# No Flyway migrations, so planwave's migration check is left out.
set -uo pipefail
# No `grep -q` at the end of a pipe: it exits at the first match, the writer gets SIGPIPE, and
# pipefail turns the match into a failure, so a big diff passed every check (flowwave, 2026-12-05).
# Paths as they are, not quoted with octal escapes: a name with diacritics must match the patterns below.
git() { command git -c core.quotePath=false "$@"; }
base=${BASE_SHA:?set BASE_SHA to the pull request base commit}
# Fail closed: a base or head git cannot read would turn every count into 0 and every diff empty.
git cat-file -e "$base^{commit}" 2>/dev/null || { echo "ERROR harness guard: cannot read the base commit $base (fetch it: fetch-depth 0)"; exit 1; }
git cat-file -e "HEAD^{commit}" 2>/dev/null || { echo "ERROR harness guard: cannot read HEAD"; exit 1; }
git diff --quiet "$base" HEAD -- . >/dev/null 2>&1; [ $? -le 1 ] || { echo "ERROR harness guard: git diff $base HEAD fails"; exit 1; }
fail=0
err() { echo "ERROR $*"; fail=1; }
allowed() { [ "${!1:-false}" = true ]; }

# .spec as well as .test: Vitest's default include takes both, even if vitest.config.ts names one.
TEST_PATHS=(':(glob)backend/**/src/test/**' ':(glob)intellij-plugin/src/test/**' ':(glob)frontend/**/*.test.*' ':(glob)frontend/**/*.spec.*' ':(glob)frontend/e2e/**')
TEST_FILE_RE='(^backend/(.+/)?src/test/|^intellij-plugin/src/test/|\.(test|spec)\.[jt]sx?$|^frontend/e2e/)'
BACKEND_TESTS=("${TEST_PATHS[@]:0:2}")
FRONTEND_TESTS=("${TEST_PATHS[@]:2}")
# test.fail/fails/todo/fixme mark a known failure, skipIf/runIf skip on a condition: like a skip,
# they hide a broken behaviour (Vitest and Playwright)
# (backend and frontend apart: `stream().skip(1)` in Kotlin skips no test). [[:blank:]]*: JavaScript
# allows a space before the call, `it.skip ('case', fn)`.
SKIP_BACKEND_RE='@Disabled|@Ignore|@(Enabled|Disabled)(If|On|For|In)[A-Za-z]*|assumeTrue|assumeFalse|assumingThat'
SKIP_FRONTEND_RE='\.(skip|only|todo)[[:blank:]]*(\(|\.|<)|\.(skipIf|runIf|fixme)[[:blank:]]*\(|(^|[^A-Za-z_])x(it|describe)[[:blank:]]*\(|(it|test)\.fails?[[:blank:]]*(\(|\.)|(^|[^A-Za-z_])(skip|only|fails|fixme) *: *true|(it|test|describe)[.a-z]*\(.*[^A-Za-z_]todo *: *true'
SLEEP_RE='Thread\.sleep|delay\([0-9]|setTimeout\(|waitForTimeout\(|withTimeout\(|sleep\('
TEST_CONFIGS=(':(glob)backend/**/build.gradle.kts' intellij-plugin/build.gradle.kts frontend/vite.config.ts ':(glob)frontend/vitest.config.*' frontend/playwright.config.ts)
# `retry: false` and 0 switch retries off (the usual TanStack Query set-up in tests).
RETRY_TEST_RE='@RetryingTest|@RepeatedTest|(retry|retries) *: *([^0f[:space:]]|f[^a[:space:]])|this\.retries\('
RETRY_CONF_RE='(^|[^A-Za-z_.-])retry *: *[^0[:space:]]|retries *: *[^0[:space:]]|maxRetries|retry *\{'
LINT_CONFIGS=(':(glob)frontend/eslint.config.*' ':(glob)frontend/tsconfig*.json' ':(glob)**/.editorconfig' backend/detekt.yml ':(glob)**/detekt-baseline.xml')
# Inline lint suppressions: the debt may only shrink.
SUPPRESS_RE='eslint-disable|@ts-ignore|@ts-expect-error|@ts-nocheck|@Suppress\(|@file:Suppress|ktlint-disable'
SUPPRESS_PATHS=(':(glob)frontend/src/**' ':(glob)frontend/e2e/**' ':(glob)backend/**/src/**' ':(glob)intellij-plugin/src/**')
HARNESS=(AGENTS.md CLAUDE.md .claude/settings.json .codex .github .githooks .gitleaksignore
         scripts/verify.sh scripts/verify.test.sh scripts/check-docs.sh scripts/agent-stop-gate.sh scripts/agent-pretool-guard.sh
         scripts/agent-pretool-guard.py scripts/harness-test.py
         scripts/bootstrap.sh scripts/protected-paths.txt skills-lock.json
         renovate.json .nvmrc backend/gradle/gradle-daemon-jvm.properties
         ':(glob)frontend/vitest.config.*' ':(glob)frontend/vitest.workspace.*' ':(glob)frontend/playwright.config.*'
         frontend/pnpm-workspace.yaml backend/gradlew backend/gradle.properties backend/settings.gradle.kts backend/buildSrc
         backend/gradle/wrapper backend/config ':(glob)**/ktlint/baseline.xml' backend/detekt.yml ':(glob)**/detekt-baseline.xml' ':(glob)**/.shellcheckrc' ':(glob)**/shellcheckrc')

# --text: a `-diff` or `binary` line in .gitattributes must not hide a file from these checks.
diff_text() { git diff --text --no-textconv --no-ext-diff "$@"; }
count() { git grep --text --no-textconv -cE "$2" "$1" -- "${@:3}" 2>/dev/null | awk -F: '{s += $NF} END {print s + 0}'; }

# Whole-line comments: "// ...", "* ..." and "/* ..." with no code after a "*/". Judged line by line, without
# tracking blocks, so comment marks inside strings hide no code; a comment behind code still counts.
COMMENT_LINE_RE='^[[:space:]]*(//|(/\*|\*([[:space:]]|$))([^*]|\*+[^*/])*(\*+/[[:space:]]*)?$)'
count_code() { git grep --text --no-textconv -hE "$2" "$1" -- "${@:3}" 2>/dev/null | grep -cvE "$COMMENT_LINE_RE"; }

# 1. Inline lint suppressions must not grow
b=$(count "$base" "$SUPPRESS_RE" "${SUPPRESS_PATHS[@]}"); h=$(count HEAD "$SUPPRESS_RE" "${SUPPRESS_PATHS[@]}")
[ "$h" -le "$b" ] || err "inline lint suppressions (eslint-disable, @ts-ignore, @Suppress, ...) grew from $b to $h. Fix the finding; do not suppress it."

# 2. No new skip or focus markers in tests
if diff_text -U0 "$base" -- "${BACKEND_TESTS[@]}" | grep -E '^\+' | grep -E "$SKIP_BACKEND_RE" >/dev/null \
  || diff_text -U0 "$base" -- "${FRONTEND_TESTS[@]}" | grep -E '^\+' | grep -E "$SKIP_FRONTEND_RE" >/dev/null; then
  err "new skip/only/assume/todo/fails marker in a test. Fix the test, or delete it with a written reason (needs allow-test-removal)."
fi

# 3. Deleted test files need a human label. --no-renames: a moved or renamed test file counts
# too, since the new name may be outside the runner's discovery (history.spec.ts -> history.ts).
# A file without test cases (a support class, a fixture) is not a test file.
TEST_CASE_RE='@Test([^A-Za-z]|$)|@(Parameterized|Repeated)Test|@Test(Factory|Template)|(^|[^A-Za-z_.])(it|test)(\.(each|for|concurrent|sequential))*[[:blank:]]*[(<`]'
# Reads code, prints its lines without comments: a commented-out test is a removed test.
uncommented() {
  awk '/^[[:space:]]*\/\*/ { c = 1 } { if (!c && $0 !~ /^[[:space:]]*\/\//) print } /\*\// { c = 0 }'
}
# cases_in <commit> <file>: the number of test cases in one file at that commit (0 when absent).
cases_in() { git show "$1:$2" 2>/dev/null | uncommented | grep -cE "$TEST_CASE_RE"; }
removed_tests=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  git show "$base:$f" 2>/dev/null | uncommented | grep -E "$TEST_CASE_RE" >/dev/null && removed_tests=1
done < <(git diff --diff-filter=D --no-renames --name-only "$base" | grep -E "$TEST_FILE_RE")
if [ "$removed_tests" = 1 ] && ! allowed ALLOW_TEST_REMOVAL; then
  err "test files deleted, moved or renamed. A maintainer must apply the allow-test-removal label."
fi

# 3b. Test cases removed from files that stay: per file, the number of test markers must not
# shrink. Per file, not repo-wide: a new test elsewhere must not hide a removed one (Codex review).
shrunk=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  b=$(cases_in "$base" "$f"); h=$(cases_in HEAD "$f")
  [ "$h" -lt "$b" ] && shrunk="$shrunk $f ($b -> $h)"
done < <(git diff --diff-filter=M --no-renames --name-only "$base" HEAD | grep -E "$TEST_FILE_RE")
if [ -n "$shrunk" ] && ! allowed ALLOW_TEST_REMOVAL; then
  err "test cases removed from:$shrunk. Keep the tests, or a maintainer applies allow-test-removal with the reason in the PR."
fi

# 4. Sleeps and timeouts in tests, and test retries, must not grow
b=$(count "$base" "$SLEEP_RE" "${TEST_PATHS[@]}"); h=$(count HEAD "$SLEEP_RE" "${TEST_PATHS[@]}")
[ "$h" -le "$b" ] || err "sleeps/timeouts in tests grew from $b to $h. Inject a clock or await a signal instead."
b=$(( $(count_code "$base" "$RETRY_TEST_RE" "${TEST_PATHS[@]}") + $(count "$base" "$RETRY_CONF_RE" "${TEST_CONFIGS[@]}") ))
h=$(( $(count_code HEAD "$RETRY_TEST_RE" "${TEST_PATHS[@]}") + $(count HEAD "$RETRY_CONF_RE" "${TEST_CONFIGS[@]}") ))
[ "$h" -le "$b" ] || err "test retries grew from $b to $h. A retry hides a flake; fix the cause or quarantine the test."

# 5. Harness, agent instructions and lint config judge the change, so the change may not edit them
if git diff --name-only "$base" -- "${HARNESS[@]}" "${LINT_CONFIGS[@]}" | grep . >/dev/null && ! allowed ALLOW_HARNESS_CHANGE; then
  err "harness, agent-instruction or lint config files changed. A maintainer must apply the harness-change label."
fi

# 6. The Gradle builds run the checks. Dependencies and versions may change; any other line
# (test filters, ignoreFailures, a disabled task, compiler flags) needs the label.
# Every build file of backend/ (root and SDK modules) and intellij-plugin/, at the base and at HEAD.
build_files() { git ls-tree -r --name-only "$1" -- backend intellij-plugin | grep -E '(^|/)build\.gradle\.kts$'; }
build_rules() {
  { build_files "$base"; build_files HEAD; } | sort -u | while IFS= read -r f; do echo "== $f"; build_rules_of "$1" "$f"; done
}
build_rules_of() {
  git show "$1:$2" 2>/dev/null | sed -E 's/[[:space:]]+$//; s/version "[^"]*"$/version/; s/^version = "[^"]*"$/version/' \
    | grep -vE '^[[:space:]]*(//.*)?$|^[[:space:]]*(test)?([iI]mplementation|[rR]untimeOnly|[cC]ompileOnly)\("[^"]*"\)$'
}
if [ "$(build_rules "$base")" != "$(build_rules HEAD)" ] && ! allowed ALLOW_HARNESS_CHANGE; then
  err "a backend/ or intellij-plugin/ build.gradle.kts changed beyond dependencies and versions. A maintainer must apply the harness-change label."
fi
exit $fail

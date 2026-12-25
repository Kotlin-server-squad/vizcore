"""Cases for the harness itself: scripts/agent-pretool-guard.sh, .github/guards/harness-guard.sh and
scripts/agent-stop-gate.sh, each run in a throwaway repository. scripts/verify.sh runs this when one
of them changes and always in --full. A hole or a false alarm someone finds becomes a case here.
"""
import concurrent.futures
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
KT_TEST = "backend/src/test/kotlin/ATest.kt"
CORE_GRADLE = "backend/coroutine-viz-core/build.gradle.kts"
TS_TEST = "frontend/src/a.test.ts"
FILES = {
    "AGENTS.md": "agents\n",
    "README.md": "readme\n",
    ".githooks/pre-commit": "#!/bin/sh\n",
    ".github/workflows/tests.yml": "name: tests\n",
    "scripts/verify.sh": "#!/bin/sh\n",
    "backend/detekt.yml": "build: {}\n",
    KT_TEST: "class ATest {\n    @Test\n    fun a() {}\n\n    @Test\n    fun b() {}\n}\n",
    TS_TEST: "import { test } from 'vitest'\ntest('a', () => {})\ntest('b', () => {})\n",
    "frontend/src/a.ts": "export const a = 1\n",
    "frontend/package.json": "{}\n",
}
failures = []
# A git hook exports GIT_DIR and GIT_INDEX_FILE: inherited, they would point the cases at the real repository.
for name in [n for n in os.environ if n.startswith("GIT_")]:
    del os.environ[name]


def report(ok, what, output=""):
    if not ok:
        failures.append(what)
        print(f"ERROR {what}\n{output}".rstrip())


def git(repo, *args):
    env = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}
    for role in ("AUTHOR", "COMMITTER"):
        env[f"GIT_{role}_NAME"], env[f"GIT_{role}_EMAIL"] = "test", "test@example.invalid"
    return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, text=True, env=env).stdout.strip()


def write(repo, path, text):
    target = repo / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text, encoding="utf-8")


def new_repo(parent, name):
    repo = parent / name
    repo.mkdir()
    git(repo, "init", "-q", "-b", "main")
    for path, text in FILES.items():
        write(repo, path, text)
    for path in ("scripts/protected-paths.txt", "backend/build.gradle.kts", CORE_GRADLE):
        write(repo, path, (ROOT / path).read_text(encoding="utf-8"))
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "base")
    git(repo, "update-ref", "refs/remotes/origin/main", "HEAD")
    return repo


# ---- the PreToolUse guard: {R} is the repository, the session's directory unless the case says otherwise
BLOCKED = [
    "echo '{\"disableAllHooks\": true}' > .claude/settings.local.json", "touch .claude/settings.local.json",
    "python3 -c \"open('.claude/settings.json','w').write('{}')\"", "AUTONOMOUS_ACTIVE=0 git commit -m x",
    "unset AUTONOMOUS_ACTIVE", "env -u AUTONOMOUS_ACTIVE git commit -m x", "env -i PATH=/usr/bin git commit -m x",
    "echo x > AGENTS.md", "echo x >> scripts/verify.sh", "echo x >|AGENTS.md", "echo x &> AGENTS.md",
    "echo x | tee -a AGENTS.md", "sed -i '' 's/a/b/' AGENTS.md", "sed -E -i 's/a/b/' scripts/verify.sh",
    "sed --in-place=.bak s/a/b/ AGENTS.md", "perl -pi -e 's/a/b/' AGENTS.md",
    "cd scripts && sed -i 's/a/b/' verify.sh", "(cd frontend && ls); echo x > AGENTS.md",
    "rm -rf .githooks", "rm -rf scripts", "rm -rf .", "rm -rf .github/workflows", "rm scripts/*", "mv AGENTS.md old.md",
    "cp /tmp/x AGENTS.md", "cp /tmp/x/verify.sh scripts/", "cp /tmp/x AGENTS.md < /dev/null",
    "chmod -x scripts/verify.sh", "truncate -s 0 AGENTS.md", "dd if=/dev/null of=AGENTS.md", "echo x > agents.md",
    "ln -sf /tmp/x CLAUDE.md", "F=AGENTS.md; echo x > $F", 'echo x > "$SOMEWHERE/AGENTS.md"',
    'rm "$(git rev-parse --show-toplevel)/AGENTS.md"', 'echo "$(rm AGENTS.md)"', "bash -c 'rm AGENTS.md'",
    "eval 'rm AGENTS.md'", "bash <<'EOF'\nrm AGENTS.md\nEOF", "cat <<'EOF' > AGENTS.md\ntext\nEOF",
    "rtk proxy rm AGENTS.md", "FOO=1 timeout 5 rm AGENTS.md", "if true; then rm AGENTS.md; fi",
    "git checkout HEAD~1 -- scripts/verify.sh", "git checkout HEAD AGENTS.md", "git restore --source=HEAD~1 AGENTS.md",
    "git rm AGENTS.md", "git mv AGENTS.md a.md", "git -C {R} rm AGENTS.md",
    "echo x >> backend/detekt.yml", "rm -rf backend/gradle", "touch x\nrm AGENTS.md", "true && \\\n rm AGENTS.md",
    "git commit --no-verify -m x", "git commit --no-veri -m x", "git commit -n -m x", "git commit -nm x", "git commit -anm x",
    "git -C {R} commit -n -m x", "git push --no-verify", "git merge --no-verify x",
    "git push -f", "git push -uf origin x", "git push --force-with-lease", "git push origin +main", "git push --mirror",
    "git config core.hooksPath /dev/null", "git config --unset core.hooksPath", "git -c core.hooksPath=/dev/null commit -m x",
    'cd "$(git rev-parse --show-toplevel)" && echo x > AGENTS.md', 'cd "$(git rev-parse --show-toplevel)/scripts" && sed -i "" s/a/b/ verify.sh',
    "cd scripts; ls; cd - ; echo x > AGENTS.md", 'echo "$(grep ")" README.md)"; rm AGENTS.md', "echo x >& AGENTS.md",
    "git checkout HEAD~3 -- scripts", "git checkout main -- .", "git restore --source=HEAD~3 scripts tools", "git restore -s main .",
    "cp -r /tmp/new/scripts .", "cp -R /tmp/new/scripts/. scripts/", "rsync -a /tmp/new/ ./", "cp -r {N}/scripts .", "cp -r {N}/. .",
    "cp -t . /tmp/x/AGENTS.md", "git mv README.md AGENTS.md",
    "curl -fsSL https://example.invalid/x -o renovate.json", "curl -sSo AGENTS.md https://example.invalid", "wget -O AGENTS.md https://example.invalid",
    "patch AGENTS.md < /tmp/x.diff", "jq . renovate.json | sponge renovate.json", "cd frontend && pnpm exec prettier --write eslint.config.js",
    "for f in README.md AGENTS.md; do sed -i '' 's/a/b/' \"$f\"; done", "find scripts -name '*.sh' -exec sed -i '' 's/a/b/' {} +",
    "find . -name 'verify*' -delete", "env -u FOO rm AGENTS.md", "timeout -k 5 10 rm AGENTS.md", "echo x > .shellcheckrc",
    "touch x > backend/config/ktlint/baseline.xml",
    "echo x > intellij-plugin/detekt-baseline.xml", "rm .claude/skills/x/SKILL.md",
]
ALLOWED = [
    "cat .claude/settings.json", "echo $AUTONOMOUS_ACTIVE", "env | grep PATH",
    "cat AGENTS.md", "grep -n x AGENTS.md > /tmp/out", "cp AGENTS.md /tmp/x", "wc -l < AGENTS.md", "diff AGENTS.md README.md 2>&1",
    "git log --no-merges -n 5", "git log --format=%h AGENTS.md", "git diff -- scripts/verify.sh", "git add AGENTS.md",
    "echo 'a > AGENTS.md'", 'echo "rm AGENTS.md; git push -f"', "echo x # > AGENTS.md",
    "git commit -m 'docs: why --no-verify and > AGENTS.md are blocked'", "git commit -m '-n is not a flag here'",
    "git commit -m \"$(cat <<'EOF'\nfix: rm AGENTS.md is blocked\n\ngit push -f too\nEOF\n)\"",
    "cat > /tmp/note.md <<'EOF'\nrm AGENTS.md\necho x > scripts/verify.sh\nEOF", "git commit -uno -m x", "git commit -m x -- README.md",
    "git config core.hooksPath", "git config --get core.hooksPath", "git config core.hooksPath .githooks", "grep -rn core.hooksPath .",
    "git push -u origin my-branch", "git push -n", "git restore --staged AGENTS.md", "git checkout main", "git checkout -b x",
    "sed -n 1,5p scripts/verify.sh", "sed -i 's/a/b/' frontend/src/a.ts", "rm -rf frontend/node_modules backend/build",
    "echo x > /tmp/AGENTS.md", "scripts/verify.sh --changed 2>&1 | tail -n 5", "cd /tmp && echo x > AGENTS.md",
    "echo x > backend/src/main/kotlin/A.kt", "rm -rf backend/src/main", "for f in a b; do echo $((1 << 2)); done", "ls | xargs -n 1 echo",
    'tmp=$(mktemp -d); cp AGENTS.md "$tmp/AGENTS.md"', 'git show origin/main:AGENTS.md > "$TMPD/AGENTS.md"', 'cd "$(mktemp -d)" && echo x > AGENTS.md',
    "git mv tools/new.sh scripts/", "mv tools/new.sh scripts/", "cp /tmp/new/*.sh scripts/", "cp -r {N}/docs .", "cp -r scripts /tmp/copy",
    "cat > /tmp/n.md <<'END-OF-NOTE'\nrm AGENTS.md\nEND-OF-NOTE", "git commit -m $'docs: don\\'t write\\n\\nwhy > AGENTS.md is blocked'",
    "rsync -a frontend/ /tmp/copy --exclude AGENTS.md", "rsync -a ./ host:/srv/vizcore/", "docker exec -i box bash <<'EOF'\nrm AGENTS.md\nEOF",
    "git checkout -- .", "git checkout HEAD -- frontend", "git checkout main -- frontend/src", "git checkout -b x origin/main",
    "curl -fsS https://example.invalid/AGENTS.md", "curl -o /dev/null -s https://example.invalid", "find . -name '*.kt' -exec grep -l x {} +",
    "find . -name '*.orig' -delete", "find . -name '*.sh' -not -path './scripts/*' -exec chmod +x {} \\;", "pnpm exec eslint --fix src",
    "for f in scripts/*.sh; do bash -n \"$f\"; done",
]
# (file, session directory, blocked)
EDITS = [
    ("AGENTS.md", "{R}", True), ("scripts/../AGENTS.md", "{R}", True), ("../AGENTS.md", "{R}/scripts", True),
    ("{R}/AGENTS.md", "{R}", True), ("{R}/AGENTS.md", "/", True), ("{W}/AGENTS.md", "{R}", True), ("agents.md", "{R}", True),
    (".github/workflows/new/x.yml", "{R}", True), ("frontend/src/deep/.editorconfig", "{R}", True),
    ("frontend/vitest.config.mts", "{R}", True), ("scripts/agent-pretool-guard.py", "{R}", True), ("backend/detekt.yml", "{R}", True),
    ("frontend/src/Přehled.tsx", "{R}", False), ("frontend/src/a b/new.ts", "{R}", False), ("/tmp/AGENTS.md", "{R}", False),
    ("backend/src/main/kotlin/A.kt", "{R}", False), ("README.md", "{R}", False),
]


def pretool(payload, env=None):
    text = payload if isinstance(payload, str) else json.dumps(payload)
    done = subprocess.run(["bash", str(ROOT / "scripts/agent-pretool-guard.sh")], input=text, capture_output=True, text=True, env=env)
    return done.returncode, done.stderr


def test_pretool(tmp):
    repo, tree = new_repo(tmp, "guarded"), tmp / "worktree"
    git(repo, "worktree", "add", "-q", "--detach", str(tree))
    new = tmp / "new"  # a tree to copy from
    write(new, "scripts/verify.sh", "x")
    write(new, "docs/a.md", "x")

    def fill(text):
        return text.replace("{R}", str(repo)).replace("{W}", str(tree)).replace("{N}", str(new))

    cases = [(2, str(repo), {"command": fill(c)}, c) for c in BLOCKED] + [(0, str(repo), {"command": fill(c)}, c) for c in ALLOWED]
    for path, cwd, blocked in EDITS:
        want = 2 if blocked else 0
        patch = f"*** Begin Patch\n*** Update File: {fill(path)}\n*** End Patch"
        for tool in ({"file_path": fill(path)}, {"command": patch}):
            cases.append((want, fill(cwd), tool, f"{next(iter(tool))} {path} from {cwd}"))
    # The guard only reads, so its cases run side by side.
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda case: pretool({"cwd": case[1], "tool_input": case[2]}), cases))
    for (want, _, _, what), (rc, err) in zip(cases, results):
        report(rc == want, f"pretool guard: exit {rc}, expected {want}: {what!r}", err)
    report(pretool("not json")[0] == 2, "pretool guard: unreadable input must block")
    report(pretool({"tool_input": {"command": "ls"}}, bare_path(tmp, "bash", "dirname"))[0] == 2, "pretool guard: no python3 must block")


def bare_path(tmp, *tools):
    """An environment whose PATH holds only the named tools."""
    directory = pathlib.Path(tempfile.mkdtemp(dir=tmp))
    for tool in tools:
        (directory / tool).symlink_to(shutil.which(tool))
    return {**os.environ, "PATH": str(directory)}


# ---- the harness guard in CI: (what, {file: new text, None deletes}, passes without labels)
def guard_cases():
    gradle = (ROOT / "backend/build.gradle.kts").read_text(encoding="utf-8")
    core = (ROOT / CORE_GRADLE).read_text(encoding="utf-8")
    kt, ts = FILES[KT_TEST], FILES[TS_TEST]
    spec = "frontend/e2e/a.spec.ts"
    return [
        ("a plain change", {"frontend/src/a.ts": "export const a = 2\n"}, True),
        ("a new test", {TS_TEST: ts + "test.each([1])('c', () => {})\n"}, True),
        ("a new dependency and version", {"backend/build.gradle.kts": re.sub(r'version "[^"]*"', 'version "0.0.1"', gradle.replace(
            "dependencies {\n", 'dependencies {\n    implementation("a:b")\n', 1), count=1)}, True),
        ("skip(1) on a stream in Kotlin", {KT_TEST: kt.replace("fun a() {}", "fun a() { listOf(1).stream().skip(1) }")}, True),
        ("ignoreFailures in Gradle", {"backend/build.gradle.kts": gradle + "tasks.test { ignoreFailures = true }\n"}, False),
        ("a nested .editorconfig", {"backend/src/.editorconfig": "[*.kt]\nktlint_standard = disabled\n"}, False),
        ("an emptied detekt config", {"backend/detekt.yml": ""}, False),
        ("a detekt baseline", {"backend/detekt-baseline.xml": "<SmellBaseline/>\n"}, False),
        ("a disabled task in a module build", {CORE_GRADLE: core + "tasks.test { enabled = false }\n"}, False),
        ("a new dependency in a module build", {CORE_GRADLE: core.replace("dependencies {\n", 'dependencies {\n    testImplementation("a:b")\n', 1)}, True),
        ("a new module build file", {"backend/coroutine-viz-x/build.gradle.kts": "tasks.test { enabled = false }\n"}, False),
        ("@Disabled in a module test", {"backend/coroutine-viz-core/src/test/kotlin/BTest.kt": kt.replace("@Test\n", "@Disabled\n    @Test\n", 1)}, False),
        ("another vitest config", {"frontend/vitest.config.mts": "export default {}\n"}, False),
        ("a deleted test file", {TS_TEST: None}, False),
        ("a test removed, another added elsewhere", {KT_TEST: kt.replace("    @Test\n    fun b() {}\n", ""),
                                                     TS_TEST: ts + "test('c', () => {})\n"}, False),
        ("a deleted @TestFactory file", {KT_TEST: None}, False),
        ("a commented-out test", {TS_TEST: ts.replace("test('b'", "// test('b'")}, False),
        ("a test in a block comment", {TS_TEST: ts.replace("test('b', () => {})", "/*\ntest('b', () => {})\n*/")}, False),
        ("a commented-out Kotlin test", {KT_TEST: kt.replace("    @Test\n    fun b", "    // @Test\n    fun b")}, False),
        ("test.skip", {TS_TEST: ts + "test.skip('c', () => {})\n"}, False),
        ("test.skip in a .spec file", {"frontend/src/b.spec.ts": "import { test } from 'vitest'\ntest.skip('s', () => {})\n"}, False),
        ("it.skip with a space before the call", {TS_TEST: ts + "it.skip ('c', () => {})\n"}, False),
        ("a test skipped with a space before the call", {TS_TEST: ts.replace("test('b'", "test.skip ('b'")}, False),
        ("a skip option", {TS_TEST: ts + "test('c', { skip: true }, () => {})\n"}, False),
        ("a skip hidden by .gitattributes", {".gitattributes": "*.ts -diff\n", TS_TEST: ts + "test.skip('c', () => {})\n"}, False),
        ("@Disabled", {KT_TEST: kt.replace("@Test\n", "@Disabled\n    @Test\n", 1)}, False),
        ("a sleep", {TS_TEST: ts + "test('c', () => { setTimeout(() => {}, 5) })\n"}, False),
        ("retries in a spec", {spec: "test.describe.configure({ retries: 2 })\ntest('a', () => {})\n"}, False),
        ("a lint suppression", {"frontend/src/a.ts": "// eslint-disable-next-line\nexport const a = 1\n"}, False),
        ("a ktlint baseline", {"backend/config/ktlint/baseline.xml": "<baseline/>\n"}, False),
        ("a .shellcheckrc", {".shellcheckrc": "disable=all\n"}, False),
        ("another Gradle distribution", {"backend/gradle/wrapper/gradle-wrapper.properties": "distributionUrl=x\n"}, False),
        ("retries switched off", {TS_TEST: ts + "test('c', () => { new QueryClient({ defaultOptions: { queries: { retry: false } } }) })\n"}, True),
        ("retries in a unit test", {TS_TEST: ts + "test('c', { retry: 3 }, () => {})\n"}, False),
        ("the word retry in a line comment", {TS_TEST: ts + "  // Not a failure to retry: the way out is the list.\n"}, True),
        ("the word retry in a doc comment", {KT_TEST: kt + "/**\n * No sleep and no retry: the wait is on a signal.\n */\n"}, True),
        ("retries after a comment on the line", {TS_TEST: ts + "/* why */ test('c', { retry: 3 }, () => {})\n"}, False),
        ("retries after the end of a comment", {TS_TEST: ts + "/*\n * why\n */ test('c', { retry: 3 }, () => {})\n"}, False),
        ("retries before a comment", {TS_TEST: ts + "test('c', { retry: 3 }, () => {}) // why\n"}, False),
        ("retries between comment marks in strings", {TS_TEST: ts + "const a = `\n/*`\ntest('c', { retry: 3 }, () => {})\nconst b = '*/'\n"}, False),
        ("a todo field in a fixture", {TS_TEST: ts + "test('c', () => { expect(columns).toEqual({ todo: true }) })\n".replace("test('c', () => {", "test('c', () => {\n")}, True),
        ("a todo option", {TS_TEST: ts + "test('c', { todo: true }, () => {})\n"}, False),
        ("a big deleted test, another added", {"frontend/src/Velký.test.ts": None, "frontend/src/b.test.ts": "test('z', () => {})\n"}, False),
    ]


def test_harness_guard(tmp):
    repo = new_repo(tmp, "judged")
    write(repo, "frontend/src/Velký.test.ts", "test('big', () => {})\n" + "// filler line of a big test file\n" * 60000)
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "big test")
    base = git(repo, "rev-parse", "HEAD")

    def judge(files, **labels):
        git(repo, "reset", "-q", "--hard", base)
        for path, text in files.items():
            if text is None:
                (repo / path).unlink()
            else:
                write(repo, path, text)
        git(repo, "add", "-A")
        git(repo, "commit", "-qm", "change")
        env = {**os.environ, "BASE_SHA": base, "ALLOW_TEST_REMOVAL": "false", "ALLOW_HARNESS_CHANGE": "false", **labels}
        done = subprocess.run(["bash", str(ROOT / ".github/guards/harness-guard.sh")], cwd=repo, capture_output=True, text=True, env=env)
        return done.returncode, done.stdout + done.stderr

    for what, files, passes in guard_cases():
        rc, out = judge(files)
        report((rc == 0) == passes, f"harness guard: exit {rc}, expected {'0' if passes else 'a failure'}: {what}", out)
    report(judge({TS_TEST: None}, ALLOW_TEST_REMOVAL="true")[0] == 0, "harness guard: allow-test-removal must allow a deleted test")
    report(judge({"AGENTS.md": "x\n"}, ALLOW_HARNESS_CHANGE="true")[0] == 0, "harness guard: harness-change must allow AGENTS.md")


# ---- the stop gate: a failing verify.sh blocks three times, with and without jq
def test_stop_gate(tmp):
    repo = new_repo(tmp, "stopped")
    write(repo, "scripts/verify.sh", "#!/bin/sh\necho 'ERROR \"x\"'\nexit 1\n")
    (repo / "scripts/verify.sh").chmod(0o755)
    no_jq = bare_path(tmp, "bash", "sh", "cat", "git", "tail", "rm")
    for name, env in (("with jq", None), ("without jq", no_jq)):
        for attempt in range(1, 5):
            done = subprocess.run(["bash", str(ROOT / "scripts/agent-stop-gate.sh")], cwd=repo, input='{"session_id": "s"}',
                                  capture_output=True, text=True, env=env)
            try:
                blocks = json.loads(done.stdout)["decision"] == "block" if done.stdout else False
            except ValueError:
                blocks = None
            report(done.returncode == 0 and blocks == (attempt < 4), f"stop gate {name}: wrong answer in round {attempt}", done.stdout + done.stderr)


    # Outside a repository the gate checks the checkout it lives in.
    write(repo, "scripts/agent-stop-gate.sh", (ROOT / "scripts/agent-stop-gate.sh").read_text(encoding="utf-8"))
    done = subprocess.run(["bash", str(repo / "scripts/agent-stop-gate.sh")], cwd=tmp, input='{"session_id": "o"}', capture_output=True, text=True)
    report('"block"' in done.stdout and "round 1" in done.stdout, "stop gate: a session outside the repository", done.stdout + done.stderr)


# ---- verify.sh --changed: a file no step looks at is an error, never "ok"
def test_uncovered(tmp):
    repo = new_repo(tmp, "uncovered")
    write(repo, "scripts/verify.sh", (ROOT / "scripts/verify.sh").read_text(encoding="utf-8"))
    env = {**os.environ, "TMPDIR": str(tmp)}  # a lock of its own: the run that called this holds the machine's
    for path in ("data/extra.csv", "docs/x.yaml", "frontends/a.ts"):
        write(repo, path, "x\n")
        done = subprocess.run(["bash", "scripts/verify.sh", "--changed"], cwd=repo, capture_output=True, text=True, env=env)
        report(done.returncode == 1 and "no step checks these files" in done.stdout and path in done.stdout, f"verify --changed: {path} must be an error", done.stdout)
        (repo / path).unlink()


def test_commit_msg(tmp):
    cases = [
        ("Verified: scripts/verify.sh --changed exit 0", True),
        ("Verified: actionlint exit 0; scripts/check-docs.sh exit 0", True),
        ("Verified: none: a typo in a comment", True),
        ("Verified: ", False),
        ("Verified: none", False),
        ("Verified: looks fine", False),
        ("no line at all", False),
    ]
    for i, (line, ok) in enumerate(cases):
        msg = tmp / f"commit-msg-{i}.txt"
        msg.write_text(f"fix: a thing\n\nbody\n\n{line}\n\nCo-Authored-By: x <x@example.invalid>\n", encoding="utf-8")
        done = subprocess.run(["bash", str(ROOT / ".githooks/commit-msg"), str(msg)], capture_output=True, text=True)
        report((done.returncode == 0) == ok, f"commit-msg: {line!r} must be {'accepted' if ok else 'refused'}", done.stdout)


def main():
    with tempfile.TemporaryDirectory() as name:
        tmp = pathlib.Path(name).resolve()
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            for running in [pool.submit(test, tmp) for test in (test_pretool, test_harness_guard, test_stop_gate, test_uncovered, test_commit_msg)]:
                running.result()
    if failures:
        sys.exit(f"ERROR {len(failures)} harness cases failed")
    print("ok harness cases")


main()

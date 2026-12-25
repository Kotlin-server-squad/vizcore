"""The rules of the PreToolUse guard (scripts/agent-pretool-guard.sh runs this).

Shell commands: no skipped git hooks, no force push, core.hooksPath stays on .githooks, no writes to
the paths in scripts/protected-paths.txt. Edit tools and apply_patch: the same files.
(Copied from planwave PR 1; vizcore has no Flyway migrations, so that rule is left out.)

A command is split into words the way a shell does it, so quoted text, commit messages and heredoc
bodies are data. It stops mistakes, not an attacker: a script file or a computed name gets past it,
and the harness guard in CI judges the result. Cases: harness-test.py. Python 3.9+, no packages.
"""
import fnmatch
import glob
import json
import os
import re
import sys

def block(reason):
    print("Blocked by scripts/agent-pretool-guard.sh: " + reason, file=sys.stderr)
    sys.exit(2)


class Repo:
    """The repository a path belongs to: the session's, a linked worktree or another checkout."""

    cache = {}

    def __init__(self, root):
        self.root = root
        try:
            with open(os.path.join(root, "scripts/protected-paths.txt"), encoding="utf-8") as lines:
                self.patterns = [x.strip().lower() for x in lines if x.strip() and not x.startswith("#")]
        except OSError:
            self.patterns = []

    @classmethod
    def of(cls, directory):
        while not os.path.isdir(directory):
            directory = os.path.dirname(directory)
        if directory not in cls.cache:
            root = directory  # looked up without git: a glob can name thousands of directories
            while not os.path.exists(os.path.join(root, ".git")) and root != os.path.dirname(root):
                root = os.path.dirname(root)
            cls.cache[directory] = cls(os.path.realpath(root)) if os.path.exists(os.path.join(root, ".git")) else None
        return cls.cache[directory]


def check(path, cwd, whole_tree=False):
    """Blocks a write to `path`; with whole_tree also one that takes a protected file along (rm, mv)."""
    path = os.path.normpath(os.path.join(cwd, os.path.expanduser(path)))
    # Symlinks of the directory are resolved, the last name is not: a link itself may be protected.
    path = os.path.join(os.path.realpath(os.path.dirname(path)), os.path.basename(path))
    repo = Repo.of(path if os.path.isdir(path) and not os.path.islink(path) else os.path.dirname(path))
    if repo is None or not repo.patterns:
        return
    rel = os.path.relpath(path, repo.root)
    if rel.startswith(".."):
        return
    low = rel.lower()  # on a Mac agents.md and AGENTS.md are one file
    for pattern in repo.patterns:
        hit = fnmatch.fnmatchcase(low, pattern) or pattern == low + "/*"
        if hit or (whole_tree and (low == "." or pattern.startswith(low + "/"))):
            block(f"{rel} is human-owned or holds a file that is ({pattern} in scripts/protected-paths.txt): "
                  "fix the code, not the check. Describe the change you need to the human.")


def drop_heredocs(text):
    """Removes heredoc bodies (data), except those fed to a shell (commands)."""
    out, lines, i = [], text.split("\n"), 0
    while i < len(lines):
        line = lines[i]
        out.append(line)
        i += 1
        # Quoted text on the line is not an operator; a quoted delimiter ('EOF') stays.
        bare = re.sub(r"(<<-?\s*)?('[^']*'|\"[^\"]*\")", lambda m: m.group() if m.group(1) else "", line)
        for dash, single, double, plain in re.findall(
                r"(?<!<)<<(-?)\s*(?:'([^']+)'|\"([^\"]+)\"|\\?([A-Za-z_][\w.-]*))", bare):
            word = single or double or plain
            end = next((k for k in range(i, len(lines))
                        if (lines[k].lstrip("\t") if dash else lines[k]) == word), None)
            if end is None:
                continue
            reader = re.split(r"[|;&]", bare.split("<<")[0])[-1]
            # A shell in a container or on another machine does not write here.
            if re.search(r"(^|[\s/])(ba|z|da)?sh\b", reader) and not re.search(r"\b(docker|podman|kubectl|ssh)\b", reader):
                out.extend(lines[i:end])
            i = end + 1
    return "\n".join(out)


def closing(text, i):
    """The index of the ) that closes the ( before position i."""
    depth = 1
    while i < len(text):
        if text[i] == "\\":
            i += 1
        elif text[i] == "'" and "'" in text[i + 1:]:
            i = text.index("'", i + 1)
        elif text[i] == '"':
            i = end_of_quote(text, i + 1)
        elif text[i] in "()":
            depth += 1 if text[i] == "(" else -1
            if depth == 0:
                return i
        i += 1
    return len(text)


def end_of_quote(text, i):
    """The index of the " that ends the quoted text at position i; a $( ) inside has quotes of its own."""
    while i < len(text) and text[i] != '"':
        if text[i] == "\\":
            i += 1
        elif text[i:i + 2] == "$(":
            i = closing(text, i + 2)
        i += 1
    return i


def output_of(command):
    """What stands for the output of $(command): known for the repository's root, a temporary file, pwd."""
    command = re.sub(r"\s*2>\s*\S+", "", command).strip()
    if re.fullmatch(r"(rtk )?git rev-parse --show-toplevel", command):
        return "${__ROOT}"
    if re.match(r"mktemp\b", command):
        return "/tmp/mktemp"
    return "${__CWD}" if command == "pwd" else "${__UNKNOWN}"


def split(text):
    """The simple commands of a shell text: [(words, redirect targets)], and "(" or ")" for a subshell."""
    commands, words, targets, word, redirect = [], [], [], None, ""
    i, n = 0, len(text)

    def end_word():
        nonlocal word, redirect
        if word is not None:
            if redirect != "<":  # an input file is only read
                (targets if redirect else words).append(word)
            word, redirect = None, ""

    def end_command():
        nonlocal words, targets, redirect
        end_word()
        redirect = ""
        if words or targets:
            commands.append((words, targets))
        words, targets = [], []

    def substitution(start):
        """Commands inside $( ) or ` ` run too, in a shell of their own."""
        end = closing(text, start) if text[start - 1] == "(" else text.find("`", start)
        end = n if end < 0 else end
        commands.extend(["(", *split(text[start:end]), ")"])
        return end + 1, output_of(text[start:end])

    while i < n:
        c = text[i]
        if c == "\\" and i + 1 < n:
            if text[i + 1] != "\n":
                word = (word or "") + text[i + 1]
            i += 2
        elif text[i:i + 2] == "$'":
            word = word or ""
            i += 2
            while i < n and text[i] != "'":
                i += text[i] == "\\"
                word += text[i:i + 1]
                i += 1
            i += 1
        elif c == "'":
            j = text.find("'", i + 1)
            j = n if j < 0 else j
            word = (word or "") + text[i + 1:j]
            i = j + 1
        elif c == '"':
            word = word or ""
            i += 1
            while i < n and text[i] != '"':
                if text[i:i + 2] == "$(" or text[i] == "`":
                    i, value = substitution(i + (2 if text[i] == "$" else 1))
                    word += value
                    continue
                if text[i] == "\\" and i + 1 < n:
                    i += 1
                word += text[i]
                i += 1
            i += 1
        elif text[i:i + 2] == "$(" or c == "`":
            i, value = substitution(i + (2 if c == "$" else 1))
            word = (word or "") + value
        elif c in " \t\r":
            end_word()
            i += 1
        elif c == "#" and word is None:
            while i < n and text[i] != "\n":
                i += 1
        elif text[i:i + 2] == "&>":
            end_word()
            i += 1
        elif c in "|&;\n":
            end_command()
            i += 1
        elif c in "()":
            end_command()
            commands.append(c)
            i += 1
        elif c == ">":
            if word is not None and word.isdigit():
                word = None
            end_word()
            i += 1
            while i < n and text[i] in ">|":
                i += 1
            if re.match(r"&[\d-]", text[i:i + 2]):  # 2>&1 has no file, >& file has one
                i += 1
                while i < n and (text[i].isdigit() or text[i] == "-"):
                    i += 1
            else:
                i += text[i:i + 1] == "&"
                redirect = ">"
        elif c == "<":
            end_word()
            while i < n and text[i] in "<-":
                i += 1
            redirect = "<"
        else:
            word = (word or "") + c
            i += 1
    end_command()
    return commands


def flags(args, next_values="", attached_values="", long_values=()):
    """([-x for every short letter, long options], plain arguments, arguments after --).

    next_values: short options that take a value (-m text, -mtext); attached_values: only -Stext."""
    options, plain, i = [], [], 0
    while i < len(args):
        a = args[i]
        if a == "--":
            return options, plain, args[i + 1:]
        if a.startswith("--"):
            options.append(a)
            if a in long_values:
                i += 1
        elif a.startswith("-") and len(a) > 1:
            for k, letter in enumerate(a[1:], 1):
                options.append("-" + letter)
                if letter in next_values and k == len(a) - 1:
                    i += 1
                if letter in next_values + attached_values:
                    break
        else:
            plain.append(a)
        i += 1
    return options, plain, []


def check_git(args, cwd):
    hooks = "git hooks live in .githooks. Leave core.hooksPath pointing there."
    i = 0
    while i < len(args) and args[i].startswith("-"):
        if args[i] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env") and i + 1 < len(args):
            value = args[i + 1]
            if args[i] == "-C":
                cwd = os.path.join(cwd, os.path.expanduser(value))
            if args[i] == "-c" and value.lower().startswith("core.hookspath") and value.split("=")[-1] != ".githooks":
                block(hooks)
            i += 1
        i += 1
    if i >= len(args):
        return
    sub, rest = args[i], args[i + 1:]
    values = {"commit": ("mFCct", "Su"), "push": ("o", ""), "merge": ("mFsX", "S"), "rebase": ("sXx", "CS"),
              "am": ("", "CpS")}
    if sub in values:
        options, plain, after = flags(rest, *values[sub], (
            "--message", "--file", "--author", "--date", "--template", "--trailer", "--push-option", "--onto", "--exec"))
        # git accepts a shortened option: --no-veri
        skips = any(len(o) > 6 and "--no-verify".startswith(o) for o in options)
        if skips or (sub in ("commit", "am") and "-n" in options):
            block("hooks are the definition of done. Make scripts/verify.sh pass instead of skipping it.")
        if sub == "push" and ("-f" in options or any(o.startswith("--force") or o == "--mirror" for o in options)
                              or any(p.startswith("+") for p in plain + after)):
            block("force push rewrites shared history. Ask the human.")
    elif sub == "config":
        at = next((k for k, a in enumerate(rest) if a.lower() == "core.hookspath"), None)
        if at is not None and not any(a in ("get", "--get", "--get-all") for a in rest):
            value = rest[at + 1:at + 2]
            if any(a in ("unset", "--unset", "--unset-all") for a in rest) or (value and value != [".githooks"]):
                block(hooks)
    elif sub == "rm":
        _, plain, after = flags(rest)
        check_words(plain + after, cwd, True)
    elif sub == "mv":
        check_copy("mv", rest, cwd)
    elif sub in ("checkout", "restore"):
        options, plain, after = flags(rest, "bBs", "", ("--source", "--conflict", "--orphan"))
        index_only = sub == "restore" and ("-S" in options or "--staged" in options) \
            and not ("-W" in options or "--worktree" in options)
        if not index_only:
            # Files of another commit replace whole directories; HEAD and the index only undo local edits.
            source = next((rest[k + 1] for k, a in enumerate(rest[:-1]) if a in ("-s", "--source")), None) \
                or next((o.split("=", 1)[1] for o in options if o.startswith("--source=")), None)
            if sub == "checkout" and plain and (after or len(plain) > 1):
                source, plain = plain[0], plain[1:]
            check_words(plain + after, cwd, source not in (None, "HEAD", "@"))


def check_words(paths, cwd, whole_tree=False):
    for path in paths:
        for hit in expand_glob(path, cwd):
            check(hit, cwd, whole_tree)


def expand_glob(path, cwd):
    # A name that starts with an unknown value ("$ROOT/scripts/verify.sh") counts from the root.
    unknown = re.match(r"\$\{?\w+\}?/", path)
    if unknown:
        path = os.path.join(root_of(cwd), path[unknown.end():])
    if not path:
        return []
    full = os.path.join(cwd, os.path.expanduser(path))
    return glob.glob(full) or [full]


def root_of(cwd):
    repo = Repo.of(cwd)
    return repo.root if repo else cwd


def files_below(directory):
    """Files of a tree, without the folders no protected file lives in."""
    for where, folders, names in os.walk(directory):
        folders[:] = [f for f in folders if f not in (".git", "node_modules", "build", ".gradle")]
        for name in names:
            yield os.path.join(where, name)


def check_copy(name, args, cwd):
    """cp, mv, ln, install, rsync: the target, and every file that lands in it."""
    options, plain, after = flags(args, "ef" if name == "rsync" else "tSmog" if name in ("cp", "mv", "ln", "install") else "", "", (
        "--target-directory", "--exclude", "--include", "--exclude-from", "--include-from", "--files-from", "--filter",
        "--rsh", "--suffix", "--mode", "--owner", "--group"))
    plain += after
    target = next((args[k + 1] for k, a in enumerate(args[:-1]) if a in ("-t", "--target-directory") and name != "rsync"), None) \
        or next((o.split("=", 1)[1] for o in options if o.startswith("--target-directory=")), None)
    if target is None:
        if not plain:
            return
        target = plain.pop()
    sources = [hit for p in plain for hit in expand_glob(p, cwd)]
    if name == "mv":
        for source in sources:
            check(source, cwd, True)
    if re.match(r"[\w.@-]+:", target):  # another machine
        return
    target = expand_glob(target, cwd)[0]
    check(target, cwd)
    recursive = name == "mv" or any(o in ("-r", "-R", "-a", "--recursive", "--archive") for o in options)
    for given in sources:
        source = given.rstrip("/")
        contents = source.endswith("/.") or (name == "rsync" and given.endswith("/"))
        into = target if contents or not os.path.isdir(target) else os.path.join(target, os.path.basename(source))
        if re.search(r"[*?\[]", os.path.basename(into)):
            continue  # a pattern that matches no file yet: the names are not known
        if recursive and os.path.isdir(source):
            for file in files_below(source):
                check(os.path.join(into, os.path.relpath(file, source)), cwd)
        else:
            check(into, cwd, recursive and not os.path.exists(source))


def check_find(args, cwd, depth):
    """find ... -exec command {} and -delete: the command gets the files find would list."""
    first = next((k for k, a in enumerate(args) if a.startswith("-") or a in ("!", "(")), len(args))
    tests = args[first:]
    action = next((k for k, a in enumerate(tests) if a in ("-exec", "-execdir", "-delete")), None)
    if action is None:
        return
    wanted = [(tests[k], tests[k + 1], k > 0 and tests[k - 1] in ("!", "-not"))
              for k in range(action - 1) if tests[k] in ("-name", "-iname", "-path")]
    found = []
    for root in args[:first] or ["."]:
        for hit in expand_glob(root, cwd):
            for file in files_below(hit) if os.path.isdir(hit) else [hit]:
                shown = os.path.join(root, os.path.relpath(file, hit)) if file != hit else root
                if all(fnmatch.fnmatch(shown if test == "-path" else os.path.basename(file), value) != negated
                       for test, value, negated in wanted):
                    found.append(file)
    if tests[action] == "-delete":
        for file in found:
            check(file, cwd)
        return
    command = tests[action + 1:]
    end = next((k for k, a in enumerate(command) if a in (";", "+")), len(command))
    run_words([w for word in command[:end] for w in (found if word == "{}" else [word])], cwd, depth)


WRAPPERS = ("then", "do", "else", "elif", "if", "while", "until", "!", "{", "exec", "command", "nohup", "time",
            "rtk", "proxy", "export", "xargs", "sudo", "env", "timeout", "nice", "npx", "pnpx")
WRAPPER_VALUES = {"env": "uCS", "sudo": "ugh", "xargs": "nIPLsdE", "timeout": "ks", "nice": "n", "exec": "a", "npx": "p"}


def unwrap(words):
    """Drops one leading word that only runs the rest, with its options."""
    name, words = words[0], words[1:]
    while words and words[0].startswith("-"):
        takes_next = len(words[0]) == 2 and words[0][1] in WRAPPER_VALUES.get(name, "")
        words = words[2 if takes_next else 1:]
    return words[1:] if name == "timeout" else words


def check_shell(text, cwd, depth=0):
    known, subshells, previous = {k: [v] for k, v in os.environ.items()}, [], cwd

    def values(name, whole):
        if name in ("__ROOT", "__CWD"):
            return [root_of(cwd) if name == "__ROOT" else cwd]
        if name not in known and re.search(r"te?mp", name, re.I):
            return ["/tmp/unknown"]
        return known.get(name, [whole])

    def expand(word):
        """The words a word stands for: several when a loop variable has several values."""
        out = [""]
        for part in re.split(r"(\$\{\w+\}|\$\w+)", word):
            name = re.fullmatch(r"\$\{?(\w+)\}?", part)
            out = [a + b for a in out for b in (values(name.group(1), part) if name else [part])][:1000]
        return out

    # Text refused wherever it stands, quoted interpreter code included (from homelab-gitops #853 PR 4):
    # settings.local.json overrides the tracked settings (disableAllHooks turns every hook off), an
    # interpreter can write .claude/settings files the edit-tool deny rules never see, and the kit
    # marks a box run with AUTONOMOUS_ACTIVE, which env -i or unset would clear. Reading it stays allowed.
    if re.search(r"settings\.local|disableAllHooks", text, re.I):
        block("Claude Code's local settings and disableAllHooks are the owner's. Leave .claude/ alone.")
    if re.search(r"\.claude/settings", text) and re.search(r"(?<![\w.-])(python[\d.]*|node|perl|ruby|php|deno|bun)\b", text):
        block("an interpreter call naming .claude/settings could rewrite the hook settings. Leave them alone.")
    if re.search(r"(?<![\w$])AUTONOMOUS_ACTIVE\s*=|unset\b[^;&|\n]*\bAUTONOMOUS_ACTIVE\b"
                 r"|-u\s*AUTONOMOUS_ACTIVE\b|--unset[= ]AUTONOMOUS_ACTIVE\b", text):
        block("AUTONOMOUS_ACTIVE is set by the kit for the whole run. Do not change or unset it.")
    if re.search(r"(?<![\w-])env\s+(?:-[A-Za-z0]*i[A-Za-z0]*\b|--ignore-environment\b|-(?:\s|$))", text):
        block("env -i clears the run's environment (AUTONOMOUS_ACTIVE among it). Run the command as it is.")
    # Text matching only: code an interpreter assembles at run time gets past; CI's harness guard is the backstop.

    for command in split(drop_heredocs(text)):
        if command == "(":
            subshells.append(cwd)
            continue
        if command == ")":
            cwd = subshells.pop() if subshells else cwd
            continue
        words = command[0]
        if len(words) > 2 and words[0] == "for" and words[2] == "in":
            known[words[1]] = [w for word in words[3:] for w in expand(word)] or [""]
            continue
        while words:
            assigned = re.fullmatch(r"(\w+)=(.*)", words[0], re.S)
            if assigned:
                known[assigned.group(1)] = expand(assigned.group(2))
                words = words[1:]
            elif words[0] in WRAPPERS:
                words = unwrap(words)
            else:
                break
        words = [w for word in words for w in expand(word)]
        check_words([t for target in command[1] for t in expand(target)], cwd)
        if words and words[0] in ("cd", "pushd", "popd"):
            to = next((w for w in words[1:] if w == "-" or not w.startswith("-")), "-" if words[0] == "popd" else "~")
            cwd, previous = previous if to == "-" else os.path.normpath(expand_glob(to, cwd)[0] if to else cwd), cwd
        else:
            run_words(words, cwd, depth)


def run_words(words, cwd, depth):
    while words and words[0] in WRAPPERS:
        words = unwrap(words)
    if len(words) > 1 and words[0] in ("pnpm", "npm", "yarn") and words[1] in ("exec", "dlx"):
        words = words[2:]
    if words:
        check_command(os.path.basename(words[0]), words[1:], cwd, depth)


def check_command(name, args, cwd, depth):
    """Checks one simple command."""
    options, plain, after = flags(args)
    plain += after
    if name in ("bash", "sh", "zsh") and "-c" in options and plain and depth < 3:
        check_shell(plain[0], cwd, depth + 1)
    elif name == "eval" and depth < 3:
        check_shell(" ".join(args), cwd, depth + 1)
    elif name == "git":
        check_git(args, cwd)
    elif name == "find" and depth < 3:
        check_find(args, cwd, depth + 1)
    elif name in ("rm", "unlink", "shred", "truncate", "tee", "sponge", "patch"):
        check_words(plain, cwd, name == "rm")
    elif name == "chmod":
        check_words(plain[1:] or plain, cwd)
    elif name in ("sed", "gsed") and any(re.match(r"-[a-zA-Z]*i|--in-place", a) for a in args):
        check_words(plain, cwd)
    elif name == "perl" and any(re.match(r"-[a-zA-HJ-LN-Z0-9]*i", a) for a in args):
        check_words(plain, cwd)
    elif name in ("prettier", "eslint") and any(a in ("--write", "-w", "--fix") for a in args):
        check_words(plain, cwd)
    elif name == "dd":
        check_words([a[3:] for a in args if a.startswith("of=")], cwd)
    elif name in ("curl", "wget"):
        letter, long = ("o", "--output") if name == "curl" else ("O", "--output-document")
        check_words([args[k + 1] for k, a in enumerate(args[:-1]) if a == long or re.fullmatch(f"-[a-zA-Z]*{letter}", a)], cwd)
        check_words([a.split("=", 1)[1] for a in args if a.startswith(long + "=")], cwd)
    elif name in ("cp", "mv", "ln", "install", "rsync"):
        check_copy(name, args, cwd)


def main():
    try:
        call = json.load(sys.stdin)
        tool = call.get("tool_input") or {}
        command = tool.get("command") or tool.get("cmd") or ""
        cwd = call.get("cwd") or os.getcwd()
    except (ValueError, AttributeError):
        block("the hook input is not readable JSON, so this call cannot be checked.")
    if isinstance(command, list):  # Codex may send the shell command as an argument list
        command = command[2] if len(command) == 3 and command[1] in ("-c", "-lc") else " ".join(command)
    if re.search(r"^\*\*\* Begin Patch", command, re.M):
        for path in re.findall(r"^\*\*\* (?:Add File|Update File|Delete File|Move to): (.*)$", command, re.M):
            check(path.strip(), cwd)
    elif command:
        check_shell(command, cwd)
    else:
        path = tool.get("file_path") or tool.get("notebook_path") or tool.get("path")
        if path:
            check(path, cwd)


main()

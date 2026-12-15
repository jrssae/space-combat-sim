#!/usr/bin/env python3
"""Print milestone task ids with a short description, so status messages never carry a bare id.

Usage: scripts/task_ids.py [--milestone FILE] [T05 M9.5-T06 ...]   (no ids: every task in the table)
       scripts/task_ids.py --check    comments naming a task id its milestone's table lacks (exit 1, `file:line id`)
The description is the task's title from the milestone's ordered task table, cut at its first colon or parenthesis.
A milestone-qualified id (`M9.5-T48`, `M13.5-T02`) reads that milestone's file; a bare one the current milestone's: the one
the git branch names when it is exactly `m<N>` (and that milestone is `in progress` on the roadmap), else the one row of
docs/roadmap.md whose Status is `in progress` (a note in parentheses may follow). When neither settles it, the script says so
and exits 2: ask the maintainer.
"""
import argparse
import ast
import bisect
import glob
import io
import os
import re
import subprocess
import sys
import tokenize

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


MILESTONE_FILE = re.compile(r"m(\d+(?:\.\d+)?)-")
TASK_ID = re.compile(r"\bM(\d+(?:\.\d+)?)-T(\d+)\b")
CHECKED_DIRS = ("src", "native", "tools", "scripts", "tests")
CHECKED_SUFFIXES = (".gd", ".rs", ".py", ".sh")
MILESTONE_BRANCH = re.compile(r"m(\d+(?:\.\d+)?)")
ROADMAP_ROW = re.compile(r"\|\s*\**M(\d+(?:\.\d+)?)\b[^|]*\|\s*([^|]*)\|")
# A Status of `in progress`, alone or with a note in parentheses: "in progress (resumed 2026-12-13)".
IN_PROGRESS = re.compile(r"in progress(?:\s*\*{0,2}\s*\([^)]*\))?")
# Ids that are right but have no row in their milestone's table: "<file>: <id>" -> why.
ALLOWED: dict = {}


def milestone_key(number: str) -> tuple:
    """Sort key for a milestone number, so 9.5 falls between 9 and 10."""
    major, _, minor = number.partition(".")
    return (int(major), int(minor or 0))


def milestone_files(root: str = ROOT) -> dict:
    """Milestone number (as written, "9.5") to its file under docs/milestones/."""
    found = {}
    for path in glob.glob(os.path.join(root, "docs", "milestones", "m*.md")):
        m = MILESTONE_FILE.match(os.path.basename(path))
        if m:
            found[m.group(1)] = path
    return found


def milestones_in_progress(root: str = ROOT) -> list:
    """The numbers of the roadmap's milestones whose Status says in progress and that have a file."""
    files = milestone_files(root)
    running = []
    roadmap = os.path.join(root, "docs", "roadmap.md")
    if os.path.isfile(roadmap):
        with open(roadmap, encoding="utf-8") as f:
            for line in f:
                m = ROADMAP_ROW.match(line)
                if m and IN_PROGRESS.fullmatch(m.group(2).strip().strip("*").strip().lower()) and m.group(1) in files:
                    running.append(m.group(1))
    return running


def git_branch(root: str = ROOT):
    """The checkout's branch name, or None outside a git checkout or on a detached HEAD."""
    if not os.path.exists(os.path.join(root, ".git")):
        return None
    try:
        out = subprocess.run(["git", "-C", root, "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    name = out.stdout.strip()
    return None if name in ("", "HEAD") else name


def current_milestone(root: str = ROOT, branch=None):
    """The current milestone's file by CLAUDE.md's rule, or None (with the reason on stderr) when the maintainer must say."""
    files = milestone_files(root)
    running = milestones_in_progress(root)
    if branch is None:
        branch = git_branch(root)
    named = MILESTONE_BRANCH.fullmatch(branch or "")
    if named:
        number = named.group(1)
        if number in running:
            return files[number]
        print(f"task_ids: branch {branch} names M{number}, which is not `in progress` on the roadmap; ask the maintainer",
              file=sys.stderr)
        return None
    if len(running) == 1:
        return files[running[0]]
    print(f"task_ids: the roadmap has {len(running)} milestones in progress, not one; ask the maintainer or pass --milestone",
          file=sys.stderr)
    return None


def short_title(title: str) -> str:
    title = re.sub(r"`", "", title).strip()
    cut = re.split(r":|\s\(", title, maxsplit=1)[0].strip()
    return cut


def tasks(path: str) -> dict:
    rows = {}
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    for line in lines:
        # The id cell is a bare id or a link to the task's page: `| T05 |` or `| [T05](m10/T05.md) |`.
        m = re.match(r"\|\s*\[?(?:M[\d.]+-)?(T\d+)\]?(?:\([^)|]*\))?\s*\|[^|]*\|\s*([^|]+?)\s*\|", line)
        if m:
            rows[m.group(1)] = (short_title(m.group(2)), line.rstrip().rsplit("|", 2)[-2].strip())
    return rows


def rel_path(path: str, root: str) -> str:
    try:
        return os.path.relpath(path, root).replace(os.sep, "/")
    except ValueError:  # another drive on Windows: never under root
        return os.path.abspath(path).replace(os.sep, "/")


def _line_end(text: str, i: int) -> int:
    j = text.find("\n", i)
    return len(text) if j < 0 else j


def hash_comment_regions(text: str) -> list:
    """The (start, end) spans of a GDScript file's comments, its strings followed across lines."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == "#":
            out.append((i, _line_end(text, i)))
            i = out[-1][1]
        elif c in "\"'" and text.startswith(c * 3, i):
            j = i + 3
            while j < n and not text.startswith(c * 3, j):
                j += 2 if text[j] == "\\" else 1
            i = min(j + 3, n)
        elif c in "\"'":
            j = i + 1
            while j < n and text[j] not in (c, "\n"):
                j += 2 if text[j] == "\\" else 1
            i = j + 1
        else:
            i += 1
    return out


HEREDOC = re.compile(r"<<(-?)[ \t]*(?:'([^'\n]+)'|\"([^\"\n]+)\"|\\?([A-Za-z_]\w*))")


def shell_comment_regions(text: str) -> list:
    """The (start, end) spans of a shell script's comments, past quotes and substitutions that run across lines and
    here-document bodies."""
    out, i, n = [], 0, len(text)
    stack = ["code"]  # code, "(" for a subshell or $( ), '"' for a double-quoted string, "{" for ${ }, "`"
    pending = []  # here-documents opened on this line: (delimiter, tabs stripped)
    while i < n:
        c, top = text[i], stack[-1]
        code = top in ("code", "(", "`")
        if c == "\\":
            i += 2
            continue
        if c == "\n" and pending and code:
            i += 1
            for delim, strip_tabs in pending:
                while i < n:
                    end = _line_end(text, i)
                    body = text[i:end]
                    i = end + 1
                    if (body.lstrip("\t") if strip_tabs else body) == delim:
                        break
            pending = []
            continue
        if text.startswith("$(", i) or text.startswith("${", i):
            stack.append(text[i + 1])
            i += 2
            continue
        if top == '"':
            if c == '"':
                stack.pop()
            elif c == "`":
                stack.append(c)
        elif top == "{" and c == "}":
            stack.pop()
        elif c == "'" and not (i > 0 and text[i - 1] == "$"):
            if top != '"':
                j = text.find("'", i + 1)
                i = n if j < 0 else j
        elif c == "'":
            # A $'...' string, where a backslash escapes its quote.
            j = i + 1
            while j < n and text[j] != "'":
                j += 2 if text[j] == "\\" else 1
            i = j
        elif c == '"':
            stack.append(c)
        elif top == "{":
            pass
        elif c == "`":
            if top == "`":
                stack.pop()
            else:
                stack.append(c)
        elif c == "(":
            stack.append(c)
        elif c == ")" and top == "(":
            stack.pop()
        elif c == "#" and (i == 0 or text[i - 1].isspace() or text[i - 1] == ";"):
            out.append((i, _line_end(text, i)))
            i = out[-1][1]
            continue
        elif text.startswith("<<<", i):
            i += 2
        elif text.startswith("<<", i):
            m = HEREDOC.match(text, i)
            if m:
                pending.append((m.group(2) or m.group(3) or m.group(4), m.group(1) == "-"))
                i = m.end()
                continue
            i += 1
        i += 1
    return out


def python_comments(text: str) -> list:
    """(line, text) pieces of a Python file's comments and docstrings; other strings are data, so they are left out."""
    lines = text.split("\n")
    try:
        tree = ast.parse(text)
        comments = [(t.start[0], t.string) for t in tokenize.generate_tokens(io.StringIO(text).readline)
                    if t.type == tokenize.COMMENT]
    except (SyntaxError, tokenize.TokenError, ValueError):
        return [(text.count("\n", 0, a) + 1, text[a:b]) for a, b in hash_comment_regions(text)]
    for node in ast.walk(tree):
        if not isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) or not node.body:
            continue
        doc = node.body[0]
        if not (isinstance(doc, ast.Expr) and isinstance(doc.value, ast.Constant) and isinstance(doc.value.value, str)):
            continue
        for row in range(doc.lineno, doc.end_lineno + 1):
            raw = lines[row - 1].encode("utf-8")
            a = doc.col_offset if row == doc.lineno else 0
            b = doc.end_col_offset if row == doc.end_lineno else len(raw)
            comments.append((row, raw[a:b].decode("utf-8", errors="replace")))
    return comments


RUST_RAW = re.compile(r'b?r(#*)"')


def rust_comment_regions(text: str) -> list:
    """The (start, end) spans of a Rust file's line and block comments, past strings, raw strings and char literals."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        raw = RUST_RAW.match(text, i) if c in "br" and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")) else None
        if text.startswith("//", i):
            out.append((i, _line_end(text, i)))
            i = out[-1][1]
        elif text.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if text.startswith("/*", j):
                    depth, j = depth + 1, j + 2
                elif text.startswith("*/", j):
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            out.append((i, j))
            i = j
        elif raw:
            close = '"' + raw.group(1)
            j = text.find(close, raw.end())
            i = n if j < 0 else j + len(close)
        elif c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            i = j + 1
        elif c == "'":
            # A char literal ('x', '\'', '"'); otherwise a lifetime ('a), which closes nothing.
            if text.startswith("\\", i + 1):
                j = text.find("'", i + 3)
                i = n if j < 0 else j + 1
            elif i + 2 < n and text[i + 2] == "'":
                i += 3
            else:
                i += 1
        else:
            i += 1
    return out


def comment_text(path: str, lines: list):
    """Yield (line number, comment text) for the comments of one source file."""
    text = "\n".join(lines)
    found: dict = {}
    if path.endswith(".py"):
        for n, piece in python_comments(text):
            found.setdefault(n, []).append(piece)
    else:
        if path.endswith(".rs"):
            regions = rust_comment_regions(text)
        elif path.endswith(".sh"):
            regions = shell_comment_regions(text)
        else:
            regions = hash_comment_regions(text)
        starts = [0]
        for line in lines:
            starts.append(starts[-1] + len(line) + 1)
        for start, end in regions:
            n = bisect.bisect_right(starts, start)
            while n <= len(lines) and starts[n - 1] < end:
                found.setdefault(n, []).append(text[max(start, starts[n - 1]):min(end, starts[n] - 1)])
                n += 1
    for n in sorted(found):
        yield n, "\n".join(found[n])


def check(root: str = ROOT) -> list:
    """Every `file:line id` for a comment id whose milestone file has no such task in its table."""
    files = milestone_files(root)
    known = {num: tasks(path) for num, path in files.items()}
    me = rel_path(os.path.abspath(__file__), root)
    bad = []
    for top in CHECKED_DIRS:
        for dirpath, dirs, names in os.walk(os.path.join(root, top)):
            dirs[:] = [d for d in dirs if d not in ("fixtures", "target", ".git", "generated")]
            for name in names:
                path = os.path.join(dirpath, name)
                rel = rel_path(path, root)
                if not name.endswith(CHECKED_SUFFIXES) or rel in (me, "tools/procgen/tests/test_task_ids.py"):
                    continue
                with open(path, encoding="utf-8", errors="replace") as f:
                    lines = f.read().splitlines()
                for n, text in comment_text(path, lines):
                    for m in TASK_ID.finditer(text):
                        num, tid = m.group(1), "T" + m.group(2)
                        ident = f"M{num}-{tid}"
                        if tid in known.get(num, {}) or f"{rel}: {ident}" in ALLOWED or f"*: {ident}" in ALLOWED:
                            continue
                        bad.append(f"{rel}:{n} {ident}")
    return bad


def main(argv=None, root: str = ROOT) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--milestone")
    ap.add_argument("--status", action="store_true", help="append each task's Status column")
    ap.add_argument("--check", action="store_true", help="scan source comments for ids missing from their table")
    ap.add_argument("ids", nargs="*")
    a = ap.parse_args(argv)
    if a.check:
        bad = check(root)
        for line in bad:
            print(line)
        return 1 if bad else 0
    files = milestone_files(root)
    default = a.milestone
    # The current milestone is needed only for bare ids, so qualified lookups work whatever the roadmap says.
    if default is None and (not a.ids or any(not TASK_ID.fullmatch(t.upper()) for t in a.ids)):
        default = current_milestone(root)
        if default is None:
            return 2
    cache = {}
    code = 0
    for tid in a.ids or sorted(tasks(default), key=lambda t: int(t[1:])):
        m = TASK_ID.fullmatch(tid.upper())
        if m and m.group(1) not in files:
            print(f"{tid.upper()} (no milestone file)")
            code = 1
            continue
        path = files[m.group(1)] if m else default
        tid = tid.upper().split("-")[-1]
        rows = cache.setdefault(path, tasks(path))
        if tid not in rows:
            print(f"{tid} (not in the table)")
            code = 1
            continue
        desc, status = rows[tid]
        print(f"{tid} ({desc})" + (f"  [{status}]" if a.status else ""))
    return code


if __name__ == "__main__":
    sys.exit(main())

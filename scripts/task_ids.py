#!/usr/bin/env python3
"""Print milestone task ids with a short description, so status messages never carry a bare id.

Usage: scripts/task_ids.py [--milestone FILE] [T05 M9.5-T06 ...]   (no ids: every task in the table)
       scripts/task_ids.py --check    comments naming a task id its milestone's table lacks (exit 1, `file:line id`)
The description is the task's title from the milestone's ordered task table, cut at its first colon or parenthesis.
A milestone-qualified id (`M9.5-T48`, `M13.5-T02`) reads that milestone's file; a bare one the current milestone's (the one
row of docs/roadmap.md whose Status is `in progress`).
"""
import argparse
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


MILESTONE_FILE = re.compile(r"m(\d+(?:\.\d+)?)-")
TASK_ID = re.compile(r"\bM(\d+(?:\.\d+)?)-T(\d+)\b")
CHECKED_DIRS = ("src", "native", "tools", "scripts", "tests")
CHECKED_SUFFIXES = (".gd", ".rs", ".py", ".sh")
ROADMAP_ROW = re.compile(r"\|\s*\**M(\d+(?:\.\d+)?)\b[^|]*\|\s*([^|]*)\|")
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


def current_milestone(root: str = ROOT) -> str:
    """The file of the roadmap's one milestone in progress; with none or several, the highest-numbered file."""
    files = milestone_files(root)
    running = []
    roadmap = os.path.join(root, "docs", "roadmap.md")
    if os.path.isfile(roadmap):
        with open(roadmap, encoding="utf-8") as f:
            for line in f:
                m = ROADMAP_ROW.match(line)
                if m and "in progress" in m.group(2) and m.group(1) in files:
                    running.append(m.group(1))
    if len(running) == 1:
        return files[running[0]]
    print(f"task_ids: the roadmap has {len(running)} milestones in progress, not one; using the highest-numbered file",
          file=sys.stderr)
    return files[max(files, key=milestone_key)]


def short_title(title: str) -> str:
    title = re.sub(r"`", "", title).strip()
    cut = re.split(r":|\s\(", title, maxsplit=1)[0].strip()
    return cut


def tasks(path: str) -> dict:
    rows = {}
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    for line in lines:
        m = re.match(r"\|\s*(?:M[\d.]+-)?(T\d+)\s*\|[^|]*\|\s*([^|]+?)\s*\|", line)
        if m:
            rows[m.group(1)] = (short_title(m.group(2)), line.rstrip().rsplit("|", 2)[-2].strip())
    return rows


def comment_start(line: str, path: str) -> int:
    """Where the line's comment starts, so a marker inside a string literal is not taken for one; -1 without a comment."""
    rust, shell = path.endswith(".rs"), path.endswith(".sh")
    marker = "//" if rust else "#"
    quotes = '"' if rust else "\"'"
    quote = None
    i = 0
    while i < len(line):
        c = line[i]
        if quote:
            if c == "\\" and not (shell and quote == "'"):
                i += 1
            elif c == quote:
                quote = None
        elif c in quotes:
            quote = c
        elif line.startswith(marker, i) and not (shell and i > 0 and not line[i - 1].isspace()):
            return i
        i += 1
    return -1


def rel_path(path: str, root: str) -> str:
    return os.path.relpath(path, root).replace(os.sep, "/")


def comment_text(path: str, lines: list):
    """Yield (line number, the comment part of the line) for the comments of one source file."""
    in_doc = False
    for n, line in enumerate(lines, 1):
        if path.endswith(".py"):
            was_doc = in_doc
            if line.count('"""') % 2 == 1:
                in_doc = not in_doc
            if was_doc or '"""' in line:
                yield n, line
                continue
        pos = comment_start(line, path)
        if pos >= 0:
            yield n, line[pos:]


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


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--milestone")
    ap.add_argument("--status", action="store_true", help="append each task's Status column")
    ap.add_argument("--check", action="store_true", help="scan source comments for ids missing from their table")
    ap.add_argument("ids", nargs="*")
    a = ap.parse_args()
    if a.check:
        bad = check()
        for line in bad:
            print(line)
        return 1 if bad else 0
    default = a.milestone or current_milestone()
    files = milestone_files()
    cache = {}
    for tid in a.ids or sorted(tasks(default), key=lambda t: int(t[1:])):
        m = TASK_ID.fullmatch(tid.upper())
        path = files.get(m.group(1), default) if m else default
        tid = tid.upper().split("-")[-1]
        rows = cache.setdefault(path, tasks(path))
        if tid not in rows:
            print(f"{tid} (not in the table)")
            continue
        desc, status = rows[tid]
        print(f"{tid} ({desc})" + (f"  [{status}]" if a.status else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())

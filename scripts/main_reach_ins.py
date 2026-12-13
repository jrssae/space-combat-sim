#!/usr/bin/env python3
"""List the `src/` and `data/` files that still reach `Main` instead of the `GameServices` they are handed.

Goal: keep the services migration closed. This is a gate: it exits 1 when any `src/` or `data/` file (mission and scenario scripts live in `data/`) reaches `Main`, and the quick tier
runs it (`tools/procgen/tests/test_main_reach_ins.py`), so a new reach-in fails CI.

Usage:
    python3 scripts/main_reach_ins.py                  every GDScript file under src/ and data/; exit 1 on any reach-in
    python3 scripts/main_reach_ins.py PATH...          only these files or folders
    python3 scripts/main_reach_ins.py --report ...     print the counts and always exit 0

Counted, with comments and strings stripped: a member of `scene_root` (Main typed as Node3D) other than the plain Node API
in `SCENE_ROOT_API` (`services.scene_root.world`), the `Main` type named anywhere (`var main: Main`, `get_parent() as Main`), a
variable called `main`, `_main` or `p_main` reached into (`main.ship`), and another object's `main` read (`host.main`).
`src/game/main.gd` and `src/autoload/game.gd` (which builds Main and sets its exports) are exempt; a local that is not a Main
is allow-listed by its file and line text. The guard is name-based: it does not see an untyped alias
(`var host = get_parent(); host.ship`), so that is the gate's limit.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXEMPT = {"src/game/main.gd", "src/autoload/game.gd"}
# (file, code line with comments and strings stripped): a local named `main` that is not a Main.
ALLOWED = {("src/ship/thruster_layout.gd", "if main.is_empty():")}
# The Node calls src/ makes on `scene_root` today; any other member would be a Main field or method.
SCENE_ROOT_API = {"add_child", "remove_child", "get_tree", "get_window", "get_viewport"}
SCENE_ROOT_MEMBER = re.compile(r"\bscene_root\.([A-Za-z_]\w*)")
TYPE_NAME = re.compile(r"\bMain\b")
REACH = re.compile(r"(?<![\w.])(?:main|_main|p_main)\.(?=[A-Za-z_])")
THROUGH = re.compile(r"\.(?:main|_main)\b(?!\s*\()")


def strip_code(text: str) -> list[str]:
    """The source's lines with every comment and string literal blanked, so only code is matched."""
    out: list[str] = []
    i, n = 0, len(text)
    quote = ""
    while i < n:
        c = text[i]
        if quote:
            if c == "\\" and i + 1 < n and text[i + 1] != "\n":
                out.append("  ")
                i += 2
                continue
            if text.startswith(quote, i):
                out.append(" " * len(quote))
                i += len(quote)
                quote = ""
                continue
            out.append("\n" if c == "\n" else " ")
            i += 1
            continue
        if c == "#":
            end = text.find("\n", i)
            end = n if end < 0 else end
            out.append(" " * (end - i))
            i = end
            continue
        if c in "\"'":
            quote = c * 3 if text.startswith(c * 3, i) else c
            out.append(" " * len(quote))
            i += len(quote)
            continue
        out.append(c)
        i += 1
    return "".join(out).split("\n")


def scene_root_reaches(line: str) -> int:
    """How many `scene_root.<member>` accesses on the line are not plain Node API."""
    return sum(1 for member in SCENE_ROOT_MEMBER.findall(line) if member not in SCENE_ROOT_API)


def rel_path(path: Path) -> str:
    """The repo-relative path; both sides resolved, since Windows may spell one temp folder two ways."""
    return path.resolve().relative_to(ROOT.resolve()).as_posix()


def count_file(path: Path) -> tuple[int, int]:
    """(Main type names, reach-ins) in one file."""
    rel = rel_path(path)
    if rel in EXEMPT:
        return 0, 0
    names = reaches = 0
    for line in strip_code(path.read_text(encoding="utf-8")):
        if (rel, line.strip()) in ALLOWED:
            continue
        names += len(TYPE_NAME.findall(line))
        reaches += len(REACH.findall(line)) + len(THROUGH.findall(line)) + scene_root_reaches(line)
    return names, reaches


def files_of(args: list[str]) -> list[Path]:
    """The GDScript files named, or under the folders named; all of src/ and data/ by default."""
    found: list[Path] = []
    for arg in args or ["src", "data"]:
        path = (ROOT / arg).resolve() if not Path(arg).is_absolute() else Path(arg)
        found.extend(sorted(path.rglob("*.gd")) if path.is_dir() else [path])
    return found


def main(argv: list[str]) -> int:
    report_only = "--report" in argv
    argv = [a for a in argv if a != "--report"]
    rows: list[tuple[int, int, str]] = []
    for path in files_of(argv):
        names, reaches = count_file(path)
        if names or reaches:
            rows.append((names, reaches, rel_path(path)))
    rows.sort(key=lambda r: (-(r[0] + r[1]), r[2]))
    for names, reaches, rel in rows:
        print(f"{reaches:5d} reach-ins {names:3d} Main  {rel}")
    total_reaches = sum(r[1] for r in rows)
    total_names = sum(r[0] for r in rows)
    print(f"{len(rows)} files, {total_reaches} reach-ins, {total_names} Main type names")
    return 0 if report_only or not rows else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

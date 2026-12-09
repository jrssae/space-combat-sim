#!/usr/bin/env python3
"""Keep files from growing past their size limits, and the "write a mission" reading list under its token budget.

The ratchet: `tests/size_ratchet.txt` lists every file already over its hard limit, one row `<path> <size> <unit>` with an optional
`# reason`. A listed file may not grow past its row; an unlisted file may not cross its hard limit; a row whose file is gone or is
now within its limit is stale and must be removed by the task that fixed it. Limits (Q5): GDScript in src/ and tests/ 600 lines,
Rust under native/src/ 1000 lines, Python under tools/ and scripts/ 800 lines, docs under docs/ 10k tokens (bytes / 4; a milestone
file of M9.5 gets 15k). Exempt by path: info.md, docs/architecture/decisions.md, generated pages (docs/catalogue/), docs/history/,
and every milestone file except M9.5's and M10's (accepted ones are history; M10's is listed shrink-only).

The reading budget: the existing paths listed under "## Write a mission" in docs/README.md (a directory counts every tracked file in
it, a missing path counts 0) must total at most 30k tokens.

Python 3.11, stdlib only; pathlib throughout so it runs under Git Bash and macOS. Exit 1 lists each problem.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RATCHET_FILE = "tests/size_ratchet.txt"
READING_BUDGET = 30_000
SKIP_PARTS = {"__pycache__", ".godot", ".venv", "target", "reports", ".tools", "node_modules", ".git"}
SKIP_PREFIXES = ("assets/generated/", "native/target/", "reports/")
SCAN_DIRS = ("src", "tests", "native/src", "tools", "scripts", "docs", "CLAUDE.md")

EXEMPT_DOCS = {"docs/architecture/decisions.md"}
EXEMPT_DOC_PREFIXES = ("docs/catalogue/", "docs/history/")
# Milestone files that stay on the ratchet: M9.5's and M10's; the rest are accepted history.
RATCHETED_MILESTONES = ("docs/milestones/m9.5", "docs/milestones/m10-factions-and-capital-ships.md")
DOC_LIMIT_TOKENS = 10_000
M95_LIMIT_TOKENS = 15_000
ROW = re.compile(r"^(\S+)\s+(\d+)\s+(lines|tokens)\s*(?:#.*)?$")


def tracked_files(root: Path) -> list[str]:
    """Posix paths of the files to scan: the tracked ones in a git checkout, else a filtered walk of the tree."""
    names: list[str] | None = None
    if (root / ".git").exists():
        try:
            out = subprocess.run(["git", "ls-files", "-z", "--", *SCAN_DIRS], cwd=root, capture_output=True, check=True)
            names = [n for n in out.stdout.decode("utf-8").split("\0") if n]
        except (OSError, subprocess.CalledProcessError):
            names = None
    if names is None:
        names = []
        for entry in SCAN_DIRS:
            base = root / entry
            if base.is_file():
                names.append(entry)
            elif base.is_dir():
                names.extend(p.relative_to(root).as_posix() for p in base.rglob("*")
                             if p.is_file() and not SKIP_PARTS.intersection(p.relative_to(root).parts))
    return sorted(n for n in names if (root / n).is_file() and not n.startswith(SKIP_PREFIXES))


def limit_for(rel: str) -> tuple[int, str] | None:
    """(hard limit, unit) for a path, or None when it is not measured or is exempt."""
    if rel.endswith(".gd") and rel.startswith(("src/", "tests/")):
        return 600, "lines"
    if rel.endswith(".rs") and rel.startswith("native/src/"):
        return 1000, "lines"
    if rel.endswith(".py") and rel.startswith(("tools/", "scripts/")):
        return 800, "lines"
    if rel.endswith(".md") and rel.startswith("docs/"):
        if rel in EXEMPT_DOCS or rel.startswith(EXEMPT_DOC_PREFIXES):
            return None
        if rel.startswith("docs/milestones/"):
            if not rel.startswith(RATCHETED_MILESTONES):
                return None
            return (M95_LIMIT_TOKENS if "m9.5" in rel else DOC_LIMIT_TOKENS), "tokens"
        return DOC_LIMIT_TOKENS, "tokens"
    return None


def measure(path: Path, unit: str) -> int:
    data = path.read_bytes()
    if unit == "tokens":
        return len(data) // 4
    return data.count(b"\n") + (1 if data and not data.endswith(b"\n") else 0)


def read_rows(root: Path) -> dict[str, tuple[int, str]]:
    rows: dict[str, tuple[int, str]] = {}
    path = root / RATCHET_FILE
    if not path.is_file():
        return rows
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        match = ROW.match(line.strip())
        if match:
            rows[match.group(1)] = (int(match.group(2)), match.group(3))
    return rows


def measured_over_limit(root: Path) -> dict[str, tuple[int, str]]:
    """Every scanned file over its hard limit, with its current size."""
    over: dict[str, tuple[int, str]] = {}
    for rel in tracked_files(root):
        limit = limit_for(rel)
        if limit:
            size = measure(root / rel, limit[1])
            if size > limit[0]:
                over[rel] = (size, limit[1])
    return over


def check_ratchet(root: Path) -> list[str]:
    rows = read_rows(root)
    problems: list[str] = []
    advice = ("raise the row only with a one-line reason when a planned M9.5 task must grow the file before its split; "
              "otherwise split or trim the file")
    for rel, (size, unit) in sorted(measured_over_limit(root).items()):
        limit = limit_for(rel)[0]
        if rel not in rows:
            problems.append(f"{rel}: {size} {unit}, over the hard limit of {limit} and not listed in {RATCHET_FILE}; {advice}")
        elif size > rows[rel][0]:
            problems.append(f"{rel}: {size} {unit}, grown past its row of {rows[rel][0]} (limit {limit}); {advice}")
    for rel, (row_size, unit) in sorted(rows.items()):
        limit = limit_for(rel)
        path = root / rel
        if limit is None or not path.is_file():
            problems.append(f"{rel}: stale row, the file is gone or no longer measured; remove its row from {RATCHET_FILE}")
        elif measure(path, unit) <= limit[0]:
            problems.append(f"{rel}: stale row, now {measure(path, unit)} {unit}, within the limit of {limit[0]}; "
                            f"remove its row from {RATCHET_FILE}")
    return problems


def mission_reading_list(root: Path) -> list[str]:
    """The backticked paths of the list items under '## Write a mission' in docs/README.md."""
    readme = root / "docs" / "README.md"
    if not readme.is_file():
        return []
    paths: list[str] = []
    inside = False
    for line in readme.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            inside = line.strip() == "## Write a mission"
        elif inside and re.match(r"\s*[-*]\s", line):
            match = re.search(r"`([^`]+)`", line)
            if match:
                paths.append(match.group(1))
    return paths


def reading_tokens(root: Path) -> tuple[int, list[str]]:
    """Total tokens (bytes / 4) of the existing listed paths, and the listed paths that exist."""
    files = tracked_files(root) if root.exists() else []
    total = 0
    found: list[str] = []
    for entry in mission_reading_list(root):
        rel = entry.rstrip("/")
        path = root / rel
        if path.is_file():
            total += path.stat().st_size // 4
            found.append(entry)
        elif path.is_dir():
            members = [f for f in files if f.startswith(rel + "/")]
            if not members:
                members = [p.relative_to(root).as_posix() for p in path.rglob("*")
                           if p.is_file() and not SKIP_PARTS.intersection(p.relative_to(root).parts)]
            total += sum((root / f).stat().st_size // 4 for f in members)
            found.append(entry)
    return total, found


def check_reading_budget(root: Path) -> list[str]:
    total, _ = reading_tokens(root)
    if total > READING_BUDGET:
        return [f"docs/README.md: the 'Write a mission' reading list is {total} tokens, over the budget of {READING_BUDGET}; "
                f"shorten a listed page or drop an entry"]
    return []


def main(root: Path = ROOT) -> int:
    problems = check_ratchet(root) + check_reading_budget(root)
    if "--baseline" in sys.argv:
        for rel, (size, unit) in sorted(measured_over_limit(root).items()):
            print(f"{rel} {size} {unit}")
        return 0
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

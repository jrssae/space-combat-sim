#!/usr/bin/env python3
"""Keep files from growing past their size limits, and the "write a mission" reading list under its token budget.

The ratchet: `tests/size_ratchet.txt` lists every file already over its hard limit, one row `<path> <size> <unit>` with an optional
`# reason`. The unit is the file kind's: lines for code, tokens (bytes / 4) for docs. Rows only tighten: a listed file may not grow
past its row, a row above the file's current size must be lowered to it, an unlisted file may not cross its hard limit, and a row whose
file is gone or within its limit is stale. Duplicate rows and a wrong unit are errors. Limits: GDScript 600 lines (every tracked .gd
except the vendored addons/gut and addons/lens_effects), Rust under native/src/ 1000 lines, Python under tools/ and scripts/ 800
lines, docs under docs/ 10k tokens (a milestone file or task page of M9.5 gets 15k), CLAUDE.md 2k tokens
(8 000 bytes).
Exempt by path: info.md, docs/architecture/decisions.md, generated pages (docs/catalogue/), docs/history/, and the files of an
accepted milestone. A milestone is accepted when the `**Status:**` line of its own file (`docs/milestones/mN-*.md`) says so; that
file and its task folder (`docs/milestones/mN/`) share the status. Every other milestone file is measured, so a new or running
milestone cannot grow past the limit unseen.

The reading budget: the paths listed under "## Write a mission" in docs/README.md (a directory counts every tracked file in it) must
total at most 30k tokens. A listed path that does not exist must say "planned" in its own parenthetical, else it is a typo and an error.
docs/README.md's listed sizes must also match the real files.

It reads tracked and staged files only (`git ls-files`, like scripts/check_sections.py): an untracked file is checked once it is
staged, and in CI.

Python 3.11, stdlib only; pathlib throughout so it runs under Git Bash and macOS. Exit 1 lists each problem.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RATCHET_FILE = "tests/size_ratchet.txt"
RULE = "see the ratchet rule in docs/milestones/m9.5/T16.md"
READING_BUDGET = 30_000
SKIP_PARTS = {"__pycache__", ".godot", ".venv", "target", "reports", ".tools", "node_modules", ".git"}
# Vendored upstream code is not ours to split.
SKIP_PREFIXES = ("assets/generated/", "native/target/", "reports/", "addons/gut/", "addons/lens_effects/")
SCAN_DIRS = ("src", "tests", "native/src", "tools", "scripts", "docs", "CLAUDE.md")
GD_SPEC = "*.gd"

EXEMPT_DOCS = {"docs/architecture/decisions.md"}
EXEMPT_DOC_PREFIXES = ("docs/catalogue/", "docs/history/")
DOC_LIMIT_TOKENS = 10_000
M95_LIMIT_TOKENS = 15_000
CLAUDE_MD_LIMIT_TOKENS = 2_000  # 8 000 bytes
ROW = re.compile(r"^(\S+)\s+(\d+)\s+(lines|tokens)\s*(?:#.*)?$")
STATUS_ACCEPTED = re.compile(r"^\*\*Status:\*\*\s*\**\s*accepted", re.I)
MILESTONE_KEY = re.compile(r"m\d+(?:\.\d+)?")
LIST_ITEM = re.compile(r"\s*(?:[-*]|\d+\.)\s")
PATHLIKE = re.compile(r"^\S*(?:/|\.[A-Za-z0-9]+$)\S*$")
SIZE_IN_NOTE = re.compile(r"^\s*(?:~|about\s+)?(\d+(?:\.\d+)?)k\b")
VENDORED_PREFIXES = ("addons/gut/", "addons/lens_effects/")


def tracked_files(root: Path) -> list[str]:
    """Posix paths of the files to scan: the tracked and staged ones in a git checkout, else a filtered walk of the tree."""
    names: list[str] | None = None
    if (root / ".git").exists():
        try:
            out = subprocess.run(["git", "ls-files", "-z", "--", *SCAN_DIRS, GD_SPEC], cwd=root, capture_output=True, check=True)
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
        names.extend(p.relative_to(root).as_posix() for p in root.rglob(GD_SPEC)
                     if p.is_file() and not SKIP_PARTS.intersection(p.relative_to(root).parts))
    return sorted({n for n in names if (root / n).is_file() and not n.startswith(SKIP_PREFIXES)})


def milestone_key(rel: str) -> str | None:
    """The milestone a docs/milestones/ path belongs to ('m9.5' for m9.5-plan.md and for m9.5/T01.md)."""
    parts = rel.split("/")
    match = MILESTONE_KEY.match(parts[2]) if len(parts) > 2 else None
    return match.group(0) if match else None


def accepted_milestones(root: Path) -> frozenset[str]:
    """Milestones whose own file's Status line says accepted; their file and task folder are history."""
    keys: set[str] = set()
    for path in (root / "docs" / "milestones").glob("m*-*.md"):
        key = milestone_key(path.relative_to(root).as_posix())
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("**Status:**"):
                if key and STATUS_ACCEPTED.match(line):
                    keys.add(key)
                break
    return frozenset(keys)


def limit_for(rel: str, accepted: frozenset[str] = frozenset()) -> tuple[int, str] | None:
    """(hard limit, unit) for a path, or None when it is not measured or is exempt."""
    if rel.endswith(".gd"):
        return 600, "lines"
    if rel.endswith(".rs") and rel.startswith("native/src/"):
        return 1000, "lines"
    if rel.endswith(".py") and rel.startswith(("tools/", "scripts/")):
        return 800, "lines"
    if rel == "CLAUDE.md":
        return CLAUDE_MD_LIMIT_TOKENS, "tokens"
    if rel.endswith(".md") and rel.startswith("docs/"):
        if rel in EXEMPT_DOCS or rel.startswith(EXEMPT_DOC_PREFIXES):
            return None
        if rel.startswith("docs/milestones/"):
            key = milestone_key(rel)
            if key in accepted:
                return None
            return (M95_LIMIT_TOKENS if key == "m9.5" else DOC_LIMIT_TOKENS), "tokens"
        return DOC_LIMIT_TOKENS, "tokens"
    return None


def measure(path: Path, unit: str) -> int:
    data = path.read_bytes()
    if unit == "tokens":
        return len(data) // 4
    return data.count(b"\n") + (1 if data and not data.endswith(b"\n") else 0)


def read_rows(root: Path) -> tuple[dict[str, tuple[int, str]], list[str]]:
    """The rows of the ratchet file, and the problems in the file itself (duplicates, lines that are not rows)."""
    rows: dict[str, tuple[int, str]] = {}
    problems: list[str] = []
    path = root / RATCHET_FILE
    if not path.is_file():
        return rows, problems
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        match = ROW.match(line.strip())
        if not match:
            problems.append(f"{RATCHET_FILE}:{number}: not a row '<path> <size> <lines|tokens> [# reason]': {line.strip()}")
        elif match.group(1) in rows:
            problems.append(f"{RATCHET_FILE}:{number}: duplicate row for {match.group(1)}; keep one")
        else:
            rows[match.group(1)] = (int(match.group(2)), match.group(3))
    return rows, problems


def measured_over_limit(root: Path) -> dict[str, tuple[int, str]]:
    """Every scanned file over its hard limit, with its current size."""
    accepted = accepted_milestones(root)
    over: dict[str, tuple[int, str]] = {}
    for rel in tracked_files(root):
        limit = limit_for(rel, accepted)
        if limit:
            size = measure(root / rel, limit[1])
            if size > limit[0]:
                over[rel] = (size, limit[1])
    return over


def check_ratchet(root: Path) -> list[str]:
    rows, problems = read_rows(root)
    accepted = accepted_milestones(root)
    advice = ("raise the row only with a one-line reason when a planned task must grow the file before its split; "
              f"otherwise split or trim the file ({RULE})")
    for rel, (size, unit) in sorted(measured_over_limit(root).items()):
        limit = limit_for(rel, accepted)[0]
        if rel not in rows:
            problems.append(f"{rel}: {size} {unit}, over the hard limit of {limit} and not listed in {RATCHET_FILE}; {advice}")
        elif rows[rel][1] == unit and size > rows[rel][0]:
            problems.append(f"{rel}: {size} {unit}, grown past its row of {rows[rel][0]} (limit {limit}); {advice}")
    for rel, (row_size, unit) in sorted(rows.items()):
        limit = limit_for(rel, accepted)
        path = root / rel
        if limit is None or not path.is_file():
            problems.append(f"{rel}: stale row, the file is gone or no longer measured; remove its row from {RATCHET_FILE} ({RULE})")
        elif unit != limit[1]:
            problems.append(f"{rel}: its row counts {unit} but this kind of file is measured in {limit[1]}; fix the row's unit")
        else:
            size = measure(path, unit)
            if size <= limit[0]:
                problems.append(f"{rel}: stale row, now {size} {unit}, within the limit of {limit[0]}; "
                                f"remove its row from {RATCHET_FILE} ({RULE})")
            elif row_size > size:
                problems.append(f"{rel}: stale row, now {size} {unit}, below its row of {row_size}; "
                                f"lower the row to {size} in {RATCHET_FILE} ({RULE})")
    return problems


def mission_reading_list(root: Path) -> list[tuple[str, bool]]:
    """(path, planned) for every backticked path in the list items under '## Write a mission' in docs/README.md.

    An indented continuation line belongs to the item above it. A path is planned only when the parenthetical that directly
    follows it says so.
    """
    readme = root / "docs" / "README.md"
    if not readme.is_file():
        return []
    items: list[str] = []
    inside = open_item = False
    for line in readme.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            inside, open_item = line.strip() == "## Write a mission", False
        elif not inside:
            continue
        elif LIST_ITEM.match(line):
            items.append(line)
            open_item = True
        elif not line.strip():
            continue  # an indented block after a blank line still belongs to the item
        elif open_item and line[0] in " \t":
            items[-1] += " " + line.strip()
        else:
            open_item = False
    return [(path, planned) for item in items for path, planned, _ in noted_paths(item)]


def noted_paths(text: str) -> list[tuple[str, bool, str]]:
    """(path, planned, parenthetical) for each backticked path in the text; the parenthetical is the one right after the path."""
    found = []
    for m in re.finditer(r"`([^`]+)`", text):
        if PATHLIKE.match(m.group(1)):
            note = re.match(r"\s*\(([^)]*)\)", text[m.end():])
            note_text = note.group(1) if note else ""
            found.append((m.group(1), bool(re.match(r"\s*planned\b", note_text, re.I)), note_text))
    return found


def dir_files(root: Path, rel: str) -> list[str]:
    """Every tracked file under a directory, whatever its suffix (git's list, else a filtered walk)."""
    if (root / ".git").exists():
        try:
            out = subprocess.run(["git", "ls-files", "-z", "--", rel], cwd=root, capture_output=True, check=True)
            names = [n for n in out.stdout.decode("utf-8").split("\0") if n and (root / n).is_file()]
            if names:
                return names
        except (OSError, subprocess.CalledProcessError):
            pass
    return [p.relative_to(root).as_posix() for p in (root / rel).rglob("*")
            if p.is_file() and not SKIP_PARTS.intersection(p.relative_to(root).parts)]


def path_tokens(root: Path, entry: str) -> int | None:
    """Tokens of a file, or of every tracked file in a directory; None when the path does not exist."""
    rel = entry.rstrip("/")
    path = root / rel
    if path.is_file():
        return path.stat().st_size // 4
    if not path.is_dir():
        return None
    return sum((root / f).stat().st_size // 4 for f in dir_files(root, rel))


def reading_tokens(root: Path) -> tuple[int, list[str]]:
    """Total tokens (bytes / 4) of the existing listed paths, and the listed paths that exist."""
    total = 0
    found: list[str] = []
    for entry, _planned in mission_reading_list(root):
        tokens = path_tokens(root, entry)
        if tokens is not None:
            total += tokens
            found.append(entry)
    return total, found


def check_reading_budget(root: Path) -> list[str]:
    problems: list[str] = []
    for entry, planned in mission_reading_list(root):
        if not (root / entry.rstrip("/")).exists() and not planned:
            problems.append(f"docs/README.md: `{entry}` in the 'Write a mission' list does not exist and is not marked planned; "
                            f"fix the path or mark it '(planned)'")
    total, _ = reading_tokens(root)
    if total > READING_BUDGET:
        problems.append(f"docs/README.md: the 'Write a mission' reading list is {total} tokens, over the budget of {READING_BUDGET}; "
                        f"shorten a listed page or drop an entry")
    return problems


def readme_size_problems(root: Path) -> list[str]:
    """Problems in the sizes docs/README.md lists ('`path` (5.6k)'): off by more than max(25%, 0.5k), a planned path that now
    exists, or a size given for a vendored path (not ours, not budgeted). Directories count their tracked files."""
    readme = root / "docs" / "README.md"
    if not readme.is_file():
        return []
    problems: list[str] = []
    for path, planned, note in noted_paths(readme.read_text(encoding="utf-8")):
        size = SIZE_IN_NOTE.search(note)
        if size and (path.rstrip("/") + "/").startswith(VENDORED_PREFIXES):
            problems.append(f"docs/README.md: `{path}` is vendored upstream code and gets no size row; drop the row")
            continue
        real = path_tokens(root, path)
        if real is None:
            continue
        if planned:
            problems.append(f"docs/README.md: `{path}` is marked planned but exists; drop 'planned' and give its size ({real / 1000:.1f}k)")
        elif size and abs(float(size.group(1)) * 1000 - real) > max(0.25 * real, 500):
            problems.append(f"docs/README.md: `{path}` is listed at {size.group(1)}k but is {real / 1000:.1f}k; update the listed size")
    return problems


def main(root: Path = ROOT) -> int:
    problems = check_ratchet(root) + check_reading_budget(root) + readme_size_problems(root)
    if "--baseline" in sys.argv:
        for rel, (size, unit) in sorted(measured_over_limit(root).items()):
            print(f"{rel} {size} {unit}")
        return 0
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

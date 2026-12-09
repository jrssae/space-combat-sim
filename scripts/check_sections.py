#!/usr/bin/env python3
"""Check that every architecture `§N` / `§N.M` reference in the code resolves to a heading.

`docs/architecture.md` is an index whose "Heading lookup" lists one `###` heading per section ("### 5.2 ...", "### 15.14b ...",
"### 17. ..."); a reference resolves when that number is a heading there. Scanned: src/, native/src/, tools/, scripts/, tests/.

Deliberately excluded: a line that names a document other than the architecture before the `§` (a `<name>.md` that is not
`architecture.md`, or "howto") cites that document's own sections. Only `§` followed by a digit counts. Exit 1 lists each
unresolved reference as file:line.

Python 3.11, stdlib only; pathlib throughout so it runs under Git Bash and macOS.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = ("src", "native/src", "tools", "scripts", "tests")
SCAN_SUFFIXES = {".gd", ".rs", ".py", ".sh", ".md", ".txt", ".tscn", ".tres", ".cfg", ".json", ".yml", ".yaml", ".toml"}
SKIP_PARTS = {"__pycache__", ".godot", "target", ".venv", "fixtures"}

HEADING = re.compile(r"^#{1,6}\s+(\d+(?:\.\d+)*[a-z]?)(?:[.\s]|$)")
REF = re.compile("§(\\d+(?:\\.\\d+)*[a-z]?)")
OTHER_DOC = re.compile(r"howto|[A-Za-z0-9_-]+\.md", re.IGNORECASE)


def known_sections(architecture_text: str) -> set[str]:
    """The section numbers the index's headings define."""
    found: set[str] = set()
    for line in architecture_text.splitlines():
        match = HEADING.match(line)
        if match:
            found.add(match.group(1))
    return found


def unresolved_in_text(text: str, sections: set[str]) -> list[tuple[int, str]]:
    """(line number, reference) for each architecture reference in `text` that no heading defines."""
    bad: list[tuple[int, str]] = []
    for number, line in enumerate(text.splitlines(), 1):
        for match in REF.finditer(line):
            before = line[: match.start()]
            if any(m.group(0).lower() != "architecture.md" for m in OTHER_DOC.finditer(before)):
                continue
            if match.group(1) not in sections:
                bad.append((number, "§" + match.group(1)))
    return bad


def scan_files(root: Path):
    for name in SCAN_DIRS:
        base = root / name
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if path.is_file() and path.suffix in SCAN_SUFFIXES and not SKIP_PARTS.intersection(path.relative_to(root).parts):
                yield path


def check_tree(root: Path) -> tuple[list[str], int]:
    """(unresolved "file:line: ref" strings, number of references checked) for the tree under `root`."""
    sections = known_sections((root / "docs" / "architecture.md").read_text(encoding="utf-8"))
    problems: list[str] = []
    checked = 0
    for path in scan_files(root):
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        checked += len(REF.findall(text))
        rel = path.relative_to(root).as_posix()
        for number, ref in unresolved_in_text(text, sections):
            problems.append(f"{rel}:{number}: {ref}")
    return problems, checked


def main() -> int:
    problems, checked = check_tree(ROOT)
    if problems:
        print(f"{len(problems)} unresolved section reference(s):")
        print("\n".join(problems))
        return 1
    print(f"{checked} section references resolve through docs/architecture.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())

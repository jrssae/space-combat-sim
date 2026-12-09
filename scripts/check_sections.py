#!/usr/bin/env python3
"""Check that every architecture `§N` reference in the code points at a section that still exists.

`docs/architecture.md` is an index: its "Heading lookup" has one `### N ...` heading per section, each followed by a
"Read [...](architecture/<page>.md)" link. A reference resolves when the index names the number and the linked page (or a page
that hub page links to) still carries a heading with that number. Every `§` followed by a digit counts, and both ends of a
range (`§5.2-5.4`) are checked. Files are the tracked ones under src/, native/src/, tools/, scripts/ and tests/ (all files
when the tree is not a git checkout). Exit 1 lists each problem as file:line.

Python 3.11, stdlib only; pathlib throughout so it runs under Git Bash and macOS.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = ("src", "native/src", "tools", "scripts", "tests")
SCAN_SUFFIXES = {".gd", ".rs", ".py", ".sh", ".md", ".txt", ".tscn", ".tres", ".cfg", ".json", ".yml", ".yaml", ".toml",
                 ".gdshader", ".gdshaderinc", ".glsl"}
SKIP_PARTS = {"__pycache__", ".godot", ".venv"}

INDEX_HEADING = re.compile(r"^#{1,6}\s+(\d+(?:\.\d+)*[a-z]?)(?:[.\s]|$)")
PAGE_HEADING = re.compile(r"^#{1,6}\s+§?(\d+(?:\.\d+)*[a-z]?)(?:[.\s]|$)")
READ_LINK = re.compile(r"^Read \[[^\]]*\]\(([^)]+\.md)\)")
MD_LINK = re.compile(r"\]\(([^)#]+\.md)\)")
NUMBER = r"\d+(?:\.\d+)*[a-z]?"
REF = re.compile(rf"§\s?({NUMBER})(?:\s?[-–]\s?§?({NUMBER}))?")


def _page_headings(page: Path, follow_links: bool) -> set[str]:
    """Section numbers a page's headings carry; a hub page lends its linked pages' headings too."""
    if not page.is_file():
        return set()
    text = page.read_text(encoding="utf-8")
    found = {m.group(1) for line in text.splitlines() if (m := PAGE_HEADING.match(line))}
    if follow_links:
        for link in MD_LINK.findall(text):
            found |= _page_headings((page.parent / link).resolve(), follow_links=False)
    return found


def known_sections(root: Path) -> set[str]:
    """Section numbers the index names whose linked page still has the heading."""
    index = root / "docs" / "architecture.md"
    lines = index.read_text(encoding="utf-8").splitlines()
    cache: dict[Path, set[str]] = {}
    found: set[str] = set()
    pending: str | None = None
    for line in lines:
        heading = INDEX_HEADING.match(line)
        if heading:
            pending = heading.group(1)
            continue
        link = READ_LINK.match(line)
        if link and pending is not None:
            page = (index.parent / link.group(1)).resolve()
            if page not in cache:
                cache[page] = _page_headings(page, follow_links=True)
            if pending in cache[page]:
                found.add(pending)
            pending = None
    return found


def unresolved_in_text(text: str, sections: set[str]) -> tuple[list[tuple[int, str]], int]:
    """(line number, reference) for each reference no section answers, and how many references were checked."""
    bad: list[tuple[int, str]] = []
    checked = 0
    for number, line in enumerate(text.splitlines(), 1):
        for match in REF.finditer(line):
            for ref in filter(None, match.groups()):
                checked += 1
                if ref not in sections:
                    bad.append((number, "§" + ref))
    return bad, checked


def _tracked_files(root: Path) -> list[Path] | None:
    """The committed and staged files under the scan dirs, or None outside a git checkout."""
    try:
        out = subprocess.run(["git", "ls-files", "-z", "--", *SCAN_DIRS], cwd=root, capture_output=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    return [root / name for name in out.stdout.decode("utf-8").split("\0") if name]


def scan_files(root: Path):
    paths = _tracked_files(root) if (root / ".git").exists() else None
    if paths is None:
        paths = [p for name in SCAN_DIRS if (root / name).is_dir() for p in sorted((root / name).rglob("*"))]
    for path in paths:
        if path.is_file() and path.suffix in SCAN_SUFFIXES and not SKIP_PARTS.intersection(path.relative_to(root).parts):
            yield path


def check_tree(root: Path) -> tuple[list[str], int]:
    """(problem strings "file:line: ref", number of references checked) for the tree under `root`."""
    sections = known_sections(root)
    problems: list[str] = []
    checked = 0
    for path in scan_files(root):
        rel = path.relative_to(root).as_posix()
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            problems.append(f"{rel}:0: not UTF-8, cannot be checked")
            continue
        bad, count = unresolved_in_text(text, sections)
        checked += count
        problems.extend(f"{rel}:{number}: {ref}" for number, ref in bad)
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

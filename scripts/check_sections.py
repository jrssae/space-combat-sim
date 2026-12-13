#!/usr/bin/env python3
"""Check that every architecture `§N` reference in the code points at a section that still exists.

`docs/architecture.md` is an index: its "Heading lookup" has one `### N ...` heading per section, each followed by a
"Read [...](architecture/<page>.md)" link. A reference resolves when the index names the number and the linked page (or, for a
hub page, a page in its own folder) still carries a heading with that number outside code blocks. Every `§` followed by a digit
counts, and both ends of a range (`§5.2-5.4`, `§5.2-4`) are checked. Files are the tracked ones under src/, native/src/,
tools/, scripts/, tests/ and assets/ (every file when the tree is not a git checkout); their working-tree text is read. Exit 1
lists each problem as file:line, and also when no reference was found at all.

Python 3.11, stdlib only; pathlib throughout so it runs under Git Bash and macOS.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = ("src", "native/src", "tools", "scripts", "tests", "assets")
SCAN_SUFFIXES = {".gd", ".rs", ".py", ".sh", ".md", ".txt", ".tscn", ".tres", ".cfg", ".json", ".yml", ".yaml", ".toml",
                 ".gdshader", ".gdshaderinc", ".glsl"}
SKIP_PARTS = {"__pycache__", ".godot", ".venv"}
SKIP_PREFIXES = ("assets/generated/",)

INDEX_HEADING = re.compile(r"^#{1,6}\s+(\d+(?:\.\d+)*[a-z]?)(?:[.\s]|$)")
PAGE_HEADING = re.compile(r"^#{1,6}\s+§?(\d+(?:\.\d+)*[a-z]?)(?:[.\s]|$)")
READ_LINK = re.compile(r"^Read \[[^\]]*\]\(([^)]+\.md)\)")
MD_LINK = re.compile(r"\]\(([^)#]+\.md)\)")
NUMBER = r"\d+(?:\.\d+)*[a-z]?"
REF = re.compile(rf"§\s?({NUMBER})(?:[-–]§?({NUMBER})|\s[-–]\s(?:§({NUMBER})|(\d+\.\d+[a-z]?)))?")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")


def _page_headings(page: Path, follow_links: bool) -> set[str]:
    """Section numbers a page's headings carry; a hub page lends the headings of the pages in its own folder."""
    if not page.is_file():
        return set()
    text = page.read_text(encoding="utf-8")
    found: set[str] = set()
    fence = ""
    for line in text.splitlines():
        marker = FENCE.match(line)
        if marker:
            mark = marker.group(1)
            if not fence:
                fence = mark
            elif mark[0] == fence[0] and len(mark) >= len(fence) and not line[marker.end():].strip():
                fence = ""
        elif not fence and (m := PAGE_HEADING.match(line)):
            found.add(m.group(1))
    if follow_links:
        own_folder = page.with_suffix("")
        for link in MD_LINK.findall(text):
            target = (page.parent / link).resolve()
            if target.parent == own_folder:
                found |= _page_headings(target, follow_links=False)
    return found


def known_sections(root: Path) -> set[str]:
    """Section numbers the index names whose linked page still has the heading."""
    index = root / "docs" / "architecture.md"
    lines = index.read_text(encoding="utf-8").splitlines()
    cache: dict[Path, set[str]] = {}
    found: set[str] = set()
    pending: str | None = None
    for line in lines:
        if line.startswith("#"):
            heading = INDEX_HEADING.match(line)
            pending = heading.group(1) if heading else None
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
            first, short_end, spaced_end, dotted_end = match.groups()
            end = short_end or spaced_end or dotted_end
            if end and "." not in end and "." in first:
                end = first.rsplit(".", 1)[0] + "." + end
            for ref in filter(None, (first, end)):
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
        rel = path.relative_to(root)
        if (path.is_file() and path.suffix in SCAN_SUFFIXES and not SKIP_PARTS.intersection(rel.parts)
                and not rel.as_posix().startswith(SKIP_PREFIXES)):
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


def main(root: Path = ROOT) -> int:
    problems, checked = check_tree(root)
    if problems:
        print(f"{len(problems)} unresolved section reference(s):")
        print("\n".join(problems))
        return 1
    if checked == 0:
        print("no section references found: the file listing is empty or wrong")
        return 1
    print(f"{checked} section references resolve through docs/architecture.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())

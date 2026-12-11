#!/usr/bin/env python3
"""Keep the docs' links and named paths true: a link that resolves nowhere or a path that no longer exists misleads the next reader.

Checked over docs/**/*.md, CLAUDE.md and info.md:
- every relative markdown link points at a file or directory (not into the ignored references/ or reports/), and its `#anchor` at a heading (GitHub's slug rule);
- every path in a link or backticks that starts with src/, native/, tools/, scripts/, tests/, data/ or assets/ exists. Skipped:
  assets/generated/, references/, reports/, .tools/, globs, and placeholders (<id>, T<nn>, $VAR, {a,b}).
docs/history/ and docs/milestones/ are historical records, so they get the link check but not the path check.

Python 3.11, stdlib only. Exit 1, one `file:line: message` per problem.
"""
from __future__ import annotations

import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PATH_ROOTS = ("src/", "native/", "tools/", "scripts/", "tests/", "data/", "assets/")
SKIP_PATHS = ("assets/generated/", "references/", "reports/", ".tools/")
PATH_EXEMPT = ("docs/history/", "docs/milestones/")
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
TICKED = re.compile(r"`([^`\n]+)`")
BARE_PATH = re.compile(r"^[\w./-]+$")


def _slug_function():
    spec = importlib.util.spec_from_file_location("gen_decisions", Path(__file__).with_name("gen_decisions.py"))
    module = importlib.util.module_from_spec(spec)
    sys.modules.setdefault("gen_decisions", module)
    spec.loader.exec_module(module)
    return module.slug


def doc_files(root: Path) -> list[Path]:
    files = sorted((root / "docs").rglob("*.md")) if (root / "docs").is_dir() else []
    return files + [p for p in (root / "CLAUDE.md", root / "info.md") if p.is_file()]


def headings(path: Path, slug, cache: dict[Path, set[str]]) -> set[str]:
    """The anchors of a page; a repeated heading gets GitHub's -1, -2 suffixes."""
    if path not in cache:
        found: set[str] = set()
        counts: dict[str, int] = {}
        fenced = False
        for line in path.read_text(encoding="utf8").splitlines():
            if line.lstrip().startswith("```"):
                fenced = not fenced
            m = None if fenced else re.match(r"#{1,6}\s+(.*?)\s*#*\s*$", line)
            if m:
                s = slug(re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", m.group(1)))
                n = counts.get(s, 0)
                counts[s] = n + 1
                found.add(s if n == 0 else f"{s}-{n}")
        cache[path] = found
    return cache[path]


def checkable_path(text: str) -> bool:
    if not text.startswith(PATH_ROOTS) or text.startswith(SKIP_PATHS) or not BARE_PATH.match(text):
        return False
    return not re.search(r"<|>|\*|\$|\{|\.\.\.|\bnn\b|T<", text) and not text.endswith(("/..", "."))


def check(root: Path = ROOT) -> list[str]:
    slug = _slug_function()
    cache: dict[Path, set[str]] = {}
    problems: list[str] = []
    for page in doc_files(root):
        rel = page.relative_to(root).as_posix()
        exempt = rel.startswith(PATH_EXEMPT)
        fenced = False
        for number, line in enumerate(page.read_text(encoding="utf8").splitlines(), 1):
            if line.lstrip().startswith("```"):
                fenced = not fenced
            if fenced:
                continue
            for target in LINK.findall(line):
                if re.match(r"[a-z][a-z0-9+.-]*:", target) or target.startswith("//"):
                    continue
                name, _, anchor = target.partition("#")
                dest = page if not name else (page.parent / name).resolve()
                if name and dest.is_relative_to(root) and dest.relative_to(root).as_posix().startswith(SKIP_PATHS):
                    continue
                if name and not dest.exists():
                    problems.append(f"{rel}:{number}: broken link {target}")
                elif anchor and dest.suffix == ".md" and dest.is_file() and anchor not in headings(dest, slug, cache):
                    problems.append(f"{rel}:{number}: no heading for anchor {target}")
            if exempt:
                continue
            candidates = [m.strip() for m in TICKED.findall(line)]
            candidates += [m.partition("#")[0] for m in LINK.findall(line) if not m.startswith(("http", "#", ".", "/"))]
            for text in candidates:
                text = text.partition("#")[0].partition(":")[0] if re.search(r":\d", text) else text.partition("#")[0]
                if checkable_path(text) and not (root / text).exists():
                    problems.append(f"{rel}:{number}: path does not exist: {text}")
    return sorted(set(problems), key=lambda s: (s.split(":")[0], int(s.split(":")[1]), s))


def main() -> int:
    problems = check()
    for p in problems:
        print(p)
    print(f"check_links: {len(problems)} problem(s)", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

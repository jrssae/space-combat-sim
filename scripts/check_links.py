#!/usr/bin/env python3
"""Keep the docs' links and named paths true: a link that resolves nowhere or a path that no longer exists misleads the next reader.

Checked over docs/**/*.md, CLAUDE.md, info.md and .claude/skills/**/SKILL.md:
- every relative markdown link points at a file or directory (not into the ignored references/ or reports/), and its `#anchor` at a heading (GitHub's slug rule);
- every path that starts with src/, native/, tools/, scripts/, tests/, data/, assets/ or docs/ exists, wherever it is named: in a link,
  in backticks (also inside a command such as `python3 scripts/x.py --quick` or a pointer such as `src/a.gd::method`) and in fenced
  code blocks; `res://<path>` is checked as `<path>`. Skipped: assets/generated/, references/, reports/, .tools/, globs,
  placeholders (<id>, T<nn>, $VAR, {a,b}) and a path the text retires: followed by "(removed)", "(gone)", "(deleted)", "was
  removed", "is gone" or "replaced by", or right after "removed" or "deleted" (also a list: "removed `a`, `b` and `c`"); in
  "X replaced by Y" only X. A negation ("never removed") retires nothing. In the task and plan files of a milestone not yet
  accepted, a path right after the word "new" names a file still to be made and is skipped too. A Python path under assets/ or
  tests/ may be short for one under tools/procgen/, as the generator pages write them; `a|b.ext` checks its first alternative.
docs/history/, the milestones' notes/ folders (work logs that name the old paths they moved) and the files of accepted
milestones (the Status column of docs/roadmap.md) are historical records, so they get the link check but not the path check.

Python 3.11, stdlib only. Exit 1, one `file:line: message` per problem.
"""
from __future__ import annotations

import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PATH_ROOTS = ("src/", "native/", "tools/", "scripts/", "tests/", "data/", "assets/", "docs/")
SKIP_PATHS = ("assets/generated/", "references/", "reports/", ".tools/")
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
TICKED = re.compile(r"`([^`\n]+)`")
# A rooted path inside a longer span, also behind res://; not one that follows another scheme or path (user://x, a/src/b).
ROOTED = re.compile(r"(?<![\w./:-])(?:res://)?((?:" + "|".join(re.escape(r) for r in PATH_ROOTS) + r")[^\s`'\"(),;\[\]]*)")
MILESTONE_ROW = re.compile(r"\|\s*\**M(\d+(?:\.\d+)?)\b[^|]*\|\s*([^|]*)\|")
MILESTONE_DOC = re.compile(r"docs/milestones/m(\d+(?:\.\d+)?)[-/]")
# A retirement tied to the path it follows: "`x` (removed)", "`x` and `y` were removed", "`x` replaced by `y`".
_ITEM = r"[`'\"]?[^\s`'\",;()]+[`'\"]?"
RETIRED_AFTER = re.compile(r"^[`'\"]?(?:\s*(?:,|\band\b)\s*" + _ITEM + r")*(?:\s+[\w-]+){0,3}?\s*"
                           r"(?:\(\s*(?:removed|gone|deleted|replaced by)\b"
                           r"|(?:was|were|is|are|has been|have been|got)\s+(?:removed|gone|deleted|replaced by)\b"
                           r"|replaced by\b)", re.IGNORECASE)
# A retirement tied to the path (or list of paths) right after it: "removed `x`", "deleted: `a`, `b` and `c`".
RETIRED_BEFORE = re.compile(r"(?<![\w/.-])(?:removed|deleted)\s*:?\s*(?:" + _ITEM + r"\s*(?:,|\band\b)\s*)*[`'\"]?\s*$",
                            re.IGNORECASE)
NEGATION = re.compile(r"\b(?:not|never)\b|n't\b", re.IGNORECASE)
SHORT_FOR = {"assets/": "tools/procgen/", "tests/": "tools/procgen/"}


def _slug_function():
    spec = importlib.util.spec_from_file_location("gen_decisions", Path(__file__).with_name("gen_decisions.py"))
    module = importlib.util.module_from_spec(spec)
    sys.modules.setdefault("gen_decisions", module)
    spec.loader.exec_module(module)
    return module.slug


def doc_files(root: Path) -> list[Path]:
    files = sorted((root / "docs").rglob("*.md")) if (root / "docs").is_dir() else []
    files += [p for p in (root / "CLAUDE.md", root / "info.md") if p.is_file()]
    return files + sorted((root / ".claude" / "skills").rglob("SKILL.md"))


def accepted_milestones(root: Path) -> set[str]:
    """Milestone numbers ("4", "9.5") whose roadmap row says accepted: their files are history."""
    roadmap = root / "docs" / "roadmap.md"
    found: set[str] = set()
    if roadmap.is_file():
        for line in roadmap.read_text(encoding="utf8").splitlines():
            m = MILESTONE_ROW.match(line)
            if m and m.group(2).strip().strip("*").startswith("accepted"):
                found.add(m.group(1))
    return found


def path_exempt(rel: str, accepted: set[str]) -> bool:
    if rel.startswith("docs/history/") or re.match(r"docs/milestones/[^/]+/notes/", rel):
        return True
    m = MILESTONE_DOC.match(rel)
    return bool(m) and m.group(1) in accepted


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


def retired(before: str, after: str) -> bool:
    """Whether the words around one named path say that path itself is gone, so it is history rather than a pointer."""
    m = RETIRED_AFTER.match(after)
    if m and not NEGATION.search(m.group(0)):
        return True
    m = RETIRED_BEFORE.search(before)
    return bool(m) and not re.search(r"(?:\b(?:not|never)|n't)\s*$", before[:m.start()], re.IGNORECASE)


def clean_path(token: str) -> str:
    """The path part of a rooted token, without a :line or ::member suffix or end punctuation."""
    token = token.partition("#")[0].partition(":")[0]
    if "|" in token:
        first, *_, last = token.split("|")
        token = first if "." in first.rsplit("/", 1)[-1] or "." not in last else first + "." + last.rsplit(".", 1)[-1]
    return token.rstrip(".")


def named_paths(line: str, fenced: bool, new_skips: bool) -> list[str]:
    """The rooted paths a line names that are still pointers: not retired by the words around them."""
    found = []  # (path, text before it, text after it)
    if fenced:
        found = [(clean_path(m.group(1)), line[:m.start()], line[m.end():]) for m in ROOTED.finditer(line)]
    else:
        for span in TICKED.finditer(line):
            before, after = line[:span.start()], line[span.end():]
            if new_skips and re.search(r"\bnew\s*$", before):
                continue
            found += [(clean_path(t), before, after) for t in ROOTED.findall(span.group(1))]
        found += [(m.group(1).partition("#")[0], line[:m.start()], line[m.end():]) for m in LINK.finditer(line)
                  if not m.group(1).startswith(("http", "#", ".", "/"))]
    return [p for p, before, after in found if p and not retired(before, after)]


def exists(root: Path, text: str) -> bool:
    if (root / text).exists():
        return True
    return text.endswith(".py") and any(text.startswith(short) and (root / base / text).exists()
                                        for short, base in SHORT_FOR.items())


def checkable_path(text: str) -> bool:
    if not text.startswith(PATH_ROOTS) or text.startswith(SKIP_PATHS):
        return False
    return not re.search(r"<|>|\*|\$|\{|\}|\.\.\.|\bnn\b|T<", text) and not text.endswith("/..")


def check(root: Path = ROOT) -> list[str]:
    slug = _slug_function()
    accepted = accepted_milestones(root)
    cache: dict[Path, set[str]] = {}
    problems: list[str] = []
    for page in doc_files(root):
        rel = page.relative_to(root).as_posix()
        exempt = path_exempt(rel, accepted)
        new_skips = bool(MILESTONE_DOC.match(rel))
        fenced = False
        for number, line in enumerate(page.read_text(encoding="utf8").splitlines(), 1):
            if line.lstrip().startswith("```"):
                fenced = not fenced
                continue
            if not fenced:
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
            for text in named_paths(line, fenced, new_skips):
                if checkable_path(text) and not exists(root, text):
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

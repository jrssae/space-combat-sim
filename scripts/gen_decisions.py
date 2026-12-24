#!/usr/bin/env python3
"""Generate docs/architecture/decisions.md (every D decision, one line each) and docs/architecture/decisions/q-<milestone>.md
(every Q answer of that milestone, one line each) from the tables, bullets and headings where they are defined. A milestone's
Q answers come from its own decisions file (`docs/milestones/m<N>/decisions.md`) when it has one, else from its milestone file.

`python3 scripts/gen_decisions.py` writes the pages; `--check` exits 1 when a page is stale (tools.procgen.tests.test_decisions_page).
Python 3.11, stdlib only; pathlib throughout.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
OUT_HUB = DOCS / "architecture" / "decisions.md"
OUT_DIR = DOCS / "architecture" / "decisions"

D_ROW = re.compile(r"^\| (D\d+[a-z]?(?:\.\d+)?) \| (.*)$")
D_BULLET = re.compile(r"^- \*\*(D\d+(?:\.\d+)?) (.*)$")
D_HEAD = re.compile(r"^#{2,4} (D\d+(?:\.\d+)?) (.*)$")
Q_ROW = re.compile(r"^\| (Q\d+[a-z]?) \| (.*)$")
Q_HEAD = re.compile(r"^\| Q \| (.*)$")
MILESTONE_FILE = re.compile(r"^m(\d+(?:\.\d+)?)-")
HEADING = re.compile(r"^(#{1,6}) (.*)$")
# A milestone with more answers than this gets further pages (`q-m10-2.md`), so each stays under the size limit of a document.
PAGE_QUESTIONS = 200


def milestone_of_d(did: str) -> str:
    """The milestone that introduced a decision, from its number range."""
    if did.startswith("D9."):
        return "M9"
    if did.startswith("D12."):
        return "M10"
    n = int(re.match(r"D(\d+)", did).group(1))
    for top, name in ((19, "M1"), (29, "M2"), (44, "M3"), (49, "M4"), (63, "M5"), (71, "M6"), (78, "M7"), (90, "M8")):
        if n <= top:
            return name
    return "?"


def slug(heading: str) -> str:
    """GitHub's anchor for a heading."""
    s = re.sub(r"[^\w\s-]", "", heading.strip().lower().replace("`", ""))
    return re.sub(r"\s", "-", s)


def plain(text: str) -> str:
    return re.sub(r"\s+", " ", text.replace("**", "").replace("\\|", "/")).strip(" |")


# The note up to the Q it points at (never cut mid-word), or the bare word when it names none.
SUPERSEDE = re.compile(r"(?:superseded|withdrawn|replaced(?= by))\b(?:[^.;:)|]{0,40}?\bQ\d+[\w.-]*)?", re.I)


def cut(text: str, limit: int) -> str:
    """Shorten at a sentence end past a third of the limit, else at a word; a supersede note always survives."""
    text = plain(text)
    if len(text) <= limit:
        return text
    short = cut_plain(text, limit)
    note = SUPERSEDE.search(text)
    if note and note.group(0).strip() not in short:
        short = f"{short.removesuffix(' ...')} ({note.group(0).strip()})"
    return short


def cut_plain(text: str, limit: int) -> str:
    head = text[:limit]
    ends = [m.end() for m in re.finditer(r"[.;:)] ", head) if m.end() > limit // 3
            and head[: m.end()].count("(") <= head[: m.end()].count(")")]
    if ends:
        return head[: ends[-1]].rstrip(" ;:")
    head = head.rsplit(" ", 1)[0]
    if head.count("(") > head.count(")"):
        head = head[: head.rindex("(")]
    return head.rstrip(" ,;:(") + " ..."


def first_prose(lines: list[str], start: int) -> str:
    for line in lines[start:start + 6]:
        s = line.strip()
        if s and not s.startswith(("#", "|", "```")):
            return s.lstrip("- ")
    return ""


def doc_files() -> list[Path]:
    """Architecture pages first, so a decision restated in a milestone file links to the page that carries it."""
    arch = sorted((DOCS / "architecture").rglob("*.md"))
    rest = sorted(p for p in DOCS.rglob("*.md") if p not in arch and not {"research", "history"} & set(p.parts)
                  and "handoff" not in p.name)
    return [p for p in arch if p != OUT_HUB and OUT_DIR not in p.parents] + rest


def collect_decisions() -> dict[str, tuple[str, str]]:
    found: dict[str, tuple[str, str]] = {}
    for path in doc_files():
        lines = path.read_text(encoding="utf8").splitlines()
        rel = path.relative_to(DOCS).as_posix()
        heading = ""
        for i, line in enumerate(lines):
            hm = HEADING.match(line)
            if hm:
                heading = hm.group(2)
            if m := D_ROW.match(line):
                did, text = m.group(1), m.group(2).split(" | ")[0]
                link = f"{rel}#{slug(heading)}"
            elif m := D_BULLET.match(line):
                did, text, link = m.group(1), m.group(2), f"{rel}#{slug(heading)}"
            elif m := D_HEAD.match(line):
                did, text = m.group(1), f"{m.group(2)}. {first_prose(lines, i + 1)}"
                link = f"{rel}#{slug(m.group(0).lstrip('# '))}"
            else:
                continue
            found.setdefault(did, (cut(text, 150), link))
    return found


def d_key(did: str) -> tuple:
    m = re.match(r"D(\d+)([a-z]?)(?:\.(\d+))?", did)
    return (m.group(3) is not None, int(m.group(1)) if m.group(3) is None else int(m.group(1)) * 100 + int(m.group(3)), m.group(2))


def render_decisions(found: dict[str, tuple[str, str]], qfiles: list[tuple[str, str, int]]) -> str:
    out = [
        "# Architecture: decisions index", "",
        "Every D decision in one line: id, milestone, summary, where it is defined. Generated by `scripts/gen_decisions.py` "
        "(checked by `tools.procgen.tests.test_decisions_page`); never edit by hand. `grep D62 docs/architecture/decisions.md` "
        "answers what a code comment's `D62` is.", "",
        "Q ids are per milestone (Q8 of M9.5 is not Q8 of M5); each milestone's answers are one line each in these pages:", "",
    ]
    out += [f"- [{name}]({fname}): {n} questions, from `docs/milestones/{src}`" for name, fname, n, src in
            [(a, "decisions/" + b, c, d) for a, b, c, d in qfiles]]
    out += ["", "## Decisions", ""]
    for did in sorted(found, key=d_key):
        text, link = found[did]
        out.append(f"- **{did}** ({milestone_of_d(did)}) {text} [{link.split('#')[0]}](../{link})")
    return "\n".join(out) + "\n"


def question_columns(header: list[str]) -> tuple[int, int]:
    """Columns of the question and of its final answer, by header name; a proposed answer is never the one."""
    low = [h.lower() for h in header]
    q = next((i for i, h in enumerate(low) if h.startswith(("question", "subject"))), 1)
    a = next((i for i, h in enumerate(low) if h.startswith(("answer", "decision"))), len(header) - 1)
    return q, a


def questions_source(milestone_file: Path) -> Path:
    """Where a milestone's Q table lives: its decisions file when it has one, else the milestone file itself."""
    own = milestone_file.parent / MILESTONE_FILE.match(milestone_file.name).group(0).rstrip("-") / "decisions.md"
    return own if own.is_file() else milestone_file


def collect_questions() -> list[tuple[str, str, list[str], str]]:
    result = []
    for milestone_file in sorted((DOCS / "milestones").glob("m*.md"), key=lambda p: float(MILESTONE_FILE.match(p.name).group(1))
                                 if MILESTONE_FILE.match(p.name) else 99):
        mm = MILESTONE_FILE.match(milestone_file.name)
        if not mm:
            continue
        path = questions_source(milestone_file)
        src = path.relative_to(DOCS / "milestones").as_posix()
        lines = []
        cols = (1, -1)
        for line in path.read_text(encoding="utf8").splitlines():
            if m := Q_HEAD.match(line):
                cols = question_columns([plain(c) for c in ("Q | " + m.group(1)).split(" | ")])
            elif m := Q_ROW.match(line):
                cells = [plain(c) for c in (m.group(1) + " | " + m.group(2)).split(" | ")]
                if len(cells) >= 3:
                    q, a = (cells[i] if -len(cells) <= i < len(cells) else cells[-1] for i in cols)
                    lines.append(f"- **{cells[0]}** {cut(q, 70)}: {cut(a, 120)}")
        if lines:
            result.append((f"M{mm.group(1)}", src, lines, src))
    return result


def render_questions(milestone: str, src: str, lines: list[str]) -> str:
    head = [f"# Decisions index: {milestone} questions", "",
            f"Generated by `scripts/gen_decisions.py` from the Q tables in [{src}](../../milestones/{src}); never edit by hand. "
            f"Q ids belong to {milestone}; the answer text there is the authority.", ""]
    return "\n".join(head + lines) + "\n"


def split_pages(lines: list[str]) -> list[list[str]]:
    """The lines in pages of at most `PAGE_QUESTIONS`, in order."""
    return [lines[i:i + PAGE_QUESTIONS] for i in range(0, len(lines), PAGE_QUESTIONS)]


def build() -> dict[Path, str]:
    questions = collect_questions()
    qfiles = []
    pages = {}
    for m, src, lines, _ in questions:
        for number, part in enumerate(split_pages(lines), start=1):
            fname = f"q-{m.lower().replace('.', '-')}{'' if number == 1 else f'-{number}'}.md"
            name = m if number == 1 else f"{m}, page {number}"
            qfiles.append((name, fname, len(part), src))
            pages[OUT_DIR / fname] = render_questions(m, src, part)
    pages[OUT_HUB] = render_decisions(collect_decisions(), qfiles)
    return pages


def main() -> int:
    pages = build()
    if "--check" in sys.argv:
        stale = [str(p.relative_to(ROOT)) for p, text in pages.items() if not p.exists() or p.read_text(encoding="utf8") != text]
        stale += [str(p.relative_to(ROOT)) for p in OUT_DIR.glob("q-*.md") if p not in pages] if OUT_DIR.exists() else []
        if stale:
            print("stale (run python3 scripts/gen_decisions.py): " + ", ".join(stale))
            return 1
        return 0
    OUT_DIR.mkdir(exist_ok=True)
    for p in OUT_DIR.glob("q-*.md"):
        if p not in pages:
            p.unlink()
    for p, text in pages.items():
        p.write_text(text, encoding="utf8")
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""The docs link checker (scripts/check_links.py): good links pass; broken links, anchors and missing paths are named."""
from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("check_links", ROOT / "scripts" / "check_links.py")
check_links = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_links)


def _write(root: Path, rel: str, text: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf8")


class CheckLinksTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)
        _write(self.root, "src/real.gd", "")
        _write(self.root, "docs/other.md", "# Other\n\n## Some Heading!\n")

    def problems(self) -> list[str]:
        return check_links.check(self.root)

    def test_good_links_and_paths_pass(self) -> None:
        _write(self.root, "docs/a.md", "[x](other.md) [y](other.md#some-heading) `src/real.gd` `assets/generated/x` `src/<id>.gd`\n")
        self.assertEqual(self.problems(), [])

    def test_broken_link_is_named(self) -> None:
        _write(self.root, "docs/a.md", "ok\n[x](gone.md)\n")
        self.assertEqual(self.problems(), ["docs/a.md:2: broken link gone.md"])

    def test_bad_anchor_is_named(self) -> None:
        _write(self.root, "docs/a.md", "[x](other.md#nope)\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: no heading for anchor other.md#nope"])

    def test_missing_path_is_named(self) -> None:
        _write(self.root, "docs/a.md", "see `src/missing.gd:12`\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/missing.gd"])

    def test_history_skips_the_path_check_but_not_links(self) -> None:
        _write(self.root, "docs/history/h.md", "`src/missing.gd`\n[x](gone.md)\n")
        self.assertEqual(self.problems(), ["docs/history/h.md:2: broken link gone.md"])

    def test_docs_paths_and_skills_are_checked(self) -> None:
        _write(self.root, "docs/a.md", "`docs/other.md` `docs/research/moved.md`\n")
        _write(self.root, ".claude/skills/x/SKILL.md", "`src/real.gd`\n`docs/gone.md`\n")
        self.assertEqual(self.problems(), [
            ".claude/skills/x/SKILL.md:2: path does not exist: docs/gone.md",
            "docs/a.md:1: path does not exist: docs/research/moved.md"])

    def test_only_accepted_milestones_skip_the_path_check(self) -> None:
        _write(self.root, "docs/roadmap.md", "| Milestone | Status |\n|---|---|\n| **M1 First** | accepted |\n"
                                             "| M9.5 Upkeep | **in progress** |\n| M13.5 Fit | planned |\n")
        for rel in ("docs/milestones/m1-first.md", "docs/milestones/m9.5/notes/T01.md", "docs/milestones/m9.5/T02.md",
                    "docs/milestones/m13.5-fit.md"):
            _write(self.root, rel, "`src/missing.gd`\n")
        self.assertEqual(self.problems(), [
            "docs/milestones/m13.5-fit.md:1: path does not exist: src/missing.gd",
            "docs/milestones/m9.5/T02.md:1: path does not exist: src/missing.gd"])

    def test_fenced_blocks_are_checked_but_placeholders_and_removed_entries_are_not(self) -> None:
        _write(self.root, "docs/a.md", "```\nsrc/real.gd      fine\nsrc/gone.gd      stale\n"
                                       "scripts/<x>.sh 3 --out src/<id>.gd assets/generated/y res://tests/z.gd\n"
                                       "removed  src/old.gd, the old one\n         src/older.gd\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:3: path does not exist: src/gone.gd"])

    def test_spans_with_arguments_or_suffixes_check_their_path(self) -> None:
        _write(self.root, "docs/a.md", "`scripts/gone.sh --quick`\n`python3 scripts/gone6.py`\n`src/gone.gd::method`\n"
                                       "`src/real.gd::method` `python3 src/real.gd --x` a new `src/planned.gd`\n")
        self.assertEqual(self.problems(), [
            "docs/a.md:1: path does not exist: scripts/gone.sh",
            "docs/a.md:2: path does not exist: scripts/gone6.py",
            "docs/a.md:3: path does not exist: src/gone.gd"])

    def test_the_repository_docs_pass(self) -> None:
        self.assertEqual(check_links.check(), [])


if __name__ == "__main__":
    unittest.main()

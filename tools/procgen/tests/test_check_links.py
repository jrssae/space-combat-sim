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
                                       "scripts/<x>.sh 3 --out src/<id>.gd assets/generated/y user://tests/z.gd\n"
                                       "src/old.gd (removed) the old one\n         src/older.gd\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:3: path does not exist: src/gone.gd",
                                           "docs/a.md:6: path does not exist: src/older.gd"])

    def test_a_retirement_word_elsewhere_on_the_line_exempts_nothing(self) -> None:
        _write(self.root, "docs/a.md", "Debris is removed after 30 s; the sweep lives in `src/missing.gd`.\n"
                                       "```\nnative/src/gone.rs   emitters added and removed per ship\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/missing.gd",
                                           "docs/a.md:3: path does not exist: native/src/gone.rs"])

    def test_only_a_parenthetical_right_after_a_path_retires_it(self) -> None:
        _write(self.root, "docs/a.md", "`src/a.gd` (removed) beside `src/b.gd`\n"
                                       "`src/c.gd`  ( Removed in M4) and [d](res://src/d.gd) (gone)\n"
                                       "`src/e.gd` (deleted, see below) `src/f.gd` (replaced by `src/g.gd`)\n"
                                       "```\nsrc/k.gd (removed) the old one\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/b.gd",
                                           "docs/a.md:3: path does not exist: src/g.gd"])

    def test_loose_retirement_prose_retires_nothing(self) -> None:
        lines = ["`src/a.gd` and its test were removed", "it removed `src/b.gd`, `src/c.gd` and `src/d.gd`",
                 "`src/e.gd` replaced by `src/real.gd`", "`src/f.gd` was replaced by `src/real.gd`", "`src/g.gd` is gone",
                 "`src/h.gd` (kept, later removed)", "`src/i.gd` was never removed", "removed: `src/j.gd`",
                 "`src/k.gd`, `src/l.gd` (removed)"]
        _write(self.root, "docs/a.md", "\n".join(lines) + "\n")
        expected = [(1, "a"), (2, "b"), (2, "c"), (2, "d"), (3, "e"), (4, "f"), (5, "g"), (6, "h"), (7, "i"), (8, "j"), (9, "k")]
        self.assertEqual(self.problems(), [f"docs/a.md:{n}: path does not exist: src/{c}.gd" for n, c in expected])

    def test_res_and_dot_paths_in_links_and_spans_are_checked(self) -> None:
        _write(self.root, "docs/a.md", "[x](res://src/missing.gd) [y](res://src/real.gd) `./scripts/gone.sh --x`\n"
                                       "`../scripts/up.sh` `a/./scripts/mid.sh`\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: scripts/gone.sh",
                                           "docs/a.md:1: path does not exist: src/missing.gd"])

    def test_res_paths_are_checked_as_repository_paths(self) -> None:
        _write(self.root, "docs/a.md", "`res://src/real.gd` `res://src/gone.gd` `-gtest=res://tests/gone.gd`\n"
                                       "```\n\"script\": \"res://data/missing.gd\", \"save\": \"user://src/x.gd\"\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/gone.gd",
                                           "docs/a.md:1: path does not exist: tests/gone.gd",
                                           "docs/a.md:3: path does not exist: data/missing.gd"])

    def test_new_skips_a_path_only_in_open_milestone_plans(self) -> None:
        _write(self.root, "docs/roadmap.md", "| M1 First | accepted |\n| M9.5 Upkeep | in progress |\n")
        for rel in ("docs/a.md", "docs/milestones/m9.5-upkeep.md", "docs/milestones/m9.5/T02.md",
                    "docs/milestones/templates/t.md"):
            _write(self.root, rel, "a new `src/planned.gd`\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/planned.gd",
                                           "docs/milestones/templates/t.md:1: path does not exist: src/planned.gd"])

    def test_new_skips_every_path_in_its_list(self) -> None:
        _write(self.root, "docs/roadmap.md", "| M9.5 Upkeep | in progress |\n")
        _write(self.root, "docs/milestones/m9.5/T02.md", "new `src/a.gd` and `src/b.gd`\nnew `src/c.gd`, `src/d.gd`, and `src/e.gd`\n"
                                                         "new `src/f.gd` beside `src/g.gd`\n")
        self.assertEqual(self.problems(), ["docs/milestones/m9.5/T02.md:3: path does not exist: src/g.gd"])

    def test_only_python_paths_are_short_for_the_generator_tree(self) -> None:
        _write(self.root, "tools/procgen/tests/test_x.py", "")
        _write(self.root, "tools/procgen/assets/x.gd", "")
        _write(self.root, "docs/a.md", "`tests/test_x.py` `assets/x.gd`\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: assets/x.gd"])

    def test_spans_with_arguments_or_suffixes_check_their_path(self) -> None:
        _write(self.root, "docs/a.md", "`scripts/gone.sh --quick`\n`python3 scripts/gone6.py`\n`src/gone.gd::method`\n"
                                       "`src/real.gd::method` `python3 src/real.gd --x`\n")
        self.assertEqual(self.problems(), [
            "docs/a.md:1: path does not exist: scripts/gone.sh",
            "docs/a.md:2: path does not exist: scripts/gone6.py",
            "docs/a.md:3: path does not exist: src/gone.gd"])

    def test_the_repository_docs_pass(self) -> None:
        self.assertEqual(check_links.check(), [])


if __name__ == "__main__":
    unittest.main()

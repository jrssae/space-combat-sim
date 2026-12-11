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
                                       "removed  src/old.gd, the old one\n         src/older.gd\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:3: path does not exist: src/gone.gd",
                                           "docs/a.md:6: path does not exist: src/older.gd"])

    def test_a_retirement_word_elsewhere_on_the_line_exempts_nothing(self) -> None:
        _write(self.root, "docs/a.md", "Debris is removed after 30 s; the sweep lives in `src/missing.gd`.\n"
                                       "```\nnative/src/gone.rs   emitters added and removed per ship\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/missing.gd",
                                           "docs/a.md:3: path does not exist: native/src/gone.rs"])

    def test_a_retirement_tied_to_its_path_exempts_only_that_path(self) -> None:
        _write(self.root, "docs/a.md", "`src/a.gd` (removed) beside `src/b.gd`\n"
                                       "`src/c.gd` and its test were removed\n"
                                       "it removed `src/d.gd`, `src/e.gd` and `src/f.gd`\n"
                                       "`src/g.gd` replaced by `src/h.gd`\n"
                                       "`src/i.gd` was replaced by `src/real.gd`; `src/j.gd` is gone\n"
                                       "```\nsrc/k.gd (removed) the old one\n```\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/b.gd",
                                           "docs/a.md:4: path does not exist: src/h.gd"])

    def test_a_negated_retirement_exempts_nothing(self) -> None:
        _write(self.root, "docs/a.md", "`src/a.gd` was never removed\nnever removed `src/b.gd`\n`src/c.gd` (not removed)\n"
                                       "`src/d.gd` is not replaced by anything\n")
        self.assertEqual(self.problems(), [f"docs/a.md:{n}: path does not exist: src/{c}.gd" for n, c in
                                           ((1, "a"), (2, "b"), (3, "c"), (4, "d"))])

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

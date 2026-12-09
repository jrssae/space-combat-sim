"""The size ratchet and the mission reading budget (scripts/size_ratchet.py)."""
from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("size_ratchet", ROOT / "scripts" / "size_ratchet.py")
sr = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(sr)


def _write(root: Path, rel: str, text: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def _lines(count: int) -> str:
    return "x\n" * count


class RepoTest(unittest.TestCase):
    def test_the_repo_passes(self) -> None:
        self.assertEqual(sr.check_ratchet(ROOT), [])
        self.assertEqual(sr.check_reading_budget(ROOT), [])

    def test_the_readme_sizes_match_the_files(self) -> None:
        self.assertEqual(sr.readme_size_problems(ROOT), [])


class RatchetTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)

    def test_a_grown_listed_file_fails(self) -> None:
        _write(self.root, "src/a.gd", _lines(700))
        _write(self.root, sr.RATCHET_FILE, "src/a.gd 650 lines\n")
        problems = sr.check_ratchet(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("src/a.gd", problems[0])
        self.assertIn("700", problems[0])

    def test_a_listed_file_at_its_row_passes(self) -> None:
        _write(self.root, "src/a.gd", _lines(650))
        _write(self.root, sr.RATCHET_FILE, "src/a.gd 650 lines # reason\n")
        self.assertEqual(sr.check_ratchet(self.root), [])

    def test_a_new_file_over_a_hard_limit_fails(self) -> None:
        _write(self.root, "native/src/a.rs", _lines(1001))
        _write(self.root, "scripts/a.py", _lines(801))
        _write(self.root, "docs/a.md", "x" * 40_100)
        self.assertEqual(len(sr.check_ratchet(self.root)), 3)

    def test_files_within_limits_pass(self) -> None:
        _write(self.root, "src/a.gd", _lines(600))
        _write(self.root, "tools/a.py", _lines(800))
        self.assertEqual(sr.check_ratchet(self.root), [])

    def test_a_stale_row_fails(self) -> None:
        _write(self.root, "src/small.gd", _lines(10))
        _write(self.root, sr.RATCHET_FILE, "src/small.gd 650 lines\nsrc/gone.gd 700 lines\n")
        problems = sr.check_ratchet(self.root)
        self.assertEqual(len(problems), 2)
        self.assertTrue(all("stale" in p and "remove its row" in p for p in problems))

    def test_exempt_paths_pass(self) -> None:
        big = "x" * 100_000
        for rel in ("docs/architecture/decisions.md", "docs/catalogue/ships.md", "docs/history/old.md", "info.md",
                    "addons/gut/big.gd"):
            _write(self.root, rel, big)
        _write(self.root, "docs/milestones/m5-old.md", "# M5\n\n**Status:** **Accepted 2026-11-17**.\n" + big)
        _write(self.root, "docs/milestones/m5/T01.md", big)
        self.assertEqual(sr.check_ratchet(self.root), [])

    def test_a_milestone_that_is_not_accepted_is_measured_with_its_task_folder(self) -> None:
        big = "x" * 70_000
        _write(self.root, "docs/milestones/m9.5-plan.md", "**Status:** **in progress**\n" + big)
        _write(self.root, "docs/milestones/m9.5/T01.md", big)
        _write(self.root, "docs/milestones/m10-big.md", "**Status:** **paused**\n" + big)
        _write(self.root, "docs/milestones/m10/T01.md", big)
        _write(self.root, "docs/milestones/m11-big.md", big)  # no Status line: not accepted
        _write(self.root, "docs/milestones/m4-old.md", "**Status:** accepted and merged\n" + big)
        _write(self.root, "docs/milestones/m4/T01.md", big)
        flagged = {p.split(":")[0] for p in sr.check_ratchet(self.root)}
        self.assertEqual(flagged, {"docs/milestones/m9.5-plan.md", "docs/milestones/m9.5/T01.md", "docs/milestones/m10-big.md",
                                   "docs/milestones/m10/T01.md", "docs/milestones/m11-big.md"})

    def test_gdscript_is_measured_everywhere_but_the_vendored_addons(self) -> None:
        for rel in ("scripts/a.gd", "data/missions/b.gd", "tools/balance/c.gd", "addons/scs_export/d.gd"):
            _write(self.root, rel, _lines(601))
        _write(self.root, "addons/lens_effects/e.gd", _lines(601))
        flagged = {p.split(":")[0] for p in sr.check_ratchet(self.root)}
        self.assertEqual(flagged, {"scripts/a.gd", "data/missions/b.gd", "tools/balance/c.gd", "addons/scs_export/d.gd"})

    def test_claude_md_has_a_six_thousand_token_limit(self) -> None:
        _write(self.root, "CLAUDE.md", "x" * 24_100)
        self.assertEqual(len(sr.check_ratchet(self.root)), 1)
        _write(self.root, "CLAUDE.md", "x" * 23_900)
        self.assertEqual(sr.check_ratchet(self.root), [])

    def test_a_row_in_the_wrong_unit_fails(self) -> None:
        _write(self.root, "src/a.gd", _lines(700))
        _write(self.root, "docs/a.md", "x" * 48_000)
        _write(self.root, sr.RATCHET_FILE, "src/a.gd 700 tokens\ndocs/a.md 12000 lines\n")
        problems = sr.check_ratchet(self.root)
        self.assertEqual(len([p for p in problems if "unit" in p]), 2)

    def test_a_duplicate_row_fails(self) -> None:
        _write(self.root, "src/a.gd", _lines(700))
        _write(self.root, sr.RATCHET_FILE, "src/a.gd 700 lines\nsrc/a.gd 700 lines\n")
        problems = sr.check_ratchet(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("duplicate", problems[0])

    def test_a_row_above_the_file_must_be_lowered(self) -> None:
        _write(self.root, "src/a.gd", _lines(650))
        _write(self.root, sr.RATCHET_FILE, "src/a.gd 700 lines\n")
        problems = sr.check_ratchet(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("lower the row to 650", problems[0])
        self.assertIn("ratchet rule", problems[0])

    def test_a_garbled_row_fails(self) -> None:
        _write(self.root, sr.RATCHET_FILE, "src/a.gd lots lines\n")
        self.assertEqual(len(sr.check_ratchet(self.root)), 1)


class ReadingBudgetTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)

    def _readme(self, *items: str, marker: str = "-") -> None:
        body = "\n".join(f"{marker} `{i}` (note)" for i in items)
        _write(self.root, "docs/README.md", f"# Map\n\n## Other\n\n- `ignored.md`\n\n## Write a mission\n\nIntro.\n\n{body}\n\n## Next\n\n- `later.md`\n")

    def test_a_list_over_30k_fails(self) -> None:
        _write(self.root, "a.md", "x" * 124_000)
        self._readme("a.md")
        self.assertEqual(len(sr.check_reading_budget(self.root)), 1)

    def test_a_list_under_30k_passes_and_a_planned_missing_path_counts_zero(self) -> None:
        _write(self.root, "a.md", "x" * 40_000)
        _write(self.root, "docs/README.md", "## Write a mission\n\n- `a.md` (4k)\n- `later/missing.md` (planned, ~3k)\n")
        self.assertEqual(sr.reading_tokens(self.root)[0], 10_000)
        self.assertEqual(sr.check_reading_budget(self.root), [])

    def test_a_missing_path_not_marked_planned_is_a_typo(self) -> None:
        _write(self.root, "a.md", "x" * 40)
        self._readme("a.md", "docs/typo.md")
        problems = sr.check_reading_budget(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("docs/typo.md", problems[0])

    def test_star_and_numbered_items_and_every_path_in_an_item_count(self) -> None:
        _write(self.root, "a.md", "x" * 40_000)
        _write(self.root, "b.md", "x" * 40_000)
        _write(self.root, "docs/README.md",
               "## Write a mission\n\n* `a.md` (10k)\n1. `b.md` (10k), `c/gone.md`\n")
        self.assertEqual(sr.reading_tokens(self.root)[0], 20_000)
        problems = sr.check_reading_budget(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("c/gone.md", problems[0])

    def test_planned_applies_only_to_the_path_it_follows(self) -> None:
        _write(self.root, "docs/README.md", "## Write a mission\n\n- `docs/typo.md`, `later.md` (planned)\n")
        problems = sr.check_reading_budget(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("docs/typo.md", problems[0])

    def test_an_indented_continuation_line_belongs_to_the_item_above(self) -> None:
        _write(self.root, "docs/README.md",
               "## Write a mission\n\n- `a.md` (planned, ~1k),\n  `b.md` (planned, ~1k), `c.md`\n\nStray `d.md`\n")
        problems = sr.check_reading_budget(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("c.md", problems[0])

    def test_a_directory_entry_sums_its_files(self) -> None:
        _write(self.root, "tpl/one.md", "x" * 60_000)
        _write(self.root, "tpl/sub/two.md", "x" * 60_000)
        self._readme("tpl/")
        self.assertEqual(sr.reading_tokens(self.root)[0], 30_000)
        _write(self.root, "tpl/sub/three.md", "x" * 8)
        self.assertEqual(len(sr.check_reading_budget(self.root)), 1)

    def test_a_directory_counts_files_of_every_suffix(self) -> None:
        _write(self.root, "tpl/a.gd", "x" * 40)
        _write(self.root, "tpl/data.json", "x" * 200_000)
        self.assertGreaterEqual(sr.path_tokens(self.root, "tpl/"), 50_000)

    def test_planned_is_the_first_word_of_the_parenthetical(self) -> None:
        _write(self.root, "docs/README.md", "## Write a mission\n\n- `a.md` (the planned list)\n- `b.md` (planned, ~6k)\n")
        self.assertEqual(sr.mission_reading_list(self.root), [("a.md", False), ("b.md", True)])

    def test_an_indented_block_after_a_blank_line_joins_the_item_and_an_unindented_line_ends_it(self) -> None:
        _write(self.root, "docs/README.md", "## Write a mission\n\n- `a.md`\n\n  `b.md` (planned)\n\nStray `c.md`\n  `d.md`\n")
        self.assertEqual(sr.mission_reading_list(self.root), [("a.md", False), ("b.md", True)])


class ReadmeSizeTest(unittest.TestCase):
    def test_a_listed_size_far_from_the_real_one_fails_and_a_near_one_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "docs/a.md", "x" * 20_000)  # 5k tokens
            _write(root, "docs/small.md", "x" * 400)  # 0.1k tokens
            _write(root, "docs/README.md", "- `docs/a.md` (5.8k)\n- `docs/small.md` (0.5k)\n- `docs/none.md` (9k)\n")
            self.assertEqual(sr.readme_size_problems(root), [])
            _write(root, "docs/README.md", "- `docs/a.md` (8k)\n- `docs/small.md` (2k)\n")
            self.assertEqual(len(sr.readme_size_problems(root)), 2)

    def test_about_and_tilde_sizes_are_checked_like_plain_ones(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "docs/a.md", "x" * 20_000)
            for note in ("(about 5k)", "(~5k)"):
                _write(root, "docs/README.md", f"- `docs/a.md` {note}\n")
                self.assertEqual(sr.readme_size_problems(root), [])
            _write(root, "docs/README.md", "- `docs/a.md` (about 9k)\n")
            self.assertEqual(len(sr.readme_size_problems(root)), 1)

    def test_a_directory_entry_is_checked_against_its_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "tpl/one.md", "x" * 20_000)
            _write(root, "docs/README.md", "- `tpl/` (5k)\n")
            self.assertEqual(sr.readme_size_problems(root), [])
            _write(root, "docs/README.md", "- `tpl/` (1k)\n")
            self.assertEqual(len(sr.readme_size_problems(root)), 1)

    def test_a_planned_path_that_exists_is_an_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "docs/a.md", "x" * 400)
            _write(root, "docs/README.md", "- `docs/a.md` (planned, ~3k)\n- `docs/gone.md` (planned, ~3k)\n")
            problems = sr.readme_size_problems(root)
            self.assertEqual(len(problems), 1)
            self.assertIn("drop 'planned'", problems[0])

    def test_a_row_for_a_vendored_path_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, "addons/gut/x.gd", "x" * 400)
            _write(root, "docs/README.md", "- `addons/gut/` (0.1k)\n- `addons/lens_effects/` (1k)\n")
            self.assertEqual(len(sr.readme_size_problems(root)), 2)


if __name__ == "__main__":
    unittest.main()

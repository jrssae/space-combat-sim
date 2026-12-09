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
        for rel in ("docs/architecture/decisions.md", "docs/catalogue/ships.md", "docs/history/old.md",
                    "docs/milestones/m5-old.md", "docs/milestones/m5/T01.md", "info.md"):
            _write(self.root, rel, big)
        self.assertEqual(sr.check_ratchet(self.root), [])

    def test_ratcheted_milestones_are_measured(self) -> None:
        _write(self.root, "docs/milestones/m9.5-plan.md", "x" * 70_000)
        _write(self.root, "docs/milestones/m10-factions-and-capital-ships.md", "x" * 50_000)
        self.assertEqual(len(sr.check_ratchet(self.root)), 2)


class ReadingBudgetTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)

    def _readme(self, *items: str) -> None:
        body = "\n".join(f"- `{i}` (note)" for i in items)
        _write(self.root, "docs/README.md", f"# Map\n\n## Other\n\n- `ignored.md`\n\n## Write a mission\n\nIntro.\n\n{body}\n\n## Next\n\n- `later.md`\n")

    def test_a_list_over_30k_fails(self) -> None:
        _write(self.root, "a.md", "x" * 124_000)
        self._readme("a.md")
        self.assertEqual(len(sr.check_reading_budget(self.root)), 1)

    def test_a_list_under_30k_passes_and_missing_counts_zero(self) -> None:
        _write(self.root, "a.md", "x" * 40_000)
        self._readme("a.md", "planned/missing.md")
        self.assertEqual(sr.reading_tokens(self.root)[0], 10_000)
        self.assertEqual(sr.check_reading_budget(self.root), [])

    def test_a_directory_entry_sums_its_files(self) -> None:
        _write(self.root, "tpl/one.md", "x" * 60_000)
        _write(self.root, "tpl/sub/two.md", "x" * 60_000)
        self._readme("tpl/")
        self.assertEqual(sr.reading_tokens(self.root)[0], 30_000)
        _write(self.root, "tpl/sub/three.md", "x" * 8)
        self.assertEqual(len(sr.check_reading_budget(self.root)), 1)


if __name__ == "__main__":
    unittest.main()

"""The `§` resolver (scripts/check_sections.py): the repo is clean and a made-up section is caught."""
from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("check_sections", ROOT / "scripts" / "check_sections.py")
check_sections = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_sections)

SIGN = "§"


class CheckSectionsTest(unittest.TestCase):
    def test_every_reference_in_the_repo_resolves(self) -> None:
        problems, checked = check_sections.check_tree(ROOT)
        self.assertEqual([], problems)
        self.assertGreater(checked, 500)

    def test_a_made_up_section_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "docs").mkdir()
            (root / "src").mkdir()
            (root / "docs" / "architecture.md").write_text("# Index\n\n### 5.2 From command\n\n### 15.14b As built\n", encoding="utf-8")
            (root / "src" / "a.gd").write_text(
                f"## ok ({SIGN}5.2, {SIGN}15.14b)\n## bad ({SIGN}99.9)\n## other doc: howto {SIGN}99.1\n", encoding="utf-8")
            problems, checked = check_sections.check_tree(root)
        self.assertEqual(["src/a.gd:2: " + SIGN + "99.9"], problems)
        self.assertEqual(4, checked)


if __name__ == "__main__":
    unittest.main()

"""Both ship recipes require the sheen check, and the check names only paths that exist: a ship once reached its look flat and matte
because no step asked how the show's hull shines."""

from __future__ import annotations

import unittest
from pathlib import Path

from tools.procgen.tests.test_howto_faction_fighter import recipe_paths

REPO = Path(__file__).resolve().parents[3]
CHECK = "docs/howto-sheen-check.md"


def text(path: str) -> str:
    return " ".join((REPO / path).read_text(encoding="utf-8").split())


class HowtoSheenCheckTest(unittest.TestCase):
    def test_both_recipes_require_the_check(self) -> None:
        for recipe in ("docs/howto-faction-fighter.md", "docs/howto-capital-ship.md"):
            with self.subTest(recipe):
                self.assertIn(f"sheen check (required): `{CHECK}`", text(recipe))

    def test_the_capital_checklist_has_the_step(self) -> None:
        checklist = text("docs/howto-capital-ship.md").split("## Checklist")[1].split("## 1.")[0]
        self.assertIn("**sheen check**, required", checklist)

    def test_every_named_path_exists(self) -> None:
        missing = sorted(p for p in recipe_paths((REPO / CHECK).read_text(encoding="utf-8")) if not (REPO / p).exists())
        self.assertEqual(missing, [], f"paths named in {CHECK} that do not exist")


if __name__ == "__main__":
    unittest.main()

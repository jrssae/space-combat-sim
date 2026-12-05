"""The capital-ship recipe (M10-T99) must only name repo paths that exist, so an agent following it never hunts for a file that
moved or was renamed. Same rules as the fighter recipe's test."""

from __future__ import annotations

import unittest
from pathlib import Path

from tools.procgen.tests.test_howto_faction_fighter import recipe_paths

REPO = Path(__file__).resolve().parents[3]
RECIPE = REPO / "docs" / "howto-capital-ship.md"


class HowtoCapitalShipTest(unittest.TestCase):
    def test_the_recipe_names_paths(self) -> None:
        paths = recipe_paths(RECIPE.read_text(encoding="utf-8"))
        self.assertGreater(len(paths), 40, "the path extraction found too few paths; has the recipe's format changed?")

    def test_every_named_path_exists(self) -> None:
        missing = sorted(p for p in recipe_paths(RECIPE.read_text(encoding="utf-8")) if not (REPO / p).exists())
        self.assertEqual(missing, [], "paths named in docs/howto-capital-ship.md that do not exist")


if __name__ == "__main__":
    unittest.main()

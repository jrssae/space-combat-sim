"""The faction fighter recipe (M10-T91) must only name repo paths that exist, so an agent following it never hunts for a
file that moved or was renamed."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
RECIPE = REPO / "docs" / "howto-faction-fighter.md"

# Gitignored places: what lives there is built, downloaded or local, so it need not exist in a checkout.
IGNORED = ("references/", "reports/", "assets/generated/", ".tools/", ".godot/", ".venv/")
# Inside commands only these top-level folders count as repo paths (the rest are arguments).
TOP = ("scripts", "tools", "tests", "docs", "data", "assets", "src", "native", "addons")
COMMAND_PATH = re.compile(r"(?:^|=)(?:res://)?((?:%s)/[\w.\-/]*)" % "|".join(TOP))
INLINE_PATH = re.compile(r"^(?:res://)?([\w.\-]+(?:/[\w.\-]*)+)$")


def recipe_paths(text: str) -> set[str]:
    """Every repo path the recipe names, inline or in its command blocks; templates such as `<id>` are left out."""
    paths: set[str] = set()
    blocks = re.split(r"^```.*$", text, flags=re.MULTILINE)
    for i, block in enumerate(blocks):
        if i % 2:
            for token in block.split():
                m = COMMAND_PATH.search(token)
                if m and "<" not in token:
                    paths.add(m.group(1))
        else:
            for token in re.findall(r"`([^`\n]+)`", block):
                m = INLINE_PATH.match(token)
                if m and "<" not in token:
                    paths.add(m.group(1))
    return {p.rstrip("/") for p in paths if not (p.rstrip("/") + "/").startswith(IGNORED) and not p.endswith(".so")}


class HowtoFactionFighterTest(unittest.TestCase):
    def test_the_recipe_names_paths(self) -> None:
        paths = recipe_paths(RECIPE.read_text(encoding="utf-8"))
        self.assertGreater(len(paths), 30, "the path extraction found too few paths; has the recipe's format changed?")

    def test_every_named_path_exists(self) -> None:
        missing = sorted(p for p in recipe_paths(RECIPE.read_text(encoding="utf-8")) if not (REPO / p).exists())
        self.assertEqual(missing, [], "paths named in docs/howto-faction-fighter.md that do not exist")

    def test_templates_and_ignored_paths_are_skipped(self) -> None:
        sample = "`tests/unit/test_<id>.gd` `references/x.stl` `bin/libscs_native.so` `--fixed-fps 60` `docs/roadmap.md`"
        sample += "\n```\n.tools/godot/godot --out assets/generated -gtest=res://docs/x.md (see docs/y.md)\n```\n"
        self.assertEqual(recipe_paths(sample), {"docs/roadmap.md", "docs/x.md", "docs/y.md"})


if __name__ == "__main__":
    unittest.main()

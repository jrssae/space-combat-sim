"""No built hull whose engines the game lights has light painted in their bells: every asset in ``assets/generated`` whose engines have a
``throat``, near and on its far mesh (docs/assets-capital/engine-light.md)."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from tools.refview import hull_gates

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"


def lit_by_the_game() -> dict[Path, dict]:
    """Every built hull with a ``throat`` on an engine, and its hardpoints."""
    out = {}
    for path in sorted(BUILT.glob("*/hardpoints.json")):
        hardpoints = json.loads(path.read_text(encoding="utf-8"))
        if any("throat" in engine for engine in hardpoints.get("engines", [])):
            out[path.parent] = hardpoints
    return out


class EngineLightTests(unittest.TestCase):
    def setUp(self) -> None:
        self.hulls = lit_by_the_game()
        if not self.hulls:
            self.skipTest("no hull with a throat is generated (scripts/gen_assets.sh)")

    def test_no_bell_holds_painted_light(self) -> None:
        for folder, hardpoints in self.hulls.items():
            with self.subTest(folder.name):
                self.assertEqual(hull_gates.painted_engine_light(folder, hardpoints), {},
                                 "paint these bells dark (capital_style's default, no emissive material in the throat) and build the hull again; an engine "
                                 "with no throat needs cp.throat(...) in its hardpoint")

    def test_the_check_looks_into_every_bell(self) -> None:
        for folder, hardpoints in self.hulls.items():
            with self.subTest(folder.name):
                seen = hull_gates.painted_engine_light(folder, hardpoints, limit=-1)
                self.assertGreaterEqual(len(seen), 1)
                for file, engines in seen.items():
                    self.assertEqual(len(engines), len(hardpoints["engines"]), file)

    def test_a_tilted_mouths_height_stays_up(self) -> None:
        across, up = hull_gates._mouth_axes((0.0, 0.3, 1.0))
        self.assertAlmostEqual(abs(across[0]), 1.0)
        self.assertGreater(up[1], 0.9)


if __name__ == "__main__":
    unittest.main()

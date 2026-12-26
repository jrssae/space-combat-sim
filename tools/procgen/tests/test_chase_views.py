"""How large a hull looks from its chase camera (``scripts/chase_views.py``), on plain shapes: the measure follows the distance and
the hull's body, not the box round it."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path

import numpy as np

SCRIPT = Path(__file__).resolve().parents[3] / "scripts" / "chase_views.py"
_spec = importlib.util.spec_from_file_location("chase_views", SCRIPT)
assert _spec is not None and _spec.loader is not None
views = importlib.util.module_from_spec(_spec)
sys.modules["chase_views"] = views
_spec.loader.exec_module(views)


def box(low: tuple[float, float, float], high: tuple[float, float, float]) -> np.ndarray:
    """The twelve triangles of a box."""
    corners = np.array([[(low, high)[(i >> a) & 1][a] for a in range(3)] for i in range(8)], float)
    quads = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
    return np.concatenate([corners[[[a, b, c], [a, c, d]]] for a, b, c, d in quads])


class ChaseViews(unittest.TestCase):
    AT = np.array([0.0, 25.0, 100.0])

    def test_twice_as_far_looks_half_as_large(self) -> None:
        hull = box((-5, -5, -5), (5, 5, 5))
        near, far = views.look(hull, self.AT, 400.0), views.look(hull, 2 * self.AT, 800.0)
        self.assertAlmostEqual(near.fills / far.fills, 2.0, delta=0.15)
        self.assertAlmostEqual(near.crosshair, far.crosshair, places=6, msg="the view keeps its angle")
        self.assertGreater(near.top, near.crosshair, "the player sees past it")

    def test_thin_limbs_count_for_what_they_cover_not_for_their_box(self) -> None:
        body = box((-10, -10, -10), (10, 10, 10))
        limbs = np.concatenate([body, box((-50, -0.5, -0.5), (50, 0.5, 0.5))])
        plain, spread = views.look(body, self.AT, 400.0), views.look(limbs, self.AT, 400.0)
        self.assertGreater(spread.wide, 4.0 * plain.wide)
        self.assertLess(spread.fills, 1.4 * plain.fills)

    def test_from_inside_the_hull_there_is_no_view(self) -> None:
        self.assertIsNone(views.look(box((-50, -50, -200), (50, 50, 200)), self.AT, 400.0))

    def test_the_stern_rule_moves_a_wide_hull_out(self) -> None:
        self.assertEqual(views.stern_share(self.AT, [-5, -5, -5], [5, 5, 5]), 1.0)
        self.assertGreater(views.stern_share(self.AT, [-80, -5, -5], [80, 5, 5]), 2.0)


if __name__ == "__main__":
    unittest.main()

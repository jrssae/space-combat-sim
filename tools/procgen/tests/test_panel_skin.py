"""The sheet metal panels (``styles/panel_skin.py``): joints that line up, panels of mixed sizes, upright on a tall part, and no bricks."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.seams import Relief
from tools.procgen.styles.panel_skin import Panels, PanelSkin


def wall(skin: PanelSkin, upright: bool) -> tuple[np.ndarray, Relief]:
    """The skin on a flat side wall 200 m along z and 200 m tall, a point every 0.5 m: the line map (rows are y, columns z) and the whole relief."""
    at = np.arange(-100.0, 100.0, 0.5) + 0.25
    z, y = np.meshgrid(at, at)
    p = np.column_stack([np.full(z.size, 40.0), y.ravel(), z.ravel()])
    size = (40.0, 100.0, 30.0) if upright else (40.0, 30.0, 100.0)
    relief = skin.hull_layout([-s for s in size], size, 7).evaluate(p, np.tile([1.0, 0.0, 0.0], (len(p), 1)), 1.0, 0.05)
    return relief.line.reshape(z.shape), relief


class PanelSkinTests(unittest.TestCase):
    def test_long_joints_run_on_over_the_whole_wall(self) -> None:
        line, _ = wall(PanelSkin(), upright=False)
        rows, columns = (line > 0.3).mean(axis=1), (line > 0.3).mean(axis=0)
        self.assertGreaterEqual(int((rows > 0.95).sum()), 8, "rows of joints the wall's length")
        self.assertGreaterEqual(int((columns > 0.95).sum()), 3, "upright joints that no row staggers")

    def test_a_tall_part_wears_its_panels_upright(self) -> None:
        plain = PanelSkin(hatches=0.0)
        lying, standing = (wall(plain, upright)[0] > 0.1 for upright in (False, True))
        self.assertGreater(lying.mean(axis=1).std(), lying.mean(axis=0).std())
        self.assertGreater(standing.mean(axis=0).std(), standing.mean(axis=1).std())

    def test_whole_panels_differ_in_tone_and_fittings_have_no_streaks(self) -> None:
        _, relief = wall(PanelSkin(), upright=False)
        self.assertTrue(0.06 < float(relief.tint.std() / relief.tint.mean()) < 0.25)
        layout = PanelSkin().fitting_layout((-5.0, -5.0, -5.0), (5.0, 5.0, 5.0), 3)
        for feature in layout.features():
            self.assertIsInstance(feature, Panels)
            self.assertEqual((feature.streak, feature.tiers), (0.0, ()))


if __name__ == "__main__":
    unittest.main()

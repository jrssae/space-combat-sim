"""``drazi_warbird`` (350 m): the Drazi Warbird, the Sunhawk's hull with a windowed cowl over the stern (docs/assets-capital/ships/
drazi_warbird.md): what both ships are held to (``drazi_hawk_checks.py``), the sixteen windows that are its drive's light, and that the
parts it shares with the Sunhawk stand where the Sunhawk's do."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import drazi_sunhawk as sunhawk
from tools.procgen.assets import drazi_warbird as warbird
from tools.procgen.core import capital as cap
from tools.procgen.core.far_mesh import components
from tools.procgen.parts import drazi_warbird_hull, drazi_warbird_source
from tools.procgen.tests.drazi_hawk_checks import HawkBuildChecks, HawkLayoutChecks


class WarbirdBuildTests(HawkBuildChecks, unittest.TestCase):
    asset, size_m, unit = warbird, (350.0, 252.1, 79.3), 350.0 / 197.0


class WarbirdLayoutTests(HawkLayoutChecks, unittest.TestCase):
    asset, hull, source, lit = warbird, drazi_warbird_hull, drazi_warbird_source, "windows"

    def test_its_sixteen_windows_are_sunk_into_the_cowl(self) -> None:
        mesh = self.modules["windows"].part.mesh
        at = mesh.vertices[mesh.faces]
        _, welded = np.unique(np.round(at.reshape(-1, 3), 2), axis=0, return_inverse=True)
        pane = np.unique(components(welded.reshape(-1, 3), int(welded.max()) + 1)[welded.reshape(-1, 3)[:, 0]], return_inverse=True)[1]
        middles = np.array([at[pane == k].mean(axis=(0, 1)) for k in range(pane.max() + 1)])
        self.assertEqual(len(middles), 16)
        axis_y = drazi_warbird_source.table()["axis_y_m"]
        quarters = np.stack([middles[:, 0] > 0.0, middles[:, 1] > axis_y], axis=1)
        self.assertEqual(np.unique(quarters, axis=0, return_counts=True)[1].tolist(), [4, 4, 4, 4], "four rows of four")
        self.assertGreater(float(middles[:, 2].min()), 250.0)

    def test_its_guns_racks_and_jets_stand_where_the_sunhawks_do(self) -> None:
        points = [{h.name: h.position for m in cap.all_modules(ship.spec()) for h in m.hardpoints} for ship in (sunhawk, warbird)]
        self.assertEqual(sorted(points[0]), sorted(points[1]))
        unit = warbird.LENGTH_M / sunhawk.LENGTH_M
        apart = np.array([points[1][name] - unit * points[0][name] for name in sorted(points[0]) if name != "drive"])
        self.assertLess(float(np.abs(apart - np.median(apart, axis=0)).max()), 0.1, "one step up or down for them all")


if __name__ == "__main__":
    unittest.main()

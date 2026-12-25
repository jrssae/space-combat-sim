"""``drazi_warbird`` (350 m): the Drazi Warbird, the Sunhawk's hull with a windowed cowl over the stern (docs/assets-capital/ships/
drazi_warbird.md): what both ships are held to (``drazi_hawk_checks.py``), the sixteen windows that are its drive's light, that the parts it
shares with the Sunhawk stand where the Sunhawk's do, and where its reds go."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import drazi_sunhawk as sunhawk
from tools.procgen.assets import drazi_warbird as warbird
from tools.procgen.core import capital as cap
from tools.procgen.core.far_mesh import components
from tools.procgen.parts import drazi_hawk_paint, drazi_warbird_hull, drazi_warbird_marks, drazi_warbird_source
from tools.procgen.styles.drazi_warbird import ENAMEL, GLINT, ROUGHNESS, SKIN, drazi_warbird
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

    def test_its_plating_is_polished_plate_by_plate_and_does_not_flare_edge_on(self) -> None:
        look = drazi_warbird()
        rough = {role: look.style.materials[role].roughness_value for role in ("hull", "pod", "cowl", "band", "tip", "cap")}
        self.assertEqual(rough, {"hull": ROUGHNESS, "pod": ROUGHNESS, "cowl": ROUGHNESS, "band": ENAMEL, "tip": ENAMEL, "cap": ENAMEL})
        self.assertLess(ROUGHNESS, 0.45, "glossier than the Stormfalcon's satin")
        self.assertGreater(SKIN.sheen, 0.08, "one plate shines a little more than the next")
        self.assertEqual(look.surface["glint"], GLINT)
        self.assertGreater(GLINT["grazing_rough"], 0.8)

    def test_the_nose_and_the_pods_are_red_and_the_pods_front_ends_pale(self) -> None:
        unit, axis = drazi_warbird_hull.UNIT, drazi_hawk_paint.AXIS_Y
        ahead, up, out = np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]), np.array([1.0, 0.0, 0.0])

        def cover(marks: drazi_hawk_paint.Cover, places: list[tuple[float, float, float]], way: np.ndarray) -> list[float]:
            return marks(np.array(places) * unit, np.tile(way, (len(places), 1))).round(2).tolist()

        # The cone is solid, then under a fin and beside it, then gray.
        cone = drazi_warbird_marks.cone(unit)
        self.assertEqual(cover(cone, [(3.0, axis, 15.0), (4.9, axis, 27.0), (0.0, axis + 7.0, 40.0)], up), [1.0, 1.0, 0.0])
        self.assertEqual(cover(cone, [(5.0 * np.cos(np.radians(10.0)), axis + 5.0 * np.sin(np.radians(10.0)), 27.0)], up), [0.0], "between two fingers")
        for pod in drazi_hawk_paint.PODS:
            x, y = drazi_warbird_marks.POD_X[pod], drazi_warbird_marks.POD_Y[pod]
            strip = drazi_warbird_marks.strips(pod, unit)
            self.assertEqual(cover(strip, [(x, y + 3.7, 73.0), (-x, y + 3.7, 73.0), (x, y - 3.7, 73.0), (x + 3.0, y + 3.7, 73.0)], up), [1.0, 1.0, 1.0, 0.0], pod)
            self.assertEqual(cover(strip, [(x, y + 3.7, 73.0)], out), [0.0], "a flank stays gray")
            body = max(drazi_warbird_source.shells()[pod], key=len)
            caps = body[drazi_warbird_marks.role(pod, body, unit) == "cap"][..., :3]
            self.assertGreater(len(caps), 20)
            self.assertLess(float(caps[..., 2].max()), 60.0 * unit)
        self.assertEqual(cover(cone, [(0.0, axis, 1.0)], ahead), [1.0])


if __name__ == "__main__":
    unittest.main()

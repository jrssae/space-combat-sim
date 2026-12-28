"""What the Narn stations share (``styles/narn_station.py``): every role a style needs, their own fields over it, the lights' colors and which of
them blink, and rows of windows that lie on their face and look out from it."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.styles import REQUIRED_ROLES
from tools.procgen.styles import narn_station as ns
from tools.procgen.styles.narn_gquan import narn_gquan


class NarnStationStyleTests(unittest.TestCase):
    def test_it_has_every_role_and_a_stations_own_fields(self) -> None:
        look = ns.narn_station("narn_test", "nte", {"red": 0x552826, "stripe": 0x364A66})
        for role in (*REQUIRED_ROLES, "red", "pale", "steel", "machine", "trench", "window", "lens"):
            self.assertTrue(look.style.material(role).name.startswith("nte_"), role)
        self.assertEqual(look.style.materials["stripe"].albedo, ns.paint(0x364A66), "a station's field replaces a shared one")
        self.assertIn("nte_red", look.style.extra["crease_band_fill_materials"])
        self.assertEqual(look.style.materials["hull"].roughness_value, narn_gquan().style.materials["hull"].roughness_value, "matte as the G'Quan")

    def test_the_plates_are_larger_than_a_ships_but_a_fittings_are_not(self) -> None:
        box = (0.0, 0.0, 0.0), (400.0, 200.0, 400.0)
        first = lambda skin: next(f.cell for f in skin.hull_layout(*box, 3).features() if hasattr(f, "cell"))  # noqa: E731
        self.assertGreater(first(ns.SKIN)[0], 2.0 * first(narn_gquan().skin)[0])

    def test_navigation_lights_burn_and_the_beacon_blinks(self) -> None:
        red, white = (ns.nav_light("n", (0.0, 5.0, 0.0), (0.0, 1.0, 0.0), c) for c in (True, False))
        self.assertGreater(red.params["colour"][0], 5.0 * red.params["colour"][1])
        self.assertGreater(min(white.params["colour"]), 0.8)
        self.assertGreater(red.position[1], 5.0, "it stands off the hull")
        self.assertNotIn("blink", red.params)
        self.assertTrue(all(h.params["blink"] and h.params["role"] == "tip" for h in ns.beacon("b", (0.0, 0.0, 0.0), (0.0, 1.0, 0.0))))

    def test_window_panes_lie_on_their_face_in_clusters(self) -> None:
        starts, rights = np.array([[0.0, 0.0, 0.0], [0.0, 0.0, -50.0]]), np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0]])
        row = lambda grouped: ns.window_panes(starts, rights, (0.0, 1.0, 0.0), 100.0, 5.0, (2.0, 1.0), (3.0, 6.0), grouped, 1.0, 4)  # noqa: E731
        full, some = row(1.0), row(0.5)
        self.assertEqual(len(full), 2 * 2 * 2 * 20, "two triangles a window, 20 a row")
        self.assertTrue(0 < len(some) < len(full))
        first = full[:80]
        np.testing.assert_allclose(first[..., 2], 0.25)
        self.assertTrue(first[..., 0].min() >= 0.0 and first[..., 0].max() <= 100.0)
        turn = np.cross(full[:, 1, :3] - full[:, 0, :3], full[:, 2, :3] - full[:, 0, :3])
        self.assertTrue(np.all((turn * full[:, 0, 3:]).sum(axis=1) > 0.0), "wound to face out")


if __name__ == "__main__":
    unittest.main()

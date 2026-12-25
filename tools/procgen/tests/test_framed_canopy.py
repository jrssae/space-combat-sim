"""The framed canopy (``parts/framed_canopy.py``) as the Starfury wears it: six flat panes sunk into raised frames round a blunt
nose cap, closed all round, with the pilot well inside and the gun ports clear of the glass."""

from __future__ import annotations

import dataclasses
import unittest

import numpy as np

from ..assets.starfury_aurora_spec import STARFURY_CANOPY as CANOPY
from ..assets.starfury_aurora_spec import STARFURY_FITTINGS, STARFURY_FUSELAGE as FUSELAGE
from ..parts import framed_canopy
from ..parts.starfury import fury_fittings
from ..parts.wedge_fuselage import wedge_fuselage
from ..styles.earthforce import EARTHFORCE as S
from .test_cockpit import first_hit, sphere

EYE = np.array(FUSELAGE.eye)


class FramedCanopyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.mesh = wedge_fuselage(FUSELAGE, S).mesh
        cls.triangles = cls.mesh.vertices[cls.mesh.faces]
        cls.names = np.array([cls.mesh.materials[i].name for i in cls.mesh.face_material])
        cls.panes = [face for face, pane in framed_canopy.panels(CANOPY) if pane]

    def test_six_flat_panes_a_middle_one_and_one_a_side_above_and_below(self) -> None:
        self.assertEqual(len(self.panes), 6)
        middles = [face.mean(axis=0) for face in self.panes]
        self.assertEqual(sorted((int(np.sign(np.round(m[0], 6))), bool(m[1] > 0.0)) for m in middles),
                         sorted((x, up) for x in (-1, 0, 1) for up in (False, True)))
        for face in self.panes:
            lip, sunk, _ = framed_canopy.pane_ring(CANOPY, face)
            normal = (lip - sunk)[0] / CANOPY.pane_depth
            np.testing.assert_allclose((face - face[0]) @ normal, 0.0, atol=0.006, err_msg="the frame round it is flat")
            np.testing.assert_allclose((sunk - sunk[0]) @ normal, 0.0, atol=1e-9, err_msg="and so is the glass")
            np.testing.assert_allclose((lip - sunk) @ normal, CANOPY.pane_depth, atol=1e-9, err_msg="sunk into it")
        glass = self.triangles[self.names == "ef_canopy_glass"].reshape(-1, 3)
        self.assertLess(float(glass[:, 2].max()), -4.0, "no glass behind the panes")

    def test_it_is_closed_all_round(self) -> None:
        # Seen from the pilot's eye no direction slips out between the bars, the panes, the cap and the cabin's sides.
        rays = sphere(6000)
        distance, _ = first_hit(EYE, rays, self.triangles)
        self.assertTrue(np.isfinite(distance).all(), rays[~np.isfinite(distance)][:5])
        drawn = np.isin(self.names, ["ef_canopy_glass", "ef_canopy_frame", "ef_canopy_shell"])
        ahead = rays[rays[:, 2] < -0.6]
        self.assertTrue(np.isfinite(first_hit(EYE, ahead, self.triangles[drawn])[0]).all(), "the canopy itself closes the view ahead")

    def test_the_cockpit_view_clears_all_of_it(self) -> None:
        # The game clears every surface named for the canopy there; anything else ahead of the eye would stand in the pilot's view.
        ahead = self.triangles[:, :, 2].min(axis=1) < EYE[2]
        self.assertEqual({str(n) for n in self.names[ahead] if "canopy" not in n}, set())

    def test_the_nose_is_a_blunt_cap(self) -> None:
        nose = self.triangles.reshape(-1, 3)
        self.assertAlmostEqual(float(nose[:, 2].min()), CANOPY.nose_z)
        near_tip = nose[nose[:, 2] < CANOPY.nose_z + 0.1]
        self.assertGreater(float(near_tip[:, 0].max()), 0.38, "wide")
        self.assertLess(float(np.ptp(near_tip[:, 1])), 0.6, "and low")
        self.assertFalse((self.names[self.triangles[:, :, 2].min(axis=1) < -4.86] == "ef_canopy_glass").any(), "the cap is metal")

    def test_it_is_symmetric(self) -> None:
        v = np.round(self.mesh.vertices, 6) + 0.0
        self.assertEqual({tuple(p) for p in v}, {tuple(p) for p in np.round(v * [-1.0, 1.0, 1.0], 6) + 0.0})

    def test_what_is_inside_agrees_with_the_mesh(self) -> None:
        self.assertGreater(float(first_hit(EYE, sphere(2000), self.triangles[self.names == "ef_canopy_glass"])[0].min()), 0.2,
                           "the pilot's eye is clear of the glass")
        for face in self.panes:
            _, sunk, _ = framed_canopy.pane_ring(CANOPY, face)
            towards = FUSELAGE.canopy.centre - sunk.mean(axis=0)
            step = towards / np.linalg.norm(towards)
            self.assertTrue(FUSELAGE.contains(np.array([sunk.mean(axis=0) + 0.1 * step]))[0])
            self.assertFalse(FUSELAGE.contains(np.array([face.mean(axis=0) - 0.05 * step]))[0])

    def test_the_gun_ports_and_blocks_stand_clear_of_the_panes(self) -> None:
        fittings = fury_fittings(STARFURY_FITTINGS, S).mesh.vertices
        self.assertFalse(FUSELAGE.contains(fittings[fittings[:, 2] < -4.0]).any(), "none cuts into the canopy")

    def test_a_fuselage_has_a_canopy_or_a_window_not_both(self) -> None:
        with self.assertRaises(ValueError):
            dataclasses.replace(FUSELAGE, window_end=1)
        with self.assertRaises(ValueError):
            dataclasses.replace(FUSELAGE, eye=(0.0, 0.9, -4.4))


if __name__ == "__main__":
    unittest.main()

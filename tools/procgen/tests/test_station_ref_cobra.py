"""The reference Babylon 5's Cobra bays: the hatches opened in the model's skin, the doors and the hall behind them, and the room a
Starfury has in them on both rows (``parts/station_ref_cobra``)."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_cobra as cobra
from tools.procgen.parts import station_ref_points as rp
from tools.procgen.parts.station_hardpoints import Frames, _arm_turn

HERE = Frames(np.zeros(3), np.zeros(3))
# A Starfury's bounds in its own frame (-z its nose, +y its top), as the game's mesh gives them.
FURY_LO, FURY_HI = np.array([-7.695, -3.6394, -4.4085]), np.array([7.695, 3.8306, 5.4215])


def _corners() -> np.ndarray:
    return np.array([[(FURY_LO, FURY_HI)[i >> k & 1][k] for k in range(3)] for i in range(8)])


def _stored(c: np.ndarray) -> np.ndarray:
    """A corner in the arm's frame (x across, y out, z aft) racked or stored: nose to the bow, top toward the axis."""
    return np.array([-c[0], -c[1], c[2]])


def _turned(c: np.ndarray, share: float) -> np.ndarray:
    """A corner turning in the clamp, ``share`` of the way from racked (0) to nose out (1): about the arm's x axis."""
    a = 0.5 * math.pi * share
    y, z = -c[1], c[2]
    return np.array([-c[0], y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a)])


class LayoutTests(unittest.TestCase):
    def test_six_doors_on_the_models_hatches(self) -> None:
        centres = cobra.door_centres()
        self.assertEqual(len(centres), 6)
        np.testing.assert_allclose(np.diff(centres), cobra.PITCH_M)
        self.assertEqual(centres, rp.hatch_centres())
        z0, z1 = cobra.hall_z()
        self.assertLess(z0, centres[0] - cobra.OPEN_HALF[1])
        self.assertGreater(z1, centres[-1] + cobra.OPEN_HALF[1])

    def test_the_doors_sit_in_the_face_and_the_halls_stack_under_them(self) -> None:
        self.assertTrue(cobra.CEILING_R < cobra.STAGE_R < cobra.UPPER_CEILING_R < cobra.HANG_R < cobra.DECK_R < cobra.DOOR_R
                        < cobra.PLATE_R < cobra.FRAME_TOP_R < cobra.RELEASE_R)
        self.assertLess(cobra.DOOR_R + cobra.LEAF_FACE[1], cobra.PLATE_R, "a door's face lies inside the frame, under the plate")

    def test_a_turning_fighter_clears_the_deck_and_the_stored_row(self) -> None:
        turning = np.array([_turned(c, s / 20.0) for s in range(21) for c in _corners()])
        reach = cobra.HANG_R + turning[:, 1]
        self.assertGreater(cobra.DECK_R - reach.max(), 2.5, "under the deck")
        stored = np.array([_stored(c) for c in _corners()])
        self.assertGreater(reach.min() - (cobra.STAGE_R + stored[:, 1].max()), 9.0, "over the stored fighter")
        self.assertGreater(cobra.STAGE_R + stored[:, 1].min() - cobra.CEILING_R, 7.0, "the stored fighter off the ceiling")
        self.assertGreater(cobra.PITCH_M - np.abs(turning[:, 2]).max() - np.abs(stored[:, 2]).max(), 20.0, "off the next rack's")

    def test_the_arm_holds_the_belly_so_the_second_row_rises_free(self) -> None:
        arm = cobra.launch_arm().vertices
        belly = -float(FURY_LO[1])  # out from the axis, stored: its top toward the axis
        under = arm[np.abs(arm[:, 0]) < float(FURY_HI[0]) + 0.5]
        self.assertGreater(float(under[:, 1].min()), belly, "up: only on the door's side of the fighter")
        turned = under @ np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0]])  # a quarter turn about x: y to z
        self.assertGreater(float(turned[:, 2].min()), belly, "down: behind its belly, clear of its drop")
        reach = float(np.hypot(arm[:, 1], arm[:, 2]).max())
        self.assertGreater(cobra.DECK_R - cobra.HANG_R - reach, 2.0, "its swing stays under the deck")
        self.assertLess(float(arm[:, 0].min()), -cobra.OPEN_HALF[0], "its bearing on the cradle beside the opening")
        self.assertLess(cobra.CRADLE_X[1], -cobra.OPEN_HALF[0])

    def test_a_launching_fighter_fits_the_door_and_clears_the_frame(self) -> None:
        launched = np.array([_turned(c, 1.0) for c in _corners()])
        self.assertGreater(cobra.OPEN_HALF[0] - np.abs(launched[:, 0]).max(), 12.0)
        self.assertGreater(cobra.OPEN_HALF[1] - np.abs(launched[:, 2]).max(), 8.0)
        tail = cobra.RELEASE_R + 6.0 + launched[:, 1].min()  # the profile's release_extra_m past the release point
        self.assertGreater(tail - cobra.FRAME_TOP_R, 4.0, "let go with its tail past the frames")
        self.assertAlmostEqual(cobra.RELEASE_R + 6.0 - cobra.HANG_R, 23.0, msg="the 8 km station's rail: the same launch speed")

    def test_open_leaves_clear_the_fighter_and_stop_short_of_the_walls(self) -> None:
        half_span = float(np.abs(_corners()[:, 0]).max())
        self.assertGreater(cobra.LEAF_TRAVEL - cobra.LEAF_REACH - half_span, 12.0)
        self.assertGreaterEqual(cobra.LEAF_TRAVEL - cobra.LEAF_REACH, cobra.OPEN_HALF[0], "an open door shows no teeth")
        for side in (1.0, -1.0):
            lo, hi = cobra.door_leaf(side).bounds()
            far = max(abs(float(lo[0])), abs(float(hi[0]))) + cobra.LEAF_TRAVEL
            self.assertGreater(cobra.HALL_HALF_X - far, 0.5)
            self.assertLess(float(hi[1]), cobra.PLATE_R - cobra.DOOR_R)
            self.assertGreater(float(lo[1]), cobra.DECK_R - cobra.DOOR_R)

    def test_the_hall_stays_inside_the_arm(self) -> None:
        for mesh in (cobra.hall(), cobra.lamps(False), cobra.lamps(True)):
            self._inside(mesh)

    def _inside(self, mesh) -> None:
        lo, hi = mesh.bounds()
        z0, z1 = cobra.hall_z()
        self.assertLessEqual(float(hi[0]), cobra.HALL_HALF_X + 1e-6)
        self.assertGreaterEqual(float(lo[1]), cobra.CEILING_R - cobra.DOOR_R - 1e-6)
        self.assertLessEqual(float(hi[1]), cobra.PLATE_R - cobra.DOOR_R + 1e-6)
        self.assertLessEqual(float(hi[2] - lo[2]), z1 - z0 + 0.5)

    def test_the_props_name_each_leaf_and_hall(self) -> None:
        kinds = {k.name for k in cobra.kinds()}
        groups = cobra.groups("waist", np.zeros(3))
        self.assertEqual({g.kind for g in groups}, kinds)
        self.assertEqual(len(kinds), 12 + 6 + 3, "the leaves, the arms, the hall and its two lamp sets")
        for g in groups:
            self.assertEqual(len(g.transforms), 4, "one an arm")

    def test_the_hardpoints_follow_the_hall(self) -> None:
        layout = rp.cobra_arm_layout()
        self.assertEqual(layout["door_floor_r"], cobra.DOOR_R)
        self.assertEqual((layout["hang_r"], layout["staging_r"], layout["release_r"]), (cobra.HANG_R, cobra.STAGE_R, cobra.RELEASE_R))
        self.assertEqual(layout["lower_hall"]["floor_r"], layout["hall"]["ceiling_r"])
        for bay in rp.cobra_bays(HERE):
            door = np.array(bay["door"])
            self.assertAlmostEqual(math.hypot(door[0], door[1]), cobra.DOOR_R, places=4)
            self.assertEqual([leaf["leaf"] for leaf in bay["leaves"]], ["r", "l"])
            np.testing.assert_allclose(bay["leaves"][0]["slide"], bay["across"])
            path = np.array(bay["staging_path"])
            np.testing.assert_allclose(path[-1], bay["rail_start"])
            step = path[-1] - path[0]
            np.testing.assert_allclose(step / np.linalg.norm(step), bay["normal"], atol=1e-6, err_msg="straight out onto the rack")


class OpeningTests(unittest.TestCase):
    def _skin(self) -> ref.Faces:
        """A flat plate over the starboard arm's row at the plate's radius, a panel over each hatch and a stray triangle in the
        hall's space, in the station frame."""
        turn = _arm_turn(0.0)
        tris = []
        xs, zs = np.linspace(-37.0, 37.0, 9), np.linspace(2760.0, 3080.0, 33)
        for x0, x1 in zip(xs[:-1], xs[1:], strict=True):
            for z0, z1 in zip(zs[:-1], zs[1:], strict=True):
                tris += [[(x0, cobra.PLATE_R, z0), (x1, cobra.PLATE_R, z0), (x1, cobra.PLATE_R, z1)],
                         [(x0, cobra.PLATE_R, z0), (x1, cobra.PLATE_R, z1), (x0, cobra.PLATE_R, z1)]]
        for z in cobra.door_centres():
            tris.append([(-5.0, cobra.PANEL_TOP_R, z - 5.0), (5.0, cobra.PANEL_TOP_R, z - 5.0), (0.0, cobra.PANEL_TOP_R, z + 5.0)])
        tris.append([(-5.0, 640.0, 2900.0), (5.0, 640.0, 2900.0), (0.0, 640.0, 2910.0)])
        local = np.array(tris)
        n = len(local)
        return ref.Faces(local @ turn.T, np.tile(turn @ np.array([0.0, 1.0, 0.0]), (n, 3, 1)), np.zeros((n, 3, 2)), np.zeros(n, dtype=int))

    @staticmethod
    def _area(faces: ref.Faces) -> float:
        p = faces.positions
        return float(0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1).sum())

    def test_the_plate_is_cut_round_each_opening_and_the_rest_kept(self) -> None:
        skin = self._skin()
        plate = np.isclose((skin.positions.mean(axis=1) @ _arm_turn(0.0))[:, 1], cobra.PLATE_R, atol=0.05)
        whole = self._area(ref.Faces(skin.positions[plate], skin.normals[plate], skin.uvs[plate], skin.home[plate]))
        out = cobra.open_hatches(skin, np.zeros(3))
        hx, hz = cobra.OPEN_HALF
        self.assertAlmostEqual(self._area(out), whole - 6 * 4.0 * hx * hz, delta=0.5)
        local = out.positions.mean(axis=1) @ _arm_turn(0.0)
        for z in cobra.door_centres():
            inside = (np.abs(local[:, 0]) < hx - 0.01) & (np.abs(local[:, 2] - z) < hz - 0.01)
            self.assertFalse(inside.any(), "nothing left in the opening")
        self.assertFalse((local[:, 1] < cobra.DECK_R).any(), "nothing left in the hall")


if __name__ == "__main__":
    unittest.main()

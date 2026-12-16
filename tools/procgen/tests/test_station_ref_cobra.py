"""The reference Babylon 5's Cobra bays: the hatches opened in the model's skin, the doors and the bay behind them, its track and
carriages, and the room a Starfury has in them on both waves (``parts/station_ref_cobra``, ``parts/station_ref_cobra_hall``)."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.parts import cobra_bay
from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_cobra as cobra
from tools.procgen.parts import station_ref_cobra_hall as hall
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


def _sweep() -> np.ndarray:
    """Every corner through the turn, about the hang point."""
    return np.array([_turned(c, s / 40.0) for s in range(41) for c in _corners()])


HALF_SPAN = float(FURY_HI[0])


class LayoutTests(unittest.TestCase):
    def test_six_doors_on_the_models_hatches(self) -> None:
        centres = cobra.door_centres()
        self.assertEqual(len(centres), 6)
        np.testing.assert_allclose(np.diff(centres), cobra.PITCH_M)
        self.assertEqual(centres, rp.hatch_centres())
        z0, z1 = cobra.hall_z()
        self.assertLess(z0, centres[0] - cobra.OPEN_HALF[1])
        self.assertGreater(z1, centres[-1] + cobra.OPEN_HALF[1])

    def test_the_doors_sit_in_the_face_over_a_cramped_bay(self) -> None:
        self.assertTrue(cobra.CEILING_R < cobra.HANG_R < cobra.DECK_R < cobra.DOOR_R < cobra.PLATE_R < cobra.FRAME_TOP_R < cobra.RELEASE_R)
        self.assertLess(cobra.DOOR_R + cobra.LEAF_FACE[1], cobra.PLATE_R, "a door's face lies inside the frame, under the plate")
        self.assertLess(cobra.DECK_R - cobra.CEILING_R, 20.0, "a low ceiling (maintainer: the bays are small, almost cramped)")
        self.assertLess(cobra.HALL_HALF_X - HALF_SPAN, 10.0, "the walls a few metres past the wings")
        self.assertLess(hall.TOWER_X[0] - HALF_SPAN, 5.0, "the carriage's towers closer still")

    def test_a_turning_fighter_clears_the_doors_its_carriage_and_its_neighbours(self) -> None:
        sweep = _sweep()
        reach = cobra.HANG_R + sweep[:, 1]
        self.assertGreater(cobra.DOOR_R - reach.max(), 1.0, "inside the doors' plane (LaunchFit's turn_floor_m)")
        self.assertGreater(cobra.DECK_R - reach.max(), 1.0, "and under the deck")
        self.assertGreater(reach.min() - (cobra.HANG_R + hall.BRIDGE_Y[1]), 1.0, "under its carriage's bridge")
        self.assertGreater(hall.TOWER_X[0] - 0.3 - np.abs(sweep[:, 0]).max(), 1.0, "between the towers")
        stored = np.array([_stored(c) for c in _corners()])
        for side in (-1.0, 1.0):  # the second wave's fighters on the track either side
            gap = cobra.TRACK_SLOT_M - (np.abs(sweep[:, 2]).max() if side > 0 else np.abs(sweep[:, 2]).max())
            nearest = stored[:, 2].min() if side > 0 else -stored[:, 2].max()
            self.assertGreater(gap + nearest, 1.0, "off the next fighter on the track")
        self.assertGreater(cobra.TRACK_SLOT_M - np.abs(sweep[:, 2]).max() - 3.0, 1.0, "off the next carriage's towers")

    def test_the_carriage_hangs_from_the_ceiling_track_and_leaves_the_deck_clear(self) -> None:
        lo, hi = hall.carriage().bounds()
        self.assertLess(float(hi[0]), cobra.HALL_HALF_X - 0.15, "clear of the walls and the catwalks")
        self.assertAlmostEqual(hall.TRACK_Y[0], hall.CEILING_Y + hall.CEILING_BEAM_M, msg="the rails on the ceiling's beams")
        self.assertGreater(float(lo[1]) - hall.TRACK_Y[0], 0.1, "the trolleys under the beams")
        self.assertLess(hall.TRACK_Y[1], hall.BRIDGE_Y[1], "the bridge hangs under the rails")
        self.assertGreater(hall.FLOOR_Y - float(hi[1]), 4.0, "nothing on the deck: it hangs from the track")
        self.assertGreater(cobra.TRACK_SLOT_M - (float(hi[2]) - float(lo[2])), 10.0, "room between the carriages")
        self.assertTrue(hall.TOWER_X[0] < hall.TRACK_X < hall.TOWER_X[1], "the towers under the rails")
        self.assertGreater(hall.TRACK_X - 0.5 * hall.TRACK_W - HALF_SPAN, 3.0, "the rails outside the wings")

    def test_the_arm_clamps_the_pods_from_above_and_turns_clear_of_the_drop(self) -> None:
        arm = hall.launch_arm().vertices
        pod_top = hall.FURY_POD[1]
        over = arm[np.abs(arm[:, 0]) < HALF_SPAN + 0.5]
        self.assertLessEqual(float(over[:, 1].max()), -pod_top, "over the fighter's span only above its pods' tops")
        pads = arm[(np.abs(np.abs(arm[:, 0]) - hall.FURY_POD[0]) < 0.36) & (np.abs(arm[:, 1] + pod_top + 0.01) < 1e-6)]
        self.assertGreater(len(pads), 0, "pads on the pods")
        turned = over @ np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0]])  # a quarter turn about x: y to z
        self.assertLessEqual(float(turned[:, 2].max()), -pod_top, "turned, it lies fore of the fighter, clear of its drop")
        self.assertGreater(hall.SIDE_X[0] - HALF_SPAN, 2.0, "the side arms outside the wings")
        reach = float(np.hypot(arm[:, 1], arm[:, 2]).max())
        self.assertGreater(hall.FLOOR_Y - reach, 1.0, "its swing stays off the deck")
        self.assertGreater(-hall.BRIDGE_Y[1] - reach, 1.0, "and off the bridge")
        self.assertGreater(hall.TOWER_X[0] - 0.3 - hall.SIDE_X[1], 0.3, "and off the towers")
        self.assertEqual(hall.HUB_X[1], hall.TOWER_X[0], "its bearings in the towers")
        self.assertEqual(hall.FURY_POD, cobra_bay.FURY_POD, "the pods where the 8 km station's clamps grip them")

    def test_a_launching_fighter_fits_the_well_and_clears_the_frame(self) -> None:
        launched = np.array([_turned(c, 1.0) for c in _corners()])
        self.assertGreater(cobra.WELL_HALF[0] - np.abs(launched[:, 0]).max(), 1.0, "across the deck's well")
        self.assertGreater(cobra.WELL_HALF[1] - np.abs(launched[:, 2]).max(), 1.0, "along it")
        self.assertLessEqual(cobra.WELL_HALF[0], cobra.OPEN_HALF[0])
        tail = cobra.RELEASE_R + 6.0 + launched[:, 1].min()  # the profile's release_extra_m past the release point
        self.assertGreater(tail - cobra.FRAME_TOP_R, 1.0, "let go with its tail past the frames")
        self.assertAlmostEqual(cobra.RELEASE_R + 6.0 - cobra.HANG_R, 23.0, msg="the 8 km station's rail: the same launch speed")

    def test_open_leaves_clear_the_fighter_and_stop_short_of_the_slots_end(self) -> None:
        self.assertGreater(cobra.LEAF_TRAVEL - cobra.LEAF_REACH - HALF_SPAN, 1.0)
        self.assertGreaterEqual(cobra.LEAF_TRAVEL - cobra.LEAF_REACH, cobra.OPEN_HALF[0], "an open door shows no teeth")
        for side in (1.0, -1.0):
            lo, hi = cobra.door_leaf(side).bounds()
            far = max(abs(float(lo[0])), abs(float(hi[0]))) + cobra.LEAF_TRAVEL
            self.assertGreater(cobra.SLOT_HALF_X - far, 0.5)
            self.assertLess(float(hi[1]), cobra.PLATE_R - cobra.DOOR_R)
            self.assertGreater(float(lo[1]), cobra.DECK_R - cobra.DOOR_R)

    def test_the_track_holds_both_waves_and_brings_the_second_over_the_doors(self) -> None:
        slots, doors = hall.slot_z(), cobra.door_centres()
        self.assertEqual(len(slots), 12)
        np.testing.assert_allclose(slots[0::2], doors, err_msg="the first wave over the doors")
        np.testing.assert_allclose(np.array(slots[1::2]) - cobra.TRACK_SLOT_M, doors, err_msg="the second a slot aft, onto them")
        self.assertAlmostEqual(2.0 * cobra.TRACK_SLOT_M, cobra.PITCH_M)
        z0, z1 = cobra.hall_z()
        lo, hi = hall.carriage().bounds()
        fury = np.array([_stored(c) for c in _corners()])
        for z in slots + [s - cobra.TRACK_SLOT_M for s in slots]:  # the carriages at rest and moved a slot forward
            self.assertGreater(z + float(lo[2]) - z0, 1.0, "inside the bay's fore wall")
            self.assertGreater(z1 - z - float(hi[2]), 1.0, "inside its aft wall")
        for z in slots + [s - cobra.TRACK_SLOT_M for s in slots[1::2]]:  # their fighters: both waves, the second moved forward
            self.assertGreater(z + fury[:, 2].min() - z0, 1.0)
            self.assertGreater(z1 - z - fury[:, 2].max(), 1.0)

    def test_the_bay_stays_inside_the_arm(self) -> None:
        for mesh, half in ((hall.hall(), cobra.SLOT_HALF_X), (hall.lamps(False), cobra.HALL_HALF_X), (hall.lamps(True), cobra.HALL_HALF_X)):
            lo, hi = mesh.bounds()
            z0, z1 = cobra.hall_z()
            self.assertLessEqual(float(hi[0]), half + 1e-6)
            self.assertGreaterEqual(float(lo[1]), cobra.CEILING_R - cobra.DOOR_R - 1e-6)
            self.assertLessEqual(float(hi[1]), cobra.PLATE_R - cobra.DOOR_R + 1e-6)
            self.assertLessEqual(float(hi[2] - lo[2]), z1 - z0 + 0.5)

    def test_the_props_name_each_leaf_bay_carriage_and_arm(self) -> None:
        kinds = {k.name: k for k in cobra.kinds()}
        groups = cobra.groups("waist", np.zeros(3))
        self.assertEqual({g.kind for g in groups}, set(kinds))
        self.assertEqual(len(kinds), 12 + 2 + 3, "the leaves, the carriage and its arm, the bay and its two lamp sets")
        for g in groups:
            self.assertEqual(len(g.transforms), 48 if g.kind in (hall.CARRIAGE_KIND, hall.ARM_KIND) else 4, g.kind)
        self.assertFalse(kinds[cobra.leaf_kind(1, 1.0)].interior, "the shut doors' faces are lit as the hull round them")
        self.assertTrue(kinds["cobra_hall"].interior)

    def test_the_hardpoints_follow_the_bay(self) -> None:
        layout = rp.cobra_arm_layout()
        self.assertEqual(layout["door_floor_r"], cobra.DOOR_R)
        self.assertEqual((layout["hang_r"], layout["release_r"], layout["hall"]["ceiling_r"]), (cobra.HANG_R, cobra.RELEASE_R, cobra.CEILING_R))
        self.assertEqual((layout["well_half_m"], layout["slot_pitch_m"]), (list(cobra.WELL_HALF), cobra.TRACK_SLOT_M))
        self.assertNotIn("lower_hall", layout, "no store above or below the first wave")
        for bay in rp.cobra_bays(HERE):
            door = np.array(bay["door"])
            self.assertAlmostEqual(math.hypot(door[0], door[1]), cobra.DOOR_R, places=4)
            self.assertEqual([leaf["leaf"] for leaf in bay["leaves"]], ["r", "l"])
            np.testing.assert_allclose(bay["leaves"][0]["slide"], bay["across"])
            self.assertTrue(bay["conveyor"])
            path = np.array(bay["staging_path"])
            np.testing.assert_allclose(path[-1], bay["rail_start"])
            step = path[-1] - path[0]
            self.assertAlmostEqual(float(np.linalg.norm(step)), cobra.TRACK_SLOT_M, places=4)
            np.testing.assert_allclose(step / np.linalg.norm(step), bay["forward"], atol=1e-6, err_msg="forward along the track")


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

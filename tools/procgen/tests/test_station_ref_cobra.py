"""The reference Babylon 5's Cobra bays: the hatches opened in the model's skin, the doors and the bay behind them, its track and
carriages, and the room a Starfury has in them on both waves (``parts/station_ref_cobra``, ``parts/station_ref_cobra_hall``)."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.assets import starfury_aurora_spec as fury_spec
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
    """A corner turning in the arm, ``share`` of the way from racked (0) to nose out (1): about the arm's bearing (an x axis)."""
    py, pz = hall.PIVOT
    stored = _stored(c) - (0.0, py, pz)
    return (0.0, py, pz) + _rot_x(0.5 * math.pi * share) @ stored


def _aside() -> np.ndarray:
    """How far the turn leaves the fighter's middle from the door's middle along the arm: it drops from there."""
    return _turned(np.zeros(3), 1.0) * (1.0, 0.0, 1.0)


def _sweep() -> np.ndarray:
    """Every corner through the turn, about the arm's bearing."""
    return np.array([_turned(c, s / 40.0) for s in range(41) for c in _corners()])


HALF_SPAN = float(FURY_HI[0])
# The Starfury's middle, inboard of its wings (|x| up to 1.7 m), in its own frame: x half width, y from its keel to its back's flat
# top, z from the nose to its end; and the tops of its wings further out (|x| from, the highest y there), from the game's mesh.
FURY_BODY = (1.7, (-1.86, 1.52), (-4.41, 0.77))
WING_TOPS = ((1.7, 1.78), (2.5, 2.03), (3.0, 2.23), (3.5, 2.43), (4.0, 2.79))


def _rot_x(a: float) -> np.ndarray:
    c, s = math.cos(a), math.sin(a)
    return np.array([[1.0, 0.0, 0.0], [0.0, c, -s], [0.0, s, c]])


def _rot_y(a: float) -> np.ndarray:
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]])


# The cockpit's sides between the wings (y -0.35 to 0.5 in its own frame) just aft of the canopy: z from, z to, half width there.
FURY_FLANK = ((-2.95, -2.8, 1.296), (-2.8, -2.65, 1.367))
FLANK_TAPER = ((-3.1, 1.225), (-2.95, 1.235), (-2.8, 1.296), (-2.65, 1.367), (-2.5, 1.414), (-2.35, 1.446))  # z, half width by then


def _body_points() -> np.ndarray:
    """The fighter's middle stored in the bay (x across, y toward the deck, z aft), as a grid over its box."""
    hx, (y0, y1), (z0, z1) = FURY_BODY
    g = np.stack(np.meshgrid(np.linspace(-hx, hx, 9), np.linspace(-y1, -y0, 9), np.linspace(z0, z1, 15)), axis=-1).reshape(-1, 3)
    return g


def _inside(points: np.ndarray, lo: np.ndarray, hi: np.ndarray, margin: float) -> bool:
    return bool(((points > lo - margin) & (points < hi + margin)).all(axis=1).any())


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
        self.assertLess(hall.TOWER_X[1] + 0.2, FURY_BODY[0], "the towers stand over the fighter's middle, inside its wings")

    def test_a_turning_fighter_clears_the_doors_its_carriage_and_its_neighbours(self) -> None:
        sweep = _sweep()
        reach = cobra.HANG_R + sweep[:, 1]
        # Its bounds' corners: the mesh itself (its nose the lowest point) stays about 1.2 m inside the doors' plane.
        self.assertGreater(cobra.DOOR_R - reach.max(), 0.2, "inside the doors' plane (LaunchFit's turn_floor_m)")
        past_deck = sweep[reach > cobra.DECK_R]
        self.assertTrue((np.abs(past_deck[:, 0]) < cobra.WELL_HALF[0] - 1.0).all(), "past the deck only over the well, across")
        self.assertTrue((np.abs(past_deck[:, 2]) < cobra.WELL_HALF[1] - 1.0).all(), "and along")
        stored = np.array([_stored(c) for c in _corners()])
        for side in (-1.0, 1.0):  # the second wave's fighters on the track either side
            gap = cobra.TRACK_SLOT_M - (np.abs(sweep[:, 2]).max() if side > 0 else np.abs(sweep[:, 2]).max())
            nearest = stored[:, 2].min() if side > 0 else -stored[:, 2].max()
            self.assertGreater(gap + nearest, 1.0, "off the next fighter on the track")
        self.assertGreater(cobra.TRACK_SLOT_M - np.abs(sweep[:, 2]).max() - 3.0, 1.0, "off the next carriage's towers")

    def test_the_tower_hangs_from_the_ceiling_track_over_the_fighter_and_leaves_the_deck_clear(self) -> None:
        lo, hi = hall.carriage().bounds()
        self.assertAlmostEqual(hall.TRACK_Y[0], hall.CEILING_Y + hall.CEILING_BEAM_M, msg="the track on the ceiling's beams")
        self.assertGreater(float(lo[1]) - hall.CEILING_Y, hall.CEILING_BEAM_M, "the trolley under the beams")
        self.assertGreater(hall.TOWER_FOOT_Y - hall.TOWER_TOP_Y, 3.0, "a tall tower under the trolley")
        self.assertGreater(-FURY_BODY[1][1] - hall.TOWER_FOOT_Y, 2.0, "its foot well over the cabin's top")
        self.assertGreater(hall.FLOOR_Y - float(hi[1]), 6.0, "nothing on the deck: it hangs from the track")
        legs = hall.carriage().vertices
        self.assertLess(float(np.abs(legs[legs[:, 1] < hall.TOWER_FOOT_Y - 0.45][:, 0]).max()), FURY_BODY[0], "the tower inside the wings")
        self.assertGreater(-max(top for _, top in WING_TOPS) - hall.TOWER_FOOT_Y, 1.0, "over the wings' tops")
        posts = legs[legs[:, 1] > hall.TOWER_FOOT_Y]
        self.assertGreater(float(posts[:, 2].min()), 1.31 + 0.1, "under it, the posts behind all of the fighter inboard of |x| 2.3 m")
        self.assertGreater(cobra.TRACK_SLOT_M - (float(hi[2]) - float(lo[2])), 13.0, "room between the carriages")

    def test_three_posts_come_down_rigid_from_the_tower_to_the_bearings_clear_of_the_turning_fighter(self) -> None:
        car = hall.carriage().vertices
        py, pz = hall.PIVOT
        posts = car[(np.abs(car[:, 2] - pz) <= 0.3) & (car[:, 1] > hall.TOWER_FOOT_Y + 0.2) & (car[:, 1] < hall.BAR_Y[0] - 0.3)]
        across = np.round(posts[:, 0], 2)
        for x in (0.0, sum(hall.POST_X[1]) / 2.0, -sum(hall.POST_X[1]) / 2.0):
            self.assertTrue(np.any(np.isclose(across, x, atol=0.25)), f"a post at x {x} behind the fighter")
        self.assertGreater(pz - 0.35, FURY_BODY[2][1] + 0.5, "the posts and bearings behind the body")
        self.assertTrue(hall.BAR_Y[0] < py < hall.BAR_Y[1], "the bearing on the arm's crossbar")
        low = car[car[:, 1] > hall.TOWER_FOOT_Y]
        lo, hi = low.min(axis=0), low.max(axis=0)
        self.assertLess(float(hi[1]), hall.BAR_Y[1] + 0.3, "the bearings the posts' lowest point")
        body = _body_points() - (0.0, py, pz)
        for step in range(21):
            turned = body @ _rot_x(0.5 * math.pi * step / 20.0).T + (0.0, py, pz)
            self.assertFalse(_inside(turned, lo, hi, 0.1), f"the fighter turns clear of the still posts at {step / 20.0:.2f}")

    def test_the_arm_bent_90_degrees_grips_the_cockpit_from_behind_and_lets_it_go(self) -> None:
        arm = hall.launch_arm().vertices
        (x_slot, (s_top, s_under)), (x_out, (o_top, o_under)) = hall.FURY_SLOT
        self.assertLessEqual(float(np.abs(arm[:, 0]).max()), hall.BAR_X[1] + 0.1, "nothing of it out over the wings or pods")
        self.assertGreater(float(arm[:, 2].min()), hall.GRIP_Z[1] - 0.1, "nothing of it fore of the jaws")
        py, pz = hall.PIVOT
        self.assertGreater(float(arm[:, 1].min()), hall.BAR_Y[0] - 0.1, "nothing of it over its bars: the posts are the tower's")
        along = arm[arm[:, 2] < pz - 0.5]
        self.assertGreater(pz - 0.5, FURY_BODY[2][1] + 0.5, "its crossbar behind the body")
        self.assertGreater(float(np.abs(along[:, 0]).min()), x_slot, "fore of it only the bars, in the slots beside the body")
        self.assertGreater(float(along[:, 1].min()) - s_top, 0.1, "under the upper wings")
        self.assertGreater(s_under - float(along[:, 1].max()), 0.1, "over the lower ones")
        for side in (1.0, -1.0):
            hinge = np.array([side * hall.JAW_HINGE[0], hall.JAW_HINGE[1], hall.JAW_HINGE[2]])
            jaw = hall.jaw(side).vertices
            closed = jaw + hinge
            self.assertLess(float(closed[:, 2].min()), hall.GRIP_Z[0] + 0.01, "the jaw along the cockpit's side")
            for (x_in, za, zb), (z0, z1, half) in zip(hall.PAD_IN, FURY_FLANK, strict=True):
                self.assertEqual((za, zb), (z0, z1))
                self.assertTrue(0.02 < x_in - half < 0.1, f"its pad squeezes the side at z {z0}")
            self.assertAlmostEqual(float(np.abs(closed[:, 0]).min()), min(p[0] for p in hall.PAD_IN), msg="the pads innermost")
            # It drops open toward the nose about its upright hinge, clear of the cockpit, into the slot outside its bar.
            for k in range(1, 21):
                swung = jaw @ _rot_y(-side * math.radians(hall.JAW_OPEN_DEG) * k / 20.0).T + hinge
                zs, halves = zip(*FLANK_TAPER, strict=True)
                side_at = np.interp(swung[:, 2] + 0.05, zs, halves)
                self.assertGreater(float((np.abs(swung[:, 0]) - side_at).min()), 0.02, f"it swings off the side at {k / 20.0:.2f} open")
            self.assertGreater(float(np.abs(swung[:, 0]).min()), x_out - 0.01, "open, outside its bar")
            self.assertLess(float(swung[:, 2].max()), hall.GRIP_Z[1] + 0.01, "and fore of its hinge")
            self.assertTrue(o_top + 0.1 < float(swung[:, 1].min()) and float(swung[:, 1].max()) < o_under - 0.1, "between the wings")
        reach = py + float(np.hypot(arm[:, 1] - py, arm[:, 2] - pz).max())
        self.assertGreater(hall.FLOOR_Y - reach, 1.0, "its swing stays off the deck")
        self.assertEqual(hall.FURY_POD, fury_spec.FURY_POD, "the Starfury's upper pods")

    def test_a_launching_fighter_fits_the_well_and_clears_the_frame(self) -> None:
        launched = np.array([_turned(c, 1.0) for c in _corners()]) - _turned(np.zeros(3), 1.0) + _aside()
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
        rest = slots + [s - cobra.TRACK_SLOT_M for s in slots]  # the carriages at rest and moved a slot forward
        for z in rest:  # they stand still while their arms turn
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

    def test_the_props_name_each_leaf_bay_carriage_arm_and_jaw(self) -> None:
        kinds = {k.name: k for k in cobra.kinds()}
        groups = cobra.groups("waist", np.zeros(3))
        self.assertEqual({g.kind for g in groups}, set(kinds))
        self.assertEqual(len(kinds), 12 + 4 + 3, "the leaves, the carriage, its arm and jaws, the bay and its two lamp sets")
        per_slot = {hall.CARRIAGE_KIND, hall.ARM_KIND, *hall.JAW_KINDS.values()}
        for g in groups:
            self.assertEqual(len(g.transforms), 48 if g.kind in per_slot else 4, g.kind)
        self.assertFalse(kinds[cobra.leaf_kind(1, 1.0)].interior, "the shut doors' faces are lit as the hull round them")
        self.assertTrue(kinds["cobra_hall"].interior)

    def test_the_hardpoints_follow_the_bay(self) -> None:
        layout = rp.cobra_arm_layout()
        self.assertEqual(layout["door_floor_r"], cobra.DOOR_R)
        self.assertEqual((layout["hang_r"], layout["release_r"], layout["hall"]["ceiling_r"]), (cobra.HANG_R, cobra.RELEASE_R, cobra.CEILING_R))
        self.assertEqual((layout["well_half_m"], layout["slot_pitch_m"]), (list(cobra.WELL_HALF), cobra.TRACK_SLOT_M))
        self.assertNotIn("lower_hall", layout, "no store above or below the first wave")
        self.assertEqual((layout["turn_pivot_m"], layout["jaw_open_deg"]), (list(hall.PIVOT), hall.JAW_OPEN_DEG),
                         "the arm's bearing and its jaws' swing for the game")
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

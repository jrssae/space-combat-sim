"""``core/crossing.py``: how near ahead the shots of guns locked ahead may cross without touching their own hull, on plates whose
answers are worked out by hand, and the shared check that no capital leaves such a gun shooting parallel. The three ships' own
checks are beside their builds (``crossing_checks``)."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.core import crossing
from tools.procgen.core import loadout
from tools.procgen.parts import capital as cp

RADIUS = 1.0


def plate(x0: float, x1: float, z: float, y0: float = -20.0, y1: float = 20.0) -> np.ndarray:
    """An upright plate across the ship at ``z``, from ``x0`` to ``x1``."""
    a, b, c, d = (np.array(p, dtype=float) for p in ((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)))
    return np.array([[a, b, c], [a, c, d]])


def gun(name: str = "g", x: float = 100.0, z: float = 0.0, **more: object) -> dict:
    return {"name": name, "kind": cp.TURRET, "weapon": "brakiri_pulse_laser_heavy", "position": [x, 0.0, z], "forward": [0.0, 0.0, -1.0],
            "up": [0.0, 1.0, 0.0], "traverse_deg": 0.0, "barrels": 1, crossing.OPT_IN: True, **more}


class Sweep(unittest.TestCase):
    def test_a_shot_turns_until_its_edge_meets_the_plates_corner(self) -> None:
        # The plate's near corner is 40 m inward and 200 m ahead: its bearing, less what the shot's own radius takes.
        want = math.atan2(40.0, 200.0) - math.asin(RADIUS / math.hypot(40.0, 200.0))
        for x, wall in ((100.0, plate(0.0, 60.0, -200.0)), (-100.0, plate(-60.0, 0.0, -200.0))):
            self.assertAlmostEqual(crossing.widest_turn(np.array([x, 0.0, 0.0]), RADIUS, 0.0, wall), want, places=9)

    def test_the_spread_narrows_the_turn_by_its_own_angle(self) -> None:
        muzzle, wall = np.array([100.0, 0.0, 0.0]), plate(0.0, 60.0, -200.0)
        still = crossing.widest_turn(muzzle, RADIUS, 0.0, wall)
        self.assertAlmostEqual(crossing.widest_turn(muzzle, RADIUS, 0.02, wall), still - 0.02, delta=1e-3)

    def test_a_plate_above_astern_or_outboard_does_not_count(self) -> None:
        muzzle = np.array([100.0, 0.0, 0.0])
        for free in (plate(0.0, 60.0, -200.0, 1.5, 20.0), plate(0.0, 60.0, 50.0), plate(110.0, 200.0, -200.0)):
            self.assertAlmostEqual(crossing.widest_turn(muzzle, RADIUS, 0.0, free), 0.5 * math.pi)
        self.assertLess(crossing.widest_turn(muzzle, RADIUS, 0.0, plate(0.0, 60.0, -200.0, 0.5, 20.0)), 0.5, "half a meter up it is in the way")

    def test_a_plate_right_ahead_is_an_error(self) -> None:
        wall = plate(90.0, 110.0, -200.0)
        self.assertLess(crossing.widest_turn(np.array([100.0, 0.0, 0.0]), RADIUS, 0.0, wall), 0.0)
        with self.assertRaisesRegex(ValueError, "straight ahead"):
            crossing.nearest_crossing(gun(), wall)

    def test_a_beam_thicker_than_its_slanted_lens_is_deep_is_clear_of_the_lens_alone(self) -> None:
        # A lens 12 m wide lies slanted: its upper edge stands 4.5 m ahead of its middle, 2 m over the line of a beam 9 m thick.
        beam = {**gun("beam"), "kind": cp.BEAM, "weapon": "ea_particle_cannon_heavy", "aperture_m": 12.0}
        self.assertEqual(crossing.clear_m(beam), 6.0)
        self.assertEqual(crossing.clear_m(gun(aperture_m=12.0)), crossing.MUZZLE_CLEAR_M, "a gun's barrel has no lens")
        crossing.nearest_crossing(beam, plate(90.0, 110.0, -4.5, 2.0, 6.0))
        with self.assertRaisesRegex(ValueError, "straight ahead"):
            crossing.nearest_crossing(beam, plate(90.0, 110.0, -7.0, 2.0, 6.0))

    def test_a_rotating_piece_counts_at_every_angle(self) -> None:
        # A bar that stands upright at rest reaches the guns' height only when it lies level.
        bar = plate(-1.0, 1.0, -200.0, 10.0, 60.0)
        muzzle = np.array([100.0, 0.0, 0.0])
        self.assertAlmostEqual(crossing.widest_turn(muzzle, RADIUS, 0.0, bar), 0.5 * math.pi, msg="at rest it is out of the way")
        turning = [(crossing.spun(bar, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0)), (0.0, 0.0, 0.0))]
        reach = math.hypot(1.0, 60.0)
        want = math.atan2(100.0 - reach, 200.0) - math.asin(RADIUS / math.hypot(100.0 - reach, 200.0))
        self.assertAlmostEqual(crossing.widest_turn(muzzle, RADIUS, 0.0, np.zeros((0, 3, 3)), turning), want, places=9)
        with self.assertRaises(ValueError):
            crossing.spun(bar, (0.0, 0.0, 0.0), (0.0, 1.0, 0.0))

    def test_the_whole_ship_shares_the_furthest_crossing_and_never_behind_the_bow(self) -> None:
        wall = plate(0.0, 60.0, -200.0)
        guns = [gun("near", 100.0), gun("inner", 70.0), gun("free", -100.0), {**gun("own_aim"), crossing.OPT_IN: False}]
        own = crossing.fill(guns, wall)
        self.assertEqual(sorted(own), ["free", "inner", "near"])
        self.assertGreater(own["inner"], own["near"], "nearer the plate's edge it may turn less")
        self.assertEqual({w[crossing.NEAREST] for w in guns[:3]}, {float(math.ceil(own["inner"]))})
        self.assertNotIn(crossing.NEAREST, guns[3])
        far = [gun("free", -100.0)]
        crossing.fill(far, np.concatenate([wall, plate(0.0, 5.0, -900.0, 30.0, 40.0)]))
        self.assertEqual(far[0][crossing.NEAREST], 900.0, "the bow itself")

    def test_each_barrel_of_a_pair_is_swept(self) -> None:
        pair = gun("pair", barrels=2, spread_m=8.0)
        self.assertEqual(sorted(m[0] for m in crossing.muzzles(pair)), [96.0, 104.0])
        wall = plate(0.0, 60.0, -200.0)
        self.assertGreater(crossing.nearest_crossing(pair, wall), crossing.nearest_crossing(gun(), wall), "the inner barrel is nearer the plate")

    def test_every_barrel_of_a_beam_that_leaves_several_is_swept(self) -> None:
        beam = {**gun("beam"), "kind": cp.BEAM, "more_tips": [[90.0, 5.0, 0.0], [70.0, 0.0, 0.0]]}
        self.assertEqual(sorted(m[0] for m in crossing.muzzles(beam)), [70.0, 90.0, 100.0])


class OptIn(unittest.TestCase):
    def test_a_locked_mount_loses_its_swing_and_opts_in(self) -> None:
        at = dict(position=np.array([90.0, 0.0, 0.0]), forward=np.array([0.0, 0.0, -1.0]), up=np.array([0.0, 1.0, 0.0]))
        beam = crossing.locked_ahead(cp.Hardpoint("b", cp.BEAM, **at, params={"weapon": "ea_sweep_beam", "arc_deg": 90.0}))
        self.assertEqual((beam.params["arc_deg"], beam.params[crossing.OPT_IN]), (0.0, True))
        turret = crossing.locked_ahead(cp.Hardpoint("t", cp.TURRET, **at, params={"weapon": "ea_pulse_medium"}))
        self.assertEqual((turret.params["traverse_deg"], turret.params["elevation_deg"]), (0.0, [0.0, 0.0]))
        with self.assertRaises(ValueError):
            crossing.locked_ahead(cp.Hardpoint("m", cp.MISSILE, **at, params={}))

    def test_a_gun_or_beam_locked_ahead_off_the_middle_line_must_opt_in(self) -> None:
        still = {**gun("still"), crossing.OPT_IN: False}
        beam = {**still, "name": "beam", "kind": cp.BEAM, "weapon": "ea_sweep_beam", "arc_deg": 0.0}
        found = crossing.not_crossing("some_hull", [still, beam])
        self.assertEqual(len(found), 2, found)
        right = [gun(), {**still, "position": [0.0, 5.0, 0.0]}, {**still, "traverse_deg": 15.0}, {**still, "forward": [0.0, 0.0, 1.0]},
                 {**beam, "arc_deg": 90.0}, {**still, "kind": cp.MISSILE}]
        self.assertEqual(crossing.not_crossing("some_hull", right), [])

    def test_the_exemptions_are_named_ships_and_weapons_with_a_reason(self) -> None:
        data = loadout.read()
        for (hull_id, weapon), why in crossing.EXEMPT.items():
            self.assertIn(weapon, data["hulls"][hull_id]["weapons"], "an exemption for a gun the ship no longer carries")
            self.assertGreater(len(why), 20)
        plasma = {**gun("bow"), crossing.OPT_IN: False, "weapon": "ea_plasma_heavy", "traverse_deg": 0.0}
        self.assertEqual(crossing.not_crossing("ea_hyperion", [plasma]), [])
        self.assertEqual(len(crossing.not_crossing("ea_omega", [plasma])), 1)

    def test_a_shots_width_is_the_games(self) -> None:
        radius, spread = crossing.shot_width("ea_pulse_medium")
        self.assertAlmostEqual(radius, 0.8)
        self.assertAlmostEqual(math.degrees(spread), 1.5)
        self.assertGreater(crossing.shot_width("ea_sweep_beam")[0], 0.0)


class CrossingAtAPoint(unittest.TestCase):
    def test_a_gun_high_on_a_corner_is_swept_along_its_slanted_line(self) -> None:
        corner = {**gun(), "position": [60.0, 80.0, 0.0], "barrel_m": 0.0, crossing.AT_POINT: True}
        # A plate 200 m ahead round the slanted line's own place there, 40 m short of the bow's line, and the same plate level with the gun.
        slanted, level = (plate(30.0, 40.0, -200.0, half, 5.0) + np.array([0.0, up, 0.0]) for half, up in ((2.0, 24.0), (2.0, 80.0)))
        self.assertGreater(crossing.nearest_crossing(corner, slanted + np.array([-12.0, 0.0, 0.0])), 300.0, "in its way")
        self.assertLess(crossing.nearest_crossing(corner, level), 1.0, "it turns down, away from this one")

    def test_the_mount_says_so(self) -> None:
        h = cp.Hardpoint("a", cp.TURRET, (1.0, 2.0, 3.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"weapon": "ea_plasma_heavy"})
        self.assertTrue(crossing.locked_ahead(h, at_point=True).params[crossing.AT_POINT])
        self.assertNotIn(crossing.AT_POINT, crossing.locked_ahead(h).params)


if __name__ == "__main__":
    unittest.main()

"""The station is solid to the eye (M7): no line of sight through its hull, its halls closed behind their doors, and the faces
inside its halls and bays told apart so the game keeps the sun off them."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.parts import station as st
from tools.procgen.parts import station_detail as sd
from tools.procgen.parts import station_layouts as sl
from tools.procgen.parts import station_props as sp
from tools.procgen.styles.earth_alliance_station import EARTH_ALLIANCE_STATION as STYLE
from tools.procgen.tests.coplanar_checks import mesh_triangles
from tools.procgen.tests.sealed_checks import escapes, see_through, sphere_directions

MATERIALS = STYLE.materials
LENGTH_M = 8000.0  # the 8 km station, bow at z 0


def arm_with_closed_doors() -> np.ndarray:
    """One Cobra arm on top of the drum (+y) with its lit sills and its twelve leaves shut."""
    floor = st.ARM_HATCH[4] - st.DOOR_DEPTH
    tris = [mesh_triangles(st.arm_mesh(MATERIALS["drum_grey"])), mesh_triangles(st.door_glow(MATERIALS["bay_light"]))]
    for number, centre in enumerate(st.launch_door_centres(), start=1):
        for side in (1.0, -1.0):
            tris.append(mesh_triangles(sp.door_leaf(number, side)) + np.array([st.LAUNCH_STRIP_X, floor, centre]))
    return np.concatenate(tris)


class HallTests(unittest.TestCase):
    def test_no_line_of_sight_leaves_a_launch_hall_with_its_doors_closed(self) -> None:
        tris = arm_with_closed_doors()
        directions = sphere_directions(400)
        _, _, z0, z1 = st.LAUNCH_HALL
        floor = st.ARM_HATCH[4] - st.DOOR_DEPTH
        upper_y, lower_y = 0.5 * (st.HALL_UPPER_R + floor), 0.5 * (st.HALL_CEILING_R + st.HALL_UPPER_R)
        centres = st.launch_door_centres()
        eyes = [(x, upper_y, z) for z in (z0 + 3.0, centres[0], 0.5 * (centres[2] + centres[3]), centres[5], z1 - 3.0) for x in (-15.0, 0.0, 15.0)]
        eyes += [(x, lower_y, z) for z in (centres[1], centres[4]) for x in (-35.0, 0.0, 35.0)]
        for eye in eyes:
            out = escapes(tris, np.array(eye), directions)
            self.assertFalse(out.any(), f"from {eye}: {int(out.sum())} rays reach space, e.g. toward {np.round(directions[out][:3], 2).tolist()}")

    def test_an_open_door_is_the_way_out(self) -> None:
        tris = np.concatenate([mesh_triangles(st.arm_mesh(MATERIALS["drum_grey"])), mesh_triangles(st.door_glow(MATERIALS["bay_light"]))])
        eye = np.array([0.0, st.ARM_HATCH[4] - st.DOOR_DEPTH - 6.0, st.launch_door_centres()[2]])
        self.assertTrue(escapes(tris, eye, np.array([[0.0, 1.0, 0.0]]))[0], "straight out through the door's hole, its leaves away")

    def test_the_leaves_mesh_on_their_sawtooth_and_the_sills_reach_under_them(self) -> None:
        dx, dz = st.LAUNCH_DOOR_HALF
        right, left = sp.door_leaf(1, 1.0), sp.door_leaf(1, -1.0)
        self.assertAlmostEqual(float(right.bounds()[0][0]), -0.5 * sp.TOOTH_DEPTH, msg="its teeth reach past the door's middle")
        self.assertAlmostEqual(float(left.bounds()[1][0]), 0.5 * sp.TOOTH_DEPTH)
        # Tooth into gap: every point of the door lies under one leaf's face, never both and never neither.
        def covers(mesh, points: np.ndarray) -> np.ndarray:
            tris = mesh_triangles(mesh)
            top = tris[np.abs(tris[:, :, 1] - sp.LEAF_FACE[1]).max(axis=1) < 1e-9][:, :, [0, 2]]
            a, b, c = top[:, 0][None], top[:, 1][None], top[:, 2][None]
            q = points[:, None, :]
            def edge(u: np.ndarray, v: np.ndarray) -> np.ndarray:
                return (v[..., 0] - u[..., 0]) * (q[..., 1] - u[..., 1]) - (v[..., 1] - u[..., 1]) * (q[..., 0] - u[..., 0])
            e = np.stack([edge(a, b), edge(b, c), edge(c, a)])
            return ((e > 1e-9).all(axis=0) | (e < -1e-9).all(axis=0)).sum(axis=1)
        rng = np.random.default_rng(3)
        points = rng.uniform([-sp.LEAF_OUTER, -sp.LEAF_HALF], [sp.LEAF_OUTER, sp.LEAF_HALF], size=(4000, 2))
        hits = covers(right, points) + covers(left, points)
        self.assertEqual(int((hits != 1).sum()), 0, "a hole or an overlap between the leaves")
        line = np.asarray(sp.seam_line())
        self.assertEqual(len([1 for a, b in zip(line[:-1], line[1:], strict=True) if a[1] == b[1] == -0.5 * sp.TOOTH_DEPTH]), 3,
                         "three flat-tipped teeth on the starboard leaf")
        self.assertLess(dx - st.DOOR_SILL_M, float(right.bounds()[1][0]) - 0.2, "the sill reaches in under the leaf's outer edge")
        self.assertLess(dz - st.DOOR_SILL_M, float(right.bounds()[1][2]) - 0.2)

    def test_slid_open_the_leaves_are_out_of_the_well(self) -> None:
        dx = st.LAUNCH_DOOR_HALF[0]
        for side in (1.0, -1.0):
            lo, hi = sp.door_leaf(3, side).bounds()
            inner = (lo[0] if side > 0 else -hi[0]) + sp.LEAF_TRAVEL  # its tooth tips' distance from the door's middle, open
            self.assertGreater(inner, dx, "nothing of an open leaf shows in the well")
            self.assertLess(inner, dx + 0.5, "and it slides no farther than that takes")
        # Slid back, the leaves leave the hall open to space through the door's hole, and closed they do not.
        floor = st.ARM_HATCH[4] - st.DOOR_DEPTH
        centre = st.launch_door_centres()[2]
        arm = [mesh_triangles(st.arm_mesh(MATERIALS["drum_grey"])), mesh_triangles(st.door_glow(MATERIALS["bay_light"]))]
        eye, out = np.array([3.0, floor - 6.0, centre + 2.0]), np.array([[0.0, 1.0, 0.0]])
        for travel, open_ in ((0.0, False), (sp.LEAF_TRAVEL, True)):
            leaves = [mesh_triangles(sp.door_leaf(3, side)) + np.array([st.LAUNCH_STRIP_X + side * travel, floor, centre]) for side in (1.0, -1.0)]
            self.assertEqual(bool(escapes(np.concatenate(arm + leaves), eye, out)[0]), open_)


class BayTests(unittest.TestCase):
    """The two open bays: their mouths are the only way out."""

    def _only_through(self, tris: np.ndarray, eye: np.ndarray, mouth_z: float, inside) -> None:
        directions = sphere_directions(1500)
        out = directions[escapes(tris, eye, directions)]
        self.assertGreater(len(out), 0, "the mouth is open")
        for d in out:
            self.assertLess(d[2], 0.0, f"{d}: out of the back")
            s = (mouth_z - eye[2]) / d[2]
            self.assertTrue(inside(eye[0] + s * d[0], eye[1] + s * d[1]), f"{np.round(d, 3)}: not through the mouth")

    def test_the_main_docking_bay_opens_only_at_its_mouth(self) -> None:
        # From the black void behind the doors (open: they are props) and from inside the mouth, only the mouth looks out (M7-T25).
        tris = np.concatenate([mesh_triangles(s.mesh) for s in st.drum_shapes(MATERIALS)])
        outline = sd.opening()
        for eye in ((0.0, 0.0, 600.0), (30.0, -15.0, 630.0), (20.0, -10.0, 520.0)):
            self._only_through(tris, np.array(eye), sd.FACE_Z, lambda x, y: sd.contains(outline, x, y))

    def test_the_cargo_bay_opens_only_at_its_throat(self) -> None:
        tris = np.concatenate([mesh_triangles(s.mesh) for s in st.frame_shapes(MATERIALS)])
        (hx, _), (y0, y1) = sd.ZG_THROAT, sd.ZG_THROAT_Y
        for eye in ((0.0, sd.ZG_CENTRE_Y, 470.0), (30.0, 345.0, 480.0)):
            self._only_through(tris, np.array(eye), sd.ZG_FRONT_Z, lambda x, y: abs(x) < hx and y0 < y < y1)


class HullTests(unittest.TestCase):
    """The sun showed through the drum (M7): rings left open where two of its shells met, slits through the hollow hull."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.tris = np.concatenate([mesh_triangles(s.mesh) for s in st.drum_shapes(MATERIALS) + st.frame_shapes(MATERIALS)])

    def test_the_drums_shells_end_in_flanges_onto_each_other(self) -> None:
        profiles = (st.SPHERE_PROFILE, st.BODY_PROFILE, st.FWD_BAND_PROFILE, st.GREEN_PROFILE, st.AFT_BAND_PROFILE)
        for a, b in zip(profiles[:-1], profiles[1:], strict=True):
            end = st.sealed_profile(a, None, b)[-1]
            start = st.sealed_profile(b, a)[0]
            self.assertEqual(end[0], b[0][0])
            self.assertLessEqual(end[1], min(a[-1][1], b[0][1]) - st.SHELL_FLANGE_M + 1e-9)
            self.assertEqual(start, end, "the two flanges cover the same ring, back to back")
        with self.assertRaises(ValueError):
            st.sealed_profile([(0.0, 5.0), (10.0, 5.0)], None, [(11.0, 5.0), (20.0, 5.0)])

    def test_no_line_passes_through_a_joint_between_the_drums_shells(self) -> None:
        rng = np.random.default_rng(7)
        origins, directions = [], []
        for z, r in ((945.0, 192.0), (1692.0, 330.0), (2348.0, 332.0), (4782.0, 334.0)):
            for _ in range(250):
                turn = rng.uniform(0.0, 2.0 * np.pi)
                through = np.array([np.cos(turn) * (r + rng.uniform(-3.0, 3.0)), np.sin(turn) * (r + rng.uniform(-3.0, 3.0)), z])
                d = rng.normal(size=3)
                d /= np.linalg.norm(d)
                origins.append(through - d * 20_000.0)
                directions.append(d)
        leaks = see_through(self.tris, np.array(origins), np.array(directions))
        self.assertEqual(int(leaks.sum()), 0, f"lines through the hull: toward {np.round(np.array(directions)[leaks][:3], 2).tolist()}")

    def test_no_line_passes_through_the_station(self) -> None:
        rng = np.random.default_rng(11)
        origins, directions = [], []
        for _ in range(1500):
            through = np.array([rng.uniform(-900.0, 900.0), rng.uniform(-900.0, 900.0), rng.uniform(0.0, LENGTH_M)])
            d = rng.normal(size=3)
            d /= np.linalg.norm(d)
            origins.append(through - d * 20_000.0)
            directions.append(d)
        leaks = see_through(self.tris, np.array(origins), np.array(directions))
        self.assertEqual(int(leaks.sum()), 0, f"lines through the hull: toward {np.round(np.array(directions)[leaks][:3], 2).tolist()}")


class InteriorTests(unittest.TestCase):
    """Which faces the game draws out of the sun's light."""

    def _flags(self, points: list[tuple[float, float, float]], normals: list[tuple[float, float, float]], frame: bool = False) -> list[bool]:
        test = sl.frame_interior if frame else sl.drum_interior
        return [bool(v) for v in test(np.array(points, dtype=float), np.array(normals, dtype=float))]

    def test_the_halls_wells_and_sills_are_inside_and_the_deck_is_not(self) -> None:
        top = st.ARM_HATCH[4]
        floor = top - st.DOOR_DEPTH
        z = st.launch_door_centres()[2]
        between = 0.5 * (st.launch_door_centres()[2] + st.launch_door_centres()[3])
        up, side = (0.0, 1.0, 0.0), (-1.0, 0.0, 0.0)
        flags = self._flags([
            (20.0, 0.5 * (st.HALL_UPPER_R + floor), z),  # the upper hall's wall
            (st.HALL_LOWER_HALF, 0.5 * (st.HALL_CEILING_R + st.HALL_UPPER_R), z),  # the lower hall's wall
            (st.LAUNCH_DOOR_HALF[0], floor + 2.0, z),  # a well's wall
            (st.LAUNCH_DOOR_HALF[0] - 0.4, floor + st.DOOR_GLOW_TOP_M, z),  # a sill's top
            (0.0, top, between),  # the deck between two doors
            (30.0, top - 3.0, z),  # the arm's chamfer outside
            (0.0, 0.5 * (st.HALL_UPPER_R + floor), st.LAUNCH_HALL[2]),  # the hall's fore end wall
        ], [side, side, side, up, up, (0.7, 0.7, 0.0), (0.0, 0.0, 1.0)])
        self.assertEqual(flags, [True, True, True, True, False, False, True])

    def test_every_arm_is_told_the_same(self) -> None:
        floor = st.ARM_HATCH[4] - st.DOOR_DEPTH
        r, z = 0.5 * (st.HALL_UPPER_R + floor), st.launch_door_centres()[0]
        points = [(0.0, r, z), (r, 0.0, z), (0.0, -r, z), (-r, 0.0, z)]
        self.assertEqual(self._flags(points, [(0.0, 0.0, 1.0)] * 4), [True] * 4)

    def test_the_docking_bay_is_inside_from_its_mouth_to_the_void(self) -> None:
        hw, hh = sd.opening_half()
        vx, _ = sd.VOID_HALF
        flags = self._flags([(0.0, hh + sd.RECESS_M, 520.0), (0.0, 0.0, sd.VOID_BACK_Z), (vx, 0.0, 600.0), (60.0, 40.0, sd.FACE_Z),
                             (0.0, 300.0, 600.0)],
                            [(0.0, -1.0, 0.0), (0.0, 0.0, -1.0), (-1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)])
        self.assertEqual(flags, [True, True, True, False, False],
                         "the mouth's wall, the void's back and side, the block's face outside, the sphere's skin")

    def test_the_cargo_bay_is_inside_behind_its_throat(self) -> None:
        flags = self._flags([(sd.ZG_HALF_X, sd.ZG_CENTRE_Y, 470.0), (0.0, sd.ZG_THROAT_Y[0], 430.0), (0.0, sd.ZG_CENTRE_Y + 60.0, sd.ZG_FRONT_Z),
                             (0.0, 480.0, 470.0)],
                            [(-1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)], frame=True)
        self.assertEqual(flags, [True, True, False, False], "the compartment's wall, the throat's floor, the spine's front, its top")

    def test_the_leaves_and_gantries_are_inside_and_the_clamps_on_the_deck_are_not(self) -> None:
        inside = {k.name: k.interior for k in sp.kinds()}
        self.assertTrue(all(v for name, v in inside.items() if name != "clamp"))
        self.assertFalse(inside["clamp"])


if __name__ == "__main__":
    unittest.main()

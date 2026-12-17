"""The reference Babylon 5's cargo bay doors: where they stand in the bay's room, the room behind them, the leaves closing it shut
and clearing it open, and, on a machine with the model, the open leaves inside the hull (``parts/station_ref_cargo_doors``)."""

from __future__ import annotations

import functools
import unittest

import numpy as np

from tools.procgen.assets import babylon5_station_ref as station
from tools.procgen.core.fbx import read_meshes
from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_cargo_doors as cargo
from tools.procgen.parts import station_ref_collision as rc
from tools.procgen.parts import station_ref_docking as dock
from tools.procgen.parts import station_ref_points as rp
from tools.procgen.parts.station_hardpoints import Frames

HERE = Frames(np.zeros(3), np.zeros(3))
TILE = dock.WallTile((0.25, 0.5), (0.01 / 145.4, 0.0), (0.0, 0.01 / 120.7), 120.7, 145.4)
# The longest cargo block a cargo vessel carries (the Saturn 4 and 8 transports' pod blocks), and a cargo pod's reach past its
# face (``CargoFerryPlan.CREW_REACH_M``), m.
LONGEST_BLOCK_M = 94.8
CREW_REACH_M = 6.85


def _seam(x: float) -> float:
    line = dock.seam_line(cargo.SPEC)
    return float(np.interp(x, [p[0] for p in line], [p[1] for p in line]))


@functools.cache
def _bow_triangles() -> np.ndarray:
    """The frame's triangles round the cargo bay, in the station frame."""
    model = read_meshes(station.MODEL_FILE)
    tris = np.concatenate([ref.to_station(model[o].positions) for o in ref.FRAME_OBJECTS])
    c = tris.mean(axis=1)
    return tris[(c[:, 2] > 1100.0) & (c[:, 2] < 1450.0) & (np.abs(c[:, 0]) < 600.0) & (c[:, 1] > 500.0) & (c[:, 1] < 1200.0)]


def _hits(tris: np.ndarray, origin: tuple[float, float, float], direction: tuple[float, float, float]) -> np.ndarray:
    """How far along the ray each triangle it crosses lies, nearest first."""
    o, d = np.asarray(origin, dtype=float), np.asarray(direction, dtype=float)
    v0, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(d, e2)
    det = (e1 * p).sum(axis=1)
    ok = np.abs(det) > 1e-9
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = o - v0
    u = (s * p).sum(axis=1) * inv
    q = np.cross(s, e1)
    v = (q * d).sum(axis=1) * inv
    t = (e2 * q).sum(axis=1) * inv
    return np.sort(t[ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0)])


class StationRefCargoDoorsTest(unittest.TestCase):
    def test_the_doors_stand_in_the_room_past_the_throat(self) -> None:
        self.assertGreater(cargo.DOORS_Z, cargo.ROOM_Z[0] + 100.0, "a hundred metres of the room ahead of them read as the bay")
        self.assertGreater(cargo.DOORS_Z, rc.CARGO_Z[0])
        self.assertLess(cargo.DOORS_Z, cargo.BACK_WALL_Z)
        self.assertAlmostEqual(cargo.BACK_WALL_Z, rc.CARGO_Z[1], delta=1.0)

    def test_the_room_behind_them_holds_the_longest_block_with_its_pods(self) -> None:
        behind = cargo.BACK_WALL_Z - cargo.DOORS_Z
        self.assertGreaterEqual(behind, LONGEST_BLOCK_M + 2.0 * CREW_REACH_M + 2.0 * (dock.LEAF_HALF_Z + cargo.SPEC.relief) + 10.0)

    def test_the_hardpoints_name_the_doors_and_the_pods_enter_behind_them(self) -> None:
        bay = rp.cargo_bay(HERE)
        plane = bay["cargo_bay_doors"]
        self.assertAlmostEqual(plane[2], cargo.DOORS_Z, places=3)
        self.assertAlmostEqual(plane[1], rp.CARGO_MID_Y, places=3)
        self.assertEqual(bay["cargo_bay_doors_open_m"], round(cargo.OPEN_M, 3))
        self.assertEqual(bay["cargo_bay_doors_across"], [1.0, 0.0, 0.0])
        self.assertGreater(bay["cargo_bay_entry"][2], cargo.DOORS_Z + 50.0, "the pods leave the world behind the doors")
        self.assertGreater(bay["cargo_bay_clear_max"][2], cargo.DOORS_Z)
        self.assertLess(bay["cargo_bay_clear_min"][2], cargo.DOORS_Z)

    def test_the_shut_leaves_close_the_room_and_their_edges_lie_in_its_walls(self) -> None:
        spec = cargo.SPEC
        self.assertGreaterEqual(spec.half_x, 0.5 * (cargo.ROOM_Y[1] - cargo.ROOM_Y[0]) + 5.0, "into the floor and the roof")
        self.assertGreaterEqual(spec.far, cargo.ROOM_HALF_X + 5.0, "into the side wall")
        # The room's cross-section in the leaves' frame: along the seam (down) and out from it (to starboard).
        for along in np.linspace(-spec.half_x, spec.half_x, 121):
            y = cargo.SEAM_Y - float(along)
            seam = _seam(float(along))
            self.assertLessEqual(abs(seam), 0.5 * spec.tooth_depth + 1e-9)
            if not cargo.ROOM_Y[0] <= y <= cargo.ROOM_Y[1]:
                continue
            for out in np.linspace(-cargo.ROOM_HALF_X, cargo.ROOM_HALF_X, 73):
                self.assertTrue(seam <= out <= spec.far or -spec.far <= out <= seam, (along, out))

    def test_open_leaves_clear_the_room_and_stay_inside_the_side_hull(self) -> None:
        amp = 0.5 * cargo.SPEC.tooth_depth
        self.assertGreaterEqual(cargo.OPEN_M - amp, cargo.ROOM_HALF_X + 0.5, "the teeth inside the wall")
        self.assertLessEqual(cargo.OPEN_M + cargo.SPEC.far, cargo.SIDE_HULL_X - 20.0, "the far edge well inside the hull")

    def test_the_leaves_lie_across_the_room_on_the_doors_plane(self) -> None:
        shift = np.array([0.0, 0.0, 1310.0])
        for starboard in (True, False):
            mesh = dock.leaf(starboard, TILE, cargo.placed(shift), cargo.SPEC)
            v = mesh.vertices + shift
            self.assertLessEqual(float(np.abs(v[:, 2] - cargo.DOORS_Z).max()), cargo.SPEC.half_z + cargo.SPEC.relief + 1e-6)
            side = 1.0 if starboard else -1.0
            self.assertGreaterEqual(float((v[:, 0] * side).min()), -0.5 * cargo.SPEC.tooth_depth - 1e-6, "from the seam")
            self.assertAlmostEqual(float((v[:, 0] * side).max()), cargo.SPEC.far, places=4)
            self.assertAlmostEqual(float(v[:, 1].min()), cargo.SEAM_Y - cargo.SPEC.half_x, places=4)
            self.assertAlmostEqual(float(v[:, 1].max()), cargo.SEAM_Y + cargo.SPEC.half_x, places=4)

    def test_the_leaves_wear_the_side_walls_drawn_as_hull(self) -> None:
        kinds = cargo.kinds(TILE, np.zeros(3))
        self.assertEqual([k.name for k in kinds], ["cargo_door_leaf_starboard", "cargo_door_leaf_port"])
        for k in kinds:
            self.assertTrue(k.hull_surface and k.interior)
            self.assertEqual(k.near_m, cargo.LEAF_RANGE_M)
        groups = cargo.groups("bow_ring")
        self.assertEqual([g.kind for g in groups], [k.name for k in kinds])

    def test_the_leaves_keep_the_docking_seam_but_no_grid_of_plates(self) -> None:
        """Every face of a leaf lies in its middle (the groove's foot), on a face or on the lip: no plate stands proud of it."""
        shift = np.zeros(3)
        mesh = dock.leaf(True, TILE, cargo.placed(shift), cargo.SPEC)
        depth = np.abs(mesh.vertices[:, 2] - cargo.DOORS_Z)
        levels = {0.0, cargo.SPEC.half_z, cargo.SPEC.half_z + cargo.SPEC.lip_rise}
        self.assertTrue(all(min(abs(d - lv) for lv in levels) < 1e-6 for d in depth))
        self.assertTrue((np.abs(depth - (cargo.SPEC.half_z + cargo.SPEC.lip_rise)) < 1e-6).any(), "the lip beside the seam")

    def test_the_side_wall_is_read_as_one_flat_map_at_its_own_scale(self) -> None:
        # The starboard wall facing into the room (-x), u along z and v up the wall.
        tris, uvs = [], []
        for z0, z1 in ((1131.0, 1300.0), (1300.0, 1420.5)):
            for y0, y1 in ((798.2, 830.0), (830.0, 859.0)):
                for tri in ([(z0, y0), (z1, y0), (z1, y1)], [(z0, y0), (z1, y1), (z0, y1)]):
                    tris.append([[cargo.ROOM_HALF_X, y, z] for z, y in tri])
                    uvs.append([[0.13 + 1.8e-5 * (z - 1131.0), 0.03 + 8.0e-5 * (y - 798.2)] for z, y in tri])
        tris_a, uvs_a = np.asarray(tris), np.asarray(uvs)
        n = np.cross(tris_a[:, 1] - tris_a[:, 0], tris_a[:, 2] - tris_a[:, 0])
        flip = n[:, 0] > 0.0
        tris_a[flip] = tris_a[flip][:, ::-1]
        uvs_a[flip] = uvs_a[flip][:, ::-1]
        tile = cargo.side_wall_tile(tris_a, uvs_a)
        self.assertAlmostEqual(tile.width, 859.0 - 798.2, places=3)
        self.assertAlmostEqual(tile.height, 1420.5 - 1131.0, places=3)
        # A point on a leaf at the wall's height takes the wall's paint there, its distance out from the seam as metres aft.
        along, out = cargo.SEAM_Y - 820.0, 50.0
        u, v = tile.uv(along - tile.left, out - tile.bottom)
        self.assertAlmostEqual(u, 0.13 + 1.8e-5 * 50.0, places=6)
        self.assertAlmostEqual(v, 0.03 + 8.0e-5 * (820.0 - 798.2), places=6)


@unittest.skipIf(station.missing(), station.missing() or "")
class StationRefCargoDoorsModelTest(unittest.TestCase):
    """Against the model's own faces."""

    def test_the_room_is_where_the_doors_take_it_to_be(self) -> None:
        tris = _bow_triangles()
        for z in (cargo.DOORS_Z - 100.0, cargo.DOORS_Z, cargo.DOORS_Z + 150.0):
            self.assertAlmostEqual(float(_hits(tris, (0.0, cargo.SEAM_Y, z), (1.0, 0.0, 0.0))[0]), cargo.ROOM_HALF_X, delta=0.5)
            self.assertAlmostEqual(float(_hits(tris, (0.0, cargo.SEAM_Y, z), (-1.0, 0.0, 0.0))[0]), cargo.ROOM_HALF_X, delta=0.5)
            self.assertAlmostEqual(cargo.SEAM_Y + float(_hits(tris, (0.0, cargo.SEAM_Y, z), (0.0, 1.0, 0.0))[0]), cargo.ROOM_Y[1], delta=0.5)
            self.assertAlmostEqual(cargo.SEAM_Y - float(_hits(tris, (0.0, cargo.SEAM_Y, z), (0.0, -1.0, 0.0))[0]), cargo.ROOM_Y[0], delta=0.5)
        self.assertAlmostEqual(float(_hits(tris, (0.0, cargo.SEAM_Y, cargo.DOORS_Z), (0.0, 0.0, 1.0))[0]),
                               cargo.BACK_WALL_Z - cargo.DOORS_Z, delta=0.5)

    def test_open_leaves_stay_inside_the_hull(self) -> None:
        """An open leaf spans out from ``OPEN_M`` past the seam to ``OPEN_M`` past its far edge: the hull's outermost skin lies past it
        beside the room and over and under it everywhere along it."""
        tris = _bow_triangles()
        spec, half_t = cargo.SPEC, cargo.SPEC.half_z + cargo.SPEC.relief
        reach = cargo.OPEN_M + spec.far
        top, bottom = cargo.SEAM_Y + spec.half_x, cargo.SEAM_Y - spec.half_x
        for side in (1.0, -1.0):
            for z in (cargo.DOORS_Z - half_t, cargo.DOORS_Z + half_t):
                for y in np.linspace(bottom, top, 9):
                    beside = _hits(tris, (0.0, float(y), z), (side, 0.0, 0.0))
                    self.assertGreater(float(beside[-1]), reach + 5.0, (side, y, z))
                for x in np.linspace(cargo.OPEN_M - 0.5 * spec.tooth_depth, reach, 9):
                    up = _hits(tris, (side * float(x), cargo.SEAM_Y, z), (0.0, 1.0, 0.0))
                    down = _hits(tris, (side * float(x), cargo.SEAM_Y, z), (0.0, -1.0, 0.0))
                    self.assertGreater(cargo.SEAM_Y + float(up[-1]), top + 5.0, (side, x, z))
                    self.assertLess(cargo.SEAM_Y - float(down[-1]), bottom - 5.0, (side, x, z))

    def test_nothing_stands_up_through_the_floor_before_the_back_wall(self) -> None:
        """The model's bulkhead under the room rises through its floor before the back wall; lowered (``sunk``), a level look
        just over the floor goes clear from the doors to the back wall, and only the bulkhead's top corners move."""
        tris = _bow_triangles()
        low = cargo.ROOM_Y[0] + 2.8
        first = float(_hits(tris, (0.0, low, cargo.DOORS_Z), (0.0, 0.0, 1.0))[0]) + cargo.DOORS_Z
        self.assertTrue(cargo.BULKHEAD_Z[0] < first < cargo.BULKHEAD_Z[1], "the model's own bulkhead stands there")
        lowered = cargo.sunk(tris)
        for x in (-100.0, -50.0, 0.0, 50.0, 100.0):
            ahead = _hits(lowered, (x, low, cargo.DOORS_Z), (0.0, 0.0, 1.0))
            self.assertAlmostEqual(float(ahead[0]), cargo.BACK_WALL_Z - cargo.DOORS_Z, delta=0.5, msg=str(x))
        moved = np.any(lowered != tris, axis=(1, 2))
        self.assertEqual(int(moved.sum()), 10, "the bulkhead's faces and the ones beside it that share its corners")
        corners = lowered[moved].reshape(-1, 3)
        in_room = np.abs(corners[:, 0]) < cargo.ROOM_HALF_X
        self.assertLess(float(corners[in_room, 1].max()), cargo.ROOM_Y[0])


if __name__ == "__main__":
    unittest.main()

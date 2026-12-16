"""The reference Babylon 5's main docking bay inner doors: where they stand in the model's tunnel, the bay behind them, and the
leaves closing the opening shut and clearing it open (``parts/station_ref_docking``)."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.parts import station_ref_collision as rc
from tools.procgen.parts import station_ref_docking as dock
from tools.procgen.parts import station_ref_points as rp
from tools.procgen.parts.station_hardpoints import Frames

HERE = Frames(np.zeros(3), np.zeros(3))
# A wall panel the size of the model's, mapped onto a corner of the atlas.
TILE = dock.WallTile((0.25, 0.5), (0.01 / 31.8, 0.0), (0.0, 0.01 / 19.5), 31.8, 19.5)


def _inside_opening(x: float, y: float) -> bool:
    """Whether a point (long side, short side) lies in the mouth's clear outline: the band across the core."""
    (band_x, band_y), (core_x, core_y) = rc.TUNNEL_BAND, rc.TUNNEL_CORE
    return (abs(x) <= band_x and abs(y) <= band_y) or (abs(x) <= core_x and abs(y) <= core_y)


def _seam(x: float) -> float:
    line = dock.seam_line()
    return float(np.interp(x, [p[0] for p in line], [p[1] for p in line]))


class StationRefDockingTest(unittest.TestCase):
    def test_the_doors_stand_in_the_frame_after_as_many_as_the_show_counts(self) -> None:
        frames = dock.MOUTH_FRAME_Z + dock.FRAME_PITCH_M * np.arange(1, 20)
        ahead = frames[frames < dock.DOORS_Z - 1.0]
        self.assertEqual(len(ahead), dock.SHOW_FRAMES)
        self.assertIn(dock.DOORS_Z, frames, "in a frame's middle")
        self.assertGreater(dock.DOORS_Z, rc.TUNNEL_MOUTH_Z)

    def test_the_bay_behind_the_doors_holds_the_longest_hull_with_room_at_both_ends(self) -> None:
        bay = rp.main_docking_bay(HERE)
        mouth, plane, end = (bay[f"main_docking_bay_{k}"][2] for k in ("mouth", "doors", "airlock"))
        self.assertAlmostEqual(plane, dock.DOORS_Z, places=3)
        self.assertGreaterEqual(end - plane, dock.MIN_BAY_M)
        self.assertGreaterEqual(dock.MIN_BAY_M, 131.0 + 2.0 * 10.0)
        self.assertLess(end, rc.TUNNEL_DOORS_Z, "short of the back wall")
        self.assertEqual(bay["main_docking_bay_doors_open_m"], round(dock.OPEN_M, 3))
        self.assertGreater(plane - mouth, 0.0)

    def test_the_shut_leaves_close_the_opening_and_their_edges_lie_in_the_frame(self) -> None:
        self.assertGreater(dock.LEAF_HALF_X, dock.FRAME_HALF[0])
        self.assertGreater(dock.LEAF_FAR, dock.FRAME_HALF[1])
        for x in np.linspace(-dock.LEAF_HALF_X, dock.LEAF_HALF_X, 297):
            seam = _seam(float(x))
            self.assertLessEqual(abs(seam), 0.5 * dock.TOOTH_DEPTH + 1e-9)
            for y in np.linspace(-dock.LEAF_FAR, dock.LEAF_FAR, 93):
                if _inside_opening(float(x), float(y)):
                    self.assertTrue(seam <= y <= dock.LEAF_FAR or -dock.LEAF_FAR <= y <= seam, (x, y))

    def test_open_leaves_clear_the_opening_with_their_teeth(self) -> None:
        amp = 0.5 * dock.TOOTH_DEPTH
        self.assertGreater(dock.OPEN_M - amp, max(rc.TUNNEL_CORE[1], dock.FRAME_HALF[1], dock.FRAME_NOTCH))
        for upper in (True, False):
            lo, hi = dock.leaf(upper, TILE).bounds()
            self.assertAlmostEqual(float(hi[0]), dock.LEAF_HALF_X, places=6)
            self.assertAlmostEqual(float(lo[0]), -dock.LEAF_HALF_X, places=6)
            if upper:
                self.assertAlmostEqual(float(lo[1]), -amp, places=6)
                self.assertAlmostEqual(float(hi[1]), dock.LEAF_FAR, places=6)
            else:
                self.assertAlmostEqual(float(hi[1]), amp, places=6)
                self.assertAlmostEqual(float(lo[1]), -dock.LEAF_FAR, places=6)

    def test_the_leaves_lie_across_the_turned_tunnel_on_the_doors_plane(self) -> None:
        long, short = rc.tunnel_axes()
        turn = dock.turn()
        self.assertTrue(np.allclose(turn[:, 0], long) and np.allclose(turn[:, 1], short))
        self.assertAlmostEqual(float(np.linalg.det(turn)), 1.0, places=9)
        shift = np.array([0.0, 0.0, 1000.0])
        groups = dock.groups("aperture")
        self.assertEqual([g.kind for g in groups], ["airlock_leaf_upper", "airlock_leaf_lower"])
        for g in groups:
            (t,) = g.transforms
            self.assertTrue(np.allclose(t, np.column_stack([np.eye(3), np.zeros(3)])), "built in place: the hull shader reads raw vertices")
        kinds = dock.kinds(TILE, shift)
        self.assertEqual([k.name for k in kinds], ["airlock_leaf_upper", "airlock_leaf_lower"])
        own = dock.leaf(True, TILE)
        built = kinds[0].mesh
        self.assertTrue(np.allclose(built.vertices, own.vertices @ turn.T + np.array([0.0, 0.0, dock.DOORS_Z]) - shift))
        self.assertAlmostEqual(float(np.abs(built.vertices[:, 2] + shift[2] - dock.DOORS_Z).max()), dock.LEAF_HALF_Z + dock.RELIEF_M,
                               places=6)

    def test_the_leaves_wear_the_tunnel_wall_s_panels_drawn_as_hull(self) -> None:
        for k in dock.kinds(TILE, np.zeros(3)):
            self.assertTrue(k.hull_surface and k.interior, k.name)
        lo = np.array(TILE.uv(0.0, 0.0))
        hi = np.array(TILE.uv(TILE.width, TILE.height))
        for upper in (True, False):
            uvs = dock.leaf(upper, TILE).face_uv.reshape(-1, 2)
            self.assertTrue(np.all(uvs >= lo - 1e-9) and np.all(uvs <= hi + 1e-9), "every corner on the one panel")
            self.assertGreater(len(np.unique(np.round(uvs, 9), axis=0)), 8, "the panel laid across the face, not one colour")

    def test_the_panelling_is_read_flat_from_the_tunnel_s_back_wall(self) -> None:
        long, short = rc.tunnel_axes()
        wall = dock.WallTile((0.1, 0.2), (0.002, 0.0), (0.0, 0.003), 160.0, 100.0, -80.0, -50.0)

        def corner(x: float, y: float, z: float = rc.TUNNEL_DOORS_Z) -> np.ndarray:
            return x * long + y * short + np.array([0.0, 0.0, z])

        quads = [((-80.0, -50.0), (80.0, -50.0), (80.0, 50.0)), ((-80.0, -50.0), (80.0, 50.0), (-80.0, 50.0))]
        tris = np.array([[corner(x, y) for x, y in q] for q in quads])
        tris = np.array([t if float(np.cross(t[1] - t[0], t[2] - t[0])[2]) < 0.0 else t[::-1] for t in tris])  # facing the mouth
        uvs = np.array([[wall.uv(p @ long + 80.0, p @ short + 50.0) for p in t] for t in tris])
        found = dock.back_wall_tile(tris, uvs)
        self.assertAlmostEqual(found.width, 160.0, places=6)
        self.assertAlmostEqual(found.height, 100.0, places=6)
        self.assertAlmostEqual(found.left, -80.0, places=6)
        self.assertTrue(np.allclose(found.uv(10.0, 20.0), wall.uv(10.0, 20.0)))
        with self.assertRaises(ValueError):
            dock.back_wall_tile(tris + [0.0, 0.0, -200.0], uvs)

    def test_a_leaf_inside_the_back_wall_wears_its_panelling_unbroken(self) -> None:
        wall = dock.WallTile((0.1, 0.2), (0.002, 0.0), (0.0, 0.003), 173.0, 107.6, -86.6, -53.8)
        for upper in (True, False):
            mesh = dock.leaf(upper, wall)
            front = mesh.vertices[mesh.faces][:, :, 2].max(axis=1) < -0.5 * dock.LEAF_HALF_Z  # the face toward the mouth
            got = mesh.face_uv[front].reshape(-1, 2)
            corners = mesh.vertices[mesh.faces[front]].reshape(-1, 3)
            want = np.array([wall.uv(x - wall.left, y - wall.bottom) for x, y, _ in corners])
            self.assertTrue(np.allclose(got, want), "one flat map across the face, as on the wall")

    def test_the_teeth_are_the_show_s_wide_trapezoids(self) -> None:
        across = 2.0 * dock.FRAME_HALF[0]
        self.assertTrue(4.5 <= across / dock.TOOTH_PERIOD <= 7.5, "about five to seven across the doorway")
        self.assertGreater(dock.TOOTH_DEPTH, 0.5 * dock.TOOTH_PERIOD, "deep")
        self.assertGreater(dock.TOOTH_FLAT, 0.5 * (dock.TOOTH_PERIOD - 2.0 * dock.TOOTH_FLAT), "flats wider than the flanks")

    def test_the_shut_leaves_meet_in_a_groove_on_the_seam(self) -> None:
        line = np.array(dock.seam_line())
        for upper in (True, False):
            mesh = dock.leaf(upper, TILE)
            v = mesh.vertices
            on_seam = [i for i, p in enumerate(v) if np.min(np.hypot(*(line - p[:2]).T)) < 1e-6]
            self.assertTrue(on_seam and np.allclose(v[on_seam, 2], 0.0), "the leaves touch only at their middle, along the seam")
            for side in (-1.0, 1.0):
                near = [p for p in v if side * p[2] > 0.0 and 0.0 < (1.0 if upper else -1.0) * (p[1] - _seam(float(p[0]))) < 0.5]
                self.assertFalse(any(abs(p[2]) >= dock.LEAF_HALF_Z for p in near), "each face bevels back to the seam")

    def test_the_lip_follows_the_teeth_square_to_them(self) -> None:
        line = dock.seam_line()
        for dist in (dock.GROOVE_M, -dock.GROOVE_M - dock.LIP_W):
            moved = dock.offset_line(line, dist)
            self.assertEqual(len(moved), len(line))
            self.assertEqual((moved[0][0], moved[-1][0]), (line[0][0], line[-1][0]), "its ends stay on the leaf's ends")
            for a, b in zip(moved[2:-3], moved[3:-2]):  # each segment's middle lies its distance off the teeth (corners are mitred)
                gap = min(math.dist((0.5 * (a[0] + b[0]), 0.5 * (a[1] + b[1])), p) for p in _dense(line))
                self.assertAlmostEqual(gap, abs(dist), delta=0.02 * abs(dist))

    def test_both_faces_carry_raised_plates_and_the_lip(self) -> None:
        for upper in (True, False):
            mesh = dock.leaf(upper, TILE)
            z = mesh.vertices[mesh.faces].mean(axis=1)[:, 2]
            normals = mesh.face_normals()
            for side in (-1.0, 1.0):
                for rise in (dock.LIP_RISE, *dock.PANEL_RISES):
                    tops = (np.abs(z - side * (dock.LEAF_HALF_Z + rise)) < 1e-6) & (normals[:, 2] * side > 0.99)
                    self.assertTrue(tops.any(), (upper, side, rise))


def _dense(line: list[tuple[float, float]]) -> list[tuple[float, float]]:
    return [(a[0] + f * (b[0] - a[0]), a[1] + f * (b[1] - a[1])) for a, b in zip(line[:-1], line[1:]) for f in np.linspace(0.0, 1.0, 200)]


if __name__ == "__main__":
    unittest.main()

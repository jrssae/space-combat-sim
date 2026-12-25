"""The smooth look of a station's far level (``core/far_smooth``): shading and paint taken from the hull, not from the stepped skin."""

from __future__ import annotations

import math
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import far_mesh as fm
from tools.procgen.core import far_smooth as fs
from tools.procgen.core.geometry import Material
from tools.procgen.core.primitives import box
from tools.procgen.tests import test_far_mesh as toy


def _plane(z: float, up: float, size: float = 20.0, step: float = 0.5) -> tuple[np.ndarray, np.ndarray]:
    """Points on a square at height ``z`` that faces ``up``."""
    side = np.arange(-size, size, step)
    x, y = (a.reshape(-1) for a in np.meshgrid(side, side))
    return np.stack([x, y, np.full(len(x), z)], axis=1), np.tile([0.0, 0.0, up], (len(x), 1))


class NormalTests(unittest.TestCase):
    def test_crease_normals_bend_gently_and_keep_right_angles(self) -> None:
        rise = math.tan(math.radians(10.0))
        vertices = np.array([[0.0, 0.0, 0.0], [1.0, rise, 0.0], [0.0, 0.0, 1.0], [2.0, 0.0, 0.0], [1.0, rise, 1.0]])
        faces = np.array([[0, 1, 2], [1, 3, 4]])
        smooth = fs.crease_normals(vertices[faces], faces)
        np.testing.assert_allclose(smooth[0, 1], smooth[1, 0], atol=1e-9, err_msg="the shared vertex shades alike on both faces")
        cube = box((2.0, 2.0, 2.0), Material("hull", (0.5, 0.5, 0.5)))
        normals = fs.crease_normals(cube.vertices[cube.faces], np.asarray(cube.faces))
        np.testing.assert_allclose(normals, np.repeat(cube.face_normals()[:, None, :], 3, axis=1), atol=1e-9)

    def test_a_step_in_the_skin_is_shaded_as_the_flat_hull_under_it(self) -> None:
        position, normal = _plane(0.0, 1.0)
        vertices = np.array([[0.0, -1.0, -0.5], [0.0, 1.0, -0.5], [0.0, 1.0, 0.5]])  # a riser, facing sideways
        shaded = fs.corner_normals(vertices, np.array([[0, 1, 2]]), position, normal, 2.0)
        np.testing.assert_allclose(shaded.reshape(-1, 3), np.tile([0.0, 0.0, 1.0], (3, 1)), atol=1e-6)

    def test_far_from_any_hull_the_skin_keeps_its_own_facing(self) -> None:
        position, normal = _plane(0.0, 1.0)
        vertices = np.array([[0.0, 0.0, 90.0], [1.0, 0.0, 90.0], [0.0, 1.0, 90.0]])
        np.testing.assert_allclose(fs.corner_normals(vertices, np.array([[0, 1, 2]]), position, normal, 2.0)[0, 0], [0.0, 0.0, 1.0], atol=1e-9)


class FitTests(unittest.TestCase):
    def test_a_terraced_skin_comes_to_lie_on_the_flat_hull(self) -> None:
        position, normal = _plane(0.0, 1.0)
        x, y = (a.reshape(-1) for a in np.meshgrid(np.arange(-8.0, 9.0, 2.0), np.arange(-8.0, 9.0, 2.0)))
        vertices = np.stack([x, y, np.where(x > 0.0, 0.8, -0.4)], axis=1)
        at = np.arange(81).reshape(9, 9)
        a, b, c, d = (q.reshape(-1) for q in (at[:-1, :-1], at[:-1, 1:], at[1:, 1:], at[1:, :-1]))
        faces = np.concatenate([np.stack([a, b, c], axis=1), np.stack([a, c, d], axis=1)])
        out = fs.fitted(vertices, faces, position, normal, 2.0)
        np.testing.assert_allclose(out, vertices * [1.0, 1.0, 0.0], atol=1e-6)

    def test_with_no_hull_near_a_point_stays(self) -> None:
        position, normal = _plane(0.0, 1.0)
        vertices = np.array([[0.0, 0.0, 90.0], [1.0, 0.0, 90.0], [0.0, 1.0, 90.0]])
        np.testing.assert_allclose(fs.fitted(vertices, np.array([[0, 1, 2]]), position, normal, 2.0), vertices)


class BakeTests(unittest.TestCase):
    def setUp(self) -> None:
        """A thin plate, red on top and blue below."""
        (top, up), (below, down) = _plane(0.2, 1.0), _plane(-0.2, -1.0)
        self.position, self.normal = np.concatenate([top, below]), np.concatenate([up, down])
        self.values = {"albedo": np.concatenate([np.tile([1.0, 0.0, 0.0], (len(top), 1)), np.tile([0.0, 0.0, 1.0], (len(below), 1))])}

    def test_each_side_of_a_plate_keeps_its_own_paint(self) -> None:
        points, facing = np.array([[0.3, 0.4, 0.2], [0.3, 0.4, -0.2]]), np.array([[0.0, 0.0, 1.0], [0.0, 0.0, -1.0]])
        out = fs.bake(points, facing, self.position, self.normal, self.values, 2.0, {"albedo": np.zeros((2, 3))})
        np.testing.assert_allclose(out["albedo"], [[1.0, 0.0, 0.0], [0.0, 0.0, 1.0]], atol=1e-6)

    def test_with_no_hull_near_the_standard_bake_stands(self) -> None:
        points, facing = np.array([[0.0, 0.0, 80.0]]), np.array([[0.0, 0.0, 1.0]])
        out = fs.bake(points, facing, self.position, self.normal, self.values, 2.0, {"albedo": np.full((1, 3), 0.25)})
        np.testing.assert_allclose(out["albedo"], [[0.25, 0.25, 0.25]])


class FarLevelTests(unittest.TestCase):
    def test_only_the_piece_that_asks_is_smooth_and_it_keeps_the_hulls_shader(self) -> None:
        lods = {}
        for asked in (False, True):
            with tempfile.TemporaryDirectory() as tmp:
                folder = Path(tmp)
                entry = toy._write_piece(folder) | {"triangles": 5000}
                entry["surfaces"][0]["world_detail"] = {"shader": "station", "tiles": True, "lacquer": True}
                manifest = {"dimensions_m": {"length": toy.LENGTH}, "pieces": {"drum": {"mesh": entry}}}
                care = {"drum" if asked else "frame": fm.FarCare(smooth=True, by_area=True)}
                fm.add_far_meshes(folder, manifest, "fighter", cells=96, triangles=400, care=care)
                lods[asked] = entry["lods"][0]
        self.assertNotIn("world_detail", lods[False]["surfaces"][0])
        self.assertEqual(lods[True]["surfaces"][0]["world_detail"], {"shader": "station", "tiles": False, "lacquer": True})
        self.assertGreater(min(lods[True]["outline_iou"].values()), 0.9)


if __name__ == "__main__":
    unittest.main()

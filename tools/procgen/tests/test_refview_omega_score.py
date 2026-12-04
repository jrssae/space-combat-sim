"""``tools/refview/omega_score.py`` (M10-T68): the Omega's per-region self-score against the build spec. Its metrics on made-up
meshes (the spec and the Agamemnon are gitignored): the cameras' axes, the depth score's lack and extra, the strict share of
pieces the build stands on, and the voxel-shell fill check with its box control (review 11)."""

from __future__ import annotations

import unittest

import numpy as np

from tools.refview import omega_score as osc
from tools.refview.raster import rasterize


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    v = np.array([[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], float)
    quads = ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5))
    return np.array([t for a, b, c, d in quads for t in ([v[a], v[b], v[c]], [v[a], v[c], v[d]])])


class OmegaScoreTests(unittest.TestCase):
    def test_the_cameras_look_along_their_angles(self) -> None:
        r, u, d = osc.camera(0.0, 0.0)
        np.testing.assert_allclose(d, [0.0, 0.0, 1.0], atol=1e-12)  # az 0: from the bow, looking aft
        np.testing.assert_allclose(u, [0.0, 1.0, 0.0], atol=1e-12)
        _, _, d = osc.camera(90.0, 0.0)
        np.testing.assert_allclose(d, [1.0, 0.0, 0.0], atol=1e-12)
        _, _, d = osc.camera(0.0, -45.0)
        self.assertGreater(d[1], 0.0, "a negative elevation looks up")
        self.assertAlmostEqual(float(np.dot(r, u)), 0.0)

    def test_a_build_matching_the_reference_lacks_nothing_and_stands_out_nowhere(self) -> None:
        ref = _box((-10.0, -10.0, 0.0), (10.0, 10.0, 40.0))
        cam = {"az": 90.0, "el": 0.0, "centre": [0.0, 0.0, 20.0], "view_m": 60.0}
        _, da = osc.render(rasterize, ref, cam, px=120)
        lack, extra, _, _ = osc.depth_score(da, da)
        self.assertEqual((lack, extra), (0.0, 0.0))
        _, db = osc.render(rasterize, _box((-10.0, -10.0, 0.0), (10.0, 10.0, 20.0)), cam, px=120)
        lack, extra, _, _ = osc.depth_score(da, db)
        self.assertGreater(lack, 0.3, "half the length missing")
        self.assertLess(extra, 0.01, "nothing stands out (an edge pixel or so)")
        _, dc = osc.render(rasterize, _box((-14.0, -10.0, 0.0), (14.0, 10.0, 40.0)), cam, px=120)  # 4 m nearer the camera
        self.assertGreater(osc.depth_score(da, dc)[1], 0.9)

    def test_the_strict_share_counts_the_pieces_the_build_stands_on(self) -> None:
        a, b = _box((0.0, 0.0, 0.0), (4.0, 4.0, 4.0)), _box((20.0, 0.0, 0.0), (24.0, 4.0, 4.0))
        ref = np.concatenate([a, b])
        comp = np.array([0] * len(a) + [1] * len(b))
        grid = osc.Grid(osc.surface_points(a + np.array([0.3, 0.0, 0.0])))  # only the first piece built, 0.3 m off
        self.assertEqual(osc.strict_share(ref, comp, [0, 1], grid), 0.5)
        self.assertEqual(osc.strict_share(ref, comp, [], grid), 1.0)


def _ring(r_mid: float, r_tube: float, n: int = 48, m: int = 12) -> np.ndarray:
    """A torus in the xy plane round the z axis: a ring of round section."""
    u, v = np.linspace(0, 2 * np.pi, n, endpoint=False), np.linspace(0, 2 * np.pi, m, endpoint=False)
    p = np.array([[((r_mid + r_tube * np.cos(b)) * np.cos(a), (r_mid + r_tube * np.cos(b)) * np.sin(a), r_tube * np.sin(b)) for b in v] for a in u])
    out = []
    for i in range(n):
        for j in range(m):
            a, b, c, d = p[i, j], p[(i + 1) % n, j], p[(i + 1) % n, (j + 1) % m], p[i, (j + 1) % m]
            out += [(a, b, c), (a, c, d)]
    return np.array(out)


class ShellFillTests(unittest.TestCase):
    def test_the_reference_against_itself_passes_and_its_box_fails(self) -> None:
        ring = _ring(10.0, 2.0)
        lo, hi = ring.reshape(-1, 3).min(0), ring.reshape(-1, 3).max(0)
        self.assertEqual(osc.shell_iou(ring, ring, lo, hi), 1.0)
        self.assertLess(osc.shell_iou(ring, osc.box_triangles(lo, hi), lo, hi), osc.SHELL_IOU, "a hollow ring is not its box")

    def test_a_surface_a_little_off_still_overlaps_and_one_well_off_does_not(self) -> None:
        ring = _ring(10.0, 2.0)
        lo, hi = ring.reshape(-1, 3).min(0) - 1.0, ring.reshape(-1, 3).max(0) + 1.0
        self.assertGreater(osc.shell_iou(ring, _ring(10.2, 2.0), lo, hi), osc.SHELL_IOU)
        self.assertLess(osc.shell_iou(ring, _ring(12.0, 2.0), lo, hi), osc.SHELL_IOU)

    def test_what_the_rest_of_the_model_explains_is_left_out(self) -> None:
        plate = _box((-20.0, -20.0, -3.0), (20.0, 20.0, -2.0))  # the hull under the piece: in both, it would lift any score
        ring = _ring(10.0, 2.0)
        lo, hi = np.array([-13.0, -13.0, -3.0]), np.array([13.0, 13.0, 2.0])
        box = osc.box_triangles(np.array([-12.0, -12.0, -2.0]), np.array([12.0, 12.0, 2.0]))
        self.assertLess(osc.shell_iou(ring, box, lo, hi, plate), osc.SHELL_IOU)
        self.assertEqual(osc.shell_iou(ring, np.concatenate([ring, plate]), lo, hi, plate), 1.0)

    def test_the_fill_check_scores_each_piece_and_its_box_control(self) -> None:
        ring, plate = _ring(10.0, 2.0) + np.array([0.0, 0.0, 2.0]), _box((-20.0, -20.0, -1.0), (20.0, 20.0, 0.0))
        ref = np.concatenate([ring, plate])
        comp = np.array([7] * len(ring) + [8] * len(plate))
        piece = {"id": 7, "lo": ring.reshape(-1, 3).min(0).tolist(), "hi": ring.reshape(-1, 3).max(0).tolist()}
        share, rows = osc.fill_check(osc.TriIndex(ref), osc.TriIndex(ref), [piece], comp, {7: ring})
        self.assertEqual((share, rows[0]["pass_"], rows[0]["box_fails"]), (1.0, True, True))
        box = osc.box_triangles(np.asarray(piece["lo"]), np.asarray(piece["hi"]))
        boxed = np.concatenate([box, plate])
        self.assertEqual(osc.fill_check(osc.TriIndex(ref), osc.TriIndex(boxed), [piece], comp, {7: box})[0], 0.0, "built as its box")
        rows = osc.fill_check(osc.TriIndex(ref), osc.TriIndex(boxed), [piece], comp, {7: ring})[1]
        self.assertEqual((rows[0]["present"] < osc.PRESENT_SHARE, rows[0]["pass_"]), (True, False), "a table the build does not draw")


if __name__ == "__main__":
    unittest.main()

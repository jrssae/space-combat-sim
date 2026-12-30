"""``ea_omega``'s spines and command block wear their machinery in paint (``parts/ea_omega_hull_relief.py``): light pipes on black in the flanks'
bays, soft-edged hatches, grilles and oval vents on the slopes, pipes in the recesses; on finer texels than the hull's, and nowhere else.
"""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Mesh
from tools.procgen.core.markings import Marking
from tools.procgen.core.textured_mesh import TexturedPart, pack_parts
from tools.procgen.parts import ea_omega_hull_relief as hull
from tools.procgen.parts import ea_omega_relief as relief
from tools.procgen.styles.ea_omega import ea_omega as ea_omega_style

BAYS = ("aft_bay", "aft_cells", "fore_bay", "fore_cells")
SLOPES = {"aft_slope": 1055.35, "fore_slope": 382.05}  # each with its oval vent's middle, along the ship
VENT_UP, VENT_HALF_LONG, VENT_HALF_HIGH = -13.4, 16.25, 4.7
RNG = 7


def on_side(name: str, count: int) -> tuple[np.ndarray, np.ndarray]:
    """Points spread over a side as it is measured, and their normals."""
    side, rng = hull.SIDES[name], np.random.default_rng(RNG)
    out, up = (np.asarray(a) / np.linalg.norm(a) for a in (side.out, side.up))
    low = max(side.span[0], 0.0) if side.out == (1.0, 0.0, 0.0) else side.span[0]
    along, over = rng.uniform(*side.z, count), rng.uniform(low, side.span[1], count)
    points = over[:, None] * up + side.at * out
    points[:, 2] += along
    return points, np.tile(out, (count, 1))


def shades(name: str) -> tuple[np.ndarray, np.ndarray]:
    tone, cover = np.moveaxis(hull.drawing(name), -1, 0)[:2]
    return tone / np.maximum(cover, 1e-6), cover


def at(name: str, picture: np.ndarray, z: float, up: float) -> float:
    side = hull.SIDES[name]
    return float(picture[round((up - side.span[0]) / relief.PX_M), round((z - side.z[0]) / relief.PX_M)])


class HullReliefTests(unittest.TestCase):
    def test_the_bays_are_light_machinery_on_black(self) -> None:
        for name in BAYS:
            shade, cover = shades(name)
            hollow = hull.drawing(name)[..., 3]
            black = (cover > 0.99) & (shade <= relief.BLACK + 1e-6)
            self.assertGreater(float(black.mean()), 0.1, f"{name}: the floor is black")
            self.assertGreater(float(((cover > 0.99) & (shade > 0.55)).mean()), 0.15, f"{name}: light parts before it")
            self.assertTrue(np.all(hollow[black] > 0.99), f"{name}: black is matte metal, which no sun lights")

    def test_only_the_bays_and_the_openings_are_black(self) -> None:
        deep = {name for name, side in hull.SIDES.items() if any(tone == relief.BLACK for tone, _ in side.floors)}
        self.assertEqual(deep, {*BAYS, *SLOPES})

    def test_each_slope_has_a_true_oval_vent(self) -> None:
        for name, middle in SLOPES.items():
            shade, cover = shades(name)
            for sign in (1.0, -1.0):
                tip = middle + sign * VENT_HALF_LONG
                self.assertGreater(at(name, shade, tip + sign * 0.45, VENT_UP), 0.75, f"{name}: a light rim round its end")
                for up in (VENT_UP + VENT_HALF_HIGH, VENT_UP - VENT_HALF_HIGH):
                    self.assertLess(at(name, cover, tip, up), 0.05, f"{name}: nothing at the corner a box would have")
            inside = [at(name, shade, middle + dz, VENT_UP) for dz in np.arange(-12.0, 12.0, relief.PX_M)]
            self.assertLess(min(inside), 0.25, f"{name}: dark between the slats")
            self.assertGreater(max(inside), 0.6, f"{name}: the slats")

    def test_the_slopes_are_drawn_softer_than_the_drum(self) -> None:
        for name in SLOPES:
            edges = hull.SIDES[name].edges
            self.assertLess(edges.line_m[1], 0.5 * relief.Edges().line_m[1])
            self.assertLess(edges.line_soft_m, 0.5 * relief.Edges().line_soft_m)
            self.assertLess(edges.line_share[1], 0.7, "no black outline round a part")
            shade, cover = shades(name)
            openings = np.zeros(shade.shape, dtype=bool)
            side = hull.SIDES[name]
            for ring in (np.asarray(h) for h in side.holes):
                rows = slice(*(round((v - side.span[0]) / relief.PX_M) for v in (ring[:, 1].min() - 2.0, ring[:, 1].max() + 2.0)))
                openings[rows, slice(*(round((v - side.z[0]) / relief.PX_M) for v in (ring[:, 0].min() - 2.0, ring[:, 0].max() + 2.0)))] = True
            seen = (1.0 - cover) + shade * cover  # over plating of the hull's own gray
            self.assertGreater(float(seen[~openings].min()), 0.3, f"{name}: no dark line outside the openings")

    def test_the_mirrored_sides_wear_the_same_paint(self) -> None:
        for name, side in hull.SIDES.items():
            points, normals = on_side(name, 300)
            want = hull.paint(points, normals)
            self.assertTrue(want[1].any(), name)
            self.assertFalse(hull.paint(points, -normals)[1].any() and name not in ("aft_top", "aft_keel"), f"{name}: nothing on what faces inward")
            for sx in ((1.0, -1.0) if side.mirrored[0] else (1.0,)):
                for sy in ((1.0, -1.0) if side.mirrored[1] else (1.0,)):
                    turn = np.array([sx, sy, 1.0])
                    for got, expected in zip(hull.paint(points * turn, normals * turn), want, strict=True):
                        np.testing.assert_allclose(got, expected, atol=1e-9, err_msg=name)

    def test_the_drum_the_engines_the_housing_and_the_bow_face_are_left_alone(self) -> None:
        rng = np.random.default_rng(RNG)
        for z0, z1 in ((150.0, 327.0), (503.0, 911.0), (1244.0, 1720.0)):
            points = np.stack([rng.uniform(-100.0, 100.0, 4000), rng.uniform(-100.0, 100.0, 4000), rng.uniform(z0, z1, 4000)], axis=1)
            for normal in np.vstack([np.eye(3), -np.eye(3)]):
                self.assertFalse(hull.paint(points, np.tile(normal, (len(points), 1)))[1].any())


def plate(x: float, size: float) -> Mesh:
    corners = np.array([[x, 0.0, 0.0], [x + size, 0.0, 0.0], [x + size, size, 0.0], [x, size, 0.0]])
    gray = ea_omega_style().style.material("hull")
    return Mesh(corners, np.array([[0, 1, 2], [0, 2, 3]]), np.zeros(2, dtype=np.int64), (gray,))


class FinerTexelTests(unittest.TestCase):
    """A picture that asks for finer texels gets them, on the charts it lies on and on no other."""

    @staticmethod
    def texels(marks: tuple[Marking, ...]) -> tuple[list[float], float]:
        packed = pack_parts([TexturedPart(plate(0.0, 10.0), (0, 0, 0), marks, "fine"), TexturedPart(plate(20.0, 10.0), (0, 0, 0), (), "plain")], 512, 0.1)
        edges = np.linalg.norm(packed.face_uv01[:, 1] - packed.face_uv01[:, 0], axis=1) * 512.0 / 10.0
        return [float(edges[0]), float(edges[2])], packed.packed.texel_m

    def test_only_the_painted_chart_is_finer(self) -> None:
        def draw(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, ...]:
            return np.zeros((len(points), 3)), np.zeros(len(points)), np.zeros(len(points))

        plain, texel = self.texels((Marking.picture("", draw),))
        self.assertAlmostEqual(plain[0], plain[1], places=6)
        (fine, other), same = self.texels((Marking.picture("", draw, lambda points, normals: np.full(len(points), 2.0)),))
        self.assertAlmostEqual(texel, same)
        self.assertAlmostEqual(other, plain[1], places=6)
        self.assertAlmostEqual(fine, 2.0 * plain[0], places=6)
        few, _ = self.texels((Marking.picture("", draw, lambda points, normals: np.ones(len(points))),))
        self.assertEqual(few, plain)


if __name__ == "__main__":
    unittest.main()

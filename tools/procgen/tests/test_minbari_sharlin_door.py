"""The leaves of the Sharlin's bay door, in every design it can have: edge to edge they fill the mouth round an opening that keeps its shape,
nothing of them shows in it, open they are wholly out of the mouth and still inside the bow plate, and the solid the game stops shots on is
the leaf that is drawn."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.parts import minbari_sharlin_door as door
from tools.procgen.parts import minbari_sharlin_halls as halls
from tools.procgen.parts import minbari_sharlin_source as source

SIZES = np.linspace(0.0, 1.0, 21)
EDGE_M = 1e-3  # a leaf's corners are that exact


def _inside(points: np.ndarray, corners: np.ndarray, room: float = 0.0) -> np.ndarray:
    """Which flat points lie in a convex outline that runs counterclockwise, or within ``room`` of it."""
    ends = np.roll(corners, -1, axis=0) - corners
    out = np.stack([ends[:, 1], -ends[:, 0]], axis=1) / np.hypot(*ends.T)[:, None]
    return ((points[:, None] - corners) * out).sum(axis=2).max(axis=1) <= room


def _cut(tris: np.ndarray, deep: float) -> tuple[np.ndarray, np.ndarray]:
    """Where a plane ``deep`` behind the bow plate's face cuts triangles: the two ends of each line."""
    off = tris[..., 2] - halls.plate_z(tris[..., 1]) - deep
    crossed = (off.min(axis=1) < 0.0) & (off.max(axis=1) > 0.0)
    tris, off = tris[crossed], off[crossed]
    lone = np.argmax((off > 0.0) == ((off > 0.0).sum(axis=1) == 1)[:, None], axis=1)  # the corner alone on its side
    row = np.arange(len(tris))
    ends = []
    for step in (1, 2):
        other = (lone + step) % 3
        share = off[row, lone] / (off[row, lone] - off[row, other])
        ends.append(tris[row, lone] + (tris[row, other] - tris[row, lone]) * share[:, None])
    return ends[0], ends[1]


def _planes(points: np.ndarray) -> np.ndarray:
    """The faces of the convex body round a few points: (n, 4), a point inside where way . p <= d."""
    out = []
    for i in range(len(points)):
        for j in range(i + 1, len(points)):
            way = np.cross(points[j] - points[i], points[j + 1 :] - points[i])
            size = np.sqrt((way * way).sum(axis=1))
            for w in way[size > 1e-2] / size[size > 1e-2, None]:
                off = points @ w - points[i] @ w
                if off.max() < 0.01:
                    out.append((*w, points[i] @ w))
                elif off.min() > -0.01:
                    out.append((*-w, -points[i] @ w))
    return np.array(out)


class SharlinDoorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.leaves = {name: door.leaves(name) for name in door.DESIGNS}
        cls.mouth = halls.outline(halls.MOUTH) - (0.0, halls.MID_Y)
        rng = np.random.default_rng(1)
        spots = rng.uniform(cls.mouth.min(axis=0), cls.mouth.max(axis=0), (8000, 2))
        cls.spots = spots[_inside(spots, cls.mouth)]

    def test_the_leaves_fill_the_mouth_edge_to_edge_round_an_opening_that_keeps_its_shape(self) -> None:
        for name, leaves in self.leaves.items():
            for size in SIZES:
                with self.subTest(name, size=round(float(size), 2)):
                    over = sum(_inside(self.spots, leaf.outline + leaf.moved(size), EDGE_M).astype(int) for leaf in leaves)
                    free = np.all([self.spots @ leaf.way < size * leaf.reach - EDGE_M for leaf in leaves], axis=0)
                    self.assertFalse(over[free].any(), "nothing stands in the opening")
                    self.assertFalse((over[~free] == 0).any(), "nothing shows between two leaves")
                    deep = sum(_inside(self.spots, leaf.outline + leaf.moved(size), -EDGE_M).astype(int) for leaf in leaves)
                    self.assertFalse((deep > 1).any(), "no leaf lies over another")

    def test_shut_the_mouth_is_closed_and_open_it_is_free(self) -> None:
        for name, leaves in self.leaves.items():
            with self.subTest(name):
                self.assertTrue(all(np.allclose(leaf.moved(leaf.size_at(0.0)), 0.0) for leaf in leaves))
                rim = halls.outline(halls.MOUTH, door.OVER_M) - (0.0, halls.MID_Y)
                self.assertTrue(np.any([_inside(rim, leaf.outline, 1e-5) for leaf in leaves], axis=0).all(), "past the mouth's edge all round")
                self.assertEqual([leaf.size_at(1.0) for leaf in leaves], [1.0] * len(leaves))
                self.assertFalse(any(_inside(self.spots, leaf.outline + leaf.moved(1.0)).any() for leaf in leaves))

    def test_no_leaf_comes_out_of_the_bow_plate_on_its_way(self) -> None:
        skin = np.concatenate([np.asarray(f, dtype=float)[..., :3] for f in source.drawn().values()])
        skin = skin[(np.abs(skin[..., 0]).min(axis=1) < 80.0) & (np.abs(skin[..., 1] - halls.MID_Y).min(axis=1) < 80.0) & (skin[..., 2].min(axis=1) < 360.0)]
        for deep in (door.DEEP_M - door.HIGH_M, door.DEEP_M + door.THICK_M):
            a, b = _cut(skin, deep)
            for name, leaves in self.leaves.items():
                for size in SIZES[::4]:
                    at = np.concatenate([leaf.outline + leaf.moved(size) for leaf in leaves]) + (0.0, halls.MID_Y)
                    for x, y in at:
                        level = (a[:, 1] > y) != (b[:, 1] > y)
                        side = a[level, 0] + (b[level, 0] - a[level, 0]) * (y - a[level, 1]) / (b[level, 1] - a[level, 1])
                        with self.subTest(name, deep=round(deep, 1), size=round(float(size), 2), at=(round(x, 1), round(y, 1))):
                            self.assertTrue(len(side) and side.min() < x - 1.0 and side.max() > x + 1.0, "the plate's skin on both sides")

    def test_the_solid_is_the_leaf_that_is_drawn(self) -> None:
        for name, leaves in self.leaves.items():
            for leaf in leaves:
                with self.subTest(name):
                    solid = door.solid(leaf)
                    self.assertLessEqual(len(solid), 32, "as many corners as the core's hulls may have")
                    faces, roles = door.faces(leaf)
                    self.assertEqual(len(faces), len(roles))
                    drawn = faces[..., :3].reshape(-1, 3)
                    planes = _planes(solid)
                    self.assertLess((drawn @ planes[:, :3].T - planes[:, 3]).max(), 0.02, "no face of it stands out")
                    self.assertLess(max(np.sqrt(((drawn - p) ** 2).sum(axis=1)).min() for p in solid), 0.01, "and none is missing")


if __name__ == "__main__":
    unittest.main()

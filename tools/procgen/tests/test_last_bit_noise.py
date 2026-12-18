"""A last bit that differs between machines changes no mesh: thinning reads its corners on a grid and decides on rounded
distances, and a hull's corners come in one canonical order. The Skylark's upper pod is the case that moved on CI: its mirrored
corners tie exactly, so one bit of noise used to keep another corner and redraw the pod."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import collision as col
from tools.procgen.parts import flat_fill, skylark as sp, slabs
from tools.procgen.parts.ea_shuttle import LEAN_TOL_M


def _nudged(shell: slabs.Shell, rng: np.random.Generator) -> slabs.Shell:
    """The shell with every corner moved by one representable step, up, down or not at all."""
    out = []
    for slab in shell.slabs:
        moved = []
        for o in slab.outlines:
            step = rng.integers(-1, 2, np.shape(o))
            o = np.asarray(o, dtype=float)
            moved.append(np.where(step > 0, np.nextafter(o, np.inf), np.where(step < 0, np.nextafter(o, -np.inf), o)))
        out.append(slabs.Slab(slab.t0, slab.t1, tuple(moved)))
    return slabs.Shell(shell.axis, tuple(out), shell.frame)


def _skin(shell: slabs.Shell) -> np.ndarray:
    tris = slabs.flat_sides(slabs.triangles(slabs.lean(shell, LEAN_TOL_M)))
    return sp.welded(flat_fill.redraw(tris, slabs.facet_charts(tris)[0]))


class LastBitNoiseTest(unittest.TestCase):
    def test_the_pods_skin_ignores_a_last_bit_in_its_table(self) -> None:
        _, shell = next((e, s) for e, s in sp.shells() if e["name"] == "pod" and e["box"][1] > 0)
        base = _skin(shell)
        rng = np.random.default_rng(3)
        for trial in range(5):
            np.testing.assert_array_equal(_skin(_nudged(shell, rng)), base, err_msg=f"trial {trial}")

    def test_thinned_corners_sit_on_the_grid(self) -> None:
        _, shell = next((e, s) for e, s in sp.shells() if e["name"] == "pod")
        for slab in slabs.lean(_nudged(shell, np.random.default_rng(5)), LEAN_TOL_M).slabs:
            for o in slab.outlines:
                np.testing.assert_array_equal(o, np.round(o, slabs.LEAN_GRID_DIGITS))

    def test_hull_corners_come_sorted_whatever_order_found_them(self) -> None:
        # An octagonal prism: its corners tie in pairs for "farthest outside", the case whose order turned on a last bit.
        turn = np.arange(8) * np.pi / 4.0
        ring = np.stack([np.cos(turn), np.sin(turn)], axis=1)
        points = np.concatenate([np.c_[ring, np.full(8, z)] for z in (-1.0, 1.0)])
        rng = np.random.default_rng(9)
        first, _ = col.convex_points(points)
        self.assertEqual(first.tolist(), sorted(first.tolist()))
        for _ in range(4):
            again, _ = col.convex_points(points[rng.permutation(len(points))])
            np.testing.assert_array_equal(again, first)

    def test_a_hull_is_written_in_sorted_order(self) -> None:
        corners = np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0], [0.0, 0.0, 0.0]])
        written = col.hull("h", corners).to_json()["points"]
        self.assertEqual(written, sorted(written))


if __name__ == "__main__":
    unittest.main()

"""Takes the print model's thick fittings off the Warlock's hull, so that ``parts/ea_warlock_fittings.py`` can stand true-sized ones there.

A print has to survive handling, so its barrels, dishes, pipes, braces and lids are five to ten times as thick as a ship's. Two tools:

* :func:`lifted` drops what stands proud of the wall it was built on and closes the wall again in its own plane. It runs on the
  model's full mesh, which stays closed, before the mesh is thinned.
* :func:`carved` cuts a box out of the faces, exactly along the box's planes. What it opens is covered by a part of ours: a bay's
  frame, the gun shield under the bow cannon, the panel beds in the neck.

Frame: the hull's (x to starboard, y up, z aft from the boom's tip; meters).
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from typing import NamedTuple

import numpy as np

from ..core.fbx import ear_clip
from .isa_whitestar_bay import split

EPS_M = 0.02
ON_WALL_M = 0.15
Box = tuple[tuple[float, float], tuple[float, float], tuple[float, float]]


class Lift(NamedTuple):
    """What stands in ``box`` goes, but for the faces that lie in one of ``walls`` (an axis and a place, or a normal and the farthest out a
    wall that leans so lies).
    ``both``: its mirror image on the port side goes too."""

    box: Box
    walls: tuple[tuple, ...]
    both: bool = True


LIFTS = (
    Lift(((43.6, 83.0), (-37.25, -0.2), (536.0, 590.2)), ((0, 43.7), (2, 590.1), (1, -0.3), (1, -37.2))),  # the dish and the ball tanks
    Lift(((43.6, 84.75), (-112.0, -37.15), (640.0, 678.5)), ((0, 43.7), (2, 678.4), (1, -37.2), (0, 84.7), (2, 675.2))),  # the pipe frame and its tanks
    Lift(((52.0, 88.4), (-121.0, -100.0), (680.0, 726.0)), ((1, -118.5), (0, 88.3), (2, 675.2), (2, 678.4), ((0.75, -0.66, 0.0), 136.2))),  # the three balls
    Lift(((80.6, 125.0), (-52.0, -5.0), (1003.0, 1064.5)), (((0.72, 0.70, 0.0), 48.9), (1, -47.9), (0, 83.3), (2, 1060.8))),  # the jar on the pods' pylons
)
# The boxes cut out of the faces, each covered by a part of ours.
CARVES: tuple[tuple[Box, bool], ...] = (
    (((-19.1, 19.1), (52.8, 70.0), (1443.5, 1617.3)), False),  # the neck's groove above, with the print's sprues
    (((-19.1, 19.1), (-60.0, -42.4), (1270.2, 1617.3)), False),  # and below
    (((41.7, 90.0), (-35.9, 45.8), (1452.7, 1599.2)), True),  # the neck's flanks: lids, plugs and lump guns
    (((-50.0, 50.0), (4.7, 48.5), (250.0, 383.5)), False),  # the drums under the bow's roof
    (((5.0, 45.0), (15.0, 50.0), (30.0, 285.1)), False),  # the upper cannon's barrel
    (((3.0, 92.0), (-97.0, -35.0), (733.35, 885.65)), True),  # the recess in each flank, where the recovery bay opens
    (((-43.65, 43.65), (-38.9, -0.35), (495.0, 541.95)), False),  # the bow block, where the launch bay's own stands
    (((-34.6, 34.6), (-35.6, -0.35), (541.9, 745.0)), False),  # and what its hall passes through
    (((84.45, 92.0), (-36.0, -32.0), (733.35, 885.65)), True),  # the lumps over it
    (((88.35, 92.0), (-99.0, -88.0), (733.35, 885.65)), True),  # and under it
    (((150.75, 222.7), (-60.1, -36.65), (985.0, 1028.45)), True),  # the torpedo pods' cells, the upper row and the lower
    (((150.75, 222.7), (-94.0, -66.5), (985.0, 1028.45)), True),
    (((78.6, 84.45), (-27.2, -10.6), (617.2, 882.3)), True),  # the braces over the flank's slot
    (((-28.0, 28.0), (57.5, 114.5), (1866.0, 1893.0)), False),  # the engines' mouths
    (((-28.0, 28.0), (-104.0, -47.0), (1866.0, 1893.0)), False),
    (((30.5, 80.0), (21.0, 72.8), (1925.0, 1949.0)), True),
    (((30.5, 80.0), (-63.0, -10.8), (1925.0, 1949.0)), True),
    (((46.5, 63.0), (72.6, 99.0), (1838.0, 1950.0)), True),  # the square lugs and struts outside them
    (((46.5, 63.0), (-89.0, -61.5), (1838.0, 1950.0)), True),
    (((0.3, 17.6), (15.2, 36.4), (1841.3, 1887.0)), True),  # and the four between them
    (((0.3, 17.6), (-26.0, -5.0), (1841.3, 1887.0)), True),
    (((48.0, 69.0), (89.0, 101.0), (1628.0, 1658.0)), True),  # the lump guns on the engine block's shoulders
    (((48.0, 69.0), (-90.5, -78.5), (1628.0, 1658.0)), True),
    (((44.0, 88.0), (-153.0, -148.9), (880.0, 950.0)), True),  # the torn undersides of the turret drums
)


def _on(tris: np.ndarray, wall: tuple) -> np.ndarray:
    """Which faces lie in a wall."""
    if isinstance(wall[0], tuple):  # any plane that leans so, up to a height
        n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        n = n / np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
        way = np.asarray(wall[0], dtype=float)
        way = way / np.sqrt((way * way).sum())
        return (n @ way > 0.9995) & ((tris @ way).max(axis=1) < wall[1])
    return (np.abs(tris[:, :, wall[0]] - wall[1]) < 0.12).all(axis=1)


def _mirrored(box: Box, walls: tuple[tuple, ...]) -> tuple[Box, tuple[tuple, ...]]:
    turned = tuple(((-w[0][0], *w[0][1:]), w[1]) if isinstance(w[0], tuple) else (0, -w[1]) if w[0] == 0 else w for w in walls)
    return ((-box[0][1], -box[0][0]), box[1], box[2]), turned


class _Closer:
    """Closes the rims that lifted fittings leave. A rim that runs round a corner is closed wall by wall, along the corner's own line."""

    def __init__(self, vertices: np.ndarray, walls: Sequence[tuple]) -> None:
        self.points = [*vertices]
        self.first = len(vertices)
        self.walls = [w for w in walls if not isinstance(w[0], tuple)]

    def _of(self, k: int) -> frozenset[int]:
        return frozenset(i for i, (axis, at) in enumerate(self.walls) if abs(self.points[k][axis] - at) < ON_WALL_M)

    def _corner(self, wall: int, a: int, b: int) -> int | None:
        """The point where a wall meets the walls that two rim points on it also lie on (``None``: they share one, or lie on none)."""
        for i in self._of(a) - {wall}:
            for j in self._of(b) - {wall}:
                if i == j:
                    return None
                at = {self.walls[k][0]: self.walls[k][1] for k in (wall, i, j)}
                if len(at) == 3:
                    self.points.append(np.array([at[0], at[1], at[2]]))
                    return len(self.points) - 1
        return None

    def close(self, loop: list[int]) -> list[tuple[int, int, int]]:
        out: list[tuple[int, int, int]] = []
        while len(loop) >= 3:
            on = [self._of(k) for k in loop]
            best: tuple[int, int, int] = (0, 0, 0)
            for w in range(len(self.walls)):
                has = [w in s for s in on]
                if all(has):
                    return out + self._filled(loop)
                for start in range(len(loop)):
                    if has[start] and not has[start - 1]:
                        n = 1
                        while has[(start + n) % len(loop)]:
                            n += 1
                        best = max(best, (n, -w, -start))
            n, w, start = best[0], -best[1], -best[2]
            if n < 3:
                return out + self._filled(loop)
            run = [loop[(start + k) % len(loop)] for k in range(n)]
            rest = [loop[(start + k) % len(loop)] for k in range(n - 1, len(loop) + 1)]
            corner = self._corner(w, run[-1], run[0])
            out += self._filled(run if corner is None else [*run, corner])
            loop = rest if corner is None else [*rest, corner]
        return out

    def _filled(self, loop: list[int]) -> list[tuple[int, int, int]]:
        ears = ear_clip(np.array([self.points[k] for k in loop])) if len(loop) >= 3 else []
        return [(loop[a], loop[b], loop[c]) for a, b, c in ears]


def lifted(vertices: np.ndarray, faces: np.ndarray, rims: Callable[[np.ndarray], list[list[int]]]) -> tuple[np.ndarray, np.ndarray]:
    """The mesh without the fittings of :data:`LIFTS`, the walls behind them whole; ``rims(faces)`` finds the open edges of some faces."""
    for lift in LIFTS:
        for box, walls in ((lift.box, lift.walls), *((_mirrored(lift.box, lift.walls),) if lift.both else ())):
            tris = vertices[faces]
            low, high = np.array([b[0] for b in box]) - EPS_M, np.array([b[1] for b in box]) + EPS_M
            mine = np.flatnonzero((tris > low).all(axis=(1, 2)) & (tris < high).all(axis=(1, 2)))
            on = np.zeros(len(mine), dtype=bool)
            for wall in walls:
                on |= _on(tris[mine], wall)
            gone = mine[~on]
            closer = _Closer(vertices, walls)
            caps = [face for loop in rims(faces[gone]) for face in closer.close(list(loop))]
            faces = np.concatenate([np.delete(faces, gone, axis=0), np.asarray(caps, dtype=np.int64).reshape(-1, 3)])
            vertices = np.asarray(closer.points)
    used, index = np.unique(faces, return_inverse=True)
    return vertices[used], index.reshape(-1, 3)


def without(tris: np.ndarray, box: Box) -> np.ndarray:
    """The faces outside a box, those across its sides cut along them."""
    box_lo, box_hi = np.array([b[0] for b in box]), np.array([b[1] for b in box])
    near = ((tris.min(axis=1) < box_hi) & (tris.max(axis=1) > box_lo)).all(axis=1)
    out, rest = [tris[~near]], tris[near]
    for axis, (a, b) in enumerate(box):
        low, rest = split(rest, axis, a)
        rest, high = split(rest, axis, b)
        out += [low, high]
    return np.concatenate(out)


def carved(tris: np.ndarray, boxes: Sequence[tuple[Box, bool]] = CARVES) -> np.ndarray:
    """The hull's faces with the boxes cut out of them."""
    for box, both in boxes:
        tris = without(tris, box)
        if both:
            tris = without(tris, _mirrored(box, ())[0])
    return tris


__all__ = ["CARVES", "LIFTS", "Lift", "carved", "lifted", "without"]

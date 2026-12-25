"""The Warlock's collision: the hull in cells, a convex hull round what each holds.

The model is one welded shell with hollows a hull would bridge (between a pod and the flank, under the fins, round the engines' bells),
so the cells are found by search: ``tools/refview/ea_warlock_collision.py`` cuts the ship until no cell's hull holds much open space
and writes them to ``ea_warlock_data/collision.json``. A cell is one or more boxes and belongs to one damage section.

A cell's hull goes round the skin its boxes hold and round the points inside the ship on the boxes' own sides, so it fills the solid and
not only its skin: a cell deep in the hull, with walls only at two of its sides, is still a full block.
"""

from __future__ import annotations

import functools
import json
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from .ea_warlock_strip import without

CELLS_FILE = Path(__file__).with_name("ea_warlock_data") / "collision.json"  # written by tools/refview/ea_warlock_collision.py
LINE_M = 2.0  # the inside test's lines stand this far apart
LAP_M = 3.0  # a box reaches this far into its neighbors, so the faces between two cells lie inside the hull, not on it
GRID_M = 12.0  # the spacing of the inside points on a box's sides
MIN_POINTS = 12
_COLUMNS, _HEIGHTS = 4096, 8192.0  # the line keys' packing: lines across, meters along


Hollow = tuple[float, float, float, float, float, float]  # x0, y0, z0, x1, y1, z1


def opened(tris: np.ndarray, hollows: Sequence[Hollow]) -> np.ndarray:
    """The skin's faces outside the hollows."""
    for x0, y0, z0, x1, y1, z1 in hollows:
        tris = without(tris, ((x0, x1), (y0, y1), (z0, z1)))
    return tris


class Solid:
    """What the skin holds. A point is inside when a line from it leaves the skin more often than it enters it, along at least two of
    the three axes: the model's few doubled and open faces fool one axis at a place, seldom two."""

    def __init__(self, tris: np.ndarray, hollows: Sequence[Hollow] = ()) -> None:
        self.hollows = np.asarray(hollows, dtype=float).reshape(-1, 6)  # what is open although the skin goes round it
        self.lo = tris.reshape(-1, 3).min(axis=0) - LINE_M
        self.axes = [self._crossings(tris, axis) for axis in range(3)]

    def _crossings(self, tris: np.ndarray, axis: int) -> tuple[int, int, np.ndarray, np.ndarray]:
        """Where the lines along an axis cross the skin: sorted keys (line, then height) and the running sum of the crossings' signs."""
        u, v = (k for k in range(3) if k != axis)
        a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
        normal = np.cross(b - a, c - a)[:, axis]
        keep = np.abs(normal) > 1e-9
        a, b, c, normal = a[keep], b[keep], c[keep], normal[keep]
        flat = np.stack([a[:, [u, v]], b[:, [u, v]], c[:, [u, v]]], axis=1)
        first = np.floor((flat.min(axis=1) - self.lo[[u, v]]) / LINE_M - 0.5).astype(int) + 1
        span = np.floor((flat.max(axis=1) - self.lo[[u, v]]) / LINE_M - 0.5).astype(int) - first + 1
        lines, heights, signs = [], [], []
        for du in range(int(span[:, 0].max(initial=0))):
            on_u = span[:, 0] > du
            for dv in range(int(span[on_u, 1].max(initial=0))):
                pick = np.flatnonzero(on_u & (span[:, 1] > dv))
                if not len(pick):
                    continue
                line = first[pick] + (du, dv)
                p = self.lo[[u, v]] + (line + 0.5) * LINE_M
                p0, e1, e2 = flat[pick, 0], flat[pick, 1] - flat[pick, 0], flat[pick, 2] - flat[pick, 0]
                d = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
                w1 = ((p[:, 0] - p0[:, 0]) * e2[:, 1] - (p[:, 1] - p0[:, 1]) * e2[:, 0]) / d
                w2 = (e1[:, 0] * (p[:, 1] - p0[:, 1]) - e1[:, 1] * (p[:, 0] - p0[:, 0])) / d
                hit = (w1 >= 0.0) & (w2 >= 0.0) & (w1 + w2 <= 1.0)
                pick, line, w1, w2 = pick[hit], line[hit], w1[hit], w2[hit]
                lines.append(line[:, 0] * _COLUMNS + line[:, 1])
                heights.append(a[pick, axis] * (1.0 - w1 - w2) + b[pick, axis] * w1 + c[pick, axis] * w2)
                signs.append(np.sign(normal[pick]))
        line, height, sign = np.concatenate(lines), np.concatenate(heights), np.concatenate(signs)
        order = np.lexsort((height, line))
        key = line[order].astype(np.float64) * _HEIGHTS + (height[order] - self.lo[axis])
        return u, v, key, np.concatenate([[0.0], np.cumsum(sign[order])])

    def holds(self, points: np.ndarray) -> np.ndarray:
        p = np.asarray(points, dtype=float).reshape(-1, 3)
        votes = np.zeros(len(p), dtype=int)
        for axis, (u, v, key, total) in enumerate(self.axes):
            line = np.floor((p[:, [u, v]] - self.lo[[u, v]]) / LINE_M).astype(np.int64)
            base = (line[:, 0] * _COLUMNS + line[:, 1]).astype(np.float64) * _HEIGHTS
            here = np.searchsorted(key, base + (p[:, axis] - self.lo[axis]), "right")
            end = np.searchsorted(key, base + _HEIGHTS, "left")
            votes += (total[end] - total[here]) > 0.5
        inside = votes >= 2
        for box in self.hollows:
            inside &= ~((p > box[:3]) & (p < box[3:])).all(axis=1)
        return inside


@functools.lru_cache(maxsize=1)
def cells() -> tuple[tuple[str, tuple[tuple[float, ...], ...]], ...]:
    """Every cell: its section and its boxes (x0, y0, z0, x1, y1, z1)."""
    return tuple((str(c["section"]), tuple(tuple(float(v) for v in box) for box in c["boxes"])) for c in json.loads(CELLS_FILE.read_text(encoding="utf-8")))


def _sides(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """Points on a box's six sides, at most ``GRID_M`` apart."""
    marks = [np.linspace(lo[k], hi[k], max(2, int(np.ceil((hi[k] - lo[k]) / GRID_M)) + 1)) for k in range(3)]
    out = []
    for axis in range(3):
        u, v = (k for k in range(3) if k != axis)
        a, b = (g.ravel() for g in np.meshgrid(marks[u], marks[v], indexing="ij"))
        for end in (lo[axis], hi[axis]):
            side = np.empty((len(a), 3))
            side[:, u], side[:, v], side[:, axis] = a, b, end
            out.append(side)
    return np.concatenate(out)


def pieces(tris: np.ndarray, hollows: Sequence[Hollow] = ()) -> list[tuple[str, np.ndarray]]:
    """Each cell's section and the points its hull goes round: ``tris`` is the closed skin, ``hollows`` the boxes left open in it."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    solid = Solid(tris, hollows)
    tris = opened(tris, hollows)
    low, high = tris.min(axis=1), tris.max(axis=1)
    out = []
    for section, boxes in cells():
        points = []
        for box in boxes:
            lo, hi = np.asarray(box[:3]) - LAP_M, np.asarray(box[3:]) + LAP_M
            held = tris[np.all((low <= hi) & (high >= lo), axis=1)]
            for axis in range(3):
                held = clip_slab(held, axis, lo[axis], hi[axis]) if len(held) else held
            sides = _sides(lo, hi)
            points += [held.reshape(-1, 3), sides[solid.holds(sides)]]
        if not points:
            continue
        cloud = np.unique(np.round(np.concatenate(points), 3), axis=0)
        if len(cloud) >= MIN_POINTS and np.ptp(cloud, axis=0).min() >= 0.5:
            out.append((section, cloud))
    return out

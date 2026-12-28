"""The dark between the Narn G'Quan's machinery. The game draws no shadow a capital casts on itself, so the shade of the two trenches is
painted: darker with depth below the trench's rim, and darker the less open sky a point sees within :data:`REACH_M` (behind pipes, in
corners, where parts meet).

How open a place is comes from a grid of voxels round the trenches: from each voxel, how far it is to the next face along 26 directions.
"""

from __future__ import annotations

import functools
import itertools
from typing import NamedTuple

import numpy as np

from . import narn_gquan_hull as hull
from .centauri_primus_marks import _hit

LO, HI = np.array([-111.0, -69.0, 111.0]), np.array([111.0, 69.0, 1080.0])  # the box round the trenches
VOXEL_M, REACH_M, OFF_M = 1.5, 27.0, 2.2  # a voxel, how far a direction is followed, and how far off its face a point looks round
# The trenches' edges off the middle by z, and how deep under them it is as dark as it gets.
EDGE = ((0.0, 66.8), (303.0, 66.8), (318.0, 82.7), (484.5, 82.7), (634.1, 97.3), (819.8, 97.3), (836.2, 78.9), (1150.0, 78.9))
DEEP_M, DEEP_SHADE = 46.0, 0.72
OPEN = (0.34, 0.86)  # as open as a corner between two pipes, and as a pipe's back


class Grid(NamedTuple):
    """How far it is free round every voxel of a box: the box's low corner, the directions, and along each the free way as a share of the
    reach (a byte)."""

    lo: np.ndarray
    ways: np.ndarray
    free: np.ndarray


def _filled(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """Which voxels of the box a face passes through."""
    shape = np.round((hi - lo) / VOXEL_M).astype(int)
    out = np.zeros(shape, dtype=bool)
    tris = tris[(tris.max(axis=1) > lo).all(axis=1) & (tris.min(axis=1) < hi).all(axis=1)]
    a, u, v = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    longest = np.sqrt(np.maximum((u * u).sum(axis=1), np.maximum((v * v).sum(axis=1), ((u - v) ** 2).sum(axis=1))))
    steps = np.maximum(np.ceil(longest / (0.6 * VOXEL_M)).astype(int), 1)
    for n in np.unique(steps):  # points over each face, no further apart than a voxel
        mine = np.flatnonzero(steps == n)
        i, j = (g.reshape(-1) for g in np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij"))
        i, j = i[i + j <= n] / n, j[i + j <= n] / n
        for some in np.array_split(mine, len(mine) * len(i) // 2_000_000 + 1):
            p = (a[some][:, None] + i[None, :, None] * u[some][:, None] + j[None, :, None] * v[some][:, None]).reshape(-1, 3)
            k = np.floor((p - lo) / VOXEL_M).astype(int)
            k = k[((k >= 0) & (k < shape)).all(axis=1)]
            out[k[:, 0], k[:, 1], k[:, 2]] = True
    return out


def grid_of(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> Grid:
    """The free ways in a box among faces (``(k, 3, 3)``)."""
    filled = _filled(tris, lo, hi)
    ways = np.array([w for w in itertools.product((-1, 0, 1), repeat=3) if any(w)])
    lengths = np.sqrt((ways * ways).sum(axis=1)) * VOXEL_M
    out = np.empty((len(ways), *filled.shape), dtype=np.uint8)
    for k, (way, length) in enumerate(zip(ways, lengths, strict=True)):
        count = int(np.ceil(REACH_M / length))
        free = np.where(filled, 0, count).astype(np.uint8)
        here = tuple(slice(max(0, -w), filled.shape[a] - max(0, w)) for a, w in enumerate(way))
        there = tuple(slice(max(0, w), filled.shape[a] - max(0, -w)) for a, w in enumerate(way))
        for _ in range(count):
            free[here] = np.minimum(free[here], np.where(filled[here], 0, free[there] + 1))
        out[k] = np.round(free * (255.0 / count))
    return Grid(lo, ways / np.sqrt((ways * ways).sum(axis=1, keepdims=True)), out)


@functools.lru_cache(maxsize=1)
def _trenches() -> Grid:
    return grid_of(np.concatenate([p[..., :3] for _, parts in hull.regions().values() for _, p in parts]), LO, HI)


def openness(p: np.ndarray, n: np.ndarray, grid: Grid | None = None) -> np.ndarray:
    """How much of the half sky over each point's face is free, 0 to 1; outside the grid all of it. Without a grid: in the G'Quan's trenches."""
    lo, ways, free = grid or _trenches()
    out = np.ones(len(p))
    at = (p + OFF_M * n - lo) / VOXEL_M - 0.5
    inside = np.flatnonzero(((at > 0.0) & (at < np.array(free.shape[1:]) - 1.001)).all(axis=1))
    for some in np.array_split(inside, len(inside) // 400_000 + 1):
        k = np.floor(at[some]).astype(int)
        f = at[some] - k
        total, weight = np.zeros(len(some)), np.zeros(len(some))
        corners = [(tuple(k[:, a] + c[a] for a in range(3)), np.prod([f[:, a] if c[a] else 1.0 - f[:, a] for a in range(3)], axis=0)) for c in itertools.product((0, 1), repeat=3)]
        for d, way in enumerate(ways):
            w = np.maximum(n[some] @ way, 0.0)
            near = sum(share * free[d][idx] for idx, share in corners) / 255.0
            total, weight = total + w * np.sqrt(near), weight + w
        out[some] = total / np.maximum(weight, 1e-9)
    return out


@functools.lru_cache(maxsize=1)
def _rim() -> tuple[np.ndarray, np.ndarray]:
    """The height of the hull's skin beside the trenches, by z."""
    z = np.arange(130.0, 1061.0, 15.0)
    x = np.interp(z, *np.array(EDGE).T) + 3.0
    far = _hit(hull.hull_shell(), np.column_stack([x, np.full(len(z), 120.0), z]), np.tile([0.0, -1.0, 0.0], (len(z), 1)))
    return z, 120.0 - far


def depth(p: np.ndarray) -> np.ndarray:
    """How deep points lie under the trench's rim, upper or lower side, m; below 0 for what stands over it."""
    return np.interp(p[:, 2], *_rim()) - np.abs(p[:, 1])


def shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The painted dark, 0 to 1."""
    t = np.clip(depth(p) / DEEP_M, 0.0, 1.0)
    corner = np.clip((openness(p, n) - OPEN[0]) / (OPEN[1] - OPEN[0]), 0.0, 1.0)
    return 1.0 - (1.0 - DEEP_SHADE * t * (2.0 - t)) * (0.04 + 0.96 * corner * np.sqrt(corner))


__all__ = ["EDGE", "Grid", "OPEN", "depth", "grid_of", "openness", "shade"]

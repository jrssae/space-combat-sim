"""Walls for the boxes cut out of the Warlock's hull (``parts/ea_warlock_strip.py``): a cut opens a closed shell, and an eye that looks into
the opening would see the shell's far side from behind, which is not drawn. :func:`wall` fills the solid's own outline in the cut's plane.

A wall stands a little back from the cut, so the skin runs past its edge and leaves no slit, and nothing shares a plane with the parts
that stand in the box.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.fbx import ear_clip
from ..core.portable_math import hypot

BACK_M = 0.15  # how far behind the cut a wall stands
ROUGH_M = 0.25  # how far a wall's outline may leave the skin's
LEAST_M2 = 1.0
Box = tuple[tuple[float, float], tuple[float, float], tuple[float, float]]


def section(tris: np.ndarray, axis: int, at: float) -> list[np.ndarray]:
    """The closed rings in which a plane cuts a closed solid, in the two other axes, all with the solid on the same side."""
    off = tris[:, :, axis] - at
    off = np.where(np.abs(off) < 1e-7, 1e-7, off)
    cut = (off.min(axis=1) < 0.0) & (off.max(axis=1) > 0.0)
    after: dict[tuple, list[tuple]] = {}
    points: dict[tuple, np.ndarray] = {}
    for tri, d in zip(tris[cut], off[cut], strict=True):
        ends = {}
        for a in range(3):
            b = (a + 1) % 3
            if (d[a] < 0.0) != (d[b] < 0.0):
                low, high = (a, b) if d[a] < 0.0 else (b, a)
                edge = tuple(np.round(np.concatenate([tri[low], tri[high]]), 4).tolist())  # both faces of an edge name it alike
                points[edge] = np.delete(tri[low] + (tri[high] - tri[low]) * (d[low] / (d[low] - d[high])), axis)
                ends[d[a] < 0.0] = edge
        after.setdefault(ends[False], []).append(ends[True])
    out = []
    while after:
        edge, ring = next(iter(after)), []
        while edge in after:
            ring.append(points[edge])
            following = after[edge].pop()
            if not after[edge]:
                del after[edge]
            edge = following
        out.append(np.array(ring))
    return out


def clipped(rings: Sequence[np.ndarray], axis: int, at: float, sign: float) -> list[np.ndarray]:
    """What lies below a line across ``axis`` (``sign`` 1) or above it (-1), closed along the line."""
    out, chains = [], []
    for ring in rings:
        off = sign * (ring[:, axis] - at)
        off = np.where(np.abs(off) < 1e-9, -1e-9, off)
        kept, count = off < 0.0, len(ring)
        if kept.all():
            out.append(ring)
            continue
        cross = lambda i, j: ring[i] + (ring[j] - ring[i]) * (off[i] / (off[i] - off[j]))  # noqa: B023, E731
        for first in np.flatnonzero(kept & ~np.roll(kept, 1)).tolist():
            chain, k = [cross(first - 1, first)], first
            while kept[k % count]:
                chain.append(ring[k % count])
                k += 1
            chains.append(np.array([*chain, cross((k - 1) % count, k % count)]))
    # Along the line, each chain's end is joined to the start next to it.
    mate: dict[tuple[int, int], tuple[int, int]] = {}
    waiting: list[tuple[float, int, int]] = []
    for place in sorted((float(chain[end][1 - axis]), k, end) for k, chain in enumerate(chains) for end in (0, -1)):
        if waiting and waiting[-1][2] != place[2]:
            other = waiting.pop()
            mate[place[1:]], mate[other[1:]] = other[1:], place[1:]
        else:
            waiting.append(place)
    left = set(range(len(chains)))
    while left:
        k = first = min(left)
        ring = []
        while k in left:
            left.discard(k)
            ring.append(chains[k])
            k = mate[(k, -1)][0]
        if k != first:
            raise ValueError("a cut through the solid does not close")
        out.append(np.concatenate(ring))
    return out


def _area(ring: np.ndarray) -> float:
    after = np.roll(ring, -1, axis=0)
    return 0.5 * float((ring[:, 0] * after[:, 1] - after[:, 0] * ring[:, 1]).sum())


def _simpler(ring: np.ndarray, rough_m: float) -> np.ndarray:
    """The ring without the corners that lie within ``rough_m`` of the line between their neighbors."""

    def between(a: int, b: int) -> list[int]:
        if b <= a + 1:
            return []
        way, rest = ring[b % len(ring)] - ring[a], ring[a + 1:b] - ring[a]
        long = float(hypot(way[0], way[1]))
        off = np.abs(rest[:, 0] * way[1] - rest[:, 1] * way[0]) / long if long > 1e-6 else hypot(rest[:, 0], rest[:, 1])
        k = a + 1 + int(off.argmax())
        return [] if off.max() < rough_m else [*between(a, k), k, *between(k, b)]

    away = ring - ring[0]
    far = int(hypot(away[:, 0], away[:, 1]).argmax())
    return ring[[0, *between(0, far), far, *between(far, len(ring))]] if far else ring[:1]


def _inside(point: np.ndarray, ring: np.ndarray) -> bool:
    a, b = ring, np.roll(ring, -1, axis=0)
    over = (a[:, 1] > point[1]) != (b[:, 1] > point[1])
    x = a[over, 0] + (b[over, 0] - a[over, 0]) * (point[1] - a[over, 1]) / (b[over, 1] - a[over, 1])
    return bool(np.count_nonzero(point[0] < x) % 2)


def _with_hole(ring: np.ndarray, hole: np.ndarray) -> np.ndarray:
    """One ring that runs round the outline, over to the hole, round it and back."""
    i = int(hole[:, 0].argmax())
    away = ring - hole[i]
    j = int(hypot(away[:, 0], away[:, 1]).argmin())
    return np.concatenate([ring[:j + 1], np.roll(hole, -i, axis=0), hole[i:i + 1], ring[j:]])


def wall(solid: np.ndarray, box: Box, axis: int, high: bool, back_m: float = BACK_M, rough_m: float = ROUGH_M) -> np.ndarray:
    """The triangles that close one side of a box cut out of a closed solid, facing into the box."""
    at = box[axis][1] + back_m if high else box[axis][0] - back_m
    u, v = (k for k in range(3) if k != axis)
    rings = section(solid, axis, at)
    for k, along in enumerate((u, v)):  # as far as the neighboring walls, which stand back too
        rings = clipped(clipped(rings, k, box[along][0] - back_m, -1.0), k, box[along][1] + back_m, 1.0)
    rings = [r for ring in rings if abs(_area(ring)) > LEAST_M2 for r in [_simpler(ring, rough_m)] if len(r) > 2 and abs(_area(r)) > LEAST_M2]
    way = -1.0 if axis == 1 else 1.0  # which way round the solid's outer rings run
    outer = [r for r in rings if _area(r) * way > 0.0]
    for hole in (r for r in rings if _area(r) * way <= 0.0):
        k = next((k for k, ring in enumerate(outer) if _inside(hole[0], ring)), None)
        if k is not None:
            outer[k] = _with_hole(outer[k], hole)
    out = []
    for ring in outer:
        points = np.insert(ring, axis, at, axis=1)
        out += [points[list(ear)] for ear in ear_clip(points)]
    tris = np.array(out).reshape(-1, 3, 3)
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])[:, axis]
    tris, n = tris[np.abs(n) > 1e-6], n[np.abs(n) > 1e-6]
    wrong = n * (-1.0 if high else 1.0) < 0.0
    tris[wrong] = tris[wrong][:, ::-1]
    return tris


__all__ = ["BACK_M", "wall"]

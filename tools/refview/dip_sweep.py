"""How far a gun pair on a stand may dip over its own hull: the pair's solid parts posed bearing by bearing and tilt by tilt against
points on the hull's faces. A hull's floor by bearing (its hardpoint's ``arc.floor_deg``) is read off it and tested with it."""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from tools.procgen.core.collision import Shape

SPACING_M = 0.45  # between two points on a face
CELL_M = 0.3  # points nearer than this are one
PIECE_M = 15.0  # a face reaching farther than this from its middle is cut up first


def _points(triangles: np.ndarray) -> np.ndarray:
    """Points on ``triangles`` (n, 3, 3), no farther than :data:`SPACING_M` apart along any edge."""
    a, ab, ac = triangles[:, 0], triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0]
    longest = np.max([np.linalg.norm(e, axis=1) for e in (ab, ac, ab - ac)], axis=0)
    parts, out = np.maximum(1, np.ceil(longest / SPACING_M).astype(int)), []
    for k in np.unique(parts):
        i, j = np.nonzero(np.add.outer(np.arange(k + 1), np.arange(k + 1)) <= k)
        of = parts == k
        out.append((a[of][:, None] + ab[of][:, None] * (i / k)[None, :, None] + ac[of][:, None] * (j / k)[None, :, None]).reshape(-1, 3))
    return np.concatenate(out)


def hull_points(triangles: np.ndarray, pivot: Sequence[float], up: Sequence[float], reach: float, below: float = 30.0) -> np.ndarray:
    """Points on the hull's faces that a pair turning about ``pivot`` could meet: within ``reach`` of it and no more than ``below``
    under it along ``up``; relative to the pivot."""
    way_up = np.asarray(up, dtype=float)
    t = np.asarray(triangles, dtype=float) - np.asarray(pivot, dtype=float)
    small, out = [], []
    while len(t):  # what is out of reach is dropped, and a big face cut in four until it is small
        middle = t.mean(axis=1)
        size = np.linalg.norm(t - middle[:, None], axis=2).max(axis=1)
        near = (np.linalg.norm(middle, axis=1) - size < reach) & ((t @ way_up).max(axis=1) > -below)
        small.append(t[near & (size <= PIECE_M)])
        a, b, c = np.moveaxis(t[near & (size > PIECE_M)], 1, 0)
        ab, bc, ca = 0.5 * (a + b), 0.5 * (b + c), 0.5 * (c + a)
        t = np.concatenate([np.stack(corners, axis=1) for corners in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))])
    for piece in small:
        for k in range(0, len(piece), 2000):
            p = _points(piece[k : k + 2000])
            p = p[(np.linalg.norm(p, axis=1) < reach) & (p @ way_up > -below)]
            if len(p):
                out.append(p[np.unique(np.floor(p / CELL_M).astype(np.int64), axis=0, return_index=True)[1]])
    return np.concatenate(out) if out else np.empty((0, 3))


def is_clear(points: np.ndarray, shapes: Sequence[Shape], up: Sequence[float], pin_z: float, bearing_deg: float, tilt_deg: float, spare_m: float, side: float = 1.0) -> bool:
    """Whether the pair stays ``spare_m`` off ``points`` when it points ``bearing_deg`` from dead ahead round to starboard (``side`` -1: to
    port) and tilts ``tilt_deg`` away from its base. ``shapes`` are what tilts, about a pin ``pin_z`` aft of the turning axis."""
    turn, lift, way_up = np.radians(bearing_deg), np.radians(tilt_deg), np.asarray(up, dtype=float)
    aft = -np.array([side * np.sin(turn), 0.0, -np.cos(turn)])
    x, y, z = points @ np.cross(way_up, aft), points @ way_up, points @ aft - pin_z
    posed = np.stack([x, y * np.cos(lift) + z * np.sin(lift), z * np.cos(lift) - y * np.sin(lift)], axis=1)
    for shape in shapes:
        lo, hi = shape.bounds()
        near = posed[((posed > lo - spare_m) & (posed < hi + spare_m)).all(axis=1)]
        if len(near) and float(shape.distance(near).min()) < spare_m:
            return False
    return True


__all__ = ["hull_points", "is_clear"]

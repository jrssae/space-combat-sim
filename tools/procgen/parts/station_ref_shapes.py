"""Convex collision shapes measured from a mesh: how ``station_ref_collision.py`` turns the reference station's triangles into the
few hulls the game collides with.

A round body becomes frusta along a radius profile measured round its axis. Everything else is a cloud of points on the surface,
split by axis-aligned planes until no hull stands further off the mesh than asked, worst first, inside a budget.
"""

from __future__ import annotations

import itertools
import math
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field

import numpy as np

from ..core import collision as col
from ..core.far_mesh import components
from ..core.portable_math import hypot

ARC_POINTS = 16  # corners on each end of a half frustum: two halves make a ring of 30 sides, inside a hull's 32 points
LAP_M = 12.0  # neighbours cut from one part share this much, so the gap between two sample points is never a gap between shapes
CANDIDATES = 14  # planes tried along each axis for a cut
GRID = 16  # sample points a side when a hull's volume is estimated
SEARCH_POINTS = 4000  # of a cloud's points, about how many a cut is chosen by
SEARCH_HULL_POINTS = 16  # corners of a hull while the cuts are looked for
SPACING_M = 25.0  # how finely a hull's surface is checked against the mesh


Buried = Callable[[np.ndarray], np.ndarray]  # which of the points given lie inside some other body


def nothing(points: np.ndarray) -> np.ndarray:
    return np.zeros(len(points), dtype=bool)


def _directions() -> np.ndarray:
    """Directions spread over half a sphere (the other half is their opposites)."""
    out = [v for v in itertools.product((-2, -1, 0, 1, 2), repeat=3) if any(v) and math.gcd(*v) == 1 and v > (0, 0, 0)]
    return np.array(out, dtype=float) / np.linalg.norm(out, axis=1)[:, None]


DIRECTIONS = _directions()
CELLS = (np.stack(np.meshgrid(*([np.arange(GRID)] * 3), indexing="ij"), axis=-1).reshape(-1, 3) + 0.5) / GRID


def hull_volume(points: np.ndarray) -> float:
    """About the volume of the points' convex hull: the share of their box inside every plane square to ``DIRECTIONS``."""
    if len(points) < 4:
        return 0.0
    lo, hi = points.min(axis=0), points.max(axis=0)
    at = points @ DIRECTIONS.T
    cells = (lo + CELLS * (hi - lo)) @ DIRECTIONS.T
    inside = np.all((cells >= at.min(axis=0)) & (cells <= at.max(axis=0)), axis=1)
    return float(np.prod(np.maximum(hi - lo, 1.0)) * inside.mean())


def samples(triangles: np.ndarray, step: float, voxel: float) -> np.ndarray:
    """Points all over the triangles no farther apart than about ``step``, at most one a ``voxel``."""
    return col._thinned(col.surface_probes(triangles, step), voxel)


# --- round bodies ---------------------------------------------------------------------------------------------------------------


def radius_profile(points: np.ndarray, z0: float, z1: float, slab: float, share: float, bins: int = 64) -> np.ndarray:
    """The round body's radius against z, ``(n, 2)``: in each slab the outermost point of every bin round the axis, and of those the
    one that ``share`` of the bins stay inside, so parts standing on the body do not widen it."""
    n = max(1, round((z1 - z0) / slab))
    k = np.floor((points[:, 2] - z0) / (z1 - z0) * n).astype(int)
    mine = (k >= 0) & (k < n)
    bin_of = (np.arctan2(points[mine, 1], points[mine, 0]) / (2.0 * np.pi) * bins).astype(int) % bins
    widest = np.zeros((n, bins))
    np.maximum.at(widest, (k[mine], bin_of), hypot(points[mine, 0], points[mine, 1]))
    r = np.quantile(widest, share, axis=1)
    return np.column_stack([z0 + (np.arange(n) + 0.5) * (z1 - z0) / n, r])


def simplified(profile: np.ndarray, tol: float) -> np.ndarray:
    """The profile's points that matter: every point left out lies within ``tol`` of the line between its neighbours kept."""
    a, b = profile[0], profile[-1]
    if len(profile) < 3:
        return profile
    line = a[1] + (b[1] - a[1]) * (profile[:, 0] - a[0]) / (b[0] - a[0])
    off = np.abs(profile[:, 1] - line)
    worst = int(np.argmax(off))
    if off[worst] <= tol:
        return np.stack([a, b])
    return np.concatenate([simplified(profile[: worst + 1], tol)[:-1], simplified(profile[worst:], tol)])


def outside(profile: np.ndarray, points: np.ndarray) -> np.ndarray:
    """How far each point lies outside the round body's side (negative inside it), infinite past its ends."""
    r, z = hypot(points[:, 0], points[:, 1]), points[:, 2]
    return np.where((z >= profile[0, 0]) & (z <= profile[-1, 0]), r - np.interp(z, profile[:, 0], profile[:, 1]), np.inf)


def frustum(z0: float, r0: float, z1: float, r1: float, sides: int = ARC_POINTS) -> np.ndarray:
    """A frustum about the axis, its sides as far outside the round as inside it."""
    a = 2.0 * math.pi * np.arange(sides) / sides
    ease = math.cos(math.pi / sides) ** -0.5
    return np.concatenate([np.column_stack([r * ease * np.cos(a), r * ease * np.sin(a), np.full(sides, z)]) for z, r in ((z0, r0), (z1, r1))])


def half_frusta(z0: float, r0: float, z1: float, r1: float) -> list[np.ndarray]:
    """A frustum about the axis as two halves, its sides as far outside the round as inside it."""
    ease = math.cos(0.5 * math.pi / (ARC_POINTS - 1)) ** -0.5
    out = []
    for start in (0.0, math.pi):
        a = start + np.linspace(0.0, math.pi, ARC_POINTS)
        out.append(np.concatenate([np.column_stack([r * ease * np.cos(a), r * ease * np.sin(a), np.full(len(a), z)])
                                   for z, r in ((z0, r0), (z1, r1))]))
    return out


# --- everything else ------------------------------------------------------------------------------------------------------------


@dataclass
class Leaf:
    """Points that become one hull, and the planes they were cut at (a hull's face on one of those is inside the part)."""

    label: str
    points: np.ndarray
    lo: np.ndarray = field(default_factory=lambda: np.full(3, -np.inf))
    hi: np.ndarray = field(default_factory=lambda: np.full(3, np.inf))
    shape: col.Shape | None = None
    excess: float = 0.0


def clusters(points: np.ndarray, cell: float) -> list[np.ndarray]:
    """The points in groups that keep at least about ``cell`` apart, the largest first."""
    ijk = np.floor(points / cell).astype(np.int64)
    cells, home = np.unique(ijk, axis=0, return_inverse=True)
    index = {tuple(c): k for k, c in enumerate(cells.tolist())}
    links = [(k, other, other) for k, c in enumerate(cells.tolist())
             for d in itertools.product((-1, 0, 1), repeat=3) if d > (0, 0, 0)
             and (other := index.get((c[0] + d[0], c[1] + d[1], c[2] + d[2]))) is not None]
    label = components(np.array(links, dtype=np.int64).reshape(-1, 3), len(cells))[home.reshape(-1)]
    return sorted((points[label == k] for k in np.unique(label)), key=len, reverse=True)


def best_cut(leaf: Leaf) -> tuple[int, float] | None:
    """The plane (axis, where) whose two sides' hulls hold the least volume together, or None when none leaves two real parts."""
    best, found = np.inf, None
    own = leaf.points[np.all((leaf.points >= leaf.lo) & (leaf.points <= leaf.hi), axis=1)]
    if len(own) < 8:
        return None
    own = own[:: max(1, len(own) // SEARCH_POINTS)]
    lo, hi = own.min(axis=0), own.max(axis=0)
    for axis in range(3):
        if hi[axis] - lo[axis] < 4.0 * LAP_M:
            continue
        v = own[:, axis]
        for at in lo[axis] + (hi[axis] - lo[axis]) * np.arange(1, CANDIDATES) / CANDIDATES:
            below, above = own[v < at], own[v >= at]
            total = hull_volume(below) + hull_volume(above)
            if min(len(below), len(above)) >= 4 and total < best:
                best, found = total, (axis, float(at))
    return found


def cut(leaf: Leaf, axis: int, at: float) -> list[Leaf]:
    out = []
    v = leaf.points[:, axis]
    for side, keep in ((-1, v < at + LAP_M), (1, v >= at - LAP_M)):
        lo, hi = leaf.lo.copy(), leaf.hi.copy()
        (hi if side < 0 else lo)[axis] = at
        out.append(Leaf(leaf.label, leaf.points[keep], lo, hi))
    return out


def measure(leaf: Leaf, cloud: np.ndarray, buried: Buried, max_points: int = SEARCH_HULL_POINTS) -> Leaf:
    """Gives the leaf its hull and how far that stands off the mesh (``cloud``), leaving out its faces on the cuts and whatever is
    ``buried`` in another body."""
    pts = leaf.points
    if np.any(np.ptp(pts, axis=0) < 1.0):  # a plate seen edge on still needs a thickness
        pts = np.concatenate([pts - 0.5, pts + 0.5])
    leaf.shape = col.hull(leaf.label, pts, max_points, strict=False)  # approximates the mesh: not strict (the excess measures it)
    skin = leaf.shape.surface_points(SPACING_M)
    inside = np.any((skin < leaf.lo + LAP_M + 2.0) & (skin > leaf.lo - LAP_M - 2.0), axis=1) | np.any(
        (skin > leaf.hi - LAP_M - 2.0) & (skin < leaf.hi + LAP_M + 2.0), axis=1)
    skin = skin[~inside]
    skin = skin[~buried(skin)]
    if len(skin):
        lo, hi = skin.min(axis=0) - 150.0, skin.max(axis=0) + 150.0
        near = cloud[np.all((cloud >= lo) & (cloud <= hi), axis=1)]
        leaf.excess = float(col.nearest_distance(skin, near, SPACING_M).max()) if len(near) else 150.0
    return leaf


def decompose(leaves: Sequence[Leaf], budget: int, tol: float, cloud: np.ndarray, buried: Buried = nothing) -> list[Leaf]:
    """Cuts the leaves, the one standing furthest off the mesh first, until none stands more than ``tol`` off it or there are
    ``budget`` of them."""
    done = [measure(leaf, cloud, buried) for leaf in leaves]
    final: set[int] = set()
    while len(done) < budget:
        order = sorted((k for k in range(len(done)) if id(done[k]) not in final and done[k].excess > tol), key=lambda k: -done[k].excess)
        if not order:
            break
        leaf = done[order[0]]
        found = best_cut(leaf)
        if found is None:
            final.add(id(leaf))
            continue
        done[order[0] : order[0] + 1] = [measure(half, cloud, buried) for half in cut(leaf, *found)]
    return [measure(leaf, cloud, buried, col.MAX_HULL_POINTS) for leaf in done]


__all__ = ["LAP_M", "Leaf", "best_cut", "clusters", "cut", "decompose", "frustum", "half_frusta", "hull_volume", "measure", "outside", "radius_profile",
           "samples", "simplified"]

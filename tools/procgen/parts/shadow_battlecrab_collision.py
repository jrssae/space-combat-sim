"""The Shadow battlecrab body's collision: convex hulls cut where the body is hollow, joined where it is solid.

The body is one smooth shape with deep hollows between its lobes, above all on the underside. A hull round a share of it
stands off the skin wherever that share holds a hollow, so the shares are chosen by what their hulls measure against the
body's own field (``parts/shadow_battlecrab_hull.body_field``), not by how their points lie:

* a share whose hull stands further off the body than the tolerance is cut by the plane that leaves the two hulls standing
  off least, of a spread of planes across 13 directions, among them the ones through the place it stands off most (the
  bottom of its deepest hollow);
* when every share is within the tolerance, or there are as many as allowed, neighbors are joined again wherever their
  common hull still is: the solid middle ends as a few big hulls, the hollows keep their small ones.

The starboard half is cut and the port half mirrors it, so both sides collide alike; a hull on the middle line is joined
with its twin where the tolerance allows.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core import collision as col
from ..core import sdf

GRID_M = 4.0  # the inside points' spacing
PROBE_M = 3.0  # the spacing of the points a hull is measured at
CUTS = (0.35, 0.5, 0.65)  # where along a share's extent a plane is tried, besides through its deepest hollow
# The planes' directions: the axes, the diagonals of the faces and of the cube.
WAYS = np.array([w for w in np.stack(np.meshgrid([-1.0, 0.0, 1.0], [-1.0, 0.0, 1.0], [0.0, 1.0], indexing="ij"), axis=-1).reshape(-1, 3)
                 if (w[2] > 0.0 or w[1] > 0.0 or (w[1] == 0.0 and w[0] > 0.0))])
WAYS = WAYS / np.linalg.norm(WAYS, axis=1, keepdims=True)
MIN_POINTS = 24
MIN_SPAN_M = 8.0  # a share is not cut thinner than this
SEARCH_CORNERS = 20  # a hull's corners while the cuts are searched; the kept hulls get the budget's


@dataclass
class _Share:
    points: np.ndarray
    excess: float  # how far its hull stands off the body at its worst
    worst_at: np.ndarray  # and where


def _hull(name: str, points: np.ndarray, corners: int) -> col.Shape:
    return col.hull(name, points, corners, strict=False)


def stands_off(shape: col.Shape, body: sdf.Field, probe_m: float = PROBE_M) -> float:
    """How far the shape's surface stands off the body at its worst, meters (0 when it is inside or on the skin)."""
    return max(float(body(shape.surface_points(probe_m)).max()), 0.0)


def _share(points: np.ndarray, body: sdf.Field) -> _Share:
    probes = _hull("share", points, SEARCH_CORNERS).surface_points(PROBE_M)
    off = body(probes)
    worst = int(np.argmax(off))
    return _Share(points, max(float(off[worst]), 0.0), probes[worst])


def _cut(share: _Share, body: sdf.Field, overlap_m: float) -> tuple[_Share, _Share] | None:
    """The share cut in two by the plane that leaves the least standing off (the worse half first, then both together).
    The halves share a band at the cut."""
    best: tuple[tuple[float, float], tuple[_Share, _Share]] | None = None
    for way in WAYS:
        along = share.points @ way
        lo, hi = float(along.min()), float(along.max())
        if hi - lo < 2.0 * MIN_SPAN_M:
            continue
        for at in (*(lo + t * (hi - lo) for t in CUTS), float(share.worst_at @ way)):
            if not lo + MIN_SPAN_M <= at <= hi - MIN_SPAN_M:
                continue
            below, above = share.points[along < at + overlap_m], share.points[along > at - overlap_m]
            if min(len(below), len(above)) < MIN_POINTS:
                continue
            try:
                halves = (_share(below, body), _share(above, body))
            except ValueError:  # a sliver with no volume
                continue
            score = (max(halves[0].excess, halves[1].excess), halves[0].excess + halves[1].excess)
            if best is None or score < best[0]:
                best = (score, halves)
    return None if best is None else best[1]


def _touch(a: _Share, b: _Share, reach: float) -> bool:
    return bool(np.all(a.points.min(axis=0) <= b.points.max(axis=0) + reach) and np.all(b.points.min(axis=0) <= a.points.max(axis=0) + reach))


def _joined(shares: list[_Share], body: sdf.Field, tolerance_m: float) -> list[_Share]:
    """The shares with every pair of neighbors joined whose common hull stands off no more than the tolerance; the pair
    that stands off least goes first."""
    out = list(shares)
    tried: dict[tuple[int, int], float] = {}
    while True:
        best: tuple[float, int, int, _Share] | None = None
        for i in range(len(out)):
            for j in range(i + 1, len(out)):
                key = (id(out[i]), id(out[j]))
                if key in tried or not _touch(out[i], out[j], GRID_M):
                    continue
                both = _share(np.unique(np.concatenate([out[i].points, out[j].points]), axis=0), body)
                tried[key] = both.excess
                if both.excess <= tolerance_m and (best is None or both.excess < best[0]):
                    best = (both.excess, i, j, both)
        if best is None:
            return out
        _, i, j, both = best
        out[i] = both
        del out[j]


def shares(points: np.ndarray, body: sdf.Field, tolerance_m: float, max_shares: int, overlap_m: float) -> list[_Share]:
    """The points' convex shares: cut where they stand off the body, joined again where they need not have been."""
    out = [_share(points, body)]
    stuck: set[int] = set()
    while len(out) < max_shares:
        open_ = [k for k in range(len(out)) if id(out[k]) not in stuck and out[k].excess > tolerance_m]
        if not open_:
            break
        worst = max(open_, key=lambda k: out[k].excess)
        halves = _cut(out[worst], body, overlap_m)
        if halves is None:  # too small to cut again
            stuck.add(id(out[worst]))
            continue
        out[worst:worst + 1] = list(halves)
    return _joined(out, body, tolerance_m)


def body_shapes(name: str, skin: np.ndarray, body: sdf.Field, band: tuple[float, float], tolerance_m: float, max_shapes: int, corners: int,
                overlap_m: float = 3.0) -> list[col.Shape]:
    """The hulls of the body's share between the heights ``band`` (y), named ``<name>_00``, ...: the starboard ones, each
    port twin after its own, and one hull for a pair on the middle line that may be joined. ``skin`` are the body's skin
    points; points inside it are added, so a cut's face is a solid one."""
    grid = np.stack(np.meshgrid(*(np.arange(lo, hi, GRID_M) for lo, hi in zip(body.lo, body.hi, strict=True)), indexing="ij"), axis=-1).reshape(-1, 3)
    inside = grid[body(grid) < -0.25 * GRID_M]
    cloud = np.concatenate([np.asarray(skin, dtype=float).reshape(-1, 3), inside])
    cloud = cloud[(cloud[:, 1] >= band[0] - overlap_m) & (cloud[:, 1] <= band[1] + overlap_m) & (cloud[:, 0] >= -overlap_m)]
    mirror = np.array([-1.0, 1.0, 1.0])
    out: list[col.Shape] = []
    for share in shares(cloud, body, tolerance_m, max(1, max_shapes // 2), overlap_m):
        twin = share.points * mirror
        if share.points[:, 0].min() <= 0.0:
            both = np.unique(np.concatenate([share.points, twin]), axis=0)
            whole = _hull(f"{name}_{len(out):02d}", both, corners)
            if stands_off(whole, body) <= tolerance_m:
                out.append(whole)
                continue
        own = _hull(f"{name}_{len(out):02d}", share.points, corners)
        out += [own, own.mirrored("x").renamed(f"{name}_{len(out) + 1:02d}")]  # the twin is the same hull, mirrored
    return out


__all__ = ["body_shapes", "shares", "stands_off"]

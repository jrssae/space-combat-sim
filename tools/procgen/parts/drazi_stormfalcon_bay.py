"""The Drazi Stormfalcon's fighter bay, which its source model lacks: one wide opening under the bow for thirteen Sky Serpents
(docs/assets-capital/ships/drazi_stormfalcon.md, "The bay").

The hall slants up into the bow from the belly, so a craft leaves down and ahead, under the nose. The hull's own closed shell is cut where
the hall's four sides meet the belly, and the hall's walls are sewn to the cut: hull and hall stay one closed shell.

Places in the hall are (across, up, out): meters to starboard, over the hall's middle line and out of its mouth. Ahead of the mouth's plane
the roof and the sides run on as an open porch, until the slanting hall has left the belly.
"""

from __future__ import annotations

import functools
import itertools
import math
from collections.abc import Sequence

import numpy as np

from ..core import shell_close, stl_clean
from . import capital as cp
from .brakiri_avioki_hull import _stitched

CRAFT, CAPACITY = "drazi_sky_serpent", 13
SLANT_DEG = 25.0
HALF_W, HALF_H, DEPTH_M = 29.0, 7.5, 66.0
SILL = (0.0, 0.78, 153.71)  # the front of the hall's floor, on the middle line, where the whole floor has left the belly
_S, _C = math.sin(math.radians(SLANT_DEG)), math.cos(math.radians(SLANT_DEG))
ACROSS, UPWARD, OUT = np.array([1.0, 0.0, 0.0]), np.array([0.0, _C, -_S]), np.array([0.0, -_S, -_C])
AXES = np.stack([ACROSS, UPWARD, OUT])
MOUTH = np.array(SILL) + HALF_H * UPWARD  # the middle of the mouth
# Three craft stand abreast, nose out, their middles this far across, back from the mouth and over the hall's middle line.
BERTHS_X, BERTH_RUN_M, BERTH_UP_M = (-19.3, 0.0, 19.3), 40.0, -1.2
CRAFT_M = (13.2, 4.7, 19.1)  # a Sky Serpent: span, height, length
NEAR_M = 1e-6


def local(points: np.ndarray) -> np.ndarray:
    """Ship's places as (across, up, out) of the hall."""
    return (np.asarray(points, dtype=float) - MOUTH) @ AXES.T


def world(points: np.ndarray | Sequence[Sequence[float]]) -> np.ndarray:
    """Places in the hall as ship's places."""
    return np.asarray(points, dtype=float) @ AXES + MOUTH


# --- the cut -----------------------------------------------------------------------------------------------------------------------
def _split(ring: np.ndarray, axis: int, at: float, sign: float) -> tuple[np.ndarray, np.ndarray]:
    """A convex ring's part beyond ``sign * coordinate = at`` and the rest."""
    d = sign * ring[:, axis] - at
    beyond, rest = [], []
    for k in range(len(ring)):
        a, b, da, db = ring[k], ring[(k + 1) % len(ring)], d[k], d[(k + 1) % len(ring)]
        if da >= -NEAR_M:
            beyond.append(a)
        if da <= NEAR_M:
            rest.append(a)
        if (da > NEAR_M and db < -NEAR_M) or (da < -NEAR_M and db > NEAR_M):
            low, high, dl, dh = (a, b, da, db) if tuple(a) < tuple(b) else (b, a, db, da)  # the same corner from either face
            point = low + (high - low) * (dl / (dl - dh))
            point[axis] = sign * at
            beyond.append(point)
            rest.append(point)
    whole = lambda part, side: np.array(part) if len(part) > 2 and (side * d).max() > NEAR_M else np.zeros((0, 3))  # noqa: E731
    return whole(beyond, 1.0), whole(rest, -1.0)


def _fan(ring: np.ndarray) -> list[np.ndarray]:
    return [np.stack([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]


def _opened(belly: np.ndarray) -> np.ndarray:
    """The hull's faces (in the hall's frame) without what lies in the hall's opening."""
    lo, hi = belly.min(axis=1), belly.max(axis=1)
    limit = np.array([HALF_W, HALF_H])
    touched = ((hi[:, :2] > -limit) & (lo[:, :2] < limit)).all(axis=1) & (lo[:, 2] > -DEPTH_M)
    out, gone = list(belly[~touched]), 0
    for tri in belly[touched]:
        ring, kept = tri, []
        for axis, at in ((0, HALF_W), (1, HALF_H)):
            for sign in (1.0, -1.0):
                if len(ring):
                    beyond, ring = _split(ring, axis, at, sign)
                    kept += _fan(beyond) if len(beyond) else []
        gone += len(ring) > 0
        out += kept if len(ring) else [tri]
    if not gone:
        raise ValueError("the hall meets no belly")
    return np.stack(out)


def _loop(tris: np.ndarray) -> np.ndarray:
    """The rim of the opening, corner after corner, the way round that sews faces to it."""
    points, faces = stl_clean.welded(tris, 1e-3)
    edges = {(int(f[k]), int(f[(k + 1) % 3])) for f in faces for k in range(3)}
    after = {b: a for a, b in edges if (b, a) not in edges}
    start = min(after)
    ring = [start]
    while (nxt := after[ring[-1]]) != start:
        ring.append(nxt)
    if len(ring) != len(after):
        raise ValueError(f"the opening's rim is not one loop: {len(ring)} of {len(after)} corners")
    return points[ring]


def _walls(rim: np.ndarray) -> np.ndarray:
    """The porch from the rim to the mouth's plane, the hall's four walls and its back."""
    out = []
    foot = rim * np.array([1.0, 1.0, 0.0])
    count = len(rim)
    for k in range(count):
        j = (k + 1) % count
        for tri in ((rim[k], rim[j], foot[j]), (rim[k], foot[j], foot[k])):
            out.append(np.stack(tri))
    corners = np.array([(HALF_W, -HALF_H), (HALF_W, HALF_H), (-HALF_W, HALF_H), (-HALF_W, -HALF_H)])
    back = np.column_stack([corners, np.full(4, -DEPTH_M)])
    at = [int(np.argmin(((foot[:, :2] - c) ** 2).sum(axis=1))) for c in corners]
    if max(float(np.abs(foot[i, :2] - c).max()) for i, c in zip(at, corners, strict=True)) > 1e-3:
        raise ValueError("a corner of the hall is not on the opening's rim")
    ahead = (at[1] - at[0]) % count + (at[2] - at[1]) % count + (at[3] - at[2]) % count + (at[0] - at[3]) % count == count
    order = (0, 1, 2, 3) if ahead else (3, 2, 1, 0)
    for a, b in zip(order, (*order[1:], order[0]), strict=True):
        i = at[a]
        while i != at[b]:
            out.append(np.stack([foot[i], foot[(i + 1) % count], back[b]]))
            i = (i + 1) % count
        out.append(np.stack([foot[at[a]], back[b], back[a]]))
    ring = back[list(order)]
    return np.stack(out + _fan(ring))


@functools.lru_cache(maxsize=1)
def _cut_of(key: bytes, count: int) -> np.ndarray:
    hull = np.frombuffer(key).reshape(count, 3, 3)
    opened = _opened(local(hull))
    flat = np.unique(np.round(opened.reshape(-1, 3), 6), axis=0)
    limit = np.array([HALF_W, HALF_H])
    near = flat[(np.abs(np.abs(flat[:, :2]) - limit) < 1e-4).any(axis=1) & (flat[:, 2] > -DEPTH_M)]
    lo, hi = opened.min(axis=1), opened.max(axis=1)
    reach = 0.1 + float((hi - lo)[(lo[:, 2] > -DEPTH_M)].max())  # a face cut beside the opening has neighbors this far out
    beside = ((hi[:, :2] >= -limit - reach) & (lo[:, :2] <= limit + reach)).all(axis=1) & (lo[:, 2] > -DEPTH_M - reach)
    dressed = _stitched(np.concatenate([opened[beside], np.zeros_like(opened[beside])], axis=2), near)[..., :3]
    skin = np.concatenate([opened[~beside], dressed])
    return world(np.concatenate([skin, _walls(_loop(skin))]))


def cut(hull: np.ndarray) -> np.ndarray:
    """The hull's closed shell (n, 3, 3) with the bay let into its belly, closed again."""
    hull = np.ascontiguousarray(hull, dtype=float)
    whole = _cut_of(hull.tobytes(), len(hull))
    if left := shell_close.open_edges(whole):
        raise ValueError(f"the hull is left open round the bay: {left} edges")
    return whole


def in_hall(points: np.ndarray, slack_m: float = 0.05) -> np.ndarray:
    """Which places lie in the hall or its porch, its walls and back with it."""
    p = local(points)
    return (np.abs(p[:, 0]) < HALF_W + slack_m) & (np.abs(p[:, 1]) < HALF_H + slack_m) & (p[:, 2] > -DEPTH_M - slack_m) & (p[:, 2] < 60.0)


# --- what stands in it -------------------------------------------------------------------------------------------------------------
def _box(lo: Sequence[float], hi: Sequence[float]) -> np.ndarray:
    """A closed box in the hall's frame, its faces outward, as ship's places (12, 3, 3)."""
    p = np.array(list(itertools.product(*zip(lo, hi, strict=True))), dtype=float)
    quads = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
    tris = np.array([p[[a, b, c]] for q in quads for a, b, c in ((q[0], q[1], q[2]), (q[0], q[2], q[3]))])
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    out = (n * (tris.mean(axis=1) - 0.5 * (np.asarray(lo) + np.asarray(hi)))).sum(axis=1) > 0.0
    return world(np.where(out[:, None, None], tris[:, ::-1], tris))  # the hall's axes are left handed: the ship's frame turns every face round


RIBS_OUT = (-4.0, -17.0, -30.0, -43.0, -55.0)
RIB_WIDE_M, RIB_PROUD_M = 1.6, 0.9
WAYS_OUT_X = (-9.65, 9.65)  # the piers between the three lanes stand on these, along the back half only


@functools.lru_cache(maxsize=1)
def fittings() -> tuple[tuple[str, np.ndarray], ...]:
    """The hall's frames, launch rails, back doors, gallery window and lamps, by paint role. Each is a closed box let into the wall it
    stands on."""
    w, h, sunk = HALF_W, HALF_H, 0.3
    out: list[tuple[str, np.ndarray]] = []
    for z in RIBS_OUT:
        a, b = z - 0.5 * RIB_WIDE_M, z + 0.5 * RIB_WIDE_M
        out.append(("bay_frame", _box((-w - sunk, h - RIB_PROUD_M, a), (w + sunk, h + sunk, b))))
        sides = [sorted((s * (w - RIB_PROUD_M), s * (w + 1.5 * sunk))) for s in (-1.0, 1.0)]
        out += [("bay_frame", _box((x0, -h - sunk, a + 0.05), (x1, h - RIB_PROUD_M + 0.2, b - 0.05))) for x0, x1 in sides]
    for x in BERTHS_X:
        out += [("bay_rail", _box((x + s * 2.4 - 0.35, -h - 0.25, -DEPTH_M + 4.0), (x + s * 2.4 + 0.35, -h + 0.45, -1.5))) for s in (-1.0, 1.0)]
        out.append(("bay_door", _box((x - 7.6, -h - sunk, -DEPTH_M - sunk), (x + 7.6, -h + 9.2, -DEPTH_M + 0.7))))
        out += [("bay_frame", _box((x - 7.0, -h + y, -DEPTH_M + 0.5), (x + 7.0, -h + y + 0.45, -DEPTH_M + 0.95))) for y in (2.6, 5.4)]
    for x in WAYS_OUT_X:
        out.append(("bay_frame", _box((x - 0.9, -h - sunk, -DEPTH_M - 1.5 * sunk), (x + 0.9, h + sunk, -DEPTH_M + 1.6))))
    out.append(("bay_window", _box((-16.0, -h + 10.9, -DEPTH_M - sunk), (16.0, -h + 12.3, -DEPTH_M + 0.25))))
    for x in WAYS_OUT_X:
        out += [("bay_lamp", _box((x - 0.35, h - 0.25, a + 2.2), (x + 0.35, h + 0.1, b - 2.2))) for b, a in itertools.pairwise(RIBS_OUT)]
    return tuple(out)


def points(glow: Sequence[float]) -> list[cp.Hardpoint]:
    """The bay and its light. A launch breaks off downward, clear of the bow over it."""
    params = {"exit": tuple(MOUTH - UPWARD * (2.0 * HALF_H / 6.0)), "mouth_m": [2.0 * HALF_W, 2.0 * HALF_H], "depth_m": DEPTH_M, "craft": CRAFT, "capacity": CAPACITY, "recovers": True,
              "berths": len(BERTHS_X), "berth_craft": [CRAFT] * len(BERTHS_X), "berth_across_m": list(BERTHS_X), "berth_run_m": [BERTH_RUN_M] * len(BERTHS_X),
              "berth_height_m": [BERTH_UP_M] * len(BERTHS_X), "break_up": -1.0}  # fmt: skip
    light = {"role": "bay", "colour": [round(float(c), 4) for c in glow], "range_m": round(4.0 * (HALF_W + HALF_H), 2)}
    return [cp.Hardpoint("bay_bow", cp.BAY, params["exit"] - OUT * 0.5 * DEPTH_M, OUT, UPWARD, params),
            cp.Hardpoint("bay_bow_light", cp.LIGHT, MOUTH - OUT * 0.45 * DEPTH_M, OUT, UPWARD, light)]


def berths() -> list[np.ndarray]:
    """Where the middle of each standing craft is, in the ship's frame."""
    return [world((x, BERTH_UP_M, -BERTH_RUN_M)) for x in BERTHS_X]


__all__ = ["AXES", "BERTHS_X", "BERTH_RUN_M", "BERTH_UP_M", "CAPACITY", "CRAFT", "CRAFT_M", "DEPTH_M", "HALF_H", "HALF_W", "MOUTH", "OUT", "SLANT_DEG", "UPWARD", "berths", "cut", "fittings", "in_hall",
           "local", "points", "world"]

"""Measure the Centauri Primus's turrets on its reference STL: what the mass driver is, each turret's pin and barrels, and
where the hull stops it; and the room in the docking bay between the prongs (:func:`bay`).

The reference carries the mass driver, which the plain ship leaves out. The hull is the same above and below its middle plane,
so the driver is the low shells with no twin above (:func:`driver_shells`). The lower small turrets are not in the file, whose
driver hangs there; they are the upper two mirrored onto the same pads (:func:`turrets`).

Each turret turns through every bearing (:func:`sweep`). At each one, every hull point near a barrel's plane blocks a span of
tilts: those at which it lies within :data:`SPARE_M` of the barrel's own profile, or of the shot's line beyond the muzzle.

The frame is the ship's: x to starboard, y up from the middle plane, z aft from the prongs' tips. A bearing is in degrees
clockwise from dead ahead seen from above; a tilt is positive away from the hull (up for an upper turret, down for a lower one).

    .venv/bin/python tools/refview/centauri_primus_guns.py --out reports/M10-T27/guns.json
"""

from __future__ import annotations

import argparse
import functools
import json
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402

STL = ROOT / "assets" / "source" / "centauri_primus" / "Centauri_primus.stl"
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 1670.0
SPARE_M = 1.0  # the least room between the hull and a barrel or a shot
GRID_M = 1.0  # between two sample points on the hull: under 0.1 m of error on a gap
TILTS = (-45.0, 85.0)  # the tilts looked at
STEP = 0.5  # degrees of tilt a bin holds
WORKERS = 4
CRAFT = {"shuttle": (52.0, 13.5, 36.0), "brezebel": (39.1, 25.3, 60.0)}  # width, height, length
BERTHS = {  # each craft's middle, x, with its nose toward the back wall; y is the middle plane
    "shuttle alone": (("shuttle", 0.0),), "brezebel alone": (("brezebel", 0.0),),
    "both": (("brezebel", -24.0), ("shuttle", 30.0)), "two shuttles": (("shuttle", -30.0), ("shuttle", 30.0)),
}  # fmt: skip
WALL_GAP_M = 8.0  # left between a berthed craft's nose and the back wall

# One shell inside each turret of the file: its number in :func:`ship`'s order, by the barrel shell's box middle (x, y, z).
SEATS = {
    1: ("big", "top, starboard", (169.5, 78.5, 891.7)),
    2: ("big", "top, port", (-169.5, 78.5, 891.7)),
    3: ("big", "below, starboard", (169.5, -78.5, 891.7)),
    4: ("big", "below, port", (-169.5, -78.5, 891.7)),
    5: ("small", "top, starboard", (90.5, 53.7, 650.3)),
    6: ("small", "top, port", (-90.5, 53.7, 650.3)),
    7: ("small", "below, starboard", (90.5, -53.7, 650.3)),
    8: ("small", "below, port", (-90.5, -53.7, 650.3)),
}
MIRRORED = {7: 5, 8: 6}  # not in the file: the upper turret each one copies


@dataclass(frozen=True)
class Turret:
    """One twin turret at rest, its barrels dead ahead. Lengths in m; `up` is +1 on top of the ship and -1 below."""

    number: int
    kind: str
    place: str
    up: int
    tris: np.ndarray  # everything that turns, and the ring it turns on
    shells: np.ndarray  # each triangle's shell in the file
    roles: dict  # shell number to what it is
    pivot: tuple[float, float, float]  # the ring's axis, at the ring's foot
    pin: tuple[float, float]  # the tilt pin: how far ahead of the pivot's axis, and its height y
    offsets: tuple[float, ...]  # each barrel's distance to the right of the pivot's plane
    length: float  # pin to muzzle
    bore: float  # the hole's diameter at the muzzle
    muzzle: float  # the barrel's outer diameter there
    profile: np.ndarray  # rows of (distance from the pin, radius)


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell, numbered from 0."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    _, labels = np.unique(refview.shells(tris), return_inverse=True)
    return tris, labels


@functools.lru_cache(maxsize=1)
def boxes() -> tuple[np.ndarray, np.ndarray]:
    """Each shell's least and greatest corner."""
    tris, labels = ship()
    lo = np.full((labels.max() + 1, 3), np.inf)
    hi = -lo
    np.minimum.at(lo, labels, tris.min(axis=1))
    np.maximum.at(hi, labels, tris.max(axis=1))
    return lo, hi


@functools.lru_cache(maxsize=1)
def driver_shells() -> frozenset[int]:
    """The mass driver: the shells under the prongs and the bow that have no twin above the middle plane."""
    lo, hi = boxes()
    box = np.concatenate([lo, hi], axis=1)
    twin = np.concatenate([lo * [1, 0, 1] - hi * [0, 1, 0], hi * [1, 0, 1] - lo * [0, 1, 0]], axis=1)
    alone = np.abs(box[:, None] - twin[None]).max(axis=2).min(axis=1) > 1.0
    under = (lo[:, 1] < -43.5) & (hi[:, 1] < -0.5) & (np.abs(lo[:, 0] + hi[:, 0]) < 270.0) & (lo[:, 2] > 270.0) & (hi[:, 2] < 775.0)
    return frozenset(np.flatnonzero(alone & under).tolist())


def driver_part(shell: int) -> str:
    """What a mass driver shell is, by where it lies."""
    lo, hi = boxes()
    size, mid = hi[shell] - lo[shell], 0.5 * (lo[shell] + hi[shell])
    side = abs(mid[0])
    if size.min() > 50.0 and side < 1.0 and size.max() < 60.0:
        return "asteroid"
    if size[2] > 170.0 and side > 80.0:
        return "rail"
    if 40.0 < size[2] < 50.0 and size[1] > 55.0:
        return "lattice strut"
    if side > 80.0 and mid[2] < 590.0:
        return "rail tie or bolt"
    if side < 55.0 and (mid[2] < 610.0 or size[2] > 250.0):
        return "cradle hoop or rod"
    if side > 107.0 and hi[shell][1] > -32.0:
        return "hanger into the hull"
    return "housing"


def _barrels(tris: np.ndarray, pivot_x: float) -> dict:
    """The pin and the two barrels of a barrel shell: a cross tube, whose axis is the pin, with a barrel at each end."""
    p = np.unique(tris.reshape(-1, 3).round(4), axis=0)
    cap = p[np.abs(p[:, 0] - pivot_x) > np.abs(p[:, 0] - pivot_x).max() - 0.01]
    pin_y, pin_z = 0.5 * (cap[:, 1].min() + cap[:, 1].max()), 0.5 * (cap[:, 2].min() + cap[:, 2].max())
    tube = 0.5 * float(p[:, 2].max() - p[p[:, 2] > pin_z - 0.2 * (pin_z - p[:, 2].min())][:, 2].min())
    tube = min(tube, float(p[:, 2].max() - pin_z))
    offsets, rows, bore, muzzle, heights = [], [], 0.0, 0.0, []
    for sign in (-1.0, 1.0):
        b = p[((p[:, 0] - pivot_x) * sign > 0.0) & (p[:, 2] < pin_z - tube - 0.2)]
        tip = b[b[:, 2] < b[:, 2].min() + 0.02]
        axis = np.array([0.5 * (tip[:, 0].min() + tip[:, 0].max()), 0.5 * (tip[:, 1].min() + tip[:, 1].max())])
        radius = np.linalg.norm(b[:, :2] - axis, axis=1)
        rim = np.linalg.norm(tip[:, :2] - axis, axis=1)
        offsets.append(float(axis[0] - pivot_x))
        heights.append(float(axis[1]))
        muzzle, bore = 2.0 * float(rim.max()), 2.0 * float(rim[rim > 0.05].min())
        rows += list(zip((pin_z - b[:, 2]).round(2).tolist(), radius.tolist(), strict=True))
    stations = sorted({s for s, _ in rows})
    # Never thinner nearer the pin than farther out: a little generous where the barrel leaves the tube.
    profile = np.array([[s, max(r for q, r in rows if q >= s)] for s in stations])
    return {
        "pin_y": pin_y, "pin_z": pin_z, "off_pin": float(np.abs(np.array(heights) - pin_y).max()), "offsets": tuple(offsets),
        "length": float(pin_z - p[:, 2].min()), "bore": bore, "muzzle": muzzle, "profile": profile,
    }  # fmt: skip


@functools.lru_cache(maxsize=1)
def turrets() -> tuple[Turret, ...]:
    """The eight turrets, by number."""
    tris, labels = ship()
    lo, hi = boxes()
    mid = 0.5 * (lo + hi)
    out = []
    for number, (kind, place, seat) in SEATS.items():
        source = MIRRORED.get(number, number)
        at = np.array(SEATS[source][2])
        barrel = int(np.argmin(np.linalg.norm(mid - at, axis=1)))
        size = hi[barrel] - lo[barrel]
        # What sits on the pad: every shell wholly inside the barrels' width, from the barrels' foot to the housing's roof.
        up = 1 if at[1] > 0.0 else -1
        foot, roof = sorted((up * (mid[barrel][1] - up * 0.306 * size[0]), up * mid[barrel][1] + 0.2 * size[0]))
        low, high = np.minimum(up * lo[:, 1], up * hi[:, 1]), np.maximum(up * lo[:, 1], up * hi[:, 1])
        inside = (np.abs(mid[:, 0] - at[0]) < 0.5 * size[0]) & (hi[:, 0] - lo[:, 0] <= size[0] + 0.01) & (low > foot) & (high < roof)
        inside &= (lo[:, 2] > lo[barrel][2] - 1.0) & (hi[:, 2] < hi[barrel][2] + 1.0 * size[0])
        ids = np.flatnonzero(inside)
        roles = {}
        for i in ids.tolist():
            s = hi[i] - lo[i]
            if i == barrel:
                roles[i] = "pin tube and both barrels"
            elif s[0] > 0.7 * size[0]:
                roles[i] = "housing"
            elif abs(s[0] - s[2]) > 0.5 and s[2] > 0.5 * size[0] and s[0] < 0.2 * size[0]:
                roles[i] = "thin tube"
            elif s[0] > 0.35 * size[0]:
                roles[i] = "ring"
            else:
                roles[i] = "roof block" if up * mid[i][1] > up * mid[barrel][1] + 0.04 * size[0] else "barrel fin"
        ring = next(i for i, r in roles.items() if r == "ring")
        b = _barrels(tris[labels == barrel], float(mid[ring][0]))
        body, shells = tris[np.isin(labels, ids)], labels[np.isin(labels, ids)]
        ring_y, pin_y = (lo if up > 0 else hi)[ring][1], b["pin_y"]
        if number in MIRRORED:
            body, ring_y, pin_y, up = (body * [1.0, -1.0, 1.0])[:, ::-1], -ring_y, -pin_y, -up
        out.append(
            Turret(number, kind, place, up, body, shells, roles, (float(mid[ring][0]), float(ring_y), float(mid[ring][2])),
                   (float(mid[ring][2] - b["pin_z"]), float(pin_y)), b["offsets"], b["length"], b["bore"], b["muzzle"], b["profile"])
        )  # fmt: skip
    return tuple(out)


@functools.lru_cache(maxsize=1)
def hull() -> tuple[np.ndarray, np.ndarray]:
    """The ship without the mass driver and without anything of the turrets, and each triangle's shell."""
    tris, labels = ship()
    gone = set(driver_shells()).union(*(t.roles for t in turrets()))
    keep = ~np.isin(labels, list(gone))
    return tris[keep], labels[keep]


def samples(tris: np.ndarray, step: float = GRID_M) -> np.ndarray:
    """Points on the triangles no more than `step` apart, their edges and corners included: rows along each one's longest edge."""
    edge = np.linalg.norm(np.roll(tris, -1, axis=1) - tris, axis=2)
    k = edge.argmax(axis=1)
    n = np.arange(len(tris))
    a, b, c = tris[n, k], tris[n, (k + 1) % 3], tris[n, (k + 2) % 3]
    base = edge[n, k]
    height = np.linalg.norm(np.cross(b - a, c - a), axis=1) / np.maximum(base, 1e-9)
    rows = np.ceil(height / step).astype(int) + 1
    tri, row = _spread(rows)
    f = (row / np.maximum(rows[tri] - 1, 1))[:, None]
    start, stop = a[tri] + (c - a)[tri] * f, b[tri] + (c - b)[tri] * f
    count = np.ceil(np.linalg.norm(stop - start, axis=1) / step).astype(int) + 1
    line, i = _spread(count)
    return start[line] + (stop - start)[line] * (i / np.maximum(count[line] - 1, 1))[:, None]


def _spread(counts: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For counts (2, 3): the owners (0, 0, 1, 1, 1) and the places within each (0, 1, 0, 1, 2)."""
    owner = np.repeat(np.arange(len(counts)), counts)
    return owner, np.arange(len(owner)) - np.repeat(np.cumsum(counts) - counts, counts)


def in_turret(t: Turret, points: np.ndarray, bearing: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Points as seen from a turret turned to a bearing: ahead of its pin, to its right, and away from the hull."""
    b = np.radians(bearing)
    x, z = points[:, 0] - t.pivot[0], points[:, 2] - t.pivot[2]
    return x * np.sin(b) - z * np.cos(b) - t.pin[0], x * np.cos(b) + z * np.sin(b), t.up * (points[:, 1] - t.pin[1])


def blocked(t: Turret, points: np.ndarray, bearing: float) -> tuple[np.ndarray, np.ndarray]:
    """The tilt bins at which `points` come too near a barrel, and those at which they come too near a shot."""
    bins = int((TILTS[1] - TILTS[0]) / STEP)
    ahead, right, away = in_turret(t, points, bearing)
    out = []
    radius = float(t.profile[:, 1].max())
    for part in ("barrel", "shot"):
        marks = np.zeros(bins + 1, dtype=np.int64)
        for offset in t.offsets:
            v = right - offset
            near = (np.abs(v) < radius + SPARE_M) & (ahead > 0.0)
            a, v, w = ahead[near], v[near], away[near]
            d = np.hypot(a, w)
            if part == "barrel":
                reach = np.interp(d, t.profile[:, 0], t.profile[:, 1]) + SPARE_M
                use = (d <= t.length + SPARE_M) & (np.abs(v) < reach)
            else:
                reach = np.full(len(d), 0.5 * t.bore + SPARE_M)
                use = (d > t.length) & (np.abs(v) < reach)
            d, v, reach, angle = d[use], v[use], reach[use], np.degrees(np.arctan2(w[use], a[use]))
            half = np.degrees(np.arcsin(np.minimum(np.sqrt(reach**2 - v**2) / d, 1.0)))
            first = np.clip(np.floor((angle - half - TILTS[0]) / STEP), 0, bins).astype(int)
            last = np.clip(np.ceil((angle + half - TILTS[0]) / STEP), 0, bins).astype(int)
            np.add.at(marks, first, 1)
            np.add.at(marks, last, -1)
        out.append(np.cumsum(marks)[:-1] > 0)
    return out[0], out[1]


def around(t: Turret, points: np.ndarray) -> list[tuple[float, np.ndarray, np.ndarray]]:
    """The points in rings about the turret, each sorted by bearing, with the widest angle off a bearing at which a point of the
    ring can still be near a barrel's plane."""
    x, z = points[:, 0] - t.pivot[0], points[:, 2] - t.pivot[2]
    out = np.hypot(x, z)
    bearing = np.degrees(np.arctan2(x, -z)) % 360.0
    reach = max(abs(o) for o in t.offsets) + float(t.profile[:, 1].max()) + SPARE_M
    rings = []
    for low, high in ((0.0, 60.0), (60.0, 200.0), (200.0, np.inf)):
        on = np.flatnonzero((out >= low) & (out < high))
        on = on[np.argsort(bearing[on])]
        rings.append((180.0 if low <= reach else float(np.degrees(np.arcsin(reach / low))) + 0.1, bearing[on], points[on]))
    return rings


def near_plane(rings: list[tuple[float, np.ndarray, np.ndarray]], bearing: float) -> np.ndarray:
    """The points of :func:`around` that can matter at a bearing."""
    out = []
    for width, angles, points in rings:
        if width >= 180.0:
            out.append(points)
            continue
        for turn in (-360.0, 0.0, 360.0):
            a, b = np.searchsorted(angles, (bearing + turn - width, bearing + turn + width))
            out.append(points[a:b])
    return np.concatenate(out)


def gap(t: Turret, points: np.ndarray, bearing: float, tilt: float) -> tuple[float, float, list[float]]:
    """The least room at one pose round the barrels and round the shot's line, and the point nearest that line."""
    ahead, right, away = in_turret(t, points, bearing)
    c, s = np.cos(np.radians(tilt)), np.sin(np.radians(tilt))
    along, height = ahead * c + away * s, away * c - ahead * s
    barrel, shot, where = np.inf, np.inf, 0
    for offset in t.offsets:
        r = np.hypot(right - offset, height)
        on = (along > 0.0) & (along <= t.length)
        if on.any():
            barrel = min(barrel, float((r[on] - np.interp(along[on], t.profile[:, 0], t.profile[:, 1])).min()))
        far = np.where(along > t.length, r - 0.5 * t.bore, np.inf)
        if far.min() < shot:
            shot, where = float(far.min()), int(far.argmin())
    return barrel, shot, points[where].round(1).tolist()


def housing_gap(t: Turret, points: np.ndarray) -> float:
    """The least room round the housing, the pin tube and the thin tubes as the turret turns: the hull points inside the ring
    each height of the turret sweeps. The ring under the housing stands on its pad and is left out."""
    ring = next(i for i, r in t.roles.items() if r == "ring")
    body = samples(t.tris[t.shells != ring], 0.5)
    reach = np.hypot(body[:, 0] - t.pivot[0], body[:, 2] - t.pivot[2])
    level = t.up * (body[:, 1] - t.pin[1])
    out = np.hypot(points[:, 0] - t.pivot[0], points[:, 2] - t.pivot[2])
    high = t.up * (points[:, 1] - t.pin[1])
    close = (out < reach.max() + 5.0) & (high > level.min() - 5.0) & (high < level.max() + 5.0)
    if not close.any():
        return 5.0
    edges = np.arange(level.min(), level.max() + 0.5, 0.5)
    rim = np.array([reach[np.abs(level - e) <= 0.5].max() for e in edges])
    side = np.maximum(out[close][:, None] - rim[None], 0.0)
    return float(np.hypot(side, high[close][:, None] - edges[None]).min())


def sweep_one(number: int) -> dict:
    """One turret through 360 bearings, one degree apart, against the hull and against the other turrets at rest."""
    t = turrets()[number - 1]
    points = _points()
    low = t.up * (points[:, 1] - t.pin[1]) > -np.hypot(points[:, 0] - t.pivot[0], points[:, 2] - t.pivot[2]) - 30.0
    points = points[low]
    others = samples(np.concatenate([o.tris for o in turrets() if o.number != number]))
    grids = {"barrel": [], "shot": [], "turret": []}
    ship_side, turret_side = around(t, points), around(t, others)
    for bearing in range(360):
        barrel, shot = blocked(t, near_plane(ship_side, bearing), float(bearing))
        grids["barrel"].append(barrel)
        grids["shot"].append(shot)
        grids["turret"].append(np.logical_or(*blocked(t, near_plane(turret_side, bearing), float(bearing))))
    ahead = {str(a): [round(v, 2) if isinstance(v, float) else v for v in gap(t, points, 0.0, a)] for a in (-8.0, -7.0, -6.0, 0.0)}
    return {"number": number, **{k: np.array(v) for k, v in grids.items()}, "housing_gap": housing_gap(t, points), "ahead": ahead}


def bay() -> dict:
    """The bay's size, and for each way of filling it the room round each craft's box on a straight path in from the prongs' tips."""
    p = _points()
    middle = p[(np.abs(p[:, 0]) < 3.0) & (np.abs(p[:, 1]) < 10.0) & (p[:, 2] > 400.0)]
    wall = float(middle[:, 2].min())
    inside = p[(p[:, 2] < wall - 0.5) & (np.abs(p[:, 0]) < 115.0)]
    lips = p[(np.abs(p[:, 0]) < 45.0) & (np.abs(p[:, 1]) < 20.0)]
    out = {"mouth_z": round(float(lips[:, 2].min()), 1), "wall_z": round(wall, 1), "half_height": {}, "half_width": {}, "berths": {}}
    for x in (20.0, 26.0, 30.0, 45.0, 50.0, 60.0, 70.0):
        out["half_height"][str(x)] = round(float(np.abs(inside[np.abs(inside[:, 0]) <= x][:, 1]).min()), 2)
    for y in (6.75, 12.65):
        out["half_width"][str(y)] = round(float(np.abs(inside[np.abs(inside[:, 1]) <= y][:, 0]).min()), 2)
    for name, berths in BERTHS.items():
        rows = []
        for craft, x in berths:
            w, h, length = CRAFT[craft]
            side, high = np.abs(inside[:, 0] - x) - 0.5 * w, np.abs(inside[:, 1]) - 0.5 * h
            room = np.where((side > 0.0) & (high > 0.0), np.hypot(side, high), np.maximum(side, high))
            i = int(room.argmin())
            row = {"craft": craft, "x": x, "z": [round(wall - WALL_GAP_M - length, 1), round(wall - WALL_GAP_M, 1)]}
            row |= {"room": round(float(room[i]), 2), "at": inside[i].round(1).tolist()}
            row |= {"room_above": round(float(high[side <= 0.0].min()), 2), "room_beside": round(float(side[high <= 0.0].min()), 2)}
            rows.append(row)
        out["berths"][name] = rows
    return out


@functools.lru_cache(maxsize=1)
def _points() -> np.ndarray:
    return samples(hull()[0])


def sweep(workers: int = WORKERS) -> list[dict]:
    """All eight turrets."""
    _points(), turrets()  # read once, before the workers are forked
    with ProcessPoolExecutor(workers) as pool:
        return list(pool.map(sweep_one, SEATS))


def floor_of(grid: np.ndarray, top: float) -> np.ndarray:
    """At each bearing the lowest tilt from which every tilt up to `top` is clear; `nan` when `top` itself is blocked."""
    end = int(round((top - TILTS[0]) / STEP))
    out = np.full(len(grid), np.nan)
    for i, row in enumerate(grid[:, :end]):
        hit = np.flatnonzero(row)
        low = TILTS[0] if len(hit) == 0 else TILTS[0] + (hit[-1] + 1) * STEP
        if low < top:
            out[i] = low
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, required=True, help="the JSON to write; the sweep's grids go beside it as .npz")
    args = parser.parse_args()
    start = time.monotonic()
    rows, grids = [], {}
    for t, s in zip(turrets(), sweep(), strict=True):
        for key in ("barrel", "shot", "turret"):
            grids[f"{key}_{t.number}"] = s[key]
        rows.append(
            {
                "number": t.number, "kind": t.kind, "place": t.place, "in_file": t.number not in MIRRORED,
                "shells": {str(k): v for k, v in t.roles.items()}, "pivot": np.round(t.pivot, 2).tolist(),
                "pin_ahead_of_pivot": round(t.pin[0], 2), "pin_y": round(t.pin[1], 2), "barrel_offsets": np.round(t.offsets, 2).tolist(),
                "pin_to_muzzle": round(t.length, 2), "bore": round(t.bore, 2), "muzzle": round(t.muzzle, 2),
                "profile": t.profile.round(2).tolist(), "housing_gap": round(s["housing_gap"], 2), "ahead": s["ahead"],
            }
        )  # fmt: skip
    parts: dict[str, list[int]] = {}
    for shell in sorted(driver_shells()):
        parts.setdefault(driver_part(shell), []).append(shell)
    args.out.write_text(json.dumps({"driver": parts, "turrets": rows, "bay": bay()}, indent=1) + "\n")
    np.savez_compressed(args.out.with_suffix(".npz"), **grids)
    print(f"{len(rows)} turrets, {len(_points())} hull points, {time.monotonic() - start:.0f} s: {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

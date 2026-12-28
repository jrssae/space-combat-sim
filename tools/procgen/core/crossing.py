"""Guns and beams locked ahead whose shots cross on the ship's middle line at the target's range.

A capital's forward guns that stand off the middle line fire past a small target on both sides when their lines are parallel.
A mount that opts in (:func:`locked_ahead`) has its shot turned side to side, about the ship's up axis, to meet the middle
plane (x = 0) at the target's range; nothing on the model moves. The hull's own shape sets how near the crossing may come:
the build sweeps every such shot against the drawn hull (:func:`fill`) and writes the ship's nearest safe crossing on the
mounts as ``nearest_crossing_m``, the distance ahead of the body frame's origin along the bow.

A hull whose guns stand high over and far under its middle has them cross at a point (``locked_ahead(h, at_point=True)``): each shot
turns straight toward the bow's own line, up or down too, since level shots would pass over and under the target.

The hardpoint keys: ``crosses_ahead`` (true: the mount opts in), ``crosses_at_point`` and ``nearest_crossing_m``.
"""

from __future__ import annotations

import dataclasses
import functools
import math
import re
from collections.abc import Iterable, Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from ..parts import capital as cp

OPT_IN, AT_POINT, NEAREST = "crosses_ahead", "crosses_at_point", "nearest_crossing_m"
WEAPONS_DIR = Path(__file__).resolve().parents[3] / "assets" / "weapons"
LOCKED_SWING_DEG = 5.0  # a mount that swings less than this is aimed by the ship's helm
AHEAD_COS = math.cos(math.radians(5.0))  # and faces ahead when its axis is this near the bow
OFF_LINE_M = 1.0  # nearer the middle line than this there is nothing to turn
MUZZLE_CLEAR_M = 0.5  # the sweep starts this far ahead of the muzzle: the barrel's own lip is round the shot there
# Mounts locked ahead off the middle line that keep their own aim, and why.
EXEMPT = {("ea_hyperion", "ea_plasma_heavy"): "its two roof cannons stand 9 m off the middle line and lay their own tilt; a crossing gun has none"}


def locked_ahead(h: cp.Hardpoint, at_point: bool = False) -> cp.Hardpoint:
    """The mount locked straight ahead, its shots crossing at the target's range (``at_point``: on the bow's own line), whatever its
    weapon does on other mounts."""
    if h.kind not in (cp.TURRET, cp.BEAM):
        raise ValueError(f"{h.name!r}: only a gun or a beam crosses ahead, not a {h.kind}")
    if h.forward[2] > -1.0 + 1e-9:
        raise ValueError(f"{h.name!r}: a mount that crosses ahead faces straight ahead")
    still = {"arc_deg": 0.0} if h.kind == cp.BEAM else {"traverse_deg": 0.0, "elevation_deg": [0.0, 0.0]}
    return dataclasses.replace(h, params={**h.params, **still, OPT_IN: True, **({AT_POINT: True} if at_point else {})})


@functools.lru_cache(maxsize=None)
def shot_width(weapon: str) -> tuple[float, float]:
    """A weapon's shot as the game has it (``assets/weapons/<id>.tres``): its radius (m) and its spread (rad)."""
    text = (WEAPONS_DIR / f"{weapon}.tres").read_text(encoding="utf-8")

    def number(key: str) -> float:
        found = re.search(rf"^{key} = ([-0-9.e]+)$", text, re.MULTILINE)
        return float(found.group(1)) if found else 0.0

    if number("beam_kind") > 0.0:
        return 0.5 * number("beam_width_m"), 0.0
    return max(number("hit_radius_m"), number("bolt_radius_m")), math.radians(number("turret_spread_deg"))


def muzzles(mount: Mapping[str, Any]) -> list[np.ndarray]:
    """Where a mount's shots leave (body frame): a beam's lens (every barrel of one that leaves several), each of a gun's barrels, ``spread_m`` apart across the mount."""
    at, forward = np.asarray(mount["position"], dtype=float), np.asarray(mount["forward"], dtype=float)
    if mount["kind"] == cp.BEAM:
        return [at, *(np.asarray(p, dtype=float) for p in mount.get("more_tips", ()))]
    tip = at + float(mount.get("barrel_m", 0.0)) * forward
    count, apart = int(mount.get("barrels", 1)), float(mount.get("spread_m", 0.0))
    if count < 2 or apart == 0.0:
        return [tip]
    across = np.cross(np.asarray(mount["up"], dtype=float), forward)
    return [tip + (k - 0.5 * (count - 1)) * apart * across for k in range(count)]


# --- the sweep -------------------------------------------------------------------------------------------------------------
def _clipped(points: np.ndarray, ring: np.ndarray, side: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Convex polygons (their corners in order, ``ring`` numbering each corner's polygon) cut to where ``side`` is not negative."""
    n = len(points)
    if n == 0:
        return points, ring
    first = np.r_[True, ring[1:] != ring[:-1]]
    starts = np.flatnonzero(first)
    ahead = np.arange(1, n + 1)
    ahead[np.r_[starts[1:], n] - 1] = starts
    a, b = side, side[ahead]
    cuts = (a >= 0.0) != (b >= 0.0)
    t = np.where(cuts, a / np.where(cuts, a - b, 1.0), 0.0)
    met = points + t[:, None] * (points[ahead] - points)
    keep = np.stack([a >= 0.0, cuts], axis=1).reshape(-1)
    return np.stack([points, met], axis=1).reshape(-1, 3)[keep], np.repeat(ring, 2)[keep]


def spun(triangles: np.ndarray, pivot: Sequence[float], axis: Sequence[float]) -> np.ndarray:
    """The outline of what a rotating piece sweeps at every angle: each triangle's reach from the axis and its extent along it
    (``n, 3``), a little more than the piece really takes."""
    if abs(float(axis[2])) < 1.0 - 1e-9:
        raise ValueError("a piece that turns about another axis than the ship's length has no sweep here yet")
    rel = triangles - np.asarray(pivot, dtype=float)
    reach = np.sqrt(rel[..., 0] ** 2 + rel[..., 1] ** 2).max(axis=1)
    return np.stack([reach, triangles[..., 2].min(axis=1), triangles[..., 2].max(axis=1)], axis=1)


def clear_m(mount: Mapping[str, Any]) -> float:
    """How far ahead of a mount's muzzle the sweep starts (m): a beam's lens may lie slanted in the hull, its own face up to half
    its width ahead of its middle."""
    return max(MUZZLE_CLEAR_M, 0.5 * float(mount.get("aperture_m", 0.0))) if mount["kind"] == cp.BEAM else MUZZLE_CLEAR_M


def leveled(muzzle: np.ndarray, triangles: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The hull rolled about the bow's line until ``muzzle`` lies level with it, to starboard: a shot toward that line then turns side to
    side only, as :func:`widest_turn` sweeps it."""
    out = math.hypot(float(muzzle[0]), float(muzzle[1]))
    c, s = float(muzzle[0]) / out, float(muzzle[1]) / out
    roll = np.array([[c, s, 0.0], [-s, c, 0.0], [0.0, 0.0, 1.0]])
    return np.array([out, 0.0, float(muzzle[2])]), triangles @ roll.T


def widest_turn(muzzle: np.ndarray, radius: float, spread: float, triangles: np.ndarray, rotors: Iterable[tuple[np.ndarray, Sequence[float]]] = (),
                clear: float = MUZZLE_CLEAR_M) -> float:
    """How far (rad) a shot from ``muzzle`` may turn from straight ahead toward the middle plane, every smaller turn clear of
    ``triangles`` and of each rotor (:func:`spun`'s outline and its pivot) by the shot's radius and spread, from ``clear`` m ahead of the
    muzzle on; negative when even straight ahead touches."""
    inward = -1.0 if muzzle[0] > 0.0 else 1.0
    grow = math.tan(spread)

    def local(p: np.ndarray) -> np.ndarray:
        q = p - muzzle
        return np.stack([inward * q[..., 0], q[..., 1], -q[..., 2]], axis=-1)  # inward, up, ahead

    t = local(triangles)
    near = (t[..., 2].max(axis=1) > clear)
    t = t[near]
    band = radius + grow * np.maximum(t[..., 2], 0.0).max(axis=1)
    t = t[(t[..., 1].min(axis=1) <= band) & (t[..., 1].max(axis=1) >= -band)]
    points, ring = t.reshape(-1, 3), np.repeat(np.arange(len(t)), 3)
    for side in (lambda p: p[:, 2] - clear, lambda p: radius + grow * p[:, 2] - p[:, 1], lambda p: radius + grow * p[:, 2] + p[:, 1]):
        points, ring = _clipped(points, ring, side(points))
    turns = [_first_touch(points[:, 0], points[:, 2], ring, radius, spread)]
    for outline, pivot in rotors:
        ahead = np.stack([muzzle[2] - outline[:, 2], muzzle[2] - outline[:, 1]], axis=1)  # each ring's near and far end
        kept = ahead[:, 1] > clear
        ahead, reach = np.maximum(ahead[kept], clear), outline[kept, 0]
        low = np.maximum(abs(float(muzzle[1] - pivot[1])) - radius - grow * ahead[:, 1], 0.0)
        met = reach > low
        half, ahead = np.sqrt(np.maximum(reach[met] ** 2 - low[met] ** 2, 0.0)), ahead[met]
        middle = inward * float(pivot[0] - muzzle[0])
        u = np.stack([middle - half, middle + half, middle + half, middle - half], axis=1).reshape(-1)
        w = ahead[:, [0, 0, 1, 1]].reshape(-1)
        turns.append(_first_touch(u, w, np.repeat(np.arange(len(half)), 4), radius, spread))
    return min(turns)


def _first_touch(u: np.ndarray, w: np.ndarray, ring: np.ndarray, radius: float, spread: float) -> float:
    """The smallest turn at which a shot meets one of the flat polygons (``u`` inward, ``w`` ahead of the muzzle): 90 degrees
    when none does, -1 when it does straight ahead."""
    if len(u) == 0:
        return 0.5 * math.pi
    count = int(ring.max()) + 1
    edge = radius * math.cos(spread) + w * math.sin(spread)
    far = np.sqrt(u * u + w * w)
    # The shot's inner edge meets a corner when the corner's bearing, less what the radius and the spread take, is reached.
    touch = np.where(u * math.cos(spread) > edge, np.arctan2(u, w) - spread - np.arcsin(np.minimum(radius / np.maximum(far, radius), 1.0)), -1.0)
    passed = u * math.cos(spread) < -edge
    first, all_passed = np.full(count, np.inf), np.ones(count, dtype=bool)
    np.minimum.at(first, ring, touch)
    np.logical_and.at(all_passed, ring, passed)
    present = np.zeros(count, dtype=bool)
    present[ring] = True
    open_to = first[present & ~all_passed]
    return min(0.5 * math.pi, float(open_to.min())) if len(open_to) else 0.5 * math.pi


def nearest_crossing(mount: Mapping[str, Any], triangles: np.ndarray, rotors: Sequence[tuple[np.ndarray, Sequence[float]]] = ()) -> float:
    """How near ahead of the body frame's origin (m) a mount's shots may cross the middle plane without touching the hull."""
    radius, spread = shot_width(str(mount["weapon"]))
    if mount.get(AT_POINT) and rotors:
        raise ValueError(f"{mount['name']!r}: shots that cross at a point past a rotating piece have no sweep here yet")
    out, hull = 0.0, triangles
    for m in muzzles(mount):
        if mount.get(AT_POINT):
            m, triangles = leveled(m, hull)
        turn = widest_turn(m, radius, spread, triangles, rotors, clear_m(mount))
        if turn <= 0.0:
            raise ValueError(f"{mount['name']!r}: its shot touches its own hull straight ahead")
        out = max(out, -float(m[2]) + abs(float(m[0])) / math.tan(turn))
    return out


def fill(weapons: Sequence[dict[str, Any]], triangles: np.ndarray, rotors: Sequence[tuple[np.ndarray, Sequence[float], Sequence[float]]] = ()) -> dict[str, float]:
    """Writes the ship's nearest safe crossing on every mount of ``weapons`` that opts in: the furthest any of them needs, so
    both sides always cross together, and never behind the bow. ``triangles`` is the drawn hull with the rotating pieces left
    out, ``rotors`` each of those (triangles at rest, pivot, axis), all in the body frame. Returns each mount's own."""
    mounts = [w for w in weapons if w.get(OPT_IN)]
    if not mounts:
        return {}
    outlines = [(spun(tris, pivot, axis), pivot) for tris, pivot, axis in rotors]
    own = {w["name"]: nearest_crossing(w, triangles, outlines) for w in mounts}
    ship = float(math.ceil(max(*own.values(), -float(triangles[..., 2].min()))))
    for w in mounts:
        w[NEAREST] = ship
    return own


# --- the shared check --------------------------------------------------------------------------------------------------------
def not_crossing(hull_id: str, weapons: Iterable[Mapping[str, Any]]) -> list[str]:
    """Every gun or beam locked ahead off the middle line that does not opt in (``EXEMPT`` apart); empty when a hull is right."""
    out = []
    for w in weapons:
        if w["kind"] not in (cp.TURRET, cp.BEAM) or w.get(OPT_IN) or (hull_id, w.get("weapon")) in EXEMPT:
            continue
        swing = float(w.get("arc_deg", 180.0)) if w["kind"] == cp.BEAM else float(w.get("traverse_deg", 180.0))
        if swing <= LOCKED_SWING_DEG and -float(w["forward"][2]) >= AHEAD_COS and abs(float(w["position"][0])) > OFF_LINE_M:
            out.append(f"mount {w['name']!r} is locked ahead {abs(float(w['position'][0])):.0f} m off the middle line and does not cross ahead (core/crossing.py)")
    return out


__all__ = ["AT_POINT", "EXEMPT", "NEAREST", "OPT_IN", "clear_m", "fill", "leveled", "locked_ahead", "muzzles", "nearest_crossing", "not_crossing", "shot_width", "spun", "widest_turn"]

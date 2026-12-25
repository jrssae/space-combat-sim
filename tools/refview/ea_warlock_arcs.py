#!/usr/bin/env python3
"""How low each of the EA Warlock's turrets may dip its barrels at each bearing before they meet the hull.

Every turret turns all the way round, and beside most of them something stands higher than their seat: the aft house, a fin, the
upper works, another seat's base. Each barrel is swept as a tube, ``SPARE_M`` wider than it is and that much longer, from where it
leaves its house to past its muzzle, through every bearing and tilt, against the hull's solid (``parts/ea_warlock_collision.Solid``),
what was built on it and every other turret within its reach as that one rests. A bearing's floor is the lowest tilt with nothing in the way from
there up to ``TOP_DEG``.

Bearings are a mount's own (``src/capital/capital_gun_arcs.gd``): from the ship's dead ahead, positive toward the side away from the
ship's middle. A turret with no floor above its lowest tilt anywhere has no row.

    python3 tools/refview/ea_warlock_arcs.py    # write parts/ea_warlock_data/arcs.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.parts import ea_warlock_collision as cells
from tools.procgen.parts import ea_warlock_guns as guns
from tools.procgen.parts import ea_warlock_turrets as turrets
from tools.procgen.parts import ea_warlock_hull as hull
from tools.procgen.parts import ea_warlock_source as source
from tools.procgen.styles.ea_warlock import ea_warlock

SPARE_M = 1.0
STEP_DEG = 5.0  # a bearing's floor is the highest of its own and its two neighbors' this far off
TILT_STEP_DEG = 2.0
TOP_DEG = 60.0  # what stands in the way above this is not a floor
ALONG_M = 2.0
RING = 8
POINTS = 12  # the most a mount's floor is given by (``FLOOR_POINTS``, native/src/capital_gun_arcs.rs)
LICENCE = ("CC BY-SA (https://creativecommons.org/licenses/by-sa/3.0/): measured from a third-party reference model by Mike1701 "
           "(https://www.thingiverse.com/thing:417538), not GPL; attribution in docs/third-party.md, 'Reference-derived data'")


def tube(kind: str, hand: int) -> np.ndarray:
    """Points on the barrels' tubes in the tilting frame (the pin at its origin, the barrels along -z): ``(n, 3)``."""
    s = turrets.GUNS[kind]
    length = float(s.pin_z - s.muzzle_z)
    along = np.arange(length - guns.FORE_M[kind], length + SPARE_M + 1e-9, ALONG_M)
    turn = 2.0 * np.pi * np.arange(RING) / RING
    ring = (s.radius + SPARE_M) * np.stack([np.cos(turn), np.sin(turn)], axis=1)
    out = []
    for x in s.axes:
        a, r = np.meshgrid(along, np.arange(RING), indexing="ij")
        out.append(np.stack([hand * x + ring[r.ravel(), 0], ring[r.ravel(), 1], -a.ravel()], axis=1))
    return np.concatenate(out)


class Framed:
    """What was built on the hull, by its collision hulls."""

    def __init__(self) -> None:
        self.shapes = [shape for group in hull.frame_shapes().values() for shape in group]

    def holds(self, points: np.ndarray) -> np.ndarray:
        out = np.zeros(len(points), dtype=bool)
        for shape in self.shapes:
            low, high = shape.points.min(axis=0), shape.points.max(axis=0)
            if np.all(points.min(axis=0) < high) and np.all(points.max(axis=0) > low):
                out |= (points @ np.asarray(shape.faces.normals).T <= np.asarray(shape.faces.offsets)).all(axis=1)
        return out


def beside(seat: dict, resting: dict[str, np.ndarray]) -> list[cells.Solid]:
    """The other turrets a seat's barrels can reach, each as it rests."""
    far = float(np.linalg.norm(tube(seat["kind"], int(seat.get("hand", 1))), axis=1).max() + np.linalg.norm(guns.pin(seat["kind"])))
    pivot, out = np.array(seat["pivot"], dtype=float), []
    for name, tris in resting.items():
        corners = tris.reshape(-1, 3)
        if name != guns.mount_name(seat) and float(np.linalg.norm(np.clip(pivot, corners.min(axis=0), corners.max(axis=0)) - pivot)) < far:
            out.append(cells.Solid(tris))
    return out


def floors(seat: dict, solids: list[cells.Solid | Framed]) -> list[tuple[float, float]]:
    """A seat's floor as ``(bearing, lowest tilt)`` points (``line``), or nothing when its barrels dip all the way everywhere."""
    kind, hand = seat["kind"], int(seat.get("hand", 1))
    pivot, up = np.array(seat["pivot"], dtype=float), np.array([0.0, float(seat["side"]), 0.0])
    ahead = np.array([0.0, 0.0, -1.0])
    out = np.array([np.sign(pivot[0]), 0.0, 0.0]) if abs(pivot[0]) > 1e-3 else np.cross(ahead, up)
    pin = np.array(guns.pin(kind))
    local = tube(kind, hand)
    tilts = np.arange(guns.TILT_DEG[0], TOP_DEG + 1e-9, TILT_STEP_DEG)
    bearings = np.arange(-180.0, 180.0, STEP_DEG)
    low = np.empty(len(bearings))
    for k, bearing in enumerate(np.radians(bearings)):
        way = ahead * np.cos(bearing) + out * np.sin(bearing)
        right = np.cross(way, up)
        hinge = pivot + up * pin[1] - way * pin[2]
        blocked = np.zeros(len(tilts), dtype=bool)
        for j, tilt in enumerate(np.radians(tilts)):
            fore, over = way * np.cos(tilt) + up * np.sin(tilt), up * np.cos(tilt) - way * np.sin(tilt)
            points = hinge + local[:, :1] * right + local[:, 1:2] * over - local[:, 2:3] * fore
            blocked[j] = any(bool(solid.holds(points).any()) for solid in solids)
        low[k] = guns.TILT_DEG[0] if not blocked.any() else min(float(tilts[np.flatnonzero(blocked)[-1]]) + TILT_STEP_DEG, TOP_DEG)
    safe = np.maximum(low, np.maximum(np.roll(low, 1), np.roll(low, -1)))
    return [] if float(safe.max()) <= guns.TILT_DEG[0] else line(bearings, safe)


def line(bearings: np.ndarray, floor: np.ndarray) -> list[tuple[float, float]]:
    """At most ``POINTS`` points whose straight lines lie on or over ``floor`` everywhere, as little over it as that many points allow.

    The game keeps the first and the last point's tilt out to dead astern, so no point stands there. A piece between two bearings
    starts as the line through the floor at both and is lifted as a whole until it clears the floor between them; a point takes
    the higher of its two pieces.
    """
    n = len(bearings)

    def piece(i: int, j: int) -> tuple[float, float]:  # (how far over the floor in all, the lift) of the piece from i to j
        if i < 0 or j >= n:  # level, out to dead astern
            span, at = (floor[:j + 1], floor[j]) if i < 0 else (np.append(floor[i:], floor[0]), floor[i])
            lift = float(span.max() - at)
            return float((at + lift - span).sum()), lift
        along = floor[i] + (floor[j] - floor[i]) * (np.arange(i, j + 1) - i) / (j - i)
        lift = float(max((floor[i:j + 1] - along).max(), 0.0))
        return float((along + lift - floor[i:j + 1]).sum()), lift

    knots = range(1, n)
    best = {(1, j): (piece(-1, j)[0], (j,)) for j in knots}
    for count in range(2, POINTS + 1):
        for j in knots:
            found = [(best[count - 1, i][0] + piece(i, j)[0], (*best[count - 1, i][1], j)) for i in knots if i < j and (count - 1, i) in best]
            if found:
                best[count, j] = min(found)
    _, _, chosen = min((round(cost + piece(j, n)[0], 6), len(path), path) for (_, j), (cost, path) in best.items())  # the fewest that do as well
    lifts = [piece(i, j)[1] for i, j in zip((-1, *chosen), (*chosen, n), strict=True)]
    return [(float(bearings[k]), float(np.ceil(2.0 * (floor[k] + max(lifts[at], lifts[at + 1])) - 1e-9) / 2.0) + 0.0) for at, k in enumerate(chosen)]  # to half a degree, upward


def over(points: list[tuple[float, float]], bearings: np.ndarray) -> np.ndarray:
    """The floor ``points`` give at each of ``bearings``, as the game reads them."""
    return np.interp(bearings, [b for b, _ in points], [f for _, f in points])


def main() -> int:
    solid, framed = cells.Solid(source.solid(), hull.hollows()), Framed()
    resting = {name: mesh.vertices[mesh.faces][..., :3] for name, mesh in guns.at_rest(ea_warlock().style)}
    rows = {}
    for seat in source.seats():
        near = beside(seat, resting)
        found = floors(seat, [solid, framed, *near])
        name = guns.mount_name(seat)
        if found:
            rows[name] = [[b, f] for b, f in found]
        print(f"{name:18s} {len(near)} turrets in reach, {len(found):2d} points, highest floor {max((f for _, f in found), default=guns.TILT_DEG[0]):5.1f}", flush=True)
    text = json.dumps({"_licence": LICENCE, "floor_deg": rows}, indent=1)
    guns.ARCS_FILE.write_text(text + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {len(rows)} of {len(source.seats())} turrets to {guns.ARCS_FILE}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

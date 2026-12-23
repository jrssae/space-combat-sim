#!/usr/bin/env python3
"""Where the Centauri Primus's big shells are cut so that a convex hull round each piece lies close to them.

The hull is mirrored side to side and top to bottom, so a shell on the middle line is cut in one quarter and a shell of one side in its
upper half; the cells are mirrored, and two that meet on the middle plane are one where a hull round both is as close. Each shell is first cut along the docking
bay's walls (:data:`FIRST`), so no piece reaches into the bay's open space, then again and again where a cut takes the most room away.

    python3 tools/refview/centauri_primus_collision.py [part ...]    # write parts/centauri_primus_data/collision.json, or only some parts of it
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from typing import NamedTuple

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.core import collision as col
from tools.procgen.parts import centauri_primus_hull as hull

FAR = 9999.0
LONG = (-FAR, FAR)


def _round_throat(name: str) -> tuple[tuple[int, float, float, float], ...]:
    """Cuts that leave an engine's throat open: at its floor, and past it along its walls."""
    x, floor, mouth, half_w, half_h = hull.ENGINES[name]
    past = (floor - 1.0, mouth + 1.0)
    return (2, floor - 0.5, *LONG), (0, x - half_w + 0.2, *past), (0, x + half_w - 0.2, *past), (1, half_h - 0.2, *past)


# The cuts made first: an axis, where on it, and the stretch of the ship (z) a piece must lie in to be cut.
IN_BAY = (500.0, 680.0)
FIRST: dict[str, tuple[tuple[int, float, float, float], ...]] = {
    # past the bay's sides, then across and along the shoulders the big turrets stand on
    "body": (*((2, z, *LONG) for z in (507.0, 679.0, 760.0, 806.0, 848.0, 893.0, 968.0, 1050.0)), (0, 128.0, 847.0, 1051.0), (0, 206.0, 847.0, 969.0)),
    "stern": ((2, 1080.0, *LONG), (0, 100.0, 1079.0, 1300.0)),
    "bay": ((2, 679.0, *LONG), (0, 79.0, *IN_BAY), (0, 46.5, *IN_BAY)),
    "arm": ((2, 679.0, *LONG), (0, 79.0, 470.0, 680.0)),
    "fin": ((1, 45.6, *LONG), (1, 81.6, *LONG), (1, 117.6, *LONG)),  # where a straight chord strays least from the curved edges
    "engine_inner": _round_throat("engine_inner"),
    "engine_outer": _round_throat("engine_outer"),
}
# How many pieces a shell's quarter (or half) may come to, and the least room, m3, a cut must take away.
CELLS = {"body": 17, "bay": 8, "arm": 6, "wing_inner": 5, "wing_outer": 4, "fin": 4, "stern": 3, "spike": 3, "prong": 5, "engine_inner": 7, "engine_outer": 7, "crown": 4, "roof_house": 4,
         "spine_house": 2, "strip": 2, "stern_dome": 2, "edge_tube": 2, "tip_fin": 3}  # fmt: skip
GAIN_M3 = 400.0
JOIN = 1.04  # two cells are one if a hull round both is no bigger than theirs by this much
SHARES = (0.12, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.88)


def room(points: np.ndarray) -> float:
    """The volume of the convex hull round points, m3."""
    p = np.unique(np.round(points, 2), axis=0)
    if len(p) < 4 or np.ptp(p, axis=0).min() < 0.3:
        return 0.0
    try:
        shape = col.hull("piece", p, 16, strict=False)
    except ValueError:
        return 0.0
    middle, out = shape.points.mean(axis=0), 0.0
    for n, d in zip(np.asarray(shape.faces.normals), np.asarray(shape.faces.offsets), strict=True):
        on = shape.points[np.abs(shape.points @ n - d) < 1e-3 * float(np.ptp(shape.points))]
        if len(on) < 3:
            continue
        a = on - on.mean(axis=0)
        u = a[np.argmax((a * a).sum(axis=1))]
        u = u / np.sqrt(u @ u)
        a = a[np.argsort(np.arctan2(a @ np.cross(n, u), a @ u))]
        out += 0.5 * abs(float((np.cross(a, np.roll(a, -1, axis=0)) @ n).sum())) * float(d - middle @ n) / 3.0
    return out


Box = list[float]  # x0, y0, z0, x1, y1, z1


def _halves(box: Box, axis: int, at: float) -> tuple[Box, Box]:
    low, high = list(box), list(box)
    low[axis + 3] = high[axis] = at
    return low, high


class Leaf(NamedTuple):
    """A cell with the points of the shell it holds, the room a hull round them takes, and the best cut of it (what it gains, the axis, where)."""

    box: Box
    points: np.ndarray
    room: float
    cut: tuple[float, int, float] | None


def _leaf(tris: np.ndarray, box: Box, look: bool = True) -> Leaf | None:
    """A shell's cell, with its best cut if one is looked for; None where it holds nothing."""
    points = hull.piece(tris, box)
    if not len(points):
        return None
    own, best = room(points), None
    lo, hi = points.min(axis=0), points.max(axis=0)
    for axis in range(3) if look and own > GAIN_M3 else ():
        if hi[axis] - lo[axis] < 6.0:
            continue
        for share in SHARES:
            at = round(float(lo[axis] + share * (hi[axis] - lo[axis])), 1)
            halves = [hull.piece(tris, half) for half in _halves(box, axis, at)]
            if all(len(p) for p in halves) and (gain := own - sum(room(p) for p in halves)) > (best[0] if best else 0.0):
                best = (gain, axis, at)
    return Leaf(box, points, own, best)


def _joined(tris: np.ndarray, boxes: list[Box], axis: int) -> list[Box]:
    """The cells mirrored in a middle plane (``axis`` 0 or 1), those that meet on it joined with their mirror image where that costs little."""
    out = []
    for box in boxes:
        twin = list(box)
        twin[axis], twin[axis + 3] = -box[axis + 3], -box[axis]
        if box[axis] == 0.0:
            both = list(box)
            both[axis] = twin[axis]
            if room(hull.piece(tris, both)) <= JOIN * (room(hull.piece(tris, box)) + room(hull.piece(tris, twin))):
                out.append(both)
                continue
        out += [box, twin]
    return out


def cells(job: tuple[str, np.ndarray]) -> tuple[list[Box], list[int]]:
    """A shell's cells, and the room its pieces take after each cut (thousands of m3, of the quarter or half that is cut)."""
    name, tris = job
    lo = tris.min(axis=(0, 1))
    box = [0.0 if lo[0] < -1.0 else -FAR, 0.0 if lo[1] < -1.0 else -FAR, -FAR, FAR, FAR, FAR]
    boxes = [box]
    for axis, at, z0, z1 in FIRST.get(name, ()):
        cut = []
        for b in boxes:
            p = hull.piece(tris, b)
            split = len(p) and p[:, 2].min() > z0 and p[:, 2].max() < z1 and p[:, axis].min() < at < p[:, axis].max()
            cut += _halves(b, axis, at) if split else [b]
        boxes = cut
    leaves = [leaf for b in boxes if (leaf := _leaf(tris, b))]
    steps = [round(sum(leaf.room for leaf in leaves) / 1000.0)]
    while len(leaves) < CELLS[name]:
        k = max(range(len(leaves)), key=lambda i: leaves[i].cut[0] if leaves[i].cut else 0.0)
        cut = leaves[k].cut
        if cut is None or cut[0] < GAIN_M3:
            break
        old = leaves.pop(k)
        leaves += [leaf for b in _halves(old.box, *cut[1:]) if (leaf := _leaf(tris, b))]
        steps.append(round(sum(leaf.room for leaf in leaves) / 1000.0))
    out = [leaf.box for leaf in leaves ]
    for axis in (0, 1):
        if box[axis] == 0.0:
            out = _joined(tris, out, axis)
    return out, steps


def main() -> int:
    jobs = []
    for name, tris in hull.whole_parts():
        if name not in CELLS or (sys.argv[1:] and name not in sys.argv[1:]):
            continue
        lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
        if hi[0] < 1.0 or hi[1] < 1.0:
            continue  # the mirror image of another
        jobs.append((name, tris))
    out: dict[str, list[Box]] = json.loads(hull.CELLS_FILE.read_text(encoding="utf-8")) if sys.argv[1:] else {}
    with ProcessPoolExecutor(5) as pool:
        for j, (found, steps) in zip(jobs, pool.map(cells, jobs), strict=True):
            name = j[0]
            out[name] = found
            print(name, len(found), steps, f"of {abs(float(np.einsum('ij,ij->', j[1][:, 0], np.cross(j[1][:, 1], j[1][:, 2])))) / 6000.0:.0f}", flush=True)
    hull.CELLS_FILE.write_text(json.dumps(out, separators=(",", ":")) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Centauri shuttle's parts off its reference STL into the generator's table (``parts/centauri_shuttle_data.json``;
M10-T97).

The reference (``references/Centauri_Shuttle.stl``, gitignored, on the maintainer's machine) is built of 420 shells, most of them
open: the deck with the hull's rim, the belly with the spine, the stern column and the keel housing, the stern's recess and its back
wall, a wing's lower and upper skins, the blisters, six nozzle bells each with a collar of finned housings, a throat plate and a
ring of teeth, eight stern thrusters, two stacks of radiator slats, the deck's fins, the spine's rails, ribs and ridge, the nose's
fin and housings, the canopy's fittings and the keel's rails. Each is re-measured as numbers, as the Sky Serpent's and the Flyer's
are: a loft's stations (at each its two ends and its two edges at fixed shares between them), a bell's radii along its axis, a
collar's housings by angle and radius. Nothing of the mesh is copied.

    .venv/bin/python3 -I tools/refview/centauri_shuttle_measure.py
"""

from __future__ import annotations

import json
import sys
from collections.abc import Sequence
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402
from tools.refview.omega_measure import crossings_h, crossings_r, slice_segments  # noqa: E402

STL = ROOT / "references" / "Centauri_Shuttle.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "centauri_shuttle_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): "
    "measured from a third-party reference model, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")
LENGTH_M = 36.0
BOX_TOL_M = 0.2

# The big shells: name, box centre, box size.
SHELLS = {
    "deck": ((0.0, -2.28, 16.95), (28.03, 7.38, 33.5)),
    "belly": ((0.0, -2.29, 16.99), (28.03, 8.52, 33.97)),
    "wing_low": ((17.1, 1.74, 27.59), (17.78, 10.02, 15.86)),
    "wing_up": ((17.18, 1.73, 28.35), (16.88, 9.99, 14.35)),
    "blister": ((3.66, -1.0, 17.86), (3.41, 1.73, 12.01)),
    "wall": ((0.0, -2.28, 32.12), (25.52, 5.26, 0.0)),
}
NOZZLES = ((3.29, -2.28), (6.81, -2.28), (9.44, -2.28))  # each starboard nozzle's axis (x, y)
NOZZLE_REACH_M = 0.45  # a nozzle's shells (bell, collar, throat plate, teeth) centre this near its axis
# The frame at each blister's front: five open sheets, read together as one piece standing on the deck.
STRAP_BOX = ((1.9, -1.8, 13.45), (5.4, -0.4, 14.0))

# The hull: shares of the half width its sections are read at, close-set at the rim.
BODY_SHARES = (0.0, 0.05, 0.1, 0.16, 0.22, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.87, 0.92, 0.95, 0.97, 0.985, 0.995, 0.999)
BODY_Z = (0.03, 0.08, 0.15, 0.25, 0.4, 0.6, 0.8, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, *np.arange(7.0, 32.01, 1.0), 32.11, 32.5, 33.0,
          33.4, 33.55, 33.62, 33.69)  # fmt: skip
SPINE_FROM_Z = 6.2  # the canopy's front: from here aft the middle of the deck lies under the spine
SPINE_REACH_M = 2.3  # how far out the spine, its strakes and the keel housing reach
KEEL_FROM_Z = 27.5
RECESS_Z = (32.14, 32.5, 33.0, 33.4, 33.55, 33.65, 33.7)
COLUMN_HALF_M = 1.3  # the stern column and the keel housing lie within this of the centre plane
SKIN_M = 0.02  # a face this far past the deck or the belly belongs to what stands on it
BURY_M = 0.2  # an open piece is closed this deep inside the hull it stands on

SMALL_LEVELS = 6
PIECE_LEVEL_M, PIECE_LEVELS = (0.4, 1.0), (4, 6, 10)  # a small piece's count of shares by how wide it is across
MIN_PIECE_ACROSS_M = 0.12
MIN_PIECE_M = 0.3  # the smallest piece measured (the checklist's bar for a small craft)
MIN_PIECE_TRIS = 8
THRUSTER_BOX_M = (0.53, 0.53, 0.82)  # a stern thruster's tube and flared root
END_STATIONS = (0.03, 0.1, 0.25)
# Outlines scribed a few centimetres into the belly's skin: name, kind and the window (x from, x to, z from, z to) each lies in.
SKIN_WINDOWS = (
    ("nose_panel", "panel", (-0.01, 1.62, 5.2, 10.02)),
    ("hatch_fore", "hatch", (1.4, 4.1, 13.5, 16.2)),
    ("hatch_aft", "hatch", (2.3, 4.95, 21.9, 24.5)),
    ("aft_panel", "panel", (4.4, 7.9, 25.0, 29.9)),
)
KEEL_GRID_WINDOW = (0.0, 1.0, 29.7, 31.0)  # the nested frames under the keel housing (x, z), below KEEL_GRID_Y
KEEL_GRID_Y = -6.0
OVAL_WINDOW = (1.7, 1.81, -1.32, -0.4, 7.1, 8.52)  # the three dimples in each flank of the canopy: x, y and z
OVAL_FACE_M2 = 0.02  # a dimple is meshed finer than this; the flank round it is not
MERGE_M = 0.1  # a groove's two edges are read as one line
Z, X, Y = (0, 1, 2), (1, 2, 0), (0, 2, 1)  # (u, v, along) for a loft along z, x and y read at heights; below, read across


def cosine_shares(n: int) -> list[float]:
    """Shares from 0 to 1, close-set at both ends: a wing's chord, whose edges turn quickly."""
    return [round(float(0.5 - 0.5 * np.cos(np.pi * k / (n - 1))), 4) for k in range(n)]


def even_shares(n: int) -> list[float]:
    return [round(k / (n - 1), 4) for k in range(n)]


def read_station(local: np.ndarray, t: float, shares: list[float]) -> list | None:
    """One section of a shell in its loft frame (u, v, along): [t, v from, v to, the least u at each share of v, the greatest u]."""
    segs = slice_segments(local, t)
    if len(segs) < 2:
        return None
    v = segs[:, :, 1]
    lo, hi = float(v.min()), float(v.max())
    if hi - lo < 1e-4:
        return None
    eps = 2e-3
    levels = lo + (hi - lo) * np.clip(np.asarray(shares), eps, 1.0 - eps)
    n = len(levels)
    left, right = np.full(n, np.nan), np.full(n, np.nan)
    for k, xs in enumerate(crossings_h(segs, levels)):
        if len(xs):
            left[k], right[k] = xs[0], xs[-1]
    good = ~np.isnan(left)
    if good.sum() < 2:
        return None
    idx = np.arange(n)
    left, right = np.interp(idx, idx[good], left[good]), np.interp(idx, idx[good], right[good])
    return [round(float(t), 3), round(lo, 4), round(hi, 4), [round(float(x), 4) for x in left], [round(float(x), 4) for x in right]]


def stations_at(lo: float, hi: float, step: float) -> np.ndarray:
    """Where a loft is read: ``step`` apart either way from its middle, and close inside both ends, where it turns quickly."""
    mid, half = 0.5 * (lo + hi), 0.5 * (hi - lo)
    inner = np.arange(0.0, half - 0.02, step)
    ends = [half - d for d in END_STATIONS if d < 0.8 * half] or [0.6 * half]
    offs = np.unique(np.round(np.concatenate([inner, ends]), 4))
    return np.unique(np.round(np.concatenate([mid - offs, mid + offs]), 4))


def measure_loft(tris: np.ndarray, axes: tuple[int, int, int], step: float, shares: list[float]) -> dict:
    """A shell's stations along its loft axis, in the frame ``axes`` = (u, v, along)."""
    local = tris[:, :, list(axes)]
    lo, hi = float(local[:, :, 2].min()), float(local[:, :, 2].max())
    stations = [s for t in stations_at(lo, hi, step) if (s := read_station(local, float(t), shares)) is not None]
    return {"axes": list(axes), "shares": shares, "span": [round(lo, 3), round(hi, 3)], "stations": stations}


def columns(segs: np.ndarray, xs: np.ndarray) -> list[np.ndarray]:
    """The sorted heights where each upright line x crosses a section (x, y)."""
    return crossings_h(segs[:, :, ::-1], xs) if len(segs) else [np.zeros(0) for _ in xs]


def line_through(xs: np.ndarray, ys: np.ndarray, at: np.ndarray) -> np.ndarray:
    """A hull face is flat across: its height at ``at`` from the two innermost columns read clear of what stands on it."""
    slope = (ys[1] - ys[0]) / (xs[1] - xs[0])
    return ys[0] + slope * (at - xs[0])


def measure_body(deck: np.ndarray, belly: np.ndarray) -> dict:
    """The hull's sections: at each z its half width and, at fixed shares of it, the belly's and the deck's heights, the two
    sides averaged. Under the spine and over the keel housing the flat faces are carried in from the columns beside them."""
    both = np.concatenate([deck, belly])
    shares = np.asarray(BODY_SHARES)
    stations = []
    for z in BODY_Z:
        segs = slice_segments(both, float(z))
        if len(segs) < 3:
            continue
        half = float(np.abs(segs[:, :, 0]).max())
        xs = shares * half
        top, bottom = np.full(len(xs), np.nan), np.full(len(xs), np.nan)
        for k, (a, b) in enumerate(zip(columns(segs, xs), columns(segs, -xs), strict=True)):
            if len(a) and len(b):
                top[k], bottom[k] = 0.5 * (a[-1] + b[-1]), 0.5 * (a[0] + b[0])
        good = ~np.isnan(top)
        top, bottom = np.interp(xs, xs[good], top[good]), np.interp(xs, xs[good], bottom[good])
        if z >= SPINE_FROM_Z:
            clear = np.flatnonzero(xs >= SPINE_REACH_M)[:2]
            under = xs < SPINE_REACH_M
            top[under] = line_through(xs[clear], top[clear], xs[under])
            if z >= KEEL_FROM_Z:
                bottom[under] = line_through(xs[clear], bottom[clear], xs[under])
        stations.append([round(float(z), 3), round(half, 4), [round(float(v), 4) for v in bottom], [round(float(v), 4) for v in top]])
    return {"shares": list(BODY_SHARES), "span": [round(float(both[:, :, 2].min()), 3), round(float(deck[:, :, 2].max()), 3)], "stations": stations}


def measure_recess(deck: np.ndarray, wall_z: float) -> dict:
    """The pocket in the stern: at each z its half width and, at the hull's shares of it, its floor's and its roof's heights."""
    shares = np.asarray(BODY_SHARES)
    stations = []
    for z in RECESS_Z:
        segs = slice_segments(deck, float(z))
        scan = np.arange(COLUMN_HALF_M + 0.2, 14.0, 0.02)
        open_ = [len(c) >= 3 and c[-2] - c[-3] > 0.02 for c in columns(segs, scan)]
        half = float(scan[np.flatnonzero(open_)[-1]])
        xs = shares * half
        roof, floor = np.full(len(xs), np.nan), np.full(len(xs), np.nan)
        for k, (a, b) in enumerate(zip(columns(segs, xs), columns(segs, -xs), strict=True)):
            if xs[k] >= COLUMN_HALF_M + 0.2 and len(a) >= 3 and len(b) >= 3:
                roof[k], floor[k] = 0.5 * (a[-2] + b[-2]), 0.5 * (a[-3] + b[-3])
        good = np.flatnonzero(~np.isnan(roof))
        inner = xs < xs[good[0]]
        roof[inner], floor[inner] = line_through(xs[good[:2]], roof[good[:2]], xs[inner]), line_through(xs[good[:2]], floor[good[:2]], xs[inner])
        roof, floor = np.interp(xs, xs[~np.isnan(roof)], roof[~np.isnan(roof)]), np.interp(xs, xs[~np.isnan(floor)], floor[~np.isnan(floor)])
        stations.append([round(float(z), 3), round(half, 4), [round(float(v), 4) for v in floor], [round(float(v), 4) for v in roof]])
    return {"shares": list(BODY_SHARES), "span": [round(wall_z, 3), round(float(deck[:, :, 2].max()), 3)], "stations": stations}


def hull_faces(body: dict):
    """The deck's and the belly's heights at any (x, z), from the hull's table."""
    zs = np.array([s[0] for s in body["stations"]])
    half = np.array([s[1] for s in body["stations"]])
    shares = np.asarray(body["shares"])
    bottoms, tops = np.array([s[2] for s in body["stations"]]), np.array([s[3] for s in body["stations"]])

    def face(table: np.ndarray, x: np.ndarray, z: np.ndarray) -> np.ndarray:
        x, z = np.abs(np.asarray(x, dtype=float)), np.asarray(z, dtype=float)
        k = np.clip(np.searchsorted(zs, z), 1, len(zs) - 1)
        f = np.clip((z - zs[k - 1]) / (zs[k] - zs[k - 1]), 0.0, 1.0)
        out = np.empty(x.shape)
        for i in np.ndindex(x.shape):
            a = np.interp(x[i] / half[k[i] - 1], shares, table[k[i] - 1])
            b = np.interp(x[i] / half[k[i]], shares, table[k[i]])
            out[i] = (1.0 - f[i]) * a + f[i] * b
        return out

    return (lambda x, z: face(tops, x, z)), (lambda x, z: face(bottoms, x, z))


def centroids(tris: np.ndarray) -> np.ndarray:
    return tris.mean(axis=1)


def bell_profile(bell: np.ndarray, axis: tuple[float, float]) -> dict:
    """A nozzle bell as a body of revolution: its outside radius along z, and its inside radius from the floor of its mouth."""
    z0, z1 = float(bell[:, :, 2].min()), float(bell[:, :, 2].max())
    ang = 2.0 * np.pi * (np.arange(48) + 0.5) / 48
    zs = np.unique(np.round(np.concatenate([np.linspace(z0 + 0.01, z1 - 0.01, 15), [z1 - 0.05, z1 - 0.12, z1 - 0.25]]), 3))
    outer, inner = [], []
    for z in zs:
        hits = [c for c in crossings_r(slice_segments(bell, float(z)), axis, ang) if len(c)]
        if not hits:
            continue
        outer.append([float(z), round(float(np.median([c[-1] for c in hits])), 4)])
        twice = [c[0] for c in hits if len(c) >= 2 and c[-1] - c[0] > 0.02]
        if len(twice) > len(hits) // 2:
            inner.append([float(z), round(float(np.median(twice)), 4)])
    # The mouth's floor: the flat ring facing aft inside the bell, behind which the root is solid.
    n = np.cross(bell[:, 1] - bell[:, 0], bell[:, 2] - bell[:, 0])
    flat = np.abs(n[:, 2]) > 0.98 * np.linalg.norm(n, axis=1)
    c = bell.mean(axis=1)
    floor = flat & (np.hypot(c[:, 0] - axis[0], c[:, 1] - axis[1]) < inner[0][1]) & (c[:, 2] < inner[0][0])
    return {"z": [round(z0, 3), round(z1, 3)], "floor": round(float(np.median(c[floor, 2])), 3), "outer": outer, "inner": inner}


def _runs(flags: np.ndarray) -> list[tuple[int, int]]:
    """The runs of true round a closed circle of flags, as (first, last) indices; a run across the end comes back with last
    past the circle's length."""
    n = len(flags)
    if flags.all():
        return [(0, n - 1)]
    start = int(np.flatnonzero(~flags)[0])
    rolled = np.roll(flags, -start)
    out, k = [], 0
    while k < n:
        if rolled[k]:
            j = k
            while j + 1 < n and rolled[j + 1]:
                j += 1
            out.append((k + start, j + start))
            k = j + 1
        else:
            k += 1
    return out


def collar_table(collar: np.ndarray, axis: tuple[float, float]) -> dict:
    """A nozzle's collar: the housings that stand round the bell (each an arc of angle with its inside, body and fin radii
    along z and its count of fins) and the pipes that ring it between them."""
    z0, z1 = float(collar[:, :, 2].min()), float(collar[:, :, 2].max())
    step = 0.5
    ang = np.radians(np.arange(0.0, 360.0, step))
    zs = np.linspace(z0 + 0.08, z1 - 0.12, 9)
    cuts = [crossings_r(slice_segments(collar, float(z)), axis, ang) for z in zs]
    seen = np.array([[len(c) > 0 and c[-1] - c[0] > 0.05 for c in cut] for cut in cuts])
    housed = seen.sum(axis=0) >= 6
    housings = []
    for a, b in _runs(housed):
        if (b - a) * step < 8.0:
            continue
        cols = np.arange(a, b + 1) % len(ang)
        rows = []
        for z, cut in zip(zs, cuts, strict=True):
            hits = [cut[k] for k in cols if len(cut[k])]
            if len(hits) < 3:
                continue
            last = np.array([c[-1] for c in hits])
            rows.append([round(float(z), 3), round(float(np.median([c[0] for c in hits])), 4), round(float(np.percentile(last, 15)), 4),
                         round(float(np.percentile(last, 98)), 4)])  # fmt: skip
        fine = np.radians(np.arange(a * step, b * step + 1e-6, 0.1))
        mid = crossings_r(slice_segments(collar, float(zs[len(zs) // 2])), axis, fine)
        reach = np.array([c[-1] if len(c) else 0.0 for c in mid])
        body, fin = np.percentile(reach, 15), np.percentile(reach, 98)
        fins = len(_runs(np.concatenate([[False], reach > 0.5 * (body + fin), [False]]))) if fin - body > 0.03 else 0
        housings.append({"arc_deg": [round(a * step, 1), round(b * step, 1)], "z": [round(z0, 3), round(z1, 3)], "rows": rows, "fins": fins})
    pipes = []
    gap = np.flatnonzero(~housed & seen.any(axis=0))
    if len(gap):
        k = int(gap[len(gap) // 2])
        scan = np.arange(z0 + 0.01, z1, 0.01)
        hit = np.array([len(c := crossings_r(slice_segments(collar, float(z)), axis, ang[k : k + 1])[0]) > 0 and c[-1] - c[0] > 0.02 for z in scan])
        for a, b in _runs(np.concatenate([[False], hit, [False]])):
            za, zb = float(scan[a - 1]), float(scan[b - 1])
            cut = crossings_r(slice_segments(collar, 0.5 * (za + zb)), axis, ang)
            c = cut[k]
            ring, tube = 0.5 * (c[0] + c[-1]), 0.5 * (zb - za + 0.01)
            on = np.array([len(x) > 0 and abs(0.5 * (x[0] + x[-1]) - ring) < 0.25 for x in cut]) | housed
            arc = max(_runs(on), key=lambda r: r[1] - r[0])
            pipes.append({"z": round(0.5 * (za + zb), 3), "ring": round(float(ring), 4), "tube": round(float(tube), 4),
                          "arc_deg": [round(arc[0] * step, 1), round(arc[1] * step, 1)]})
    return {"housings": housings, "pipes": pipes}


def _outline(points: np.ndarray) -> list[list[float]]:
    """The convex outline of some (x, z) points, a groove's two edges and its corners' bevels read as one corner each."""
    centre = points.mean(axis=0)
    turn = lambda a, b, c: (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])  # noqa: E731
    hull: list[np.ndarray] = []
    for run in (points[np.lexsort((points[:, 1], points[:, 0]))], points[np.lexsort((points[:, 1], points[:, 0]))][::-1]):
        half: list[np.ndarray] = []
        for p in run:
            while len(half) >= 2 and turn(half[-2], half[-1], p) <= 0.0:
                half.pop()
            half.append(p)
        hull += half[:-1]
    corners: list[np.ndarray] = []
    for p in hull:
        near = [k for k, q in enumerate(corners) if np.linalg.norm(p - q) < MERGE_M]
        if not near:
            corners.append(p)
        elif np.linalg.norm(p - centre) > np.linalg.norm(corners[near[0]] - centre):
            corners[near[0]] = p
    return [[round(float(x), 3), round(float(z), 3)] for x, z in corners]


def _clusters(values: np.ndarray, gap: float) -> list[np.ndarray]:
    """Sorted values in runs no further apart than ``gap``."""
    v = np.sort(values)
    return np.split(v, np.flatnonzero(np.diff(v) > gap) + 1)


def measure_skin(belly_shell: np.ndarray, belly) -> dict:
    """What is scribed in the skin, as outlines: the belly's two panels and two hatches a side (a panel as its box and the line
    that splits it), the frames nested under the keel housing, and the dimples in the canopy's flank."""
    n = np.cross(belly_shell[:, 1] - belly_shell[:, 0], belly_shell[:, 2] - belly_shell[:, 0])
    area = 0.5 * np.linalg.norm(n, axis=1)
    down = belly_shell[n[:, 1] < -1.0 * area].reshape(-1, 3)
    skin = down[np.abs(down[:, 1] - belly(down[:, 0], down[:, 2])) < MERGE_M]
    out: dict = {"hatches": [], "panels": []}
    for _, kind, (x0, x1, z0, z1) in SKIN_WINDOWS:
        p = skin[(skin[:, 0] > x0) & (skin[:, 0] < x1) & (skin[:, 2] > z0) & (skin[:, 2] < z1)][:, [0, 2]]
        if kind == "hatch":
            out["hatches"].append(_outline(np.unique(p.round(3), axis=0)))
            continue
        lo, hi = p.min(axis=0), p.max(axis=0)
        inside = p[(p[:, 0] > lo[0] + 2.0 * MERGE_M) & (p[:, 0] < hi[0] - 2.0 * MERGE_M), 0]
        out["panels"].append({"box": [round(float(v), 3) for v in (lo[0], hi[0], lo[1], hi[1])],
                              "split": round(float(inside.mean()), 3) if len(inside) else None})
    x0, x1, z0, z1 = KEEL_GRID_WINDOW
    grid = down[(down[:, 0] > x0) & (down[:, 0] < x1) & (down[:, 2] > z0) & (down[:, 2] < z1) & (down[:, 1] < KEEL_GRID_Y)]
    out["keel_grid"] = []
    for run in _clusters(grid[:, 0], 0.03):
        frame = grid[(grid[:, 0] >= run[0]) & (grid[:, 0] <= run[-1])]
        out["keel_grid"].append([round(float(run.max()), 3), round(float(frame[:, 2].min()), 3), round(float(frame[:, 2].max()), 3)])
    x0, x1, y0, y1, z0, z1 = OVAL_WINDOW
    fine = belly_shell[area < OVAL_FACE_M2].reshape(-1, 3)
    fine = fine[(fine[:, 0] > x0) & (fine[:, 0] < x1) & (fine[:, 1] > y0) & (fine[:, 1] < y1) & (fine[:, 2] > z0) & (fine[:, 2] < z1)]
    out["ovals"] = []
    for run in _clusters(fine[:, 1], 0.08):
        oval = fine[(fine[:, 1] >= run[0]) & (fine[:, 1] <= run[-1])]
        out["ovals"].append({"x": [round(float(oval[:, 0].min()), 3), round(float(oval[:, 0].max()), 3)],
                             "box": [round(float(v), 3) for v in (run[0], run[-1], oval[:, 2].min(), oval[:, 2].max())]})
    return out


def generic_axes(lo: np.ndarray, hi: np.ndarray) -> tuple[int, int, int]:
    """A small piece's loft frame: along its longest side, read at shares of its wider cross side, across its thinner one."""
    size = hi - lo
    w = int(np.argmax(size))
    u, v = sorted((i for i in range(3) if i != w), key=lambda i: size[i])
    return (u, v, w)


def closed_on_hull(loft: dict, deck, belly, on_deck: bool | None = None, box_lo: Sequence[float] = (0.0, 0.0, 0.0)) -> None:
    """An open piece standing on the hull has one edge only where a section should have two: close it inside the hull, under the
    deck or over the belly for a piece read across its height, towards the centre plane for one read across its breadth."""
    u, v, w = loft["axes"]
    for s in loft["stations"]:
        t, lo, hi, left, right = s
        levels = lo + (hi - lo) * np.asarray(loft["shares"])
        thin = np.abs(np.asarray(right) - np.asarray(left)) < 0.02
        if on_deck is None and not thin.any():
            continue
        p = np.zeros((len(levels), 3))
        p[:, v], p[:, w] = levels, t
        if u == 1:
            above = 0.5 * (np.mean(left) + np.mean(right)) > -2.28 if on_deck is None else on_deck
            if above:
                fill = deck(p[:, 0], p[:, 2]) - BURY_M
                s[3] = [round(float(min(a, f)) if (k or on_deck) else float(a), 4) for a, f, k in zip(left, fill, thin, strict=True)]
            else:
                fill = belly(p[:, 0], p[:, 2]) + BURY_M
                s[4] = [round(float(max(b, f)) if k else float(b), 4) for b, f, k in zip(right, fill, thin, strict=True)]
        elif u == 2:
            # A sheet across the stern's pocket (a mount plate): its box's depth, behind the face it shows.
            s[3] = [round(float(min(a, box_lo[2])) if k else float(a), 4) for a, k in zip(left, thin, strict=True)]
        elif u == 0:
            if np.mean(left) > 0.0:
                s[3] = [round(float(a - BURY_M) if k else float(a), 4) for a, k in zip(left, thin, strict=True)]
            else:
                s[4] = [round(float(b + BURY_M) if k else float(b), 4) for b, k in zip(right, thin, strict=True)]


def angles_of(points: list[np.ndarray], axis: np.ndarray) -> list[float]:
    """The way each fin stands out from a thruster's axis (radians), from where its middle lies."""
    return [float(np.arctan2(*(q[:, :2].mean(axis=0) - axis)[::-1])) for q in points]


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    ids = [int(i) for i in np.unique(labels)]
    boxes = {i: (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in ids}
    used: set[int] = set()

    def shell(name: str) -> np.ndarray:
        centre, size = (np.asarray(a) for a in SHELLS[name])
        near = [i for i, (lo, hi) in boxes.items() if np.all(np.abs(0.5 * (lo + hi) - centre) < BOX_TOL_M) and np.all(np.abs(hi - lo - size) < BOX_TOL_M)]
        if len(near) != 1:
            raise SystemExit(f"{name}: {len(near)} shells near {tuple(centre)}")
        used.add(near[0])
        return ref[labels == near[0]]

    deck_shell, belly_shell = shell("deck"), shell("belly")
    body = measure_body(deck_shell, belly_shell)
    recess = measure_recess(deck_shell, float(shell("wall")[:, :, 2].mean()))
    deck, belly = hull_faces(body)
    lofts: dict[str, dict] = {}

    # What stands on the belly shell's flat faces: the spine with the canopy, the stern column, the keel housing.
    c = centroids(belly_shell)
    middle = np.abs(c[:, 0]) < SPINE_REACH_M
    over = c[:, 1] > deck(c[:, 0], c[:, 2]) + SKIN_M
    under = c[:, 1] < belly(c[:, 0], c[:, 2]) - SKIN_M
    recess_z = recess["stations"][0][0]
    spine = belly_shell[middle & over & (c[:, 2] > SPINE_FROM_Z - 0.3) & (c[:, 2] < recess_z)]
    lofts["spine"] = measure_loft(spine, Z, 0.25, even_shares(16))
    column = belly_shell[(np.abs(c[:, 0]) < COLUMN_HALF_M) & (c[:, 2] >= recess_z - 0.05)]
    lofts["column"] = measure_loft(column, Z, 0.15, even_shares(32))
    keel = belly_shell[(np.abs(c[:, 0]) < COLUMN_HALF_M + 0.1) & under & (c[:, 2] > KEEL_FROM_Z) & (c[:, 2] < recess_z)]
    lofts["keel"] = measure_loft(keel, Z, 0.25, even_shares(10))
    closed_on_hull(lofts["keel"], deck, belly)

    wing = np.concatenate([shell("wing_low"), shell("wing_up")])
    lofts["wing"] = measure_loft(wing, (1, 2, 0), 0.5, cosine_shares(16))
    lofts["blister"] = measure_loft(shell("blister"), (1, 0, 2), 0.5, cosine_shares(10))
    closed_on_hull(lofts["blister"], deck, belly, on_deck=True)

    lo_s, hi_s = (np.asarray(a) for a in STRAP_BOX)
    strap = [i for i, (lo, hi) in boxes.items() if i not in used and np.all(lo >= lo_s) and np.all(hi <= hi_s) and (labels == i).sum() >= 6]
    used.update(strap)
    lofts["strap"] = measure_loft(np.concatenate([ref[labels == i] for i in strap]), (1, 2, 0), 0.25, even_shares(SMALL_LEVELS))
    closed_on_hull(lofts["strap"], deck, belly, on_deck=True)

    nozzles = []
    for axis in NOZZLES:
        near = [i for i, (lo, hi) in boxes.items() if i not in used and lo[2] > 31.5 and np.hypot(*(0.5 * (lo + hi)[:2] - np.asarray(axis))) < NOZZLE_REACH_M]
        used.update(near)
        big = [i for i in near if (labels == i).sum() > 100]
        bell = max(big, key=lambda i: boxes[i][1][2] - boxes[i][0][2])
        plate = min(big, key=lambda i: boxes[i][1][2] - boxes[i][0][2])
        (collar,) = [i for i in big if i not in (bell, plate)]
        # The ring of small teeth inside the bell's mouth: two-face shells round this axis, nearer it than any other.
        teeth = [i for i, (lo, hi) in boxes.items() if (labels == i).sum() <= 4 and lo[2] > 31.5 and lo[0] > 0.0
                 and min(NOZZLES, key=lambda a: np.hypot(*(0.5 * (lo + hi)[:2] - np.asarray(a)))) == axis]
        used.update(teeth)
        tooth_r = [float(np.hypot(*(0.5 * (boxes[i][0] + boxes[i][1])[:2] - np.asarray(axis)))) for i in teeth]
        p = ref[labels == plate].reshape(-1, 3)
        nozzles.append({
            "axis": list(axis), "bell": bell_profile(ref[labels == bell], axis),
            # A dished ring: its rim against the bell, its inner edge further aft round the open throat.
            "plate": {"z": [round(float(p[:, 2].min()), 3), round(float(p[:, 2].max()), 3)],
                      "radius": round(float(np.hypot(p[:, 0] - axis[0], p[:, 1] - axis[1]).max()), 4),
                      "hole": round(float(np.hypot(p[:, 0] - axis[0], p[:, 1] - axis[1]).min()), 4)},
            "teeth": {"count": len(teeth), "radius": round(float(np.mean(tooth_r)), 4),
                      "z": [round(float(min(boxes[i][0][2] for i in teeth)), 3), round(float(max(boxes[i][1][2] for i in teeth)), 3)],
                      "size": round(float(np.mean([np.max((boxes[i][1] - boxes[i][0])[:2]) for i in teeth])), 3)},
            **collar_table(ref[labels == collar], axis),
        })  # fmt: skip

    # The small thrusters in the stern's pocket each carry a ring of thin fins round their tube: too thin to loft one by one
    # (0.05 m), so each ring is read as a count, where the fins stand and how far they reach.
    thrusters = []
    for i in sorted(ids, key=lambda k: (round(float(boxes[k][0][0]), 2), round(float(boxes[k][0][1]), 2))):
        lo, hi = boxes[i]
        if i in used or lo[0] < 0.0 or lo[2] < 32.0 or not np.allclose(hi - lo, THRUSTER_BOX_M, atol=0.06):
            continue
        axis = 0.5 * (lo + hi)[:2]
        fins = [j for j in ids if j not in used and j != i and boxes[j][0][2] > lo[2] + 0.2 and float((boxes[j][1] - boxes[j][0]).max()) < 0.45
                and np.hypot(*(0.5 * (boxes[j][0] + boxes[j][1])[:2] - axis)) < 0.45]  # fmt: skip
        used.update(fins)
        points = [ref[labels == j].reshape(-1, 3) for j in fins]
        reach = [np.hypot(q[:, 0] - axis[0], q[:, 1] - axis[1]) for q in points]
        angles = sorted(float(np.degrees(np.arctan2(*(q[:, :2].mean(axis=0) - axis)[::-1])) % 360.0) for q in points)
        thick = []
        for q, a in zip(points, angles_of(points, axis), strict=True):
            thick.append(float(np.ptp((q[:, :2] - axis) @ np.array([-np.sin(a), np.cos(a)]))))
        thrusters.append({
            "axis": [round(float(a), 4) for a in axis], "fins_deg": [round(a, 1) for a in angles],
            "reach": [round(float(np.mean([r.min() for r in reach])), 4), round(float(np.mean([r.max() for r in reach])), 4)],
            "z": [round(float(min(q[:, 2].min() for q in points)), 3), round(float(max(q[:, 2].max() for q in points)), 3)],
            "thick": round(float(np.mean(thick)), 4),
            # Each fin stands tallest just behind its front and falls away aft: where its crest lies.
            "crest_z": round(float(np.mean([q[np.argmax(r), 2] for q, r in zip(points, reach, strict=True)])), 3),
        })  # fmt: skip

    # Every other piece on the centre plane or to starboard (the port side mirrors it), each a small loft of its own.
    pieces, left_out = [], []
    for i in sorted(ids, key=lambda k: (round(float(boxes[k][0][2]), 2), round(float(boxes[k][0][0]), 2), round(float(boxes[k][0][1]), 2))):
        lo, hi = boxes[i]
        count = int((labels == i).sum())
        size = hi - lo
        # A sliver (a thruster's petals, 0.04 to 0.13 m thick) is left out unless it is long (a rail, a window bar).
        sliver = float(np.sort(size)[1]) < MIN_PIECE_ACROSS_M and float(size.max()) < 1.0
        if i in used or float(size.max()) < MIN_PIECE_M or 0.5 * (lo[0] + hi[0]) < -0.02:
            continue
        if count < MIN_PIECE_TRIS or sliver:
            left_out.append(f"{size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m at ({lo[0]:.1f}, {lo[1]:.1f}, {lo[2]:.1f}), {count} faces")
            continue
        axes = generic_axes(lo, hi)
        levels = PIECE_LEVELS[int(np.searchsorted(PIECE_LEVEL_M, size[axes[1]]))]
        loft = measure_loft(ref[labels == i], axes, max(0.3, float(size[axes[2]]) / 8.0), even_shares(levels))
        if len(loft["stations"]) < 2:
            continue
        closed_on_hull(loft, deck, belly, box_lo=lo)
        loft["box"] = [*(round(float(a), 3) for a in lo), *(round(float(a), 3) for a in hi)]
        pieces.append(loft)

    table = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "body": body, "recess": recess, "lofts": lofts, "nozzles": nozzles,
             "thrusters": thrusters, "skin": measure_skin(belly_shell, belly), "pieces": pieces}  # fmt: skip
    OUT.write_text(json.dumps(table, separators=(",", ":")) + "\n", encoding="utf-8")
    count = sum(len(v["stations"]) for v in lofts.values()) + sum(len(v["stations"]) for v in pieces)
    print(f"{len(body['stations'])} hull sections, {len(lofts)} lofts and {len(pieces)} pieces ({count} stations), {len(nozzles)} nozzles -> {OUT}")
    print(f"{len(left_out)} shells of {MIN_PIECE_M} m or more left out (slivers, or under {MIN_PIECE_TRIS} faces):")
    for line in left_out:
        print("  " + line)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Sky Serpent's parts off its reference STL into the generator's table (``parts/sky_serpent_data.json``; M10-T93).

The reference (``references/Drazi_Sky_serpant_fighter_19m.stl``, gitignored, on the maintainer's machine) is built of separate
shells: the fuselage in two pieces, its strakes, dorsal housing, ridge, keel and collars, the wings, fins, pylon, three pods and
their small fittings. Each big shell is re-measured as a loft through half-breadth sections (at each station its floor and top, and its
left and right edges at fixed heights between them); each small fitting as its box, or a bar where it is round. Nothing of the mesh is copied, only
the measured numbers (as the Omega's tables, Q104).

    .venv/bin/python3 -I tools/refview/sky_serpent_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402
from tools.refview.omega_measure import crossings_h, crossings_r, slice_segments  # noqa: E402

STL = ROOT / "references" / "Drazi_Sky_serpant_fighter_19m.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "sky_serpent_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "The reference's licence (expected CC BY-NC-SA 4.0, https://creativecommons.org/licenses/by-nc-sa/4.0/; maintainer to confirm): "
    "measured from a third-party reference model, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the cone is the bow (Q112)
LENGTH_M = 19.12
LEVELS = 16  # heights a half-breadth section is read at, floor to top
ANGLES = 2 * LEVELS  # angles a polar section is read at, so both kinds give rings of one size
POLAR = {"body_aft", "pod", "pod_ventral"}  # round shells, read round their centres (their outermost reach)
SHEETS = {"strake": 0.25}  # open sheets laid over the fuselage: each row filled in to this x, inside the fuselage
END_STATIONS = (0.06, 0.15, 0.3)  # extra stations this far inside each end, where a dome or a point turns quickly
# (u, v, along) for a loft along each axis; "xf" for a flat shell along x, its levels spread along its chord, not its thickness
AXES = {"z": (0, 1, 2), "x": (2, 1, 0), "y": (0, 2, 1), "xf": (1, 2, 0)}

# The lofted shells: name, where the shell's box centre sits (x, y, z), the loft's axis and its station spacing (m).
LOFTS = (
    ("body_fore", (0.0, 0.6, 7.03), "z", 0.35),
    ("body_aft", (0.0, 0.62, 15.98), "z", 0.3),
    ("strake", (1.17, 0.75, 9.75), "z", 0.5),
    ("dorsal", (0.0, 1.74, 7.61), "z", 0.4),
    ("deck", (0.0, 1.25, 6.96), "z", 1.0),
    ("ridge", (0.0, 1.58, 14.57), "z", 0.4),
    ("keel", (0.0, -0.25, 9.19), "z", 0.6),
    ("collar_low", (0.0, 0.12, 12.0), "z", 0.3),
    ("collar_high", (0.0, 1.21, 12.4), "z", 0.3),
    ("wing", (2.6, 1.26, 7.12), "x", 0.15),
    ("fin", (5.98, 1.58, 6.41), "x", 0.15),
    ("pylon", (0.0, -0.8, 12.65), "z", 0.5),
    ("pod", (4.51, 1.78, 8.17), "z", 0.3),
    ("pod_ventral", (0.0, -1.78, 13.74), "z", 0.3),
)
BOX_TOL_M = 0.2
MIN_PIECE_TRIS = 10


def _centre(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    return 0.5 * (lo + hi)


def polar_station(tris_l: np.ndarray, t: float) -> list | None:
    """One round section: [t, cu, cv, reaches], the outline's outermost reach along fixed angles round its centre."""
    segs = slice_segments(tris_l, t)
    if len(segs) < 3:
        return None
    lengths = np.linalg.norm(segs[:, 1] - segs[:, 0], axis=1)
    c = (segs.mean(axis=1) * lengths[:, None]).sum(0) / max(float(lengths.sum()), 1e-9)
    ang = 2.0 * np.pi * np.arange(ANGLES) / ANGLES
    reach = np.array([r[-1] if len(r) else np.nan for r in crossings_r(segs, (float(c[0]), float(c[1])), ang)])
    good = ~np.isnan(reach)
    if good.sum() < 3:
        return None
    reach = np.interp(np.arange(ANGLES), np.flatnonzero(good), reach[good], period=ANGLES)
    return [round(float(t), 3), round(float(c[0]), 4), round(float(c[1]), 4), [round(float(r), 4) for r in reach]]


def station(tris_l: np.ndarray, t: float, sheet_to: float | None = None) -> list | None:
    """One section of a shell in its loft frame: [t, floor, top, lefts, rights], or None where the plane misses it."""
    segs = slice_segments(tris_l, t)
    if len(segs) < 3:
        return None
    v = segs[:, :, 1]
    lo, hi = float(v.min()), float(v.max())
    if hi - lo < 1e-4:
        return None
    eps = 1e-3 * (hi - lo)
    levels = np.linspace(lo + eps, hi - eps, LEVELS)
    left, right = np.full(LEVELS, np.nan), np.full(LEVELS, np.nan)
    for k, xs in enumerate(crossings_h(segs, levels)):
        if len(xs):
            left[k], right[k] = xs[0], xs[-1]
    good = ~np.isnan(left)
    if good.sum() < 2:
        return None
    idx = np.arange(LEVELS)
    left, right = np.interp(idx, idx[good], left[good]), np.interp(idx, idx[good], right[good])
    if sheet_to is not None:  # a sheet crosses each row once: the solid it closes runs in to the fuselage
        left = np.minimum(left, sheet_to)
    r = lambda a: [round(float(x), 4) for x in a]  # noqa: E731
    return [round(float(t), 3), round(lo, 4), round(hi, 4), r(left), r(right)]


def measure_loft(tris: np.ndarray, axis: str, step: float, polar: bool = False, sheet_to: float | None = None) -> list:
    """The shell's stations along ``axis``, ``step`` apart, the first and last just inside its ends."""
    u, v, w = AXES[axis]
    local = tris[:, :, [u, v, w]]
    lo, hi = float(local[:, :, 2].min()), float(local[:, :, 2].max())
    inset = min(0.02, 0.25 * (hi - lo))
    ends = [t for d in END_STATIONS if d < 0.4 * (hi - lo) for t in (lo + d, hi - d)]
    ts = np.unique(np.round(np.concatenate([[lo + inset, hi - inset], np.arange(lo + step, hi - inset, step), ends]), 3))
    if polar:
        return [s for t in ts if (s := polar_station(local, float(t))) is not None]
    return [s for t in ts if (s := station(local, float(t), sheet_to)) is not None]


def is_round(lo: np.ndarray, hi: np.ndarray) -> int:
    """1 for a fitting whose two narrowest sides match (a rod, a barrel), else 0 (a box)."""
    size = np.sort(hi - lo)
    return int(size[1] > 0 and abs(size[1] - size[0]) / size[1] < 0.2 and size[2] > 2.0 * size[1])


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}
    used: set[int] = set()
    lofts = {}
    for name, centre, axis, step in LOFTS:
        near = [i for i, (lo, hi) in boxes.items() if np.all(np.abs(_centre(lo, hi) - np.asarray(centre)) < BOX_TOL_M)]
        if len(near) != 1:
            raise SystemExit(f"{name}: {len(near)} shells near {centre}")
        used.add(near[0])
        kind = "polar" if name in POLAR else "hb"
        lofts[name] = {"axis": axis, "kind": kind, "stations": measure_loft(ref[labels == near[0]], axis, step, kind == "polar",
                                                                                SHEETS.get(name))}
    pieces = []
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: tuple(kv[1][0])):
        if i in used or (labels == i).sum() < MIN_PIECE_TRIS or hi[0] < -0.02:  # the port side mirrors starboard
            continue
        pieces.append([*(round(float(a), 3) for a in lo), *(round(float(a), 3) for a in hi), is_round(lo, hi)])
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "levels": LEVELS, "lofts": lofts,
                               "pieces": pieces}, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(lofts)} lofts ({sum(len(v['stations']) for v in lofts.values())} stations), {len(pieces)} pieces -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Sky Serpent's parts off its reference STL into the generator's table (``parts/sky_serpent_data.json``; M10-T93).

The reference (``references/Drazi_Sky_serpant_fighter_19m.stl``, gitignored, on the maintainer's machine) is built of separate
shells: the fuselage in two pieces, its strakes, dorsal housing, ridge, keel and collars, the wings, fins, pylon, three pods and
their small fittings. Each big shell is re-measured as a loft through half-breadth sections (at each station its floor and top, and its
left and right edges at fixed heights between them); each small fitting as its box, or a bar where it is round. The ship's mass, frame
and collision come from these.

What a loft or a box cannot hold is also copied as it is, corner points and faces of the starboard half (``shells``), for the drawn mesh:
the fuselage's fore piece with its open mouth and the deck set into it, the dorsal housing with its run of windows, and the fittings of
``FITTING_M`` and longer (the nose's rods, grilles, rails, hatches, boxes, thruster collars), the dense ones thinned.

    .venv/bin/python3 -I tools/refview/sky_serpent_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.core.decimate import decimate  # noqa: E402
from tools.procgen.core.stl_clean import welded  # noqa: E402
from tools.procgen.parts.ea_nova_source import clipped  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.hull_measure import crossings_h, crossings_r, slice_segments  # noqa: E402

STL = ROOT / "references" / "Drazi_Sky_serpant_fighter_19m.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "sky_serpent_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): "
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
MIN_PIECE_M2, FLAT_M = 1e-4, 1e-3
# The shells copied by their faces: the name, then each one's box center and width.
COPIED = (
    ("body", ((0.0, 0.6, 7.03, 3.54), (0.0, 1.25, 6.96, 3.4))),
    ("dorsal", ((0.0, 1.74, 7.61, 2.58),)),
    ("strake", ((1.17, 0.75, 9.75, 1.84),)),
    ("mullion", ((0.0, 1.74, 3.89, 0.03),)),
)
COPIED_TOL_M = 0.02
# The dorsal housing's window panes: its big steep faces up there, ahead of the housing's shoulder (the glass sits in their frames' recesses).
PANE_AFT_Z, PANE_FOOT_Y, PANE_M2, PANE_UP = 6.0, 1.65, 0.03, 0.6
FITTING_M = 0.1  # a fitting at least this long is copied, a shorter one is drawn as its box or bar
THIN_TRIS = (40, 60, 80, 110, 140, 180, 230, 290, 360, 450)  # a copied fitting is thinned to the first of these that keeps its corners within ``THIN_TOL_M``
THIN_TOL_M = 0.009
THIN_TOL_SHARE = 0.03  # and within this share of a small one's length
THIN_TOL_THICK = 0.03  # or of a thin one's middle size, so a rod stays round
DISC_M = 0.3
MIDDLE_M = 0.003  # corners this near the middle line sit on it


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


def off_surface(points: np.ndarray, tris: np.ndarray) -> float:
    """How far the farthest of some points stands from a surface."""
    a, ab, ac = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    normal = np.cross(ab, ac)
    double = np.maximum((normal * normal).sum(axis=1), 1e-18)
    ap = points[:, None] - a[None]
    v = (np.cross(ap, ac[None]) * normal).sum(axis=2) / double
    w = (np.cross(ab[None], ap) * normal).sum(axis=2) / double
    inside = (v >= 0.0) & (w >= 0.0) & (v + w <= 1.0)
    far = np.where(inside, np.abs((ap * normal).sum(axis=2)) / np.sqrt(double), np.inf)
    for k in range(3):
        p, q = tris[:, k], tris[:, (k + 1) % 3]
        along = q - p
        t = np.clip(((points[:, None] - p) * along).sum(axis=2) / np.maximum((along * along).sum(axis=1), 1e-18), 0.0, 1.0)
        far = np.minimum(far, np.linalg.norm(points[:, None] - p - t[..., None] * along, axis=2))
    return float(far.min(axis=1).max())


def thinned(points: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A fitting with as few faces as keep its shape."""
    size = np.sort(np.ptp(points, axis=0))
    tol = min(THIN_TOL_M, THIN_TOL_SHARE * float(size[2]), THIN_TOL_THICK * float(size[1]))
    for count in THIN_TRIS:
        if count >= len(faces):
            break
        fewer = decimate(points, faces, count)
        if max(off_surface(points, fewer[0][fewer[1]]), off_surface(fewer[0], points[faces])) < tol:
            return fewer
    return points, faces


def mirror_slip(lo: np.ndarray, hi: np.ndarray, boxes: dict) -> float:
    """How far a starboard fitting moves along x to sit halfway to its port twin's mirror place: the model's pairs differ by a few millimeters."""
    if lo[0] < 0.0:
        return 0.0
    mirrored = [_centre(a, b) * [-1.0, 1.0, 1.0] - _centre(lo, hi) for a, b in boxes.values() if np.allclose(b - a, hi - lo, atol=MIDDLE_M)]
    near = [float(d[0]) for d in mirrored if np.abs(d).max() < MIDDLE_M]
    return 0.5 * near[0] if near else 0.0


def copied(tris: np.ndarray, thin: bool = False) -> dict:
    """A shell by its corner points and faces (millimeters rounded), its starboard half alone where it straddles the middle line."""
    points, faces = welded(tris)
    if thin:
        points, faces = thinned(points, faces)
    points = np.where(np.abs(points) * [1.0, 0.0, 0.0] + [0.0, 1.0, 1.0] < MIDDLE_M, 0.0, points)
    half = points[faces]
    middle = bool(points[:, 0].min() < -MIDDLE_M)
    if middle:
        half = clipped(half, 0, 0.0, above=True)
    points, faces = welded(np.round(half, 3), 1e-3)
    faces = faces[(faces != np.roll(faces, 1, axis=1)).all(axis=1)]
    return {"middle": middle, "points": [[round(float(x), 3) + 0.0 for x in p] for p in points], "faces": faces.tolist()}


def panes(tris: np.ndarray) -> np.ndarray:
    """Which of the dorsal housing's faces are its windows' glass."""
    normal, middle = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), tris.mean(axis=1)
    double = np.linalg.norm(normal, axis=1)
    return (0.5 * double > PANE_M2) & (normal[:, 1] < PANE_UP * double) & (middle[:, 1] > PANE_FOOT_Y) & (middle[:, 2] < PANE_AFT_Z)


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
    pieces, shells = [], {name: [] for name in ("body", "dorsal", "glass", "mullion", "strake", "fitting")}
    for name, places in COPIED:
        own = [[i for i, (lo, hi) in boxes.items() if np.all(np.abs(np.append(_centre(lo, hi), hi[0] - lo[0]) - np.asarray(c)) < COPIED_TOL_M)]
               for c in places]
        if any(len(o) != 1 for o in own):
            raise SystemExit(f"{name}: {[len(o) for o in own]} shells near {places}")
        shell = ref[np.isin(labels, np.concatenate(own))]
        if name == "dorsal":
            glass = panes(shell)
            shells["glass"].append(copied(shell[glass]))
            shell = shell[~glass]
        shells[name].append(copied(shell))
    drawn = [np.array(c[:3]) for _, places in COPIED for c in places]
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: tuple(kv[1][0])):
        if i in used or (labels == i).sum() < MIN_PIECE_TRIS or hi[0] < -0.02:  # the port side mirrors starboard
            continue
        pieces.append([*(round(float(a), 3) for a in lo), *(round(float(a), 3) for a in hi), is_round(lo, hi)])
        own = ref[labels == i]
        area = 0.5 * float(np.linalg.norm(np.cross(own[:, 1] - own[:, 0], own[:, 2] - own[:, 0]), axis=1).sum())
        thin, wide, long = np.sort(hi - lo)
        if long < DISC_M and wide > 0.95 * long and long > 2.0 * thin:
            continue  # a disc: drawn from its box
        # Not the shells copied above, an empty outline (the model draws one round each window pane) or a drive bore's flat floor (the pods').
        if hi[0] > 0.0 and float((hi - lo).max()) >= FITTING_M and float((hi - lo).min()) > FLAT_M and area > MIN_PIECE_M2 and not any(np.all(np.abs(_centre(lo, hi) - d) < COPIED_TOL_M) for d in drawn):
            shells["fitting"].append(copied(own + [mirror_slip(lo, hi, boxes), 0.0, 0.0], thin=True))
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "levels": LEVELS, "lofts": lofts,
                               "shells": shells, "pieces": pieces}, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(lofts)} lofts ({sum(len(v['stations']) for v in lofts.values())} stations), "
          f"{sum(len(v) for v in shells.values())} shells ({sum(len(s['faces']) for v in shells.values() for s in v)} faces), {len(pieces)} pieces -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

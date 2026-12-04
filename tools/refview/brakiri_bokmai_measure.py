"""Measure the Brakiri Bokmai transport's parts off its reference STL into the generator's table (``parts/brakiri_bokmai_data.json``;
M10-T97).

The reference (``references/Brakiri_Bokmai_transport_80m.STL``, gitignored, on the maintainer's machine) is built of 194 shells: the
frame, one closed skin of 8 640 faces (the bow blade, the spine, the keel's web into the two lower arms, the fork struts, the posts,
the joints, necks and nacelles with their cups, the four fins), and beside it the engine domes, the fins' raised insets, the bow's
flank insets, the spindle and its drum, and the three cargo pods with their straps, sleeves, plates, saddles and rails.

The frame is too smooth for slabs (a thousand planes along any axis), so each of its parts is read as a stack of rings: at a station
along the part, the frame is cut by a plane and the cut is read round from a point inside, at even angles in the part's own box,
farthest crossing first (so a nacelle's open cup reads as its outside, the cup is read on its own). A ring is clipped to its part's
box, so where two parts run together each keeps its own. The smaller shells and the pod's body are measured as the crew shuttle's are
(``ea_shuttle_measure.py``): stacks of slabs. Nothing of the mesh is copied, only the measured sections.

The reference is mirrored to the millimetre, so the starboard parts are measured and the port ones built as their mirror.

    .venv/bin/python3 -I tools/refview/brakiri_bokmai_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import ea_shuttle_measure as em  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.ea_atmo_shuttle_measure import _clean  # noqa: E402

STL = ROOT / "references" / "Brakiri_Bokmai_transport_80m.STL"
OUT = ROOT / "tools" / "procgen" / "parts" / "brakiri_bokmai_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("+x", "+z", "-y")
LENGTH_M = 80.0
MIN_PIECE_M = 0.3  # the smallest shell measured (the checklist's bar for a small craft)
POINTS = 32  # a ring's points
CUP_OPEN_Z = 78.3  # the last station where the cup's wall is whole: aft of it the cup opens outboard into two lips

# The frame's parts: how each is cut. ``axis``: rings across a ship axis at ``levels`` (from, to, step), clipped to the box ``clip``
# (x0, x1, y0, y1, z0, z1); ``path``: rings square to a centre line (resampled every ``step``), clipped to ``half`` (across, up)
# about it. Starboard parts only; the build mirrors them.
PARTS: dict[str, dict] = {
    "bow": {"axis": 1, "levels": (1.0, 11.75, 0.25), "clip": (-3.2, 3.2, -9.0, 14.0, -0.1, 16.0), "points": 48},
    "crown": {"axis": 2, "levels": (0.75, 16.0, 0.25), "clip": (-3.2, 3.2, 11.25, 14.0, 0.0, 80.0), "points": 48},
    "keel": {"axis": 2, "levels": (3.5, 12.75, 0.25), "clip": (-7.6, 7.6, -3.2, 1.3, 0.0, 80.0), "points": 48},
    "web": {"axis": 0, "levels": (1.0, 7.6, 0.25), "clip": (-1.0, 9.0, -3.2, 1.3, 8.4, 17.0)},
    "spine": {"axis": 2, "levels": (12.0, 47.0, 0.5), "clip": (-4.8, 4.8, 8.6, 14.0, 0.0, 80.0)},
    "arm": {"path": ((1.2, 0.3, 9.8), (2.6, 0.2, 10.79), (3.92, 0.05, 11.81), (5.47, -0.15, 12.83), (6.96, -0.40, 13.82), (8.28, -0.65, 14.79), (9.40, -0.95, 15.73), (10.31, -1.12, 16.66), (10.98, -1.29, 17.55),
                     (11.48, -1.38, 18.45), (11.90, -1.43, 19.38), (12.22, -1.45, 20.29), (12.45, -1.45, 21.22), (12.64, -1.45, 22.14),
                     (12.84, -1.43, 24.07), (12.90, -1.33, 26.01), (12.92, -1.04, 30.01), (12.95, -0.60, 35.00), (12.97, -0.15, 40.00),
                     (12.99, 0.34, 45.00), (13.01, 0.86, 50.00), (13.03, 1.31, 54.01), (13.06, 1.94, 58.01)),
            "step": 0.75, "half": (1.7, 1.5)},
    "strut": {"path": ((2.3, 11.07, 46.8), (3.36, 11.00, 49.0), (4.61, 10.92, 51.0), (5.93, 10.82, 53.0), (7.36, 10.70, 55.0),
                       (9.08, 10.55, 57.0), (11.20, 10.30, 59.0), (12.4, 10.10, 60.3)),
              "step": 0.6, "half": (1.6, 1.6)},
    "post": {"axis": 1, "levels": (2.5, 11.6, 0.25), "clip": (11.6, 14.3, -9.0, 14.0, 58.8, 62.2)},
    "engine": {"axis": 2, "levels": (58.4, CUP_OPEN_Z, 0.25), "clip": (10.3, 16.0, -1.8, 6.0, 0.0, 80.0), "points": 40},
    # Aft of where the cup opens, its upper and lower lips (each split at the nacelle's axis), read from where the opening is clean.
    "lip_top": {"axis": 2, "levels": (CUP_OPEN_Z + 0.15, 79.45, 0.1), "clip": (10.3, 16.5, 2.09, 6.5, 0.0, 80.0), "points": 24},
    "lip_bot": {"axis": 2, "levels": (CUP_OPEN_Z + 0.15, 78.75, 0.1), "clip": (10.3, 16.5, -2.5, 2.09, 0.0, 80.0), "points": 24},
    "fin_top": {"axis": 1, "levels": (4.0, 15.45, 0.25), "clip": (11.4, 14.6, -20.0, 20.0, 68.8, 80.0), "points": 24},
    "fin_bot": {"axis": 1, "levels": (-15.43, 0.25, 0.25), "clip": (11.4, 14.6, -20.0, 20.0, 68.8, 80.0), "points": 24},
}  # fmt: skip
# The pod's body, its own shell, read the same way in the pod's frame (origin at its mount): rings across its length.
POD_BODY = {"axis": 2, "levels": (-6.66, 6.66, 0.18), "clip": (-9.5, 9.5, -6.5, 6.5, -7.0, 7.0), "points": 40}
# The other shells the generator asks for by name: box centre (x, y, z), each its starboard (or centre) one.
NAMED = {
    "dome": (13.16, 2.09, 78.06),
    "fin_inset_in": (12.38, 10.5, 73.48),
    "fin_inset_out": (13.46, 10.5, 73.48),
    "flank_inset": (2.13, 8.45, 6.52),
    "spindle": (0.0, 1.7, 35.28),
    "drum": (0.0, 1.7, 16.28),
    "pod_body": (0.0, 1.7, 39.07),
    "pod_strap": (3.47, 1.7, 39.07),
    "pod_sleeve": (0.0, 1.7, 39.07),
    "pod_top": (0.0, 7.7, 39.07),
    "pod_saddle_fwd": (0.0, 7.92, 38.03),
    "pod_saddle_aft": (0.0, 7.92, 40.1),
    "pod_side": (9.03, 1.7, 39.07),
    "pod_lug_low": (9.216, 1.393, 38.639),
    "pod_lug_high": (9.216, 2.006, 38.639),
    "rail_out": (8.32, 6.14, 39.0),
    "rail_in": (7.48, 6.98, 39.0),
    "coupler_out": (8.32, 6.14, 31.7),
    "coupler_in": (7.48, 6.98, 31.7),
}
NAMED_TOL_M = 0.06
SLEEVE_MAX_M = 4.0  # the sleeve is 2.96 m across, the body 17.81
# The raised panels (the flank insets, the upper fins' panels) are open sheets standing 5 to 10 cm off the skin: each is measured
# as a plate, the sheet its face and this deep into the skin (across x, its outward side).
SHEETS = {"flank_inset": 1.0, "fin_inset_in": -1.0, "fin_inset_out": 1.0}
SHEET_DEPTH_M = 0.15
POD_MOUNT_Z = 39.07  # the middle pod's mount: the pod's parts are measured on it, in its own frame (origin at the mount)
SPINDLE_Y = 1.70


# --- rings -------------------------------------------------------------------------------------------------------------------
def plane_cut(tris: np.ndarray, frame: np.ndarray, origin: np.ndarray) -> np.ndarray:
    """The cut of a closed skin by the plane through ``origin`` square to ``frame``'s third row, as segments (n, 2, 2) in the plane's
    first two axes."""
    local = (tris - origin) @ frame.T
    w = local[:, :, 2]
    out = []
    for i, j, k in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
        # Faces with corner i alone on one side: the cut runs from edge i-j to edge i-k.
        alone = (np.sign(w[:, i]) != np.sign(w[:, j])) & (np.sign(w[:, j]) == np.sign(w[:, k])) & (w[:, j] != 0.0)
        if not alone.any():
            continue
        f = local[alone]
        wi, wj, wk = w[alone, i], w[alone, j], w[alone, k]
        a = f[:, i] + ((wi / (wi - wj))[:, None]) * (f[:, j] - f[:, i])
        b = f[:, i] + ((wi / (wi - wk))[:, None]) * (f[:, k] - f[:, i])
        out.append(np.stack([a[:, :2], b[:, :2]], axis=1))
    return np.concatenate(out) if out else np.zeros((0, 2, 2))


def ray_ring(segs: np.ndarray, centre: np.ndarray, half: np.ndarray, points: int, nearest: bool = False) -> np.ndarray:
    """A cut read round from ``centre`` at ``points`` even angles in the box ``half`` (across, up) about it: on each ray the farthest
    crossing inside the box (``nearest``: the first), or the box's edge where the ray is still inside the skin there."""
    angles = 2.0 * np.pi * np.arange(points) / points
    dirs = np.stack([np.cos(angles) * half[0], np.sin(angles) * half[1]], axis=1)
    limit = 1.0 / np.max(np.abs(dirs) / half, axis=1)  # where each ray leaves the box, in units of its direction
    a, b = segs[:, 0] - centre, segs[:, 1] - centre
    e = b - a
    out = np.zeros((points, 2))
    for n, d in enumerate(dirs):
        den = d[0] * e[:, 1] - d[1] * e[:, 0]
        ok = np.abs(den) > 1e-12
        t = np.where(ok, (a[:, 0] * e[:, 1] - a[:, 1] * e[:, 0]) / np.where(ok, den, 1.0), -1.0)
        s = np.where(ok, (a[:, 0] * d[1] - a[:, 1] * d[0]) / np.where(ok, den, 1.0), -1.0)
        hit = ok & (t > 1e-9) & (s >= 0.0) & (s <= 1.0)
        ts = np.sort(t[hit])
        inside_edge = (ts > limit[n]).sum() % 2 == 1
        within = ts[ts <= limit[n]]
        if inside_edge:
            r = limit[n]
        elif len(within):
            r = within[0] if nearest else within[-1]
        else:
            r = 0.0
        out[n] = r * d
    return out + centre


def inside(segs: np.ndarray, p: np.ndarray) -> bool:
    """Whether a point of the plane lies inside the cut (an odd count of crossings to its right)."""
    a, b = segs[:, 0], segs[:, 1]
    on = (a[:, 1] > p[1]) != (b[:, 1] > p[1])
    u = a[on, 0] + (p[1] - a[on, 1]) / (b[on, 1] - a[on, 1]) * (b[on, 0] - a[on, 0])
    return bool(((u > p[0]).sum()) % 2)


AXIS_FRAMES = {0: np.array([[0.0, 0.0, 1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]]),  # x cuts: z along, y up
               1: np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0]]),  # y cuts: x across, z along
               2: np.eye(3)}  # fmt: skip


def axis_rings(frame_tris: np.ndarray, spec: dict) -> list[dict]:
    """A part read across a ship axis: per level, its ring (n, 3) in the ship's frame, the cut clipped to the part's box and read
    round from the middle of what of it lies in the box."""
    axis = spec["axis"]
    frame = AXIS_FRAMES[axis]
    x0, x1, y0, y1, z0, z1 = spec["clip"]
    lo, hi = np.array([x0, y0, z0]), np.array([x1, y1, z1])
    plo, phi = (lo @ frame.T)[:2], (hi @ frame.T)[:2]
    plo, phi = np.minimum(plo, phi), np.maximum(plo, phi)
    start, stop, step = spec["levels"]
    levels = list(np.arange(start, stop - 1e-6, step)) + [stop]
    out = []
    for level in levels:
        origin = np.zeros(3)
        origin[axis] = level
        segs = plane_cut(frame_tris, frame, origin)
        if not len(segs):
            continue
        mid = segs.mean(axis=1)
        mine = segs[np.all((mid >= plo) & (mid <= phi), axis=1)]
        if len(mine) < 3:
            continue
        pts = mine.reshape(-1, 2)
        box_lo, box_hi = np.maximum(pts.min(axis=0), plo), np.minimum(pts.max(axis=0), phi)
        centre = 0.5 * (box_lo + box_hi)
        if not inside(segs, centre):
            centre = _inner_point(mine, centre)
        half = np.maximum(np.maximum(box_hi - centre, centre - box_lo), 0.05) * 1.02
        ring2 = ray_ring(segs, centre, half, spec.get("points", POINTS))
        ring2 = np.clip(ring2, plo, phi)
        ring = np.column_stack([ring2, np.full(len(ring2), level)]) @ frame + origin * 0.0
        ring[:, axis] = level
        out.append({"t": round(float(level), 4), "ring": np.round(ring, 4).tolist()})
    return out


def _inner_point(segs: np.ndarray, guess: np.ndarray) -> np.ndarray:
    """A point inside the cut near ``guess``: the middle of the widest inside run along the guess's row."""
    a, b = segs[:, 0], segs[:, 1]
    for dv in (0.0, 0.05, -0.05, 0.1, -0.1, 0.2, -0.2, 0.4, -0.4):
        v = guess[1] + dv
        on = (a[:, 1] > v) != (b[:, 1] > v)
        u = np.sort(a[on, 0] + (v - a[on, 1]) / (b[on, 1] - a[on, 1]) * (b[on, 0] - a[on, 0]))
        if len(u) >= 2:
            runs = u.reshape(-1, 2) if len(u) % 2 == 0 else u[:-1].reshape(-1, 2)
            k = int(np.argmax(runs[:, 1] - runs[:, 0]))
            return np.array([0.5 * (runs[k, 0] + runs[k, 1]), v])
    return guess


def basis_along(direction: np.ndarray) -> np.ndarray:
    """Rows: across (horizontal), up, along ``direction``."""
    d = direction / np.linalg.norm(direction)
    x = np.cross((0.0, 1.0, 0.0), d)
    x /= np.linalg.norm(x)
    return np.array([x, np.cross(d, x), d])


def resample(path: np.ndarray, step: float) -> tuple[np.ndarray, np.ndarray]:
    """A polyline's points every ``step`` and its tangents there."""
    seg = np.linalg.norm(np.diff(path, axis=0), axis=1)
    s = np.concatenate([[0.0], np.cumsum(seg)])
    at = np.linspace(0.0, s[-1], max(2, int(round(s[-1] / step)) + 1))
    pts = np.stack([np.interp(at, s, path[:, k]) for k in range(3)], axis=1)
    tangents = np.gradient(pts, axis=0)
    return pts, tangents


def path_rings(frame_tris: np.ndarray, spec: dict) -> list[dict]:
    """A part read square to its centre line: per station, its ring (n, 3) round the cut's own middle near the line."""
    pts, tangents = resample(np.asarray(spec["path"], dtype=float), spec["step"])
    half = np.asarray(spec["half"], dtype=float)
    out = []
    for p, t in zip(pts, tangents, strict=True):
        frame = basis_along(t)
        segs = plane_cut(frame_tris, frame, p)
        mid = segs.mean(axis=1)
        mine = segs[np.all(np.abs(mid) <= half, axis=1)]
        if len(mine) < 3:
            continue
        flat = mine.reshape(-1, 2)
        centre = 0.5 * (np.maximum(flat.min(axis=0), -half) + np.minimum(flat.max(axis=0), half))
        if not inside(segs, centre):
            centre = _inner_point(mine, centre)
        span = np.maximum(np.maximum(np.minimum(flat.max(axis=0), half) - centre, centre - np.maximum(flat.min(axis=0), -half)), 0.05)
        ring2 = np.clip(ray_ring(segs, centre, span * 1.02, spec.get("points", POINTS)), -half, half)
        ring = p + np.column_stack([ring2, np.zeros(len(ring2))]) @ frame
        out.append({"t": round(float(p @ t / np.linalg.norm(t)), 4), "ring": np.round(ring, 4).tolist()})
    return out


def cup(frame_tris: np.ndarray, spec: dict) -> list[dict]:
    """The right nacelle's open cup: per level from its floor to where its wall opens outboard, the opening read round from the
    nacelle's axis, nearest crossing first."""
    axis_x, axis_y = 13.16, 2.09
    out = []
    for z in np.arange(75.0, CUP_OPEN_Z + 0.05, 0.1):
        segs = plane_cut(frame_tris, np.eye(3), np.array([0.0, 0.0, z]))
        if not len(segs):
            continue
        mid = segs.mean(axis=1)
        segs = segs[(mid[:, 0] > spec["clip"][0]) & (mid[:, 0] < spec["clip"][1])]
        c = np.array([axis_x, axis_y])
        if inside(segs, c):
            continue  # solid at the axis: the floor, or forward of it
        ring2 = ray_ring(segs, c, np.array([3.0, 4.0]), spec.get("points", POINTS), nearest=True)
        out.append({"t": round(float(z), 4), "ring": np.round(np.column_stack([ring2, np.full(len(ring2), z)]), 4).tolist()})
    return out


# --- the other shells ----------------------------------------------------------------------------------------------------------
def named(centre: np.ndarray, size: np.ndarray) -> str:
    """A shell's name by its box's centre; the pod's sleeve shares its body's centre and is told by its width."""
    name = next((n for n, c in NAMED.items() if np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M)), "")
    return "pod_sleeve" if name == "pod_body" and size[0] < SLEEVE_MAX_M else name


def plate(sheet: np.ndarray, outward: float) -> np.ndarray:
    """An open sheet as a closed plate: the sheet facing ``outward`` (+1 or -1 along x), its copy ``SHEET_DEPTH_M`` inward, and
    sides along its open edges."""
    pts, index = np.unique(np.round(sheet.reshape(-1, 3), 5), axis=0, return_inverse=True)
    faces = index.reshape(-1, 3)
    normal = np.cross(pts[faces[:, 1]] - pts[faces[:, 0]], pts[faces[:, 2]] - pts[faces[:, 0]])
    faces = np.where((normal[:, 0] * outward < 0.0)[:, None], faces[:, ::-1], faces)
    inner = pts - np.array([outward * SHEET_DEPTH_M, 0.0, 0.0])
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    key = np.sort(edges, axis=1)
    _, first, count = np.unique(key, axis=0, return_index=True, return_counts=True)
    rim = edges[first[count == 1]]
    sides = [[pts[a], inner[a], inner[b]] for a, b in rim] + [[pts[a], inner[b], pts[b]] for a, b in rim]
    return np.concatenate([pts[faces], inner[faces[:, ::-1]], np.array(sides)])


def measure_shell(name: str, tris: np.ndarray) -> dict:
    """One small shell's slabs, in the pod's frame for a pod part (origin at the mount)."""
    if name in SHEETS:
        tris = plate(tris, SHEETS[name])
    if name.startswith("pod_") or name.startswith("rail") or name.startswith("coupler"):
        tris = tris - np.array([0.0, SPINDLE_Y, POD_MOUNT_Z])
    axis, slabs, score = em.measured(tris)
    lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    if score < em.LIKENESS:
        print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'}: {name}")
    return {"name": name, "axis": axis, "box": [round(float(a), 3) for a in (*lo, *hi)], "slabs": _clean(slabs)}


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    ids, counts = np.unique(labels, return_counts=True)
    frame_tris = ref[labels == ids[np.argmax(counts)]]
    parts = {}
    for name, spec in PARTS.items():
        parts[name] = path_rings(frame_tris, spec) if "path" in spec else axis_rings(frame_tris, spec)
        print(f"  {name}: {len(parts[name])} rings")
    parts["cup"] = cup(frame_tris, PARTS["engine"])
    print(f"  cup: {len(parts['cup'])} rings")
    shells = []
    for i in ids:
        tris = ref[labels == i]
        lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
        name = named(0.5 * (lo + hi), hi - lo)
        if name == "pod_body":
            parts["pod_body"] = axis_rings(tris - np.array([0.0, SPINDLE_Y, POD_MOUNT_Z]), POD_BODY)
            print(f"  pod_body: {len(parts['pod_body'])} rings")
        elif name:
            shells.append(measure_shell(name, tris))
    missing = set(NAMED) - {s["name"] for s in shells} - set(parts)
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    table = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "points": POINTS,
             "parts": parts, "shells": shells}  # fmt: skip
    OUT.write_text(json.dumps(table, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{sum(len(v) for v in parts.values())} rings in {len(parts)} parts, {len(shells)} shells -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Kestrel's (the EA atmospheric shuttle's) parts off its reference STL into the generator's table
(``parts/ea_atmo_shuttle_data.json``; M10-T97).

The reference (``references/EA_Atmospheric_Shuttle.stl``, gitignored, on the maintainer's machine) is built of 35 separate shells:
the lens-shaped lifting body, the canopy hump along its back (open underneath, where it sits on the body), an intake hump on each
shoulder, a wing each side, the fin and the tailplane, three engine nacelles, and on each engine a forked vane above and below it
with the struts that carry them. Each is measured as the crew shuttle's are (``ea_shuttle_measure.py``, whose readers this uses): a
stack of slabs across the axis that needs the fewest, each slab its section's corners where it starts and where it ends. The body
and the nacelles are lofts through a few rings, so their slabs give them back exactly. Nothing of the mesh is copied.

The reference is not mirrored to the centimetre: its vanes and their struts sit 0.12 to 0.19 m to starboard of their engines.
The build puts them on their engines' axes, mirrored (the maintainer, 2026-12-03): each vane, strut or pair of side struts is moved
across, x only, until it or its pair is centred on its engine (``centred``), and the build is scored against the reference so
moved. The three engines' sets are one design, so the centre engine's is measured and copied to the outer two. The body, the
canopy, the fin, the tailplane, the centre nacelle and the centre engine's vanes and middle struts are measured on their starboard
halves and mirrored, so the build's two halves match exactly.

    .venv/bin/python3 -I tools/refview/ea_atmo_shuttle_measure.py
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

STL = ROOT / "references" / "EA_Atmospheric_Shuttle.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_atmo_shuttle_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("-x", "+z", "+y")
LENGTH_M = 29.0
MIN_PIECE_M = 0.3  # the smallest shell measured (the checklist's bar for a small craft)
TWIN_M = 0.12
MIN_OUTLINE_M2 = 1e-4  # a section outline smaller than this is a sliver of a lip, not a part
LIP_M = 0.02  # an end slab this thin with a hollow in it is a nozzle's knife-edge rim, its outlines crossing: left out
CANOPY_RIM = 200  # the canopy is open along its whole foot: its rim is filled, however long
# Shells stacked along a set axis, not the one with the fewest slabs: across x, the canopy's back is drawn as long slivers a
# centimetre wide, with a small step between each, which the game shows as streaks and specks; along z it is rings round its hump.
AXES = {"canopy": 2}
# The shells the generator asks for by name: box centre (x, y, z). The vanes are named by their engine (port, centre, starboard).
NAMED = {
    "body": (0.0, -0.25, 10.87),
    "canopy": (0.01, 1.08, 11.17),
    "intake": (6.93, 0.71, 15.24),
    "fin": (0.0, 2.84, 19.63),
    "tailplane": (0.0, 4.36, 24.42),
    "wing": (18.18, 1.54, 22.80),
    "nacelle": (5.02, -0.53, 22.29),
    "nacelle_c": (0.0, -0.53, 22.31),
}
# The centre engine's vanes and struts, once centred: (y, z) of their box. A side strut ("brace") is named for its starboard one.
VANE_PARTS = {"vane_up": (2.62, 24.75), "vane_down": (-3.46, 23.02), "strut_up": (0.91, 21.86), "strut_down": (-2.13, 21.49),
              "brace_up": (1.58, 21.80), "brace_down": (-2.64, 21.16)}  # fmt: skip
VANE_ZONE_Z = 20.0  # the vanes and struts stand aft of this
VANE_ZONE_X = 0.7  # and this close to their engine's axis
NAMED_TOL_M = 0.15
HALVED = ("body", "canopy", "fin", "tailplane", "nacelle_c", "vane_up", "vane_down", "strut_up", "strut_down")  # astride the centre plane: measured on the starboard half


def _area(ring: list) -> float:
    """An outline's area at whichever end of its slab it is larger (a nose's slab starts at a point)."""
    ends = (np.asarray(ring, dtype=float)[:, k : k + 2] for k in (0, 2))
    return max(0.5 * abs(float((p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1)).sum())) for p in ends)


def _clean(slabs: list) -> list:
    """The slabs without the slivers a lip leaves in a section (a few square millimetres), and without a nozzle's rim."""
    out = []
    for t0, t1, outlines in slabs:
        kept = [o for o in outlines if _area(o) >= MIN_OUTLINE_M2]
        if kept:
            out.append([t0, t1, kept])
    while out and out[-1][1] - out[-1][0] < LIP_M and len(out[-1][2]) > 1:
        print(f"  left out: a rim {out[-1][1] - out[-1][0]:.3f} m thin at {out[-1][0]:.2f}")
        out.pop()
    return out


def _square(frame: np.ndarray) -> np.ndarray:
    """The nearest true rotation to a measured frame: its axes are faces' normals, square only to a fraction of a degree, and a
    frame that is not would skew a long shell (a wing) by centimetres when built back."""
    u, _, vt = np.linalg.svd(frame)
    return u @ vt


def _about_x(frame: np.ndarray) -> np.ndarray:
    """A shell's own frame turned only about the ship's x, its first axis the ship's x: a part tilted fore and aft that is still
    measured on its starboard half and mirrored. The reference's vanes are yawed a degree; centred, they are not."""
    k = int(np.argmax(np.abs(frame[:, 0])))
    rest = [frame[j] * np.array([0.0, 1.0, 1.0]) for j in range(3) if j != k]
    a = rest[0] / np.linalg.norm(rest[0])
    return np.array([[1.0, 0.0, 0.0], a, np.cross([1.0, 0.0, 0.0], a)])


def _named(centre: np.ndarray) -> str:
    return next((n for n, c in NAMED.items() if np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M)), "")


def vane_shifts(ref: np.ndarray, labels: np.ndarray) -> dict[int, tuple[float, float, bool]]:
    """Each vane and strut shell of the reference: its engine's axis (x), the shift across (x) that centres it on that axis, or
    centres its pair of side struts there, and whether it is one of such a pair."""
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}
    centres = {i: 0.5 * (lo + hi) for i, (lo, hi) in boxes.items()}
    engine_x = next(float(c[0]) for c in centres.values() if _named(c) == "nacelle")
    out = {}
    for i, c in centres.items():
        axis = min((-engine_x, 0.0, engine_x), key=lambda a: abs(c[0] - a))
        if c[2] < VANE_ZONE_Z or abs(c[0] - axis) > VANE_ZONE_X or _named(c):
            continue
        size = boxes[i][1] - boxes[i][0]
        pair = [j for j, d in centres.items() if j != i and abs(d[0] - axis) < VANE_ZONE_X and np.all(np.abs(d[1:] - c[1:]) < TWIN_M)
                and np.all(np.abs(boxes[j][1] - boxes[j][0] - size) < TWIN_M)]  # fmt: skip
        middle = 0.5 * (c[0] + centres[pair[0]][0]) if pair else c[0]
        out[i] = (axis, axis - float(middle), bool(pair))
    return out


def _straight(frame: np.ndarray) -> np.ndarray:
    """A part's own frame turned square to the ship's x, keeping its tilt about x."""
    k = int(np.argmax(np.abs(frame[:, 0])))
    j1, j2 = (j for j in range(3) if j != k)
    out = np.zeros((3, 3))
    out[k] = np.sign(frame[k, 0]) * np.array([1.0, 0.0, 0.0])
    out[j1] = frame[j1] * np.array([0.0, 1.0, 1.0])
    out[j1] /= np.linalg.norm(out[j1])
    out[j2] = np.cross(out[(j2 + 1) % 3], out[(j2 + 2) % 3])
    return out


def centred(ref: np.ndarray, labels: np.ndarray | None = None) -> np.ndarray:
    """The reference with its vanes and struts put on their engines' axes, as the build has them, and what it is scored against: a
    vane or middle strut turned square to the ship's x about its middle (the reference's are yawed a degree) and moved across onto
    its engine's axis, a side strut moved across with its pair until the pair is centred there."""
    labels = refview.shells(ref) if labels is None else labels
    out = ref.copy()
    for i, (axis, shift, paired) in vane_shifts(ref, labels).items():
        tris = ref[labels == i]
        if not paired:
            frame = _square(em.own_frame(tris))
            middle = 0.5 * (tris.reshape(-1, 3).min(0) + tris.reshape(-1, 3).max(0))
            tris = (tris - middle) @ frame.T @ _straight(frame) + middle
            lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
            shift = axis - 0.5 * float(lo[0] + hi[0])
        out[labels == i] = tris + np.array([shift, 0.0, 0.0])
    return out


def mirrored_entry(entry: dict) -> dict:
    """A measured shell's mirror image across the centre plane, exactly: its frame turned the same way, and in that frame its first
    axis negated (the stack reversed if it runs along it, else each outline's first coordinate, its corners in reverse order)."""
    flip = np.diag([-1.0, 1.0, 1.0])
    frame = flip @ np.array(entry.get("frame", np.eye(3))) @ flip
    if entry["axis"] == 0:
        slabs = [[-t1, -t0, [[[c, d, a, b] for a, b, c, d in o] for o in outlines]] for t0, t1, outlines in reversed(entry["slabs"])]
    else:
        slabs = [[t0, t1, [[[-a, b, -c, d] for a, b, c, d in o][::-1] for o in outlines]] for t0, t1, outlines in entry["slabs"]]
    lo, hi = np.array(entry["box"][:3]), np.array(entry["box"][3:])
    box = [-hi[0], lo[1], lo[2], -lo[0], hi[1], hi[2]]
    return {**entry, "box": [round(float(a), 3) for a in box], "frame": [[round(float(a), 7) for a in row] for row in frame], "slabs": slabs}


def moved_entry(entry: dict, dx: float) -> dict:
    """A measured shell moved ``dx`` across (x): in its own frame, along the ship's x as that frame sees it."""
    frame = np.array(entry.get("frame", np.eye(3)))
    d = dx * frame[:, 0]  # the move in the shell's own axes
    axis = entry["axis"]
    u, v = {0: (2, 1), 1: (0, 2), 2: (0, 1)}[axis]
    slabs = [[t0 + d[axis], t1 + d[axis], [[[a + d[u], b + d[v], c + d[u], e + d[v]] for a, b, c, e in o] for o in outlines]]
             for t0, t1, outlines in entry["slabs"]]  # fmt: skip
    box = list(entry["box"])
    box[0], box[3] = box[0] + dx, box[3] + dx
    return {**entry, "box": [round(float(a), 3) for a in box], "slabs": slabs}


def whole_of_half(entry: dict) -> dict:
    """A shell measured on its starboard half, made whole: each outline that meets the centre plane joined to its mirror image there,
    one that does not paired with its own mirror image."""
    lo, hi = np.array(entry["box"][:3]), np.array(entry["box"][3:])
    box = [round(float(a), 3) for a in (-hi[0], lo[1], lo[2], *hi)]
    if entry["axis"] == 0:  # stacked across x: the mirror image's stack, then its own
        return {**entry, "side": "r", "box": box, "slabs": mirrored_entry(entry)["slabs"] + entry["slabs"]}
    slabs = []
    for t0, t1, outlines in entry["slabs"]:
        out = []
        for o in outlines:
            o = np.asarray(o, dtype=float)
            seam = (np.abs(o[:, 0]) < 1e-6) & (np.abs(o[:, 2]) < 1e-6)
            mirror = (o * np.array([-1.0, 1.0, -1.0, 1.0]))[::-1]
            if seam.sum() < 2:
                out += [o.tolist(), mirror.tolist()]
                continue
            first = int(np.flatnonzero(seam & ~np.roll(seam, -1))[0])  # the seam's last corner before the outline leaves it
            o = np.roll(o, -first, axis=0)  # [leaves the seam, out round the side, back on the seam ...]
            seam = np.roll(seam, -first)
            back = int(np.flatnonzero(seam[1:])[0]) + 1  # where it meets the seam again
            assert seam[back:].all() and not seam[1:back].any(), "an outline meets the centre plane along one run"
            side = o[: back + 1]
            out.append(np.concatenate([side, (side * np.array([-1.0, 1.0, -1.0, 1.0]))[::-1][1:-1]]).tolist())
        slabs.append([t0, t1, out])
    return {**entry, "side": "r", "box": box, "slabs": slabs}


def _measure(name: str, whole: np.ndarray, side: str, frame: np.ndarray) -> dict:
    """One shell's table entry, from its triangles in the ship's frame."""
    halved = side == "c"
    local = whole @ frame.T
    em.MAX_RIM = CANOPY_RIM if name == "canopy" else 60
    if name in AXES:
        filled = em.closed(local)
        axis = AXES[name]
        slabs = em.measure_shell(em.starboard(filled) if halved else filled, axis)
        score = em.likeness(filled, axis, slabs, halved)
    else:
        axis, slabs, score = em.measured(local, halved)
    lo, hi = whole.reshape(-1, 3).min(0), whole.reshape(-1, 3).max(0)
    if score < em.LIKENESS:
        centre, size = 0.5 * (lo + hi), hi - lo
        print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'}: {name or 'shell'} at ({centre[0]:+.2f}, {centre[1]:+.2f}, "
              f"{centre[2]:.2f}), {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
    entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*lo, *hi)]}
    if not np.allclose(frame, np.eye(3)):
        entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
    return {**entry, "slabs": _clean(slabs)}


def vane_set(ref: np.ndarray, labels: np.ndarray, engine_x: float) -> list[dict]:
    """The vanes and struts, centred on their engines: the centre engine's measured (its vanes and middle struts on their starboard
    halves, each pair of side struts as its starboard one and that one's mirror image), then the same moved to the starboard engine
    (the generator mirrors it to port)."""
    moved = centred(ref, labels)
    centre, outer = [], []
    for i, (axis, _, _) in sorted(vane_shifts(ref, labels).items()):
        if axis != 0.0:
            continue
        whole = moved[labels == i]
        c = 0.5 * (whole.reshape(-1, 3).min(0) + whole.reshape(-1, 3).max(0))
        name = next((n for n, (y, z) in VANE_PARTS.items() if abs(c[1] - y) < NAMED_TOL_M and abs(c[2] - z) < NAMED_TOL_M), "")
        if not name or (name.startswith("brace") and c[0] < 0.0):
            assert name, f"an engine part at ({c[0]:+.2f}, {c[1]:+.2f}, {c[2]:.2f}) is not one of VANE_PARTS"
            continue  # a side strut's port twin: its starboard one's mirror image stands in for it
        if name in HALVED:
            entry = _measure(f"{name}_c", whole, "c", _about_x(_square(em.own_frame(whole))))
            centre.append(entry)
            outer.append(moved_entry({**whole_of_half(entry), "name": f"{name}_r"}, engine_x))
        else:
            entry = _measure(f"{name}_c", whole, "p", _square(em.own_frame(whole)))
            centre.append(entry)
            outer += [moved_entry({**entry, "name": f"{name}_r_out", "side": "r"}, engine_x),
                      moved_entry({**mirrored_entry(entry), "name": f"{name}_r_in", "side": "r"}, engine_x)]  # fmt: skip
    assert len(centre) == len(VANE_PARTS), "every part of the centre engine's set"
    return centre + outer


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}
    vanes = vane_shifts(ref, labels)

    def twin_of(i: int) -> int | None:
        lo, hi = boxes[i]
        for j, (lo2, hi2) in boxes.items():
            if j != i and abs(lo[0] + hi2[0]) < TWIN_M and abs(hi[0] + lo2[0]) < TWIN_M and np.all(np.abs(lo[1:] - lo2[1:]) < TWIN_M) \
                    and np.all(np.abs(hi[1:] - hi2[1:]) < TWIN_M):  # fmt: skip
                return j
        return None

    shells, skipped = [], 0
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        if float((hi - lo).max()) < MIN_PIECE_M:
            skipped += 1
            continue
        if i in vanes:
            continue  # measured below, centred on their engines
        name = _named(0.5 * (lo + hi))
        if name in HALVED:
            side = "c"
        elif twin_of(i) is None:
            side = "a"  # no twin: built where it sits
        elif 0.5 * (lo[0] + hi[0]) > 0.0:
            side = "r"
        else:
            continue  # the starboard twin stands in for it
        frame = np.eye(3) if side == "c" else _square(em.own_frame(ref[labels == i]))
        shells.append(_measure(name, ref[labels == i], side, frame))
    engine_x = float(next(0.5 * (s["box"][0] + s["box"][3]) for s in shells if s["name"] == "nacelle"))
    shells += vane_set(ref, labels, engine_x)
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    print(f"{len(shells)} shells ({slabs} slabs, {corners} corners), {skipped} under {MIN_PIECE_M} m left out -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

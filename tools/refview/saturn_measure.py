"""Measure the Saturn's shared lead ship and engine off the Saturn 4 transport's STL into the generator's table
(``parts/saturn_lead_data.json``; M10-T97, Q129).

The lead ship (antenna, command disc and its fins, neck, the frames, the drum frame) and the engine are the same on every
Saturn (Q16), so they are measured once, off ``references/EA_Saturn_4_transport.stl`` (gitignored, on the maintainer's
machine). The reference is built of separate low-poly shells; each is re-measured as a stack of slabs (``parts/slabs.py``, the
crew shuttle's method, ``ea_shuttle_measure.py``): for each slab the corners of its section where it starts and where it ends.
Nothing of the mesh is copied, only the measured sections.

The reference's lead ship and engine stand off its own centre line (by 0.245 m and 0.15 m to port; its cargo is centred), so
each is measured about its own mirror plane, found from its mirrored pairs. A shell with a mirror twin to port is measured once,
on the starboard side; a shell astride the plane on its starboard half only, so the build's halves mirror each other exactly.
Zero-thickness sheets (the crossed plates ahead of the top drum) are kept as plates of ``SHEET_M``. Each shell is named by the
part it belongs to (``part_of``), the names the generator groups, paints and seams by.

    .venv/bin/python3 -I tools/refview/saturn_measure.py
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

STL = ROOT / "references" / "EA_Saturn_4_transport.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "saturn_lead_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "CC BY (Creative Commons Attribution, as the reference's Thingiverse page, thing:4312194, states): "
    "measured from a third-party reference model; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")
LENGTH_M = 158.48
Y_OFFSET_M = -3.643  # the spine's axis at y = 0, as the generator's frame
ENGINE_FRONT_Z = 135.885  # the collar's front: the engine's table is measured from here
TWIN_M = 0.12
LOOSE_TWIN_M = 0.45  # a port shell this near a starboard one's mirror is the same fitting drawn a little differently
SHEET_M = 0.12  # a zero-thickness sheet is built this thick
REGIONS = {  # box filters (authored frame): z range of the shell's middle, the most |x| it may stand at
    "lead": ((0.0, 63.2), 13.0),
    "engine": ((135.0, 160.0), 6.0),
}


def part_of(region: str, c: np.ndarray, size: np.ndarray, tris: int) -> str | None:
    """The part a shell belongs to, from where it stands (recentred frame); None leaves it out (the cargo's dome brackets)."""
    x, y, z = c
    r = float(np.hypot(x, y))  # off the engine's axis
    if region == "engine":
        if size[2] > 20.0:
            return "engine_body"  # collar, rod, throat and bell, one lathe
        if r < 0.5 and size[0] < 6.0 and size[2] > 10.0:
            return "engine_core_tank"
        if r < 0.5:
            return "engine_manifold"
        if tris <= 12:
            return "engine_struts"
        return "engine_tank" if tris > 200 else "engine_pipe"
    if z > 61.5 and (max(size[0], size[1]) > 9.0 or float(np.hypot(x, y)) > 4.2):
        return None  # the first dome's bracket ring and blocks: the cargo section's
    if z < 11.6 and y < -1.5:
        return "antenna"
    if tris > 300:
        return "disc"
    if 22.0 < z < 31.0 and abs(x) > 6.0:
        return "corner_wedge"
    if 11.0 < z < 26.5 and abs(y) > 2.5:
        return "disc_fins_top" if y > 0.0 else "disc_fins_bottom"
    if z < 33.0:
        return "neck"
    if 40.5 < z < 51.5 and size[2] < 0.5 and size[0] > 8.0:
        return "cross_plate"
    if 41.0 < z < 43.0 and size[2] < 0.1 or 41.0 < z < 43.0 and size[0] < 0.1:
        return "cross_plate"
    if 40.0 < z < 52.0 and abs(x) > 2.0 and y > 1.0 and size[2] < 1.5:
        return "side_box_fwd" if z < 46.0 else "side_box_aft"
    if 41.5 < z < 51.0 and size[2] > 7.0:
        return {True: "drum_top", False: "drum_truss"}[y > 0.0] if abs(x) < 1.0 else "drum_low"
    if 41.0 < z < 51.0 and abs(x) < 1.0 and abs(y + 5.12) < 0.5:
        return "drum_truss_neck"
    if 43.0 < z < 49.0:
        return "drum_posts"
    return "frame_fwd" if z < 46.0 else "frame_aft"


def centre_plane(boxes: dict[int, tuple[np.ndarray, np.ndarray]]) -> float:
    """The x of a region's mirror plane: the median midpoint of its shells' mirrored pairs (same size, height and station)."""
    mids = []
    items = list(boxes.items())
    for i, (lo, hi) in items:
        c, s = 0.5 * (lo + hi), hi - lo
        if c[0] >= 0.0 or s[0] < 0.05:
            continue
        for j, (lo2, hi2) in items:
            c2, s2 = 0.5 * (lo2 + hi2), hi2 - lo2
            if j != i and c2[0] > 0.0 and np.all(np.abs(s - s2) < 0.02) and np.all(np.abs(c[1:] - c2[1:]) < 0.02):
                mids.append(0.5 * (c[0] + c2[0]))
    return float(np.median(mids))


def sheet(tris: np.ndarray) -> np.ndarray:
    """A zero-thickness sheet as a thin box round it, so it can be measured as a solid."""
    p = tris.reshape(-1, 3)
    lo, hi = p.min(axis=0), p.max(axis=0)
    flat = int(np.argmin(hi - lo))
    lo[flat] -= 0.5 * SHEET_M
    hi[flat] += 0.5 * SHEET_M
    corners = np.array([[lo[0] if i & 1 == 0 else hi[0], lo[1] if i & 2 == 0 else hi[1], lo[2] if i & 4 == 0 else hi[2]] for i in range(8)])
    quads = ((0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5))
    return np.array([[corners[q[0]], corners[q[k]], corners[q[k + 1]]] for q in quads for k in (1, 2)])


def measure_region(ref: np.ndarray, labels: np.ndarray, region: str) -> tuple[list[dict], float]:
    (z0, z1), max_x = REGIONS[region]
    boxes = {}
    for i in np.unique(labels):
        p = ref[labels == i].reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        c = 0.5 * (lo + hi)
        if z0 <= c[2] < z1 and abs(c[0]) < max_x:
            boxes[int(i)] = (lo, hi)
    plane = centre_plane(boxes)
    shift = np.array([-plane, 0.0, -ENGINE_FRONT_Z if region == "engine" else 0.0])
    boxes = {i: (lo + shift, hi + shift) for i, (lo, hi) in boxes.items()}

    def twin_of(i: int, tol: float) -> int | None:
        lo, hi = boxes[i]
        for j, (lo2, hi2) in boxes.items():
            if j != i and abs(lo[0] + hi2[0]) < tol and abs(hi[0] + lo2[0]) < tol and np.all(np.abs(lo[1:] - lo2[1:]) < tol) \
                    and np.all(np.abs(hi[1:] - hi2[1:]) < tol):  # fmt: skip
                return j
        return None

    shells = []
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        tris = ref[labels == i] + shift
        size, centre = hi - lo, 0.5 * (lo + hi)
        name = part_of(region, centre, size, len(tris))
        if name is None or float(size.max()) < em.MIN_PIECE_M:
            continue
        if abs(centre[0]) < em.CENTRE_M:
            side = "c"
        elif (twin := twin_of(i, TWIN_M) if twin_of(i, TWIN_M) is not None else twin_of(i, LOOSE_TWIN_M)) is not None:
            if centre[0] < 0.0:
                continue  # the starboard twin stands in for it
            # The reference's pairs are mirrored to a few centimetres: the starboard one moved half way to its twin's mirror
            # image, so the build's two sides miss the reference's by the same little.
            lo2, hi2 = boxes[twin]
            tris = tris + np.array([0.5 * (0.5 * (-hi2[0] - lo2[0]) - centre[0]), 0.0, 0.0])
            side = "r"
        else:
            print(f"  no twin, built on both sides from the one it has: {name} at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f})")
            if centre[0] < 0.0:
                tris = (tris * em.MIRROR)[:, ::-1]
                lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
                centre = 0.5 * (lo + hi)
            side = "r"
        if float(size.min()) < em.MIN_THICK_M:
            tris = sheet(tris)
        halved = side == "c"
        frame = np.eye(3) if halved else em.own_frame(tris)
        whole = tris @ frame.T
        axis, slabs, score = em.measured(whole, halved)
        if score < em.LIKENESS:
            print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.2f}'}: {name} at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f}), "
                  f"{size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
        world = (whole @ frame).reshape(-1, 3)
        entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*world.min(axis=0), *world.max(axis=0))]}
        if not np.allclose(frame, np.eye(3)):
            entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
        shells.append({**entry, "slabs": slabs})
    return shells, plane


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    ref = ref + np.array([0.0, Y_OFFSET_M, 0.0])
    labels = refview.shells(ref)
    out = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "y_offset_m": Y_OFFSET_M,
           "engine_front_z": ENGINE_FRONT_Z}
    for region in REGIONS:
        shells, plane = measure_region(ref, labels, region)
        out[region] = {"centre_x": round(plane, 4), "shells": shells}
        slabs = sum(len(s["slabs"]) for s in shells)
        print(f"{region}: mirror plane x {plane:+.3f}, {len(shells)} shells ({slabs} slabs): "
              f"{sorted({s['name'] for s in shells})}")
    OUT.write_text(json.dumps(out, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"-> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

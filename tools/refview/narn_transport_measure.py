"""Measure the Narn transport's parts off its reference STL into the generator's table (``parts/narn_transport_data.json``; M10-T97).

The reference (``references/Narn_Transport.stl``, gitignored, on the maintainer's machine) is built of 18 separate shells, all flat
sided: the crescent, the cockpit in its notch with the canopy panel on its top, the dorsal block and the bar running aft from it,
two plates beside the bar's end, the cargo box, and on each flank a fin, a tower and three bent vanes. Each is measured as the crew
shuttle's are (``ea_shuttle_measure.py``, whose readers this uses): a stack of slabs across the axis that needs the fewest, each slab
its section's corners where it starts and where it ends. Nothing of the mesh is copied.

The reference is not mirrored to the centimetre: the canopy panel and the bar sit 0.11 to 0.14 m to starboard, the box 0.08 m to
port, and the plates beside the bar's end 0.21 m apart from each other's mirror image. The build is mirror symmetric, so each centre
shell is moved onto the centre plane and each pair to the mean of its two (``symmetrised``), and the build is scored against the
reference so moved (the Brezebel's precedent). Centre shells are measured on their starboard halves and mirrored.

    .venv/bin/python3 -I tools/refview/narn_transport_measure.py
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

STL = ROOT / "references" / "Narn_Transport.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "narn_transport_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("+y", "+z", "+x")
LENGTH_M = 70.0
MIN_PIECE_M = 0.3  # the smallest shell measured (the checklist's bar for a small craft)
CENTRE_M = 0.3  # a shell astride the centre plane whose middle is this near it is a centre shell
TWIN_M = 0.3  # a port shell's box mirrors its starboard twin's this closely
# The shells the generator asks for by name: box centre (x, y, z), before the reference is symmetrised.
NAMED = {
    "crescent": (0.0, -0.14, 25.66),
    "cockpit": (0.03, -0.42, 9.29),
    "canopy": (0.14, 0.72, 9.74),
    "dorsal": (-0.03, 3.52, 23.39),
    "bar": (0.11, 3.37, 30.36),
    "plate": (1.93, 4.36, 33.08),
    "box": (-0.08, -2.01, 50.60),
    "fin": (17.04, -0.22, 36.25),
    "tower": (14.97, 4.92, 39.58),
    "vane_in": (14.09, 3.51, 36.57),
    "vane_mid": (15.04, 3.51, 36.57),
    "vane_out": (15.99, 3.51, 36.57),
}
NAMED_TOL_M = 0.25


def _boxes(ref: np.ndarray, labels: np.ndarray) -> dict[int, tuple[np.ndarray, np.ndarray]]:
    return {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}


def twin_of(boxes: dict, i: int) -> int | None:
    """The port or starboard twin of a shell: its box mirrored across the centre plane, within ``TWIN_M``."""
    lo, hi = boxes[i]
    for j, (lo2, hi2) in boxes.items():
        if j != i and abs(lo[0] + hi2[0]) < TWIN_M and abs(hi[0] + lo2[0]) < TWIN_M and np.all(np.abs(lo[1:] - lo2[1:]) < TWIN_M) \
                and np.all(np.abs(hi[1:] - hi2[1:]) < TWIN_M):  # fmt: skip
            return j
    return None


def symmetrised(ref: np.ndarray, labels: np.ndarray | None = None) -> np.ndarray:
    """The reference as the build has it, and what it is scored against: each centre shell moved across onto the centre plane, each
    mirrored pair moved across to the mean of its two."""
    labels = refview.shells(ref) if labels is None else labels
    boxes = _boxes(ref, labels)
    out = ref.copy()
    for i, (lo, hi) in boxes.items():
        middle = 0.5 * float(lo[0] + hi[0])
        if lo[0] < 0.0 < hi[0] and abs(middle) < CENTRE_M:
            shift = -middle
        else:
            j = twin_of(boxes, i)
            if j is None:
                continue
            shift = -0.5 * (middle + 0.5 * float(boxes[j][0][0] + boxes[j][1][0]))
        out[labels == i] = ref[labels == i] + np.array([shift, 0.0, 0.0])
    return out


def _named(centre: np.ndarray) -> str:
    return next((n for n, c in NAMED.items() if np.all(np.abs(np.abs(centre) - np.abs(np.asarray(c))) < NAMED_TOL_M)), "")


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    named = {int(i): _named(0.5 * (ref[labels == i].reshape(-1, 3).min(0) + ref[labels == i].reshape(-1, 3).max(0))) for i in np.unique(labels)}
    ref = symmetrised(ref, labels)
    boxes = _boxes(ref, labels)
    shells = []
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        if float((hi - lo).max()) < MIN_PIECE_M:
            continue
        name = named[i]
        assert name, f"an unnamed shell at {0.5 * (lo + hi)}"
        if abs(0.5 * float(lo[0] + hi[0])) < 1e-6:
            side = "c"
        elif 0.5 * (lo[0] + hi[0]) > 0.0:
            side = "r"
        else:
            continue  # the starboard twin stands in for it
        halved = side == "c"
        whole = ref[labels == i]
        axis, slabs, score = em.measured(whole, halved)
        if score < em.LIKENESS:
            print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'}: {name}")
        entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*lo, *hi)], "slabs": slabs}
        shells.append(entry)
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    print(f"{len(shells)} shells ({slabs} slabs, {corners} corners) -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Minbari Flyer's parts off its reference STL into the generator's table (``parts/minbari_flyer_data.json``; M10-T97).

The reference (``references/Minbari_Flyer_diplomat_transport_40m.stl``, gitignored, on the maintainer's machine) is built of 49
separate shells: the fuselage, its nose cap and twelve petals, an outer and an inner hull each side, the web between them, the bow
blades with two thruster pods each, the waist pods (an upper and a lower lobe joined by a thin neck), the inner fins, the crossbar, the tip spindles and their two bulb-tipped rods.
Each shell is re-measured as a loft through sections, as the Sky Serpent's are (``sky_serpent_measure.py``, whose section readers
this uses); each small fitting as its box. Nothing of the mesh is copied, only the measured numbers.

    .venv/bin/python3 -I tools/refview/minbari_flyer_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402
from tools.refview.sky_serpent_measure import LEVELS, is_round, measure_loft  # noqa: E402

STL = ROOT / "references" / "Minbari_Flyer_diplomat_transport_40m.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "minbari_flyer_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): "
    "measured from a third-party reference model, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")
LENGTH_M = 40.0

# The lofted shells: name, where the shell's box centre sits (x, y, z), the loft's axis, its station spacing (m) and whether it
# is read round its centre (a round shell) or as half breadths. One of each mirrored pair, one petal of the twelve.
LOFTS = (
    ("fuselage", (0.0, 0.0, 20.57), "z", 0.5, True),
    ("cap", (0.0, 0.0, 1.32), "z", 0.15, True),
    ("petal", (0.0, 1.96, 3.96), "z", 0.3, False),
    ("outer", (5.43, 0.0, 16.49), "z", 0.5, False),
    ("inner", (2.65, 0.0, 21.56), "z", 0.5, False),
    ("web", (4.25, 0.0, 16.45), "x", 0.2, False),  # across: its trailing edge is notched, so a cut across z meets it twice
    ("blade", (8.35, 0.0, 7.24), "z", 0.3, False),
    ("thruster", (8.33, 1.28, 2.1), "z", 0.25, True),
    ("waist", (2.19, 0.0, 26.34), "z", 0.25, False),
    ("fin", (3.2, 0.0, 27.44), "z", 0.4, False),
    ("spindle", (8.33, 0.0, 34.75), "z", 0.3, False),
    ("bulb_up", (8.31, 0.42, 25.55), "z", 0.1, True),
    ("bulb_down", (8.31, -0.27, 26.93), "z", 0.1, True),
    ("rod_up", (8.31, 0.42, 28.05), "z", 1.0, True),
    ("rod_down", (8.31, -0.27, 28.9), "z", 1.0, True),
    ("crossbar", (0.0, -0.03, 32.31), "xf", 0.6, False),  # a thin lens: read along its chord, or its flat faces fall between levels
)
UPPER_ONLY = {"waist"}  # a shell of two lobes mirrored in the middle plane: the upper one is measured, the neck between them left out
BOX_TOL_M = 0.2
TWIN_TOL_M = 0.05
MIN_PIECE_TRIS = 10


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}
    lofts, lofted = {}, []
    for name, centre, axis, step, polar in LOFTS:
        near = [i for i, (lo, hi) in boxes.items() if np.all(np.abs(0.5 * (lo + hi) - np.asarray(centre)) < BOX_TOL_M)]
        if len(near) != 1:
            raise SystemExit(f"{name}: {len(near)} shells near {centre}")
        lo, hi = boxes[near[0]]
        lofted.append((float(lo[2]), float(hi[2]), int((labels == near[0]).sum())))
        shell = ref[labels == near[0]]
        if name in UPPER_ONLY:
            shell = shell[shell[:, :, 1].min(axis=1) > 0.0]
        along = "xyz".index(axis[0])
        # The stations start a hair inside the shell; "span" keeps where it truly ends.
        lofts[name] = {"axis": axis, "kind": "polar" if polar else "hb", "span": [round(float(lo[along]), 3), round(float(hi[along]), 3)],
                       "stations": measure_loft(shell, axis, step, polar)}
    pieces = []
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: tuple(kv[1][0])):
        count = int((labels == i).sum())
        # A lofted shell's mirror twin, or its turn round the nose (a petal), runs the same length with as many faces.
        twin = any(abs(lo[2] - z0) < TWIN_TOL_M and abs(hi[2] - z1) < TWIN_TOL_M and abs(count - n) <= 0.01 * n for z0, z1, n in lofted)
        if twin or count < MIN_PIECE_TRIS or 0.5 * (lo[0] + hi[0]) < 0.0:  # the port side mirrors starboard
            continue
        pieces.append([*(round(float(a), 3) for a in lo), *(round(float(a), 3) for a in hi), is_round(lo, hi)])
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "levels": LEVELS, "lofts": lofts,
                               "pieces": pieces}, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(lofts)} lofts ({sum(len(v['stations']) for v in lofts.values())} stations), {len(pieces)} pieces -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Brakiri Falkosi's source model into the generator's table (``parts/brakiri_falkosi_data/shells.json``).

The model (``assets/source/brakiri_falkosi/Brakiri_Falkosi_fighter.stl``, under Git LFS) is 16 shells: the hull in one piece; the floor
round the stern dome and the back of the opening over the booms, a flat plate each; the dome; two guns of five shells (a barrel in two
lengths with a ring between, and a plate above and below); and a thin inlay on each side of the lower wing. It is drawn as it is
(``parts/brakiri_falkosi_source.py``); the table names each shell and holds the places the layout needs:

* **shells:** each shell's name, side (1 starboard, -1 port, 0 middle), face count and box;
* **pane:** the canopy's one pane: the starboard half of its rim, from the middle of its fore edge round to the middle of its aft one.

    .venv/bin/python3 tools/refview/brakiri_falkosi_measure.py
"""

from __future__ import annotations

import functools
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402

STL = ROOT / "assets" / "source" / "brakiri_falkosi" / "Brakiri_Falkosi_fighter.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "brakiri_falkosi_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4289955), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 15.0
FACES = {5474: "hull", 2: "stern_floor", 4: "opening_back", 192: "dome", 108: "barrel", 36: "ring", 28: "breech", 20: "plate", 16: "inlay"}


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def pane_rim() -> list[list[float]]:
    """The starboard half of the pane's rim, in order round it."""
    from tools.procgen.parts import brakiri_falkosi_source as source  # noqa: PLC0415

    tris = source.region("pane")
    points, faces = source.stl_clean.welded(tris)
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    keys, count = np.unique(edges, axis=0, return_counts=True)
    edge = keys[count == 1]
    edge = edge[(points[edge, 0] > 0.01).any(axis=1)]  # not the cut on the center plane
    rim = points[np.unique(edge)]
    middle = np.array([0.0, 1.55])  # seen from above: round the pane's middle, from ahead to aft
    turn = np.arctan2(rim[:, 0] - middle[0], middle[1] - rim[:, 2])
    return [[round(float(c), 3) for c in p] for p in rim[np.argsort(turn)]]


def main() -> int:
    tris, labels = ship()
    shells = []
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        x = 0.5 * (lo[0] + hi[0])
        shells.append({"id": int(i), "name": FACES[len(own)], "side": 0 if abs(x) < 0.05 else int(np.sign(x)), "faces": len(own),
                       "box": [round(float(v), 3) for v in (*lo, *hi)]})
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "pane": pane_rim()}
    lines = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in head.items())
    body = ",\n ".join(json.dumps(s, separators=(",", ":")) for s in shells)
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + lines + ',\n "shells": [\n ' + body + "\n]}\n", encoding="utf-8", newline="\n")
    print(OUT.read_text(encoding="utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main())

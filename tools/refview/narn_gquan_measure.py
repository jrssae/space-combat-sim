"""Sort the Narn G'Quan's source model into the generator's table (``parts/narn_gquan_data/shells.json``).

The model is 542 separate shells and is drawn as it is (``parts/narn_gquan_source.py``). The table says what each shell is:

* **name:** its part, told by its number of faces and where it lies (:func:`name_of`); ``double`` and ``stray`` ones are not drawn;
* **section:** the damage section it belongs to (:func:`section_of`). The hull itself is one shell that ``parts/narn_gquan_hull.py`` cuts
  into the core, the two prongs of the bow and the two quarters of the stern;
* **box:** its corners, m.

The frame is the ship's: x to starboard, y up, z aft from the tips of the bow, the forked end.

    .venv/bin/python3 tools/refview/narn_gquan_measure.py
"""

from __future__ import annotations

import collections
import functools
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.core import stl_clean  # noqa: E402
from tools.refview import refview  # noqa: E402

STL = ROOT / "assets" / "source" / "narn_gquan" / "Narn_Gquan_battlecruiser.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "narn_gquan_data" / "shells.json"
MAPPING, LENGTH_M = ("-x", "+z", "+y"), 1200.0
WELD_M = 1e-3
LICENCE = (
    "CC BY-NC-SA (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "badhaircut55 (https://www.thingiverse.com/thing:4364092), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
BY_ID = {13: "hull", 157: "dome", 214: "block", 95: "deck", 156: "house", 182: "engine", 66: "engine", 320: "engine"}
# The halls' doubled linings and back walls, a hand behind the real ones, and two loose triangles.
LEFT_OUT = {218: "double", 219: "double", 220: "double", 221: "double", 25: "stray", 524: "stray"}
# Parts told by their number of faces alone.
BY_FACES = {638: "wing_pod", 288: "strut", 28: "wing", 524: "pod", 302: "tube", 336: "clamp", 200: "band", 16: "panel", 40: "tail"}
ENGINES = {"engine_top": (0.0, 25.8), "engine_r": (33.3, -31.4), "engine_l": (-33.3, -31.4)}  # each nozzle's axis (x, y)


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame, and each triangle's shell."""
    raw, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    vertices, faces = stl_clean.welded(tris, WELD_M)
    return tris, np.unique(stl_clean.shell_labels(faces, len(vertices)), return_inverse=True)[1]


def name_of(i: int, faces: int, lo: np.ndarray, hi: np.ndarray) -> str:
    """What a shell is."""
    if i in LEFT_OUT:
        return LEFT_OUT[i]
    if i in BY_ID:
        return BY_ID[i]
    x, y, z = np.abs(0.5 * (lo + hi)).tolist()
    long = float(hi[2] - lo[2])
    if faces == 44 and long > 140.0:
        return "hall"
    if faces in (22, 44) and x > 335.0:
        return "barrel"
    if faces in BY_FACES and not (faces == 16 and long < 70.0) and not (faces == 40 and x < 70.0):
        return BY_FACES[faces]
    if faces == 12 and x < 28.0 and y > 60.0:
        return "lamp_slat"
    if faces == 34 and z > 900.0:
        return "fin"
    if faces == 8 and z > 860.0:
        return "band"
    if z > 860.0:
        return "stern_pipe"
    if 380.0 < z < 450.0 and x > 45.0 and y > 25.0:
        return "cell" if faces == 10 and long < 10.0 else "rack" if faces == 10 else "rack_frame"
    if faces == 48 and 700.0 < z < 830.0 and x > 40.0:
        return "post"
    if faces == 10 and 620.0 < z < 640.0:
        return "sill"  # the lit cells under the stern
    return "box" if faces <= 32 else "pipe"


def section_of(name: str, lo: np.ndarray, hi: np.ndarray) -> str:
    """The damage section a shell belongs to; one with a port and a starboard side ends in ``_r`` or ``_l``."""
    x, y, z = (0.5 * (lo + hi)).tolist()
    side = "r" if x > 0.0 else "l"
    if name in ("hull", "panel"):
        return "core"
    if name in ("pod", "lamp_slat"):
        return "bridge"
    if name in ("strut", "wing_pod", "barrel"):
        return f"arm_{side}"
    if name in ("wing", "tail"):
        return f"quarter_{side}"
    if name == "tube":
        return f"prow_{side}"
    if z > 840.0 or name == "engine":
        return min(ENGINES, key=lambda k: (x - ENGINES[k][0]) ** 2 + (y - ENGINES[k][1]) ** 2)
    if name in ("hall", "clamp", "block") or z < 320.0:
        return "bow"
    return "magazine" if z < 560.0 else "reactor"


def rows() -> list[dict]:
    tris, labels = ship()
    count = np.bincount(labels)
    lo, hi = np.full((len(count), 3), np.inf), np.full((len(count), 3), -np.inf)
    np.minimum.at(lo, labels, tris.min(axis=1))
    np.maximum.at(hi, labels, tris.max(axis=1))
    out = []
    for i, faces in enumerate(count.tolist()):
        name = name_of(i, faces, lo[i], hi[i])
        out.append({"id": i, "name": name, "section": section_of(name, lo[i], hi[i]), "faces": faces, "box": [round(float(v), 2) for v in (*lo[i], *hi[i])]})
    return out


def main() -> int:
    table = rows()
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M}
    body = ",\n  ".join(json.dumps(r, separators=(",", ":")) for r in table)
    top = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + top + ',\n "shells": [\n  ' + body + "\n ]}\n", encoding="utf-8", newline="\n")
    shells, faces = collections.Counter(), collections.Counter()
    for r in table:
        shells[r["name"], r["section"]] += 1
        faces[r["name"], r["section"]] += r["faces"]
    for key in sorted(shells):
        print(f"{key[0]:11s} {key[1]:11s} {shells[key]:4d} shells {faces[key]:6d} faces")
    return 0


if __name__ == "__main__":
    sys.exit(main())

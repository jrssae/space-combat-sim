"""Sort the Explorer's source model into the generator's table (``parts/ea_explorer_data/shells.json``).

The model is 638 separate shells and is drawn as it is (``parts/ea_explorer_source.py``). The table says what each shell is:

* **name:** its part, told by its number of faces and its size (:func:`name_of`). The model's own middle (its closed ``drum`` and its
  ``mid`` module with the broad vanes) is not drawn: the show has a toothed wheel and two pairs of thin vanes there
  (``parts/ea_explorer_middle.py``). Nor are the bare ``plate`` sheets over the panels' name bands and two ``stray`` triangles;
* **section:** the damage section it belongs to (:func:`section_of`);
* **box:** its corners, m.

The frame is the ship's: x to starboard, y up, z aft from the tip of the longest bow antenna.

    .venv/bin/python3 tools/refview/ea_explorer_measure.py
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

STL = ROOT / "assets" / "source" / "ea_explorer" / "EA_Explorer_class.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_explorer_data" / "shells.json"
MAPPING, LENGTH_M = ("-x", "+z", "+y"), 6103.0
WELD_M = 1e-3
LICENCE = (
    "CC BY-NC-SA (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "badhaircut55 (https://www.thingiverse.com/thing:4343445), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
DRUM_Z, MID_Z = (2400.0, 3330.0), (3240.0, 4130.0)
BY_FACES = {1324: "dome", 52: "probe", 416: "tank", 160: "tube", 220: "hull", 76: "panel", 212: "block", 218: "block", 24: "pipe", 48: "brace", 128: "brace", 64: "brace",
            156: "fin", 358: "pod", 10: "slat", 198: "nozzle", 2: "plate", 3: "stray", 20: "main_tube", 180: "belly_tank"}  # fmt: skip


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame, and each triangle's shell."""
    raw, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    vertices, faces = stl_clean.welded(tris, WELD_M)
    return tris, np.unique(stl_clean.shell_labels(faces, len(vertices)), return_inverse=True)[1]


def name_of(faces: int, lo: np.ndarray, hi: np.ndarray) -> str:
    """What a shell is."""
    (wide, high, long), z = (hi - lo).tolist(), float(0.5 * (lo[2] + hi[2]))
    if long > 4000.0:
        return "main_tube" if faces == 20 else "longeron"
    if DRUM_Z[0] < z < DRUM_Z[1] and faces in (900, 58, 180, 144, 8, 72):
        return "drum"
    if MID_Z[0] < z < MID_Z[1] and faces in (338, 66, 174, 138, 60, 24):
        return "mid"
    if faces == 12:
        return "antenna" if max(high, long) > 100.0 else "antenna_foot"
    if faces == 60:
        return "bay_tube" if long > 500.0 else "bay_rib" if wide < 200.0 else "hall_rib" if long < 100.0 else "stern"
    if faces == 28:
        return "bay_band" if abs(wide - 168.0) < 2.0 else "tube_band" if wide > 200.0 else "spar" if long > 200.0 else "node"
    if faces == 16:
        return "strut" if long < 40.0 and high < 40.0 else "post" if long < 40.0 else "brace"
    return BY_FACES[faces]


def section_of(name: str, lo: np.ndarray, hi: np.ndarray) -> str:
    """The damage section a shell belongs to; one with a port and a starboard side ends in ``_r`` or ``_l``."""
    x, y, z = (0.5 * (lo + hi)).tolist()
    side = "r" if x > 0.0 else "l"
    if name == "dome":
        return "bridge"
    if name in ("bay_tube", "bay_rib", "bay_band"):
        return "hangar"
    if name in ("panel", "strut", "tank"):
        return f"{'fuel' if name == 'tank' else 'panels'}_{side}"
    if name in ("pod", "slat", "nozzle"):
        return "reactor" if name == "nozzle" and abs(x) < 119.0 and abs(y) < 20.0 else f"engine_{side}"
    if name in ("fin", "stern", "spar"):
        return "reactor"
    if name in ("main_tube", "longeron", "post", "brace", "node"):
        return "truss"
    return "bow"


def rows() -> list[dict]:
    tris, labels = ship()
    count = np.bincount(labels)
    lo, hi = np.full((len(count), 3), np.inf), np.full((len(count), 3), -np.inf)
    np.minimum.at(lo, labels, tris.min(axis=1))
    np.maximum.at(hi, labels, tris.max(axis=1))
    out = []
    for i, faces in enumerate(count.tolist()):
        name = name_of(faces, lo[i], hi[i])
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
        print(f"{key[0]:12s} {key[1]:11s} {shells[key]:4d} shells {faces[key]:6d} faces")
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Sort the Centauri Primus's source model into the generator's table (``parts/centauri_primus_data/shells.json``).

The model is 985 separate shells and is drawn as it is (``parts/centauri_primus_source.py``). The table says what each shell is:

* **name:** its part. The ship is mirrored top to bottom and side to side, so one shell of each part names its twins (:data:`KINDS`:
  a twin lies in the same place once the ship is folded onto one quarter); the rest are small ``fitting`` parts. The mass driver's
  shells are ``driver`` and the turrets' ``turret_<number>``: neither is part of the bare hull;
* **section:** the damage section it belongs to, from what it is (:data:`SECTION_OF`);
* **box:** its corners, m.

The frame is the ship's: x to starboard, y up from the middle plane, z aft from the prongs' tips.

    .venv/bin/python3 tools/refview/centauri_primus_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import centauri_primus_guns as guns  # noqa: E402

OUT = ROOT / "tools" / "procgen" / "parts" / "centauri_primus_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4300519), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
ALIKE_M = 1.3  # two twins' folded boxes differ by less than this

# The parts by name: one shell of each kind in it.
KINDS: dict[str, tuple[int, ...]] = {
    "body": (14,), "arm": (68,), "bay": (200,), "prong": (727,), "prong_rod": (835, 836), "groove": (808, 809, 810, 811, 812),
    "strip": (911,), "pipe": (871,), "dome": (866,), "dome_knob": (869,), "rack": (118, 119, 120, 121, 122), "slat": (150, 151, 152, 153, 154),
    "nose_tube": (241, 219, 263, 243, 211, 258), "bay_lamp": (289,), "bay_clamp": (282, 287, 291),
    "hatch": (323,), "wing_inner": (8, 944, 945, 9), "wing_outer": (980,), "edge_tube": (979,), "wing_rod": (977, 978), "tip_fin": (984,), "tip_rod": (981, 982),
    "small_pad": (723, 731), "big_pad": (867,), "crown": (270,), "crown_lamp": (657,), "spine_house": (366,), "roof_house": (284,), "battery": (702,), "tower": (726,),
    "crate": (319, 320, 321), "cradle": (61, 141, 31, 62),
    "launch_tube": (73, 87, 98, 109, 22, 132, 133, 23, 134, 24, 25, 135, 74, 88, 99, 110, 221, 236, 253, 261, 173, 174, 175, 176, 272, 273, 274, 275, 222, 237, 254, 262),
    "stern": (113,), "stern_dome": (286,), "rib": (724, 703, 695), "fin": (906,), "fin_rod": (910,), "spike": (296,), "engine_inner": (832,), "engine_outer": (914,),
}  # fmt: skip
SECTION_OF = {
    "arm": "bridge", "small_pad": "bridge", "crown": "bridge", "crown_lamp": "bridge", "nose_tube": "bridge", "bay": "bay", "bay_lamp": "bay", "bay_clamp": "bay", "hatch": "bay",
    "stern": "reactor", "stern_dome": "reactor", "rib": "reactor", "spike": "reactor", "roof_house": "reactor", "fin": "reactor", "fin_rod": "reactor",
}  # fmt: skip
SIDED = {
    "prong": "prong", "prong_rod": "prong", "groove": "prong", "slat": "prong", "wing_inner": "wing", "wing_outer": "wing", "edge_tube": "wing", "wing_rod": "wing",
    "tip_fin": "wing", "tip_rod": "wing", "engine_inner": "engine", "engine_outer": "engine",
}  # fmt: skip


def folded(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """A shell's box with the ship folded onto its upper starboard quarter; one across a middle plane keeps its full width."""
    out = []
    for k in (0, 1):
        a, b = float(lo[k]), float(hi[k])
        out += [a, b] if a >= -0.6 else [-b, -a] if b <= 0.6 else [-max(-a, b), max(-a, b)]
    return np.array([*out, float(lo[2]), float(hi[2])])


def names() -> dict[int, str]:
    """Every shell's part."""
    lo, hi = guns.boxes()
    box = np.array([folded(a, b) for a, b in zip(lo, hi, strict=True)])
    out = {i: "driver" for i in guns.driver_shells()}
    for t in guns.turrets():
        if t.number not in guns.MIRRORED:
            out |= {i: f"turret_{t.number}" for i in t.roles}
    for i in range(len(box)):
        if i in out:
            continue
        out[i] = next((name for name, reps in KINDS.items() for r in reps if np.abs(box[r] - box[i]).max() < ALIKE_M), "fitting")
        inside = lo[i][2] > 563.0 and hi[i][2] < 627.0 and max(abs(lo[i][0]), abs(hi[i][0])) < 32.0
        if out[i] == "fitting" and inside:
            out[i] = "hatch_fitting"
    return out


def section_of(name: str, lo: np.ndarray, hi: np.ndarray) -> str:
    """The damage section a shell belongs to; one with a port and a starboard side ends in ``_r`` or ``_l``."""
    x, _, z = (0.5 * (lo + hi)).tolist()
    side = "r" if x > 0.0 else "l"
    if name in SIDED:
        return f"{SIDED[name]}_{side}"
    if name in SECTION_OF:
        return SECTION_OF[name]
    if name == "hatch_fitting":
        return "bay"
    if abs(x) > 205.0 and abs(z - 920.0) > 42.0:
        return f"wing_{side}"
    return "reactor" if z > 1055.0 else "core"


def main() -> int:
    tris, labels = guns.ship()
    lo, hi = guns.boxes()
    faces = np.bincount(labels, minlength=len(lo))
    rows = [{"id": i, "name": name, "section": section_of(name, lo[i], hi[i]), "faces": int(faces[i]), "box": [round(float(v), 2) for v in (*lo[i], *hi[i])]} for i, name in sorted(names().items())]
    head = {"_licence": LICENCE, "source": guns.STL.name, "mapping": guns.MAPPING, "length_m": guns.LENGTH_M}
    body = ",\n  ".join(json.dumps(r, separators=(",", ":")) for r in rows)
    top = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + top + ',\n "shells": [\n  ' + body + "\n ]}\n", encoding="utf-8", newline="\n")
    count: dict[tuple[str, str], int] = {}
    for r in rows:
        count[(r["name"], r["section"])] = count.get((r["name"], r["section"]), 0) + 1
    print("  ".join(f"{name}/{section} {n}" for (name, section), n in sorted(count.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())

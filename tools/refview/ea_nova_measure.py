"""Sort the EA Nova's source model into the generator's table (``parts/ea_nova_data/shells.json``).

The model (``assets/source/ea_nova/EA_Nova_class_destroyer.stl``, under Git LFS) is 1 154 separate shells and is drawn as it is
(``parts/ea_nova_source.py``); it shows no gun. The table says what each shell is:

* **name:** its part, by the shells' kinds (:data:`KINDS`: shells alike in face count and size are one kind, named by one of them);
  a shell of no named kind is a small ``fitting``;
* **section:** the damage section it belongs to, from where it lies (:func:`section_of`);
* **box:** its corners, m.

The frame is the ship's: x to starboard, y up from the spine's axis, z aft from the nose boom's tip.

    .venv/bin/python3 tools/refview/ea_nova_measure.py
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

STL = ROOT / "assets" / "source" / "ea_nova" / "EA_Nova_class_destroyer.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_nova_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4439655), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 1455.0
AXIS_Y_M = 42.0  # the spine's axis over the model's box's middle
ALIKE_M = 1.3  # two shells of one kind differ by less than this in size

# The kinds by name: one shell of each.
KINDS: dict[str, tuple[int, ...]] = {
    "core": (1082,), "housing": (2,), "armour": (2334,), "hall": (6616,), "hall_rib": (7045,), "hall_box": (6990,), "hall_lamp": (7137,),
    "engine": (630,), "corner_pod": (128,), "capsule": (4,), "retro": (7472,), "tank": (2791, 9116), "boom": (7273,), "chin_tube": (10431,),
    "canister": (4093,), "canister_seat": (3503, 5265), "bracket": (20,), "dome": (9015,), "ball": (2488,), "prong": (70,),
    "mast": (8959, 9199, 9200), "aerial": (12524, 9957), "keel_aerial": (9272,), "probe": (7660,),
    "pipe": (7290, 9400, 366, 8578, 902, 5895, 8520, 8759, 9819, 9823, 8753, 8757, 9120, 9124, 8769, 5993, 6652, 5102, 15004, 1563),
    "rod": (3220, 3230, 350, 168, 1647), "deck": (2549, 2665, 2969, 2893, 2629, 7284, 7249), "strake": (1511,), "wing": (74,), "stub": (798,),
    "rail": (0,), "block": (1105, 1421, 13884, 13886, 1485), "beam": (320,), "housing_rib": (92, 354, 682, 1109), "blade": (1580,),
    "blade_root": (524,), "stern_lug": (12, 84, 232),
}  # fmt: skip
SPINE_Z = (541.2, 717.5, 900.0, 1066.0)  # where the hangar block begins and ends, the mid spine ends and the spine meets the housing


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    tris = tris - np.array([0.0, AXIS_Y_M, 0.0])
    return tris, refview.shells(tris)


def section_of(name: str, lo: np.ndarray, hi: np.ndarray) -> str:
    """The damage section a shell belongs to."""
    x, y, z = (0.5 * (lo + hi)).tolist()
    if name == "core":
        return "spine"  # cut into the spine's sections where it is drawn
    if name in ("wing", "strake"):
        return "spine_fore" if name == "wing" else "bow"
    if name in ("hall", "hall_rib", "hall_box", "hall_lamp", "probe"):
        return "bridge"
    if z < 345.0 and not (name == "canister" or (abs(x) > 30.0 and z > 320.0 and abs(y) < 60.0)):
        if name in ("armour", "boom", "aerial", "keel_aerial", "chin_tube") or y < -104.0:
            return "bow"
        return "fuel" if y < -30.0 else "bridge"
    if z < SPINE_Z[3]:
        return "spine_fore" if z < SPINE_Z[0] else "hangar" if z < SPINE_Z[1] else "spine_mid" if z < SPINE_Z[2] else "spine_aft"
    if z > 1186.0 and abs(x) > 5.0 and name not in ("housing", "housing_rib", "beam"):
        return "engine_r" if x > 0.0 else "engine_l"
    return "reactor"


def kinds(tris: np.ndarray, labels: np.ndarray) -> dict[int, str]:
    """Each shell's name."""
    ids = np.unique(labels)
    size = {}
    for i in ids.tolist():
        own = tris[labels == i].reshape(-1, 3)
        across = np.ptp(own, axis=0)
        size[i] = (len(own) // 3, np.array([*sorted(across[:2]), across[2]]))
    out = {}
    for i, (faces, box) in size.items():
        out[i] = next((name for name, reps in KINDS.items() for r in reps if size[r][0] == faces and np.abs(size[r][1] - box).max() < ALIKE_M), "fitting")
    return out


def main() -> int:
    tris, labels = ship()
    names = kinds(tris, labels)
    rows = []
    for i, name in names.items():
        p = tris[labels == i].reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        rows.append({"id": i, "name": name, "section": section_of(name, lo, hi), "faces": len(p) // 3, "box": [round(float(v), 2) for v in (*lo, *hi)]})
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "axis_y_m": AXIS_Y_M}
    body = ",\n  ".join(json.dumps(r, separators=(",", ":")) for r in rows)
    top = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + top + ',\n "shells": [\n  ' + body + "\n ]}\n", encoding="utf-8", newline="\n")
    count: dict[tuple[str, str], int] = {}
    for r in rows:
        count[(r["name"], r["section"])] = count.get((r["name"], r["section"]), 0) + 1
    for (name, section), n in sorted(count.items()):
        print(f"{name:14s} {section:11s} {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

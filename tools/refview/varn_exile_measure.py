"""Measure the exile ship's source model into the generator's table (``parts/varn_exile_data/shells.json``).

The model (``assets/source/varn_exile/Varn_exile_RuHarus_Full.stl``, under Git LFS) is 872 shells: eight long hulls, tanks, slotted bridge
heads, guns, drive cages, and the struts between them. Port mirrors starboard and the lower half mirrors the upper one. The table says of
each shell what it is (:func:`kind_of`), which module draws it (:func:`module_of`) and whether it is of a corner gun's mount, which the
generator moves forward; of a pair only the starboard one is listed.

    .venv/bin/python3 tools/refview/varn_exile_measure.py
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

STL = ROOT / "assets" / "source" / "varn_exile" / "Varn_exile_RuHarus_Full.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "varn_exile_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4359903), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 950.0
BRIDGE_X_M = 200.5  # a shell whose middle lies nearer the middle line than this belongs to a bridge
CORE_X_M = 75.0  # and of the upper bridge's, one farther out than this to its core
OUTER_Y_M = 165.0  # a corner's shells farther than this from the middle go with its outer hull, the others with its inner one
MOUNT_Y_M, MOUNT_Z_M = 355.0, 350.0  # the corner gun's mount: what stands farther out than this and begins ahead of this


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def kind_of(faces: int, size: np.ndarray, middle: np.ndarray) -> str:
    """What a shell is, from its face count, its size and where it stands."""
    big, ahead = float(size.max()), float(middle[2]) < 350.0
    if faces == 44:
        return "tank" if big > 250.0 else "small_tank"
    if faces == 84:
        return "hull" if big > 300.0 else "blister"
    if faces == 60:
        return "windows"
    if faces == 96:
        return "hood"
    if faces == 132:
        return "bridge_head"
    if faces in (28, 138, 168):
        return {28: "drive_rod", 138: "drive_cage", 168: "drive_ball"}[faces]
    if faces in (18, 24, 36, 56) and ahead:
        return {18: "barrel", 24: "gun_housing", 36: "gun_housing", 56: "light_barrel"}[faces]
    return "fitting"


def module_of(middle: np.ndarray) -> str:
    """The module a shell is drawn in, by where its middle lies."""
    half = "upper" if middle[1] > 0.0 else "lower"
    if abs(middle[0]) < BRIDGE_X_M:
        return f"{half}_core" if half == "upper" and abs(middle[0]) > CORE_X_M else f"{half}_bridge"
    return f"{half}_gun_r" if abs(middle[1]) > OUTER_Y_M else f"{half}_hull_r"


def main() -> int:
    tris, labels = ship()
    out = []
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        middle = 0.5 * (lo + hi)
        module = module_of(middle)
        if middle[0] < 0.0:
            continue  # a port shell: its starboard twin's mirror
        mount = module.endswith("gun_r") and abs(middle[1]) > MOUNT_Y_M and lo[2] < MOUNT_Z_M
        out.append({"id": int(i), "kind": kind_of(len(own), hi - lo, middle), "module": module, **({"mount": True} if mount else {}), "faces": len(own), "box": [round(float(v), 2) for v in (*lo, *hi)]})
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M}
    lines = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    body = ",\n ".join(json.dumps(s, separators=(",", ":")) for s in out)
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + lines + ',\n "shells": [\n ' + body + "\n]}\n", encoding="utf-8", newline="\n")
    count: dict[tuple[str, str], int] = {}
    for s in out:
        count[s["module"], s["kind"]] = count.get((s["module"], s["kind"]), 0) + 1
    for key, n in sorted(count.items()):
        print(*key, n)
    return 0


if __name__ == "__main__":
    sys.exit(main())

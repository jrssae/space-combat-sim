"""Measure the Drakh raider's source model into the generator's table (``parts/drakh_raider_data/shells.json``).

The model (``assets/source/drakh_raider/Drakh_Fighter.stl``, under Git LFS) is 44 shells. Four lie on the middle line: the glowing nose
dome, the hood round it, the body and the stern. The rest are five of each part round the ship's own axis, 72 degrees apart: a blade, a
ridge that carries it, a scoop with four slats, and a knob behind the hood. It is drawn as it is (``parts/drakh_raider_source.py``); the
table names each shell and holds the places the layout needs:

* **shells:** each shell's name, its place round the axis (``turn``, in steps of 72 degrees from the top, counterclockwise from astern;
  0 also for the middle ones), face count and box;
* **axis_y_m:** the height of the ship's own axis, which the five parts stand round (the box's middle is at 0);
* **tube:** the round light tube on the front of a blade's root: its middle at both ends (distance from the axis, z) and its half width;
* **points:** where the seats are: the nose's tip, the blades' forward and aft points, the grip on the top blade.

    .venv/bin/python3 tools/refview/drakh_raider_measure.py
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

STL = ROOT / "assets" / "source" / "drakh_raider" / "Drakh_Fighter.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "drakh_raider_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4322578), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 200.0
AXIS_Y_M = -5.0
FACES = {2228: "blade", 891: "scoop", 241: "ridge", 80: "knob", 8: "slat", 288: "dome", 9856: "hood", 1486: "body", 2030: "stern"}


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def tube(blade: np.ndarray) -> dict:
    """The light tube on the front of the top blade's root: its front line at a few heights, and half its width."""
    out = []
    for r in (18.0, 22.0, 26.0, 30.0, 34.0):
        cut = refview.section_segments(blade, 1, AXIS_Y_M + r).reshape(-1, 3)
        cut = cut[cut[:, 2] > 140.0]
        z = float(cut[:, 2].min())
        near = cut[cut[:, 2] < z + 1.6]
        out.append([r, round(z, 2), round(float(np.abs(near[:, 0]).max()), 2)])
    return {"front": out}


def main() -> int:
    tris, labels = ship()
    shells = []
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        name = FACES[len(own)]
        mid = 0.5 * (lo + hi) - (0.0, AXIS_Y_M, 0.0)
        turn = 0 if name in ("dome", "hood", "body", "stern") else int(round(np.degrees(np.arctan2(-mid[0], mid[1])) / 72.0)) % 5
        shells.append({"id": int(i), "name": name, "turn": turn, "faces": len(own), "box": [round(float(v), 2) for v in (*lo, *hi)]})
    top = lambda name: tris[labels == next(s["id"] for s in shells if s["name"] == name and s["turn"] == 0)]  # noqa: E731
    blade, dome = top("blade").reshape(-1, 3), top("dome").reshape(-1, 3)
    place = lambda p: [round(float(c), 2) for c in p]  # noqa: E731
    points = {"nose": place(dome[np.argmin(dome[:, 2])]), "blade_fore": place(blade[np.argmin(blade[:, 2])]), "blade_aft": place(blade[np.argmax(blade[:, 2])]),
              "grip": [0.0, round(float(blade[np.abs(blade[:, 2] - 155.0) < 3.0][:, 1].max()), 2), 155.0]}
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "axis_y_m": AXIS_Y_M, "tube": tube(top("blade")), "points": points}
    body = ",\n ".join(json.dumps(s, separators=(",", ":")) for s in shells)
    lines = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in head.items())
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + lines + ',\n "shells": [\n ' + body + "\n]}\n", encoding="utf-8", newline="\n")
    print(OUT.read_text(encoding="utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main())

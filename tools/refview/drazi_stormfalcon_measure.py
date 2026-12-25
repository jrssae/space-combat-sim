"""Measure the Drazi Stormfalcon's source model into the generator's table (``parts/drazi_stormfalcon_data/shells.json``).

The model (``assets/source/drazi_stormfalcon/Drazi_Stormfalcon_cruiser.stl``, under Git LFS) is 359 shells pushed into each other. The table
says which part of the ship each shell belongs to, its face count and box, and holds the places the layout needs, read off the shells:

* **shells:** the shells on the middle line and the starboard ones; a port shell is its starboard twin's mirror image and is left out;
* **barrels:** the muzzle (its middle and radius) of each barrel and where the barrel ends inside its housing;
* **ball:** the middle and radius of the ball under the waist;
* **nozzles:** the mouth (its middle, half width and half height) of each engine.

    .venv/bin/python3 tools/refview/drazi_stormfalcon_measure.py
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

STL = ROOT / "assets" / "source" / "drazi_stormfalcon" / "Drazi_Stormfalcon_cruiser.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "drazi_stormfalcon_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "badhaircut55 (https://www.thingiverse.com/thing:4287601), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 820.0
PORT_X = -1.0  # a shell whose middle lies further to port than this is a port twin


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def _of_the_outer_pod(lo: np.ndarray, hi: np.ndarray) -> str:
    size = hi - lo
    if size[2] < 20.0:
        return "collar" if size.max() > 10.0 else "collar_disc"
    return "outer_pod" if size[2] > 230.0 else "outer_fin"


def _of_the_gun_pod(lo: np.ndarray, hi: np.ndarray) -> str:
    size = hi - lo
    if size[2] > 240.0:
        return "pod_barrel"
    if size[2] > 150.0:
        return "gun_pod"
    if lo[2] > 580.0:
        return "outlet"
    return "pod_ring" if size[0] > 20.0 else "pod_slat" if size[0] < 1.0 else "pod_fitting"


def _of_the_middle(lo: np.ndarray, hi: np.ndarray, mid: np.ndarray) -> str:
    size = hi - lo
    if size[2] > 480.0:
        return "fore_hull"
    if size[2] > 300.0 and lo[1] < 60.0:
        return "after_hull"
    if hi[2] < 160.0:
        return "blister_barrel" if size[0] < 5.0 else "blister"
    if size[2] > 300.0:
        return "spine_barrel"
    if hi[2] < 360.0:
        return "spine_fin" if size[2] > 100.0 else "spine_plate" if size[0] > 40.0 else "spine_ring"
    if size[2] > 180.0 and hi[2] > 815.0:
        return "cage"
    if hi[1] < 9.0 and hi[2] < 655.0:
        if hi[1] < -20.0:
            return "keel"
        return "keel_root" if size[2] > 150.0 else "ball" if size[0] > 18.0 else "ball_barrel" if size[2] > 20.0 else "ball_fitting"
    if lo[2] > 650.0:
        return "bulb_blister"
    if size[0] > 80.0:
        return "waist_frame"
    if lo[2] > 556.0:
        return "conduit" if size[2] > 90.0 else "conduit_fitting"
    if size[2] > 80.0:
        return "well"
    return "well_fitting" if mid[1] > 75.0 else "waist_fitting"


def part_of(low: np.ndarray, high: np.ndarray) -> str:
    """The part of the ship a shell belongs to, by its box; empty for a port shell."""
    mid = 0.5 * (low + high)
    if mid[0] < PORT_X:
        return ""
    if mid[0] > 240.0:
        return _of_the_outer_pod(low, high)
    if high[0] - low[0] > 80.0 and low[0] > 20.0:
        return "wing_outer" if mid[0] > 150.0 else "wing_inner"
    return _of_the_gun_pod(low, high) if mid[0] > 100.0 else _of_the_middle(low, high, mid)


def _ring(own: np.ndarray, at: float) -> tuple[list[float], float]:
    """The middle and radius of a round end at ``at`` along the ship."""
    end = own.reshape(-1, 3)
    end = end[np.abs(end[:, 2] - at) < 0.6]
    lo, hi = end.min(axis=0), end.max(axis=0)
    return [round(float(v), 3) for v in (*(0.5 * (lo + hi))[:2], at)], round(0.25 * float((hi - lo)[:2].sum()), 3)


def _mouths(part: str, own: np.ndarray) -> list[dict]:
    """The engine mouths of a shell: a frame of its own on the gun pod, the two round ends of the outer pod."""
    p = own.reshape(-1, 3)
    p = p[p[:, 2] > p[:, 2].max() - 1.0]
    ends = [p] if part == "outlet" else [p[p[:, 1] > 17.8], p[p[:, 1] <= 17.8]]
    out = []
    for end in ends:
        lo, hi = end.min(axis=0), end.max(axis=0)
        middle, half = 0.5 * (lo + hi), 0.5 * (hi - lo)
        out.append({"part": part, "mouth": [round(float(v), 3) for v in (*middle[:2], hi[2])], "half": [round(float(v), 3) for v in half[:2]]})
    return out


def main() -> int:
    tris, labels = ship()
    shells, barrels, nozzles = [], [], []
    ball: dict = {}
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        part = part_of(lo, hi)
        if not part:
            continue
        shells.append({"id": int(i), "part": part, "faces": len(own), "box": [round(float(v), 2) for v in (*lo, *hi)]})
        if part in ("spine_barrel", "pod_barrel", "blister_barrel", "ball_barrel"):
            muzzle, radius = _ring(own, float(lo[2]))
            barrels.append({"part": part, "muzzle": muzzle, "radius": radius, "back_z": round(float(hi[2]), 3)})
        elif part in ("outlet", "outer_pod"):
            nozzles += _mouths(part, own)
        elif part == "ball":
            ball = {"middle": [0.0, *(round(float(v), 3) for v in (0.5 * (lo + hi))[1:])], "radius": round(0.5 * float(hi[0] - lo[0]), 3)}
    key = lambda e: (e["part"], *(e.get("muzzle") or e["mouth"])[:2])  # noqa: E731
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "ball": ball}
    lists = {"barrels": sorted(barrels, key=key), "nozzles": sorted(nozzles, key=key), "shells": shells}
    lines = [f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in head.items()]
    lines += [json.dumps(k) + ": [\n " + ",\n ".join(json.dumps(v, separators=(",", ":")) for v in rows) + "\n]" for k, rows in lists.items()]
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + ",\n ".join(lines) + "}\n", encoding="utf-8", newline="\n")
    print({k: len(v) for k, v in lists.items()})
    return 0


if __name__ == "__main__":
    sys.exit(main())

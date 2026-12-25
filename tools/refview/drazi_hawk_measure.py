"""Measures one of badhaircut55's two Drazi cruisers into its generator's table (``parts/<id>_data/shells.json``). The Sunhawk's and the Warbird's
models are the same shells but for the stern; ``drazi_sunhawk_measure.py`` and ``drazi_warbird_measure.py`` name the file and the length.

A model is some 160 shells pushed into each other. The table says which module each shell belongs to (its ``part``), its face count and
box, and holds the places the layout needs, read off the shells:

* **shells:** the shells on the middle line and the starboard ones; a port shell is its starboard twin's mirror image and is left out;
* **barrels:** the muzzle (its middle and radius) of each long barrel and where the barrel ends inside its housing;
* **racks:** the middle, the way out and the size of each of the twelve racks round the waist;
* **jets:** the mouth (its middle and radius) of each pod nozzle;
* **bulb:** the stern bulb's box, or that of the cowl over it.
"""

from __future__ import annotations

import dataclasses
import functools
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402

MAPPING = ("+y", "+z", "+x")  # the files' axes for starboard, up and aft
PLAN_M = 197.0  # the limits below are for a ship of this length
WINGS = (786, 818, 24)  # faces of the wing's plate, on the Sunhawk and on the Warbird, and of the blade along its edge
BULBS = (4702, 7878)  # the Sunhawk's bulb, the Warbird's cowl
CANOPIES = (976, 890)
POD_WEB = 818  # the web that carries the pod under the hull; the Warbird's wing has as many


@dataclasses.dataclass(frozen=True)
class Cruiser:
    """One of the two models: its asset id, its file under ``assets/source/<id>``, its page and license, and the length it is built at."""

    asset_id: str
    file: str
    page: str
    license: tuple[str, str]  # its short name and its page
    length_m: float

    @property
    def stl(self) -> Path:
        return ROOT / "assets" / "source" / self.asset_id / self.file

    @property
    def out(self) -> Path:
        return ROOT / "tools" / "procgen" / "parts" / f"{self.asset_id}_data" / "shells.json"

    @property
    def unit(self) -> float:
        return self.length_m / PLAN_M

    @property
    def licence_line(self) -> str:
        return (f"{self.license[0]} ({self.license[1]}): measured from a third-party reference model by "
                f"badhaircut55 ({self.page}), not GPL; attribution in docs/third-party.md, 'Reference-derived data'")


@functools.lru_cache(maxsize=2)
def ship(of: Cruiser) -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(of.stl)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), of.length_m)
    return tris, refview.shells(tris)


def part_of(faces: int, low: np.ndarray, high: np.ndarray) -> str:
    """The module a shell belongs to, by its place on a ship of ``PLAN_M``; empty for a port shell."""
    mid = 0.5 * (low + high)
    if mid[0] < -14.0:
        return ""
    if mid[0] > 14.0:
        if faces in WINGS:
            return "wing_r"
        return "gun_pod_r" if mid[0] > 40.0 else "pod_r"
    if mid[1] < -10.0 or faces == POD_WEB:
        return "pod_low"
    if faces == 10270:
        return "fuselage"
    if mid[2] > 135.0:
        return "bulb" if faces in BULBS else "claws"
    if faces in CANOPIES:
        return "canopy"
    if mid[2] < 62.0:
        return "nose"
    return "waist_fins" if mid[2] > 95.0 else "racks"


def _ring(own: np.ndarray, z_of: float, unit: float) -> tuple[list[float], float]:
    """The middle and radius of a round end at ``z_of``."""
    end = own.reshape(-1, 3)
    end = end[np.abs(end[:, 2] - z_of) < 0.3 * unit]
    lo, hi = end.min(axis=0), end.max(axis=0)
    return [round(float(v), 3) for v in (*(0.5 * (lo + hi))[:2], z_of)], round(0.25 * float((hi - lo)[:2].sum()), 3)


def main(of: Cruiser) -> int:
    """Measures the model and writes its table."""
    tris, labels = ship(of)
    shells, barrels, jets, racks = [], [], [], []
    bulb: list[float] = []
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        part = part_of(len(own), lo / of.unit, hi / of.unit)
        box = [round(float(v), 2) for v in (*lo, *hi)]
        if part:
            shells.append({"id": int(i), "part": part, "faces": len(own), "box": box})
        if len(own) in (2704, 2710):
            muzzle, radius = _ring(own, float(lo[2]), of.unit)
            name = ("gun_pod" if len(own) == 2704 else "fuselage", round(muzzle[0]), round(muzzle[1]))
            barrels.append({"housing": name[0], "muzzle": muzzle, "radius": radius, "back_z": round(float(hi[2]), 3)})
        elif len(own) == 454:
            mouth, radius = _ring(own, float(hi[2]), of.unit)
            jets.append({"mouth": mouth, "radius": radius})
        elif part == "racks" and hi[2] - lo[2] > 12.0 * of.unit:
            racks.append(0.5 * (lo + hi))
        elif part == "bulb":
            bulb = box
    axis_y = 0.5 * (bulb[1] + bulb[4])
    out = []
    for at in sorted(racks, key=lambda c: float(np.arctan2(c[0], c[1] - axis_y))):
        way = np.array([at[0], at[1] - axis_y])
        far = float(np.sqrt((way * way).sum()))
        out.append({"at": [round(float(c), 3) for c in at], "out": [round(float(c), 5) for c in way / far]})
    key = lambda e: (e.get("muzzle") or e["mouth"])[:2]  # noqa: E731
    head = {"_licence": of.licence_line, "source": of.file, "mapping": MAPPING, "length_m": of.length_m, "axis_y_m": round(axis_y, 3), "bulb": bulb}
    lists = {"barrels": sorted(barrels, key=key), "jets": sorted(jets, key=key), "racks": out, "shells": shells}
    lines = [f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in head.items()]
    lines += [json.dumps(k) + ": [\n " + ",\n ".join(json.dumps(v, separators=(",", ":")) for v in rows) + "\n]" for k, rows in lists.items()]
    of.out.parent.mkdir(exist_ok=True)
    of.out.write_text("{" + ",\n ".join(lines) + "}\n", encoding="utf-8", newline="\n")
    print({k: len(v) for k, v in lists.items()})
    return 0



__all__ = ["MAPPING", "PLAN_M", "Cruiser", "main", "part_of", "ship"]

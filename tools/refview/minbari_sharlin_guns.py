#!/usr/bin/env python3
"""How far each beam seat of the Minbari Sharlin may swing before its beam meets the ship's own hull.

The model turns nothing: a beam leaves a bulb and is laid by the emitter, so an arc is a cone round the way the seat points. The hull as
drawn is sampled no more than :data:`STEP_M` apart; every sample within the beam's own half width of a line from the muzzle blocks that
line. A pair that fires as one swings as far as both its tips may. :func:`cone` is the widest cone with nothing in it, :func:`free` the whole picture by bearing for the gun sheet.

    python3 tools/refview/minbari_sharlin_guns.py            # the table; with --write the arcs into parts/minbari_sharlin_data/arcs.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.parts import minbari_sharlin_guns as guns
from tools.procgen.parts import minbari_sharlin_source as source
from tools.refview.centauri_primus_guns import samples

STEP_M = 2.0
MOST_DEG = 75.0  # a cone wider than this is given as this: the emitters are bulbs on stalks, not turrets
MARGIN_DEG = 2.0  # what an arc leaves of its clear cone, for the samples' spacing and the ship's own flexing collision
BULB_M, TIP_M = 12.0, 2.0  # the beam's own bulb: what is this near the muzzle and no farther than this ahead of it


def hull_points() -> np.ndarray:
    return np.concatenate([samples(soup[..., :3], STEP_M) for soup in source.drawn().values()])


def off_axis(seat: guns.Seat, points: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For every hull point ahead of a muzzle: its angle off the seat's axis less what the beam's width takes, its bearing round the
    axis (0 up, 90 to starboard as seen from behind the gun), and its distance."""
    muzzle, way = np.asarray(seat.muzzle), np.asarray(seat.forward)
    d = points - muzzle
    far = np.sqrt((d * d).sum(axis=1))
    ahead = d @ way
    keep = (far > BULB_M) | (ahead > TIP_M)
    d, far, ahead = d[keep], far[keep], ahead[keep]
    angle = np.degrees(np.arccos(np.clip(ahead / far, -1.0, 1.0))) - np.degrees(np.arcsin(np.clip((guns.KINDS[seat.kind].half_width_m + 0.5 * STEP_M) / far, 0.0, 1.0)))
    right = np.cross(way, (0.0, 1.0, 0.0))
    return angle, np.degrees(np.arctan2(d @ right, d[:, 1])) % 360.0, far


def free(seat: guns.Seat, points: np.ndarray, bins: int = 180) -> np.ndarray:
    """The widest swing at each bearing round the axis."""
    angle, bearing, _ = off_axis(seat, points)
    out = np.full(bins, 180.0)
    np.minimum.at(out, np.minimum((bearing / 360.0 * bins).astype(int), bins - 1), angle)
    return out


def cone(seat: guns.Seat, points: np.ndarray) -> float:
    """The half angle of the widest cone clear from every tip the beam is drawn from, less the margin, whole degrees."""
    clear = min(float(off_axis(seat._replace(bulbs=(tip,)), points)[0].min()) for tip in seat.bulbs)
    return float(np.floor(min(MOST_DEG, clear - MARGIN_DEG)))


def main(argv: list[str]) -> int:
    points = hull_points()
    table = {}
    for seat in guns.seats(arcs=False):
        angle, bearing, far = off_axis(seat, points)
        k = int(angle.argmin())
        table[seat.name] = cone(seat, points)
        print(f"{seat.name:14s} {seat.kind:5s} muzzle {tuple(round(v, 1) for v in seat.muzzle)} clear {angle[k]:6.1f} deg (first met at bearing {bearing[k]:5.0f}, {far[k]:5.0f} m) arc {table[seat.name]:.0f}")
    table = {name: min(table[name], table.get(name[:-2] + ("_l" if name.endswith("_r") else "_r"), 180.0)) for name in table}  # a pair swings alike
    if "--write" in argv:
        guns.ARCS_FILE.write_text(json.dumps({"_licence": source.table()["_licence"], "half_angle_deg": table}, indent=1) + "\n", encoding="utf-8", newline="\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

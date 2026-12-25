"""The Narn G'Quan's weapons: seats, and what of the ship each could hit. All are locked to the hull; the ship turns to aim.

* **heavy lasers:** one in the nose of each bow tube, from the lens deep in its cap, straight ahead;
* **particle cannons:** one in each wingtip pod, straight ahead. The model gives a pod nine barrels of uneven length; a shot leaves from
  the two at the same height either side of the pod's middle, ahead of the shorter ones;
* **energy mines:** the upper cell rack on each side of the bow trench, thrown up and ahead clear of the ship.

Frame and numbers as ``parts/narn_gquan_hull.py``'s.
"""

from __future__ import annotations

import math

from ..core import crossing
from . import capital as cp
from . import narn_gquan_hull as hull

LASER, CANNON, MINES = "narn_heavy_laser", "narn_twin_particle", "narn_energy_mine"
POD_AT, POD_MUZZLE_Z = (354.09, -5.48), 569.5  # between the two barrels that fire, at the longer one's tip
BARRELS_APART_M = 10.76
RACK_AT = (67.5, 34.4, 418.9)  # the top of the starboard rack's cells
MINE_TILT_DEG = 50.0  # how far over level the racks throw


def mine_way() -> tuple[float, float, float]:
    a = math.radians(MINE_TILT_DEG)
    return (0.0, math.sin(a), -math.cos(a))


def points_on(key: str) -> list[cp.Hardpoint]:
    """The weapons a module of the hull carries."""
    side = 1.0 if key.endswith("_r") else -1.0
    if key.startswith("tube"):
        at = (side * hull.CAP_AT[0], hull.CAP_AT[1], hull.CAP_Z - hull.CAP_OUT_M + hull.LENS_DEEP_M - 0.2)
        return [crossing.locked_ahead(cp.Hardpoint(f"laser{key[-2:]}", cp.BEAM, at, hull.AHEAD, hull.UP, {"weapon": LASER}))]
    if key.startswith("wing_pod"):
        at = (side * POD_AT[0], POD_AT[1], POD_MUZZLE_Z)
        params = {"weapon": CANNON, "barrels": 2, "spread_m": BARRELS_APART_M, "barrel_m": 0.0}
        return [crossing.locked_ahead(cp.Hardpoint(f"cannon{key[-2:]}", cp.TURRET, at, hull.AHEAD, hull.UP, params))]
    if key == "solids_magazine":
        a = math.radians(MINE_TILT_DEG)
        up = (0.0, math.cos(a), math.sin(a))
        return [cp.Hardpoint(f"mines_{t}", cp.MINE, (s * RACK_AT[0], *RACK_AT[1:]), mine_way(), up, {"weapon": MINES}) for s, t in ((1.0, "r"), (-1.0, "l"))]
    return []


__all__ = ["BARRELS_APART_M", "CANNON", "LASER", "MINES", "MINE_TILT_DEG", "POD_AT", "POD_MUZZLE_Z", "RACK_AT", "mine_way", "points_on"]

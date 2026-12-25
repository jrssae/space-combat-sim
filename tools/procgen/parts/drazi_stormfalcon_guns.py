"""The Drazi Stormfalcon's weapons, each on a gun its source model shows; no seat is invented. All but one are barrels locked straight
ahead, so the ship turns to aim, and their shots cross at the target's range:

* **solar cannon:** the long barrel on the spine. Its bore is open 63 m deep, so a lens of ours stands 5 m inside, and the beam starts there;
* **heavy particle guns:** two long barrels on each inner pod, one over the other;
* **plasma guns:** the four small guns in blisters round the bow, two over it and two under it;
* **interceptor:** the ball under the waist, the one gun here that turns. It covers the half sphere under the ship.

Places come from the measured table (``parts/drazi_stormfalcon_data/shells.json``).
"""

from __future__ import annotations

import math

import numpy as np

from ..core import crossing
from . import capital as cp
from . import drazi_stormfalcon_source as source

SOLAR, HEAVY, PLASMA, INTERCEPTOR = "drazi_solar_cannon", "drazi_heavy_particle", "drazi_plasma_medium", "drazi_interceptor"
AHEAD, UP, DOWN = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0)
LENS_IN_M, LENS_R_M, LENS_SIDES = 5.0, 4.8, 24  # how deep the lens stands in the bore; its rim lies inside the wall round it
CLEAR_M = 0.05  # a muzzle stands this far ahead of its barrel's rim


def _barrels(part: str) -> list[dict]:
    """The barrels of a part, on the middle line or to starboard, from the top down."""
    return sorted((b for b in source.table()["barrels"] if b["part"] == part), key=lambda b: -b["muzzle"][1])


def _muzzle(barrel: dict) -> tuple[float, float, float]:
    x, y, z = barrel["muzzle"]
    return x, y, z - CLEAR_M


def lens() -> np.ndarray:
    """The solar cannon's lens, a shallow dome across the bore that looks ahead, (n, 3, 3)."""
    ((x, y, z),) = [b["muzzle"] for b in _barrels("spine_barrel")]
    turns = 2.0 * math.pi * np.arange(LENS_SIDES + 1) / LENS_SIDES
    rings = [np.stack([x + r * np.cos(turns), y + r * np.sin(turns), np.full(len(turns), z + LENS_IN_M + back)], axis=1) for r, back in ((0.0, 0.0), (0.55 * LENS_R_M, 0.35), (LENS_R_M, 1.4))]
    out = [[rings[1][k], rings[0][k], rings[1][k + 1]] for k in range(LENS_SIDES)]
    for k in range(LENS_SIDES):
        a, b, c, d = rings[1][k], rings[1][k + 1], rings[2][k + 1], rings[2][k]
        out += [[a, b, c], [a, c, d]]
    return np.array(out)


def _seat(name: str, at: tuple[float, float, float], up: tuple[float, float, float] = UP) -> cp.Hardpoint:
    return cp.Hardpoint(name, cp.SEAT, at, AHEAD, up, {})


def _locked(name: str, weapon: str, barrel: dict) -> list[cp.Hardpoint]:
    at = _muzzle(barrel)
    params = {"weapon": weapon, "barrels": 1, "barrel_m": 0.0}
    return [crossing.locked_ahead(cp.Hardpoint(name, cp.TURRET, at, AHEAD, UP, params)), _seat(f"seat_{name}", at)]


def points_on(key: str) -> list[cp.Hardpoint]:
    """The weapons a module of the hull carries, to starboard or on the middle line, each with the seat it stands on."""
    if key == "spine":
        (barrel,) = _barrels("spine_barrel")
        x, y, z = barrel["muzzle"]
        at = (x, y, round(z + LENS_IN_M - CLEAR_M, 3))
        mount = cp.Hardpoint("solar_cannon", cp.BEAM, at, AHEAD, UP, {"weapon": SOLAR, "aperture_m": round(2.0 * barrel["radius"], 2)})
        return [crossing.locked_ahead(mount), _seat("seat_solar_cannon", at)]
    if key == "gun_pod_r":
        top, low = _barrels("pod_barrel")
        return [*_locked("heavy_top_r", HEAVY, top), *_locked("heavy_low_r", HEAVY, low)]
    if key == "blisters_r":
        top, low = _barrels("blister_barrel")
        return [*_locked("plasma_top_r", PLASMA, top), *_locked("plasma_low_r", PLASMA, low)]
    if key == "ball":
        ball = source.table()["ball"]
        x, y, z = ball["middle"]
        at = (x, round(y - ball["radius"] - 0.2, 3), z)
        params = {"weapon": INTERCEPTOR, "traverse_deg": 180.0, "elevation_deg": [0.0, 90.0], "radius_m": ball["radius"]}
        return [cp.Hardpoint("interceptor", cp.INTERCEPTOR, at, AHEAD, DOWN, params), _seat("seat_interceptor", at, DOWN)]
    return []


__all__ = ["AHEAD", "DOWN", "HEAVY", "INTERCEPTOR", "PLASMA", "SOLAR", "UP", "lens", "points_on"]

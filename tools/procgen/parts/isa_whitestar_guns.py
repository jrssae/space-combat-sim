"""The White Star's five fixed guns: the turned barrels, drawn from the profiles measured off the model, and where each gun fires from.

The neutron laser looks out of the mouth, a neutron cannon out of each bow recess and a fusion cannon with two barrels out of each wing
pod. The thin ball-tipped barrels and the short upper one beside them fire nothing: the model does not say what they are.
"""

from __future__ import annotations

from typing import NamedTuple

import numpy as np

from ..core import crossing
from . import capital as cp

# Profiles, bow to stern: how far aft of the muzzle, and the radius there. The bore's follow, from the muzzle inward.
MAIN = ((0.0, 0.87), (0.45, 1.13), (0.75, 1.19), (3.08, 1.14), (3.15, 1.07), (3.36, 1.07), (3.42, 1.17), (4.17, 1.19), (5.0, 0.76), (6.45, 0.76), (6.65, 0.57), (7.75, 0.56),
        (8.2, 0.94), (9.64, 0.94), (9.86, 0.79), (10.62, 0.79), (11.6, 1.17), (12.05, 1.17), (12.1, 1.0), (20.5, 0.95))  # fmt: skip
MAIN_BORE = ((0.0, 0.87), (0.0, 0.74), (0.35, 0.70), (0.35, 0.0))  # a shallow black well: a deep one shows its lit walls
THIN = ((0.0, 0.0), (0.12, 0.4), (0.38, 0.63), (0.75, 0.73), (1.15, 0.6), (1.34, 0.45), (3.3, 0.45), (3.5, 0.34), (4.68, 0.34), (5.05, 0.56), (6.5, 0.56), (6.74, 0.45), (7.52, 0.45), (7.7, 0.55), (19.2, 0.55))
UPPER = ((0.0, 0.71), (0.5, 1.11), (1.05, 1.31), (2.55, 1.31), (3.56, 1.05), (4.85, 1.04), (5.8, 1.34), (5.8, 0.0))  # its back is seen from astern: shut
UPPER_BORE = ((0.0, 0.71), (0.0, 0.43), (0.25, 0.4), (0.25, 0.0))


class Barrel(NamedTuple):
    """One turned barrel, starboard: its axis (x, y), the z of its muzzle, its profile and bore, and how many sides it has."""

    x: float
    y: float
    z: float
    profile: tuple[tuple[float, float], ...]
    bore: tuple[tuple[float, float], ...]
    sides: int


BARRELS = {
    "neutron": Barrel(8.065, 11.742, 26.77, MAIN, MAIN_BORE, 14), "neutron_thin": Barrel(10.537, 11.742, 32.58, THIN, (), 8),
    "neutron_upper": Barrel(8.639, 14.346, 45.95, UPPER, UPPER_BORE, 12), "fusion_in": Barrel(56.94, -10.048, 95.68, MAIN, MAIN_BORE, 14),
    "fusion_out": Barrel(60.74, -10.048, 95.68, MAIN, MAIN_BORE, 14), "fusion_thin_in": Barrel(56.94, -12.52, 101.5, THIN, (), 8), "fusion_thin_out": Barrel(60.74, -12.52, 101.5, THIN, (), 8),
}  # fmt: skip
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
LASER = ("neutron_laser", (0.0, 4.45, 8.6), "isa_neutron_laser", 1.6)  # low in its lens, so that the beam passes under the upper jaw


def points_on(module: str) -> list[cp.Hardpoint]:
    """The guns a module carries, all locked ahead: the four off the middle line turn their shots to meet on it at the target's range,
    the laser's on it stays straight and is locked ahead for the wider cone the helm finds its targets in."""
    if module == "mouth":
        name, at, weapon, lens = LASER
        laser = cp.Hardpoint(name, cp.BEAM, at, AHEAD, UP, {"aperture_m": lens, "weapon": weapon})
        return [crossing.locked_ahead(laser), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, AHEAD, UP)]
    side = {"_r": 1.0, "_l": -1.0}.get(module[-2:], 0.0)
    if module[:-2] == "gun_neutron":
        b = BARRELS["neutron"]
        at, seat = (side * b.x, b.y, b.z - MUZZLE_OFF_M), (side * b.x, b.y, b.z)
        gun = cp.Hardpoint(f"neutron{module[-2:]}", cp.TURRET, at, AHEAD, UP, {"weapon": "isa_neutron_cannon", "barrels": 1, "spread_m": 0.0, "length_m": 0.0})
    elif module[:-2] == "gun_fusion":
        a, b = BARRELS["fusion_in"], BARRELS["fusion_out"]
        at = seat = (side * 0.5 * (a.x + b.x), a.y, a.z - MUZZLE_OFF_M)
        gun = cp.Hardpoint(f"fusion{module[-2:]}", cp.TURRET, at, AHEAD, UP, {"weapon": "isa_fusion_cannon", "barrels": 2, "spread_m": round(b.x - a.x, 3), "length_m": 0.0})
    else:
        return []
    return [crossing.locked_ahead(gun), cp.Hardpoint(f"seat_{gun.name}", cp.SEAT, seat, AHEAD, UP)]


MUZZLE_OFF_M = 0.1  # a neutron pulse passes the recess's lip clear from here


def turned(profile: tuple[tuple[float, float], ...], sides: int, inward: bool = False) -> np.ndarray:
    """A profile turned about the z axis, facing out (or in, for a bore), (n, 3, 3)."""
    z, r = np.array(profile).T
    a = 2.0 * np.pi * (np.arange(sides + 1) % sides) / sides
    p = np.stack([r[:, None] * np.cos(a), r[:, None] * np.sin(a), np.broadcast_to(z[:, None], (len(z), len(a)))], axis=2)
    q00, q10, q11, q01 = p[:-1, :-1], p[1:, :-1], p[1:, 1:], p[:-1, 1:]
    faces = np.concatenate([np.stack([q00, q01, q11], axis=2).reshape(-1, 3, 3), np.stack([q00, q11, q10], axis=2).reshape(-1, 3, 3)])
    area = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    faces = faces[np.sqrt((area * area).sum(axis=1)) > 1e-6]
    return faces[:, ::-1] if inward else faces


def barrel(b: Barrel) -> tuple[np.ndarray, np.ndarray]:
    """A barrel's outside and the inside of its bore."""
    at = np.array([b.x, b.y, b.z])
    return turned(b.profile, b.sides) + at, (turned(b.bore, b.sides, True) + at if b.bore else np.zeros((0, 3, 3)))


__all__ = ["BARRELS", "LASER", "Barrel", "barrel", "points_on", "turned"]

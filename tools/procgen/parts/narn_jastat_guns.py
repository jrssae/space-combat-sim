"""The Jastat station's ten small gun mounts, one over and one under each blade, on the deck between the tubes.

A mount is a model of its own that turns and tilts (``capital_gun_rigs.py``), after the source model's: a flared drum with a low dome and two
barrels standing at one edge of it, which point straight out of the blade at rest. The hull holds only the ring it stands on (``ring``). The
mount's frame: x to its right, y out of the hull, z aft along its barrels, its origin where its turning axis meets its seat.
"""

from __future__ import annotations

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import grid_turret_kit as kit
from . import narn_jastat_source as source
from .ea_warlock_kit import Kit, _mesh, lathe, pipe, place, slab
from .narn_jastat_blade import DECK_Y, GUN_FOOT_M, GUN_OUT, GUN_SEAT_M

CANNON = "narn_twin_particle"
TURRET_ID, RIG_VERSION = "narn_jastat_turret", 1
UP, AHEAD = np.array([0.0, 1.0, 0.0]), np.array([0.0, 0.0, -1.0])
PIN = (0.0, 7.4, -11.6)  # the axis the barrels tilt on
BARREL_X, BARREL_M, BORE_M = 4.3, 17.7, 0.75  # a barrel's distance from the middle, how far it reaches over the pin, its bore's radius
TILT_DEG, REST_DEG = (-6.0, 90.0), 90.0  # any lower and the barrels would sweep the pipes and boxes round the mount
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it
DRUM = ((0.15, 11.2), (1.8, 11.6), (3.4, 13.6), (4.4, 13.6), (5.0, 10.6), (8.2, 10.2))  # (height, radius)
DOME = ((8.2, 10.2), (9.9, 7.8), (10.8, 4.2), (11.0, 0.0))


def seat(side: float) -> np.ndarray:
    """Where a mount's turning axis meets its seat, over (``side`` 1) or under the blade ahead."""
    return np.array([0.0, side * (DECK_Y + GUN_SEAT_M), -GUN_OUT])


def points(blade: int, name: str) -> list[cp.Hardpoint]:
    """The two seats of blade ``blade``, called ``name``."""
    turn, out = source.turn(blade), []
    for level, side in (("over", 1.0), ("under", -1.0)):
        out.append(cp.Hardpoint(f"seat_gun_{name}_{level}", cp.SEAT, turn @ seat(side), turn @ AHEAD, np.array([0.0, side, 0.0])))
    return out


def _housing() -> Kit:
    """What turns: the drum, its dome, the two cheeks that hold the pin, and what serves the guns behind."""
    out = Kit()
    middle = place((0.0, 0.0, 0.0), UP, AHEAD)
    out.add(lathe(middle, [(DRUM[0][0], 0.0), *DRUM], 20, "hull"), lathe(middle, DOME, 20, "hull_dark"))
    for x in (-BARREL_X - 2.7, 0.0, BARREL_X + 2.7):
        out.add(slab(place((x, 4.2, -11.0), UP, AHEAD), 6.4, 1.5, 5.4, "fitting", bevel=1.2, foot=True))
    out.add(pipe([(-8.0, PIN[1], PIN[2]), (8.0, PIN[1], PIN[2])], 0.9, "steel_bright", 8, ends=True))
    out.add(slab(place((0.0, 9.6, 3.4), UP, AHEAD), 5.0, 8.0, 2.6, "machine", bevel=0.8))
    for x in (-6.0, 6.0):  # feeds from the back up to the breeches
        out.add(pipe([(x, 4.0, 9.4), (x, 9.6, 7.6), (0.9 * x, 11.0, -1.0), (0.8 * x, 6.8, -7.6)], 0.8, "core_steel", 6))
    for deg in range(20, 360, 40):
        way = np.array([np.sin(np.radians(deg)), 0.0, np.cos(np.radians(deg))])
        out.add(slab(place(way * 13.2 + 3.9 * UP, way, UP), 0.7, 3.2, 0.9, "fitting"))
    return out


def _barrels() -> Kit:
    """What tilts, about the pin: two barrels in sleeves on one breech."""
    out = Kit()
    out.add(slab(place((0.0, -1.3, 0.4), UP, AHEAD), 3.6, 2.0 * BARREL_X - 3.6, 2.6, "fitting", bevel=0.4, foot=True))
    for x in (-BARREL_X, BARREL_X):
        axis = place((x, 0.0, 0.0), AHEAD, UP)
        out.add(lathe(axis, [(-2.0, 0.0), (-2.0, 1.5), (3.6, 1.7), (4.4, 1.25), (9.6, 1.25), (9.6, 1.55), (10.8, 1.55), (10.8, 1.15), (BARREL_M - 2.4, 1.05), (BARREL_M - 2.4, 1.4), (BARREL_M, 1.4), (BARREL_M, BORE_M)], 12, "core_steel"),
                lathe(axis, [(BARREL_M, BORE_M), (BARREL_M - 2.6, BORE_M), (BARREL_M - 2.6, 0.0)], 12, "trench"))  # fmt: skip
    return out


def muzzles() -> tuple[tuple[float, float, float], ...]:
    """The muzzles in the tilting frame, whose origin is the pin."""
    return tuple((x, 0.0, -BARREL_M) for x in (-BARREL_X, BARREL_X))


def rig(style: Style) -> kit.Rig:
    """The mount's model: the drum turns, the barrels tilt too."""
    drawn = [_mesh([shape for shape, _ in k.shapes], style) for k in (_housing(), _barrels())]
    yaw = kit.Node(kit.YAW, (("housing", drawn[0]),))
    pitch = kit.Node(kit.PITCH, (("barrels", drawn[1].transformed(np.eye(3), PIN)),), kit.YAW, PIN)
    return kit.Rig(TURRET_ID, RIG_VERSION, (yaw, pitch), PIN, muzzles(), volley=2, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=BORE_M, atlas_px=1024, panel_m=3.0,
                   extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The mount's collision by piece: each barrel about the pin, and the drum with its dome."""
    turn = 2.0 * np.pi * np.arange(10) / 10
    tubes = tuple(col.hull(f"barrel_{k}", np.array([(x + 1.5 * np.cos(a), 1.5 * np.sin(a), w) for a in turn for w in (z + MUZZLE_CLEAR_M, 2.0)])) for k, (x, _, z) in enumerate(muzzles()))
    drum = np.array([(r * np.cos(a), h, r * np.sin(a)) for h, r in (*DRUM, *DOME) for a in turn])
    return {rigs.TILTING: tubes, rigs.TURNING: (col.hull("housing", drum, 32, strict=False),)}


__all__ = ["BARREL_M", "CANNON", "GUN_FOOT_M", "PIN", "REST_DEG", "TILT_DEG", "TURRET_ID", "muzzles", "points", "rig", "seat", "shapes"]

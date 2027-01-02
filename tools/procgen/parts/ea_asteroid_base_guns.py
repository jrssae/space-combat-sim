"""The asteroid base's guns. Both forms carry their turrets where the print model has guns: two on the roof of the top tower and, on the
military form, two on the face of the tower ahead, each pair a few meters apart from the model's so that they turn clear of each other. The
model has none below, where the rock hides whoever comes from under it, so both forms have two more under the keel, on tall plinths that
lift them clear of the rock round them and reach up through it to the shuttle bay's frame, which they break off with.

* **military:** the Omega's turret (``ea_omega_turret.py``), its own parts at a little over a quarter of their size.
* **colony:** the freighters' light turret (``turret.py``), the Saturn's and the Skylark's.

Each is a model of its own that turns and tilts (``capital_gun_rigs.py``); the hull carries only the plinth under it. A turret's frame: x to its
right, y out of the hull, z aft along its barrels, its origin where its turning axis meets its seat.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh, lathe, rotation_x
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import ea_omega_gunworks as gw
from . import ea_omega_turret as omega
from . import grid_turret_kit as kit
from .turret import TurretSpec, turret_pieces

BASE_TURRET, COLONY_TURRET, RIG_VERSION = "ea_asteroid_base_turret", "ea_asteroid_colony_turret", 1
BASE_GUN, COLONY_GUN = "ea_pulse_medium", "civil_turret_light"
SHARE = 0.27  # of the Omega's turret, which is 28 m wide
AXIS = np.array([omega.RING_XZ[0], 67.3, omega.RING_XZ[1]])  # the drawn turret's turning axis, at the foot of its ring
CIVIL = TurretSpec().scaled(1.5)
PLINTH_M, PLINTH_R = 0.5, {True: 4.7, False: 3.1}
TILT_DEG = {True: (-5.0, 80.0), False: (-5.0, 80.0)}
MUZZLE_CLEAR_M = 0.4  # a barrel's collision ends this short of its muzzle, so a shot starts outside it


@dataclass(frozen=True)
class Seat:
    """Where a turret stands: its place on the hull, the way out of the hull, and the way its barrels rest."""

    name: str
    at: tuple[float, float, float]
    up: tuple[float, float, float]
    ahead: tuple[float, float, float]
    section: str
    deep: float = 1.0  # how far its plinth reaches into the hull, m


ROOF = tuple(Seat(f"top_{word}", (10.0 + x, 68.35, -14.5), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), "command") for word, x in (("port", -6.3), ("starboard", 6.3)))
FACE = tuple(Seat(f"fore_{word}", (10.0 + x, 24.6, -61.6), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), "tower_fore") for word, x in (("port", -6.3), ("starboard", 6.3)))
KEEL = tuple(Seat(f"keel_{word}", (x, -84.2, -14.0), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0), "shuttle_bay", 18.6) for word, x in (("port", -19.0), ("starboard", 17.0)))


def seats(military: bool) -> tuple[Seat, ...]:
    return (*ROOF, *FACE, *KEEL) if military else (*ROOF, *KEEL)


def _sized(points: np.ndarray) -> np.ndarray:
    return (np.asarray(points, dtype=float) - AXIS) * SHARE


PIN = {True: tuple(float(v) for v in _sized(np.array([AXIS[0], *omega.TRUNNION]))), False: (0.0, CIVIL.trunnion_height, 0.0)}


def muzzles(military: bool) -> tuple[tuple[float, float, float], ...]:
    """The muzzles in the tilting frame, whose origin is the pin: the Omega's heavy barrel, or the light turret's two."""
    if military:
        return (tuple(float(v) for v in _sized(np.array([*omega.HEAVY, 401.5])) - PIN[True]),)
    return tuple((x, y - CIVIL.trunnion_height, z) for x, y, z in CIVIL.muzzles)


def _omega_mesh(pieces: list, style: Style) -> Mesh:
    made = gw.mesh(pieces, style)
    return made.transformed(SHARE * np.eye(3), tuple(-SHARE * AXIS))


def rig(military: bool, style: Style) -> kit.Rig:
    """A form's turret: the house turns, the barrels tilt too."""
    if military:
        yoke = [p for p in omega.yoke() if not _is_lip(p)]
        turning = [("house", _omega_mesh([*omega.ring(), *yoke], style))]
        tilting = [("barrels", _omega_mesh([*omega.heavy_barrel(), *omega.thin_barrel()], style))]
    else:
        parts = {name: mesh for name, mesh, _ in turret_pieces(CIVIL, style)}
        turning = [(name, parts[name]) for name in ("base", "dome")]
        tilting = [(name, parts[name]) for name in ("mantlet", "barrel_l", "barrel_r")]
    low, high = TILT_DEG[military]
    points = muzzles(military)
    return kit.Rig(BASE_TURRET if military else COLONY_TURRET, RIG_VERSION, (kit.Node(kit.YAW, tuple(turning)), kit.Node(kit.PITCH, tuple(tilting), kit.YAW, PIN[military])),
                   PIN[military], points, volley=len(points), deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=0.6 if military else 0.2, atlas_px=512,
                   panel_m=2.0, extra={"min_elevation_deg": low, "max_elevation_deg": high})  # fmt: skip


def _is_lip(piece: tuple) -> bool:
    """The strip across the front of the yoke, which the barrels would sink into as they dip."""
    tris = np.asarray(piece[0]).reshape(-1, 3)
    return bool(abs(tris[:, 2].min() - 408.7) < 1e-6 and abs(tris[:, 1].max() - 80.3) < 1e-6)


def _tube(name: str, muzzle: tuple[float, float, float], radius: float, back: float) -> col.Shape:
    turn = 2.0 * np.pi * np.arange(8) / 8
    x, y, z = muzzle
    return col.hull(name, np.array([(x + radius * np.cos(a), y + radius * np.sin(a), w) for a in turn for w in (z + MUZZLE_CLEAR_M, back)]))


def rig_shapes(military: bool) -> dict[str, tuple[col.Shape, ...]]:
    """A turret's collision by piece: each barrel about the pin, and the house. A barrel's reaches back over the pin, where its line of fire starts."""
    if not military:
        r, h = 0.5 * CIVIL.dome_diameter, CIVIL.base_height
        house = col.hull("house", np.array(
            [(q * np.cos(a), y, q * np.sin(a)) for a in 2.0 * np.pi * np.arange(8) / 8 for q, y in ((0.5 * CIVIL.base_diameter, 0.0), (0.5 * CIVIL.base_diameter, h), (0.7 * r, h + 0.72 * CIVIL.dome_height))]))
        return {rigs.TILTING: tuple(_tube(f"barrel_{k}", m, 1.4 * CIVIL.barrel_radius, 0.5) for k, m in enumerate(muzzles(False))), rigs.TURNING: (house,)}
    turning = (*omega.shapes("house", omega.PIVOT, 1.0, 1.0), omega.yoke_shape("house"))
    return {rigs.TILTING: (_tube("barrel", muzzles(True)[0], 6.0 * SHARE, 1.0),), rigs.TURNING: tuple(col.hull(f"house_{k}", _sized(s.points)) for k, s in enumerate(turning))}


def plinths(military: bool, style: Style) -> list[cp.Module]:
    """What stands still under each turret, with its mount."""
    radius, weapon = PLINTH_R[military], BASE_GUN if military else COLONY_GUN
    low, high = TILT_DEG[military]
    paint = style.material("casing_dark" if military else "bay_rib")
    points = muzzles(military)
    out = []
    for seat in seats(military):
        basis = cp.mount_basis(seat.up, seat.ahead)
        profile = [(-seat.deep, radius), (PLINTH_M - 0.12, radius), (PLINTH_M, radius - 0.12), (PLINTH_M, 0.0)]
        ring = lathe(profile, 24, paint, creases=(1, 2)).transformed(rotation_x(-0.5 * np.pi))
        top = tuple(float(v) for v in np.asarray(seat.at) + PLINTH_M * np.asarray(seat.up))
        arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [low, high]}
        params = {"weapon": weapon, "barrels": len(points), "traverse_deg": 180.0, "elevation_deg": [low, high], "rig": BASE_TURRET if military else COLONY_TURRET,
                  "rig_up": list(seat.up), "arc": arc, "barrel_m": round(-points[0][2] - PIN[military][2], 3)}
        turn = 2.0 * np.pi * np.arange(10) / 10
        shape = col.hull(f"plinth_{seat.name}", np.array([(radius * np.cos(a), y, radius * np.sin(a)) for a in turn for y in (-seat.deep, PLINTH_M - 0.05)]) @ basis.T + seat.at)
        mounts = [cp.Hardpoint(f"gun_{seat.name}", cp.TURRET, top, seat.ahead, seat.up, params), cp.Hardpoint(f"seat_{seat.name}", cp.SEAT, top, seat.ahead, seat.up)]
        out.append(cp.module(f"plinth_{seat.name}", ring.transformed(basis, seat.at), [shape], mounts, skin=cp.SKIN_NONE).in_section(seat.section).on_side(cp.LONE))
    return out


__all__ = ["BASE_GUN", "BASE_TURRET", "COLONY_GUN", "COLONY_TURRET", "PIN", "SHARE", "TILT_DEG", "Seat", "muzzles", "plinths", "rig", "rig_shapes", "seats"]

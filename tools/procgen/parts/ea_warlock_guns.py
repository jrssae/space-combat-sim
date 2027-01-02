"""The Warlock's guns: its 36 turrets, the two particle cannons in the big drums over the launch bay and the torpedo pods' tubes.

**Turrets.** Twelve big twin turrets and twenty-four small ones, each on the source model's own seat
(``parts/ea_warlock_data/seats.json``), drawn in ``parts/ea_warlock_turrets.py``: the house turns all the way round on its ring and the
barrels tilt on a trunnion in its slots. A small turret has its barrel on its right or on its left (``hand``), as the model has it seat by
seat, so it comes as two models.

The weapons are the approved gun plan's (docs/milestones/m10/T24.md): railguns and medium plasma on the big ones, interceptors and
small particle cannons on the small ones.

A turret's own frame: x to its right, y out of the hull, z aft along its barrels, its origin where its turning axis meets its underside.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..core.geometry import Mesh
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import ea_warlock_fore as fore
from . import ea_warlock_source as source
from . import ea_warlock_turrets as turrets
from . import grid_turret_kit as kit
from .ea_warlock_kit import _mesh

BIG, SMALL = source.BIG, source.SMALL
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
RIG_VERSION = 2
RAILGUN, PLASMA, INTERCEPTOR, CANNON, HEAVY, TORPEDO = "ea_railgun", "ea_plasma_medium", "ea_interceptor", "ea_particle_cannon_light", "ea_particle_cannon_heavy", "ea_torpedo"
WEAPON = {
    **dict.fromkeys(("T1", "T2", "T3", "T4", "T9", "T10"), RAILGUN),
    **dict.fromkeys(("T5", "T6", "T7", "T8", "R1", "R2"), PLASMA),
    **dict.fromkeys(("S1", "S4", "S6", "S8", "S10", "S11", "S12", "S14", "S16", "S18", "S20", "S24"), INTERCEPTOR),
    **dict.fromkeys(("S2", "S3", "S5", "S7", "S9", "S13", "S15", "S17", "S19", "S21", "S22", "S23"), CANNON),
}
MOUNT_WORD = {RAILGUN: "railgun", PLASMA: "plasma", INTERCEPTOR: "interceptor", CANNON: "cannon"}
TILT_DEG = (-10.0, 80.0)  # how far the barrels dip and rise; the hull stops them sooner at some bearings (the mount's ``floor_deg``)
ARCS_FILE = Path(__file__).with_name("ea_warlock_data") / "arcs.json"  # each turret's floor by bearing, written by tools/refview/ea_warlock_arcs.py
FORE_M = {BIG: 30.0, SMALL: 5.0}  # how much of a barrel behind its muzzle stands clear of the house
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it
# The two particle cannons are the big drums side by side over the launch bay: where each beam starts, just outside the drum's round mouth,
# and how wide that mouth is. The long barrel over the bow and the boom under it fire nothing.
DRUM_MOUTH_Z, DRUM_MOUTH_M = fore.SHIELD_Z - fore.DRUM[-1][0] * fore.BIG_DRUM[0], 2.0 * fore.DRUM[-2][1] * fore.BIG_DRUM[1]
# The torpedo pods' six tubes a side: their mouths' z, the tubes' x to starboard and y, and a mouth's width.
POD_FACE_Z, POD_TUBE_X, POD_TUBE_Y, POD_TUBE_M = fore.TUBE_MOUTH_Z, fore.TUBE_X, fore.TUBE_Y, 2.0 * fore.TUBE_M


def asset_id(kind: str, hand: int = 1) -> str:
    return "ea_warlock_big_turret" if kind == BIG else f"ea_warlock_small_turret_{'r' if hand > 0 else 'l'}"


def pin(kind: str) -> tuple[float, float, float]:
    g = turrets.GUNS[kind]
    return (0.0, g.pin_y, g.pin_z)


def muzzles(kind: str, hand: int = 1) -> tuple[tuple[float, float, float], ...]:
    """The muzzles in the tilting frame, whose origin is the pin."""
    g = turrets.GUNS[kind]
    return tuple((hand * x, 0.0, g.muzzle_z - g.pin_z) for x in g.axes)


def reach(kind: str) -> float:
    """From the turning axis to the muzzles, m."""
    return -turrets.GUNS[kind].muzzle_z


def _drawn(shapes: list, style: Style) -> Mesh:
    return _mesh([shape for shape, _ in shapes], style)


def rig(kind: str, style: Style, hand: int = 1) -> kit.Rig:
    """A kind's model: the house turns, the barrels tilt too."""
    g = turrets.GUNS[kind]
    yaw = kit.Node(kit.YAW, (("housing", _drawn(turrets.house(kind, hand).shapes, style)),))
    barrels = _drawn(turrets.barrels(kind, hand).shapes, style).transformed(np.eye(3), pin(kind))
    pitch = kit.Node(kit.PITCH, (("barrels", barrels),), kit.YAW, pin(kind))
    return kit.Rig(asset_id(kind, hand), RIG_VERSION, (yaw, pitch), pin(kind), muzzles(kind, hand), volley=len(g.axes), deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0,
                   muzzle_radius_m=g.bore, atlas_px=1024, panel_m=4.0, extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def _tube(name: str, x: float, y: float, z: tuple[float, float], radius: float, sides: int = 10) -> col.Shape:
    turn = 2.0 * np.pi * np.arange(sides) / sides
    return col.hull(name, np.array([(x + radius * np.cos(a), y + radius * np.sin(a), w) for a in turn for w in z]))


def shapes(kind: str, hand: int = 1) -> dict[str, tuple[col.Shape, ...]]:
    """A kind's collision by piece: each barrel about the pin, and the house."""
    tubes = tuple(_tube(f"barrel_{k}", x, 0.0, (z + MUZZLE_CLEAR_M, 0.0), turrets.GUNS[kind].radius) for k, (x, _, z) in enumerate(muzzles(kind, hand)))
    house = np.concatenate([shape.tris.reshape(-1, 3) for shape, _ in turrets.house(kind, hand).shapes])
    return {rigs.TILTING: tubes, rigs.TURNING: (col.hull("housing", house, 32, strict=False),)}


def mount_name(seat: dict) -> str:
    return f"{MOUNT_WORD[WEAPON[seat['name']]]}_{seat['name'].lower()}"


def _way(deg: float) -> tuple[float, float, float]:
    a = np.radians(deg)
    return (float(np.sin(a)), 0.0, float(-np.cos(a)))


def bearing(seat: dict) -> float:
    """Where a seat's turret rests as its mount's own bearing: from dead ahead, positive toward the side away from the ship's middle."""
    x = float(seat["pivot"][0])
    out = float(np.sign(x)) if abs(x) > 1e-3 else float(seat["side"])
    turn = out * float(seat["rest_deg"])
    return turn - 360.0 if turn > 180.0 else turn + 360.0 if turn <= -180.0 else turn


@functools.lru_cache(maxsize=1)
def floors() -> dict[str, list[list[float]]]:
    """How low each turret may dip by its bearing, ``[bearing, lowest tilt]`` points: the turrets the hull stands in the way of."""
    return json.loads(ARCS_FILE.read_text(encoding="utf-8"))["floor_deg"]


def turret_points() -> list[cp.Hardpoint]:
    """Every turret's mount and the seat it stands on. A mount faces the way its turret rests and turns all the way round from there."""
    out = []
    for seat in source.seats():
        kind, weapon = seat["kind"], WEAPON[seat["name"]]
        name, at, up, way = mount_name(seat), tuple(seat["pivot"]), (0.0, float(seat["side"]), 0.0), _way(seat["rest_deg"])
        arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": bearing(seat), "tilt_deg": list(TILT_DEG)}
        if name in floors():
            arc["floor_deg"] = floors()[name]
            low = float(np.interp(arc["rest_deg"], *zip(*floors()[name], strict=True)))
            if low > 0.0:  # the hull stands higher than level barrels where it rests
                arc["rest_tilt_deg"] = low
        params = {"weapon": weapon, "barrels": len(turrets.GUNS[kind].axes), "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": asset_id(kind, seat.get("hand", 1)),
                  "rig_up": list(up), "arc": arc, "barrel_m": round(reach(kind), 3)}  # fmt: skip
        out += [cp.Hardpoint(name, cp.INTERCEPTOR if weapon == INTERCEPTOR else cp.TURRET, at, way, up, params), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, way, up)]
    return out


def fixed_points() -> list[cp.Hardpoint]:
    """The two particle cannons, locked ahead, and the pods' torpedo tubes, each tube with its own mouth, the outermost first."""
    sides = (("r", 1.0), ("l", -1.0))
    x, y = fore.BIG_DRUM_XY
    out = [crossing.locked_ahead(cp.Hardpoint(f"particle_{side}", cp.BEAM, (sign * x, y, DRUM_MOUTH_Z - 0.5), AHEAD, UP, {"weapon": HEAVY, "aperture_m": round(DRUM_MOUTH_M, 2)})) for side, sign in sides]
    for side, sign in sides:
        at = (sign * POD_TUBE_X[1], 0.5 * sum(POD_TUBE_Y), POD_FACE_Z)
        mouths = [(sign * tx, ty, POD_FACE_Z) for ty in POD_TUBE_Y for tx in reversed(POD_TUBE_X)]
        params = {"weapon": TORPEDO, "cells": [3, 2], "cell_m": POD_TUBE_M, "arc_deg": 60.0, "tube_mouths": mouths, "round_rig": ROUND_RIG}
        out.append(cp.Hardpoint(f"torpedoes_{side}", cp.MISSILE, at, AHEAD, UP, params))
    return out


ROUND_RIG, ROUND_VERSION = "ea_warlock_torpedo", 2  # what shows in a loaded tube, one model for all twelve


def round_rig(style: Style) -> kit.Rig:
    """The head of a torpedo as it shows in its tube, the model's origin in the tube's mouth. The game draws one in each loaded tube."""
    drawn = Mesh.concatenate([_mesh([shape], style) for shape in fore.torpedo_head()])
    return kit.Rig(ROUND_RIG, ROUND_VERSION, (kit.Node(kit.YAW, (("head", drawn),)),), (0.0, 0.0, 0.0), ((0.0, 0.0, 0.0),), volley=1, deploy_s=0.0, atlas_px=256, panel_m=4.0)


def at_rest(style: Style) -> list[tuple[str, Mesh]]:
    """Every turret as it stands at rest on the ship, for pictures and scores."""
    out = []
    models: dict[tuple[str, int], Mesh] = {}
    for seat in source.seats():
        key = (seat["kind"], seat.get("hand", 1))
        if key not in models:
            models[key] = Mesh.concatenate([m for n in rig(*key[:1], style, key[1]).nodes for _, m in n.meshes])
        up, way = (0.0, float(seat["side"]), 0.0), _way(seat["rest_deg"])
        out.append((mount_name(seat), models[key].transformed(cp.mount_basis(up, way), seat["pivot"])))
    return out


__all__ = ["ARCS_FILE", "BIG", "RIG_VERSION", "ROUND_RIG", "SMALL", "WEAPON", "asset_id", "at_rest", "bearing", "fixed_points", "floors", "mount_name", "muzzles", "pin", "reach", "rig", "round_rig", "shapes",
           "turret_points"]

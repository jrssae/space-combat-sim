"""The EA Aegis platform's weapons: the heavy particle cannon fixed in its axis, three medium plasma turrets on the shoulder, and the two
missile pods, which turn all the way round on their studs.

The turrets and the pods are models of their own (``capital_gun_rigs.py``). Such a model's frame: x to its right, y out along the axis it turns
about, z aft along its barrels or tubes, its origin where it stands on its seat. They are drawn in the kit's units about that origin
(``ea_aegis_solids.AboutPin``: x to the left, y up, z ahead) and come out in meters.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import ea_aegis_hull as hull
from . import grid_turret_kit as kit
from .centauri_primus_hull import mesh_of
from .ea_aegis_solids import UNIT_M, AboutPin, place, polar, turn, way

HEAVY, PLASMA, TORPEDO = "ea_particle_cannon_heavy", "ea_plasma_medium", "ea_torpedo"
TURRET_ID, POD_ID, RIG_VERSION = "ea_aegis_turret", "ea_aegis_pod", 1
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
CANNON_WIDE_M = 9.0  # the beam's width at the mouth, as the Warlock's upper cannon
# --- a plasma turret ---
PIN_UP, MUZZLE, BARREL = 1.75, 7.6, 0.72  # the ball's middle over the seat, the muzzle ahead of it, and the barrel's half width there
TILT_DEG = (-10.0, 85.0)
REST_TILT_DEG = 52.0  # the show's: the barrels lean out from the big gun
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it
# --- a missile pod ---
POD_LONG, POD_HALF = 19.84, 10.9  # out along its stud, and half its width the other two ways
CHAMFER, LIP, SUNK = 0.7, 1.35, 1.5  # its edges' bevel, the rim round the tubes' bay and how deep the bay is
TUBES_X, TUBES_Y, TUBE_R = (-6.98, -4.18, -1.39, 1.39, 4.18, 6.98), (0.24, 2.56, 4.88, 7.2), 0.91  # along the stud from the pod's middle, and across
WORKING = ((-4.18, 4.88), (4.18, 2.56))  # the two tubes of each pod that fire; the others are its store
LAUNCH_DEG = 60.0  # a torpedo leaves within this of its tube's way, as on the Warlock
TURN_DEG_S = 30.0  # how fast a pod turns on its stud
POD_SEEN_RAD = 0.0005  # it is drawn until it spans less than this: the hull's far meshes leave the pods to it
SLATS = 26
SEED = 5


@functools.lru_cache(maxsize=1)
def turret_house() -> AboutPin:
    """What only turns: the round base and the two cheeks that hold the ball."""
    s = AboutPin()
    s.turned_bands([(2.05, 0.0, "gun_dark"), (2.05, 0.55, "gun_dark"), (1.7, 0.8, "gun_dark")], 24, axis=UP, ends=("gun_dark", "gun_dark"))
    for side in (1.0, -1.0):
        cut = [(-1.35, 0.4), (1.35, 0.4), (1.1, 2.2), (0.5, 2.75), (-0.5, 2.75), (-1.1, 2.2)]
        s.loft([[(side * x, y, z) for z, y in cut] for x in (1.42, 1.95)], "gun_dark")
        s.turned_bands([(0.62, 1.9, "gun_metal"), (0.62, 2.1, "gun_metal"), (0.4, 2.16, "gun_metal")], 12, (0.0, PIN_UP, 0.0), (side, 0.0, 0.0), ends=("gun_metal", "gun_metal"))
    s.box((0.0, 1.2, -1.75), (1.2, 0.75, 0.55), "gun_dark")
    return s


@functools.lru_cache(maxsize=1)
def turret_barrel() -> AboutPin:
    """What tilts too, about the pin: the ball and its one barrel."""
    s = AboutPin()
    s.ball((0.0, 0.0, 0.0), 1.36, "gun_metal", 18)
    s.rod((-1.6, 0.0, 0.0), (1.6, 0.0, 0.0), 0.5, "gun_metal", 12)
    s.turned_bands([(1.0, 0.9, "gun_metal"), (0.95, 2.6, "gun_dark"), (0.72, 2.8, "gun_dark"), (0.64, 5.9, "gun_metal"), (0.92, 6.1, "gun_metal"), (0.95, 7.3, "gun_metal"), (0.8, MUZZLE, "gun_metal"),
                    (0.55, MUZZLE, "bore"), (0.45, 6.6, "bore")], 18, ends=("gun_dark", "bore"))  # fmt: skip
    s.box((0.0, 0.95, 1.9), (0.35, 0.3, 0.9), "gun_dark")
    return s


def _chamfered(z: float, by: float) -> list[tuple[float, float, float]]:
    """The pod's cut across its tubes, drawn in by ``by``: along the stud (y of its frame) and across (x)."""
    h, c = POD_HALF - by, CHAMFER
    lo, hi = by, POD_LONG - by
    return [(-h + c, lo, z), (h - c, lo, z), (h, lo + c, z), (h, hi - c, z), (h - c, hi, z), (-h + c, hi, z), (-h, hi - c, z), (-h, lo + c, z)]


@functools.lru_cache(maxsize=1)
def pod_box() -> AboutPin:
    """The pod: a big box, its rim, the plate the tubes stand in, and the slats beside them."""
    s = AboutPin()
    deck = POD_HALF - SUNK
    s.loft([_chamfered(-POD_HALF, CHAMFER), _chamfered(-POD_HALF + CHAMFER, 0.0), _chamfered(deck, 0.0)], "pod")
    s.roles[-1][np.abs(s.solids[-1].reshape(-1, 3, 3)[:, :, 2] + deck * UNIT_M).max(axis=1) < 1e-6] = "pod_deck"
    outer, inner, top = _chamfered(deck - 0.05, 0.02), _chamfered(deck - 0.05, LIP), POD_HALF - deck + 0.05
    for k in range(8):  # the rim, a bar along each of the eight sides
        a, b = k, (k + 1) % 8
        foot = np.array([outer[a], outer[b], inner[b], inner[a]])
        lid = np.array([_chamfered(0.0, 0.55)[a], _chamfered(0.0, 0.55)[b], _chamfered(0.0, LIP - 0.1)[b], _chamfered(0.0, LIP - 0.1)[a]]) * (1, 1, 0) + (0.0, 0.0, deck - 0.05 + top)
        s.loft([foot, lid], "pod_rim")
    rng = np.random.default_rng(SEED)
    row = np.linspace(-8.9, -1.6, SLATS // 2)
    for x in row:
        cut = float(rng.uniform(-3.5, 3.5))
        for lo, hi in ((-8.1, cut - 0.35), (cut + 0.35, 8.1)):
            if rng.uniform() < 0.82:
                s.box((x, 0.5 * POD_LONG + 0.5 * (lo + hi), deck + 0.12), (float(rng.uniform(0.12, 0.24)), 0.5 * (hi - lo), float(rng.uniform(0.2, 0.42))), "pod_slat" if rng.uniform() < 0.7 else "pod")
    return s


@functools.lru_cache(maxsize=1)
def pod_tubes() -> AboutPin:
    """The 24 tubes, four rows of six, standing in the bay."""
    s = AboutPin()
    deck = POD_HALF - SUNK
    for along in TUBES_X:
        for across in TUBES_Y:
            s.turned_bands([(TUBE_R, deck - 0.1, "tube"), (TUBE_R, deck + 1.3, "tube"), (0.68, deck + 1.3, "bore"), (0.6, deck + 0.35, "bore")], 14, (across, 0.5 * POD_LONG + along, 0.0),
                           ends=("tube", "bore"))  # fmt: skip
    return s


def _mesh(s: AboutPin, style: Style):  # noqa: ANN202
    return mesh_of(np.concatenate(s.soup), np.concatenate(s.roles), style)


def turret_rig(style: Style) -> kit.Rig:
    pin = (0.0, PIN_UP * UNIT_M, 0.0)
    turns = kit.Node(kit.YAW, (("house", _mesh(turret_house(), style)),))
    tilts = kit.Node(kit.PITCH, (("barrel", _mesh(turret_barrel(), style).transformed(np.eye(3), pin)),), kit.YAW, pin)
    return kit.Rig(TURRET_ID, RIG_VERSION, (turns, tilts), pin, ((0.0, 0.0, -MUZZLE * UNIT_M),), volley=1, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=BARREL * UNIT_M, atlas_px=512,
                   panel_m=4.0, extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def pod_muzzles() -> tuple[tuple[float, float, float], ...]:
    """The mouths of the tubes that fire, meters, about the pod's origin."""
    return tuple((-across * UNIT_M, (0.5 * POD_LONG + along) * UNIT_M, -POD_HALF * UNIT_M) for along, across in WORKING)


def pod_rig(style: Style) -> kit.Rig:
    """A pod's model: it turns on its stud and never tilts, so its tubes are the tilting node only in name."""
    turns = kit.Node(kit.YAW, (("pod", _mesh(pod_box(), style)),))
    tubes = kit.Node(kit.PITCH, (("tubes", _mesh(pod_tubes(), style)),), kit.YAW)
    return kit.Rig(POD_ID, RIG_VERSION, (turns, tubes), (0.0, 0.0, 0.0), pod_muzzles(), volley=1, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=TUBE_R * UNIT_M, atlas_px=1024, panel_m=4.0,
                   extra={"min_elevation_deg": 0.0, "max_elevation_deg": 0.0, "seen_rad": POD_SEEN_RAD})  # fmt: skip


def _points_of(s: AboutPin) -> np.ndarray:
    return s.shells().reshape(-1, 3)


def turret_shapes() -> dict[str, tuple[col.Shape, ...]]:
    a = 2.0 * np.pi * np.arange(10) / 10
    r, tip = 0.95 * UNIT_M, -MUZZLE * UNIT_M + MUZZLE_CLEAR_M
    barrel = np.array([(r * np.cos(q), r * np.sin(q), z) for q in a for z in (tip, 1.36 * UNIT_M)])
    return {rigs.TILTING: (col.hull("barrel", barrel),), rigs.TURNING: (col.hull("house", _points_of(turret_house()), 32, strict=False),)}


def pod_shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The whole box turns; the tubes' own shape is a slab inside it, clear of their mouths."""
    box = np.concatenate([np.array(_chamfered(z, b)) for z, b in ((-POD_HALF, CHAMFER), (-POD_HALF + CHAMFER, 0.0), (POD_HALF - 0.45, 0.0))]) * (-UNIT_M, UNIT_M, -UNIT_M)
    long, wide = (TUBES_X[-1] - TUBES_X[0] + 1.8) * UNIT_M, (TUBES_Y[-1] - TUBES_Y[0] + 1.8) * UNIT_M
    middle = (-0.5 * (TUBES_Y[0] + TUBES_Y[-1]) * UNIT_M, 0.5 * POD_LONG * UNIT_M, -(POD_HALF - 1.6) * UNIT_M)
    return {rigs.TILTING: (col.box("tubes", middle, (wide, long, 2.0 * UNIT_M)),), rigs.TURNING: (col.hull("pod", box),)}


# --- where they stand on the hull ---
def _named(bearing: float) -> str:
    return {0.0: "plasma_1", 120.0: "plasma_2", -120.0: "plasma_3"}[bearing]


# How low a turret may dip by its bearing (0 straight out from the gun): the barrel stands inward, the pods and the collar's edge below the rest.
# A test flies a shot along each of these.
FLOOR_DEG = ((-180.0, 72.0), (-168.0, 72.0), (-160.0, 60.0), (-150.0, 26.0), (-140.0, 4.0), (-125.0, -2.0), (125.0, -2.0), (140.0, 4.0), (150.0, 26.0), (160.0, 60.0), (168.0, 72.0), (180.0, 72.0))


def turret_points() -> list[cp.Hardpoint]:
    """The three plasma turrets on the shoulder, turning about the way the big gun looks and resting straight out from it."""
    out = []
    for bearing in hull.TURRETS:
        at = tuple(float(v) for v in place(polar(hull.TURRET_R, bearing, hull.SEAT_Z)))
        d = way(bearing)
        ahead = (-float(d[0]), float(d[1]), 0.0)
        arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(TILT_DEG), "rest_tilt_deg": REST_TILT_DEG, "floor_deg": [list(p) for p in FLOOR_DEG]}
        params = {"weapon": PLASMA, "barrels": 1, "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": TURRET_ID, "rig_up": list(AHEAD), "arc": arc, "barrel_m": round(MUZZLE * UNIT_M, 3)}
        name = _named(bearing)
        out += [cp.Hardpoint(name, cp.TURRET, at, ahead, AHEAD, params), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, ahead, AHEAD)]
    return out


def cannon_point() -> cp.Hardpoint:
    """The big gun's beam, from just outside its mouth, locked ahead."""
    at = tuple(float(v) for v in place((0.0, 0.0, hull.MOUTH_Z + 0.3)))
    return crossing.locked_ahead(cp.Hardpoint("cannon", cp.BEAM, at, AHEAD, UP, {"weapon": HEAVY, "aperture_m": CANNON_WIDE_M}))


def pod_points(side: str) -> list[cp.Hardpoint]:
    """A pod's launcher: it turns all the way round its stud, and a round leaves once its tubes look at the target."""
    sign = 1.0 if side == "port" else -1.0  # the kit's +x is to port
    at = tuple(float(v) for v in place((sign * hull.STUD_END, 0.0, hull.STUD_Z)))
    out_way = (-sign, 0.0, 0.0)
    arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [0.0, 0.0], "launch_deg": LAUNCH_DEG, "turn_deg_s": TURN_DEG_S}
    params = {"weapon": TORPEDO, "cells": [2, 1], "cell_m": round(2.0 * TUBE_R * UNIT_M, 3), "arc_deg": LAUNCH_DEG, "rig": POD_ID, "rig_up": list(out_way), "arc": arc, "barrel_m": round(POD_HALF * UNIT_M, 3)}
    name = f"torpedoes_{side}"
    return [cp.Hardpoint(name, cp.MISSILE, at, AHEAD, out_way, params), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, AHEAD, out_way)]


def at_rest(style: Style, pod_deg: float = 0.0) -> list[tuple[str, object]]:
    """Every turning part as it stands on the platform, for pictures and tests; the pods turned by ``pod_deg`` on their studs."""
    whole = lambda rig: [mesh for n in rig.nodes for _, mesh in n.meshes]  # noqa: E731
    out: list[tuple[str, object]] = []
    for h in [p for p in turret_points() if p.kind == cp.TURRET]:
        for k, mesh in enumerate(whole(turret_rig(style))):
            pin = np.array([0.0, PIN_UP * UNIT_M, 0.0])
            tilt = turn("x", REST_TILT_DEG) if k else np.eye(3)
            out.append((f"{h.name}_{k}", mesh.transformed(tilt, pin - tilt @ pin).transformed(cp.mount_basis(h.up, h.forward), h.position)))
    for side in ("port", "starboard"):
        h = pod_points(side)[0]
        for k, mesh in enumerate(whole(pod_rig(style))):
            out.append((f"{h.name}_{k}", mesh.transformed(turn("y", pod_deg)).transformed(cp.mount_basis(h.up, h.forward), h.position)))
    return out


__all__ = ["FLOOR_DEG", "HEAVY", "PIN_UP", "PLASMA", "POD_HALF", "POD_ID", "POD_LONG", "TILT_DEG", "TORPEDO", "TURRET_ID", "at_rest", "cannon_point", "pod_box", "pod_points", "pod_rig", "pod_shapes", "pod_tubes", "turret_barrel", "turret_house", "turret_points", "turret_rig", "turret_shapes"]

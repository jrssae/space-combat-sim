"""The Warlock's guns: its 36 turrets as the source model draws them, the two long bow cannons and the torpedo pods' tubes.

**Turrets.** Twelve big twin turrets and twenty-four small ones, each on the model's own seat (``parts/ea_warlock_data/seats.json``).
There is one model of each kind, cut off the source's welded shell (``parts/ea_warlock_source.turret``): the house turns all the way
round on its pedestal, and the barrels tilt on a pin inside the house. A barrel is the model's own from its muzzle to where it meets
the house's slope; from there a plain tube carries it on to the pin, so a raised barrel shows a whole round root, and the house is
closed behind it. The small turret's short pointed tube beside its barrel is its sight: it turns with the house and never fires. A small
turret has its barrel on its right or on its left (``hand``), as the model has it seat by seat, so it comes as two models.

The weapons are the approved gun plan's (docs/milestones/m10/T24.md): railguns and medium plasma on the big ones, interceptors and
small particle cannons on the small ones.

A turret's own frame: x to its right, y out of the hull, z aft along its barrels, its origin where its turning axis meets its underside.
"""

from __future__ import annotations

import functools
import json
from collections import deque
from pathlib import Path
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core import crossing, stl_clean
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from ..core.fbx import ear_clip
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import ea_warlock_source as source
from . import grid_turret_kit as kit

BIG, SMALL = source.BIG, source.SMALL
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
RIG_VERSION = 1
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
ON_BARREL_M = 0.06  # a corner this near a barrel's own radius is on it
FORE_M = {BIG: 30.0, SMALL: 5.0}  # how much of a barrel behind its muzzle stands clear of the house and the sight
PIN_BEHIND_M = 0.3  # the pin lies this far behind the last place a barrel meets the house
HOUSE_FACES = {BIG: 520, SMALL: 460}
BARREL_FACES = {BIG: 480, SMALL: 330}
CREASE_DEG = 40.0
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it
# The two bow cannons' mouths (the model's: the long thin barrel 23 m to starboard; the boom's framed mouth on the middle line, a funnel
# 26 m deep: its beam starts as near the slanted bottom as a shot can without touching it) and the
# torpedo pods' six tubes a side: their lids' z, the tubes' x to starboard and y, and a mouth's width.
BOW_CANNONS = {"cannon_upper": ((23.0, 34.0, 39.0), 6.0), "cannon_boom": ((0.0, -62.0, 24.0), 14.0)}
POD_FACE_Z, POD_TUBE_X, POD_TUBE_Y, POD_TUBE_M = 991.1, (163.0, 187.1, 210.9), (-48.9, -77.4), 15.0


class Split(NamedTuple):
    """One kind of turret taken apart: its house and each barrel as ``(vertices, faces)``, each barrel's axis (x, y), its radius and its
    muzzle's z, and where the pin lies along the barrels."""

    house: tuple[np.ndarray, np.ndarray]
    barrels: tuple[tuple[np.ndarray, np.ndarray], ...]
    axes: tuple[tuple[float, float], ...]
    radius: float
    bore: float
    muzzle_z: float
    pin_z: float


def _across(faces: np.ndarray, count: int) -> list[list[int]]:
    """Each face's neighbors across its edges."""
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    key = edges[:, 0].astype(np.int64) * count + edges[:, 1]
    order = np.argsort(key, kind="stable")
    same = key[order][1:] == key[order][:-1]
    out: list[list[int]] = [[] for _ in range(len(faces))]
    for a, b in zip((order[:-1][same] % len(faces)).tolist(), (order[1:][same] % len(faces)).tolist(), strict=True):
        out[a].append(b)
        out[b].append(a)
    return out


def _rims(faces: np.ndarray) -> list[list[int]]:
    from tools.refview.ea_warlock_measure import rim_loops  # noqa: PLC0415

    return rim_loops(faces)


def _filled(vertices: np.ndarray, loop: list[int]) -> np.ndarray:
    """Faces across a rim, turning as the rim does."""
    return np.asarray(loop, dtype=np.int64)[np.asarray(ear_clip(vertices[loop]), dtype=np.int64).reshape(-1, 3)]


@functools.lru_cache(maxsize=2)
def split(kind: str) -> Split:
    """A kind's turret as its house and its barrels: a barrel is what is reached from its muzzle across faces that lie wholly on its
    own round, which ends where it meets the house."""
    v, f = stl_clean.welded(source.turret(kind), 1e-3)
    muzzle_z = float(v[:, 2].min())

    def rings() -> list[np.ndarray]:
        ring = v[v[:, 2] < muzzle_z + 0.05]
        return [ring[ring[:, 0] > 0.0], ring[ring[:, 0] < 0.0]] if kind == BIG else [ring]

    axes = [(float(0.5 * (r[:, 0].min() + r[:, 0].max())), float(0.5 * (r[:, 1].min() + r[:, 1].max()))) for r in rings()]
    if kind == BIG:  # the pair is one shape mirrored: both axes as far off the middle
        off, height = 0.5 * (axes[0][0] - axes[1][0]), 0.5 * (axes[0][1] + axes[1][1])
        v = v - np.array([0.5 * (axes[0][0] + axes[1][0]), 0.0, 0.0])
        axes = [(off, height), (-off, height)]
    at_mouth = np.concatenate([hypot(r[:, 0] - x, r[:, 1] - y) for r, (x, y) in zip(rings(), axes, strict=True)])
    bore = float(at_mouth[at_mouth > 0.3 * at_mouth.max()].min())  # the mouth's inner rim; a corner in its middle is the bore's far end
    # A barrel's widest ring, read off its fore end, where nothing else of the turret is beside it.
    fore = v[v[:, 2] < muzzle_z + FORE_M[kind]]
    radius = float(np.min([hypot(fore[:, 0] - x, fore[:, 1] - y) for x, y in axes], axis=0).max())
    near = _across(f, len(v))
    taken = np.zeros(len(f), dtype=bool)
    barrels = []
    for x, y in axes:
        on = (hypot(v[:, 0] - x, v[:, 1] - y) < radius + ON_BARREL_M)[f].all(axis=1)
        seeds = np.flatnonzero(on & (v[f][:, :, 2].min(axis=1) < muzzle_z + 0.05))
        seen = np.zeros(len(f), dtype=bool)
        seen[seeds] = True
        queue = deque(seeds.tolist())
        while queue:
            for j in near[queue.popleft()]:
                if on[j] and not seen[j]:
                    seen[j] = True
                    queue.append(j)
        taken |= seen
        barrels.append(np.flatnonzero(seen))
    pin_z = max(float(v[np.unique(f[b])][:, 2].max()) for b in barrels) + PIN_BEHIND_M

    def piece(ids: np.ndarray, target: int) -> tuple[np.ndarray, np.ndarray]:
        used, index = np.unique(f[ids], return_inverse=True)
        return decimate(v[used], index.reshape(-1, 3), target)

    return Split(piece(np.flatnonzero(~taken), HOUSE_FACES[kind]), tuple(piece(b, BARREL_FACES[kind]) for b in barrels), tuple(axes), radius, bore,
                 muzzle_z, pin_z)


def _house(kind: str) -> np.ndarray:
    """The house's triangles, closed where the barrels left it."""
    v, f = split(kind).house
    return v[np.concatenate([f, *[_filled(v, loop)[:, ::-1] for loop in _rims(f)]])]


def _barrel(kind: str, k: int) -> np.ndarray:
    """A barrel's triangles: the model's, a plain tube from where it met the house back to the pin, and its end."""
    s = split(kind)
    v, f = s.barrels[k]
    out = [v[f]]
    for loop in _rims(f):
        rim = v[loop]
        back = rim.copy()
        back[:, 2] = s.pin_z
        a, b, a2, b2 = rim, np.roll(rim, -1, axis=0), back, np.roll(back, -1, axis=0)
        middle = np.broadcast_to(np.array([*s.axes[k], s.pin_z]), a.shape)
        out += [np.stack([b, a, a2], axis=1), np.stack([b, a2, b2], axis=1), np.stack([b2, a2, middle], axis=1)]
    tris = np.concatenate(out)
    area = np.sqrt((np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]) ** 2).sum(axis=1))
    return tris[area > 1e-6]


def _soup(tris: np.ndarray) -> np.ndarray:
    """Triangles with a normal at each corner."""
    return np.concatenate(skinned(tris, CREASE_DEG).corners(), axis=2)


def _mesh(soup: np.ndarray, roles: np.ndarray, s: Style) -> Mesh:
    from .centauri_primus_hull import mesh_of  # noqa: PLC0415

    return mesh_of(soup, roles, s)


def _barrel_roles(kind: str, k: int, soup: np.ndarray) -> np.ndarray:
    """A barrel's paint by face: its bore dark."""
    s = split(kind)
    x, y = s.axes[k]
    middle = soup[:, :, :3].mean(axis=1)
    inside = (hypot(soup[:, :, 0] - x, soup[:, :, 1] - y) < 0.5 * (s.bore + s.radius)).all(axis=1) & (middle[:, 2] < s.muzzle_z + 0.8 * s.radius)
    return np.where(inside, "bore", "barrel").astype(object)


def mirrored(tris: np.ndarray) -> np.ndarray:
    return (tris * np.array([-1.0, 1.0, 1.0]))[:, ::-1]


def asset_id(kind: str, hand: int = 1) -> str:
    return "ea_warlock_big_turret" if kind == BIG else f"ea_warlock_small_turret_{'r' if hand > 0 else 'l'}"


def parts_of(kind: str, hand: int = 1) -> tuple[np.ndarray, list[np.ndarray]]:
    """The house's and each barrel's triangles of a kind, of the hand asked for."""
    turn = (lambda t: t) if hand > 0 else mirrored
    return turn(_house(kind)), [turn(_barrel(kind, k)) for k in range(len(split(kind).barrels))]


def pin(kind: str) -> tuple[float, float, float]:
    s = split(kind)
    return (0.0, s.axes[0][1], s.pin_z)


def muzzles(kind: str, hand: int = 1) -> tuple[tuple[float, float, float], ...]:
    """The muzzles in the tilting frame, whose origin is the pin."""
    s = split(kind)
    return tuple((hand * x, 0.0, s.muzzle_z - s.pin_z) for x, _ in s.axes)


def reach(kind: str) -> float:
    """From the turning axis to the muzzles, m."""
    return float(-split(kind).muzzle_z)


def rig(kind: str, style: Style, hand: int = 1) -> kit.Rig:
    """A kind's model: the house turns, the barrels tilt too."""
    s = split(kind)
    house, barrels = parts_of(kind, hand)
    house_soup = _soup(house)
    yaw = kit.Node(kit.YAW, (("housing", _mesh(house_soup, np.full(len(house_soup), "gun", dtype=object), style)),))
    soups = [_soup(tris) for tris in barrels]
    # A left-handed turret's barrel is the right-handed one mirrored: its bore is found on that one.
    roles = [_barrel_roles(kind, k, t if hand > 0 else t * np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])) for k, t in enumerate(soups)]
    soup, roles = np.concatenate(soups), np.concatenate(roles)
    pitch = kit.Node(kit.PITCH, (("barrels", _mesh(soup, roles, style)),), kit.YAW, pin(kind))
    return kit.Rig(asset_id(kind, hand), RIG_VERSION, (yaw, pitch), pin(kind), muzzles(kind, hand), volley=len(barrels), deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0,
                   muzzle_radius_m=round(s.bore, 3), atlas_px=1024, panel_m=4.0, extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def _tube(name: str, x: float, y: float, z: tuple[float, float], radius: float, sides: int = 10) -> col.Shape:
    turn = 2.0 * np.pi * np.arange(sides) / sides
    return col.hull(name, np.array([(x + radius * np.cos(a), y + radius * np.sin(a), w) for a in turn for w in z]))


def shapes(kind: str, hand: int = 1) -> dict[str, tuple[col.Shape, ...]]:
    """A kind's collision by piece: each barrel about the pin, and the house."""
    s = split(kind)
    tubes = tuple(_tube(f"barrel_{k}", x, 0.0, (z + MUZZLE_CLEAR_M, 0.0), s.radius) for k, (x, _, z) in enumerate(muzzles(kind, hand)))
    house, _ = parts_of(kind, hand)
    return {rigs.TILTING: tubes, rigs.TURNING: (col.hull("housing", house.reshape(-1, 3), 32, strict=False),)}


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
        params = {"weapon": weapon, "barrels": len(split(kind).barrels), "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": asset_id(kind, seat.get("hand", 1)),
                  "rig_up": list(up), "arc": arc, "barrel_m": round(reach(kind), 3)}  # fmt: skip
        out += [cp.Hardpoint(name, cp.INTERCEPTOR if weapon == INTERCEPTOR else cp.TURRET, at, way, up, params), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, way, up)]
    return out


def fixed_points() -> list[cp.Hardpoint]:
    """The two bow cannons, locked ahead, and the pods' torpedo tubes."""
    out = [crossing.locked_ahead(cp.Hardpoint(name, cp.BEAM, at, AHEAD, UP, {"weapon": HEAVY, "aperture_m": wide})) for name, (at, wide) in BOW_CANNONS.items()]
    for side, sign in (("r", 1.0), ("l", -1.0)):
        at = (sign * POD_TUBE_X[1], 0.5 * sum(POD_TUBE_Y), POD_FACE_Z)
        out.append(cp.Hardpoint(f"torpedoes_{side}", cp.MISSILE, at, AHEAD, UP, {"weapon": TORPEDO, "cells": [3, 2], "cell_m": POD_TUBE_M, "arc_deg": 60.0}))
    return out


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


__all__ = ["ARCS_FILE", "BIG", "RIG_VERSION", "SMALL", "WEAPON", "asset_id", "at_rest", "bearing", "fixed_points", "floors", "mount_name", "muzzles", "parts_of", "pin", "reach", "rig", "shapes",
           "split", "turret_points"]

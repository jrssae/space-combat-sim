"""The Nova's eighteen gun places, a pair of single-barrel guns at each (docs/assets-capital/ships/ea_nova.md, "Guns"). The source
model shows no gun, only the empty places: the armour, the flank wings, the twelve brackets on the spine and the hangar block's stubs.

Nine places a side, in three kinds:

* **fixed** (the armour, the flank wing): two guns side by side, part of the hull, firing straight ahead;
* **swivel** (the fore, the mid and the aft brackets): a base on the bracket, and on it a pair that turns through the half circle away from the
  ship and tilts from a degree below level to 45 degrees away from the base. The fore pairs are guns resting ahead, the mid ones interceptors resting ahead,
  the aft ones guns resting astern;
* **hangar** (the hangar block's stubs): two barrels one over the other in an open frame, hinged on two upright pins at its back, that
  turn level through the half circle away from the ship.

What turns is a model of its own in the grid turrets' rig format (:func:`swivel_rig`, :func:`hangar_rig`), which stands with its origin
on the mount's hardpoint; the hull carries only what stands still, with the arc and the rig's name on the hardpoint (:func:`arc_of`).

A gun's own frame: x across, y out from what carries it, z aft from the muzzles, the barrels' axis on y = 0.
"""

from __future__ import annotations

import dataclasses
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..core.bleed import split_hard_corners
from ..core.geometry import Mesh, basis_from_z
from ..core.primitives import lathe
from ..styles import Style
from . import capital as cp
from . import capital_solids as cs
from . import grid_turret_kit as kit
from .capital_hull import HullRoles
from .ea_omega import DARK, PANEL

GUN = HullRoles(side="gun", deck="gun", keel="gun", cap="gun")

BARREL_R, SLEEVE_R, COLLAR_R, BORE_R = 7.2, 8.2, 8.8, 4.6
BARREL_M, BORE_M = 74.0, 12.0  # the barrel's length ahead of the housing's root, and how deep it is open
BARREL_SIDES = 24
# Between the two barrels' axes, as the reference renders' pods have it (a barrel and a half apart; the housings 39 m wide together).
PAIR_M = 20.0
HALF_W, HALF_H = 9.5, 11.0  # the housing's half width, and how far it stands in and out from the axis
FOOT_M = 5.0  # a fixed gun's foot under its housing
GUN_M = 120.0  # a gun's whole length, muzzle to tail: the barrel as the references have it, the housing short as the show still
MOUNT_M = 79.0  # the foot's middle behind the muzzles
MAST_M, SHORT_MAST_M = 36.0, 12.0
MAST_Z = 95.0
# The swivel pair: its base's middle and its tilt pin behind the muzzles, the guns' end, the largest tilt.
TURN_Z, PIN_Z, SWIVEL_END_M, TILT_DEG = 96.6, 109.5, 115.0, 45.0
# The hangar pair: between its barrels' axes, the pins behind the muzzles, how far out of the stub they stand, the frame's half height.
HANGAR_PAIR_M, HINGE_Z, HINGE_OUT_M, FRAME_HALF_M = 18.6, 113.7, 18.1, 24.3
PULSE, SWIVEL, INTERCEPTOR = "ea_pulse_cannon_fixed", "ea_pulse_cannon_swivel", "ea_interceptor_pod"
FIXED, TURNS, HINGED = "fixed", "swivel", "hangar"
SWIVEL_RIG, INTERCEPTOR_RIG, HANGAR_RIG = "ea_nova_swivel_pair", "ea_nova_interceptor_pair", "ea_nova_hangar_pair"
# How far below level a swivel gun pair may dip at any bearing: half a degree more and its housings would touch the ring they turn on.
SWIVEL_DIP_DEG = 1.0
# How far below level an interceptor pair may dip by its bearing from dead ahead round outboard, straight lines between the points:
# swept against the hull, its base and the pair beside it with 1 m to spare. Ahead the hangar block is in the way, astern the aft base.
DIP_DEG = 10.0
FLOOR_DEG = ((0.0, -5.0), (3.0, -6.0), (6.0, -9.0), (8.0, -DIP_DEG), (155.0, -DIP_DEG), (159.0, -5.0), (162.0, -2.5), (180.0, -2.5))
# Of a mid pair and the aft pair beside it only one turns past abeam toward the other, which stays this far off its direction; within
# the last degrees of its direction the turning one tilts at least this much.
NEIGHBOR = {"keep_off_deg": 100.0, "near_deg": 40.0, "near_tilt_deg": 30.0}
RIGHT, UP, DOWN = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0)


class Stand(NamedTuple):
    """What a swivel pair stands on, heights over the bracket's plate: the barrels' axis, the base's radius and top, and the race that
    turns on it: its radius, bottom and top. With ``yoke`` a crossbeam behind the race carries the posts, for a race too small to."""

    high: float
    base_r: float
    base_top: float
    race_r: float
    race: tuple[float, float]
    yoke: bool = False


# The interceptors dip below level over the edge of their bracket, so theirs is lower, smaller and stands the guns a little higher.
STANDS = {SWIVEL_RIG: Stand(16.0, 19.5, 2.5, 17.5, (2.4, 4.2)), INTERCEPTOR_RIG: Stand(18.0, 11.5, 1.5, 9.0, (1.4, 2.5), True)}


class Place(NamedTuple):
    """One starboard place: the mount's name and section, where its pair stands on the hull (the foot's, the base's or the hinge's
    middle), the way out of the hull there, which way it faces at rest (-1 the bow, +1 the stern), its kind and its weapon."""

    name: str
    section: str
    foot: tuple[float, float, float]
    out: tuple[float, float, float]
    faces: float
    kind: str
    weapon: str
    mast: float = MAST_M
    neighbor: str = ""


AXIS_Y = 2.2  # the flank places' height: the wing's and the stub's middle
PLACES = (
    Place("pulse_bow_r", "bow", (55.5, AXIS_Y, 228.0), RIGHT, -1.0, FIXED, PULSE, SHORT_MAST_M),
    Place("pulse_wing_r", "spine_fore", (85.7, AXIS_Y, 360.0), RIGHT, -1.0, FIXED, PULSE),
    Place("pulse_fore_top_r", "spine_fore", (75.5, 54.8, 450.1), UP, -1.0, TURNS, SWIVEL),
    Place("pulse_fore_low_r", "spine_fore", (75.5, -54.3, 450.1), DOWN, -1.0, TURNS, SWIVEL),
    Place("pulse_hangar_r", "hangar", (70.9, AXIS_Y, 613.0), RIGHT, -1.0, HINGED, SWIVEL),
    Place("interceptor_mid_top_r", "spine_mid", (75.5, 54.6, 809.0), UP, -1.0, TURNS, INTERCEPTOR, neighbor="pulse_aft_top_r"),
    Place("interceptor_mid_low_r", "spine_mid", (75.5, -54.3, 809.0), DOWN, -1.0, TURNS, INTERCEPTOR, neighbor="pulse_aft_low_r"),
    Place("pulse_aft_top_r", "spine_aft", (75.5, 54.8, 914.4), UP, 1.0, TURNS, SWIVEL, neighbor="interceptor_mid_top_r"),
    Place("pulse_aft_low_r", "spine_aft", (75.5, -54.3, 914.4), DOWN, 1.0, TURNS, SWIVEL, neighbor="interceptor_mid_low_r"),
)  # fmt: skip


# --- the shapes --------------------------------------------------------------------------------------------------------------------
def _ring_points(radius: float, y: tuple[float, float], z: float, sides: int = BARREL_SIDES) -> list[tuple[float, float, float]]:
    turn = np.linspace(0.0, 2.0 * np.pi, sides, endpoint=False)
    return [(radius * np.cos(a), h, z + radius * np.sin(a)) for a in turn for h in y]


def _rod(name: str, start: tuple[float, float, float], end: tuple[float, float, float], radius: float, s: Style, free: bool = False) -> cp.Module:
    """A thin mast or pin, its ends flat. ``free``: both ends stand in the open, so the foot is closed too."""
    rod = cs.rod(name, start, end, radius, s)
    mesh = rod.part.mesh
    if free:
        way = np.asarray(end, dtype=float) - np.asarray(start, dtype=float)
        mesh = Mesh.concatenate([mesh, lathe([(0.0, 0.0), (0.0, radius)], 6, mesh.materials[0]).transformed(basis_from_z(way), start)])
    return dataclasses.replace(rod, part=dataclasses.replace(rod.part, mesh=split_hard_corners(mesh)))


def _disc(name: str, radius: float, y: tuple[float, float], z: float, s: Style, roles: cs.HullRoles) -> cp.Module:
    """A round plate standing along y; its collision has half its sides."""
    return cs.convex(name, _ring_points(radius, y, z), s, roles, skin=cp.SKIN_FITTING, collision_points=_ring_points(radius, y, z, BARREL_SIDES // 2))


def _tube(name: str, profile: list[tuple[float, float]], at: tuple[float, float, float], s: Style, bore_from: int) -> cp.Module:
    """A barrel from its root at ``at`` forward: ``profile`` is (ahead of the root, radius), its bore from the index ``bore_from``."""
    length = max(d for d, _ in profile)
    bar, lip, bore = s.material("barrel"), s.material("bore_lip"), s.material("bore")
    mats = [bar if k < bore_from else lip if k == bore_from else bore for k in range(len(profile) - 1)]
    x, y, z = at
    body = cs.round_body(name, (x, y, z), (x, y, z - length), profile, s, mats, sides=BARREL_SIDES, creases=set(range(1, len(profile) - 1)), skin=cp.SKIN_NONE)
    reach = max(r for _, r in profile)
    ring = [(x + reach * np.cos(a), y + reach * np.sin(a)) for a in np.linspace(0.0, 2.0 * np.pi, 12, endpoint=False)]
    return dataclasses.replace(body, shapes=(col.hull(name, np.array([(u, v, w) for w in (z - length, z) for u, v in ring])),))


def _barrel(name: str, x: float, s: Style) -> cp.Module:
    """The barrel: its tube, a collar behind the thicker muzzle sleeve, and a deep dark bore behind a short lip."""
    m = BARREL_M
    profile = [(0.0, 0.0), (0.0, BARREL_R), (m - 21.0, BARREL_R), (m - 21.0, COLLAR_R), (m - 17.0, COLLAR_R), (m - 17.0, BARREL_R), (m - 14.0, BARREL_R),
               (m - 14.0, SLEEVE_R), (m - 0.8, SLEEVE_R), (m, SLEEVE_R - 0.8), (m, BORE_R + 0.5), (m - 0.6, BORE_R), (m - 2.6, BORE_R), (m - BORE_M, BORE_R), (m - BORE_M, 0.0)]  # fmt: skip
    return _tube(name, profile, (x, 0.0, m), s, 11)


NECK_Z, NECK_IN_M = (93.5, 97.0), 1.6  # the neck between the housing's two blocks (the blocks reach half a meter into it), and how far in it stands
BAND_Z, BAND_OUT_M, BAND_PROUD_M = (90.2, 91.4), 0.5, 1.0  # the band round the fore block: how far it stands out, and on its top and its pair's outer side


def _outline(z: float, half: float, high: float, low: float = -HALF_H) -> list[tuple[float, float, float]]:
    """A housing's section at ``z``: a box with its four edges beveled."""
    return [(sx * x, y, z) for sx in (-1.0, 1.0) for x, y in ((half, low + 3.0), (half, high - 3.0), (half - 3.0, low), (half - 3.0, high))]


def _band(z: float, x: float) -> list[tuple[float, float, float]]:
    """The band's section at ``z`` on the gun at ``x`` of its pair: proud on top and on the outer side; the two guns' bands meet between them."""
    corners = _outline(z, HALF_W + BAND_OUT_M, HALF_H + BAND_PROUD_M, -HALF_H - BAND_OUT_M)
    return [(u + (BAND_PROUD_M - BAND_OUT_M) * np.sign(x) if u * x > 0.0 else u, y, z) for u, y, z in corners]


def _gun(name: str, x: float, s: Style, end: float, mast: float, foot: float = 0.0) -> cp.Module:
    """One gun: the barrel, the faceted housing round its root, the narrow tail to ``end`` with a fin on it, a mast, and a fixed gun's
    foot reaching ``foot`` m past the housing."""
    w, h = HALF_W, HALF_H
    short = foot == 0.0
    tail_w, fin_z = (7.5, 4.5) if short else (9.5, 3.5), (109.0, 112.5, 12.0) if short else (110.0, 114.0, 15.0)
    parts = [
        _barrel(f"{name}_barrel", 0.0, s),
        cs.convex(f"{name}_nose", [*_outline(64.0, w - 2.0, 2.0, -h + 4.0), *_outline(71.5, w, 3.0), *_outline(88.0, w, 6.0)], s, GUN, skin=cp.SKIN_FITTING),
        # The housing in two blocks round a narrower neck, a band round the fore one: the show's pods are broken up, not one box.
        cs.convex(f"{name}_body", [*_outline(88.0, w, h), *_outline(NECK_Z[0] + 0.5, w, h)], s, GUN, skin=cp.SKIN_FITTING),
        cs.convex(f"{name}_neck", [p for z in NECK_Z for p in _outline(z, w - NECK_IN_M, h - NECK_IN_M, -h + NECK_IN_M)], s, GUN, skin=cp.SKIN_FITTING),
        cs.convex(f"{name}_back", [*_outline(NECK_Z[1] - 0.5, w, h), *_outline(97.5 if short else 100.0, w, h), *_outline(105.5, w - 4.0, h - 7.0, -h + 3.0)], s, GUN,
                  skin=cp.SKIN_FITTING),
        cs.convex(f"{name}_band", [p for z in BAND_Z for p in _band(z, x)], s, GUN, skin=cp.SKIN_FITTING),
        cs.convex(f"{name}_tail", [(sx * hw, y, z) for z, hw, ys in ((105.0, tail_w[0], (-7.0, 2.5)), (end, tail_w[1], (-3.5, 1.5))) for sx in (-1.0, 1.0) for y in ys], s, GUN,
                  skin=cp.SKIN_FITTING),
        cs.box(f"{name}_fin", (-4.0, 1.0, fin_z[0]), (4.0, fin_z[2], fin_z[1]), s, GUN, skin=cp.SKIN_FITTING),
        _rod(f"{name}_mast", (0.0, -2.0, MAST_Z), (0.0, mast, MAST_Z), 1.0, s),
    ]  # fmt: skip
    if foot:
        parts.append(cs.box(f"{name}_foot", (-8.0, -h - foot, MOUNT_M - 11.0), (8.0, -h + 1.0, MOUNT_M + 11.0), s, GUN, skin=cp.SKIN_FITTING))
    return cs.compound(name, parts).translated((x, 0.0, 0.0))


def _tilt_of(place: Place) -> list[float]:
    """The least and most a turning place tilts away from its base."""
    return [0.0, 0.0] if place.kind == HINGED else [-DIP_DEG if place.weapon == INTERCEPTOR else -SWIVEL_DIP_DEG, TILT_DEG]


def arc_of(place: Place) -> dict | None:
    """The way a turning place may point, beyond what today's ``traverse_deg`` and ``elevation_deg`` say: the half circle outboard from
    dead ahead (0) to dead astern (180), the tilt away from the base (from below level, an interceptor's by its bearing), the neighbor it
    shares the air with. None for a fixed one."""
    if place.kind == FIXED:
        return None
    out = {"side": "outboard", "from_deg": 0.0, "to_deg": 180.0, "rest_deg": 0.0 if place.faces < 0.0 else 180.0, "tilt_deg": _tilt_of(place)}
    if place.weapon == INTERCEPTOR:
        out["floor_deg"] = [list(p) for p in FLOOR_DEG]
    return {**out, "neighbor": {"name": place.neighbor, **NEIGHBOR}} if place.neighbor else out


def rig_of(place: Place) -> str:
    """The model that turns at ``place``."""
    return HANGAR_RIG if place.kind == HINGED else INTERCEPTOR_RIG if place.weapon == INTERCEPTOR else SWIVEL_RIG


def _points(place: Place, at: np.ndarray, reach: float) -> list[cp.Hardpoint]:
    """The mount's weapon and its seat, in the pair's own frame, at ``at``."""
    ahead, up = np.array([0.0, 0.0, -1.0]), np.array(UP)
    params: dict = {"weapon": place.weapon, "barrels": 2}
    if place.kind == FIXED:
        params |= {"traverse_deg": 0.0, "elevation_deg": [0.0, 0.0], "barrel_m": reach, "spread_m": PAIR_M}
    else:
        rig = rig_of(place)
        params |= {"traverse_deg": 180.0, "elevation_deg": _tilt_of(place), "rig": rig, "rig_up": list(place.out if place.kind == TURNS else UP), "arc": arc_of(place)}
        if place.weapon != INTERCEPTOR:
            params["barrel_m"] = reach
    kind = cp.INTERCEPTOR if place.weapon == INTERCEPTOR else cp.TURRET
    mount = cp.Hardpoint(place.name, kind, at, ahead, up, params)
    return [crossing.locked_ahead(mount) if place.kind == FIXED else mount, cp.Hardpoint(f"seat_{place.name}", cp.SEAT, at, ahead, up)]


def _fixed_shapes(place: Place) -> tuple[col.Shape, ...]:
    """A fixed pair's collision: its two barrels and masts, and one hull round both housings, which stand a meter apart, with
    their fins and feet."""
    out, half = [], 0.5 * PAIR_M
    for k, x in enumerate((-half, half)):
        ring = _ring_points(COLLAR_R, (0.0, 0.0), 0.0, BARREL_SIDES)[::4]
        out.append(col.hull(f"{place.name}_barrel_{k}", np.array([(x + a, b, z) for a, _, b in ring for z in (0.0, BARREL_M)])))
        out.append(col.capsule_between(f"{place.name}_mast_{k}", (x, 0.0, MAST_Z), (x, place.mast - 1.0, MAST_Z), 1.0))
    wide, low = half + HALF_W, -HALF_H - FOOT_M
    side = ((-HALF_H + 3.0, 64.0), (low, MOUNT_M - 11.0), (low, MOUNT_M + 11.0), (-3.5, GUN_M), (1.5, GUN_M), (15.0, 114.1), (15.0, 109.9), (-8.0, 105.5), (HALF_H, 100.0), (HALF_H, 88.0), (3.0, 64.0))
    out.append(col.hull(f"{place.name}_housing", np.array([(sx * (wide if z < 110.0 else half + 5.0), y, z) for sx in (-1.0, 1.0) for y, z in side])))
    return tuple(out)


def _fixed(place: Place, s: Style) -> cp.Module:
    high = HALF_H + FOOT_M
    guns = [_gun(f"{place.name}_{k}", x, s, GUN_M, place.mast, FOOT_M + 1.0) for k, x in ((1, -0.5 * PAIR_M), (2, 0.5 * PAIR_M))]
    pair = dataclasses.replace(cs.compound(place.name, guns), shapes=_fixed_shapes(place), hardpoints=tuple(_points(place, np.array([0.0, 0.0, 64.0]), 64.0)))
    pair = pair.translated((0.0, high, -MOUNT_M))  # its feet's middle on the hull
    return pair.mounted(place.foot, place.out, (0.0, 0.0, place.faces))


def _swivel_base(place: Place, s: Style) -> cp.Module:
    """What stands still of a swivel pair: the base on the bracket's plate. The pair (its mount's ``rig``) turns round its middle, its
    race 0.2 m clear of it."""
    stand = STANDS[rig_of(place)]
    base = _disc(place.name, stand.base_r, (-0.6, stand.base_top), 0.0, s, PANEL)
    base = dataclasses.replace(base, hardpoints=tuple(_points(place, np.array([0.0, stand.high, 0.0]), TURN_Z)))
    return base.mounted(place.foot, place.out, (0.0, 0.0, place.faces))


# A swivel gun's side outline (out from the axis, aft from the muzzles): nose, housing, tail and fin, a little generous as a fixed one's.
SWIVEL_SIDE = ((-7.0, 64.0), (-HALF_H, 71.5), (-HALF_H, 97.5), (-8.0, 105.5), (-3.5, SWIVEL_END_M), (1.5, SWIVEL_END_M), (12.1, 112.6), (12.1, 108.9), (HALF_H, 97.5), (HALF_H, 88.0), (3.0, 71.5), (2.0, 64.0))
MUZZLE_CLEAR_M = 1.0  # a turning barrel's collision ends this short of its muzzle, so a shot starts outside it


def _barrel_shape(name: str, x: float, y: float, root_z: float, pin_z: float) -> col.Shape:
    """A turning pair's barrel at ``x``, ``y`` back to its root, in the tilting frame, whose origin is ``pin_z`` behind the muzzles."""
    ring = _ring_points(COLLAR_R, (0.0, 0.0), 0.0, BARREL_SIDES)[::4]
    return col.hull(name, np.array([(x + a, y + b, z - pin_z) for a, _, b in ring for z in (MUZZLE_CLEAR_M, root_z)]))


def pair_shapes(asset_id: str) -> tuple[col.Shape, ...]:
    """A turning pair's collision, in the frame that tilts with its barrels: each gun's barrel, mast and housing, and a swivel pair's
    posts beside the pin, which stay near it at any tilt."""
    out: list[col.Shape] = []
    if asset_id == HANGAR_RIG:
        return tuple(_barrel_shape(f"barrel_{k}", 0.0, sign * 0.5 * HANGAR_PAIR_M, HINGE_Z, HINGE_Z) for k, sign in enumerate((-1.0, 1.0)))
    for k, x in enumerate((-0.5 * PAIR_M, 0.5 * PAIR_M)):
        out.append(_barrel_shape(f"barrel_{k}", x, 0.0, BARREL_M, PIN_Z))
        out.append(col.capsule_between(f"mast_{k}", (x, 0.0, MAST_Z - PIN_Z), (x, MAST_M - 1.0, MAST_Z - PIN_Z), 1.0))
        out.append(col.hull(f"housing_{k}", np.array([(x + sx * (HALF_W if z < 106.0 else 7.5), y, z - PIN_Z) for sx in (-1.0, 1.0) for y, z in SWIVEL_SIDE])))
    wide = 0.5 * PAIR_M + 11.8
    high = STANDS[asset_id].high
    out.append(col.box("posts", (0.0, 0.5 * (6.2 - high), 0.0), (2.0 * wide, high - 1.0, 4.4)))
    return tuple(out)


def _hangar_frame(place: Place, s: Style) -> cp.Module:
    """What stands still of a hangar pair: the open frame (three shelves over, between and under the barrels, an upright behind and
    inboard of the pins) and the pins. Its frame: x out from the pins' line, y up from the pair's middle, z aft from the pins."""
    stub, high, back = -HINGE_OUT_M, FRAME_HALF_M, 17.3
    half = 0.5 * HANGAR_PAIR_M

    def shelf(name: str, low: float, top: float) -> cp.Module:
        outline = ((stub + 1.0, back), (stub + 1.0, -52.0), (1.5, -52.0), (7.5, -44.0), (7.5, 4.0), (3.0, 8.5), (-9.0, back))
        return cs.convex(name, [(x, y, z) for y in (low, top) for x, z in outline], s, PANEL, skin=cp.SKIN_FITTING)

    parts = [shelf("shelf_top", half + 9.0, high), shelf("shelf_low", -high, -half - 9.0), shelf("shelf_middle", -1.35, 1.35),
             cs.box("upright", (stub - 0.4, -high + 0.3, 8.3), (-9.8, high - 0.3, back + 0.3), s, DARK, skin=cp.SKIN_FITTING),
             cs.box("foot", (stub - 0.8, -13.5, -9.0), (-11.3, 13.5, 8.8), s, DARK, skin=cp.SKIN_FITTING)]  # fmt: skip
    parts += [_rod(f"pin_{k}", (0.0, sign * half - 9.2, 0.0), (0.0, sign * half + 9.2, 0.0), 2.1, s) for k, sign in enumerate((-1.0, 1.0))]
    frame = cs.compound(place.name, parts).translated((place.foot[0] + HINGE_OUT_M, place.foot[1], place.foot[2]))
    # The hardpoint's up is the way out of the flank, which today's half sphere is centered on; the rig stands on the pins (``rig_up``).
    at = np.array([place.foot[0] + HINGE_OUT_M, place.foot[1], place.foot[2]])
    points = [dataclasses.replace(p, position=at, forward=np.array([0.0, 0.0, -1.0]), up=np.array(RIGHT)) for p in _points(place, at, HINGE_Z)]
    return dataclasses.replace(frame, hardpoints=tuple(points))


def guns(s: Style) -> list[cp.Module]:
    """What the hull carries at every place, starboard and port."""
    make = {FIXED: _fixed, TURNS: _swivel_base, HINGED: _hangar_frame}
    out = []
    for p in PLACES:
        right = make[p.kind](p, s).in_section(p.section).on_side(cp.RIGHT)
        out += [right.on_side(cp.LONE), _port_twin(right).on_side(cp.LONE)]
    return out


def _port_twin(right: cp.Module) -> cp.Module:
    """A starboard pair's port twin, its neighbor the port one beside it too."""
    left = right.twin()
    points = []
    for h in left.hardpoints:
        arc = h.params.get("arc")
        if arc and "neighbor" in arc:
            h = dataclasses.replace(h, params={**h.params, "arc": {**arc, "neighbor": {**arc["neighbor"], "name": cp.port_name(arc["neighbor"]["name"])}}})
        points.append(h)
    return dataclasses.replace(left, hardpoints=tuple(points))


# --- what turns --------------------------------------------------------------------------------------------------------------------
def _mesh(parts: list[cp.Module]) -> Mesh:
    return Mesh.concatenate([p.part.mesh for p in parts])


def _swivel_parts(s: Style, stand: Stand) -> tuple[list[cp.Module], list[cp.Module]]:
    """The swivel pair's carriage (the race, the posts, the pin) and its two guns, in a gun's frame."""
    (low, top), foot = stand.race, 3.6 - stand.high
    posts = [_disc("race", stand.race_r, (low - stand.high, top - stand.high), TURN_Z, s, DARK)]
    outer = 0.5 * PAIR_M + 9.2
    if stand.yoke:
        posts.append(cs.box("yoke", (-outer - 3.0, 1.75 - stand.high, PIN_Z - 5.0), (outer + 3.0, 4.2 - stand.high, PIN_Z + 3.0), s, DARK, skin=cp.SKIN_FITTING))
    for x0, x1 in ((-outer - 2.6, -outer), (-1.3, 1.3), (outer, outer + 2.6)):  # a post outside each gun's tail, and one between the two
        posts.append(cs.box("post", (x0, foot, PIN_Z - 2.2), (x1, 2.6, PIN_Z + 2.2), s, PANEL, skin=cp.SKIN_FITTING))
    posts.append(_rod("pin", (-outer - 3.2, 0.0, PIN_Z), (outer + 3.2, 0.0, PIN_Z), 1.3, s, free=True))
    return posts, [_gun(f"gun_{k}", x, s, SWIVEL_END_M, MAST_M) for k, x in ((1, -0.5 * PAIR_M), (2, 0.5 * PAIR_M))]


def swivel_rig(s: Style, asset_id: str = SWIVEL_RIG) -> kit.Rig:
    """A swivel pair, the guns' or the interceptors': the race and the posts turn on the base; the two guns tilt on pins at their
    housings' backs. Its origin is the middle of the base at the barrels' height."""
    shift = np.array([0.0, 0.0, -TURN_Z])
    posts, pair = _swivel_parts(s, STANDS[asset_id])
    pin = (0.0, 0.0, PIN_Z - TURN_Z)
    nodes = (kit.Node(kit.YAW, (("carriage", _mesh(posts).translated(shift)),)), kit.Node(kit.PITCH, (("guns", _mesh(pair).translated(shift)),), kit.YAW, pin))
    muzzles = tuple((x, 0.0, -PIN_Z) for x in (-0.5 * PAIR_M, 0.5 * PAIR_M))
    return _rig(asset_id, nodes, pin, muzzles, 90.0, TILT_DEG)


def hangar_rig(s: Style) -> kit.Rig:
    """The hangar pair: two barrels one over the other, each on its upright pin; they turn together and do not tilt. Its origin is on
    the pins' line at the pair's middle."""
    sleeves, barrels = _hangar_parts(s)
    shift = np.array([0.0, 0.0, -HINGE_Z])
    nodes = (kit.Node(kit.YAW, (("sleeves", _mesh(sleeves).translated(shift)),)), kit.Node(kit.PITCH, (("barrels", _mesh(barrels).translated(shift)),), kit.YAW))
    return _rig(HANGAR_RIG, nodes, (0.0, 0.0, 0.0), tuple((0.0, sign * 0.5 * HANGAR_PAIR_M, -HINGE_Z) for sign in (-1.0, 1.0)), 90.0, 0.0)


def _hangar_parts(s: Style) -> tuple[list[cp.Module], list[cp.Module]]:
    """The hangar pair's sleeves on the pins and its two barrels with their bands and lugs, z aft from the muzzles."""
    length, r, half = HINGE_Z - 4.5, BARREL_R, 0.5 * HANGAR_PAIR_M
    ahead = lambda behind: length - behind  # noqa: E731 - the profile is written behind the muzzles
    profile = [(0.0, 0.0), (0.0, 4.2), (ahead(97.0), 0.8 * r), (ahead(97.0), r), (ahead(83.0), r), (ahead(83.0), 0.965 * r), (ahead(49.5), 0.965 * r), (ahead(49.5), 6.2),
               (ahead(48.5), 6.2), (ahead(48.5), r), (ahead(44.0), r), (ahead(44.0), 6.2), (ahead(35.7), 6.2), (ahead(35.7), r), (ahead(14.0), r), (ahead(14.0), SLEEVE_R),
               (ahead(0.8), SLEEVE_R), (length, SLEEVE_R - 0.8), (length, BORE_R + 0.5), (length - 0.6, BORE_R), (length - 2.6, BORE_R), (length - BORE_M, BORE_R), (length - BORE_M, 0.0)]  # fmt: skip
    sleeves, barrels = [], []
    for sign in (-1.0, 1.0):
        y = sign * half
        barrels.append(_tube("barrel", profile, (0.0, y, length), s, 19))
        band = cs.round_body("band", (0.0, y, 11.0), (0.0, y, 7.0), [(0.0, SLEEVE_R - 0.5), (0.0, SLEEVE_R + 0.25), (4.0, SLEEVE_R + 0.25), (4.0, SLEEVE_R - 0.5)], s, s.material("trim_yellow"),
                             sides=BARREL_SIDES, creases={1, 2}, skin=cp.SKIN_NONE)
        barrels.append(band)
        barrels.append(cs.box("lug", (-4.0, y - 5.2, HINGE_Z - 6.0), (4.0, y + 5.2, HINGE_Z + 1.0), s, GUN, skin=cp.SKIN_FITTING))
        sleeves.append(_disc("sleeve", 4.2, (y - 6.6, y + 6.6), HINGE_Z, s, PANEL))
    return sleeves, barrels


def _rig(asset_id: str, nodes: tuple[kit.Node, ...], pin: tuple[float, float, float], muzzles: tuple, traverse: float, tilt: float) -> kit.Rig:
    """A pair that is always out. ``traverse`` is each way from abeam: it turns through half a circle."""
    return kit.Rig(asset_id, 1, nodes, pin, muzzles, volley=2, deploy_s=0.0, traverse_deg=traverse, arc_deg=180.0, muzzle_radius_m=BORE_R, atlas_px=2048, panel_m=4.0,
                   extra={"max_elevation_deg": tilt})


__all__ = ["FIXED", "HANGAR_RIG", "HINGED", "INTERCEPTOR", "INTERCEPTOR_RIG", "NEIGHBOR", "PLACES", "PULSE", "SWIVEL", "SWIVEL_RIG", "TILT_DEG", "TURNS", "Place", "arc_of", "guns", "hangar_rig",
           "pair_shapes", "swivel_rig"]

"""The Warlock's three bays (docs/assets-capital/ships/ea_warlock.md): the launch bay in the bow, its mouth and hall the Omega's, and a
recovery bay in each flank.

**The launch bay** opens under the upper bow over the boom's root: an eight-sided mouth in a clean frame, a hall lined in gray metal and
lit amber by its big lamps, and a door whose slats part and fold in along the hall. The bow block round it is ours, for the model's panel there was a
fifth of the size. Craft only leave by it.

**The recovery bays** open where the model has an oval panel on each flank, in the recess under the braces: the recess is ours too, deep
enough to stand a frame, a roll-up door and its housing in. Behind each mouth a hall reaches in to the ship's middle.

Which craft leave by a bay and which come home to it is data on its hardpoint: ``launches`` and ``recovers`` list types, and a list
that is not there means every craft the bay takes.

Frame: the hull's (x to starboard, y up, z aft from the boom's tip; meters).
"""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from ..styles.ea_civilian import lin
from ..styles.ea_warlock import BAY_LAMP
from . import capital as cp
from . import capital_bays as bays
from . import capital_fittings as fittings
from .ea_warlock_kit import SINK_M, Kit, _mesh, _polygons, lathe, place, slab

FIGHTER, SHUTTLE = "starfury_ally", "ea_shuttle"
FIGHTERS, SHUTTLES = 12, 1  # what the forward bay holds, and each flank's bay
WALL_M, LAMP_GLOW_M = 1.5, 2.6  # a hall's walls, and how far its big lamps' glow reaches
# --- the launch bay ---------------------------------------------------------------------------------------------------------------------
FORE_AT, FORE_M, FORE_CUT, FORE_DEEP_M = (0.0, -18.0, 503.0), (66.0, 32.0), 7.0, 220.0  # the mouth's middle and size, its corners, the hall
# Three launch lanes on catapult rails, high enough that a fighter's lowest gun passes well over the blocks on the boom's root.
FORE_LANES, LANE_Y, RAIL_M = (-20.0, 0.0, 20.0), -23.0, 8.0
BLOCK_HALF_W, BLOCK_Y, BLOCK_CUT, BLOCK_Z = 41.0, (-38.95, -0.5), 9.0, (500.0, 546.0)  # the bow block round it
FORE_DOOR_Z, FORE_SLATS = 506.0, 9
DOOR_COLOR = [0.34, 0.36, 0.4]  # the hull's panels, sRGB
# --- the recovery bays --------------------------------------------------------------------------------------------------------------------
SIDE_AT, SIDE_M, SIDE_CUT, SIDE_DEEP_M = (62.0, -75.0, 809.5), (60.0, 30.0), 4.0, 58.0  # starboard's mouth
RECESS_Y, RECESS_Z, RECESS_X = (-97.2, -34.8), (733.1, 885.9), (62.0, 88.3)


def _octagon(half_w: float, y0: float, y1: float, cut: float) -> list[tuple[float, float]]:
    return [(half_w, y0 + cut), (half_w, y1 - cut), (half_w - cut, y1), (cut - half_w, y1), (-half_w, y1 - cut), (-half_w, y0 + cut), (cut - half_w, y0), (half_w - cut, y0)]


def _ring(outer: Sequence[Sequence[float]], inner: Sequence[Sequence[float]], role: str, toward: Sequence[float]):  # noqa: ANN202
    """The faces between two outlines of as many corners, looking the way ``toward`` points."""
    quads = []
    for k in range(len(outer)):
        j = (k + 1) % len(outer)
        quads.append([outer[k], outer[j], inner[j], inner[k]])
    shape = _polygons([np.asarray(q, dtype=float) for q in quads], role)
    turned = (shape.normals[:, 0] @ np.asarray(toward, dtype=float)) < 0.0
    return shape._replace(tris=np.where(turned[:, None, None], shape.tris[:, ::-1], shape.tris), uv=np.where(turned[:, None, None], shape.uv[:, ::-1], shape.uv),
                          normals=np.where(turned[:, None, None], -shape.normals, shape.normals))


def _walls(ring: Sequence[tuple[float, float]], z0: float, z1: float, role: str, inward: bool, shut: Sequence[int] = ()):  # noqa: ANN202
    """A tube's walls along z round an outline; ``shut`` leaves some of its sides out."""
    middle = np.append(np.mean(np.asarray(ring), axis=0), 0.5 * (z0 + z1))
    faces = [np.array([(*ring[k], z0), (*ring[(k + 1) % len(ring)], z0), (*ring[(k + 1) % len(ring)], z1), (*ring[k], z1)]) for k in range(len(ring)) if k not in shut]
    shape = _polygons(faces, role)
    turned = (((shape.tris.mean(axis=1) - middle) * shape.normals[:, 0]).sum(axis=1) > 0.0) == inward
    return shape._replace(tris=np.where(turned[:, None, None], shape.tris[:, ::-1], shape.tris), uv=np.where(turned[:, None, None], shape.uv[:, ::-1], shape.uv),
                          normals=np.where(turned[:, None, None], -shape.normals, shape.normals))


def _hall(name: str, mouth: tuple[float, float], deep: float, s: Style) -> cp.Module:
    return bays.launch_bay(name, mouth, deep, s, WALL_M, lit=True, rim=False, metal=True, housing=False)


def _corners(kit: Kit, mouth: tuple[float, float], cut: float, deep: float, s: Style) -> Mesh:
    """The four fillets that make a hall eight-sided, in the bay's own frame, with what ``kit`` holds on them."""
    w, h = 0.5 * mouth[0], 0.5 * mouth[1]
    for sx in (1.0, -1.0):
        for sy in (1.0, -1.0):
            ring = [(sx * w, sy * (h - cut)), (sx * (w - cut), sy * h), (sx * w, sy * h)]
            z = (0.02, deep - 0.02)
            face = np.array([(*ring[0], z[0]), (*ring[1], z[0]), (*ring[1], z[1]), (*ring[0], z[1])])
            shape = _polygons([face], "bay_metal")
            if float(shape.normals[0, 0] @ np.array([sx, sy, 0.0])) > 0.0:
                shape = _polygons([face[::-1]], "bay_metal")
            kit.add(shape)
    return _mesh([x for x, _ in kit.shapes], s)


def _hall_fittings(kit: Kit, corners: Kit, mouth: tuple[float, float], deep: float, lanes: Sequence[float], ribs: int, cut: float, rails: bool = False) -> None:
    """What a hall holds: ribs along its walls and roof, lit guide lines down the deck, tool lockers, a crane rail under the roof and the
    inner door in its back wall, with the control room's windows over it; and with ``rails`` a catapult rail on a plinth down each lane. In the bay's frame, its mouth at z 0."""
    w, h = 0.5 * mouth[0], 0.5 * mouth[1]
    for k in range(ribs):
        z = deep * (k + 0.6) / ribs
        for sx in (1.0, -1.0):
            kit.add(slab(place((sx * w, 0.0, z), (-sx, 0.0, 0.0), (0.0, 1.0, 0.0)), 2.0 * h - 9.0, 1.2, 0.7, "bay_metal"))
            if k % 2 == 0:
                kit.add(slab(place((sx * w, -h + 3.2, z + 0.42 * deep / ribs), (-sx, 0.0, 0.0), (0.0, 0.0, 1.0)), 4.5, 2.6, 1.2, "fitting"))
        kit.add(slab(place((0.0, h, z), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0)), 2.0 * w - 15.0, 1.2, 0.7, "bay_metal"))
        _ring_corners(corners, w, h, cut, z, 1.0, 0.65, "bay_metal")
    for x in lanes:
        for sx in (-0.5, 0.5):
            kit.add(slab(place((x + sx * 9.0, -h + 0.06, 0.52 * deep), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)), 0.8 * deep, 0.35, 0.12, "bay_light_deep", sink=0.0))
        if rails:
            rail = place((x, -h, 0.5 * deep + 1.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))
            corners.add(slab(rail, deep - 14.0, 4.6, RAIL_M - 1.6, "hull_panel", bevel=1.0), slab(rail.moved(0.0, RAIL_M - 1.7), deep - 16.0, 1.3, 1.7, "steel"))
    for sx in (1.0, -1.0):
        kit.add(slab(place((sx * 0.42 * w, h, 0.5 * deep), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0)), 0.94 * deep, 0.8, 1.5, "steel"))
    # The inner door: a frame, two leaves with ribs, and the control room's windows.
    back = lambda x, y: place((x, y, deep), (0.0, 0.0, -1.0), (1.0, 0.0, 0.0))  # noqa: E731
    dw, dh = 0.62 * w, 0.62 * 2.0 * h
    kit.add(slab(back(0.0, -h + 0.5 * dh), 2.0 * dw + 3.0, dh + 1.6, 0.8, "hull_dark"))
    for sx in (1.0, -1.0):
        kit.add(slab(back(sx * 0.5 * dw, -h + 0.5 * dh - 0.4), dw - 0.5, dh - 1.2, 1.2, "bay_metal"))
        kit.add(*[slab(back(sx * 0.5 * dw, -h + dh * f), dw - 2.0, 0.8, 1.45, "fitting") for f in (0.25, 0.5, 0.75)])
    kit.windows(back(0.0, h - 0.14 * 2.0 * h), 1.3 * w, 3, pitch=3.4, size=(2.4, 1.5), lit=1.0, role="window")


def _ring_corners(kit: Kit, w: float, h: float, cut: float, z: float, wide: float, proud: float, role: str) -> None:
    """The four slanted pieces of an eight-sided frame round a hall."""
    for sx in (1.0, -1.0):
        for sy in (1.0, -1.0):
            kit.add(slab(place((sx * (w - 0.5 * cut), sy * (h - 0.5 * cut), z), (-sx, -sy, 0.0), (sx, -sy, 0.0)), 1.38 * cut, wide, proud, role))


def _frame_and_lamps(kit: Kit, corners: Kit, mouth: tuple[float, float], cut: float, z: float) -> list[tuple[np.ndarray, np.ndarray]]:
    """A pale eight-sided frame inside a hall and, ahead of it, a big lamp in the middle of the roof, of each wall and of the deck; returns
    each lens and the way it shines."""
    w, h = 0.5 * mouth[0], 0.5 * mouth[1]
    _ring_corners(corners, w, h, cut, z, 1.5, 0.95, "lip")
    lenses = []
    for out, along, far, long, proud in (((-1.0, 0.0, 0.0), (0.0, 1.0, 0.0), w, h, 0.9), ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), w, h, 0.9),
                                         ((0.0, -1.0, 0.0), (1.0, 0.0, 0.0), h, w, 0.9), ((0.0, 1.0, 0.0), (1.0, 0.0, 0.0), h, w, 0.3)):
        o = np.array(out)
        kit.add(slab(place(-far * o + (0.0, 0.0, z), out, along), 2.0 * (long - cut), 1.7, proud, "lip"))
        lamp = place(-far * o + (0.0, 0.0, 0.55 * z), out, along)
        kit.add(lathe(lamp, [(-SINK_M, 2.2), (0.75 * proud, 2.2), (proud, 1.9), (proud, 1.6), (0.8 * proud, 1.5)], 16, "fitting"), lathe(lamp, [(0.8 * proud, 1.55), (0.95 * proud, 0.0)], 16, "bay_lamp"))
        lenses.append((lamp.point(0.0, proud, 0.0), o))
    return lenses


def _lamp_points(name: str, lenses: Sequence[tuple[np.ndarray, np.ndarray]]) -> list[cp.Hardpoint]:
    """The lamps' glow, drawn by the game so they read from far off."""
    return [fittings.tip_light(f"{name}_lamp_{k + 1}", at, out, lin(BAY_LAMP), LAMP_GLOW_M, clear_m=0.2) for k, (at, out) in enumerate(lenses)]


def _shutter(kit: Kit, w: float, h: float) -> None:
    """Where a hall's roll-up door runs: the housing over the mouth it winds into, its rails and its sill. In the bay's frame."""
    face = place((0.0, 0.0, 0.0), (0.0, 0.0, -1.0), (1.0, 0.0, 0.0))
    wide, tall, up, out = w + 2.0 * WALL_M + 0.4, 0.6 + 0.16 * h, float(face.across[1]), 0.55
    kit.add(slab(face.moved(0.0, 0.0, up * (0.5 * h - 0.3 + 0.5 * tall)), wide, tall, 0.9, "hull_panel", bevel=0.2, sink=0.0))
    kit.add(*[slab(face.moved(sx * (0.5 * w + 0.2), 0.0, -up * 0.2), 0.4, h - 0.6, out, "hull_dark", sink=0.0) for sx in (-1.0, 1.0)])
    kit.add(slab(face.moved(0.0, 0.0, -up * (0.5 * h + 0.3)), w + 0.8, 0.4, out + 0.05, "hull_dark", sink=0.0))


def _joined(m: cp.Module, meshes: Sequence[Mesh]) -> cp.Module:
    return dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=Mesh.concatenate([m.part.mesh, *meshes])))


def _fillets(hall: cp.Module, kit: Kit, mouth: tuple[float, float], cut: float, deep: float, s: Style) -> cp.Module:
    """A hall's corners and rails as a module of their own, drawn alone: the walls behind them stop shots, and no craft's way comes near one."""
    return dataclasses.replace(hall, part=dataclasses.replace(hall.part, mesh=_corners(kit, mouth, cut, deep, s)), shapes=(), hardpoints=(), covered=False)


def _outline(mouth: tuple[float, float], cut: float) -> list[list[float]]:
    """A mouth's corners as a craft's pilot reads them: across from its middle, and up from the deck."""
    return [[round(x, 3), round(y, 3)] for x, y in _octagon(0.5 * mouth[0], 0.0, mouth[1], cut)]


def launch_bay(s: Style) -> list[cp.Module]:
    """The forward bay's hall with its hardpoints, and its corners: craft leave by it and none comes home to it."""
    hall = _hall("bay_fore", FORE_M, FORE_DEEP_M, s)
    kit, corners = Kit(), Kit()
    _hall_fittings(kit, corners, FORE_M, FORE_DEEP_M, FORE_LANES, 9, FORE_CUT, rails=True)
    lamps = _lamp_points("bay_fore", _frame_and_lamps(kit, corners, FORE_M, FORE_CUT, 36.0))
    fillets = _fillets(hall, corners, FORE_M, FORE_CUT, FORE_DEEP_M, s).transformed(np.eye(3), FORE_AT)
    hall = _joined(dataclasses.replace(hall, hardpoints=(*hall.hardpoints, *lamps)), [_mesh([x for x, _ in kit.shapes], s)]).transformed(np.eye(3), FORE_AT)
    tall = FORE_M[1] + 0.6
    pitch = tall / FORE_SLATS
    widths = [FORE_M[0] + 0.6 - 2.0 * max(0.0, FORE_CUT - (k + 0.5) * pitch, FORE_CUT - (FORE_SLATS - k - 0.5) * pitch) for k in range(FORE_SLATS)]
    door = cp.Hardpoint("bay_fore_door", cp.DOOR, (0.0, FORE_AT[1], FORE_DOOR_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"kind": "blind", "size_m": [FORE_M[0] + 0.6, tall, 0.5], "slats": FORE_SLATS, "widths_m": [round(x, 3) for x in widths], "bar_m": [1.1, 0.7],
                         "colour": DOOR_COLOR, "roll_s": 4.0})  # fmt: skip
    hall = dataclasses.replace(hall, hardpoints=(*hall.hardpoints, door), part=hall.part.renamed("hangar_bay"))
    hall = hall.with_params(cp.BAY, craft=FIGHTER, capacity=FIGHTERS, launches=[FIGHTER], recovers=[], berths=len(FORE_LANES), berth_across_m=list(FORE_LANES),
                            berth_height_m=[LANE_Y - FORE_AT[1]] * len(FORE_LANES), berth_run_m=[FORE_DEEP_M - 15.0] * len(FORE_LANES), berth_craft=[FIGHTER] * len(FORE_LANES))
    fillets = dataclasses.replace(fillets, part=fillets.part.renamed("hangar_bay_corners"))
    return [m.in_section("hangar").on_side(cp.LONE) for m in (hall, fillets)]


def recovery_bays(s: Style) -> list[cp.Module]:
    """The two flanks' halls: fighters come home by them, shuttles come and go, and a visiting craft lands."""
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        name = f"bay_side_{side}"
        hall = _hall(name, SIDE_M, SIDE_DEEP_M, s)
        kit, corners = Kit(), Kit()
        _hall_fittings(kit, corners, SIDE_M, SIDE_DEEP_M, (-18.0, 0.0, 18.0), 5, SIDE_CUT)
        lamps = _lamp_points(name, _frame_and_lamps(kit, corners, SIDE_M, SIDE_CUT, 17.0))
        _shutter(kit, *SIDE_M)
        fillets = _fillets(hall, corners, SIDE_M, SIDE_CUT, SIDE_DEEP_M, s)
        hall = _joined(hall, [_mesh([x for x, _ in kit.shapes], s)])
        hall = dataclasses.replace(hall, hardpoints=(*hall.hardpoints, bays.door_point(name, *SIDE_M), *lamps))
        for m, what in ((hall.with_params(cp.BAY, **BERTHS), "side_bay"), (fillets, "side_bay_corners")):
            m = m.mounted((sign * SIDE_AT[0], *SIDE_AT[1:]), (0.0, 1.0, 0.0), (sign, 0.0, 0.0))
            out.append(dataclasses.replace(m, part=m.part.renamed(f"hangar_{what}_{side}")).in_section("hangar").on_side(cp.LONE))
    return out


# A recovery bay's berths, side by side across the hall, each from the mouth's middle: a fighter's on either hand, the shuttle's, which shares
# the second one's lane, and a visitor's in the middle, whose place is the deck under its stern.
BERTHS = {
    "craft": SHUTTLE, "capacity": SHUTTLES, "berths": 4, "berth_across_m": [-20.5, 20.5, 19.0, 0.0], "berth_height_m": [-9.5, -9.5, -8.0, -15.0], "berth_run_m": [30.0, 30.0, 30.0, 50.0],
    "berth_craft": [FIGHTER, FIGHTER, SHUTTLE, ""], "berth_use": ["", "", "", "visitor"], "launches": [SHUTTLE], "recovers": [FIGHTER, SHUTTLE],
    "visitors": True, "aperture_m": list(SIDE_M), "aperture_outline": _outline(SIDE_M, SIDE_CUT),
}  # fmt: skip


def frames(kit: Kit) -> None:
    """The bow block round the launch bay and the recess round each recovery bay, with their frames; drawn and solid."""
    x, y, z = FORE_AT
    outer = _octagon(BLOCK_HALF_W, *BLOCK_Y, BLOCK_CUT)
    inner = _octagon(0.5 * FORE_M[0], y - 0.5 * FORE_M[1], y + 0.5 * FORE_M[1], FORE_CUT)
    lip = _octagon(0.5 * FORE_M[0] + 1.6, y - 0.5 * FORE_M[1] - 0.9, y + 0.5 * FORE_M[1] + 0.9, FORE_CUT + 0.6)
    at = lambda ring, q: [(a, b, q) for a, b in ring]  # noqa: E731
    front = BLOCK_Z[0]
    kit.add(_walls(outer, front + 2.0, BLOCK_Z[1], "hull_panel", False), _ring(at(outer, front + 2.0), at(_octagon(BLOCK_HALF_W - 2.0, BLOCK_Y[0] + 0.7, BLOCK_Y[1] - 0.4, BLOCK_CUT), front), "hull_panel", (0.0, 0.0, -1.0)), section="hangar", solid=True)
    kit.add(_ring(at(_octagon(BLOCK_HALF_W - 2.0, BLOCK_Y[0] + 0.7, BLOCK_Y[1] - 0.4, BLOCK_CUT), front), at(lip, front), "hull", (0.0, 0.0, -1.0)), section="hangar")
    kit.add(_walls(lip, front - 1.2, front, "lip", False), _ring(at(lip, front - 1.2), at(inner, front - 1.2), "lip", (0.0, 0.0, -1.0)), _walls(inner, front - 1.2, z, "hull_dark", True), section="hangar")

    def flank(side: Kit) -> None:
        sx, sy, sz = SIDE_AT
        (y0, y1), (z0, z1), (x0, x1) = RECESS_Y, RECESS_Z, RECESS_X
        w, h = 0.5 * SIDE_M[0], 0.5 * SIDE_M[1]
        # The recess: its back wall round the mouth, its floor and its roof (the two ends are the hull's own walls).
        wall = lambda ya, yb, za, zb: np.array([(x0, ya, za), (x0, yb, za), (x0, yb, zb), (x0, ya, zb)])  # noqa: E731
        side.add(_polygons([wall(y0, y1, z0, sz - w), wall(y0, y1, sz + w, z1), wall(sy + h, y1, sz - w, sz + w), wall(y0, sy - h, sz - w, sz + w)], "hull_panel"), section="hangar", solid=True)
        side.add(slab(place((0.5 * (43.0 + x1), -96.9, 0.5 * (z0 + z1)), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)), z1 - z0 - 0.6, x1 - 43.0 - 0.1, 0.35, "hull_panel"), section="hangar", solid=True)
        side.add(slab(place((0.5 * (43.0 + 84.4), -34.6, 0.5 * (z0 + z1)), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0)), z1 - z0 - 0.6, 84.4 - 43.0, 2.6, "hull_panel", bevel=0.8), section="hangar", solid=True)
        # The mouth's frame.
        out, along = (1.0, 0.0, 0.0), (0.0, 0.0, 1.0)
        for sign in (1.0, -1.0):
            side.add(slab(place((x0, sy, sz + sign * (w + 2.4)), out, (0.0, 1.0, 0.0)), 2.0 * h + 14.0, 3.6, 3.0, "hull", bevel=0.8), section="hangar")
        side.add(slab(place((x0, sy - h - 1.5, sz), out, along), 2.0 * w + 1.0, 2.0, 2.2, "steel", bevel=0.5), section="hangar")

    kit.mirrored(flank)


# What the collision leaves open although the hull's closed skin goes round it: the hall in the bow, the way out
# before its mouth, and each flank's recess and hall.
HOLLOWS = ((-36.0, -36.5, 498.0, 36.0, 0.5, 726.0), (-36.0, -33.0, 440.0, 36.0, -1.5, 498.5), *((min(s * 3.0, s * 95.0), -97.0, 733.4, max(s * 3.0, s * 95.0), -35.0, 885.6) for s in (1.0, -1.0)))


def solids() -> list[tuple[str, np.ndarray]]:
    """The corners of the collision hulls the frames need, each with its section: the bow block's four sides round its mouth and each flank's recess
    walls round its own."""
    out = []
    (y0, y1), (z0, z1), w = BLOCK_Y, BLOCK_Z, 0.5 * FORE_M[0]
    low, high = FORE_AT[1] - 0.5 * FORE_M[1], FORE_AT[1] + 0.5 * FORE_M[1]
    box = lambda a, b: np.array([(x, y, z) for x in (a[0], b[0]) for y in (a[1], b[1]) for z in (a[2], b[2])], dtype=float)  # noqa: E731
    out += [("hangar", box((-BLOCK_HALF_W, y0, z0 - 1.2), (BLOCK_HALF_W, low, z1))), ("hangar", box((-BLOCK_HALF_W, high, z0 - 1.2), (BLOCK_HALF_W, y1, z1)))]
    out += [("hangar", box((min(s * w, s * BLOCK_HALF_W), low, z0 - 1.2), (max(s * w, s * BLOCK_HALF_W), high, z1))) for s in (1.0, -1.0)]
    # Round each recovery bay's hall: before and behind it, over it and under it, in to the ship's middle.
    (r0, r1), (q0, q1) = RECESS_Y, RECESS_Z
    ahead, aft, under, over = SIDE_AT[2] - 0.5 * SIDE_M[0], SIDE_AT[2] + 0.5 * SIDE_M[0], SIDE_AT[1] - 0.5 * SIDE_M[1], SIDE_AT[1] + 0.5 * SIDE_M[1]
    for s in (1.0, -1.0):
        x0, x1 = sorted((0.0, s * SIDE_AT[0]))
        out += [("hangar", box((x0, r0, q0), (x1, r1, ahead))), ("hangar", box((x0, r0, aft), (x1, r1, q1))), ("hangar", box((x0, over, ahead), (x1, r1, aft))), ("hangar", box((x0, r0, ahead), (x1, under, aft)))]
    return out


__all__ = ["BERTHS", "FIGHTER", "FIGHTERS", "FORE_AT", "FORE_DEEP_M", "FORE_M", "HOLLOWS", "RECESS_X", "RECESS_Y", "RECESS_Z", "SHUTTLE", "SIDE_AT", "SIDE_DEEP_M", "SIDE_M", "frames", "launch_bay", "recovery_bays", "solids"]

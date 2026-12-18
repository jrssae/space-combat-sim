"""The Hyperion aft of the tower: the truss with its hangar bump and web, the reactor module, the aft spine, the fuel tanks and the
engine block. ``parts/ea_hyperion.py`` re-exports every name here."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_bays as bays
from . import capital_solids as cs
from .ea_hyperion_dims import (
    BLOCK_W,
    BLOCK_Y,
    BLOCK_Z,
    BOX_W,
    BOX_Y,
    BUMP_TOP,
    BUMP_Z,
    DARK,
    ENGINE_Y,
    FURY,
    FURY_BAY_DEPTH,
    FURY_BAY_MOUTH,
    FURY_BAY_WALL,
    FURY_BAY_Y,
    FURY_BAY_ZS,
    FURY_FRAME,
    FURY_FRAME_X,
    GIRDER_W,
    GIRDER_Y,
    HULL,
    LENGTH_M,
    MODULE_W,
    MODULE_Y,
    MODULE_Z,
    NECK_END_Z,
    NOZZLE_R,
    NOZZLE_XS,
    PANEL,
    STARFURIES_PER_BAY,
    TOWER_Z,
    _lerp,
    _put,
    _ring,
    _rounded,
    _rounded_outside,
)


# --- the truss, the hangar bump, the reactor module and the aft spine -------------------------------------------------------
def _member(name: str, a: tuple[float, float], b: tuple[float, float], half_x: float, half_z: float, s: Style) -> cp.Module:
    """A diagonal of a side web from (z, y) ``a`` to ``b``: ``half_x`` thick either side of the axis, ``2 * half_z`` along z."""
    return cs.convex(name, [(x, y, z + dz) for z, y in (a, b) for x in (-half_x, half_x) for dz in (-half_z, half_z)], s, DARK)


def lower_chord_fore(z: float) -> float:
    """The forward truss's lower chord: its underside at ``z``, rising aft from the tower's foot."""
    return _lerp(z, [(470.0, -79.6), (MODULE_Z[0], -13.2)])


def lower_chord_aft(z: float) -> float:
    """The aft spine's lower chord: its underside at ``z``, falling to the engine block."""
    return _lerp(z, [(MODULE_Z[1], -15.0), (BLOCK_Z[0], -75.0)])


CHORD_W, CHORD_H = 6.5, 17.5


def _spine(prefix: str, z0: float, z1: float, s: Style, top: float = GIRDER_Y[1]) -> list[cp.Module]:
    """The girder and the lower box from ``z0`` to ``z1``."""
    shoulder = [(-BOX_W, BOX_Y[1] - 2.0), (BOX_W, BOX_Y[1] - 2.0), (GIRDER_W, 26.5), (-GIRDER_W, 26.5)]  # the box's top edges lean in to the girder
    return [cs.box(f"{prefix}_girder", (-GIRDER_W, GIRDER_Y[0], z0), (GIRDER_W, top, z1), s, HULL),
            cs.box(f"{prefix}_box", (-BOX_W, BOX_Y[0], z0), (BOX_W, BOX_Y[1], z1), s, PANEL),
            cs.prism(f"{prefix}_shoulder", shoulder, z0, z1, s, PANEL)]


def truss(s: Style) -> list[cp.Module]:
    """The neck behind the tower, the girder and lower box, the lower chord rising aft, the web's diagonals and the frame of
    struts ahead of the module."""
    z0, z1 = NECK_END_Z, MODULE_Z[0]
    neck = [(x, y, z) for x in (-18.0, 18.0) for z, ys in ((TOWER_Z[1] - 2.0, (66.0, -94.0)), (488.0, (51.5, -78.5)), (z0, (GIRDER_Y[1], -75.0))) for y in ys]
    out = [cs.convex("neck", neck, s, HULL), *(_spine("truss", z0 - 1.0, z1 + 1.0, s)[1:])]
    out.append(cs.box("girder_foot", (-GIRDER_W, GIRDER_Y[0], z0 - 1.0), (GIRDER_W, FURY_BAY_Y - FURY_BAY_MOUTH[1] / 2 - FURY_BAY_WALL, z1 + 1.0), s, HULL))
    chord = [(x, y, z) for z in (TOWER_Z[1] + 2.0, z1 + 1.0) for x in (-CHORD_W, CHORD_W) for y in (lower_chord_fore(z), lower_chord_fore(z) + CHORD_H)]
    out.append(cs.convex("chord_fore", chord, s, DARK))
    for k, (a, b) in enumerate(((502.5, 531.0), (556.0, 541.0), (580.0, 595.0), (622.5, 611.0))):
        out.append(_member(f"web_fore_{k + 1}", (a, BOX_Y[0] + 1.0), (b, lower_chord_fore(b) + CHORD_H), 4.5, 5.0, s))
    return [_put("truss", m) for m in out] + [_put("truss", m, cp.RIGHT) for m in lattice(s)] + hangar(s)


def hangar(s: Style) -> list[cp.Module]:
    """The hangar bump on the girder: solid between and round the Starfury bays, a cap over them, the wall between
    their backs, and the three starboard bays, each opening outward through its proud frame and holding one Starfury (the port
    ones are their twins)."""
    f0, f1, a1, a0 = BUMP_Z
    half = FURY_BAY_MOUTH[0] / 2 + FURY_BAY_WALL
    lo = FURY_BAY_Y - FURY_BAY_MOUTH[1] / 2 - FURY_BAY_WALL
    hi = FURY_BAY_Y + FURY_BAY_MOUTH[1] / 2 + FURY_BAY_WALL
    first, last = FURY_BAY_ZS[0] - half, FURY_BAY_ZS[-1] + half
    w = GIRDER_W

    def slab(name: str, za: float, zb: float, top_a: float, top_b: float, bottom: float = lo) -> cp.Module:
        return cs.convex(name, [(x, y, z) for z, t in ((za, top_a), (zb, top_b)) for x in (-w, w) for y in (bottom, t)], s, HULL)
    out = [slab("bump_fore", NECK_END_Z - 1.0, f0, GIRDER_Y[1], GIRDER_Y[1]), slab("bump_rise", f0, f1, GIRDER_Y[1], BUMP_TOP),
           slab("bump_front", f1, first, BUMP_TOP, BUMP_TOP), slab("bump_back", last, a1, BUMP_TOP, BUMP_TOP),
           slab("bump_fall", a1, a0, BUMP_TOP, GIRDER_Y[1]), slab("bump_aft", a0, MODULE_Z[0] + 1.0, GIRDER_Y[1], GIRDER_Y[1]),
           slab("bump_cap", first, last, BUMP_TOP, BUMP_TOP, hi)]
    for k, (za, zb) in enumerate(zip(FURY_BAY_ZS, FURY_BAY_ZS[1:], strict=False)):
        out.append(slab(f"bump_web_{k + 1}", za + half, zb - half, BUMP_TOP, BUMP_TOP))
    back = FURY_FRAME_X - FURY_BAY_DEPTH - FURY_BAY_WALL
    out.append(cs.box("bump_core", (-back, lo, first), (back, hi, last), s, HULL))
    out = [_put("truss", m) for m in out]
    outward = np.array([[0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]])  # a bay's way out (-z) turned to +x, its width along z
    fz, fy = FURY_FRAME[0] / 2, FURY_FRAME[1] / 2
    for k, z in enumerate(FURY_BAY_ZS):
        bay = bays.launch_bay(f"bay_fury_{k + 1}_r", FURY_BAY_MOUTH, FURY_BAY_DEPTH, s, FURY_BAY_WALL, lit=True, rim=False, door=True, metal=True)
        out.append(_put("hangar_r", bay.transformed(outward, (FURY_FRAME_X, FURY_BAY_Y, z)).with_params(cp.BAY, craft=FURY, capacity=STARFURIES_PER_BAY), cp.RIGHT))
        # The proud frame round the bay's housing, from the bump's flank out to the door's face.
        y0, y1 = FURY_BAY_Y - fy, FURY_BAY_Y + fy
        for name, a, b in (("fore", (y0, z - fz), (y1, z - half)), ("aft", (y0, z + half), (y1, z + fz)),
                           ("top", (hi, z - half), (y1, z + half)), ("foot", (y0, z - half), (lo, z + half))):
            out.append(_put("hangar_r", cs.box(f"bay_frame_{k + 1}_{name}_r", (w, a[0], a[1]), (FURY_FRAME_X, b[0], b[1]), s, HULL), cp.RIGHT))
    return out


def lattice(s: Style) -> list[cp.Module]:
    """The starboard half of the frame of struts in the lower box's plane ahead of the module: two struts out from the box and
    a rail and cross member at the frame's edge."""
    y0, y1 = 6.5, 15.5

    def strut(name: str, a: tuple[float, float], b: tuple[float, float], half: float = 1.5) -> cp.Module:
        (za, xa), (zb, xb) = a, b
        d = np.array([xb - xa, zb - za]) / hypot(xb - xa, zb - za)
        nx, nz = -d[1] * half, d[0] * half
        return cs.convex(name, [(x + sx * nx, y, z + sx * nz) for z, x in (a, b) for sx in (-1.0, 1.0) for y in (y0, y1)], s, DARK)
    z1 = MODULE_Z[0] + 1.0
    # Under the frame's front a drop leads down to a lower rail running aft to the module.
    drop = cs.convex("lattice_drop_r", [(x, y, z) for x in (37.0, 46.0) for z, y in ((625.5, y0), (633.0, y0), (640.0, -7.0), (640.0, -13.0), (633.5, -13.0))], s, DARK)
    return [strut("strut_long_r", (560.0, BOX_W - 1.0), (625.0, 39.0), 5.0), strut("strut_short_r", (600.0, BOX_W - 1.0), (626.0, 30.0), 1.6),
            cs.box("lattice_rail_r", (49.5, y0, 625.0), (59.5, y1, z1), s, DARK), cs.box("lattice_front_r", (BOX_W - 1.0, y0, 625.0), (61.0, y1, 634.0), s, DARK),
            drop, cs.box("lattice_rail_low_r", (37.0, -13.0, 639.0), (46.0, -7.0, z1), s, DARK)]


def module(s: Style) -> list[cp.Module]:
    """The reactor module on the spine: a box with rounded edges, chamfered aft, and louvred panels on its flanks."""
    z0, z1 = MODULE_Z
    lo, hi = MODULE_Y
    rings = _ring(_rounded(MODULE_W, hi, lo, 6.0), z0) + _ring(_rounded(MODULE_W, hi, lo, 6.0), z1 - 3.5) + _ring(_rounded(MODULE_W - 3.5, hi - 2.5, lo + 2.5, 5.0), z1)
    # The rings' 48 points are more than a collision hull keeps: its own 24 hold the rounded box with every corner kept.
    shell = (_ring(_rounded_outside(MODULE_W, hi, lo, 6.0), z0) + _ring(_rounded_outside(MODULE_W, hi, lo, 6.0), z1 - 3.5)
             + _ring(_rounded_outside(MODULE_W - 3.5, hi - 2.5, lo + 2.5, 5.0), z1))
    box = cs.convex("module", rings, s, HULL, collision_points=shell)
    louvre = cs.box("module_louvre_r", (MODULE_W - 0.5, 2.0, z0 + 8.0), (MODULE_W + 0.8, 30.0, z1 - 8.0), s, DARK, skin=cp.SKIN_FITTING)
    return [_put("reactor", box), _put("reactor", louvre, cp.RIGHT)]


def aft_spine(s: Style) -> list[cp.Module]:
    """The aft spine: the girder and lower box, the lower chord falling to the engine block and the web's diagonals."""
    z0, z1 = MODULE_Z[1] - 1.0, BLOCK_Z[0] + 1.0
    out = _spine("spine", z0, z1, s)
    out.append(cs.convex("chord_aft", [(x, y, z) for z in (z0, z1) for x in (-CHORD_W, CHORD_W) for y in (lower_chord_aft(z), lower_chord_aft(z) + CHORD_H)], s, DARK))
    for k, (a, b) in enumerate(((776.0, 786.0), (817.5, 803.0), (834.0, 850.0), (894.5, 865.0))):
        out.append(_member(f"web_aft_{k + 1}", (a, BOX_Y[0] + 1.0), (b, lower_chord_aft(b) + CHORD_H), 4.5, 5.0, s))
    # The struts out from the lower box to the tanks' frame, and its cross member.
    y0, y1 = 6.0, 18.0
    strut = cs.convex("spine_strut_r", [(x, y, z) for x, z in ((BOX_W - 1.0, 767.0), (BOX_W - 1.0, 794.0), (45.0, 824.0), (45.0, 851.0)) for y in (y0, y1)], s, DARK)
    return [_put("spine_aft", m) for m in out] + [_put("spine_aft", strut, cp.RIGHT)]


# --- the tanks and the engines -------------------------------------------------------------------------------------------
BIG_TANKS = (("top", 70.5, 37.75, 13.75), ("low", 70.5, -60.25, 13.75))  # x, y, radius; painted blue (the stills)
FRAME_Z = (842.5, 854.5)
SMALL_TANKS = tuple((f"{k + 1}{tag}", x, y) for k, x in enumerate((33.3, 63.2, 93.1)) for tag, y in (("a", 0.5), ("b", -23.5)))


def tanks(s: Style) -> list[cp.Module]:
    """The starboard fuel tanks: two big blue capsules and six small ones ahead of the block, the plates the big ones lie in,
    the frame post ahead of them and the outrigger rail."""
    z1 = BLOCK_Z[0] + 1.0
    out = []
    z0 = 828.0  # a long pointed nose, as the reference's
    for tag, x, y, r in BIG_TANKS:
        nose = [(dz, r * k) for dz, k in ((0.0, 0.25), (2.0, 0.38), (8.0, 0.45), (10.0, 0.67), (12.0, 0.8), (14.0, 0.89), (16.0, 0.96), (19.0, 1.0))]
        out.append(cs.round_body(f"tank_{tag}_r", (x, y, z0), (x, y, z1), [(0.0, 0.0), *nose, (z1 - z0, r), (z1 - z0, 0.0)], s, s.material("stripe"),
                                 sides=16, creases={len(nose)}))
    z0 = 854.0  # the small tanks: a slim neck ahead of the full barrel
    for tag, x, y in SMALL_TANKS:
        profile = [(0.0, 0.0), (0.0, 4.0), (1.5, 6.0), (17.0, 6.0), (19.0, 9.4), (z1 - z0, 9.4), (z1 - z0, 0.0)]
        out.append(cs.round_body(f"tank_{tag}_r", (x, y, z0), (x, y, z1), profile, s, s.material("hull_panel"), sides=16, creases={1, 2, 3, 4, 5}))
        if tag.endswith("a"):  # each pair joined by a web along its necks
            out.append(cs.box(f"tank_web_{tag[:-1]}_r", (x - 3.0, SMALL_TANKS[1][2], z0 + 1.0), (x + 3.0, y, z0 + 12.0), s, DARK))
    # Each plate thickens toward the tanks' middle at its front, where it meets the frame.
    for tag, (inner, outer, foot) in (("top", (39.0, 48.0, 28.5)), ("low", (-61.5, -71.0, -52.0))):
        lip = [(x, y, z) for x in (39.5, 101.5) for z, y in ((FRAME_Z[1], outer), (FRAME_Z[1], foot), (868.0, inner), (868.0, outer))]
        out.append(cs.convex(f"tank_plate_lip_{tag}_r", lip, s, DARK))
        out.append(cs.box(f"tank_plate_{tag}_r", (39.5, min(inner, outer), 867.5), (101.5, max(inner, outer), z1), s, DARK))
    out.append(cs.box("tank_post_r", (75.0, -61.0, 817.5), (82.5, 39.5, 826.5), s, DARK))
    # The frame across the tanks' noses: two posts and a bar out from the spine's lower box.
    for k, (xa, xb) in enumerate(((39.5, 57.0), (84.0, 101.5))):
        out.append(cs.box(f"tank_frame_post_{k + 1}_r", (xa, -57.5, FRAME_Z[0]), (xb, 38.5, FRAME_Z[1]), s, DARK))
    out.append(cs.box("tank_frame_bar_r", (BOX_W - 1.0, 6.5, 848.0), (112.0, 19.5, 858.5), s, DARK))
    brace = [(x, y, z) for z, xs, ys in ((FRAME_Z[1], (98.0, 114.0), (0.5, 18.5)), (866.0, (106.5, 122.0), (6.0, 18.5))) for x in xs for y in ys]
    out.append(cs.convex("tank_outrigger_brace_r", brace, s, DARK))
    out.append(cs.box("tank_outrigger_r", (112.0, 6.0, 865.0), (122.0, 18.5, z1), s, DARK))
    return [_put("fuel_r", m, cp.RIGHT) for m in out]


def engines(s: Style) -> list[cp.Module]:
    """The engine block (solid to 953.5 m, an open frame of side walls and plates aft of it round the bells' throats), the
    three bells, each with its engine hardpoint and a pipe over and under it, and the rails over and under the bells."""
    z0, z1 = BLOCK_Z
    lo, hi = BLOCK_Y
    face = 953.5
    rings = _ring(_rounded(BLOCK_W, hi, lo, 10.0), z0) + _ring(_rounded(BLOCK_W, hi, lo, 10.0), face)
    out = [_put("engines", cs.convex("engine_block", rings, s, HULL)),
           _put("engines", cs.box("engine_frame_top", (-118.8, 52.0, face - 1.0), (118.8, 58.5, z1), s, HULL)),
           _put("engines", cs.box("engine_frame_low", (-118.2, -80.0, face - 1.0), (118.2, -73.5, z1), s, HULL))]
    wall = [(105.5, hi - 6.0), (BLOCK_W - 10.0, hi), (BLOCK_W, hi - 10.0), (BLOCK_W, lo + 10.0), (BLOCK_W - 10.0, lo), (105.5, lo + 6.0)]
    out.append(_put("engines", cs.prism("engine_frame_side_r", wall, face - 1.0, z1, s, HULL), cp.RIGHT))
    for tag, (y0, y1) in (("top", (27.5, 44.0)), ("low", (-69.0, -53.5))):
        ym, r = 0.5 * (y0 + y1), 0.5 * (y1 - y0)
        pts = [(sx * (82.0 - r + r * np.cos(a)), ym + r * np.sin(a), z) for sx in (-1.0, 1.0) for a in np.linspace(-0.5 * np.pi, 0.5 * np.pi, 5)
               for z in (z1 - 2.0, 987.0)]
        out.append(_put("engines", cs.convex(f"engine_rail_{tag}", pts, s, PANEL)))
    dark, metal, glow = s.material("hull_dark"), s.material("nozzle"), s.material("nozzle_throat")
    at = lambda z: z - (face - 1.0)  # noqa: E731 - the profile is written at the ship's z
    profile = [(0.0, 0.0), (0.0, 20.5), (at(975.0), 27.8), (at(990.0), 31.5), (at(1005.0), 35.0), (at(LENGTH_M), NOZZLE_R),
               (at(LENGTH_M), 25.3), (at(1013.0), 22.5), (at(1013.0), 0.0)]  # a shallow bore: a deeper one costs more collision than the budget
    mats = [dark, metal, metal, metal, metal, glow, glow, glow]
    for name, part, x, side, pipes in (("engine_centre", "engine_bell", NOZZLE_XS[1], cp.CENTRE, ((16.0, 6.0), (-38.0, 6.0))),
                                       ("engine_r", "engine_bell_r", NOZZLE_XS[2], cp.RIGHT, ((33.5, 7.5), (-59.0, 7.5)))):
        bell = cs.round_body(part, (x, ENGINE_Y, face - 1.0), (x, ENGINE_Y, LENGTH_M), profile, s, mats, sides=24,
                             creases={1, 2, 3, 4, 5, 6, 7}, skin=cp.SKIN_FITTING, hollow_from=6)
        point = cp.Hardpoint(name, cp.ENGINE, (x, ENGINE_Y, LENGTH_M), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": 1.0 / 3.0, "radius_m": 24.0})
        out.append(_put("engines", dataclasses.replace(bell, hardpoints=(point,)), side))
        for k, (y, r) in enumerate(pipes):
            pipe = cs.round_body(f"engine_pipe_{k + 1}" + ("_r" if side == cp.RIGHT else "_c"), (x, y, face - 1.0), (x, y, 970.0), [(0.0, 0.0), (0.0, r), (17.0, r), (17.0, 0.0)], s, dark,
                                 sides=12, creases={1, 2}, skin=cp.SKIN_FITTING)
            out.append(_put("engines", pipe, side))
    return out

"""The Hyperion aft of the tower: the spine with its light cover, dark beam and truss, the hangar bump with the six Starfury bays, the reactor
module with the launch covers' roof, the fuel tanks in their frame and the engine block. Sizes are in ``ea_hyperion_dims.py``."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh, basis_from_z
from ..styles import Style
from . import capital as cp
from . import capital_bays as bays
from . import capital_lofts as lofts
from . import capital_solids as cs
from .ea_hyperion_dims import (
    AFT_BEAM_W, AFT_BEAM_Y, AFT_COVER_R, AFT_COVER_W, AFT_COVER_Y, AFT_RIDGE_W, AFT_RIDGE_Y, BEAM, BEAM_W, BEAM_Y, BLADE_Z, BLOCK_R, BLOCK_W, BLOCK_Y, BLOCK_Z, BUMP_TOP, BUMP_Z, CHORD_AFT, CHORD_FORE, CHORD_H, CHORD_W, COVER_Y, DARK, ENGINE_Y, FURY, FURY_BAY_DEPTH, FURY_BAY_MOUTH,
    FURY_BAY_WALL, FURY_BAY_Y, FURY_BAY_ZS, FURY_FRAME, FURY_FRAME_X, HULL, LENGTH_M, MODULE_W, MODULE_Y, MODULE_Z, NOZZLE_R, NOZZLE_X, PANEL, SPINE_W, STARFURIES_PER_BAY, TANK_R, TANK_X, TANK_YS,
    TANK_Z, at, put,
)  # fmt: skip

DOOR_COLOR = [0.24, 0.25, 0.27]  # the shutters, near the dark frames round them (sRGB)
COVER_R = 6.0  # the cover's rounded upper edges (03.jpg)
CUBE_PITCH, CUBE = 21.5, (7.0, 5.0)  # the blocks along the cover's foot (03.jpg): their pitch, length and height


# --- the spine and its truss -----------------------------------------------------------------------------------------------------
def _cover(name: str, rows: list[tuple[float, float]], s: Style, bottom: float = COVER_Y[0], half: float = SPINE_W, r: float = COVER_R) -> cp.Module:
    """A length of the light cover through (z, top) rows."""
    paint = lambda c, n: "hull_panel" if n[1] > 0.6 else "hull"  # noqa: E731
    rings = [lofts.ring(lofts.rounded(half, top, bottom, r, 0.4, steps=4), z) for z, top in rows]
    return lofts.shell(name, rings, s, paint, lofts.between([(z, lofts.octagon(half, top, bottom, r, 0.4)) for z, top in rows]))


def _beam(name: str, z0: float, z1: float, s: Style, half: float = BEAM_W, ys: tuple[float, float] = BEAM_Y) -> cp.Module:
    """The beam under the cover: ahead of the module wider than it, a ledge a side."""
    return cs.box(name, (-half, ys[0], z0), (half, ys[1], z1), s, BEAM)


def _cubes(name: str, z0: float, z1: float, s: Style) -> cp.Module:
    """The blocks along the cover's foot on the starboard ledge."""
    blocks = [cs.box("cube", (SPINE_W - 0.5, COVER_Y[0] - 0.2, z), (BEAM_W - 0.6, COVER_Y[0] + CUBE[1], z + CUBE[0]), s, BEAM) for z in np.arange(z0, z1 - CUBE[0], CUBE_PITCH)]
    return dataclasses.replace(cs.compound(name, blocks), skin=cp.SKIN_FITTING, shapes=(col.box(name, (0.5 * (SPINE_W + BEAM_W), COVER_Y[0] + 2.2, 0.5 * (z0 + z1)), (BEAM_W - SPINE_W, 4.4, z1 - z0)),))


def _bar(name: str, a: tuple[float, float, float], b: tuple[float, float, float], thick: tuple[float, float], s: Style, roles=BEAM) -> cp.Module:  # noqa: ANN001 - HullRoles
    """A straight member between two points in a plane square to x or y: ``thick`` across the plane and in it."""
    p, q = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    d = (q - p) / np.linalg.norm(q - p)
    out = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 1e-6 and abs(d[0]) > 1e-6 else np.array([1.0, 0.0, 0.0])
    side = np.cross(d, out)
    pts = [e + sx * 0.5 * thick[0] * out + sy * 0.5 * thick[1] * side for e in (p, q) for sx in (-1.0, 1.0) for sy in (-1.0, 1.0)]
    return cs.convex(name, pts, s, roles)


def _web(name: str, top: tuple[float, float], foot: tuple[float, float], s: Style) -> cp.Module:
    """A diagonal of the truss: a pair of slim bars side by side (03.jpg, Pasted image (6)), from (z, y) to (z, y)."""
    bars = [_bar("bar", (x, top[1], top[0]), (x, foot[1], foot[0]), (3.5, 3.5), s) for x in (-9.0, 9.0)]
    return cs.compound(name, bars)


def chord_y(z: float, table: list[tuple[float, float]]) -> float:
    """The lower chord's underside at ``z``."""
    return at(z, table)


def _chord(name: str, table: list[tuple[float, float]], s: Style) -> list[cp.Module]:
    out = []
    for k, ((za, ya), (zb, yb)) in enumerate(zip(table, table[1:], strict=False)):
        out.append(cs.convex(f"{name}_{k + 1}", [(x, y + dy, z) for z, y in ((za, ya), (zb, yb)) for x in (-CHORD_W, CHORD_W) for dy in (0.0, CHORD_H)], s, BEAM))
    return out


def truss(s: Style) -> list[cp.Module]:
    """The spine from the tower to the module: the cover up to the bump, the beam, the lower chord rising aft and the webs between them."""
    z1 = MODULE_Z[0] + 1.0
    out = [_cover("spine_cover_fore", [(BLADE_Z - 2.0, COVER_Y[1]), (BUMP_Z[0], COVER_Y[1])], s), _beam("spine_beam_fore", BLADE_Z - 2.0, z1, s), *_chord("chord_fore", CHORD_FORE, s)]
    for k, (top, foot) in enumerate(((741.0, 732.0), (706.0, 723.0), (681.0, 663.0), (623.0, 655.0))):
        out.append(_web(f"web_fore_{k + 1}", (top, BEAM_Y[0] + 1.0), (foot, chord_y(foot, CHORD_FORE) + CHORD_H - 2.0), s))
    return [put("truss", m) for m in out] + [put("truss", m, cp.RIGHT) for m in (_cubes("spine_cubes_fore_r", 611.0, 805.0, s), *lattice(s))] + hangar(s)


def lattice(s: Style) -> list[cp.Module]:
    """The starboard half of the flat frame ahead of the module, as the model has it: a cross beam, two rails back to the module and the
    braces between them and the spine."""
    y, z1 = 30.0, MODULE_Z[0] + 1.0
    return [cs.box("lattice_rail_r", (65.0, y - 3.5, 741.0), (69.0, y + 3.5, z1), s, BEAM), cs.box("lattice_front_r", (BEAM_W - 1.0, y - 3.4, 741.2), (68.9, y + 3.4, 745.2), s, BEAM),
            cs.box("lattice_inner_r", (45.5, y - 3.3, 742.0), (49.5, y + 3.3, z1), s, BEAM), _bar("lattice_long_r", (47.0, y, 743.0), (24.0, y, 664.0), (6.2, 4.0), s),
            _bar("lattice_short_r", (37.0, y, z1), (24.0, y, 758.0), (6.0, 3.6), s), _bar("lattice_cross_r", (48.0, y, 772.0), (66.5, y, 746.0), (5.8, 3.0), s),
            _bar("lattice_cross_aft_r", (48.0, y, 774.0), (66.5, y, 802.0), (5.6, 3.0), s)]


def hangar(s: Style) -> list[cp.Module]:
    """The hangar bump on the spine: solid between and round the Starfury bays, a cap over them, the wall between their backs, and the three
    starboard bays, each opening outward through its dark frame and holding one Starfury (the port ones are their twins)."""
    f0, f1, a1, a0 = BUMP_Z
    low = COVER_Y[1]
    half = FURY_BAY_MOUTH[0] / 2 + FURY_BAY_WALL
    lo = FURY_BAY_Y - FURY_BAY_MOUTH[1] / 2 - FURY_BAY_WALL
    hi = FURY_BAY_Y + FURY_BAY_MOUTH[1] / 2 + FURY_BAY_WALL
    first, last = FURY_BAY_ZS[0] - half, FURY_BAY_ZS[-1] + half
    out = [_cover("bump_fore", [(f0, low), (f0 + 8.0, low + 1.6), (f1 - 9.0, BUMP_TOP - 2.2), (f1, BUMP_TOP), (first, BUMP_TOP)], s),
           _cover("bump_aft", [(last, BUMP_TOP), (a1, BUMP_TOP), (a1 + 9.0, BUMP_TOP - 2.2), (a0 - 8.0, low + 1.6), (a0, low), (MODULE_Z[0] + 1.0, low)], s),
           _cover("bump_cap", [(first, BUMP_TOP), (last, BUMP_TOP)], s, hi), cs.box("bump_foot", (-SPINE_W, COVER_Y[0], first), (SPINE_W, lo, last), s, HULL)]
    for k, (za, zb) in enumerate(zip(FURY_BAY_ZS, FURY_BAY_ZS[1:], strict=False)):
        out.append(cs.box(f"bump_web_{k + 1}", (-SPINE_W, lo, za + half), (SPINE_W, hi, zb - half), s, HULL))
    back = FURY_FRAME_X - FURY_BAY_DEPTH - FURY_BAY_WALL
    out.append(cs.box("bump_core", (-back, lo, first), (back, hi, last), s, HULL))
    out = [put("truss", m) for m in out]
    outward = np.array([[0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]])  # a bay's way out (-z) turned to +x, its width along z
    fz, fy = FURY_FRAME[0] / 2, FURY_FRAME[1] / 2
    for k, z in enumerate(FURY_BAY_ZS):
        bay = bays.launch_bay(f"bay_fury_{k + 1}_r", FURY_BAY_MOUTH, FURY_BAY_DEPTH, s, FURY_BAY_WALL, lit=True, rim=False, door=True, metal=True)
        out.append(put("hangar_r", bay.transformed(outward, (FURY_FRAME_X, FURY_BAY_Y, z)).with_params(cp.BAY, craft=FURY, capacity=STARFURIES_PER_BAY).with_params(cp.DOOR, colour=DOOR_COLOR), cp.RIGHT))
        y0, y1 = FURY_BAY_Y - fy, FURY_BAY_Y + fy - 1.5
        for name, a, b, roles in (("fore", (y0, z - fz), (y1, z - half), DARK), ("aft", (y0, z + half), (y1, z + fz), DARK), ("top", (hi, z - half), (y1, z + half), DARK),
                                  ("foot", (y0, z - half), (lo, z + half), DARK)):
            out.append(put("hangar_r", cs.box(f"bay_frame_{k + 1}_{name}_r", (SPINE_W - 0.5, a[0], a[1]), (FURY_FRAME_X - (0.0 if name in ("fore", "aft") else 0.25), b[0], b[1]), s, roles), cp.RIGHT))
        for j, (dz, h) in enumerate(((-fz + 1.4, 12.0), (fz - 1.4, 9.0))):  # the machinery beside each door
            out.append(put("hangar_r", lofts.greeble(cs.box(f"bay_gear_{k + 1}_{j + 1}_r", (FURY_FRAME_X - 0.5, FURY_BAY_Y - 0.5 * h, z + dz - 0.7), (FURY_FRAME_X + 1.0, FURY_BAY_Y + 0.5 * h, z + dz + 0.7), s,
                                                            PANEL, skin=cp.SKIN_FITTING)), cp.RIGHT))
    return out


# --- the reactor module ----------------------------------------------------------------------------------------------------------
MODULE_R = 9.0


def _block(name: str, half: float, ys: tuple[float, float], zs: tuple[float, float], r: float, s: Style, vents: list[tuple[float, float, float, float]]) -> cp.Module:
    """A block with rounded long edges and a small bevel round each end face, dark end faces, and dark ``vents`` (z0, z1, y0, y1) painted
    into its flanks."""
    lo, hi = ys
    rows = [(zs[0], 1.6), (zs[0] + 1.6, 0.0), (zs[1] - 1.6, 0.0), (zs[1], 1.6)]
    rings = [lofts.ring(lofts.rounded(half - i, hi - i, lo + i, r - 0.5 * i, steps=8), z) for z, i in rows]
    hit = [(z, lofts.octagon(half, hi, lo, r)) for z in zs]

    def paint(c: np.ndarray, n: np.ndarray) -> str:
        if abs(n[2]) > 0.5:  # the bevel too: a light one would draw a pale rim round the dark face
            return "end_face"
        if any(a < c[2] < b and p < c[1] < q for a, b, p, q in vents) and abs(n[0]) > 0.7:
            return "bore"
        return "hull_panel" if n[1] > 0.7 else "hull"
    cuts = {(2, v) for a, b, _, _ in vents for v in (a, b)} | {(1, v) for _, _, p, q in vents for v in (p, q)}
    return lofts.shell(name, rings, s, paint, lofts.between(hit), cuts=sorted(cuts))


def _slats(name: str, half: float, vents: list[tuple[float, float, float, float]], s: Style) -> cp.Module:
    """Slim light bars across the vents, a little proud of the flank."""
    bars = [cs.box("slat", (half - 0.6, 0.5 * (p + q) - 0.5, a), (half + 0.35, 0.5 * (p + q) + 0.5, b), s, HULL) for a, b, p, q in vents]
    return lofts.greeble(dataclasses.replace(cs.compound(name, bars), skin=cp.SKIN_FITTING))


MODULE_VENTS = [(z, z + 13.0, y, y + 6.6) for y in (17.0, 27.0, 37.0, 47.0) for z in (830.0, 846.5, 863.0)]  # (6)


def module(s: Style) -> list[cp.Module]:
    """The reactor module: a broad block with rounded edges, louvred flanks and pipes over its end faces."""
    body = _block("module", MODULE_W, MODULE_Y, MODULE_Z, MODULE_R, s, MODULE_VENTS)
    z0, z1 = MODULE_Z
    right = [_slats("module_slats_r", MODULE_W, MODULE_VENTS, s)]
    # The paired light bars, the short ones under them and the dark pipes of (6), the same a side.
    for k, (x0, x1, y0, y1, deep, roles) in enumerate(((34.0, 60.0, 35.6, 38.4, 2.4, PANEL), (34.0, 60.0, 29.6, 32.4, 2.4, PANEL), (26.0, 36.0, 12.0, 15.0, 2.0, PANEL), (62.5, 65.5, 2.0, 26.0, 3.0, DARK),
                                                       (30.0, 66.0, 54.0, 57.0, 1.8, DARK), (52.0, 60.0, 42.0, 51.0, 1.4, DARK))):
        right.append(cs.box(f"module_front_{k + 1}_r", (x0, y0, z0 - deep), (x1, y1, z0 + 0.5), s, roles, skin=cp.SKIN_FITTING))
        if k < 4:
            right.append(cs.box(f"module_back_{k + 1}_r", (x0, y0, z1 - 0.5), (x1, y1, z1 + 0.8 * deep), s, DARK, skin=cp.SKIN_FITTING))
    return [put("reactor", body)] + [put("reactor", m if not m.covered else lofts.greeble(m), cp.RIGHT) for m in right]


# --- the aft spine and the tanks ---------------------------------------------------------------------------------------------------
def aft_spine(s: Style) -> list[cp.Module]:
    """The spine from the module to the engine block, its chord falling to the block's foot, the webs and the frame that holds the tanks."""
    z0, z1 = MODULE_Z[1] - 1.0, BLOCK_Z[0] + 1.0
    out = [_cover("spine_cover_aft", [(z0, AFT_COVER_Y[1]), (z1, AFT_COVER_Y[1])], s, AFT_COVER_Y[0], AFT_COVER_W, AFT_COVER_R),
           _beam("spine_beam_aft", z0, z1, s, AFT_BEAM_W, AFT_BEAM_Y), *_chord("chord_aft", CHORD_AFT, s),
           cs.box("spine_ridge_aft", (-AFT_RIDGE_W, AFT_COVER_Y[1] - 0.5, z0), (AFT_RIDGE_W, AFT_RIDGE_Y[1], z1), s, PANEL),
           lofts.greeble(cs.box("spine_rib_aft", (-AFT_RIDGE_W, AFT_RIDGE_Y[0], z0), (AFT_RIDGE_W, AFT_BEAM_Y[0] + 0.5, z1), s, BEAM))]
    for k, (top, foot) in enumerate(((947.0, 963.0), (982.0, 965.0), (1006.0, 1022.0), (1060.0, 1036.0))):
        out.append(_web(f"web_aft_{k + 1}", (top, AFT_BEAM_Y[0] + 1.0), (foot, chord_y(foot, CHORD_AFT) + CHORD_H - 2.0), s))
    right = [cs.box("tank_cross_r", (AFT_BEAM_W - 1.0, 29.0, 1012.0), (98.0, 35.5, 1019.0), s, BEAM), _bar("tank_strut_r", (55.0, 32.2, 1013.0), (13.0, 32.2, 935.0), (5.6, 4.0), s)]
    return [put("spine_aft", m) for m in out] + [put("spine_aft", m, cp.RIGHT) for m in right]


def _pipe(name: str, path: np.ndarray, radius: float, s: Style, role: str, sides: int = 10) -> cp.Module:
    """A round pipe along a row of points."""
    rings = []
    for k, p in enumerate(path):
        d = path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]
        turn = basis_from_z(d / np.linalg.norm(d))
        a = 2.0 * np.pi * np.arange(sides) / sides
        if k:  # keep the ring from twisting along the bend
            u = u - (u @ d) * d / (d @ d)  # noqa: F821 - carried from the ring before
        else:
            u = turn[:, 0]
        u = u / np.linalg.norm(u)
        v = np.cross(d / np.linalg.norm(d), u)
        rings.append(p + radius * (np.cos(a)[:, None] * u + np.sin(a)[:, None] * v))
    mesh: Mesh = lofts.shaded(lofts.skin(rings), [role] * len(lofts.skin(rings)), s, 70.0)
    steps = list(range(0, len(path) - 1, max(1, (len(path) - 1) // 6)))
    shapes = [col.capsule_between(f"{name}_{i}", path[i], path[min(i + max(1, (len(path) - 1) // 6), len(path) - 1)], radius) for i in steps]
    return cp.module(name, mesh, shapes, skin=cp.SKIN_NONE, fine=0.5)


def tanks(s: Style) -> list[cp.Module]:
    """The starboard fuel tanks: two long capsules of dark steel (6), the curved pipe that joins the noses, and their frame."""
    x, z0, z1 = TANK_X, TANK_Z, BLOCK_Z[0] + 1.0
    steel = s.material("tank_steel")
    out = []
    arc = [(TANK_R * (1.0 - np.cos(a)), TANK_R * np.sin(a)) for a in np.linspace(0.0, 0.5 * np.pi, 8)[1:]]
    for tag, y in zip(("top", "low"), TANK_YS, strict=True):
        out.append(cs.round_body(f"tank_{tag}_r", (x, y, z0), (x, y, z1), [(0.0, 0.0), *arc, (TANK_R + 0.6, TANK_R), (z1 - z0, TANK_R), (z1 - z0, 0.0)], s, steel, sides=32,
                                 creases={8, 9}, skin=cp.SKIN_FITTING))
    top, low = TANK_YS
    reach, r = 36.0, 22.0  # how far ahead of the noses the pipe runs, and its bends' radius
    bend = np.linspace(0.0, 0.5 * np.pi, 9)
    path = [(x, top, z0 + 1.5), (x, top, z0 - 0.4 * (reach - r))]
    path += [(x + 7.0 * np.sin(a) ** 2, top - r * (1.0 - np.cos(a)), z0 - (reach - r) - r * np.sin(a)) for a in bend]
    path += [(x + 7.0 * np.cos(a) ** 2, low + r * (1.0 - np.sin(a)), z0 - (reach - r) - r * np.cos(a)) for a in bend]
    path += [(x, low, z0 - 0.4 * (reach - r)), (x, low, z0 + 1.5)]
    out.append(_pipe("tank_pipe_r", np.array(path), 1.5, s, "hull_panel"))
    # The frame: a rail either side of the tanks and the post through both tanks' saddles.
    y, z = 32.2, 1014.0
    out += [cs.box("tank_rail_inner_r", (63.0, y - 3.1, z), (68.0, y + 3.1, z1), s, BEAM), cs.box("tank_rail_outer_r", (93.0, y - 3.1, z), (98.0, y + 3.1, z1), s, BEAM),
            _bar("tank_post_low_r", (69.0, y, z + 1.0), (69.0, -42.0, 1032.0), (4.0, 5.0), s)]
    for tag, y in zip(("top", "low"), TANK_YS, strict=True):
        ring_ = [(0.0, TANK_R - 0.5), (0.0, TANK_R + 1.1), (5.0, TANK_R + 1.1), (5.0, TANK_R - 0.5)]
        out.append(cs.round_body(f"tank_band_{tag}_r", (x, y, 1034.0), (x, y, 1039.0), ring_, s, s.material("spine_beam"), sides=32, creases={1, 2}, skin=cp.SKIN_FITTING))
    return [put("fuel_r", m, cp.RIGHT) for m in out]


# --- the engine block --------------------------------------------------------------------------------------------------------------
BLOCK_VENTS = [(z, z + 13.0, y, y + 11.0) for y in (-20.0, -3.5, 13.0, 29.5) for z in (1085.0, 1101.0, 1117.0)]  # (6)


def engines(s: Style) -> list[cp.Module]:
    """The engine block with its rounded edges and rows of vents, pipework on its front face, and the three ribbed bells."""
    z0, z1 = BLOCK_Z
    out = [put("engines", _block("engine_block", BLOCK_W, BLOCK_Y, BLOCK_Z, BLOCK_R, s, BLOCK_VENTS))]
    right = [_slats("engine_slats_r", BLOCK_W, BLOCK_VENTS, s)]
    # The light angles, the paired bars and the dark pipes of (6), the same a side.
    for k, (xa, xb, ya, yb, deep, roles) in enumerate(((62.0, 88.0, 63.5, 67.5, 3.0, PANEL), (50.0, 54.0, -28.0, 16.0, 3.0, PANEL), (50.0, 71.0, -31.5, -27.5, 3.0, PANEL),
                                                       (88.0, 125.0, 25.0, 28.5, 2.4, PANEL), (88.0, 125.0, 33.0, 36.5, 2.4, PANEL), (22.0, 25.0, -28.0, 58.0, 2.0, DARK), (25.0, 58.0, 57.0, 59.5, 1.8, DARK))):
        right.append(lofts.greeble(cs.box(f"engine_front_{k + 1}_r", (xa, ya, z0 - deep), (xb, yb, z0 + 0.5), s, roles, skin=cp.SKIN_FITTING)))
    lean = [(x + dx, y, z) for x, y in ((46.5, 39.0), (62.5, 66.0)) for dx in (0.0, 4.5) for z in (z0 - 2.6, z0 + 0.5)]
    right.append(lofts.greeble(cs.convex("engine_front_lean_r", lean, s, PANEL, skin=cp.SKIN_FITTING)))
    out += [put("engines", m, cp.RIGHT) for m in right]
    for name, part, x, side in (("engine_centre", "engine_bell", 0.0, cp.CENTRE), ("engine_r", "engine_bell_r", NOZZLE_X, cp.RIGHT)):
        point = cp.Hardpoint(name, cp.ENGINE, (x, ENGINE_Y, LENGTH_M), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                             {"share": 1.0 / 3.0, "radius_m": BELL_MOUTH_R, "throat": cp.throat(BELL_MOUTH_R, BELL_MOUTH_R, round(BELL_FLOOR_R / BELL_MOUTH_R, 3), BELL_DEPTH),
                              "housing": cp.housing(NOZZLE_R + 1.0, LENGTH_M - BLOCK_Z[1])})
        out.append(put("engines", dataclasses.replace(_main_bell(part, x, z1, s), hardpoints=(point,)), side))
        suffix = "_r" if side == cp.RIGHT else ""
        out.append(put("engines", _bell_ribs(f"engine_ribs{suffix}", x, z1, s), side))
    return out


BELL = [(0.0, 29.4), (9.0, 31.0), (20.0, 32.4), (32.0, 33.5), (43.9, NOZZLE_R)]  # the bell's outside, the model's last 44 m: behind the block's face, radius


BELL_MOUTH_R, BELL_FLOOR_R, BELL_DEPTH = round(NOZZLE_R - 1.5, 3), 21.5, 28.0  # its inside


def _main_bell(name: str, x: float, face: float, s: Style) -> cp.Module:
    dark, metal, inner, glow = s.material("hull_dark"), s.material("bell"), s.material("bell_inside"), s.material("nozzle_throat")
    length = LENGTH_M - face
    floor = length + 1.0 - BELL_DEPTH
    outer = [(d + 1.0, r) for d, r in BELL]
    profile = [(0.0, 0.0), (0.0, BELL[0][1]), *outer, (length + 1.0, BELL_MOUTH_R), (length - 10.0, 31.0), (length - 22.0, 28.0), (floor, BELL_FLOOR_R), (floor, 0.0)]
    mats = [dark, metal, *([metal] * 4), metal, inner, inner, inner, glow]
    root, mouth = (x, ENGINE_Y, face - 1.0), (x, ENGINE_Y, LENGTH_M)
    bell = cs.round_body(name, root, mouth, profile, s, mats, sides=48, creases={1, 6, 7, 10}, skin=cp.SKIN_FITTING, hollow_from=8)
    middle = length - 9.0
    hits = lofts.bell_hits(name, root, mouth, (length - 21.7, 32.4), [(length - 21.7, middle, 28.2, 33.6), (middle, length + 1.0, 30.8, NOZZLE_R)], sectors=8)
    return lofts.bored(dataclasses.replace(bell, shapes=hits), root, mouth, [(floor, BELL_FLOOR_R), (length - 22.0, 28.0), (length - 10.0, 31.0), (length + 1.0, BELL_MOUTH_R), (length + 2.0, BELL_MOUTH_R)])


def _bell_ribs(name: str, x: float, face: float, s: Style) -> cp.Module:
    """The bell's light ribs along it and the hoops round it."""
    role = "bell_rib"
    tris = []
    for k in range(16):
        a = 2.0 * np.pi * k / 16
        c, d = np.cos(a), np.sin(a)
        out, side = np.array([c, d, 0.0]), np.array([-d, c, 0.0])
        rings = [np.array([p + out * h + side * w for h, w in ((-0.4, -0.55), (0.55, -0.4), (0.55, 0.4), (-0.4, 0.55))]) for p in ((np.array([x + r * c, ENGINE_Y + r * d, face + z])) for z, r in BELL)]
        tris.append(lofts.skin(rings))
    for z, r in ((20.0, 32.4), (43.5, NOZZLE_R)):
        hoop = [np.array([(x + (r + h) * np.cos(a), ENGINE_Y + (r + h) * np.sin(a), face + z + w) for h, w in ((-0.4, -0.5), (0.6, -0.4), (0.6, 0.4), (-0.4, 0.5))]) for a in np.linspace(0.0, 2.0 * np.pi, 49)]
        tris.append(lofts.skin(hoop, (False, False)))
    skin = np.concatenate(tris)
    m = cp.module(name, lofts.shaded(skin, [role] * len(skin), s), [col.box(name, (x, ENGINE_Y, face), (1.0, 1.0, 1.0))], skin=cp.SKIN_NONE)
    return lofts.greeble(m)


__all__ = ["BLOCK_VENTS", "MODULE_VENTS", "aft_spine", "chord_y", "engines", "hangar", "lattice", "module", "tanks", "truss"]

"""The Omega's bow face (M10-T68, the spec's ``probe`` and ``bow_face`` regions, z 0 to 260): the bulbed barrel under the bow,
the bow block round the launch bay, the bay's hall, the three-panel shields and the face's fittings (the keel blocks, the
pill tanks under the bay, the bars across the slots beside it, the dorsal and keel masts).

The bulbed barrel is not a gun (the maintainer): it is the lone sensor boom, port and low. The bay's hall is the launch bay
for all 32 Starfuries, open to the bow above the pill tanks (the maintainer, 2026-11-21); it and the bay's corner fillets are
the bow's open interior (T72's interior layer, Q68). Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_bays as bays
from . import capital_fittings as fittings
from . import capital_solids as cs
from . import ea_omega as om
from .capital_hull import HullRoles
from .ea_omega_marks import BEACONS

REGION = "bow_face"
METAL = HullRoles(side="bay_metal", deck="bay_metal", keel="bay_metal", cap="bay_metal")
INTERIOR_MODULES = ("bay_fore",)  # T72's interior layer (Q68): the bow's open interior
BEACON_REACH = 4.0  # a fitting this near a beacon carries it
# The forward thrusters' mouths (the ring tanks' bores, wall and floor) dark as a cold nozzle's throat, so both read as openings
# whichever way the light falls (review 14: the lit one read as a solid oval).
RETRO_BELL = (0.9, 14.0)  # how the ovals' fire fills them as they brake: its floor against the mouth, and how deep it stands, m
THROAT = {om.loft.HOLE: "bore", om.loft.HOLE_END: "bore"}
# The name letter on the lower shield panel's outer face: the panel's top and bottom edges (y, z from, to), its tip's x, how far
# up the panel the letter's middle sits and its z (the Agamemnon's).
LOWER_PANEL = (66.0, (-55.6, 187.0, 358.0), (-195.6, 209.0, 270.0))
LOWER_TIP_X, MARK_AT, MARK_Z = 24.0, 0.325, 238.9


def shield_mark() -> cp.Hardpoint:
    """The name letter in the hull's own gray rimmed in black at the bottom of the starboard shield, on the lower panel's outer face
    (its port twin follows the panel)."""
    x, (ty, tz0, tz1), (by, bz0, bz1) = LOWER_PANEL
    along = np.array([x - LOWER_TIP_X, ty - by, 0.5 * (tz0 + tz1) - 0.5 * (bz0 + bz1)])
    normal = np.cross([0.0, 0.0, 1.0], np.array([LOWER_TIP_X - x, by - ty, bz0 - tz0]))
    normal = normal / np.linalg.norm(normal) * (1.0 if normal[0] > 0.0 else -1.0)
    up = np.array([0.0, 1.0, 0.0]) - normal[1] * normal
    at = np.array([LOWER_TIP_X, by, 0.5 * (bz0 + bz1)]) + MARK_AT * along
    at[2] = MARK_Z
    return fittings.hull_mark("mark_initial_r", at, normal, up / np.linalg.norm(up), om.MARK_HEIGHT_M, colour=om.HULL_GRAY, outline=True)


def renegade_x(name: str, at: tuple[float, float, float], normal: tuple[float, float, float], up: tuple[float, float, float]) -> cp.Hardpoint:
    """One of the renegades' small red X paint marks (M10-T02), shown only on a renegade ship."""
    return fittings.hull_mark(name, at, normal, up, om.X_HEIGHT_M, colour=om.RENEGADE_RED, text="X", only_faction="renegades")


def shields(s: Style) -> list[cp.Module]:
    """The starboard shield's three panels (lower, vertical, upper; their port twins follow), the vertical one wearing the
    renegades' X between the name and the emblem, the lower one the name letter."""
    marks = {"shield_lower_r": (shield_mark(),), "shield_mid_r": (renegade_x("mark_x_r", (66.0, 4.0, 264.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)),)}
    table = next(t for t in om.loft.region(REGION)["shells"] if t["name"] == "shield_r")
    out = []
    for name, hull in zip(("shield_lower_r", "shield_mid_r", "shield_upper_r"), table["hulls"], strict=True):
        m = cs.convex(name, hull, s, om.PLAIN)
        out.append(dataclasses.replace(m, hardpoints=marks.get(name, ())).in_section("bow").on_side(cp.RIGHT))
    return out


def bay(s: Style) -> list[cp.Module]:
    """The launch bay: its hall lined in grey metal and lit red (no rim, no door: Q64) and the fillets that make its mouth the
    spec's octagon. The hall's hardpoint is the bow's launch point."""
    hall = bays.launch_bay("bay_fore", om.BAY_MOUTH, om.BAY_DEPTH, s, om.BAY_WALL, lit=True, rim=False, metal=True)
    hall = hall.transformed(np.eye(3), (0.0, om.BAY_Y, om.BAY_MOUTH_Z)).with_params(cp.BAY, craft=om.CRAFT, capacity=om.STARFURIES)
    out = [hall.in_section("bow")]
    w, h, c = 0.5 * om.BAY_MOUTH[0], 0.5 * om.BAY_MOUTH[1], om.BAY_CORNER
    for tag, sy in (("top", 1.0), ("low", -1.0)):
        fillet = cs.prism(f"bay_fore_fillet_{tag}_r", [(w, om.BAY_Y + sy * h), (w - c, om.BAY_Y + sy * h), (w, om.BAY_Y + sy * (h - c))],
                          om.BAY_MOUTH_Z, om.BAY_MOUTH_Z + om.BAY_DEPTH, s, METAL)
        out.append(fillet.in_section("bow").on_side(cp.RIGHT))
    return out


def _carries_beacon(lo: np.ndarray, hi: np.ndarray) -> bool:
    """A fitting a red beacon stands at the tip of (``parts/ea_omega_marks.BEACONS``)."""
    return any(float(np.linalg.norm(np.maximum(0.0, np.maximum(lo - at, np.asarray(at) - hi)))) < BEACON_REACH for _, at, _, _ in BEACONS)


def _letter_board(lo: np.ndarray, hi: np.ndarray) -> bool:
    """The raised board behind the name letter on either lower shield panel, which the show leaves off (Q109): the letter is
    painted flush on the panel."""
    at = np.asarray(shield_mark().position, dtype=float)
    return any(bool(np.all(lo <= p) and np.all(p <= hi)) for p in (at, at * np.array([-1.0, 1.0, 1.0])))


def retro_point(name: str) -> cp.Hardpoint:
    """The braking engine in one of the two ovals (``retro_r``, ``retro_l``), at its mouth: half of the ship's braking thrust."""
    at, ahead, width, height = om.THRUSTER_MOUTHS[0 if name == "retro_r" else 1]
    half_w, half_h = 0.5 * width, 0.5 * height
    return cp.Hardpoint(name, cp.RETRO, at, tuple(-v for v in ahead), (0.0, 1.0, 0.0),
                        {"share": 0.5, "radius_m": cp.slot_radius(half_w, half_h), "throat": cp.throat(half_w, half_h, *RETRO_BELL, slot=True)})


def face_fittings(s: Style) -> list[cp.Module]:
    """The face's fittings by section, the two pill tanks (rings, measured as the shaped pieces with collision of their own) as
    parts of their own (``retro_r`` and its twin), and the masts' tips that carry the beacons; not the letter's board."""
    out = []
    keep = []
    tips = []
    for p in om.loft.region(REGION)["pieces"]:
        lo, hi = np.asarray(p[0:3]), np.asarray(p[3:6])
        if _letter_board(lo, hi):
            continue
        if _carries_beacon(lo, hi):
            tips.append(p)
        elif om.bay_clear(lo, hi):
            keep.append(p)
    for k, p in enumerate(tips):  # covered: the beacons at the masts' and the barrel's tips stand on their collision
        name = f"mast_tip_{k + 1}"
        tris = om.loft.piece_triangles(np.asarray(p[0:3]), np.asarray(p[3:6]), int(p[6]))
        mesh = om._mesh(tris, om.PANEL, s)
        out.append(cp.module(name, mesh, [col.box_around(name, mesh.vertices)]).in_section("bow").on_side(cp.LONE))
    shaped = []
    for t in om.shaped_fittings(REGION):  # the masts, shaped, that carry the beacons: covered as the tips
        tris = om.loft.shell_triangles(t)
        if _carries_beacon(tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)):
            name = "mast_top" if float(tris[:, :, 1].mean()) > 0.0 else "mast_keel"
            mesh = om._mesh(tris, om.PANEL, s)
            out.append(cp.module(name, mesh, [col.hull(name, mesh.vertices)]).in_section("bow").on_side(cp.LONE))
        else:
            shaped.append(t)
    out += om.fitting_list("bow_fittings", keep, s, shaped=shaped)
    for table in om.loft.region(REGION)["shells"]:
        if table["name"].startswith("piece_") and table.get("covered", False):  # the ring tanks: the fuel section's collision
            tris, tags = om.loft.shell_parts(table)
            name = "retro_r" if float(tris[:, :, 0].mean()) > 0.0 else "retro_l"
            shapes = [col.hull(f"{name}_{k}", g) for k, g in enumerate(om.loft.hull_groups(table)) if om._solid(g)]
            tank = cp.module(name, om._mesh(tris, om.PANEL, s, THROAT, tags), shapes).in_section("fuel").on_side(cp.LONE)
            out.append(dataclasses.replace(tank, hardpoints=(retro_point(name),)))
    return out


def _throat() -> np.ndarray:
    """The walls between the hole in the bow's face and the hall's mouth behind it: the block's own, run on to the hall's front."""
    tris, tags = om.loft.shell_parts(next(t for t in om.loft.region(REGION)["shells"] if t["name"] == "bow_block"))
    walls = tris[(tags == om.loft.HOLE) & (tris[..., 2].max(axis=1) < om.BAY_MOUTH_Z)]
    walls[..., 2] = np.where(walls[..., 2] > walls[..., 2].min() + 1.0, om.BAY_MOUTH_Z, walls[..., 2])
    return walls


def _with_throat_sides(block: cp.Module) -> cp.Module:
    """The block with its throat's two sides solid: the hall's own walls begin behind them."""
    front = float(_throat()[..., 2].min())
    x, depth = 0.5 * (om.BAY_MOUTH[0] + om.BAY_WALL), om.BAY_MOUTH_Z - front
    sides = [col.box(f"throat_{side}", (at, om.BAY_Y, front + 0.5 * depth), (om.BAY_WALL, om.BAY_MOUTH[1], depth)) for side, at in (("right", x), ("left", -x))]
    return dataclasses.replace(block, shapes=(*block.shapes, *sides))


def modules(s: Style) -> list[cp.Module]:
    """The bow face's modules: the sensor boom, the bow block (the frame round the bay), the bay, the shields and the fittings."""
    # The hall is a little wider than the block's own hole: what of the block lies in it would show in the bay as openings, and the
    # block's back stands inside the command block. Both are left out.
    half = 0.5 * np.array(om.BAY_MOUTH)
    hall = np.array([-half[0], om.BAY_Y - half[1], om.BAY_MOUTH_Z - 0.5]), np.array([half[0], om.BAY_Y + half[1], om.BAY_BACK_Z])
    shells = om.shell_modules(REGION, s, {"probe_bulb": [("sensor_boom", "", "bow")], "bow_block": [("bay_fore_frame", "", "bow")]},
                              hole_elsewhere=("bow_block",), hidden={"bow_block": (om.loft.CAP_AFT,)}, more={"bow_block": (_throat(), om.loft.OUTER)},
                              within={"bow_block": hall})
    return [_with_throat_sides(m) if m.name == "bay_fore_frame" else m for m in shells] + [*bay(s), *shields(s), *face_fittings(s)]


__all__ = ["INTERIOR_MODULES", "LOWER_PANEL", "bay", "face_fittings", "modules", "renegade_x", "shield_mark", "shields"]

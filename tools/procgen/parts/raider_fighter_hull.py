"""The Delta-V raider's hull as fighter parts: its source model's own faces (``parts/raider_fighter_source.py``), painted by part, with
each part's collision.

Authored frame: x to starboard, y up from the wing's middle plane, z aft from the nose; meters. The middle parts are drawn whole, the others
on the starboard side; the generator mirrors those to port.
"""

from __future__ import annotations

from collections.abc import Iterable

import numpy as np

from ..core.geometry import Mesh
from ..core.primitives import lathe
from ..styles import Style
from . import Anchor, Collision, Part
from . import raider_fighter_source as source
from .braking_nozzles import BrakingNozzle
from .narn_frazi_hull import mesh_of

EYE = (0.0, 1.30, 7.60)  # the pilot's, behind the windscreen
HALF_SPAN_M = 17.359
# The guns stand in the notch of the wing's leading edge, their bores ahead: (x, y, z) of each muzzle.
INNER_MUZZLE, OUTER_MUZZLE = (6.160, 0.0085, 5.800), (6.808, 0.0005, 5.823)
# The outer gun round its axis, (z, radius) from its foot out to the muzzle and back down the bore: the model's rim is folded over itself.
OUTER_GUN = ((6.82, 0.145), (6.46, 0.145), (6.37, 0.24), (5.95, 0.24), (5.84, 0.215), (5.823, 0.195), (5.823, 0.175), (5.95, 0.17), (6.05, 0.12),
             (6.20, 0.12), (6.46, 0.09), (6.46, 0.0))  # fmt: skip
OUTER_GUN_BORE_FROM, GUN_SIDES = 6, 28
BORE_RADIUS_M = 0.09  # the inner gun's faces inside this are its bore
# The engines' jets: the drive's between the open bays at the stern, behind the wedge on the wing's edge; the braking one in the intake.
MAIN_AT, MAIN_RADIUS_M = (2.295, 0.0, 15.045), 0.36886
RETRO_AT = (2.32171, 0.0, 6.835)
# Its nozzle, ahead of it in the wing's leading edge: at the intake itself the jet would burn inside the wing.
BRAKE = BrakingNozzle((RETRO_AT[0], RETRO_AT[1], 1.84), 0.15, 3.0, foot=1.3, collar=1.3)
# What the drive's light shows through on each housing, behind the vanes above and below the jet: middle, half its size, the corners' radius.
SLITS = (("upper", (2.30, 0.677, 13.12)), ("lower", (2.30, -0.623, 13.12)))
SLIT_HALF_M, SLIT_CORNER_M = (1.03, 0.265), 0.15
STERN_Z = 13.16  # the engine housings' flat stern
BAY_X, BAY_Y, BAY_Z = (1.15, 3.62), 1.13, (11.9, 13.12)  # inside these the housings' faces are the walls of the engine bays
BAY_FLOOR_Z = 12.45  # and those looking aft ahead of here their glowing floors, behind the vanes
TAIL_BACK_M = 0.007  # the tail's frame, set back so that its end and the hump's do not lie in one plane and flicker
CANOPY_Y, CANOPY_AFT_Z = 0.94, 8.2  # the ridge above and ahead of these is the canopy's frame, which the cockpit view leaves out for its own bars
SKIN_Y = 0.95  # farther than this from the wing's plane, a face looking away from it is the housing's outer skin, not a bay's wall
CHANNEL_X, CHANNEL_Z = 0.475, (2.3, 6.80)  # the sunk floor along the ridge's top before the windscreen
PANE_X, PANE_Z = 0.42, (6.85, 7.45)
STERN_BOX_X, STERN_BOX_Z = 3.72, 12.6  # the wing inboard and aft of these is the floor of the open box between the housings' cheeks
STERN_WALL_Z = 13.1  # the housings' faces looking aft or inward behind here are that box's walls

# The parts and the shells each draws; in a middle part, a shell beside the middle line is drawn on both its sides.
MIDDLE = {"hump": ("ridge",), "tail": ("tray", "keel_box", "keel_fin", "tail_frame", "tail_pipe", "tail_fitting")}
SIDED = {"wing": ("wing", "cut"), "gun_bay": ("gun_bay", "gun_plug"), "inner_gun": ("inner_gun",), "outer_gun": (), "nacelle": ("body",),
         "vanes": ("vane",), "stern": ("ramp", "ramp_foot", "cheek", "louvre", "pod", "pod_core")}  # fmt: skip
GROUPS = {"hump": "hump", "tail": "hump", "wing": "wing", "gun_bay": "wing", "inner_gun": "wing", "outer_gun": "wing", "brake": "wing", "nacelle": "nacelle",
          "vanes": "nacelle", "stern": "nacelle"}  # fmt: skip
PAINT = {"wing": "hull", "ridge": "hull", "body": "hull", "ramp": "hull_metal", "pod": "hull_metal", "tray": "hull_metal", "keel_fin": "hull_metal",
         "tail_frame": "hull_panel", "inner_gun": "barrel", "tail_pipe": "nozzle",
         "pod_core": "bore", "gun_plug": "bore", "vane": "vane"}  # fmt: skip

# The collision boxes, (name, middle, size): the wing in steps along the leading edge, the ridge, the engine housing.
WING_BOXES = tuple((f"step_{k}", (3.47166 * (k + 0.5), 0.0, z), (3.47166, thick, length)) for k, (z, thick, length) in enumerate(
    ((7.37726, 0.73773, 14.75454), (9.5723, 0.73773, 12.85538), (11.14461, 0.73773, 9.71077), (12.71691, 0.73773, 6.56615), (14.28922, 0.61056, 3.42153))))
HUMP_BOX = ("", (0.0, 0.17359, 7.59424), (1.95281, 3.29807, 15.1885))
NACELLE_BOX = ("", (2.86412, 0.0868, 10.92486), (4.86032, 3.0811, 8.18009))
COLLISION = {"wing": WING_BOXES, "hump": (HUMP_BOX,), "nacelle": (NACELLE_BOX,)}


def _flat(soup: np.ndarray) -> np.ndarray:
    """Each face's own normal."""
    n = np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
    return n / np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)


def _within(values: np.ndarray, span: tuple[float, float]) -> np.ndarray:
    return (values > span[0]) & (values < span[1])


def in_bays(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Which points of the engine housings lie on the walls of the engine bays."""
    x, y = np.abs(points[:, 0]), np.abs(points[:, 1])
    skin = (y > SKIN_Y) & (normals[:, 1] * np.sign(points[:, 1]) > 0.7)
    return _within(x, BAY_X) & (y < BAY_Y) & _within(points[:, 2], BAY_Z) & ~skin


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, but for the wing's plated edges, the glass, the canopy's frame, the engine bays
    with their glowing floors, the walls of the open stern, and the bores."""
    n, c = _flat(soup), soup[..., :3].mean(axis=1)
    x = np.abs(c[:, 0])
    role = np.full(len(soup), PAINT.get(name, "hull_dark"), dtype=object)
    if name == "wing":
        role[np.abs(n[:, 1]) < 0.35] = "hull_panel"
        role[(x < STERN_BOX_X) & (c[:, 2] > STERN_BOX_Z)] = "hull_dark"
    elif name == "ridge":
        role[(c[:, 1] > CANOPY_Y) & (c[:, 2] < CANOPY_AFT_Z)] = "canopy_frame"
        role[(x < CHANNEL_X) & _within(c[:, 2], CHANNEL_Z) & (n[:, 1] > 0.95) & (soup[..., 1].max(axis=1) < CANOPY_Y)] = "nose_glass"
        role[(x < PANE_X) & _within(c[:, 2], PANE_Z) & _within(n[:, 1], (0.4, 0.75)) & (n[:, 2] < -0.6)] = "canopy_glass"
    elif name == "body":
        bay = in_bays(c, n)
        role[bay] = "hull_dark"
        role[bay & (c[:, 2] < BAY_FLOOR_Z) & (n[:, 2] > 0.8)] = "nozzle_throat"
        inside = (n[:, 2] > 0.3) | (n[:, 0] * np.sign(c[:, 0]) < -0.4)
        role[~bay & inside & (np.abs(n[:, 1]) < 0.75) & (x < STERN_BOX_X + 0.1) & (c[:, 2] > STERN_WALL_Z)] = "hull_dark"
    elif name == "inner_gun":
        reach = np.sqrt((soup[..., 0] - INNER_MUZZLE[0]) ** 2 + (soup[..., 1] - INNER_MUZZLE[1]) ** 2).max(axis=1)
        role[reach < BORE_RADIUS_M] = "bore"
    return role


def _split(name: str, soup: np.ndarray) -> list[np.ndarray]:
    """The ridge cut along the edges of the canopy's frame, so that the cockpit view leaves out whole faces only; the wing round the open
    stern's floor, which is painted apart."""
    if name == "wing":
        inner, outer = (source.clipped(soup, 0, STERN_BOX_X, above=above) for above in (False, True))
        return [source.clipped(inner, 2, STERN_BOX_Z, above=False), source.clipped(inner, 2, STERN_BOX_Z, above=True), outer]
    if name != "ridge":
        return [soup]
    low, high = (source.clipped(soup, 1, CANOPY_Y, above=above) for above in (False, True))
    return [low, source.clipped(high, 2, CANOPY_AFT_Z, above=False), source.clipped(high, 2, CANOPY_AFT_Z, above=True)]


def _part_soup(kinds: Iterable[str], middle: bool) -> tuple[np.ndarray, np.ndarray]:
    """The faces of a part's shells and their roles; a middle part's shells beside the middle line on both sides."""
    soups, roles = [], []
    for name, soup in source.drawn():
        if name not in kinds or not len(soup):
            continue
        for side in (soup, source.mirrored(soup)) if middle and soup[..., 0].min() > 0.0 else (soup,):
            for piece in _split(name, side):
                soups.append(piece)
                roles.append(roles_of(name, piece))
    return np.concatenate(soups), np.concatenate(roles)


def _outer_gun(style: Style) -> Mesh:
    barrel, bore = style.material("barrel"), style.material("bore")
    profile = [(-z, r) for z, r in OUTER_GUN]  # a lathe's profile runs aft; it is turned round to look ahead
    mesh = lathe(profile, GUN_SIDES, [barrel if k < OUTER_GUN_BORE_FROM else bore for k in range(len(profile) - 1)],
                 creases=range(1, len(profile) - 1))  # fmt: skip
    ahead = mesh.transformed(np.diag([-1.0, 1.0, -1.0]))
    return ahead.translated((OUTER_MUZZLE[0], OUTER_MUZZLE[1], 0.0))


def _anchors(name: str) -> dict[str, Anchor]:
    ahead, aft = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
    return {
        "hump": {"eye": Anchor(EYE, ahead)},
        "inner_gun": {"muzzle": Anchor(INNER_MUZZLE, ahead)},
        "outer_gun": {"muzzle": Anchor(OUTER_MUZZLE, ahead)},
        "nacelle": {"main": Anchor(MAIN_AT, aft), "retro": Anchor(RETRO_AT, ahead), "stern": Anchor((MAIN_AT[0], 0.0, STERN_Z), aft),
                    "axis_centre": Anchor((RETRO_AT[0], 0.0, 0.5 * (MAIN_AT[2] + RETRO_AT[2])))},
    }.get(name, {})


def parts(style: Style) -> tuple[list[Part], list[Part]]:
    """The middle parts and the starboard ones, each with its named points and its collision."""
    out: tuple[list[Part], list[Part]] = ([], [])
    for group, table, middle in ((out[0], MIDDLE, True), (out[1], SIDED, False)):
        for name, kinds in table.items():
            mesh = mesh_of(*_part_soup(kinds, middle), style) if kinds else _outer_gun(style)
            if name == "tail":
                mesh = mesh.translated((0.0, 0.0, TAIL_BACK_M))
            boxes = [Collision("box", at, size=size, name=label) for label, at, size in COLLISION.get(name, ())]
            group.append(Part(name, mesh, _anchors(name), boxes, group=GROUPS[name]))
    return out


__all__ = ["BRAKE", "CANOPY_AFT_Z", "CANOPY_Y", "EYE", "HALF_SPAN_M", "INNER_MUZZLE", "MAIN_AT", "MAIN_RADIUS_M", "MIDDLE", "OUTER_MUZZLE", "RETRO_AT",
           "SIDED", "STERN_Z", "in_bays", "parts", "roles_of"]

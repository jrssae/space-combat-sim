"""The Narn Frazi's hull as fighter parts: its source model's own faces (``parts/narn_frazi_source.py``), painted by part, with each part's
collision.

Authored frame: x to starboard, y up from the model's middle, z aft from the wing prongs' tips; meters. The middle parts are drawn whole, the
others on the starboard side; the generator mirrors those to port.
"""

from __future__ import annotations

from collections.abc import Iterable

import numpy as np

from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Anchor, Collision, Part
from . import narn_frazi_source as source
from .frazi import fitted_box, yaw_basis

# Where the parts of the ship are, starboard where there are two.
EYE = (0.0, 1.0, 6.0)  # the pilot's
MUZZLE = source.MUZZLE
RETRO_AT, RETRO_RADIUS_M = (1.845, -0.211, 6.93), 0.23
NOZZLE_AT, NOZZLE_HALF_M = (1.673, 0.54, 15.25), (0.565, 0.21)
NOZZLE_FLOOR_Z = 14.80
NOZZLE_MOUTH_HALF_M, NOZZLE_LEAN_DEG = (0.72, 0.343), -5.0  # its flare's round-ended mouth, and how far the right one's width turns from level
ENGINE_FRONT_Z = 12.95
JET_UP_AT, JET_DOWN_AT, JET_RADIUS_M = (1.76, 1.26, 14.47), (1.68, -0.19, 14.47), 0.11  # the mouth of their housings
# The outline's outer edge, (z, x): the forward prong's tip, the wing's corner, the aft prong's end inside the fin.
OUTLINE = ((0.0, 2.66), (11.4, 5.49), (11.7, 5.51), (20.3, 2.62))
# A fin from the side, (y, z), going round it.
FIN = ((0.54, 16.34), (2.29, 18.14), (2.29, 20.26), (0.43, 22.0), (0.16, 22.0), (-2.29, 19.90), (-2.29, 17.53), (0.04, 16.34))
FIN_ROOT_X, FIN_ROOT_Y = 2.62, 0.29
CANOPY_AFT_Z = 7.05  # the cockpit's outside ahead of here is the canopy's frame, which the cockpit view leaves out for its own bars

# The parts and the shells each draws; a shell beside the middle line is drawn on both its sides.
MIDDLE = {"body": ("body",), "cockpit": ("cockpit", "glass", "window_side", "window_top", "roof_vent"),
          "spine": ("spine", "spine_floor", "spine_mast", "spine_step", "belly_pipe", "belly_ring")}  # fmt: skip
SIDED = {"wing": ("wing", "side_rib", "strake"), "fin": ("fin", "fin_lamp", "fin_strip"),
         "housing": ("housing", "housing_plate", "housing_tube", "housing_frame", "housing_strip", "housing_fin"),
         "gun": ("gun", "gun_floor", "gun_foot", "gun_fin"), "tank": ("tank",),
         "engine": ("engine", "nozzle", "jet_up", "jet_down", "engine_fin")}  # fmt: skip
PAINT = {
    "body": "hull", "wing": "hull", "strake": "hull", "fin": "hull", "cockpit": "hull", "spine": "hull", "spine_mast": "hull_dark",
    "glass": "canopy_glass", "window_side": "canopy_glass", "window_top": "canopy_glass", "fin_lamp": "fin_lamp", "fin_strip": "hull_dark",
    "gun": "barrel", "gun_floor": "gun_glow", "gun_foot": "hull_panel", "housing": "hull_panel", "housing_strip": "hull_panel", "housing_tube": "barrel",
    "tank": "hull_panel", "engine": "hull_panel", "nozzle": "nozzle", "jet_up": "hull_panel", "jet_down": "hull_panel", "spine_step": "hull_panel",
}  # fmt: skip


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def _flat(soup: np.ndarray) -> np.ndarray:
    """Each face's own normal."""
    return _unit(np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3]))


def _toward(soup: np.ndarray, x: float, y: float) -> np.ndarray:
    """Whether each face looks in at the line along the ship through (x, y)."""
    c, n = soup[..., :3].mean(axis=1), _flat(soup)
    return (c[:, 0] - x) * n[:, 0] + (c[:, 1] - y) * n[:, 1] < 0.0


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, but for the walls the guns and engines stand before, the bores, the nozzles'
    insides, the ports in the tanks and the canopy's frame."""
    n, c = _flat(soup), soup[..., :3].mean(axis=1)
    role = np.full(len(soup), PAINT.get(name, "hull_dark"), dtype=object)
    if name in ("body", "wing"):
        role[(np.abs(n[:, 2]) > 0.9) & (np.abs(c[:, 0]) < 3.2) & (c[:, 2] > 5.0)] = "hull_dark"
    elif name == "cockpit":
        role[c[:, 2] < CANOPY_AFT_Z] = "canopy_frame"
    elif name == "gun":
        reach = hypot(soup[..., 0] - MUZZLE[0], soup[..., 1] - MUZZLE[1]).max(axis=1)
        role[(reach < source.BORE_RADIUS_M) & (soup[..., 2].max(axis=1) > MUZZLE[2] + 0.05)] = "bore"
    elif name == "nozzle":
        role[_toward(soup, NOZZLE_AT[0], NOZZLE_AT[1]) & (np.abs(n[:, 2]) < 0.95)] = "nozzle_throat"
    elif name == "engine":
        inside = (np.abs(c[:, 0] - NOZZLE_AT[0]) < 0.8) & (np.abs(c[:, 1] - NOZZLE_AT[1]) < 0.45)
        role[inside & (c[:, 2] > 14.7) & (c[:, 2] < 14.95)] = "nozzle_throat"
    elif name == "tank":
        reach = hypot(c[:, 0] - RETRO_AT[0], c[:, 1] - RETRO_AT[1])
        role[(reach < RETRO_RADIUS_M) & (c[:, 2] < 7.6)] = "bore"
    return role


def mesh_of(soup: np.ndarray, role: np.ndarray, s: Style) -> Mesh:
    """A soup with normals as a mesh in its faces' paints; corners alike in place and normal are one vertex, so neighbors unwrap into one
    chart."""
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    corners = soup.reshape(-1, 6)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-4), np.round(corners[:, 3:] / 0.02)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    vertices, normals = np.round(corners[first, :3], 4), _unit(corners[first, 3:])
    faces = faces.reshape(-1, 3)
    at = vertices[faces]
    cross = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    keep = np.sqrt((cross * cross).sum(axis=1)) > 1e-7
    return Mesh(vertices, faces[keep], np.array([index[r] for r in role])[keep], tuple(s.material(r) for r in names), vertex_normal=normals)


def _part_soup(kinds: Iterable[str], middle: bool) -> tuple[np.ndarray, np.ndarray]:
    """The faces of a part's shells and their roles; a middle part's shells beside the middle line on both sides."""
    soups, roles = [], []
    for name, soup in source.drawn():
        if name not in kinds or not len(soup):
            continue
        for side in (soup, source.mirrored(soup)) if middle and soup[..., 0].min() > 0.0 else (soup,):
            soups.append(side)
            roles.append(roles_of(name, side))
    return np.concatenate(soups), np.concatenate(roles)


# --- collision -----------------------------------------------------------------------------------------------------------------------
def _slab(soup: np.ndarray, axis: int, lo: float, hi: float) -> np.ndarray:
    """The part of the faces between two planes across ``axis``."""
    return source.clipped(source.clipped(soup, axis, lo, above=True), axis, hi, above=False)


def _along_edge(z0: float, z1: float) -> np.ndarray:
    """A basis that runs along the outline's edge between two stations."""
    at, x = [p[0] for p in OUTLINE], [p[1] for p in OUTLINE]
    return yaw_basis((float(np.interp(z1, at, x) - np.interp(z0, at, x)), z1 - z0))


def _wing_boxes(soup: np.ndarray) -> list[Collision]:
    """The wing in boxes: each prong in two laid along the edge, the panel between them thick inboard and thin outboard."""
    out = [fitted_box(_slab(soup, 2, a, b)[..., :3], name, _along_edge(a, b))
           for name, a, b in (("prong_0", 0.0, 3.6), ("prong_1", 3.6, 6.98), ("aft_0", 12.96, 16.0), ("aft_1", 16.0, 20.3))]
    band = _slab(soup, 2, 6.98, 12.96)
    out.append(fitted_box(_slab(band, 0, source.WING_ROOT_X, 3.6)[..., :3], "panel_in"))
    for k, (a, b) in enumerate(((6.98, 9.9), (9.9, 12.96))):
        out.append(fitted_box(_slab(_slab(band, 2, a, b), 0, 3.6, 6.0)[..., :3], f"panel_out_{k}", _along_edge(a, b)))
    return out


def _fin_boxes(soup: np.ndarray) -> list[Collision]:
    """The fin's two halves, each leaning in from the root to its tip."""
    out = []
    for name, lo, hi in (("upper", FIN_ROOT_Y, 2.3), ("lower", -2.3, FIN_ROOT_Y)):
        half = _slab(soup, 1, lo, hi)[..., :3]
        up = _unit(np.array([2.08 - FIN_ROOT_X, (2.29 if name == "upper" else -2.29) - FIN_ROOT_Y, 0.0]))
        out.append(fitted_box(half, name, np.column_stack([np.cross(up, (0.0, 0.0, 1.0)), up, (0.0, 0.0, 1.0)])))
    return out


def _capsule(at: tuple[float, float], z0: float, z1: float, radius: float) -> Collision:
    return Collision("capsule", (*at, 0.5 * (z0 + z1)), radius=radius, height=z1 - z0)


def _collision(name: str, soup: np.ndarray) -> list[Collision]:
    p = soup[..., :3]
    if name == "wing":
        return _wing_boxes(soup)
    if name == "fin":
        return _fin_boxes(soup)
    if name == "gun":
        return [_capsule(MUZZLE[:2], MUZZLE[2], 4.7, 0.24)]
    if name == "tank":
        return [_capsule(RETRO_AT[:2], 6.89, 11.25, 0.642)]
    if name == "body":
        return [fitted_box(p, "")]
    if name == "cockpit":
        return [fitted_box(_slab(soup, 2, 3.7, 5.3)[..., :3], "nose"), fitted_box(_slab(soup, 2, 5.3, 7.0)[..., :3], "cabin"),
                fitted_box(_slab(soup, 2, 7.0, 11.8)[..., :3], "keel")]  # fmt: skip
    return [fitted_box(p, "")]


# --- the parts ----------------------------------------------------------------------------------------------------------------------
def _anchors(name: str) -> dict[str, Anchor]:
    ahead, aft, up = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)
    if name == "cockpit":
        return {"eye": Anchor(EYE, ahead)}
    if name == "gun":
        return {"muzzle": Anchor(MUZZLE, ahead)}
    if name == "tank":
        return {"retro": Anchor(RETRO_AT, ahead)}
    if name == "engine":
        return {"main": Anchor(NOZZLE_AT, aft), "center": Anchor((NOZZLE_AT[0], NOZZLE_AT[1], 14.1)), "jet_up": Anchor(JET_UP_AT, up),
                "jet_down": Anchor(JET_DOWN_AT, (0.0, -1.0, 0.0))}
    return {}


def parts(style: Style) -> tuple[list[Part], list[Part]]:
    """The middle parts and the starboard ones, each with its named points and its collision."""
    out: tuple[list[Part], list[Part]] = ([], [])
    for group, table, middle in ((out[0], MIDDLE, True), (out[1], SIDED, False)):
        for name, kinds in table.items():
            soup, role = _part_soup(kinds, middle)
            group.append(Part(name, mesh_of(soup, role, style), _anchors(name), _collision(name, soup)))
    return out


__all__ = ["ENGINE_FRONT_Z", "EYE", "FIN", "FIN_ROOT_X", "FIN_ROOT_Y", "JET_DOWN_AT", "JET_RADIUS_M", "JET_UP_AT", "MIDDLE", "MUZZLE", "NOZZLE_AT",
           "NOZZLE_HALF_M", "OUTLINE", "PAINT", "RETRO_AT", "RETRO_RADIUS_M", "SIDED", "mesh_of", "parts", "roles_of"]

"""The Centauri Sentri's hull as fighter parts: its source model's own faces (``parts/centauri_sentri_source.py``), painted by part, with
each part's collision.

Authored frame: x to starboard, y up from the model's middle, z aft from the horns' tips; meters. The middle parts are drawn whole, the
others on the starboard side; the generator mirrors those to port.
"""

from __future__ import annotations

from collections.abc import Iterable

import numpy as np

from ..core.portable_math import hypot
from ..styles import Style
from . import Anchor, Collision, Part
from . import centauri_sentri_source as source
from .braking_nozzles import BrakingNozzle
from .frazi import fitted_box
from .narn_frazi_hull import _flat, _slab, mesh_of

# Where the parts of the ship are, starboard where there are two.
EYE = (0.0, 2.72, 7.55)  # the pilot's
MUZZLE = (*source.GUN_AXIS, 4.30)
BORE_RADIUS_M, BORE_DEPTH_M = 0.085, 0.44
BELL_MOUTH_Z, BELL_FLOOR_Z, BELL_RADIUS_M = 14.87, 14.32, 0.27
ENGINE_FRONT_Z = 13.09
RETRO_Z, RETRO_RADIUS_M = (8.33, 8.17), 0.13  # on the floors of the front edge's bays, inboard and outboard, ahead of each engine
# The braking nozzles that stand on them: low, for the cabin's floor is close over the inboard pair.
BRAKES = tuple(BrakingNozzle((x, source.ENGINE_Y, z - 0.12), RETRO_RADIUS_M, 0.3, sides=6, housing="lattice", name=f"brake_{k}")
               for k, (x, z) in enumerate(zip(source.ENGINE_AXES, RETRO_Z, strict=True)))
NOSE_AFT_Z = 8.5  # the pod's outside ahead of here is the canopy's frame, which the cockpit view leaves out for its own windows
CABIN_X, CABIN_AFT_Z = 1.4, 8.4  # the faces of the deck and of the strut under the nose within these reach into the pilot's cabin
ARC_CENTER_Z = 2.0  # the middle of the trailing edge's arc, on the middle line
HORN_TIP_Z = 0.16  # the lattice ahead of here is the small lamp at the horn's tip

# The parts and the shells each draws; a shell beside the middle line is drawn on both its sides.
CRESCENT = ("skin", "frame", "bay", "wall")
MIDDLE = {"deck": tuple(f"deck_{k}" for k in CRESCENT), "pod": ("pod", "glass"),
          "spine": ("strut", "strut_step", "tail_post", "tail_spine", "tail_fin")}  # fmt: skip
SIDED = {"wing": (*(f"wing_{k}" for k in CRESCENT), "fitting_block", "fitting_pipe", "hose"), "horn": tuple(f"horn_{k}" for k in CRESCENT),
         "gun": ("gun",), "fairing": ("fairing",), "engines": ("engine", "band", "bay_block", "bay_pipe")}  # fmt: skip
PAINT = {
    "pod": "hull", "glass": "canopy_glass", "fairing": "hull", "gun": "gun", "hose": "hose", "engine": "nozzle", "band": "band",
    "strut": "lattice", "tail_post": "hull_dark", "tail_spine": "hull", "bay_pipe": "pipe", "fitting_pipe": "pipe",
    "bay_block": "machinery", "fitting_block": "machinery",
}  # fmt: skip
CRESCENT_PAINT = {"skin": "hull", "frame": "lattice", "bay": "bay", "wall": "bay_wall"}


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, but for the canopy's frame, the guns' bores, the insides of the bells and the lamps at
    the horns' tips."""
    n, c = _flat(soup), soup[..., :3].mean(axis=1)
    kind = name.partition("_")[2]
    crescent = name.partition("_")[0] in ("deck", "wing", "horn")
    role = np.full(len(soup), CRESCENT_PAINT[kind] if crescent else PAINT.get(name, "hull_dark"), dtype=object)
    if name == "horn_frame":
        role[c[:, 2] < HORN_TIP_Z] = "tip_lamp"
    elif name == "pod":
        role[c[:, 2] < NOSE_AFT_Z] = "canopy_frame"
    elif name == "gun":
        reach = hypot(soup[..., 0] - MUZZLE[0], soup[..., 1] - MUZZLE[1]).max(axis=1)
        inside = (reach < BORE_RADIUS_M) & (soup[..., 2].max(axis=1) > MUZZLE[2] + 0.2)
        role[inside] = "bore"
        role[inside & (n[:, 2] < -0.9)] = "gun_glow"
    elif name == "engine":
        axis = min(source.ENGINE_AXES, key=lambda x: abs(x - c[:, 0].mean()))
        dx, dy = c[:, 0] - axis, c[:, 1] - source.ENGINE_Y
        reach = hypot(dx, dy)
        inward = dx * n[:, 0] + dy * n[:, 1] < 0.0
        inside = (reach < BELL_RADIUS_M + 0.005) & (c[:, 2] > BELL_FLOOR_Z - 0.1) & (c[:, 2] < BELL_MOUTH_Z - 0.005)
        role[inside & (inward | (n[:, 2] > 0.95))] = "nozzle_throat"
        role[inside & (reach < 0.19) & (n[:, 2] > 0.5)] = "drive_core"
    return role


def _cut_for_cabin(soup: np.ndarray, role: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A part cut at the cabin's sides and back, the faces inside named for the cockpit view to leave out."""
    soups, roles = [], []
    for name in dict.fromkeys(role):
        own = soup[role == name]
        middle = _slab(own, 0, -CABIN_X, CABIN_X)
        for piece, label in ((_slab(own, 0, -99.0, -CABIN_X), name), (_slab(own, 0, CABIN_X, 99.0), name), (_slab(middle, 2, CABIN_AFT_Z, 99.0), name),
                             (_slab(middle, 2, -99.0, CABIN_AFT_Z), f"cabin_{name}")):
            soups.append(piece)
            roles.append(np.full(len(piece), label, dtype=object))
    return np.concatenate(soups), np.concatenate(roles)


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
WING_CUTS = (source.WING_ROOT_X, 4.3, 5.8, source.HORN_ROOT_X)
HORN_CUTS = (source.HORN_ROOT_X, 8.6, 9.8, 10.8, 11.6, 12.52)


def _span_boxes(soup: np.ndarray, cuts: tuple[float, ...]) -> list[Collision]:
    """A piece of the crescent in boxes across the span, each tilted to the droop but square fore and aft: turned to the sweep as well, a
    box would stand far taller than the thin wing from ahead."""
    out = []
    for k, (a, b) in enumerate(zip(cuts[:-1], cuts[1:], strict=True)):
        own = _slab(soup, 0, a, b)[..., :3].reshape(-1, 3)
        inner, outer = (own[np.abs(own[:, 0] - x) < 1e-6][:, 1] for x in (a, min(b, own[:, 0].max())))
        rise = 0.5 * (outer.max() + outer.min() - inner.max() - inner.min())
        along = np.array([b - a, rise, 0.0]) / hypot(b - a, rise)
        out.append(fitted_box(own, f"span_{k}", np.column_stack([along, np.cross((0.0, 0.0, 1.0), along), (0.0, 0.0, 1.0)])))
    return out


def _collision(name: str, soup: np.ndarray) -> list[Collision]:
    p = soup[..., :3]
    if name == "wing":
        shell = np.concatenate([s for n, s in source.drawn() if n.startswith("wing_")])
        return _span_boxes(shell, WING_CUTS)
    if name == "horn":
        return _span_boxes(soup, HORN_CUTS)
    if name == "deck":
        tray = _slab(soup, 1, -1.0, 0.42)
        return [fitted_box(_slab(soup, 1, 0.70, 3.0)[..., :3], "root"), fitted_box(tray[..., :3], "tray")]
    if name == "pod":
        return [fitted_box(_slab(soup, 2, a, b)[..., :3], label) for label, a, b in (("nose", 5.9, 8.5), ("mid", 8.5, 11.5), ("tail", 11.5, 15.45))]
    if name == "gun":
        return [Collision("capsule", (*MUZZLE[:2], 0.5 * (4.30 + 8.17)), radius=0.42, height=8.17 - 4.30)]
    if name == "spine":
        return [fitted_box(_slab(soup, 2, 7.0, 8.3)[..., :3], "strut")]
    return [fitted_box(p, "")]


# --- the parts ----------------------------------------------------------------------------------------------------------------------
def _anchors(name: str) -> dict[str, Anchor]:
    ahead, aft = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
    if name == "pod":
        return {"eye": Anchor(EYE, ahead)}
    if name == "gun":
        return {"muzzle": Anchor(MUZZLE, ahead)}
    if name == "engines":
        out = {}
        for k, (x, z) in enumerate(zip(source.ENGINE_AXES, RETRO_Z, strict=True)):
            out |= {f"main_{k}": Anchor((x, source.ENGINE_Y, BELL_MOUTH_Z), aft), f"retro_{k}": Anchor((x, source.ENGINE_Y, z), ahead),
                    f"center_{k}": Anchor((x, source.ENGINE_Y, 0.5 * (ENGINE_FRONT_Z + BELL_MOUTH_Z)))}
        return out
    return {}


def parts(style: Style) -> tuple[list[Part], list[Part]]:
    """The middle parts and the starboard ones, each with its named points and its collision."""
    out: tuple[list[Part], list[Part]] = ([], [])
    for group, table, middle in ((out[0], MIDDLE, True), (out[1], SIDED, False)):
        for name, kinds in table.items():
            soup, role = _part_soup(kinds, middle)
            drawn = _cut_for_cabin(soup, role) if name in ("deck", "spine") else (soup, role)
            group.append(Part(name, mesh_of(*drawn, style), _anchors(name), _collision(name, soup)))
    return out


__all__ = ["ARC_CENTER_Z", "BRAKES", "BELL_MOUTH_Z", "BELL_RADIUS_M", "BORE_DEPTH_M", "BORE_RADIUS_M", "CABIN_AFT_Z", "CABIN_X", "ENGINE_FRONT_Z", "EYE", "MIDDLE", "MUZZLE", "PAINT", "RETRO_RADIUS_M", "SIDED", "parts",
           "roles_of"]

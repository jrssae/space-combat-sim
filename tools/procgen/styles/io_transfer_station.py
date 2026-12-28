"""The transfer station at Io: a pale neutral gray ring round a dark red-brown body, with pale hoops and cool white windows.

The colors are read from the show's stills in the untracked ``references/`` (nothing of them is copied). A paint is given as a lit face shows
it, so :func:`capture_albedo` takes the game's own light out again, and the near tile's darkening with it.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.color import capture_albedo
from ..core.geometry import Material
from ..core.portable_math import hypot
from ..core.seams import Feature, Relief
from . import Style
from .capital import CapitalStyle
from .ea_capital import bay_metal_materials
from .ea_civilian import lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "iots"
TILE = PatchTile(weave=(0.68, 0.98), target_mean=0.82)
RING_FROM_M, RING_KEEP = 100.0, 0.35  # beyond this from the axis lies the ring, which keeps this share of the plating's contrast


@dataclass(frozen=True)
class Calm(Feature):
    """Draws the tones painted before it back toward the plain paint on the ring, so that it reads as one smooth band from far off."""

    def paint(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief) -> None:
        ring = hypot(p[:, 0], p[:, 1]) > RING_FROM_M
        out.tint[ring] = 1.0 + RING_KEEP * (out.tint[ring] - 1.0)
        out.rough[ring] *= RING_KEEP


class StationSkin(PatchSkin):
    """The patch plating, calmed on the ring."""

    def _layers(self, scale: float, seed: int) -> list[Feature]:
        return [*super()._layers(scale, seed), Calm(level=3, dark=0.0, depth=0.0)]


SKIN = StationSkin(tone=0.10, patches=(Patches((11.0, 6.0), 0.24, ((0.65, 0.10), (0.35, 0.22))), Patches((4.5, 2.6), 0.24, ((0.7, 0.09), (0.3, 0.20))), Patches((1.8, 1.1), 0.18, ((1.0, 0.09),))),
                 proud=0.12, scratches=0.12, sheen=0.05, tile_m=16.0, tile=TILE)  # fmt: skip
COAT = {"share": 0.0, "roughness": 0.8}  # no clear coat: a matt station, without a hard white spot on every plate facing the star
GLINT = {"specular": 0.15}  # it mirrors little: the usual gloss lies gray over the dark red

# role: the paint, how metal it is and how rough
PAINTS: dict[str, tuple[int, float, float]] = {
    # The ring's paints lean to blue: the star's warm light brings them to a neutral gray.
    "ring": (0xD4E0F4, 0.05, 0.80),
    "ring_edge": (0xDEEAFC, 0.05, 0.76),
    "ring_dark": (0xA2AEC4, 0.10, 0.80),
    "ring_inside": (0x848EA2, 0.15, 0.84),
    "tower": (0xD4E0F4, 0.05, 0.78),
    "recess": (0x4C4C52, 0.20, 0.84),
    "trench": (0x2C2C31, 0.30, 0.86),
    "hoop": (0xC4C0C4, 0.05, 0.74),
    "red": (0x501A20, 0.0, 0.88),
    "red_dark": (0x371216, 0.0, 0.90),
    "house": (0x8E8A8A, 0.15, 0.76),
    "spoke": (0x8A8A8E, 0.35, 0.60),
    "knob": (0xA8A8AC, 0.30, 0.60),
    "steel": (0x7C7C82, 0.55, 0.50),
    "machine": (0x3E3E44, 0.45, 0.62),
    "tube": (0x35322F, 0.35, 0.66),
    "tube_rib": (0x5A5450, 0.35, 0.60),
    "tank": (0xA4A09A, 0.25, 0.58),
    "tank_red": (0x562022, 0.05, 0.72),
    "vane": (0x55555C, 0.45, 0.58),
    "thruster": (0xD4D4DC, 0.10, 0.70),
    "thruster_blade": (0x2E2E36, 0.35, 0.66),
    "lock": (0x541B21, 0.0, 0.82),
    "jamb": (0x5E5C5C, 0.35, 0.62),
    "door": (0x581D21, 0.05, 0.74),
    "door_rib": (0x3C1216, 0.05, 0.74),
    "bay_deck": (0x3C3B3D, 0.10, 0.80),
    "hazard": (0xA8803A, 0.10, 0.74),
    "crate": (0x7A6E58, 0.05, 0.80),
    "crate_red": (0x6A2A26, 0.05, 0.78),
    "crate_gray": (0x7E8288, 0.05, 0.78),
    # The rest a style must have.
    "hull": (0xB2B2BA, 0.05, 0.80),
    "hull_panel": (0x8E8E94, 0.10, 0.78),
    "hull_dark": (0x4C4C52, 0.20, 0.84),
    "stripe": (0x501A20, 0.0, 0.88),
    "hazard_dark": (0x2C2A24, 0.10, 0.80),
    "barrel": (0x55565A, 0.60, 0.50),
    "rcs": (0x5E5F63, 0.55, 0.50),
    "canopy_frame": (0x3A3C40, 0.40, 0.70),
}
BANDED = ("hoop", "red", "house", "thruster", "tank", "tank_red")  # paints whose edges are dirty

COOL, WARM, WORK, LOCK_RED = 0xEDEBFF, 0xFFD9A0, 0xF4F6FF, 0x8C1420
# role: the light, how strong it is and the paint it lies on
LIGHTS: dict[str, tuple[int, float, int]] = {
    "window": (COOL, 1.9, 0x3A3C44),
    "window_front": (COOL, 2.4, 0x3A3C44),
    "window_dark": (COOL, 0.03, 0x17181C),
    "window_warm": (WARM, 1.3, 0x3A3630),
    "work_lamp": (WORK, 3.0, 0xC8C8D0),
    "hall_lamp": (WARM, 2.2, 0xC8C0B0),
    "bay_lamp": (0xFF4A34, 1.8, 0x7A2A24),
    "mouth": (LOCK_RED, 0.06, 0x5E1218),  # the tube within the mouth, faintly lit red by the lock
    "reactor_glow": (0x9CC8FF, 0.9, 0x30343C),
}


def paint(color: int) -> tuple[float, float, float]:
    """A paint as the maps bake it: brightened by what the near tile darkens it."""
    r, g, b = (min(1.0, c / TILE.mean()) for c in capture_albedo(color))
    return (r, g, b)


def io_transfer_station() -> CapitalStyle:
    materials = {role: Material(f"{PREFIX}_{role}", paint(color), paneled=True, metallic=metal, roughness=rough) for role, (color, metal, rough) in PAINTS.items()}
    materials |= {role: Material(f"{PREFIX}_{role}", capture_albedo(base), emissive=lin(color), emissive_strength=strength, roughness=0.6) for role, (color, strength, base) in LIGHTS.items()}
    materials |= {role: Material(f"{PREFIX}_{role}", lin(0x050505), metallic=0.5, roughness=0.9) for role in ("nozzle", "nozzle_throat", "bore", "interior", "canopy_glass")}
    materials |= bay_metal_materials(PREFIX)
    style = Style(
        name="io_transfer_station",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=0.12,
        streaks=0.04,
        grime=0.03,
        extra={"bare_metal": 0.06, "smudge": 0.03, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE, "mottle": 0.05,
               "crease_band_m": 0.9, "crease_band_shade": 0.86, "crease_band_rough": 0.06, "crease_band_in_shader": True, "crease_band_fill_m": 0.4, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": tuple(materials[role].name for role in BANDED)},
    )  # fmt: skip
    return CapitalStyle("io_transfer_station", style, SKIN, {"edge_band": {**EDGE_BAND, "shade": 0.86, "rough": 0.06}, "coat": dict(COAT), "glint": dict(GLINT)})


__all__ = ["LIGHTS", "PAINTS", "PREFIX", "SKIN", "io_transfer_station", "paint"]

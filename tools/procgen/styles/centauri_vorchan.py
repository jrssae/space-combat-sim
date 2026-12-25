"""The Centauri Vorchan's paint (docs/assets-capital/ships/centauri_vorchan.md): the show's muted dark plum with a dull bronze-gold trim
over a dark gray core.

Every color is read off a still or a fan render in the untracked ``references/`` (nothing of them is copied), as sRGB; where it
comes from stands beside it. ``capture_albedo`` turns a color seen into the paint that shows it in the game. The game's key star is
warm, so the plums are set bluer and less green than the still's own color: lit by it they come back to the still's hue.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.color import capture_albedo, linear_to_srgb
from ..core.geometry import Material
from ..core.markings import FLOOD_GREY
from ..parts.centauri_vorchan_paint import Planks
from . import Style
from .capital import CapitalStyle, PanelMosaic
from .centauri import _lin

STRIP_SRGB = 0xF4F6FF  # 01.jpg and 02.jpg: the side pods' front strips, white and clipped
STRIP_STRENGTH, ENGINE_STRENGTH = 3.0, 1.8
# An engine's back wall, as the light it gives back at full strength (linear): at its edges, halfway in and in its hot middle.
THROAT_EDGE, THROAT_DEEP, THROAT_HOT = (0.05, 0.012, 0.03), (0.42, 0.09, 0.22), (1.0, 0.62, 0.8)


GRAIN_M = (4.0, 1.6, 0.64)  # the sizes of the grain's patches, coarse to fine: each goes into the tile a whole number of times
GRAIN_TONE, GRAIN_BLEND, GRAIN_TILT = 0.16, 0.3, 0.03  # its darkest shade, how much of it reaches the paint, how far it leans the light


@dataclass(frozen=True)
class GrainMosaic(PanelMosaic):
    """The mosaic's plating with a plain grain for its near-field tile: the fleet's small plates would run over the round pipes and
    barrels like brickwork, and across the planks."""

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray]:
        rng = np.random.default_rng(seed + 17)
        height = np.zeros((px, px))
        for k, size in enumerate(GRAIN_M):
            cells = round(self.tile_m / size)
            height += 0.6**k * _wrapped_noise(rng.random((cells, cells)), px)
        height = (height - height.min()) / np.ptp(height)
        shade = linear_to_srgb(1.0 - GRAIN_TONE * height)
        slopes = [(np.roll(height, -1, axis=a) - np.roll(height, 1, axis=a)) * 0.5 for a in (1, 0)]
        lean = GRAIN_TILT / max(float(np.abs(s).max()) for s in slopes)
        normal = np.stack([-lean * slopes[0], lean * slopes[1], np.ones_like(height)], axis=-1)
        normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
        albedo = np.concatenate([np.repeat(shade[..., None], 3, axis=-1), np.full((px, px, 1), GRAIN_BLEND)], axis=-1)
        return {"albedo": np.rint(255.0 * albedo).astype(np.uint8), "normal": np.rint(255.0 * (0.5 * normal + 0.5)).astype(np.uint8)}


def _wrapped_noise(values: np.ndarray, px: int) -> np.ndarray:
    """A square of values drawn out smoothly over ``px`` by ``px`` points, the last meeting the first."""
    cells = len(values)
    at = (np.arange(px) + 0.5) * cells / px
    low = np.floor(at).astype(int)
    t = at - low
    t = t * t * (3.0 - 2.0 * t)
    high = (low + 1) % cells
    rows = values[low] * (1.0 - t)[:, None] + values[high] * t[:, None]
    return rows[:, low] * (1.0 - t) + rows[:, high] * t


PAINT = {
    # The dark gray mechanical core: 03.jpg's near ship (#161E20 in shade, #51575A lit) and 01.jpg's. ``bright``: the pale gray that
    # glints off its pipes and fittings in 01.jpg, 03.jpg and Pasted image.
    "hull_dark": 0x3C4450, "steel": 0x5C6672, "bright": 0x8E959E, "frame": 0x5C606A, "house": 0x5C5A72, "barrel": 0x444C56, "nozzle": 0x2A2A30,
    "hazard_dark": 0x14141A,
    # 01.jpg: the fins lit #4A283E to #6E5667; 03.jpg: the beak #3C2639 to #543950, the wing in shade #281226. Gold: 03.jpg's dull burst.
    "hull": 0x622C6A, "plum": 0x48205E, "hull_panel": 0x512662, "trim": 0x8A6A3C, "emblem": 0xB48C46, "bronze": 0x6B5238,
}  # fmt: skip
PLANKS = Planks(tone=0.12, second=0.35, dark=0.22)
PLUM_ROUGHNESS, EDGE_WEAR = 0.78, 0.2
COAT_SHARE = 0.5  # how much of the hulls' clear coat it wears
PLUM = ("hull", "hull_panel")
COAT_ROUGHNESS = 0.7  # soft: the hulls' usual coat puts a small hard white spot on the dark beak
SHEEN = 0.35  # the plum is part metal, so the star's light comes off it in its own color, not white as off plastic
METAL = ("hull_dark", "steel", "frame", "house")


def lit(light: tuple[float, float, float]) -> tuple[float, float, float]:
    """The paint that gives back ``light`` (a share of a lamp's, linear) under a panel's lamp."""
    return tuple(FLOOD_GREY * c for c in light)


def vorchan_style() -> CapitalStyle:
    """The Vorchan's capital style."""
    paint = {role: capture_albedo(value) for role, value in PAINT.items()}
    materials = {role: Material(f"vorchan_{role}", paint[role], paneled=True, metallic=SHEEN, roughness=PLUM_ROUGHNESS) for role in PLUM}
    materials.update({role: Material(f"vorchan_{role}", paint[role], paneled=True, metallic=0.35, roughness=0.55) for role in METAL})
    materials.update({
        "bright": Material("vorchan_bright", paint["bright"], metallic=0.3, roughness=0.5),
        # The gold is paint, not bare metal: metal with nothing but black sky to mirror reads near black.
        "trim": Material("vorchan_trim", paint["trim"], paneled=True, metallic=0.25, roughness=0.45),
        "stripe": Material("vorchan_stripe", paint["trim"], metallic=0.25, roughness=0.45),
        "bronze": Material("vorchan_bronze", paint["bronze"], metallic=0.3, roughness=0.6),
        "hazard": Material("vorchan_strip", tuple(FLOOD_GREY * c for c in _lin(STRIP_SRGB)), roughness=0.8),
        "grille": Material("vorchan_grille", paint["steel"], metallic=0.35, roughness=0.55),
        "hazard_dark": Material("vorchan_recess", paint["hazard_dark"], roughness=0.8),
        "canopy_glass": Material("vorchan_canopy", (0.006, 0.007, 0.009)),
        "canopy_frame": Material("vorchan_canopy_frame", paint["hull_dark"], metallic=0.5),
        "nozzle": Material("vorchan_nozzle", paint["nozzle"], metallic=0.5),
        "nozzle_throat": Material("vorchan_throat", lit(THROAT_EDGE), roughness=0.8, drive=True),
        "barrel": Material("vorchan_barrel", paint["barrel"], metallic=0.5),
        "bore": Material("vorchan_bore", capture_albedo(0x141218)),
        "interior": Material("vorchan_interior", capture_albedo(0x141218)),
        "rcs": Material("vorchan_rcs", paint["bronze"], metallic=0.35),
    })  # fmt: skip
    style = Style(
        name="centauri_vorchan",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_line_darkness=0.75,
        panel_tint_jitter=0.05,
        edge_wear=EDGE_WEAR,
        streaks=0.06,
        grime=0.05,
        extra={"bare_metal": 0.15, "smudge": 0.08, "smudge_scale_m": 0.6, "speckle": 0.03, "streak_length_m": 0.35, "rivets": 0.0},
    )
    return CapitalStyle("centauri_vorchan", style, GrainMosaic(plate_m=(7.0, 4.0), splits=2, tone=0.07, hatches=0.05, frames_m=7.5),
                        {"coat": {"share": COAT_SHARE, "roughness": COAT_ROUGHNESS}})


__all__ = ["ENGINE_STRENGTH", "PAINT", "PLANKS", "STRIP_STRENGTH", "THROAT_DEEP", "THROAT_HOT", "GrainMosaic", "lit", "vorchan_style"]

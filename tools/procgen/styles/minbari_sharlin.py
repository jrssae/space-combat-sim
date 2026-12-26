"""The Minbari Sharlin's paint: a pale blue-gray hull shading into blue and purple, under the Minbari's hexagonal skin (Q45), and white
windows. Nothing else gives light: the drive is gravitic, and neither it nor the lobes' open ends glow.

The colors are read off the show stills in the untracked ``references/`` (nothing of them is copied). The stills are lit blue and
purple, so no color is taken as seen: within one still the paints are compared where the same light falls on them, which leaves the light
out, and the whole set is hung on the pale blue-gray the Flyer already wears (``styles/minbari_flyer.py``). As sRGB, before the light.
"""

from __future__ import annotations

import colorsys
from dataclasses import dataclass

import numpy as np

from ..core import detail_layer
from ..core.geometry import Material
from ..core.seams import SeamLayout
from . import Style
from .capital import HEX_TILE_CELLS, CapitalStyle, HexGrid, Vec3
from .centauri import _lin

PREFIX = "sharlin"

# The paints. The first is the lobes' and fins'; what ``parts/minbari_sharlin_paint.py`` lays over it follows, by its layers' names.
HULL = 0x406193
PAINTS = {
    "hull": HULL,
    "shade": 0x20396E,  # the soft shade aft of a ring, the clouds
    "line": 0x162858,  # the rings, the blades' bands
    "purple": 0x3C3084,  # edges, blotches, the ribs' flanks
    "collar": 0x102766,  # the lobes' bow caps, the bow plate
    "azure": 0x1E5A9E,  # the nose under the dish
    "navy": 0x122454,  # streaks and bands on azure and on the vanes
    "dark": 0x060C22,  # hollows, the lobes' open ends, the wall round the drive
    "tip": 0x6A73AA,  # the vanes' tips, the teeth
}
BASES = {"hull": HULL, "rib": 0x465D96, "vane": 0x2E5386, "pod": 0x36527E, "steel": 0x1B305A, "collar": PAINTS["collar"], "hollow": PAINTS["dark"],
         "hall_throat": 0x1C2F5C, "hall_jamb": 0x34487A, "hall": 0x37487A, "hall_deck": 0x4E5F8C, "hall_frame": 0x7184B4, "hall_door": 0x2A2C5E,  # the docking bay lies out of the sun: pale paint, dim light
         "mouth_rim": 0x5A74AE}
# On every paint, linear: bluer by a third. The blues are then turned towards violet, by a part of the color circle, as the stills' lit
# lobes are; what is violet already (past ``VIOLET``) stays.
SHARE = (0.82, 0.91, 1.0)
TURN, VIOLET = 8.0 / 360.0, 236.0 / 360.0
ROUGHNESS, METALLIC = 0.92, 0.0
# The sheen of the stills: a soft blue highlight of the paint's own hue, its color linear, that rolls along the lobes and blades. The
# engine's own turns white against a low sun and covers the blue with gray, so the game draws this one (``TintedHighlightMaterial``).
# Paint as dark as ``dark`` (the hollows) has none, and it gives back no more than ``ceiling`` of the light, so a blade under a low sun
# stays blue.
HIGHLIGHT = {"color": [0.20, 0.34, 1.0], "strength": 0.15, "roughness": 0.55, "dark": 0.006, "ceiling": 0.2}
WINDOW, WINDOW_STRENGTH, WINDOW_GLOW = 0xF4F0FF, 3.4, 0.04
WINDOW_SHINES = {"window": 1.0, "window_dim": 0.10, "window_faint": 0.035}  # how bright each kind of window is
HALL_LAMP, HALL_LAMP_STRENGTH = 0xBFD4FF, 2.2  # the lines of light in the docking bay
LUMA = np.array([0.2126, 0.7152, 0.0722])
WEAR = (0.0, 0.03, 0.04)  # edge wear, streaks, grime: a kept ship


@dataclass(frozen=True)
class SharlinSkin(HexGrid):
    """The Minbari's hexagons for a look from close by only: they are in the near tile, which the game's smaller pictures of it average
    away with distance, and not in the hull's own maps. From afar the paint alone shows. The rings are the hull's own frames."""

    name: str = "hex_grid"
    line_m: float = 0.11
    groove_m: float = 0.035
    tile_width: float = 1.0
    tile_soft: float = 1.0
    cell_tone: float = 0.07  # how far a hexagon's shade lies off the paint's, at most

    def hull_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])

    def fitting_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray] | None:
        """The framework's hexagonal tile with every hexagon a shade of its own."""
        tile = super().detail_tile(px, seed)
        across, up = HEX_TILE_CELLS
        at = (np.arange(px) + 0.5) / px
        u, v = np.meshgrid(at * across, at * up)
        near, index = np.full(u.shape, np.inf), np.zeros(u.shape, dtype=np.int64)
        for half in (0, 1):  # the two sets of middles, the second half a hexagon across and half a double row up
            i, j = np.round(u - 0.5 * half), np.round(v - 0.5 * half)
            d = (u - 0.5 * half - i) ** 2 + 3.0 * (v - 0.5 * half - j) ** 2
            here = d < near
            near = np.where(here, d, near)
            index = np.where(here, np.mod(i, across).astype(np.int64) * up * 2 + np.mod(j, up).astype(np.int64) * 2 + half, index)
        shade = np.random.default_rng(seed).permutation(np.linspace(0.0, 1.0, across * up * 2))[index]
        factor = 1.0 - 2.0 * self.cell_tone / detail_layer.FACE_ALPHA * shade
        albedo = tile["albedo"].astype(float)
        albedo[..., :3] *= (np.clip(factor, 0.0, 1.0) ** (1.0 / 2.2))[..., None]
        return {**tile, "albedo": np.clip(np.rint(albedo), 0, 255).astype(np.uint8)}


SKIN = SharlinSkin()


def _worn(srgb: int) -> Vec3:
    """A paint as the hull wears it, linear: ``SHARE`` of it, its hue turned towards violet at the same brightness."""
    worn = np.array(_lin(srgb)) * SHARE
    hue, saturation, value = colorsys.rgb_to_hsv(*(max(1.055 * c ** (1.0 / 2.4) - 0.055, 0.0) for c in worn))
    turned = np.array([_channel(c) for c in colorsys.hsv_to_rgb(max(hue, min(hue + TURN, VIOLET)), saturation, value)])
    r, g, b = turned * (LUMA @ worn) / max(LUMA @ turned, 1e-9)
    return float(r), float(g), float(b)


def _channel(c: float) -> float:
    """An sRGB channel, 0 to 1, as light."""
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _paint(role: str, srgb: int) -> Material:
    return Material(f"{PREFIX}_{role}", _worn(srgb), paneled=True, metallic=METALLIC, roughness=ROUGHNESS)


def paints() -> dict[str, tuple[float, float, float]]:
    """The colors of the coats laid over the base, linear."""
    return {k: _worn(v) for k, v in PAINTS.items()}


def minbari_sharlin() -> CapitalStyle:
    """The Sharlin's style."""
    dark = _worn(PAINTS["dark"])
    black = {role: Material(f"{PREFIX}_{role}", dark, metallic=0.0, roughness=1.0) for role in ("nozzle", "nozzle_throat", "bore", "interior")}
    materials = {
        **{role: _paint(role, c) for role, c in BASES.items()}, **black,
        "hull_panel": _paint("hull_panel", HULL), "hull_dark": _paint("hull_dark", BASES["steel"]), "stripe": _paint("stripe", PAINTS["purple"]),
        "hazard": _paint("hazard", PAINTS["tip"]), "hazard_dark": _paint("hazard_dark", PAINTS["collar"]), "barrel": _paint("barrel", BASES["steel"]),
        "rcs": _paint("rcs", BASES["steel"]), "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.012)), "canopy_frame": _paint("canopy_frame", PAINTS["collar"]),
        **{role: Material(f"{PREFIX}_{role}", _lin(0x1A1C26), emissive=_lin(WINDOW), emissive_strength=WINDOW_STRENGTH * share, roughness=0.6) for role, share in WINDOW_SHINES.items()},
        "hall_lamp": Material(f"{PREFIX}_hall_lamp", _lin(0x1A1C26), emissive=_lin(HALL_LAMP), emissive_strength=HALL_LAMP_STRENGTH, roughness=0.6),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    style = Style(name="minbari_sharlin", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=wear, streaks=streaks,
                  grime=grime, extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.05, "smudge_scale_m": 6.0, "speckle": 0.0, "streak_length_m": 6.0})  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"highlight": dict(HIGHLIGHT)})


__all__ = ["BASES", "HIGHLIGHT", "PAINTS", "WINDOW", "WINDOW_GLOW", "WINDOW_STRENGTH", "minbari_sharlin", "paints"]

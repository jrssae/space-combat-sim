"""The Centauri Primus's paint: a gray hull with dull red prongs, wing panels, fins and spike, gold crests, lit windows and an orange-lit
docking bay. Every color is read off a show still or a reference render in the untracked ``references/`` (nothing of them is copied), as
sRGB. The paints below are what shows those colors in the game: its key star is warm and its sky adds a little light, so they are set
bluer, darker and purer than the color seen.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.color import linear_to_srgb
from ..core.geometry import Material
from ..parts.centauri_primus_marks import Lights, Trims, Windows
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "cpr"


def _tile(plates: tuple[tuple[float, float], ...], mean: float, chips: float) -> PatchTile:
    return PatchTile(plates=plates, plate_m=(0.9, 4.0), chip_dark=chips, target_mean=mean)


# The paints (sRGB). The dark gray hull reads as the reference render it follows; the red is part metal, so it keeps its color where the
# star glances off it instead of turning a dusty gray.
GRAY, PANEL, DARK, GROOVE, TIP_FIN, STEEL = 0x32343B, 0x2B2D33, 0x16171A, 0x0D0E10, 0x34333F, 0x42444B
RED, FLANK_RED, GOLD = 0x461828, 0x49212E, 0x524E12  # the red of the wings and the bow's deck, and the lighter one of the prongs, fins and spike
CREST, BORDER = 0x6A6720, 0x494C55  # the crests' gold and the outer wings' gray over the red: brighter, since the red's metal takes half their light
GUN = 0x202227  # the barrels, halfway from the turrets' dark housings to the hull's panels
ROUGHNESS, METALLIC, RED_ROUGHNESS, RED_METALLIC = 0.80, 0.12, 0.90, 0.60
WEAR = (0.14, 0.08, 0.07)  # edge wear, streaks, grime
BAND_M, BAND_SHADE = 1.6, 0.6  # the dark band along the edges: its width and what it leaves of the paint
BLOTCH_SHARE, BLOTCH_COVERS = 0.3, 0.42  # what a blotch's own paint is of the red, and how much of the red blotches cover
BLOTCH_M = 15.0
BLOTCH, DECK_BLOTCH = 0.50, 0.38  # how strongly the blotches lie on the red: a fifth darker to the eye, and fainter on the bow deck

ENGINE_CYAN, ENGINE_DEEP = _lin(0x7FE9FF), _lin(0x1C5CD8)
BALL, HEART, HAZE = tuple(0.30 * c for c in _lin(0x5CD8FF)), tuple(0.34 * c for c in _lin(0xE4FBFF)), tuple(0.06 * c for c in _lin(0x5CD8FF))
TIP_RED, TIP_PEACH, TIP_HOT = _lin(0xFF3A22), tuple(0.22 * c for c in _lin(0xFF9A60)), _lin(0xFFF0E2)
SKIN = PatchSkin(tone=0.10, patches=(Patches((22.0, 11.0), 0.22, ((0.5, 0.12), (0.3, 0.22))),), proud=0.0, scratches=0.1, sheen=0.06, tile_m=16.0, tile=_tile(((0.30, 0.85), (0.14, 0.74)), 0.87, 0.5))
LIGHTS = Lights(
    window=(_lin(0xFFE8C0), 4.5), windows=Windows(lit=0.92), window_glow=0.035,
    bay=(_lin(0xFF6410), 0.06), bay_core=(_lin(0xFF7A22), 0.16), bay_strip=(_lin(0xFF7A22), 0.45), bay_lamp=_lin(0xFF5A20),
    engine_core=(ENGINE_CYAN, 2.6), engine_halo=(ENGINE_DEEP, 0.5), engine_glow=(BALL, 0.55), engine_heart=(HEART, 0.47), engine_haze=(HAZE, 1.0),
    prong_tip=(TIP_PEACH, 5.2), prong_core=(TIP_HOT, 1.9), fin_tip=(TIP_RED, 4.5),
)  # fmt: skip
COAT = {"share": 0.12, "roughness": 0.8}  # its part of the hulls' clear coat: the usual one puts a hard white spot on every plate facing the star
BANDED = ("hull", "hull_panel", "red", "flank_red")
# The prongs' dark grooves show about this wide, m; from afar, where that is less than a pixel, they fade into the red round them as its
# blotches leave it on the whole.
GROOVE_M, GROOVE_PROUD_M = 0.5, 1.0  # and this far they sink to be out of sight: half the strips' least depth, further turns them inside out
BLOTCHED_RED = 1.0 - BLOTCH_COVERS * BLOTCH * (1.0 - BLOTCH_SHARE)


def _lifted(srgb: int) -> tuple[float, float, float]:
    """A paint, brightened by what the near tile darkens it."""
    lift = 1.0 / SKIN.tile.mean()
    return tuple(min(1.0, float(c) * lift) for c in _lin(srgb))  # type: ignore[return-value]


def _paint(role: str, srgb: int, paneled: bool = False, rough: float = ROUGHNESS, metal: float = METALLIC) -> Material:
    return Material(f"{PREFIX}_{role}", _lifted(srgb), paneled=paneled, metallic=metal, roughness=rough)


def _black(role: str) -> Material:
    """An inside that shows no sheen: near black metal. The engines' throats hold the drive's light."""
    return Material(f"{PREFIX}_{role}", _lin(0x020202), metallic=1.0, roughness=1.0, drive=role == "nozzle_throat")


def centauri_primus() -> CapitalStyle:
    """The Primus's style."""
    materials = {
        "hull": _paint("hull", GRAY, True), "hull_panel": _paint("hull_panel", PANEL, True), "hull_dark": _paint("hull_dark", DARK, True),
        "red": _paint("red", RED, True, RED_ROUGHNESS, RED_METALLIC), "flank_red": _paint("flank_red", FLANK_RED, True, RED_ROUGHNESS, RED_METALLIC), "groove": _paint("groove", GROOVE), "tip_fin": _paint("tip_fin", TIP_FIN, True), "steel": _paint("steel", STEEL),
        "tube": _paint("tube", PANEL), "gun": _paint("gun", GUN), "barrel": _paint("barrel", PANEL), "rcs": _paint("rcs", STEEL), "stripe": _paint("stripe", RED),
        "hazard": _paint("hazard", GOLD), "hazard_dark": _paint("hazard_dark", DARK), **{role: _black(role) for role in ("bay_hall", "nozzle_throat", "nozzle", "bore", "interior")},
        "window": Material(f"{PREFIX}_window", _lin(0x201C16), emissive=LIGHTS.window[0], emissive_strength=LIGHTS.window[1], roughness=0.6),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", DARK),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    style = Style(
        name="centauri_primus",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.04, "smudge": 0.06, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE,
               "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.8, "crease_band_face_m": 1.0e6,
               "fine_line_materials": (materials["groove"].name,), "fine_line_axis": 0, "crease_band_fill_materials": tuple(materials[role].name for role in BANDED)},
    )  # fmt: skip
    round_grooves = linear_to_srgb(BLOTCHED_RED * np.array(materials["flank_red"].albedo))
    lines = {"line_m": GROOVE_M, "line_paint": [round(float(c), 4) for c in round_grooves], "line_rough": RED_ROUGHNESS, "line_metal": RED_METALLIC, "line_proud_m": GROOVE_PROUD_M}
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08, **lines}, "coat": dict(COAT)})


def turret_style() -> Style:
    """The turrets' paint: the hull's as it reads under its near tile, which they go without, and with no edge band."""
    style, mean = centauri_primus().style, SKIN.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


def trims() -> Trims:
    """What is painted over the hull's own paint."""
    dark, flank = (tuple(BLOTCH_SHARE * c for c in _lifted(red)) for red in (RED, FLANK_RED))
    return Trims(_lifted(CREST), dark, flank, _lifted(BORDER), BLOTCH_M, BLOTCH_COVERS, BLOTCH, DECK_BLOTCH)


__all__ = ["COAT", "LIGHTS", "centauri_primus", "trims", "turret_style"]

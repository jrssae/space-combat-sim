"""The Explorer's materials, plain gray until its paint is in."""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.ea_explorer_marks import Lights, Trims
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_nova import COAT
from .ea_omega import EDGE_BAND
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "eax"
Vec3 = tuple[float, float, float]

SKIN = PatchSkin(tone=0.08, patches=(Patches((46.0, 24.0), 0.22, ((0.6, 0.12), (0.3, 0.24))), Patches((17.0, 9.0), 0.16, ((0.6, 0.12), (0.3, 0.22)))), proud=0.0, scratches=0.0, sheen=0.05,
                 tile_m=16.0, tile=PatchTile(plates=((0.26, 0.86), (0.12, 0.72)), target_mean=0.86))  # fmt: skip
LIFT = 1.0 / SKIN.tile.mean()  # the near tile darkens what it covers by its mean: every paint is brightened as much
ROUGHNESS, METALLIC = 0.74, 0.2
BAND_M, BAND_SHADE = 3.2, 0.5  # the dark band along the plating's edges
MOTTLE = {"mottle": 0.10, "mottle_m": 40.0}

LIGHTS = Lights(dome=(_lin(0xFFEBB4), 1.7), bay=(_lin(0xFFDDB0), 0.09), flood=(_lin(0xFFD08A), 0.55), tip=(tuple(0.8 * c for c in _lin(0xF4F6FF)), 6.0))  # type: ignore[arg-type]


def _color(hex_rgb: int) -> Vec3:
    return tuple(min(1.0, c * LIFT) for c in _lin(hex_rgb))  # type: ignore[return-value]


def _paint(role: str, hex_rgb: int, rough: float = ROUGHNESS, metal: float = METALLIC, paneled: bool = True) -> Material:
    return Material(f"{PREFIX}_{role}", _color(hex_rgb), paneled=paneled, metallic=metal, roughness=rough)


def _lamp(role: str, hex_rgb: int, strength: float) -> Material:
    color = _lin(hex_rgb)
    return Material(f"{PREFIX}_{role}", tuple(0.3 * c for c in color), emissive=color, emissive_strength=strength, roughness=0.6)  # type: ignore[arg-type]


# The structure's grays by part, and the painted parts (no dark band along their edges; nor on the round tubes, whose flats it would fill).
GRAYS = {"hull": 0x74777D, "hull_panel": 0x74777D, "hull_dark": 0x74777D, "block": 0x74777D, "tube": 0x74777D, "truss": 0x74777D, "pod": 0x74777D, "stern": 0x74777D,
         "fin": 0x74777D, "tooth": 0x74777D, "wheel": 0x74777D, "collar": 0x74777D, "vane": 0x74777D, "stripe": 0x74777D, "bay_door": 0x5A5E66, "rcs": 0x74777D}  # fmt: skip
PLAIN = {"panel": 0x74777D, "panel_in": 0x74777D, "panel_edge": 0x74777D, "tank": 0x74777D, "tank_plain": 0x74777D, "dome": 0x74777D, "hall_wall": 0x74777D, "hall_frame": 0x74777D, "bay_wall": 0x74777D,
         "bay_frame": 0x74777D, "mast": 0x74777D, "truss_tube": 0x74777D, "steel": 0x74777D, "slat": 0x74777D, "nozzle_skin": 0x54575D, "nozzle_throat": 0x26272A, "hazard": 0x74777D, "hazard_dark": 0x1C1C1E}  # fmt: skip
BLACK = ("nozzle", "bore", "interior")


def ea_explorer() -> CapitalStyle:
    """The Explorer's style."""
    materials = {
        **{role: _paint(role, color) for role, color in GRAYS.items()},
        **{role: _paint(role, color, 0.78, 0.05, False) for role, color in PLAIN.items()},
        **{role: Material(f"{PREFIX}_{role}", _lin(0x0A0A0B), metallic=0.3, roughness=0.9) for role in BLACK},
        "bay_lamp": _lamp("bay_lamp", 0xFFEBCB, 1.6), "bay_window": _lamp("bay_window", 0xFFD9A0, 0.9), "window": _lamp("window", 0xFFF0C4, 2.0),
        "barrel": _paint("barrel", 0x55565A, 0.5, 0.6), "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", 0x3A3C40),
    }  # fmt: skip
    style = Style(
        name="ea_explorer",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=0.12,
        streaks=0.1,
        grime=0.06,
        extra={"bare_metal": 0.04, "smudge": 0.06, "smudge_scale_m": 3.0, "speckle": 0.0, "streak_length_m": 6.0, "clean_edges": 1.0, **MOTTLE, "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE,
               "crease_band_rough": 0.08, "crease_band_in_shader": True},
    )  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08}, "coat": dict(COAT)})


def trims() -> Trims:
    """What is painted over the parts' own colors."""
    return Trims(red=_color(0x94281A), red_dull=_color(0x86281A), black=_color(0x0C0C0E), white=_color(0xD8D6D2), tank_red=_color(0xA41C22), dome_dark=_color(0x3C4049), dirt=_color(0x33322F),
                 rust=_color(0x5E3A1C), pale=_color(0xB0B3B8), deck=_color(0x5A5E64), line=_color(0xC8AE3C))  # fmt: skip


__all__ = ["LIGHTS", "SKIN", "ea_explorer", "trims"]

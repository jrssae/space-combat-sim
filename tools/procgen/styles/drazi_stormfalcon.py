"""The Drazi Stormfalcon's paint: calm gray plating that leans to violet, dull red ribs, panels and gun blisters, a white spine with a red
tip, dark guns, and a bulb that glows orange and red through the openings of its cage. The engines are dark: the game lights them under thrust.

The gray, the reds and the bulb come from the show's Sunhawk, where the red lies from the picture of the ship, both in the untracked
``references/`` (nothing of them is copied). Each paint is read as a share of the gray beside it in the same light. The game's key star is
warm, so every paint is a little bluer than it reads.
"""

from __future__ import annotations

from ..core.geometry import Material
from ..parts.drazi_stormfalcon_marks import Lights, Trims
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "sf"
Vec3 = tuple[float, float, float]

SKIN = PatchSkin(tone=0.08, patches=(Patches((26.0, 15.0), 0.18, ((0.5, 0.06), (0.25, 0.11))), Patches((10.0, 6.0), 0.14, ((0.5, 0.05), (0.2, 0.10)))), proud=0.08, scratches=0.08, sheen=0.05,
                 tile_m=16.0, tile=PatchTile(plates=((0.28, 0.94), (0.13, 0.87)), plate_m=(0.35, 2.2), chip_dark=0.65, target_mean=0.92))  # fmt: skip
METAL = 0.165  # the linear albedo a share of 1 stands for
STAR: Vec3 = (0.93, 1.0, 1.16)  # what the warm key star asks of a paint to read neutral
GRAY: Vec3 = (0.76, 0.69, 0.92)
RED: Vec3 = (1.0, 0.108, 0.112)
WHITE: Vec3 = (1.75, 1.75, 1.92)
ROUGHNESS, METALLIC = 0.88, 0.40
WEAR = (0.14, 0.10, 0.08)  # edge wear, streaks, grime
BAND_M, BAND_SHADE = 1.1, 0.62  # the dark band along the edges: its width and what it leaves of the paint
COAT = {"share": 0.0, "roughness": 0.8}  # its part of the hulls' clear coat: the usual one makes the plates read as plastic

BAY_GLOW = (1.0, 0.72, 0.5)  # the bay lamps' color, for the light in the hall
LIGHTS = Lights(cell=(_lin(0xEF7055), 1.7), web=(_lin(0xCB2E1A), 1.3), bay=(_lin(0xFFD9B4), 0.10), window=(_lin(0xFFD2A6), 0.30))


def _paint_of(share: Vec3 | float) -> Vec3:
    """A paint by its share of ``METAL``, brightened by what the near tile darkens it."""
    s = (share, share, share) if isinstance(share, float) else share
    return tuple(min(1.0, METAL * a * b / SKIN.tile.mean()) for a, b in zip(s, STAR, strict=True))  # type: ignore[return-value]


def _paint(role: str, share: Vec3 | float, rough: float = ROUGHNESS, metal: float = METALLIC) -> Material:
    return Material(f"{PREFIX}_{role}", _paint_of(share), paneled=True, metallic=metal, roughness=rough)


def _shade(share: float) -> Vec3:
    return tuple(share * c for c in GRAY)  # type: ignore[return-value]


def _lamp(role: str, color: Vec3, strength: float) -> Material:
    return Material(f"{PREFIX}_{role}", tuple(0.3 * c for c in color), emissive=color, emissive_strength=strength, roughness=0.6)


def drazi_stormfalcon() -> CapitalStyle:
    """The Stormfalcon's style."""
    black = lambda role: Material(f"{PREFIX}_{role}", _lin(0x030303), metallic=0.6, roughness=0.9)  # noqa: E731
    red = lambda role: _paint(role, RED, 0.82, 0.10)  # noqa: E731
    materials = {
        "hull": _paint("hull", GRAY), "hull_panel": _paint("hull_panel", _shade(0.8)), "hull_dark": _paint("hull_dark", _shade(0.3)), "pod": _paint("pod", _shade(0.88)), "cage": _paint("cage", _shade(1.05)),
        "band": red("band"), "panels": red("panels"), "blister": red("blister"), "tip": red("tip"), "stripe": red("stripe"), "groove": _paint("groove", _shade(0.12), 0.9, 0.3),
        "spine": _paint("spine", WHITE, 0.72, 0.15), "steel": _paint("steel", _shade(0.42), 0.6, 0.7), "well": _paint("well", _shade(0.42), 0.7, 0.6),
        "barrel": _paint("barrel", _shade(0.5), 0.55, 0.65), "muzzle": _paint("muzzle", _shade(0.22), 0.6, 0.6), "rcs": _paint("rcs", _shade(0.25), 0.7, 0.5),
        "hazard": _paint("hazard", 1.6), "hazard_dark": _paint("hazard_dark", 0.15), "nozzle_throat": _paint("nozzle_throat", 0.25, 0.6, 0.45),
        "bay_wall": _paint("bay_wall", _shade(0.75), 0.8, 0.1), "bay_frame": _paint("bay_frame", _shade(0.25), 0.7, 0.3), "bay_rail": _paint("bay_rail", 0.4, 0.5, 0.6), "bay_door": _paint("bay_door", RED, 0.7, 0.2),
        "bay_lamp": _lamp("bay_lamp", _lin(0xFFE2C4), 1.5), "bay_window": _lamp("bay_window", _lin(0xFFD9A0), 0.9),
        "bulb": Material(f"{PREFIX}_bulb", (0.10, 0.012, 0.008), roughness=0.7, drive=True), "lens": Material(f"{PREFIX}_lens", (0.05, 0.010, 0.008), roughness=0.25),
        **{role: black(role) for role in ("nozzle", "bore", "interior")},
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", 0.2),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    banded = tuple(materials[role].name for role in ("hull", "hull_panel", "pod", "cage"))
    style = Style(
        name="drazi_stormfalcon",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.03,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.05, "smudge": 0.08, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE,
               "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.6, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": banded},
    )  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08}, "coat": dict(COAT), "lit_by": "beam"})


def trims() -> Trims:
    """What is painted over the plating."""
    return Trims(joint=_paint_of(_shade(0.35)), dirt=_paint_of(_shade(0.3)), line=_paint_of(1.3), glass=_paint_of(_shade(0.2)), grime=0.34)


__all__ = ["BAY_GLOW", "COAT", "LIGHTS", "METAL", "SKIN", "drazi_stormfalcon", "trims"]

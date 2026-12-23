"""The Nova-class destroyer's style: the fleet's capital machinery and roles (``styles/ea_capital.py``: lit bays in Babylon 5's grey bay
metal, the engines' blue-white) in the Agamemnon pattern the Omega wears (``styles/patch_skin.PatchSkin``), in the Nova's own older,
darker, slightly green grey.

``LIGHTNESS`` says how far the plating goes from that grey toward the Omega's lighter, cooler one: a little (``a``), or half that with
the older hue and plate contrast kept (``a2``). Round it, as the references have it: dark recesses along the spine with rows of red
canisters, dark grey guns, red engine nacelles with blue collars at the nozzles, pale tanks and yellow-trimmed retro ovals at the chin.
"""

from __future__ import annotations

import dataclasses

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle
from .ea_capital import DEFAULT_LOOK, ENGINE_GLOW, LOOKS, SOFT_PAINT, bay_metal_materials, capital_style
from .ea_civilian import lin
from .ea_omega import EDGE_BAND, MOTTLE
from .ea_omega import GREYS as OMEGA_GREYS
from .patch_skin import PatchSkin, PatchTile

PREFIX = "ean"
# Each lightness: the share of the way from the older grey, as it reads, to the Omega's, and how much of the older hue it keeps (only
# the value lightened).
LIGHTNESS = {"today": (0.0, 0.0), "a": (0.22, 0.0), "a2": (0.11, 0.75)}
WORN = 0.66  # how much of its plain paint the older skin showed under its dark seams and patches
# The Agamemnon pattern in closer tones than the Omega's: the stills' courses of even blocks, painted in the atlas, and near the eye plates
# a step or two of grey apart, none small or dark enough to read as a lone brick.
TILE = PatchTile(plates=((0.30, 0.90), (0.14, 0.82)), plate_m=(0.9, 4.0), chip_dark=0.45, target_mean=0.90)
SKIN = PatchSkin(tone=0.07, patches=(), proud=0.0, scratches=0.0, sheen=0.06, tile_m=16.0, tile=TILE)
# The older Nova's plate contrast, kept with its hue: the blocks wander further in tone and the near plates a shade darker.
TILE_WORN = PatchTile(plates=((0.30, 0.82), (0.14, 0.70)), plate_m=(0.9, 4.0), chip_dark=0.55, target_mean=0.86)
SKIN_WORN = PatchSkin(tone=0.2, patches=(), proud=0.0, scratches=0.0, sheen=0.06, tile_m=16.0, tile=TILE_WORN)
SKINS = {"a2": SKIN_WORN}
DEFAULT_LIGHTNESS = "a2"
METALLIC = 0.2
ROUGHNESS = {"hull": 0.78, "hull_panel": 0.79, "hull_dark": 0.82}
CREASE_BAND = {"crease_band_m": 2.2, "crease_band_shade": 0.42, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 1.2}
# Read off the stills: the canisters' red, the bells' blue and their red bands, the guns and the bare fittings.
CANISTER_RED = 0x8D1913  # with a metal's finish: a paint's sheen turns it pink under a lamp
RED, BELL_BLUE, BELL_RED, GUN, HOUSING, STEEL = 0x6C1712, 0x2C3A7C, 0x7A1814, 0x5E6062, 0x4E5052, 0x6A6D6E
# The bow's fittings in the reference renders: pale tanks with a red ring, the retro ovals' yellow trim and grey nozzle rings, and
# the recesses dark grey rather than black.
PALE, TRIM_YELLOW, RING_GREY, RETRO_WALL, RETRO_FLOOR = 0x85888A, 0x9A8420, 0x8E9092, 0x26272A, 0x5A5C5F
CANISTER_FRAME = 0x85837C  # the light frames round the canisters' dark seats
RING_HOLE = 0x141416
RETRO_LAMP, RETRO_GLOW = (1.0, 0.9, 0.7), 0.015  # a faint warm light on the retro ovals' plates, so they read grey in their recess, the rings' holes dark
BORE_LIP, BLACK = 0x161618, 0x020202  # a bore's first meters, and past them no light comes back
COAT = {"share": 0.25, "roughness": 0.8}  # its part of the hulls' clear coat: the usual one puts a hard white spot on every plate facing the star
HALO_BLUE = 0x6C9CFF
GLOW_CORE, GLOW_HALO = 1.9, 0.75


def _mix(a: tuple, b: tuple, share: float) -> tuple[float, float, float]:
    return tuple(float(x) + share * (float(y) - float(x)) for x, y in zip(a, b, strict=True))  # type: ignore[return-value]


def greys(lightness: str = DEFAULT_LIGHTNESS) -> dict[str, tuple[float, float, float]]:
    """The plating's greys by role (linear, as they read): today's, the given share of the way to the Omega's. The dark recesses stay."""
    share, keep = LIGHTNESS[lightness]
    today = {role: tuple(c * (WORN if role != "hull_dark" else 1.0) for c in capture_albedo(v)) for role, v in SOFT_PAINT[DEFAULT_LOOK].items()}
    out = {}
    for role, old in today.items():
        mixed = _mix(old, lin(OMEGA_GREYS[role]), share if role != "hull_dark" else 0.0)
        valued = tuple(c * _luma(mixed) / max(_luma(old), 1e-9) for c in old)  # the older hue at the mixed value
        out[role] = _mix(mixed, valued, keep)
    return out


def _luma(rgb: tuple) -> float:
    return 0.2126 * float(rgb[0]) + 0.7152 * float(rgb[1]) + 0.0722 * float(rgb[2])


def skin_of(lightness: str = DEFAULT_LIGHTNESS) -> PatchSkin:
    """The plating pattern a lightness wears."""
    return SKINS.get(lightness, SKIN)


def ea_nova(lightness: str = DEFAULT_LIGHTNESS) -> CapitalStyle:
    """The Nova's style with its plating at one of the lightnesses."""
    if lightness not in LIGHTNESS:
        raise ValueError(f"the Nova has no lightness {lightness!r}; it has {sorted(LIGHTNESS)}")
    skin = skin_of(lightness)
    chosen = dataclasses.replace(LOOKS[DEFAULT_LOOK], plate_tone=skin.tone, plate_grime=0.04, metallic=METALLIC)
    style = capital_style(chosen, f"ea_nova_{lightness}", PREFIX, skin)
    paint = greys(lightness)
    plain = lambda name, srgb, metallic, rough: Material(f"{PREFIX}_{name}", capture_albedo(srgb), metallic=metallic, roughness=rough)  # noqa: E731
    materials = {**style.style.materials, **bay_metal_materials(PREFIX)}
    for role, rough in ROUGHNESS.items():
        materials[role] = dataclasses.replace(materials[role], roughness=rough, albedo=paint[role])
    # The bores and throats are bare black metal, which gives no light back; what is round and wears no edge band is ``casing``.
    materials |= {"barrel": plain("barrel", GUN, 0.1, 0.84), "gun": plain("gun", HOUSING, 0.1, 0.82),
                  "bore_lip": plain("bore_lip", BORE_LIP, 0.0, 0.95), "bore": plain("bore", BLACK, 1.0, 1.0), "steel": plain("steel", STEEL, 0.1, 0.8),
                  "red": plain("red", RED, 0.0, 0.8), "canister_red": plain("canister_red", CANISTER_RED, 0.9, 0.7), "engine_blue": plain("engine_blue", BELL_BLUE, 0.1, 0.75), "engine_red": plain("engine_red", BELL_RED, 0.1, 0.75),
                  "pale": plain("pale", PALE, 0.1, 0.8), "trim_yellow": plain("trim_yellow", TRIM_YELLOW, 0.1, 0.8), "retro_wall": plain("retro_wall", RETRO_WALL, 0.1, 0.9), "retro_floor": plain("retro_floor", RETRO_FLOOR, 0.1, 0.9), "nozzle": plain("nozzle", BLACK, 1.0, 1.0),
                  "nozzle_throat": plain("nozzle_throat", BLACK, 1.0, 1.0), "rcs": plain("rcs", STEEL, 0.1, 0.8),
                  "casing": dataclasses.replace(materials["hull_panel"], name=f"{PREFIX}_casing", paneled=False, roughness=0.84, metallic=0.1)}  # fmt: skip
    # The tile darkens what it covers by its mean: every paint is brightened as much, so the grey reads as chosen.
    lift = 1.0 / skin.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(min(1.0, c * lift) for c in m.albedo)) for k, m in materials.items()}
    extra = {**style.style.extra, "speckle": 0.0, "smudge": 0.06, "bare_metal": 0.03, "clean_edges": 1.0, **CREASE_BAND, **MOTTLE,
             "crease_band_fill_materials": tuple(materials[role].name for role in ROUGHNESS)}  # fmt: skip
    band = {**EDGE_BAND, "shade": CREASE_BAND["crease_band_shade"], "rough": CREASE_BAND["crease_band_rough"]}
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, extra=extra), surface={"edge_band": band, "coat": dict(COAT)})


def trim_paints() -> dict[str, tuple[float, float, float]]:
    """The paint the chin's fittings carry over their own: the tanks' red ring, the retro ovals' yellow trim and nozzle rings."""
    lift = 1.0 / skin_of().tile.mean()
    return {k: tuple(c * lift for c in capture_albedo(v)) for k, v in (("red", BELL_RED), ("yellow", TRIM_YELLOW), ("ring", RING_GREY), ("hole", RING_HOLE), ("frame", CANISTER_FRAME))}  # type: ignore[misc]


def retro_lamp() -> tuple[tuple[float, float, float], float]:
    """The retro ovals' lamp rings: their color and strength."""
    return RETRO_LAMP, RETRO_GLOW


def engine_light() -> tuple[tuple[tuple[float, float, float], float], tuple[tuple[float, float, float], float]]:
    """The engines' light, each a color and its strength: the hot middle, and the bluer light round it."""
    return (lin(ENGINE_GLOW), GLOW_CORE), (lin(HALO_BLUE), GLOW_HALO)


def pair_style() -> Style:
    """The turning pairs' paint: the hull's, as it reads under its near tile, which they go without, and with no edge band."""
    style, mean = ea_nova().style, skin_of().tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


__all__ = ["COAT", "DEFAULT_LIGHTNESS", "LIGHTNESS", "ea_nova", "engine_light", "greys", "pair_style", "retro_lamp", "skin_of", "trim_paints"]

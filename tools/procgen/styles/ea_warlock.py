"""The Warlock-class destroyer's style: the fleet's capital machinery and roles (``styles/ea_capital.py``) in the plating the Omega
wears (``styles/patch_skin.PatchSkin``, its tile and satin finish), in a light cool gray of its own, with the upper hull's armor a
shade lighter: it carries the diamond pattern (``parts/ea_warlock_paint.py``).

Round it, the colors of the two classes before it: the Omega's red coolant pods on the neck and its guns darker than the hull, here in
gunmetal; the Nova's red band and blue collar on each engine bell, its pale tanks with a red ring and its small yellow trim. Its own are
the yellow tip and dark red band on the boom, warm windows in the lower block, amber lamps in the torpedo pods' faces, and halls lit amber.
"""

from __future__ import annotations

import dataclasses

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle
from .ea_capital import DEFAULT_LOOK, LOOKS, bay_metal_materials, capital_style
from .ea_civilian import lin
from .ea_nova import BELL_BLUE, BELL_RED, COAT, TRIM_YELLOW
from .ea_omega import EDGE_BAND, METALLIC, PAINTS
from .patch_skin import PatchSkin, PatchTile

PREFIX = "eawl"
# The near tile: the Omega's grain, chips and hairlines over smaller, fainter plates, so the armor's diamonds read through it.
TILE = PatchTile(plates=((0.2, 0.9), (0.07, 0.82)), plate_m=(0.3, 2.2), target_mean=0.9)
SKIN = PatchSkin(tone=0.0, patches=(), proud=0.0, scratches=0.0, sheen=0.08, tile_m=16.0, tile=TILE)
# The plating's grays, linear from these as they are (the key star is warm, so the paint is bluer than it reads): the armor
# (``hull``) lightest, the lower hull's plates a shade under it, the works between the plates darker again.
GREYS = {"hull": 0x505B68, "hull_panel": 0x444D59, "hull_dark": 0x14171E}
ROUGHNESS = {"hull": 0.7, "hull_panel": 0.74, "hull_dark": 0.8}
FITTING = 0x363D46
# A dark rim round every plate, thin enough to read as the joint between two.
CREASE_BAND = {"crease_band_m": 2.0, "crease_band_shade": 0.42, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 1.2}
MOTTLE = {"mottle": 0.05, "mottle_m": 12.0}  # the broad soft tones, fainter than the Omega's: the diamonds are the armor's pattern
STEEL, BELL = 0x474D55, 0x3A3E44
# The guns' gunmetal, darker than any plating and as blue (the warm key star browns a plain gray): the barrels, the houses, their armor plates and their bare rings.
GUN, HOUSING, GUN_PLATE, GUN_STEEL = 0x232A34, 0x2A333F, 0x323D4A, 0x46525F
GUNMETAL = 0.5  # how metallic
TANK_PALE = 0x788390  # the Nova's pale tanks, bluer: the warm key star turns a plain gray tan
BORE_LIP, BLACK = 0x0C0C0E, 0x020202
# The boom's tip and band and the pods' tube rims.
TIP_YELLOW, BAND_RED, TUBE_RIM = 0x5E5628, 0x5A1812, 0x596069
WINDOW_WHITE, WINDOW_AMBER, LAMP_RED, LAMP_GREEN = (1.0, 0.96, 0.88), (1.0, 0.66, 0.28), (1.0, 0.12, 0.04), (0.1, 1.0, 0.25)
PANE = (1.0, 0.86, 0.62)
PALE = 0x8E949A  # the thin light seams on the armor and the bow bay's lip
# The bays' light, the show's warm amber, and its lamps.
BAY_AMBER, BAY_LAMP = 0xFFAE46, 0xFFC673
BAY_LAMP_STRENGTH, RED_STRENGTH = 5.0, 3.0


def ea_warlock() -> CapitalStyle:
    """The Warlock's style."""
    skin = SKIN
    chosen = dataclasses.replace(LOOKS[DEFAULT_LOOK], plate_tone=skin.tone, plate_grime=0.04, metallic=METALLIC)
    style = capital_style(chosen, "ea_warlock", PREFIX, skin)
    paint = {role: lin(rgb) for role, rgb in GREYS.items()}
    plain = lambda name, rgb, metallic, rough: Material(f"{PREFIX}_{name}", lin(rgb), metallic=metallic, roughness=rough)  # noqa: E731
    trim = lambda name, srgb: Material(f"{PREFIX}_{name}", capture_albedo(srgb), metallic=0.1, roughness=0.78)  # noqa: E731
    materials = {**style.style.materials, **bay_metal_materials(PREFIX)}
    for role in ("bay_light", "bay_light_deep", "bay_hall", "bay_metal"):
        materials[role] = dataclasses.replace(materials[role], emissive=lin(BAY_AMBER))
    materials["bay_lamp"] = dataclasses.replace(materials["bay_lamp"], emissive=lin(BAY_LAMP), emissive_strength=BAY_LAMP_STRENGTH)
    for role, rough in ROUGHNESS.items():
        materials[role] = dataclasses.replace(materials[role], roughness=rough, albedo=paint[role])
    materials |= {"fitting": dataclasses.replace(materials["hull_panel"], name=f"{PREFIX}_fitting", albedo=lin(FITTING), paneled=False, roughness=0.8),
                  "barrel": plain("barrel", GUN, GUNMETAL, 0.55), "gun": plain("gun", HOUSING, GUNMETAL, 0.6), "gun_steel": plain("gun_steel", GUN_STEEL, GUNMETAL, 0.5),
                  "tank": trim("tank", TANK_PALE), "trim_red": trim("trim_red", BELL_RED), "collar_blue": trim("collar_blue", BELL_BLUE), "trim_yellow": trim("trim_yellow", TRIM_YELLOW), "steel": plain("steel", STEEL, METALLIC, 0.76),
                  "pod_red": dataclasses.replace(PAINTS["pod_red"], name=f"{PREFIX}_pod_red"), "lip": plain("lip", PALE, 0.0, 0.7), "bell": plain("bell", BELL, 0.4, 0.66), "bore_lip": plain("bore_lip", BORE_LIP, 0.0, 0.95), "bore": plain("bore", BLACK, 1.0, 1.0),
                  "nozzle_throat": plain("nozzle_throat", BLACK, 1.0, 1.0)}  # fmt: skip
    materials["red_lamp"] = dataclasses.replace(materials["window"], name=f"{PREFIX}_red_lamp", emissive=LAMP_RED, emissive_strength=RED_STRENGTH)
    materials["pane"] = dataclasses.replace(materials["window"], name=f"{PREFIX}_pane", emissive=PANE, emissive_strength=1.2)  # a cabin's window
    # The tile darkens what it covers by its mean: every paint is brightened as much, so the gray reads as chosen.
    lift = 1.0 / skin.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(min(1.0, c * lift) for c in m.albedo)) for k, m in materials.items()}
    extra = {**style.style.extra, "speckle": 0.0, "smudge": 0.06, "bare_metal": 0.03, "clean_edges": 1.0, **CREASE_BAND, **MOTTLE,
             "crease_band_fill_materials": tuple(materials[role].name for role in ROUGHNESS)}  # fmt: skip
    band = {**EDGE_BAND, "shade": CREASE_BAND["crease_band_shade"], "rough": CREASE_BAND["crease_band_rough"]}
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, extra=extra), surface={"edge_band": band, "coat": dict(COAT)})


def trim_paints() -> dict[str, tuple[float, float, float]]:
    """The paints laid over the hull's own: the boom's yellow tip and red band and the pods' tube rims."""
    lift = 1.0 / SKIN.tile.mean()
    return {k: tuple(c * lift for c in lin(v)) for k, v in (("yellow", TIP_YELLOW), ("red", BAND_RED), ("rim", TUBE_RIM), ("black", BORE_LIP))}  # type: ignore[misc]


def turret_style() -> Style:
    """The turrets' paint: gunmetal all over, as the hull's paints read under its near tile, which they go without, and with no edge band."""
    style, mean = ea_warlock().style, SKIN.tile.mean()
    metal = {**style.materials, "steel": style.materials["gun_steel"], "hull_panel": style.materials["gun"]}
    metal["fitting"] = dataclasses.replace(metal["gun"], name=f"{PREFIX}_gun_plate", albedo=tuple(c / mean for c in lin(GUN_PLATE)))
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in metal.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


__all__ = ["BAY_LAMP", "COAT", "LAMP_GREEN", "LAMP_RED", "WINDOW_AMBER", "WINDOW_WHITE", "ea_warlock", "trim_paints", "turret_style"]

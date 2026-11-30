"""The Omega-class destroyer's style (M10-T68): the fleet's capital machinery and colours (``styles/ea_capital.py``: the looks' roles,
blue-white engines, lit bays in Babylon 5's grey bay metal), in the Agamemnon pattern instead of a panel mosaic (the maintainer,
2026-11-26, Q98; ``styles/patch_skin.PatchSkin``), reworked by Q109 (2026-11-29) as satin-matte light grey metal: hard-edged plates at
three sizes, pits, specks and scratches, and a darker band along every crease and rim. The Agamemnon model's textures (Chris
Kuhn's) and the show's stills are a style reference only; nothing is taken from them.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Mapping

from ..core.color import capture_albedo
from ..core.geometry import Material
from .capital import CapitalStyle
from .ea_capital import DEFAULT_LOOK, LOOKS, SOFT_PAINT, bay_metal_materials, capital_style
from .ea_civilian import lin
from .patch_skin import Patches, PatchSkin

PREFIX = "eao"
# The Agamemnon's manner in the stills' plating: big plates a little apart in tone, then patches a shade or two darker at three sizes
# (the textures' large blocks, their mid tiles and the small chips) and light scratches; nearly smooth, as the untextured Agamemnon
# (the maintainer, round 5: its bump map's plate relief read far too strong).
# The skin rework (the maintainer, 2026-11-29, Q109): hard-edged plates at three sizes about 8 to 10 % apart in value, so the mosaic
# reads at 300 to 1000 m as the stills' does, their roughness wandering from plate to plate, with pits, specks and scratches.
SKIN = PatchSkin(tone=0.11, patches=(Patches((18.0, 11.0), 0.35, ((0.6, 0.09), (0.4, 0.14))), Patches((9.0, 6.0), 0.3, ((0.7, 0.08), (0.3, 0.12))),
                                     Patches((4.5, 3.0), 0.25, ((1.0, 0.09),))), proud=0.0, scratches=0.4, sheen=0.08)
# The plating's greys (Q109): read neutral to slightly cool when lit, as the stills' and the Agamemnon textures' light grey, with
# near-black recesses for contrast. The key star is warm (it gives blue about two thirds of red), so the paint is bluer than it
# reads, by about three quarters of that; painted as is, not darkened as a capture.
GREYS = {"hull": 0x5D6A78, "hull_panel": 0x545F6E, "hull_dark": 0x1E222A}  # a shade darker than the first pass (the maintainer)
# Satin-matte metal: low-mid metallic and rough enough that big curved plates show no broad soft highlight (the balloon look).
METALLIC = 0.25
ROUGHNESS = {"hull": 0.7, "hull_panel": 0.72, "hull_dark": 0.78, "stripe": 0.72}
# A darker, rougher band of even width along every crease and rim (Q109), in place of the old flat-face band paint.
CREASE_BAND = {"crease_band_m": 3.0, "crease_band_shade": 0.3, "crease_band_rough": 0.1}  # three texels on the hull atlas: clear at mid range


# The Agamemnon's red pods and nacelle rings and its purple engine bands (M10-T68, round 5).
PAINTS = {"pod_red": Material(f"{PREFIX}_pod_red", capture_albedo(0x9E1E16)), "band_purple": Material(f"{PREFIX}_band_purple", capture_albedo(0x4A3C86))}


def ea_omega(look: str = DEFAULT_LOOK, livery: Mapping[str, int] | None = None) -> CapitalStyle:
    """The Omega's style in one of the fleet's looks (the soft finish's greys where the look has them), any role repainted by
    ``livery``."""
    if look not in LOOKS:
        raise ValueError(f"the Omega has no look {look!r}; it has {sorted(LOOKS)}")
    chosen = LOOKS[look]
    chosen = dataclasses.replace(chosen, paint={**chosen.paint, **SOFT_PAINT.get(look, {})}, plate_tone=SKIN.tone, plate_grime=0.04, metallic=METALLIC)
    style = capital_style(chosen, f"ea_omega_{look}", PREFIX, SKIN, livery)
    materials = {**style.style.materials, **bay_metal_materials(PREFIX), **PAINTS}
    for role, rough in ROUGHNESS.items():
        grey = {} if role in (livery or {}) or role not in GREYS else {"albedo": lin(GREYS[role])}
        materials[role] = dataclasses.replace(materials[role], roughness=rough, **grey)
    extra = {**style.style.extra, "speckle": 0.07, "smudge": 0.06, "bare_metal": 0.04, **CREASE_BAND}  # pits and specks, a little wear
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, extra=extra))


__all__ = ["CREASE_BAND", "GREYS", "METALLIC", "PAINTS", "PREFIX", "ROUGHNESS", "SKIN", "ea_omega"]

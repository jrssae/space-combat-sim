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
from . import Style
from .capital import CapitalStyle
from .ea_capital import DEFAULT_LOOK, LOOKS, SOFT_PAINT, bay_metal_materials, capital_style
from .ea_civilian import lin
from .patch_skin import Patches, PatchSkin, PatchTile

PREFIX = "eao"
# The Agamemnon's manner in the stills' plating: big plates a little apart in tone, then patches a shade or two darker at three sizes
# (the textures' large blocks, their mid tiles and the small chips) and light scratches; nearly smooth, as the untextured Agamemnon
# (the maintainer, round 5: its bump map's plate relief read far too strong).
# The skin rework (the maintainer, 2026-11-29, Q109): hard-edged plates at three sizes about 8 to 10 % apart in value, so the mosaic
# reads at 300 to 1000 m as the stills' does, their roughness wandering from plate to plate, with pits, specks and scratches.
# Since Q109's v5 the atlas, at about a metre a texel, keeps no hard-edged pattern of its own: its broad tones are soft patches a
# dozen metres across (``MOTTLE``), smooth at that texel, and its crease band is a distance field the hull shader cuts sharp at any
# range (``EDGE_BAND``). The fine grain, chips and hairlines in the manner of the Agamemnon's Grey_Base are a tile the game
# lays over the hull in its own space (``PatchTile``), over crisp plates, each cell turned and mirrored its own way so its period does
# not weave.
# The near tile is the show's weave of long rectangles in slightly different greys (measured in ``agamemnon_bow_side.png``: the plates' tones
# spread 11 to 17 % of their mean, about 8 m by 3 m each), not the loose small plates it had, which spread 5 %. It is 32 m across, so
# that its period does not show on a shield 150 m long.
TILE = PatchTile(weave=(0.48, 1.0), target_mean=0.72)
SKIN = PatchSkin(tone=0.0, patches=(), proud=0.0, scratches=0.0, sheen=0.08, tile_m=32.0, tile=TILE)
# The plating's greys (Q109): read neutral to slightly cool when lit, as the stills' and the Agamemnon textures' light grey, with
# near-black recesses for contrast. The key star is warm (it gives blue about two thirds of red), so the paint is bluer than it
# reads, by about three quarters of that; painted as is, not darkened as a capture. Warmed at the same value since: lit by the game's
# star the older ones (0x45505A, 0x3E4753, 0x14171E) gave back 1.10 to 1.15 as much blue as red, the show's plates 0.84 to 1.00.
# Darkened together by about half in linear light (the maintainer, 2026-12-02: "darken the main skin tone to better match the
# reference images"): a lit flank now sits at about half the name board's brightness on screen, as in the stills (0.45 to 0.53),
# where it sat at two thirds (0x5D6A78, 0x545F6E, 0x1E222A before). The band darkens whatever it covers by the same share.
GREYS = {"hull": 0x484F58, "hull_panel": 0x41474F, "hull_dark": 0x14171B}
# Satin-matte metal: low-mid metallic and rough enough that big curved plates show no broad soft highlight (the balloon look).
METALLIC = 0.25
ROUGHNESS = {"hull": 0.7, "hull_panel": 0.72, "hull_dark": 0.78, "stripe": 0.72}
# A darker, rougher band of even width along every crease and rim (Q109), in place of the old flat-face band paint.
CREASE_BAND = {"crease_band_m": 3.0, "crease_band_shade": 0.3, "crease_band_rough": 0.1, "crease_band_in_shader": True}  # three texels on the hull atlas: clear at mid range
# The manifest's ``edge_band`` (the game's ``HullEdgeBandMaterial``): where the band's field in the occlusion channel cuts, and its
# shade and roughness, as the baked band had them.
EDGE_BAND = {"threshold": 0.5, "shade": CREASE_BAND["crease_band_shade"], "rough": CREASE_BAND["crease_band_rough"]}
MOTTLE = {"mottle": 0.10, "mottle_m": 12.0}  # "a bit more" (the maintainer, v5.1)
# Small details are painted in the band's dark whole (the maintainer, 2026-12-01: "there are details that are small enough that
# they should be painted uses the darker color since only a tiny amount of grey is visible"): grey the band leaves in a patch
# under about six metres across (none of it this far past the band; 3 m before v5.3, the maintainer: "paint more dark" over
# the stern's lumps). Big plates keep their grey; coloured pieces their colour.
FILL_M = 3.0


# The Agamemnon's red pods and nacelle rings and its purple engine bands (M10-T68, round 5).
PAINTS = {"pod_red": Material(f"{PREFIX}_pod_red", capture_albedo(0x9E1E16)), "band_purple": Material(f"{PREFIX}_band_purple", capture_albedo(0x4A3C86))}


CASING_DARK = 0.3  # the guns' dark metal, a share of their light one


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
    # The tile darkens what it covers by its mean: every paint is brightened as much, so the grey reads as approved (the far mesh,
    # which has no tile, bakes the same mean into its maps).
    lift = 1.0 / TILE.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(min(1.0, c * lift) for c in m.albedo))
                 for k, m in materials.items()}
    # The guns' own metal: the plating's darker grey and a near black, without the edge band, which would swallow parts this small.
    materials["casing"] = dataclasses.replace(materials["hull_panel"], name=f"{PREFIX}_casing", paneled=False)
    materials["casing_dark"] = dataclasses.replace(materials["casing"], name=f"{PREFIX}_casing_dark", albedo=tuple(CASING_DARK * c for c in materials["casing"].albedo))
    extra = {**style.style.extra, "speckle": 0.0, "smudge": 0.06, "bare_metal": 0.04, "clean_edges": 1.0, **CREASE_BAND, **MOTTLE,  # the specks are the tile's
             "crease_band_fill_m": FILL_M, "crease_band_fill_materials": tuple(materials[role].name for role in GREYS)}
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials, extra=extra), surface={"edge_band": dict(EDGE_BAND)})


def gun_style(look: str = DEFAULT_LOOK) -> Style:
    """The paint of a gun that is a model of its own: the hull's, as it reads under its near tile, which the gun goes without, and with no
    edge band."""
    style, mean = ea_omega(look).style, TILE.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


__all__ = ["CREASE_BAND", "EDGE_BAND", "FILL_M", "GREYS", "METALLIC", "MOTTLE", "PAINTS", "PREFIX", "ROUGHNESS", "SKIN", "TILE", "ea_omega", "gun_style"]

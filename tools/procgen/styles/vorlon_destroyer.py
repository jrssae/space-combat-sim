"""The Vorlon transport's look: the Vorlons' living skin (``styles/organic.py``) at a hundred meters, and the ship's own lights.

Yellow-green with near-black blotches a meter or so across, wet enough for a broken white highlight along each lobe; the petals'
undersides deep blue with the same black, alight of themselves; the mouths dark. About one ship in five is red-based. Colors are linear
RGB, from the show's stills.
"""

from __future__ import annotations

from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle, Seamless
from .organic import VORLON, organic_style

SKIN = (0.185, 0.215, 0.012)  # brighter than the light fighter's, as its stills are
PRONG = (0.165, 0.19, 0.012)  # the prongs, a shade darker than the lobes they grow from
PETAL_INSIDE = (0.022, 0.045, 0.25)
MOUTH = (0.016, 0.017, 0.008)  # inside the tubes
DRIVE = (0.012, 0.014, 0.008)  # the stern round the slots, near black as the blotches, so that it suits a red ship too
METALLIC, ROUGHNESS = 0.1, 0.27
INSIDE_ROUGHNESS = 0.8  # matte: the petals would flare white all over with the sun ahead
TONE, TONE_M = 0.3, 1.0  # how far the paint between the blotches wanders lighter and darker, and over what length
BRUSHED = {"smudge": 0.5, "smudge_scale_m": 0.3, "metal_finish": {"noise_m": 0.2, "noise_rough": 0.12, "dirt_rough": 0.7, "grime_dirt": 0.0}}
# The lights, as (color, strength): the stern slots' yellow at full thrust (at rest the game shows a fifth, ``engine_idle_glow``), the petals'
# undersides, the striping inside the prongs, and the small pale light at the bottom of each tube.
DRIVE_GLOW = ((1.0, 0.62, 0.10), 5.0)
PETAL_GLOW = ((0.10, 0.20, 1.0), 0.07)
PRONG_GLOW = ((0.30, 0.85, 0.75), 0.30)
TUBE_GLOW = ((0.45, 0.65, 1.0), 4.0)
# The Vorlon skin at this hull's size: blotches a meter or more across with firm edges and few spots between them, swelling slowly. The red
# ships are the show's dark wet copper, their paint taken down as far as the yellow's was brought up.
SHEEN = VORLON.but(pattern_scale_m=1.2, pattern_edge=0.85, pattern_cover=0.55, pattern_dark=0.97, pattern_rough=0.05, pattern_spots=0.35,
                   pattern_pulse=0.5, pattern_pulse_s=20.0, iri_strength=0.22, iri_base=0.02, glow_energy=0.012, coat=0.75,
                   variant_tint=tuple(0.68 * c for c in VORLON.variant_tint))
GLINT_FADE = 1.0  # highlights spread where the hull turns too sharply for a pixel, or thin prongs break up into white dots
PATTERN_DIMS_GLOW = 0.9  # how much of the painted glow a blotch covers: the petals' light shows blue between black


def vorlon_destroyer(red: bool = False) -> CapitalStyle:
    """The transport's capital style; ``red`` puts every ship in the second coloring, for a look sheet (in the game its name decides)."""
    base = organic_style("vorlon_destroyer", SKIN, PRONG, SKIN, METALLIC, ROUGHNESS)
    wet = {"metallic": METALLIC, "roughness": ROUGHNESS, "paneled": True}
    materials = {
        **base.materials,
        "skin": Material("vt_skin", SKIN, **wet),
        "prong": Material("vt_prong", PRONG, **wet),
        "petal": Material("vt_petal", SKIN, **wet),
        "petal_inside": Material("vt_petal_inside", PETAL_INSIDE, metallic=METALLIC, roughness=INSIDE_ROUGHNESS, paneled=True),
        "mouth": Material("vt_mouth", MOUTH, metallic=METALLIC, roughness=0.6),
        "drive": Material("vt_drive", DRIVE, metallic=METALLIC, roughness=ROUGHNESS, drive=True),
    }
    style = Style(**{**base.__dict__, "materials": materials, "grime": TONE, "grime_scale_m": TONE_M,
                     "panel_line_darkness": 1.0, "panel_line_width_m": 1e-9, "groove_depth_m": 0.0,  # weathered as plates are, with no plates
                     "extra": {**base.extra, **BRUSHED}})
    sheen = SHEEN.but(variant_all=1.0) if red else SHEEN
    return CapitalStyle("vorlon_destroyer", style, Seamless(), {"sheen": sheen.to_json(), "pattern_dims_glow": PATTERN_DIMS_GLOW, "glint_fade": GLINT_FADE})


__all__ = ["DRIVE_GLOW", "PATTERN_DIMS_GLOW", "PETAL_GLOW", "PRONG_GLOW", "SHEEN", "SKIN", "TUBE_GLOW", "vorlon_destroyer"]

"""What the Vorlons' ships share in their looks: the living skin (``styles/organic.py``) at a ship's size, its wet gloss, the brushed-in tone
between the blotches, the petals' deep blue and the drive's yellow light. Each ship's own style names its paints and numbers over these.
"""

from __future__ import annotations

from collections.abc import Mapping

from ..core.geometry import Material
from ..core.sheen import Sheen
from . import Style
from .capital import CapitalStyle, Seamless
from .organic import VORLON, organic_style

METALLIC, ROUGHNESS = 0.1, 0.27
WET = {"metallic": METALLIC, "roughness": ROUGHNESS, "paneled": True}
INSIDE = (0.022, 0.045, 0.25)  # the blue of the undersides and insides
INSIDE_ROUGHNESS = 0.8  # matte: they would flare white all over with the sun ahead
MOUTH = (0.016, 0.017, 0.008)  # inside tubes
DRIVE = (0.012, 0.014, 0.008)  # round the drive's light, near black as the blotches, so that it suits a red ship too
DRIVE_GLOW = ((1.0, 0.62, 0.10), 5.0)  # the drive's yellow at full thrust (at rest the game shows a fifth, ``engine_idle_glow``)
TUBE_GLOW = ((0.45, 0.65, 1.0), 4.0)  # the small pale light at the bottom of a tube
TONE = 0.3  # how far the paint between the blotches wanders lighter and darker
GLINT_FADE = 1.0  # highlights spread where the hull turns too sharply for a pixel, or thin prongs break up into white dots
PATTERN_DIMS_GLOW = 0.9  # how much of the painted glow a blotch covers: the light shows blue between black
FAR_MATTE = 0.6  # how dull a far mesh is at least: the few flat faces would flash white under a wet gloss


def sheen(blotch_m: float, **numbers: object) -> Sheen:
    """The Vorlon skin at a ship's size: blotches ``blotch_m`` or more across with firm edges and few spots between them, swelling slowly.
    The red ships are the show's dark wet copper, their paint taken down as far as the yellow's was brought up."""
    return VORLON.but(**{"pattern_scale_m": blotch_m, "pattern_edge": 0.85, "pattern_cover": 0.55, "pattern_dark": 0.97, "pattern_rough": 0.05, "pattern_spots": 0.35,
                         "pattern_pulse": 0.5, "pattern_pulse_s": 20.0, "iri_strength": 0.22, "iri_base": 0.02, "glow_energy": 0.012, "coat": 0.75,
                         "variant_tint": tuple(0.68 * c for c in VORLON.variant_tint), **numbers})


def ship_style(name: str, skin: tuple[float, float, float], limb: tuple[float, float, float], materials: Mapping[str, Material], tone_m: float, worn: Sheen,
               red: bool = False, bake: Mapping[str, object] | None = None, **surface: object) -> CapitalStyle:
    """A ship's capital style: its ``materials`` over the living skin's, the tone wandering over ``tone_m``, wearing ``worn``. ``red`` puts every
    ship in the second coloring, for a look sheet (in the game its name decides); ``bake`` adds keys to how its paint is baked,
    ``surface`` to every opaque surface."""
    base = organic_style(name, skin, limb, skin, METALLIC, ROUGHNESS)
    brushed = {"smudge": 0.5, "smudge_scale_m": 0.3 * tone_m,
               "metal_finish": {"noise_m": 0.2 * tone_m, "noise_rough": 0.12, "dirt_rough": 0.7, "grime_dirt": 0.0}}
    style = Style(**{**base.__dict__, "materials": {**base.materials, **materials}, "grime": TONE, "grime_scale_m": tone_m,
                     "panel_line_darkness": 1.0, "panel_line_width_m": 1e-9, "groove_depth_m": 0.0,  # weathered as plates are, with no plates
                     "extra": {**base.extra, **brushed, **(bake or {})}})
    dressed = worn.but(variant_all=1.0) if red else worn
    return CapitalStyle(name, style, Seamless(), {"sheen": dressed.to_json(), "pattern_dims_glow": PATTERN_DIMS_GLOW, "glint_fade": GLINT_FADE, **surface})


__all__ = ["DRIVE", "DRIVE_GLOW", "FAR_MATTE", "INSIDE", "INSIDE_ROUGHNESS", "METALLIC", "MOUTH", "ROUGHNESS", "TUBE_GLOW", "WET", "sheen", "ship_style"]

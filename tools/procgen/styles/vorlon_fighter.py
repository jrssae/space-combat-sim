"""The Vorlon fighter's look: the Vorlons' living skin (``styles/organic.py``) at a fighter's size, and the light of its gravity drive.

Yellow-green with near-black blotches up to a meter across, wet enough for a white highlight along each lobe and tendril; the insides of the
petals deep blue with the same black. About one ship in five is red-based. Colors are linear RGB, from the show's stills.
"""

from __future__ import annotations

from ..core.geometry import Material
from . import Style
from .organic import VORLON, organic_style

SKIN = (0.145, 0.165, 0.015)
TENDRIL = (0.13, 0.148, 0.014)  # the tendrils, a shade darker than the lobes they grow from
PETAL_INSIDE = (0.02, 0.05, 0.28)
DRIVE = (0.012, 0.014, 0.008)  # the stern around the slots, near black as the blotches, so that it suits a red ship too
METALLIC, ROUGHNESS = 0.1, 0.3
INSIDE_ROUGHNESS = 0.85  # matte: the hollow petals would flare white all over with the sun ahead
TONE, TONE_M = 0.3, 0.45  # how far the paint between the blotches wanders lighter and darker, and over what length
# Fine dark, duller strokes along the hull: the stills' highlights are long white bands broken up by them, not smooth streaks of light.
BRUSHED = {"smudge": 0.5, "smudge_scale_m": 0.13, "metal_finish": {"noise_m": 0.09, "noise_rough": 0.12, "dirt_rough": 0.7, "grime_dirt": 0.0}}
DRIVE_GLOW, DRIVE_STRENGTH = (1.0, 0.62, 0.10), 5.0  # the stern slots' yellow at full thrust; at rest the game shows a fifth (`engine_idle_glow`)
# The capitals' Vorlon skin at this hull's size: smaller, denser blotches with firmer edges and no spots between them, swelling more slowly;
# less shimmer and glow, so that they stay near black; and most of the coat of gloss.
SHEEN = VORLON.but(pattern_scale_m=0.62, pattern_edge=0.85, pattern_cover=0.52, pattern_dark=0.97, pattern_rough=0.05, pattern_spots=0.0,
                   pattern_pulse=0.5, pattern_pulse_s=20.0, iri_strength=0.22, iri_base=0.02, glow_energy=0.008, coat=0.75)


def _fighter() -> Style:
    base = organic_style("vorlon_fighter", SKIN, TENDRIL, SKIN, METALLIC, ROUGHNESS)
    materials = {
        **base.materials,
        "skin": Material("vf_skin", SKIN, metallic=METALLIC, roughness=ROUGHNESS, paneled=True),
        "tendril": Material("vf_tendril", TENDRIL, metallic=METALLIC, roughness=ROUGHNESS, paneled=True),
        "petal": Material("vf_petal", SKIN, metallic=METALLIC, roughness=ROUGHNESS, paneled=True),
        "petal_inside": Material("vf_petal_inside", PETAL_INSIDE, metallic=METALLIC, roughness=INSIDE_ROUGHNESS, paneled=True),
        "drive": Material("vf_drive", DRIVE, metallic=METALLIC, roughness=ROUGHNESS, drive=True),
    }
    return Style(**{**base.__dict__, "name": "vorlon_fighter", "materials": materials, "grime": TONE, "grime_scale_m": TONE_M,
                    "panel_line_darkness": 1.0, "panel_line_width_m": 1e-9, "groove_depth_m": 0.0,  # weathered as plates are, with no plates
                    "extra": {**base.extra, **BRUSHED}})


VORLON_FIGHTER = _fighter()

__all__ = ["DRIVE_GLOW", "DRIVE_STRENGTH", "PETAL_INSIDE", "SHEEN", "SKIN", "TENDRIL", "VORLON_FIGHTER"]

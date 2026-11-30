"""The Frazi's look (M10-T38, Q102): the Narn texture pack (``styles/narn.py``: big plates with a strong plate-to-plate tint,
chipped edges, grime and streaks aft) in the fighter's own paint, as docs/design-references.md describes the show's Frazi: pale
grey to white plating, orange-red chevrons and dark red trim. The chevrons and the trim are painted by the generator
(``CHEVRON``, ``TRIM``); the plating, the glass and the metal are the style's.

A hull built after Q69, so it wears the subtle seams of every new style; the plates are sized for a 17 m fighter, not the
transport's 70 m. Colours are sRGB as the show's stills read lit; ``capture_albedo`` turns them into the paint that shows them in
the game.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .narn import NARN, _lin

CHEVRON = 0xD24A1E  # the orange-red chevrons
TRIM = 0x6A1B17  # the dark red trim along the edges
PAINT = {"hull": 0xD2D3CE, "hull_panel": 0xB8BAB4, "hull_dark": 0x4C4F4D, "stripe": CHEVRON}
PLATE_TONE = 0.07  # how far plate to plate the paint's value wanders
GUN_GLOW_STRENGTH = 0.8  # the faint light on each gun bore's floor, the throats' orange


def _frazi() -> Style:
    """The Narn style repainted: role names stay (the parts ask for them), the paint and the plate sizes are the fighter's."""
    materials = dict(NARN.materials)
    for role, colour in PAINT.items():
        materials[role] = replace(materials[role], name=materials[role].name.replace("nr_", "fz_"), albedo=capture_albedo(colour))
    materials["canopy_glass"] = Material("fz_canopy", capture_albedo(0x1A2420), metallic=0.3, roughness=0.15)
    materials["nozzle_throat"] = replace(materials["nozzle_throat"], name="fz_nozzle_throat", emissive=_lin(0xFFB070), emissive_strength=4.0)
    materials["gun_glow"] = Material("fz_gun_glow", capture_albedo(0x141413), emissive=_lin(0xFFB070), emissive_strength=GUN_GLOW_STRENGTH)
    return replace(NARN, name="narn_frazi", materials=materials, panel_size_m=0.7, panel_line_width_m=0.03, panel_tint_jitter=0.07,
                   seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE, panel_line_darkness=SEAM_LINE_DARKNESS,
                   extra={**NARN.extra, "streak_length_m": 0.2})


FRAZI = _frazi()

__all__ = ["CHEVRON", "FRAZI", "GUN_GLOW_STRENGTH", "PAINT", "PLATE_TONE", "TRIM"]

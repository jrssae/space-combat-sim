"""The Frazi's look (M10-T38, Q102; repainted from its stills in M10-T95, Q114): the Narn texture pack (``styles/narn.py``: big
plates with a strong plate-to-plate tint, chipped edges, grime and streaks aft) in the fighter's own paint, as its two stills
(``references/ship references/narn_frazi/``) show it: a mid green frame round a pale grey panel on the top and the belly, a thin
dark grey line between them, one bold orange chevron a side on the panel, dark gunmetal machinery, and a red light on the fins'
inner faces. The panel, the line, the chevrons and the light are the generator's (``PALE``, ``LINE``, ``CHEVRON``, ``FIN_LIGHT``);
the green, the machinery, the glass and the metal are the style's.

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

GREEN = 0x3E7A4A  # the frame: the outline, the prongs, the cockpit, the spine and the fins' borders
PALE = 0xBEBEB8  # the pale panel inside the frame
LINE = 0x3A3C3E  # the thin line between the panel and the frame
CHEVRON = 0xE8723A  # one bold orange chevron a side
GUNMETAL = 0x62655F  # the gun housings, the engine boxes and the tanks
FIN_LIGHT = 0xFF3020  # the red light falling on the fins' inner faces (Q114)
FIN_LIGHT_STRENGTH = 3.0
PAINT = {"hull": GREEN, "hull_panel": GUNMETAL, "hull_dark": 0x4C4F4D, "stripe": CHEVRON}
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

__all__ = ["CHEVRON", "FIN_LIGHT", "FIN_LIGHT_STRENGTH", "FRAZI", "GREEN", "GUNMETAL", "GUN_GLOW_STRENGTH", "LINE", "PAINT", "PALE", "PLATE_TONE"]

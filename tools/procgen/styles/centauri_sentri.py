"""The Sentri's look (M10-T38, Q102): the Centauri texture pack (``styles/centauri.py``: glossy paint, fine seams, an even tint,
little wear) in the fighter's own paint, as docs/design-references.md describes the show's Sentri: dark purple-maroon plating
with plain faces and a gold-framed lattice of dark bays in the crescent's leading edge (Q113: no gold ribs across the faces). The
lattice is painted by the generator (``RIB``, ``RECESS``); the plating, the glass and the metal are the style's.

A hull built after Q69, so it wears the subtle seams of every new style; the plates are sized for a 22 m fighter, not the
Brezebel's 120 m. Colours are sRGB as the show reads lit; ``capture_albedo`` turns them into the paint that shows them in the
game.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .centauri import CENTAURI, GLOW_SRGB, _lin

RIB = 0xA67C3A  # the gold-bronze frames of the leading edge's lattice
RECESS = 0x24101F  # the dark bays between the ribs in the leading edge's face
GUN_GLOW_STRENGTH = 0.8  # the faint light on each gun bore's floor, the throats' pink-white
PAINT = {"hull": 0x4E2242, "hull_panel": 0x47203D, "hull_dark": 0x2C1328, "stripe": RIB}


def _sentri() -> Style:
    """The Centauri style repainted: role names stay (the parts ask for them), the paint and the plate sizes are the fighter's."""
    materials = dict(CENTAURI.materials)
    for role, colour in PAINT.items():
        materials[role] = replace(materials[role], name=materials[role].name.replace("cn_", "st_"), albedo=capture_albedo(colour))
    materials["canopy_glass"] = Material("st_canopy", capture_albedo(0x1C1428), metallic=0.3, roughness=0.12)
    materials["nozzle_throat"] = replace(materials["nozzle_throat"], name="st_nozzle_throat", emissive=_lin(GLOW_SRGB), emissive_strength=4.0)
    materials["gun_glow"] = Material("st_gun_glow", capture_albedo(0x141218), emissive=_lin(GLOW_SRGB), emissive_strength=GUN_GLOW_STRENGTH)
    return replace(CENTAURI, name="centauri_sentri", materials=materials, panel_size_m=0.9, panel_line_width_m=0.035,
                   seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE, panel_line_darkness=SEAM_LINE_DARKNESS)


SENTRI = _sentri()

__all__ = ["GUN_GLOW_STRENGTH", "PAINT", "RECESS", "RIB", "SENTRI"]

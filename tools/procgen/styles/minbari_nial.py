"""The Nial's look (M10-T39, Q106, Q108; docs/design-references.md, "Minbari Nial heavy fighter"): the Minbari Flyer's family
(``styles/minbari_flyer.py``, T58): a pale grey-blue body under the hexagonal grid (Q45), purple shading over it in soft waves (the
show's iridescence), the prow and the fins a clear blue, the small fittings a mid blue; dark tones only in the hexagons' thin seams.
A low-gloss paint with little metal, as the Flyer's, so the faces in shadow stay light.

The purple and the blue are painted by the generator (``VIOLET`` and ``BLUE`` over the ``hull`` pale); the fins' rims
are ``edge``, a pale lavender lit from within by the generator's lamps along them (pools that fade along the rim and break on the
hexagons' seams, not a solid stripe). Colours are sRGB as the show reads lit;
``capture_albedo`` turns them into the paint that shows them in the game.
"""

from __future__ import annotations

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .ea_civilian import lin

PALE = 0xB6C6E6  # the body's pale grey-blue (the Flyer's 0xA4C4F2, a little greyer)
VIOLET = 0x9A7EDC  # the purple of the iridescence, in waves over the pale
BLUE = 0x5080E6  # the prow's and the fins' clear blue (the Flyer's fins' 0x3E6EE0, a little lighter)
DEEP = 0x4C66C0  # the mid blue of the spindles, the petals and the spikes
METALLIC, ROUGHNESS = 0.12, 0.6  # the Flyer's low-gloss paint
GLOW_SRGB = 0xA89CFF  # the edges' light, a soft violet-blue
EDGE = 0xC2B6F2  # the rims' pale lavender under their light
RIM_GLOW_STRENGTH = 2.0
DRIVE_SRGB = 0xB8C8FF  # the tail's gravitic glow
GUN_GLOW_STRENGTH = 0.8  # the faint light on each gun bore's floor
HEX_M = 0.7  # the hexagons across their flats: a 22 m hull's share of the Flyer's 1.2 m on 40 m
HEX_TONE = 0.05


def _nial() -> Style:
    """The Nial's paint on the Minbari pack: role names as the parts ask for them."""
    metal, rough = METALLIC, ROUGHNESS
    hull = Material("nl_hull", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough)
    deep = Material("nl_deep", capture_albedo(DEEP), paneled=True, metallic=metal, roughness=rough)
    edge = Material("nl_edge", capture_albedo(EDGE), paneled=True, metallic=metal, roughness=0.3)
    drive = Material("nl_drive", capture_albedo(0x6C7CB0), metallic=0.3, emissive=lin(DRIVE_SRGB), emissive_strength=3.0)
    dark = Material("nl_dark", capture_albedo(0x10101A))
    gun_glow = Material("nl_gun_glow", capture_albedo(0x10101A), emissive=lin(GLOW_SRGB), emissive_strength=GUN_GLOW_STRENGTH)
    materials = {
        "hull": hull, "hull_panel": Material("nl_hull_panel", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough),
        "hull_dark": deep, "stripe": hull, "hazard": hull, "hazard_dark": deep,
        "canopy_glass": Material("nl_canopy", capture_albedo(0x14122A), metallic=0.3, roughness=0.12), "canopy_frame": deep,
        "nozzle": deep, "nozzle_throat": drive, "barrel": deep, "bore": dark, "interior": dark, "rcs": deep, "edge": edge, "gun_glow": gun_glow,
    }  # fmt: skip
    return Style(name="minbari_nial", materials=materials, panel_size_m=HEX_M, panel_line_width_m=0.03, panel_line_darkness=SEAM_LINE_DARKNESS,
                 panel_tint_jitter=0.0, hatch_fraction=0.0, edge_wear=0.0, edge_wear_width_m=1e-9, streaks=0.0, grime=0.02, soot=0.0,
                 seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE,
                 extra={"bare_metal": 0.0, "smudge": 0.0, "speckle": 0.0, "paint_roughness": rough, "rivets": 0.0})


NIAL = _nial()

__all__ = ["BLUE", "DEEP", "DRIVE_SRGB", "EDGE", "GLOW_SRGB", "HEX_M", "HEX_TONE", "METALLIC", "NIAL", "PALE", "RIM_GLOW_STRENGTH", "ROUGHNESS", "VIOLET"]

"""The Drazi texture pack (M10-T39; docs/design-references.md, "Drazi Sky Serpent heavy fighter" and the Drazi capitals): gunmetal
grey plating, satin, with a mild plate-to-plate tint and little wear, red-orange rings round the hulls (painted by each generator as
bands in ``RING``), dark smoked glass, dark metal nozzles with orange-white throats. Read off the show's stills of the Sky Serpent
and the Sun-Hawk (gitignored, ``reports/refs/drazi_sky_serpent/web/``); the Drazi capitals (T29, T30, T59) can take it as it is.

A hull built after Q69, so it wears the subtle seams of every new style. Colours are sRGB as the stills read lit; ``capture_albedo``
turns them into the paint that shows them in the game.
"""

from __future__ import annotations

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .ea_civilian import lin

GUNMETAL = 0x8C9299
RING = 0xC8492A  # the red-orange rings
RING_DARK = 0x8A2A1A  # the rings' darker edge
GLOW_SRGB = 0xFFB070


def _drazi() -> Style:
    dark = Material("dz_hull_dark", capture_albedo(0x4A4E54), paneled=True, metallic=0.55, roughness=0.45)
    return Style(
        name="drazi",
        materials={
            "hull": Material("dz_hull", capture_albedo(GUNMETAL), paneled=True, metallic=0.55, roughness=0.42),
            "hull_panel": Material("dz_hull_panel", capture_albedo(0x7D838A), paneled=True, metallic=0.55, roughness=0.42),
            "hull_dark": dark,
            "stripe": Material("dz_stripe", capture_albedo(RING), paneled=True, metallic=0.3, roughness=0.5),
            "hazard": Material("dz_hazard", capture_albedo(0xD8B03A)),
            "hazard_dark": Material("dz_hazard_dark", capture_albedo(0x262626)),
            "canopy_glass": Material("dz_canopy", capture_albedo(0x1A1C20), metallic=0.3, roughness=0.12),
            "canopy_frame": dark,
            "nozzle": Material("dz_nozzle", capture_albedo(0x34363A), metallic=0.8),
            "nozzle_throat": Material("dz_nozzle_throat", capture_albedo(0x141413), metallic=0.8, emissive=lin(GLOW_SRGB), emissive_strength=3.0),
            "barrel": Material("dz_barrel", capture_albedo(0x45484D), metallic=0.7),
            "bore": Material("dz_bore", (0.01, 0.01, 0.01)),
            "interior": Material("dz_interior", (0.02, 0.02, 0.022)),
            "rcs": Material("dz_rcs", capture_albedo(0x45484D), metallic=0.6),
        },
        panel_size_m=0.8, panel_line_width_m=0.03, panel_line_darkness=SEAM_LINE_DARKNESS, panel_tint_jitter=0.05, hatch_fraction=0.1,
        edge_wear=0.25, streaks=0.08, grime=0.05, seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE,
        extra={"bare_metal": 0.15, "smudge": 0.1, "speckle": 0.03, "paint_roughness": 0.55, "streak_length_m": 0.2, "rivets": 0.3},
    )


DRAZI = _drazi()

__all__ = ["DRAZI", "GLOW_SRGB", "GUNMETAL", "RING", "RING_DARK"]

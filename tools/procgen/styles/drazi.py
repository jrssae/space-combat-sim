"""The Drazi texture packs (M10-T39, T93; docs/design-references.md, the Drazi ships).

``DRAZI``, the capitals' pack (T29, T30, T59): gunmetal grey plating, satin, with a mild plate-to-plate tint and little wear,
red-orange rings round the hulls (painted by each generator as bands in ``RING``), dark smoked glass, dark metal nozzles with
orange-white throats. Read off the show's stills of the Sun-Hawk, whose hull carries the banded rings.

``SKY_SERPENT``, the Sky Serpent fighter's own colours on the same finish (Q111): a light lilac-grey hull (T96), a rust-red tail cone and
pod tails (``RUST``), no rings. Read off the maintainer's stills of the fighter (``references/ship references/drazi_sky_serpent/``).

A hull built after Q69, so it wears the subtle seams of every new style. Colours are sRGB as the stills read lit; ``capture_albedo``
turns them into the paint that shows them in the game.
"""

from __future__ import annotations

import dataclasses

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .ea_civilian import lin
from .earthforce import EARTHFORCE

GUNMETAL = 0x8C9299
RING = 0xC8492A  # the red-orange rings
RING_DARK = 0x8A2A1A  # the rings' darker edge
GLOW_SRGB = 0xFFB070
LILAC = 0xACA6B6  # the Sky Serpent's hull: a light lilac-grey (T96, Q114: lightened toward grey)
LILAC_PANEL = 0xA09AAA
LILAC_DARK = 0x6E6A78  # the violet-grey of its pylon and frames
RUST = 0x7E3426  # its tail cone and pod tails
PORT_GLOW_SRGB = 0xFFA060  # the lit ports in its nose
TIP_GLOW_SRGB = 0xFFC8B4  # the pale pink-white glow in its pods' gun bores
TIP_GLOW_STRENGTH = 2.0
# The Sky Serpent's gray skin is barer metal than its red caps, as the stills show it: nearly black with a bright band along the lit edge. The skin's
# metal and roughness, how much rougher and less metallic the red paint is (``RED_FINISH``), and the share and roughness of the clear coat.
SKIN_METAL = 0.66
SKIN_ROUGHNESS = 0.33
RED_FINISH = {"rough": 0.09, "metal": -0.16}
SERPENT_COAT = {"share": 0.4, "roughness": 0.5}

# The Sky Serpent's cockpit (linear), after the stills of the show's Drazi cabins: near-black, green-gray columns, green boards, yellow strips
# and red frames. ``MeshMaterials.cockpit`` in the game gives the lit ones their glow by name.
COCKPIT = {
    "dark": (0.007, 0.010, 0.009), "wall": (0.014, 0.021, 0.018), "metal": (0.030, 0.043, 0.037), "column": (0.040, 0.060, 0.050), "seat": (0.030, 0.034, 0.040),
    "circuit": (0.018, 0.085, 0.055), "red": (0.30, 0.02, 0.015), "rim": (0.42, 0.50, 0.08), "trace": (0.22, 0.50, 0.05), "cell": (0.010, 0.055, 0.045),
    "yellow": (0.72, 0.40, 0.03), "amber": (0.70, 0.25, 0.02), "scarlet": (0.60, 0.02, 0.015), "white": (0.70, 0.80, 0.74),
}  # fmt: skip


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


def _sky_serpent() -> Style:
    """The capitals' pack with the fighter's own hull colours."""
    dark = Material("ss_hull_dark", capture_albedo(LILAC_DARK), paneled=True, metallic=SKIN_METAL, roughness=SKIN_ROUGHNESS + 0.03)
    materials = {
        **DRAZI.materials,
        "hull": Material("ss_hull", capture_albedo(LILAC), paneled=True, metallic=SKIN_METAL, roughness=SKIN_ROUGHNESS),
        "hull_panel": Material("ss_hull_panel", capture_albedo(LILAC_PANEL), paneled=True, metallic=SKIN_METAL, roughness=SKIN_ROUGHNESS),
        "hull_dark": dark,
        "stripe": Material("ss_stripe", capture_albedo(RUST), paneled=True, metallic=0.3, roughness=0.5),
        "canopy_frame": dark,
        "canopy_bar": dataclasses.replace(dark, name="ss_canopy_bar"),
        # Its throats burn with the thrust and are dark without.
        "nozzle_throat": dataclasses.replace(DRAZI.materials["nozzle_throat"], drive=True, drive_rest=0.0),
        "gun_glow": Material("ss_gun_glow", capture_albedo(0x141413), emissive=lin(TIP_GLOW_SRGB), emissive_strength=TIP_GLOW_STRENGTH),
        **{f"cockpit_{part}": Material(f"ss_cockpit_{part}", color) for part, color in COCKPIT.items()},
        **{role: m for role, m in EARTHFORCE.materials.items() if role.startswith("cockpit_ind_")},  # the state lamps the game lights by name
    }
    return dataclasses.replace(DRAZI, name="drazi_sky_serpent", materials=materials)


DRAZI = _drazi()
SKY_SERPENT = _sky_serpent()

__all__ = ["DRAZI", "GLOW_SRGB", "GUNMETAL", "LILAC", "PORT_GLOW_SRGB", "RED_FINISH", "RING", "RING_DARK", "RUST", "SERPENT_COAT", "SKY_SERPENT", "TIP_GLOW_SRGB", "TIP_GLOW_STRENGTH"]

"""The Nial's look (M10-T39, Q106, Q108; docs/design-references.md, "Minbari Nial heavy fighter"): the Minbari Flyer's family
(``styles/minbari_flyer.py``, T58): a pale grey-blue body under the hexagonal grid (Q45), purple shading over it in soft waves (the
show's iridescence), the tail and the fins a clear blue, the small fittings a mid blue; dark tones only in the hexagons' thin seams.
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

INDICATORS = ("assist", "guns", "lights", "track")  # the state lamps, port to starboard

PALE = 0xB6C6E6  # the body's pale grey-blue (the Flyer's 0xA4C4F2, a little greyer)
VIOLET = 0x9A7EDC  # the purple of the iridescence, in waves over the pale
BLUE = 0x5080E6  # the tail prongs' and the fins' clear blue (the Flyer's fins' 0x3E6EE0, a little lighter)
DEEP = 0x4C66C0  # the mid blue of the spindles, the petals and the spikes
METALLIC, ROUGHNESS = 0.12, 0.68  # the Flyer's low-gloss paint
GLOW_SRGB = 0xA89CFF  # the edges' light, a soft violet-blue
EDGE = 0xC2B6F2  # the rims' pale lavender under their light
RIM_GLOW_STRENGTH = 2.0
DRIVE_SRGB = 0xB8C8FF  # the tail's gravitic glow
DRIVE_STRENGTH = 5.0  # as at full thrust; coasting, the game shows `engine_idle_glow` of it
NOZZLE_STRENGTH = 2.0  # the six small nozzles: the drive's light, softer
GUN_GLOW_STRENGTH = 0.3  # the faint light on each gun bore's floor
MOUTH = 0x232A4E  # the insides of the open tubes: a shaded blue, not black

# The cockpit, in the show's reddish brown with amber glyphs, an inlay that hardly glows; the light on it is baked per vertex.
COCKPIT_WALL, COCKPIT_DARK = 0x5C392C, 0x1A100C
COCKPIT_RING, COCKPIT_LIP, COCKPIT_TILE, COCKPIT_STRUT = 0x56322A, 0x8C7670, 0x84695C, 0x42706A
COCKPIT_AMBER, COCKPIT_ORANGE, COCKPIT_LIGHT = 0xC4853A, 0xA05020, 0xC9C1BA
SCREEN_TINT = 0xFFB347  # the screens' amber
CABIN_LAMP = (0.34, 0.24, 0.19)  # the cabin lamp's warm light, as the game's lights take it
HEX_M = 0.5  # the hexagons across their flats: a 16 m hull's share of the Flyer's 1.2 m on 40 m
HEX_TONE = 0.05


def _nial() -> Style:
    """The Nial's paint on the Minbari pack: role names as the parts ask for them."""
    metal, rough = METALLIC, ROUGHNESS
    hull = Material("nl_hull", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough)
    deep = Material("nl_deep", capture_albedo(DEEP), paneled=True, metallic=metal, roughness=rough)
    edge = Material("nl_edge", capture_albedo(EDGE), paneled=True, metallic=metal, roughness=0.3)
    dark = Material("nl_dark", capture_albedo(0x10101A))
    gun_glow = Material("nl_gun_glow", capture_albedo(0x10101A), emissive=lin(GLOW_SRGB), emissive_strength=GUN_GLOW_STRENGTH)
    # "canopy" in a name: the pilot's own view leaves these faces out, since the cabin stands inside them.
    bow = Material("nl_canopy_body", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough)
    petal = Material("nl_canopy_petal", capture_albedo(DEEP), paneled=True, metallic=metal, roughness=rough)
    # The drive's light has materials of its own, "nl_drive" the tail's and "nl_drive_nozzle" the small nozzles', so it can follow the thrust.
    nozzle = Material("nl_drive_nozzle", capture_albedo(0x6C7CB0), metallic=0.3, emissive=lin(DRIVE_SRGB), emissive_strength=NOZZLE_STRENGTH, drive=True)
    tail = Material("nl_drive", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough, drive=True)
    mouth = Material("nl_mouth", capture_albedo(MOUTH), metallic=metal, roughness=rough)
    cockpit = {f"cockpit_{name}": Material(f"nl_cockpit_{name}", lin(colour)) for name, colour in (
        ("wall", COCKPIT_WALL), ("dark", COCKPIT_DARK), ("ring", COCKPIT_RING), ("lip", COCKPIT_LIP), ("tile", COCKPIT_TILE), ("strut", COCKPIT_STRUT),
        ("amber", COCKPIT_AMBER), ("orange", COCKPIT_ORANGE), ("light", COCKPIT_LIGHT))}  # fmt: skip
    # The state lamps keep the names the game finds them by on every cockpit.
    cockpit |= {f"cockpit_ind_{name}": Material(f"ef_cockpit_ind_{name}", (0.05, 0.05, 0.05)) for name in INDICATORS}
    materials = {
        **cockpit, "body": bow, "petal": petal, "nozzle_glow": nozzle, "drive_skin": tail, "mouth": mouth,
        "hull": hull, "hull_panel": Material("nl_hull_panel", capture_albedo(PALE), paneled=True, metallic=metal, roughness=rough),
        "hull_dark": deep, "stripe": hull, "hazard": hull, "hazard_dark": deep,
        "canopy_glass": Material("nl_canopy", capture_albedo(0x2A3060), metallic=0.3, roughness=0.12), "canopy_frame": deep,
        "nozzle": deep, "nozzle_throat": nozzle, "barrel": deep, "bore": dark, "interior": dark, "rcs": deep, "edge": edge, "gun_glow": gun_glow,
    }  # fmt: skip
    return Style(name="minbari_nial", materials=materials, panel_size_m=HEX_M, panel_line_width_m=0.03, panel_line_darkness=SEAM_LINE_DARKNESS,
                 panel_tint_jitter=0.0, hatch_fraction=0.0, edge_wear=0.0, edge_wear_width_m=1e-9, streaks=0.0, grime=0.02, soot=0.0,
                 seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE,
                 extra={"bare_metal": 0.0, "smudge": 0.0, "speckle": 0.0, "paint_roughness": rough, "rivets": 0.0})


NIAL = _nial()

__all__ = ["BLUE", "CABIN_LAMP", "DEEP", "DRIVE_SRGB", "DRIVE_STRENGTH", "EDGE", "GLOW_SRGB", "HEX_M", "HEX_TONE", "METALLIC", "NIAL", "PALE", "RIM_GLOW_STRENGTH", "ROUGHNESS",
           "SCREEN_TINT", "VIOLET"]

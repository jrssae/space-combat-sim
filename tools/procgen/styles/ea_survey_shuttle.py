"""The survey shuttle's look, its colors read off the show's Skydancer: a worn gray hull, orange drums with gray middles and pale caps,
tan mounts and mauve-gray rails, in the ``ea_civilian`` language at a small craft's scale."""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .ea_civilian import lin
from .ea_shuttle import Look, _style

ENGINE_GLOW_SURVEY = 0xF4EFB8  # a warm white
YELLOW, BLACK, LIME = 0xB3A63C, 0x101210, 0xBFC548  # the hull's edges, and the two colors of the drums' end stripes
RED_BAR = 0xFF2A24  # the light over the front window
# The paints the civilian language has no role for: sRGB, and whether plates show on them.
PAINTS: dict[str, tuple[int, bool]] = {
    "cap": (0xB4BBA9, True), "mount": (0xB2A397, False), "mount_plate": (0xCBC8C2, False), "rail": (0x716A72, False), "strut": (0x6C6F78, False),
    "paddle": (0x8A8DA6, False), "box": (0x4A4D55, True), "dish": (0xA2A7B1, True), "canister": (0x24502C, False), "ring": (0x8C8E96, False),
    "pale": (0xD7D3CC, False), "deep": (0x1B1C1F, False),
}  # fmt: skip
# Lamps: the glow's color, its strength, and whether the running-lights switch puts it out. The strengths are far above the
# bloom's threshold, so each lamp stands in a wide soft glow as in the show.
LAMPS: dict[str, tuple[int, float, bool]] = {"lamp_amber": (0xFF7828, 48.0, True), "lamp_red": (0xFF3458, 40.0, True), "light_strip": (0xFFDC98, 7.0, False)}


def _survey() -> Style:
    base = _style("ea_survey_shuttle", {"hull": 0xC8CBD6, "hull_panel": 0x9CA2AD, "hull_patch": 0x999B9F, "hull_dark": 0x2E3034, "stripe": 0xDC6818,
                                        "band_light": 0xB9BCC6}, ENGINE_GLOW_SURVEY, edge_wear=0.4, grime=0.10, streaks=0.18)
    paints = {role: Material(f"survey_{role}", capture_albedo(color), paneled=paneled) for role, (color, paneled) in PAINTS.items()}
    lamps = {role: Material(f"survey_{role}", capture_albedo(color), emissive=lin(color), emissive_strength=strength, lamp=lamp)
             for role, (color, strength, lamp) in LAMPS.items()}
    # The plates' lines lie lighter and shallower than the other shuttles': the show's hull is close to smooth paint.
    return replace(base, materials={**base.materials, **paints, **lamps}, panel_line_darkness=0.86,
                   groove_depth_m=0.5 * base.groove_depth_m)


SURVEY_LOOK = Look(_survey(), plate_tone=0.045, plate_grime=0.06)

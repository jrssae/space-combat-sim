"""The Thunderbolt's look: the Starfury's Earthforce fighter finish, repainted from the show's stills.

A clean, cool white hull with dark seams, fine streaks and a few grayer plates; the red is the generator's
(``assets/ea_thunderbolt.py``): long stripes on the wings and fins, the pods' and the ship's noses, the engines' collars. A wing's
livery changes the color of those same parts and paints nothing over them. ``PAINT`` and ``BAND`` are sRGB as the stills show them lit;
``capture_albedo`` turns them into the paint that shows them in the game. The whites are linear: bluer than they look, for the game's
sun is warm.

The cockpit is brown and amber, from the show's one view of it: its materials have their own names, so the Starfury's red cabin
glow (``MeshMaterials.COCKPIT_GLOW``) is not theirs.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .earthforce import EARTHFORCE_FIGHTER

BAND = 0xBE1A1A  # the red
WHITE, GRAY = (0.190, 0.216, 0.256), (0.100, 0.115, 0.138)  # the hull, and its darker plates and streaks
PAINT = {"hull_dark": 0x50545A,
         "bare": 0x939394, "bare_trim": 0x6C6E72, "barrel": 0x7C7D80, "nozzle": 0x7D7B79}
PAINT_METAL = 0.3  # less than the Starfury's paint: a pale hull, not a steel one
PLATE_TONE = 0.03  # how far plate to plate the paint's value wanders
STENCIL = (0.02, 0.021, 0.024)  # the lettering and the numbers
CABIN_GLOW = 0.006  # the long canopy shows far more glass than the Starfury's window, so its red cabin light is dimmer
CABIN = (0.003, 0.0026, 0.0024)  # behind the panes: nearly black, as the stills show the glass from outside


# The cockpit's surfaces, linear RGB as the view shows them under its own dim light: (material, color).
COCKPIT = {
    "cockpit_red": ("ef_bolt_cockpit_strut", (0.105, 0.040, 0.020)),
    "cockpit_red_dim": ("ef_bolt_cockpit_strut_dim", (0.050, 0.019, 0.010)),
    "cockpit_dark": ("ef_bolt_cockpit_dark", (0.022, 0.010, 0.007)),
    "cockpit_sill": ("ef_bolt_cockpit_sill", (0.060, 0.025, 0.014)),
    "cockpit_metal": ("ef_bolt_cockpit_metal", (0.080, 0.036, 0.022)),
    "cockpit_lamp": ("ef_bolt_cockpit_amber", (0.342, 0.089, 0.027)),
    "cockpit_rim": ("ef_bolt_cockpit_rim", (0.160, 0.050, 0.020)),
}


def _repainted() -> Style:
    """The Earthforce fighter finish in the Thunderbolt's paint: names stay, so the maps and the bare metal work as on the Starfury."""
    materials = dict(EARTHFORCE_FIGHTER.materials)
    for role in ("canopy_glass", "interior"):
        materials[role] = replace(materials[role], emissive_strength=CABIN_GLOW)
    for role, color in PAINT.items():
        materials[role] = replace(materials[role], albedo=capture_albedo(color))
    for role, color in (("hull", WHITE), ("hull_panel", GRAY)):
        materials[role] = replace(materials[role], albedo=color, metallic=PAINT_METAL)
    materials["stripe"] = replace(materials["stripe"], albedo=capture_albedo(BAND, 1.0))
    materials["stencil"] = Material("ef_bolt_stencil", STENCIL)
    materials["canopy_cabin"] = replace(materials["interior"], name="ef_canopy_cabin", albedo=CABIN)  # goes with the glass when the view clears it
    for role, (name, color) in COCKPIT.items():
        materials[role] = Material(name, color)
    return replace(EARTHFORCE_FIGHTER, name="ea_thunderbolt", materials=materials, panel_line_darkness=0.45, streaks=0.0, grime=0.05,
                   edge_wear=0.4, extra={**EARTHFORCE_FIGHTER.extra, "smudge": 0.12, "speckle": 0.03, "clean_edges": True})  # the model has faces thinner than a texel


THUNDERBOLT = _repainted()

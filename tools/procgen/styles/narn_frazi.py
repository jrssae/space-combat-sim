"""The Frazi's look (M10-T38, Q102; repainted from its stills in M10-T95, Q114): the Narn texture pack (``styles/narn.py``: big
plates with a strong plate-to-plate tint, finely chipped edges, grime and streaks aft) in the fighter's own paint, as its two stills
(``references/ship references/narn_frazi/``) show it: a mid green frame round a pale grey panel on the top and the belly, a thin
dark grey line between them, one bold orange chevron a side on the panel, dark gunmetal machinery, and a red light on the fins'
inner faces. The panel, the line, the chevrons and the light are the generator's (``PALE``, ``LINE``, ``CHEVRON``, ``FIN_LIGHT``);
the green, the machinery, the glass and the metal are the style's.

A hull built after Q69, so it wears the subtle seams of every new style; the plates are sized for a 22 m fighter, not the
transport's 70 m. The nozzles are dark: the game draws their light with the thrust, and a coasting plume ship shows none (Q252).
Colors are sRGB as the show's stills read lit; ``capture_albedo`` turns them into the paint that shows them in the game.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import SEAM_DEPTH_SHARE, SEAM_LINE_DARKNESS, SEAM_WIDTH_SHARE, Style
from .earthforce import EARTHFORCE
from .narn import NARN, _lin

GREEN = 0x44904F  # the frame: the outline, the prongs, the cockpit, the spine and the fins' borders
PALE = 0xBEBEB8  # the pale panel inside the frame
STREAK = 0x5E5B57  # the dark streaks along the pale plates, fore and aft
STREAK_COVER = 0.65  # how much of the plate a streak hides at its darkest
LINE = 0x3A3C3E  # the thin line between the panel and the frame
CHEVRON = 0xE8723A  # one bold orange chevron a side
GUNMETAL = 0x62655F  # the gun housings, the engine boxes and the tanks
GUN_GRAY = 0x6E716C  # the barrels, a shade lighter than the housings
FIN_LIGHT = 0xFF3020  # the red light falling on the fins' inner faces (Q114)
FIN_LIGHT_STRENGTH = 3.0
PAINT = {"hull": GREEN, "hull_panel": GUNMETAL, "hull_dark": 0x4C4F4D, "stripe": CHEVRON}
PLATE_TONE = 0.07  # how far plate to plate the paint's value wanders
FIN_LAMP_STRENGTH = 2.0  # the lamp blocks on the fins themselves
GUN_GLOW_STRENGTH = 0.35  # the faint light on each gun bore's floor, the throats' orange


# The cockpit's surfaces (linear), after the stills of the show's Narn cabin: black frame, brown-red walls lit red, light strips and lamps.
# ``MeshMaterials.cockpit`` in the game gives them their glow by name.
COCKPIT = {
    "dark": (0.022, 0.017, 0.016), "metal": (0.05, 0.032, 0.03), "wall": (0.16, 0.035, 0.022), "red": (0.20, 0.05, 0.04), "rim": (1.0, 0.45, 0.42),
    "edge": (0.30, 0.055, 0.04), "lattice": (0.022, 0.055, 0.032), "strip": (0.75, 0.055, 0.035), "rib": (1.0, 0.24, 0.13), "plate": (0.36, 0.022, 0.014),
    "sign": (0.62, 0.05, 0.025), "green": (0.10, 0.46, 0.16), "white": (0.78, 0.70, 0.48), "cyan": (0.10, 0.42, 0.40), "alcove": (0.12, 0.20, 0.11),
}  # fmt: skip


def _frazi() -> Style:
    """The Narn style repainted: role names stay (the parts ask for them), the paint and the plate sizes are the fighter's."""
    materials = dict(NARN.materials)
    for role, colour in PAINT.items():
        materials[role] = replace(materials[role], name=materials[role].name.replace("nr_", "fz_"), albedo=capture_albedo(colour))
    materials["canopy_glass"] = Material("fz_canopy", capture_albedo(0x161411), roughness=0.15, smooth=True)
    materials["canopy_frame"] = replace(materials["hull"], name="fz_canopy_frame")  # the hull's green, left out of the cockpit view
    materials["nozzle_throat"] = replace(materials["nozzle_throat"], name="fz_nozzle_throat", albedo=capture_albedo(0x24211F), emissive=(0.0, 0.0, 0.0),
                                         emissive_strength=0.0, drive=False)
    materials["fin_lamp"] = Material("fz_fin_lamp", capture_albedo(0x401210), emissive=_lin(FIN_LIGHT), emissive_strength=FIN_LAMP_STRENGTH)
    materials.update({f"cockpit_{part}": Material(f"fz_cockpit_{part}", colour) for part, colour in COCKPIT.items()})
    materials.update({role: m for role, m in EARTHFORCE.materials.items() if role.startswith("cockpit_ind_")})  # the state lamps the game lights by name
    materials["barrel"] = Material("fz_barrel", capture_albedo(GUN_GRAY), metallic=0.35, roughness=0.5, smooth=True)  # gray in the stills, not black
    materials["gun_glow"] = Material("fz_gun_glow", capture_albedo(0x141413), emissive=_lin(0xFFB070), emissive_strength=GUN_GLOW_STRENGTH)
    return replace(NARN, name="narn_frazi", materials=materials, panel_size_m=0.7, panel_line_width_m=0.03, panel_tint_jitter=0.07, edge_wear=0.4,
                   seam_depth=SEAM_DEPTH_SHARE, seam_width=SEAM_WIDTH_SHARE, panel_line_darkness=SEAM_LINE_DARKNESS,
                   extra={**NARN.extra, "streak_length_m": 0.2, "clean_edges": True})


FRAZI = _frazi()

__all__ = ["CHEVRON", "COCKPIT", "FIN_LAMP_STRENGTH", "FIN_LIGHT", "FIN_LIGHT_STRENGTH", "FRAZI", "GREEN", "GUNMETAL", "GUN_GRAY", "GUN_GLOW_STRENGTH", "LINE", "PAINT", "PALE", "PLATE_TONE", "STREAK", "STREAK_COVER"]

"""Raider design language (docs/design-references.md, "Raider fighter Delta-V"): worn grey-brown plating
with darker recessed panels, vent grilles and nozzle metal, faded ochre accent bands, a near-black opaque
canopy. No insignia, no logos. Since M7-T16 the plating reads as painted metal, not plastic: metallic and roughness per material
and a ``metal_finish`` that varies roughness per panel and dulls the dirt. On the textured mesh (M4-T30d) the plating is worn hard: chipped edges down to bare metal, dark streaks
aft of the seams, grime and smudges, and the main nozzles' throats glow yellow-white (the reference's two engine glows).

Albedos are linear RGB; the sRGB look is hull #A89F96, panels #544E48, ochre #B88A3A. The milestone's "about #77706A"
rendered nearly black on the real GPU in the first capture, far darker than the Starfury's light grey hull: a raider is
mostly seen from behind or below, on its dark side. The brighter hull keeps the worn grey-brown hue and reads against the
dark sky at fighting range. The panel
grid is a little finer and the per-panel tint jitter much stronger than on the Earthforce ships, so the plating reads
as patched and weathered rather than freshly painted.
"""

from __future__ import annotations

from dataclasses import replace

import numpy as np

from ..core.color import srgb_to_linear
from ..core.geometry import Material
from . import LEGACY_SEAMS, Style


def _lin(hex_rgb: int) -> tuple[float, float, float]:
    """Linear RGB of an sRGB ``0xRRGGBB`` value."""
    srgb = np.array([(hex_rgb >> 16) & 255, (hex_rgb >> 8) & 255, hex_rgb & 255], dtype=float) / 255.0
    r, g, b = (float(v) for v in srgb_to_linear(srgb))
    return (r, g, b)


# The textured mesh's paint (M4-T30d): lit by the renderer's PBR and ambient, the M3 hull's brighter paint reads near white, so the maps
# take a darker worn grey-brown (sRGB about #6B635A, panels #4A443E, dark #2C2724, ochre #8C6A32), in the Starfury's range.
TEXTURED_ALBEDO: dict[str, tuple[float, float, float]] = {
    "rd_hull": _lin(0x6B635A),
    "rd_hull_metal": _lin(0x6B635A),  # the engine housings: the hull's paint worn to metal (M7-T16), the same colour
    "rd_hull_panel": _lin(0x4A443E),
    "rd_hull_dark": _lin(0x2C2724),
    "rd_stripe": _lin(0x8C6A32),
    "rd_hazard": _lin(0x8C6A32),
    "rd_canopy_frame": _lin(0x3A3633),
    "rd_nozzle": _lin(0x46413D),
    "rd_barrel": _lin(0x524D48),
    "rd_rcs": _lin(0x3E3A37),
}

COAT = {"share": 0.2, "roughness": 0.8}  # its part of the hulls' clear coat: the whole of it puts a hard white spot on the engine housings

# Painted metal, not plastic (M7-T16): the plating is moderately metallic with a dull roughness that steps from panel to panel; the
# grilles and the engine housings are more metallic and a little smoother, nozzles and barrels bare metal; dirt is rougher and duller (the
# ``metal_finish`` extra). Colours are the M4-T30d paint's, unchanged. The values are listed in docs/assets-raider.md.
RAIDER = Style(
    name="raider",
    materials={
        "hull": Material("rd_hull", _lin(0xA89F96), metallic=0.45, roughness=0.67, paneled=True),
        "hull_dark": Material("rd_hull_dark", _lin(0x37312D), metallic=0.75, roughness=0.62, paneled=True),
        "hull_panel": Material("rd_hull_panel", _lin(0x544E48), metallic=0.50, roughness=0.65, paneled=True),
        "hull_metal": Material("rd_hull_metal", _lin(0xA89F96), metallic=0.72, roughness=0.65, paneled=True),
        "stripe": Material("rd_stripe", _lin(0xB88A3A), metallic=0.35, roughness=0.68, paneled=True),
        "hazard": Material("rd_hazard", _lin(0xB88A3A), metallic=0.35, roughness=0.68, paneled=True),
        "hazard_dark": Material("rd_hazard_dark", _lin(0x1C1A18), metallic=0.3, roughness=0.6),
        "canopy_glass": Material("rd_canopy", (0.006, 0.007, 0.009), roughness=0.12),
        "canopy_frame": Material("rd_canopy_frame", _lin(0x4A4541), metallic=0.6, roughness=0.4),
        "nozzle": Material("rd_nozzle", _lin(0x5A5450), metallic=0.9, roughness=0.28),
        "nozzle_throat": Material(
            "rd_nozzle_throat", _lin(0x0E0D0C), metallic=0.8, roughness=0.45, emissive=(1.0, 0.86, 0.58), emissive_strength=4.0
        ),
        "barrel": Material("rd_barrel", _lin(0x6A645E), metallic=0.9, roughness=0.26),
        "bore": Material("rd_bore", (0.01, 0.01, 0.01), metallic=0.5, roughness=0.6),
        "interior": Material("rd_interior", (0.02, 0.02, 0.022)),
        "rcs": Material("rd_rcs", _lin(0x504B47), metallic=0.8, roughness=0.35),
    },
    panel_size_m=0.5,
    panel_line_width_m=0.035,
    panel_line_darkness=0.5,
    panel_tint_jitter=0.12,
    stripe_fraction=0.68,
    stripe_width_m=0.3,
    # Worn hard (M4-T30d): bare metal at the chipped edges, streaks, grime and smudges.
    edge_wear=0.6,
    streaks=0.3,
    grime=0.14,
    extra={"bare_metal": 0.8, "smudge": 0.3, "smudge_scale_m": 0.6, "speckle": 0.08, "streak_length_m": 0.4,
           "metal_finish": {"panel_m": 0.9, "panel_rough": 0.08, "noise_m": 0.35, "noise_rough": 0.06, "dirt_rough": 0.3,
                            "dirt_metal": 0.5, "grime_dirt": 0.5}},
    **LEGACY_SEAMS,  # the seams before Q69, pinned until T74
)


# The Delta-V's own paint, as the show has it: a warm dusty cream with quiet brown patches that have a little mauve in them, light gray slats
# and pods. The maps are lit by the renderer, which takes them brighter, so they are darker here than they look.
FIGHTER_ALBEDO = {
    "rd_hull": _lin(0x8A8271),
    "rd_hull_panel": _lin(0x6A5F50),
    "rd_hull_metal": _lin(0x7A7A84),
    "rd_hull_dark": _lin(0x1E1C1B),
    "rd_barrel": _lin(0x85858F),
}
PATCH = _lin(0x5F5357)


def _fighter() -> Style:
    """The raiders' style as the fighter's textured mesh wears it: cream paint, its lines and wear fainter than the patches on it."""
    materials = {role: replace(m, albedo=FIGHTER_ALBEDO.get(m.name, TEXTURED_ALBEDO.get(m.name, m.albedo))) for role, m in RAIDER.materials.items()}
    materials["canopy_frame"] = replace(materials["hull"], name="rd_canopy_frame")  # the cockpit view leaves it out for its own bars
    materials["nose_glass"] = replace(materials["canopy_glass"], name="rd_nose_glass")  # dark glass ahead of the windscreen, which stays
    materials["barrel"] = replace(materials["barrel"], metallic=0.5, roughness=0.5)  # painted: bare metal mirrors the black sky
    # Clean, with no plating or worn edges: the vanes' edges are a texel or two wide, and bright chips would outline the dark stern.
    materials["hull_dark"] = replace(materials["hull_dark"], paneled=False, smooth=True)
    materials["vane"] = replace(materials["hull_dark"], name="rd_vane")
    extra = {**RAIDER.extra, "clean_edges": True, "bare_metal": 0.5, "smudge": 0.12, "speckle": 0.05}
    return replace(RAIDER, name="raider_fighter", materials=materials, panel_line_darkness=0.78, panel_tint_jitter=0.05, edge_wear=0.4,
                   streaks=0.12, grime=0.08, extra=extra)


FIGHTER = _fighter()

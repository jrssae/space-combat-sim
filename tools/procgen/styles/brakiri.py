"""Brakiri design language (docs/design-references.md, "Brakiri Bokmai transport"; docs/assets-civilian.md, "brakiri").

The Bokmai never appeared on screen, so it wears the Avioki's look (Q128, Q130 item 4; the Brakiri cruiser's stills,
``references/show/m10/brakiri_avioki/``), replacing Q19's: a warm olive over fine mottled matte plating, Brakiri yellow in
bands short of the fin tips, on the neck bands and the turret trim, cream engine domes in dark metal cups. Clusters of tiny lit
windows over the hull are markings (the asset's ``markings``). The cargo pods keep their pale putty green (Q22), plain, with
the frame's darker olive on their straps and raised parts and no windows: cargo containers (the maintainer, 2026-12-04).

Albedos are linear RGB from the written sRGB values. Roles the design leaves open (canopy, barrels, interior) are our choice.
The turret bolts' green is a gameplay colour for T21 and T16, not paint.
"""

from __future__ import annotations

import numpy as np

from ..core.color import capture_albedo, srgb_to_linear
from ..core.geometry import Material
from . import LEGACY_SEAMS, Style

GLOW_SRGB = 0xFFF0B0  # engine glow, yellow-white: the domes' glow and a ShipSpec tint for T16
BOLT_SRGB = 0x7CFF4F  # the turrets' bright green pulse (Q22, the maintainer chose the value): T21 and T16


def _lin(hex_rgb: int) -> tuple[float, float, float]:
    """Linear RGB of an sRGB ``0xRRGGBB`` value."""
    srgb = np.array([(hex_rgb >> 16) & 255, (hex_rgb >> 8) & 255, hex_rgb & 255], dtype=float) / 255.0
    rr, g, b = (float(v) for v in srgb_to_linear(srgb))
    return (rr, g, b)


HULL_SRGB, HULL_DARK_SRGB = 0x5F6B46, 0x3D4530  # the Avioki's warm olive, read off its lit faces
# The texture pack at a fighter's scale (``core/civilian.py``'s ``at_texel`` scales it to the hull's texel).
# The Avioki's skin: fine plates, faint seams, a matte paint mottled plate to plate and in plain blotches over them.
TEXTURE_PACK = {
    "panel_line_darkness": 0.45,
    "panel_tint_jitter": 0.12,
    "hatch_fraction": 0.06,
    "edge_wear": 0.2,
    "streaks": 0.08,
    "grime": 0.06,
    "extra": {"bare_metal": 0.0, "smudge": 0.14, "smudge_scale_m": 0.3, "speckle": 0.05, "paint_roughness": 0.7, "rivets": 0.2,
              "mottle": 0.25, "mottle_m": 3.0},
}
POD_PAINT_SRGB = 0xABAE9A  # the pods' pale putty green as written (Q22), what a lit face shows like the hull's olive
POD_TRIM_SRGB = HULL_SRGB  # the pods' straps and raised parts: the frame's darker olive
# The pods' plain paint: the hull's plates and seams without its mottle and blotches.
POD_TEXTURE_PACK = {**TEXTURE_PACK, "panel_tint_jitter": 0.05,
                    "extra": {**TEXTURE_PACK["extra"], "mottle": 0.0, "smudge": 0.0, "speckle": 0.03}}
YELLOW_SRGB = 0xD8B840
WINDOW_SRGB = 0xF2F0D2  # the tiny windows' pale glow


BRAKIRI = Style(
    name="brakiri",
    materials={
        "hull": Material("bk_hull", capture_albedo(HULL_SRGB), paneled=True),  # the frame
        "hull_dark": Material("bk_hull_dark", capture_albedo(HULL_DARK_SRGB)),  # the spindle, sleeves and rails
        "hull_panel": Material("bk_hull_panel", capture_albedo(HULL_SRGB), paneled=True),
        "pod": Material("bk_pod", capture_albedo(POD_PAINT_SRGB), paneled=True),  # the pods' body
        "stripe": Material("bk_stripe", capture_albedo(YELLOW_SRGB)),  # the yellow
        "window": Material("bk_window", capture_albedo(WINDOW_SRGB), emissive=_lin(WINDOW_SRGB), emissive_strength=2.0),
        "window_strip": Material("bk_window_strip", capture_albedo(0x1E2620)),
        "engine_dome": Material("bk_engine_dome", capture_albedo(0xF2EDC4), emissive=_lin(GLOW_SRGB), emissive_strength=2.5,
                                drive=True, drive_rest=0.0),
        "pod_plate": Material("bk_pod_plate", capture_albedo(POD_TRIM_SRGB)),  # the pods' straps, plates, saddles, rails, sleeve
        "hazard": Material("bk_hazard", capture_albedo(YELLOW_SRGB)),  # a required role; the Bokmai paints nothing with it
        "hazard_dark": Material("bk_hazard_dark", capture_albedo(HULL_DARK_SRGB)),
        "canopy_glass": Material("bk_canopy", capture_albedo(0x1E2620)),
        "canopy_frame": Material("bk_canopy_frame", capture_albedo(HULL_DARK_SRGB), metallic=0.5),
        "nozzle": Material("bk_nozzle", capture_albedo(0x2E3530), metallic=0.8),  # the nacelle cups
        "nozzle_throat": Material("bk_nozzle_throat", capture_albedo(0x121512), metallic=0.8),
        "barrel": Material("bk_barrel", capture_albedo(0x2E3530), metallic=0.7),
        "bore": Material("bk_bore", capture_albedo(0x101210)),
        "interior": Material("bk_interior", capture_albedo(0x101210)),
        "rcs": Material("bk_rcs", capture_albedo(HULL_DARK_SRGB), metallic=0.6),
    },
    panel_size_m=1.2,
    panel_line_width_m=0.12,
    **TEXTURE_PACK,
    **LEGACY_SEAMS,  # the seams before Q69, pinned until T74
)

# The pods' own style over the same roles, a little finer plating, plain paint.
BRAKIRI_POD = Style(
    name="brakiri_pod",
    materials=BRAKIRI.materials,
    panel_size_m=1.0,
    panel_line_width_m=0.12,
    **POD_TEXTURE_PACK,
    **LEGACY_SEAMS,  # the seams before Q69, pinned until T74
)

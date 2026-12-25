"""The Brakiri Falkosi's look: the Avioki's paint (``styles/brakiri_avioki.py``) at a fighter's size, and its cabin.

No show frame of the Falkosi exists, so it wears its faction's cruiser: gray-green plates in two olives, warm yellow bands, dark brown
guns. The cabin is light green with darker green accents, sleek and plain, like a corporate boardroom.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from . import Style
from .brakiri import _lin
from .brakiri_avioki import _painted, avioki_style

DRIVE_SRGB, DRIVE_STRENGTH = 0xFFD070, 3.0  # the soft yellow round the dome at full thrust; at rest the game shows half (`engine_idle_glow`)
COAT = {"share": 0.35, "roughness": 0.6}  # nearly matt, as the Avioki: a broad dim light and no hard glint
PAINT = {"yellow": _painted("yellow"), "second": _painted("second"), "emblem": _painted("emblem"), "dark": capture_albedo(0x1E1C17), "steel": _painted("steel")}
# The cabin's surfaces: the names are the game's (``MeshMaterials.COCKPIT_GLOW``), the lamps' the ones ``CockpitScreens`` looks for.
CABIN = {
    "cockpit_red": Material("bf_cockpit_green", (0.27, 0.43, 0.31)), "cockpit_red_dim": Material("bf_cockpit_green_dim", (0.10, 0.17, 0.12)),
    "cockpit_dark": Material("bf_cockpit_dark", (0.022, 0.036, 0.028)), "cockpit_sill": Material("bf_cockpit_sill", (0.21, 0.35, 0.25)),
    "cockpit_metal": Material("bf_cockpit_metal", (0.055, 0.095, 0.068)), "cockpit_rim": Material("bf_cockpit_rim", (0.30, 0.62, 0.40)),
    "cockpit_lamp": Material("bf_cockpit_seat", (0.030, 0.042, 0.034)),
    **{f"cockpit_ind_{name}": Material(f"ef_cockpit_ind_{name}", (0.05, 0.05, 0.05)) for name in ("assist", "guns", "lights", "track")},
}  # fmt: skip

DRIVE_FACES = ("hull", "hull_dark", "steel")  # the coats of the faces the drive's light falls on: a twin of each, which the game dims


def _falkosi() -> Style:
    base = avioki_style().style
    materials = {role: replace(m, name=m.name.replace("ba_", "bf_")) for role, m in base.materials.items()}
    materials["canopy_glass"] = Material("bf_canopy", capture_albedo(0x1A2A24), metallic=0.25, roughness=0.16)
    materials["steel"] = replace(materials["steel"], roughness=0.6, metallic=0.3)
    materials["bore"] = Material("bf_bore", capture_albedo(0x0A0A09), roughness=0.9)
    materials["nozzle"] = Material("bf_nozzle", capture_albedo(0x2A2822), metallic=0.4, roughness=0.6)
    materials["nozzle_throat"] = Material("bf_throat", capture_albedo(0x0C0B0A), metallic=0.2, roughness=0.8)
    materials |= {f"drive_{role}": replace(materials[role], name=f"bf_drive_{role}", drive=True) for role in DRIVE_FACES}
    return replace(base, name="brakiri_falkosi", materials={**materials, **CABIN}, panel_size_m=0.5, panel_line_width_m=0.012, panel_tint_jitter=0.015, edge_wear=0.08, streaks=0.03,
                   grime=0.05, extra={**base.extra, "mottle_m": 3.0, "mottle": 0.04, "smudge_scale_m": 0.35, "streak_length_m": 0.2})  # fmt: skip


FALKOSI = _falkosi()
DRIVE = (_lin(DRIVE_SRGB), DRIVE_STRENGTH)

__all__ = ["CABIN", "COAT", "DRIVE", "FALKOSI", "PAINT"]

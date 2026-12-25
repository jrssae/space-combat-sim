"""The Drazi cruisers' placeholder finish: one plain gray with no plating or marks, and a plain white light on the faces of its gravity
drive. It says nothing of how a ship is to look: the paint is a job of its own, and replaces these materials."""

from __future__ import annotations

from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle, Seamless

PREFIX = "drazi_sunhawk"
GRAY, DARK = (0.30, 0.30, 0.30), (0.05, 0.05, 0.05)
LIGHT, STRENGTH = (1.0, 1.0, 1.0), 1.0  # the drive's, as at full thrust: the game dims it


def placeholder(prefix: str) -> CapitalStyle:
    """The placeholder, its materials named after the ship."""
    gray = Material(f"{prefix}_hull", GRAY, metallic=0.0, roughness=0.7)
    dark = Material(f"{prefix}_dark", DARK, metallic=0.0, roughness=0.8)
    drive = Material(f"{prefix}_drive", GRAY, metallic=0.0, roughness=0.7, emissive=LIGHT, emissive_strength=STRENGTH, drive=True)
    roles = ("hull", "hull_panel", "hull_dark", "stripe", "hazard", "hazard_dark", "barrel", "canopy_glass", "canopy_frame", "nozzle", "rcs")
    materials = {**dict.fromkeys(roles, gray), **dict.fromkeys(("nozzle_throat", "bore", "interior"), dark), "drive": drive}
    style = Style(name=prefix, materials=materials, panel_size_m=0.5, panel_line_width_m=0.03, panel_tint_jitter=0.0, edge_wear=0.0, streaks=0.0, grime=0.0,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0})  # fmt: skip
    return CapitalStyle(prefix, style, Seamless())


def drazi_sunhawk() -> CapitalStyle:
    """The Sunhawk's."""
    return placeholder(PREFIX)


__all__ = ["drazi_sunhawk", "placeholder"]

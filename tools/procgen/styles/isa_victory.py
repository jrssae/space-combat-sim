"""The Victory's paint: cool gray satin metal, brushed round the hull, its wings duller than its pods, with faint dark joints and a few rust
smudges, warm white windows and dim cool light in the wings' leading edges. The stills show no hexagons on it, so it has none.

The gray is read off the show stills in the untracked ``references/`` (nothing of them is copied). As sRGB, before the light.
"""

from __future__ import annotations

import dataclasses

from ..core.geometry import Material
from ..core.sheen import Sheen, sh_from_lobes
from . import Style
from .capital import CapitalStyle, Seamless, Vec3
from .centauri import _lin

PREFIX = "victory"
HULL = 0x636F82  # bluer than it looks: the sun is warm
PAINTS = {
    "shade": 0x4D5867,  # soft clouds
    "light": 0x79889F,
    "line": 0x3D4552,  # plate joints
    "rust": 0x88574B,  # smudges on the forward pod and the neck
}
BASES = {"hull": HULL, "wing": HULL, "panel": 0x5B6778, "steel": 0x485260, "gun": 0x6E7D91}
METAL = {"wing": (0.62, 0.60), "panel": (0.56, 0.65), "steel": (0.50, 0.70), "gun": (0.50, 0.60)}  # roughness and metal
SATIN = (0.52, 0.72)  # the hull's own
WINDOW, WINDOW_STRENGTH, WINDOW_GLOW = 0xFFE6C4, 3.2, 0.03
WINDOW_SHINES = {"window": 1.0, "window_dim": 0.35, "window_faint": 0.09}  # how bright each kind of window is
EDGE, EDGE_STRENGTH = 0xBFD2EE, 0.35
BAY_LAMP, BAY_LAMP_STRENGTH = 0xD8E6FF, 3.0
SHEEN = Sheen(
    iri_sh=sh_from_lobes((0.16, 0.20, 0.28), (((0.0, 1.0, 0.0), (0.06, 0.08, 0.10), 110.0), ((0.0, -1.0, 0.0), (0.04, -0.02, -0.03), 110.0))),
    iri_strength=0.0, iri_base=0.0, iri_power=4.0, iri_view=0.3, iri_metal=0.4, coat=0.0,
    brush=1.0, brush_width_m=0.4, brush_length_m=40.0, brush_rough=0.08, brush_dark=0.10, brush_stretch=0.5,
)  # fmt: skip
COAT = {"share": 0.05, "roughness": 0.85}  # the turrets' part of the hulls' clear coat


def _paint(role: str, srgb: int, metal: str = "") -> Material:
    rough, metallic = METAL.get(metal or role, SATIN)
    return Material(f"{PREFIX}_{role}", _lin(srgb), paneled=True, metallic=metallic, roughness=rough)


def _hall() -> dict[str, Material]:
    """The hangar's metal, its darker deck and frames, and its lamps."""
    return {"bay_metal": Material(f"{PREFIX}_bay_metal", _lin(0x6A7280), paneled=True, metallic=0.5, roughness=0.5),
            "bay_deck": Material(f"{PREFIX}_bay_deck", _lin(0x3A3F4A), paneled=True, metallic=0.4, roughness=0.6),
            "bay_lamp": Material(f"{PREFIX}_bay_lamp", _lin(0x8890A0), emissive=_lin(BAY_LAMP), emissive_strength=BAY_LAMP_STRENGTH)}  # fmt: skip


def paints() -> dict[str, Vec3]:
    """The coats' colors, linear."""
    return {k: _lin(v) for k, v in PAINTS.items()}


def isa_victory() -> CapitalStyle:
    """The Victory's style."""
    black = {role: Material(f"{PREFIX}_{role}", _lin(0x040406), metallic=1.0, roughness=1.0) for role in ("bore", "interior", "nozzle", "nozzle_throat")}
    materials = {
        **{role: _paint(role, c) for role, c in BASES.items()}, **black,
        "hull_panel": _paint("hull_panel", BASES["panel"], "panel"), "hull_dark": _paint("hull_dark", BASES["steel"], "steel"), "stripe": _paint("stripe", PAINTS["rust"]),
        "hazard": _paint("hazard", PAINTS["light"]), "hazard_dark": _paint("hazard_dark", PAINTS["line"]), "barrel": _paint("barrel", BASES["gun"], "gun"), "rcs": _paint("rcs", BASES["steel"], "steel"),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.012)), "canopy_frame": _paint("canopy_frame", BASES["steel"], "steel"), **_hall(),
        **{role: Material(f"{PREFIX}_{role}", _lin(0x1C1B1A), emissive=_lin(WINDOW), emissive_strength=WINDOW_STRENGTH * share, roughness=0.6) for role, share in WINDOW_SHINES.items()},
    }  # fmt: skip
    style = Style(name="isa_victory", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=0.0, streaks=0.03, grime=0.04,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.05, "smudge_scale_m": 6.0, "speckle": 0.0, "streak_length_m": 8.0})  # fmt: skip
    return CapitalStyle(style.name, style, Seamless(), {"sheen": SHEEN.to_json()})


def turret_style() -> Style:
    """The turrets' paint: the hull's."""
    return dataclasses.replace(isa_victory().style, name="isa_victory_turret")


__all__ = ["BASES", "COAT", "EDGE", "EDGE_STRENGTH", "PAINTS", "SHEEN", "WINDOW", "WINDOW_GLOW", "WINDOW_STRENGTH", "isa_victory", "paints", "turret_style"]

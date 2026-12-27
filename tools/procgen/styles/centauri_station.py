"""The civilian station's paint, a scheme of this project's own: slate-blue plates, the same above and below, dark olive machinery, brown
pipes, pale trim on the edges and amber light in the windows. As sRGB, before the light.
"""

from __future__ import annotations

from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle, PanelMosaic
from .centauri import _lin

PREFIX = "cs"
SLATE, OLIVE, BROWN, TRIM, SHADE, ROD = 0x5F7388, 0x46452F, 0x453A2E, 0xB9B49E, 0x23272D, 0x6E7276
AMBER = (1.0, 0.72, 0.34)
WINDOW_GLOW = 1.6


def _paint(role: str, srgb: int, rough: float, metal: float) -> Material:
    return Material(f"{PREFIX}_{role}", _lin(srgb), paneled=True, metallic=metal, roughness=rough)


def station_style() -> CapitalStyle:
    """The station's style."""
    black = {role: Material(f"{PREFIX}_{role}", _lin(0x050506), roughness=0.95) for role in ("bore", "nozzle", "nozzle_throat", "hazard_dark")}
    materials = {
        **black, "hull": _paint("hull", SLATE, 0.55, 0.35), "hull_panel": _paint("olive", OLIVE, 0.62, 0.3), "hull_dark": _paint("shade", SHADE, 0.6, 0.4),
        "barrel": _paint("brown", BROWN, 0.55, 0.4), "stripe": _paint("trim", TRIM, 0.5, 0.3), "hazard": _paint("hazard", TRIM, 0.5, 0.3),
        "rcs": _paint("rod", ROD, 0.4, 0.7), "interior": _paint("belt", SHADE, 0.7, 0.2),
        "canopy_glass": Material(f"{PREFIX}_glass", (0.006, 0.007, 0.009)), "canopy_frame": _paint("frame", ROD, 0.5, 0.5),
        "window": Material(f"{PREFIX}_window", _lin(0x3A3020), roughness=0.5, emissive=AMBER, emissive_strength=WINDOW_GLOW),
    }  # fmt: skip
    style = Style(name="centauri_station", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_line_darkness=0.6, panel_tint_jitter=0.08,
                  edge_wear=0.15, streaks=0.08, grime=0.06, extra={"bare_metal": 0.1, "smudge": 0.12, "smudge_scale_m": 4.0, "speckle": 0.02})  # fmt: skip
    return CapitalStyle("centauri_station", style, PanelMosaic())


__all__ = ["station_style"]

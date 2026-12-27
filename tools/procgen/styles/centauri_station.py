"""The civilian station's paint, after the show's still of it: pale gray-pink plates in large uneven patches, the same above and below, gray
strips on their edges, nearly black pipes with a little red, dark gray-green ribs, pale lilac boxes and cool white windows in a black belt.
As sRGB, before the light.
"""

from __future__ import annotations

from dataclasses import dataclass

from ..core.geometry import Material
from ..core.seams import PatchPlates, Plates, SeamLayout, Vec3
from . import Style
from .capital import CapitalStyle, PanelMosaic
from .centauri import _lin

PREFIX = "cs"
PINK, EDGE, GREEN, PIPE, LILAC = 0xB5A8B2, 0x4A4C54, 0x282B28, 0x1B1012, 0xBDB2C8
SHADE, BELT, BLOCK, ROD = 0x1B1A1D, 0x1A1A1E, 0x37373F, 0x4C4D48
COOL_WHITE = (0.93, 0.88, 1.0)
WINDOW_GLOW = 2.2


@dataclass(frozen=True)
class StationPlating(PanelMosaic):
    """The plates' patches: three layers of upright rectangles, each its own shade darker, that together go down to about half the
    paint's light (0.7 of it to the eye). ``layers`` holds each layer's field (across, up, m), its splits, the share that is painted
    and how dark it gets. What stands on them has a few large plates with faint seams, no patches and no hatches."""

    layers: tuple[tuple[tuple[float, float], int, float, float], ...] = (((36.0, 48.0), 1, 0.85, 0.3), ((19.0, 27.0), 2, 0.65, 0.3), ((9.0, 12.0), 2, 0.25, 0.35))
    seam_depth: float = 0.6

    def hull_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        out = [PatchPlates(level=1 if k < 2 else 3, wrap="sides", cell=cell, splits=splits, min_m=1.5, keep=0.3, scatter=share, inset_m=0.0, darkest=darkest,
                           dark=0.0, depth=0.0, seed=seed + 17 * k) for k, (cell, splits, share, darkest) in enumerate(self.layers)]  # fmt: skip
        cell, splits, _, _ = self.layers[1]
        return SeamLayout.of([*out, Plates(level=2, wrap="sides", cell=cell, splits=splits, min_m=1.5, keep=0.3, tone=0.0, sheen=self.sheen, dark=0.5, depth=self.seam_depth, seed=seed + 17)])

    def fitting_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([Plates(level=3, wrap="sides", cell=self.plate_m, splits=1, min_m=2.0, keep=0.4, tone=self.tone, sheen=self.sheen, dark=0.35, depth=0.4, seed=seed)])


def _paint(role: str, srgb: int, rough: float, metal: float) -> Material:
    return Material(f"{PREFIX}_{role}", _lin(srgb), paneled=True, metallic=metal, roughness=rough)


def station_style() -> CapitalStyle:
    """The station's style."""
    black = {role: Material(f"{PREFIX}_{role}", _lin(0x050506), roughness=0.95) for role in ("bore", "nozzle", "nozzle_throat", "hazard_dark")}
    materials = {
        **black, "hull": _paint("hull", PINK, 0.62, 0.1), "edge": _paint("edge", EDGE, 0.55, 0.3), "hull_panel": _paint("green", GREEN, 0.8, 0.05),
        "hull_dark": _paint("shade", SHADE, 0.6, 0.3), "barrel": _paint("pipe", PIPE, 0.42, 0.3), "stripe": _paint("lilac", LILAC, 0.55, 0.1),
        "hazard": _paint("hazard", EDGE, 0.5, 0.3), "rcs": _paint("rod", ROD, 0.45, 0.5), "interior": _paint("belt", BELT, 0.85, 0.05), "block": _paint("block", BLOCK, 0.7, 0.15),
        "canopy_glass": Material(f"{PREFIX}_glass", (0.006, 0.007, 0.009)), "canopy_frame": _paint("frame", ROD, 0.5, 0.5),
        "window": Material(f"{PREFIX}_window", _lin(0x3A393E), roughness=0.5, emissive=COOL_WHITE, emissive_strength=WINDOW_GLOW),
    }  # fmt: skip
    style = Style(name="centauri_station", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_line_darkness=0.7, panel_tint_jitter=0.05,
                  edge_wear=0.1, streaks=0.08, grime=0.05, extra={"bare_metal": 0.05, "smudge": 0.12, "smudge_scale_m": 6.0, "speckle": 0.02})  # fmt: skip
    return CapitalStyle("centauri_station", style, StationPlating(tone=0.05, tile_soft=0.4))


__all__ = ["StationPlating", "station_style"]

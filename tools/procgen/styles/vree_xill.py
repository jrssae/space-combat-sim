"""The Vree Xill's paint: satin blue-gray plating on top, a nearly black belly, a pale steel edge where the turning ring meets what stands still,
deep blue light in the lanes of the drive ring, yellow light in the windows of the firing hub, and small white lights on the rim.

The colors are read off the show's stills in the untracked ``references/`` (nothing of them is copied; every pattern is drawn in
``parts/vree_xill_marks.py``). As sRGB, before the light.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core import detail_layer
from ..core.geometry import Material
from . import Style
from .capital import CapitalStyle, Seamless, Vec3
from .centauri import _lin

PREFIX = "vx"
TOP, RING, BELLY, DARK = 0x55658A, 0x465474, 0x17181C, 0x101116
STEEL, STEEL_LOW, FIN, HUB, BOWL, BARREL = 0x6B7689, 0x3A404B, 0x5E6259, 0x3E4138, 0x43463E, 0x9AA2A4
EDGE = 0xA9B2B6  # the pale steel edges
PALE = 0x7081A6  # the lighter of the plates on top, and the line round the rim
NIGHT = 0x161C2C  # the dark rings round the dish and at the dome's foot
JOINT, SMUDGE = 0x39435A, 0x414D66  # plate joints and the soft streaks on top
SATIN = (0.50, 0.55)  # roughness and metal of the plating on top
COAT = {"share": 0.2, "roughness": 0.6}  # its part of the hulls' clear coat


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of the ship's lights, the lanes' at full thrust."""

    lane: tuple[Vec3, float] = ((0.040, 0.120, 1.0), 0.42)
    window: tuple[Vec3, float] = ((1.0, 0.88, 0.22), 0.32)
    spill: tuple[Vec3, float] = ((0.62, 0.70, 0.12), 0.05)  # what the windows throw on the hub beside them
    lamp: tuple[Vec3, float] = ((0.86, 1.0, 0.92), 1.2)
    lamp_low: tuple[Vec3, float] = ((0.80, 1.0, 0.90), 0.32)  # the duller of the rim's lights
    dash: tuple[Vec3, float] = ((0.80, 0.95, 0.93), 0.015)


LIGHTS = Lights()


@dataclass(frozen=True)
class SaucerSkin(Seamless):
    """No plating laid along the hull: a saucer's runs round its middle and is painted (``parts/vree_xill_marks.py``). It keeps the fleet's
    near-field tile, very soft."""

    name: str = "saucer"
    tile_m: float = detail_layer.DEFAULT_TILE_M
    soft: float = 0.2

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray] | None:
        dark = 1.0 - (1.0 - detail_layer.LINE_DARK) * self.soft
        return detail_layer.detail_tile(px, self.tile_m, seed, line_m=detail_layer.LINE_M * self.soft, groove_m=detail_layer.GROOVE_M * self.soft, line_dark=dark)


def _paint(role: str, srgb: int, rough: float = SATIN[0], metal: float = SATIN[1]) -> Material:
    return Material(f"{PREFIX}_{role}", _lin(srgb), paneled=True, metallic=metal, roughness=rough)


def _light(role: str, base: int, light: tuple[Vec3, float]) -> Material:
    return Material(f"{PREFIX}_{role}", _lin(base), roughness=0.6, emissive=light[0], emissive_strength=light[1])


def xill_style() -> CapitalStyle:
    """The Xill's style."""
    black = {role: Material(f"{PREFIX}_{role}", _lin(0x050506), roughness=0.95) for role in ("bore", "interior", "nozzle", "hazard_dark")}
    materials = {
        **black, "hull": _paint("hull", TOP), "hull_panel": _paint("dish", DARK, 0.55, 0.4), "hull_dark": _paint("belly", BELLY, 0.6, 0.35), "ring": _paint("ring", RING),
        "steel": _paint("steel", STEEL, 0.38, 0.75), "steel_low": _paint("steel_low", STEEL_LOW, 0.38, 0.75), "fin": _paint("fin", FIN, 0.5, 0.3),
        "barrel": _paint("hub", HUB, 0.5, 0.3), "bowl": _paint("bowl", BOWL, 0.5, 0.3), "rim_barrel": _paint("rim_barrel", BARREL, 0.35, 0.7),
        "stripe": _paint("stripe", EDGE), "hazard": _paint("hazard", EDGE), "rcs": _paint("rcs", STEEL_LOW), "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.012)),
        "canopy_frame": _paint("canopy_frame", STEEL), "window": _light("window", 0x2A2814, LIGHTS.window), "rim_light": _light("rim_light", 0x9AA09C, LIGHTS.lamp), "rim_light_low": _light("rim_light_low", 0x6A706C, LIGHTS.lamp_low),
        # The lanes' floors hold the drive's light (painted on as a glow): the game dims it as the ship coasts and never puts it out.
        "nozzle_throat": Material(f"{PREFIX}_lane", _lin(0x0B0F20), roughness=0.45, metallic=0.3, drive=True),
    }  # fmt: skip
    style = Style(name="vree_xill", materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=0.05, streaks=0.0, grime=0.03,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.05, "smudge_scale_m": 5.0, "speckle": 0.0, "rivets": 0.0})  # fmt: skip
    return CapitalStyle("vree_xill", style, SaucerSkin(), {"coat": dict(COAT)})


def paint(srgb: int) -> Vec3:
    """A color of this page, linear."""
    return _lin(srgb)


__all__ = ["DARK", "EDGE", "JOINT", "LIGHTS", "NIGHT", "PALE", "SMUDGE", "Lights", "SaucerSkin", "paint", "xill_style"]

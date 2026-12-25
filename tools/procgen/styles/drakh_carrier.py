"""The Drakh carrier's colors: bronze-brown skin under dark wavy bands, an orange-brown belly, teal light on the arms' inner
faces, small white windows (Q264).

Read off the pictures of the ship in the untracked ``references/`` (nothing of them is copied), as sRGB seen; ``PAINT_GAIN``
turns a color seen into the paint that shows it in the game's light. The skin's browns, its black and the teal are the Drakh
raider's (``styles/drakh_raider.py``), so the two read as one fleet. Half organic (Q47): the big scales' seams and the belly's
plates stand for its panels, and the small scales are the near tile's hexagons.
"""

from __future__ import annotations

import dataclasses
from dataclasses import dataclass, replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from ..core.seams import SeamLayout
from ..core.sheen import Sheen
from . import Style
from .capital import CapitalStyle, HexGrid, Vec3
from .centauri import _lin

PREFIX = "drakh_carrier"
PAINT_GAIN = 1.3
PAINTS = {
    "hull": 0x7A5A32,  # the raider's umber: the back and the flanks
    "cloud": 0x8F8A4C,  # its olive, in soft patches
    "scale": 0x6E5030,  # its bronze: the darker of the big scales
    "band": 0x4A3A20,  # its shade: the wavy bands
    "band_core": 0x35291D,
    "seam": 0x15110C,  # its black
    "belly": 0x9A5A22,  # its orange: the belly the raiders hang under
    "plate": 0x7C5236,  # its red-brown: the darker of the belly's plates
    "fitting": 0x6E5030,  # necks and mast
    "barrel": 0x35291D,
    "lamp": 0x24423E,  # the drive's faces unlit
    "recess": 0x35291D,  # the shade in a recess
    "hollow": 0x0C0A08,  # inside the beam's mouth
}
# The lights: color and strength. The drive's is painted as at full thrust, in a material of its own (``drive``): coasting, the game shows
# ``engine_idle_glow`` of it, which is ``DRIVE_REST``.
TEAL, WHITE = 0x44EAD2, 0xD8FFF2
DRIVE_REST, DRIVE_FULL = 0.22, 2.6
LIGHTS = {"drive": (TEAL, DRIVE_FULL), "window": (WHITE, 1.3), "mouth": (TEAL, 0.12)}
# The skin is wet: a scale is glossy (``GLOSS``), its rim, the belly and the hollows are dull, so the scales show inside the star's
# highlight and nowhere else. ``FINISH`` is what each cover of the paint module adds to the skin's roughness.
ROUGHNESS, METALLIC = 0.9, 0.05  # the necks', the pods' and every other fitting's
GLOSS = 0.36
FINISH = {"rim": 0.30, "wear": 0.12, "matte": ROUGHNESS - GLOSS}
SKIN_COAT = Sheen(coat=0.08)
POD_COAT = {"share": 0.08, "roughness": ROUGHNESS}  # the pods' part of the hulls' clear coat, as the skin's


@dataclass(frozen=True)
class CarrierSkin(HexGrid):
    """Small hexagonal scales for a look from close by only: they are the near tile's, which fades with distance. The hull's own
    maps hold the paint alone (``parts/drakh_carrier_paint.py`` lays the big scales)."""

    name: str = "hex_grid"
    line_m: float = 0.12
    groove_m: float = 0.04
    tile_width: float = 1.0
    tile_soft: float = 0.8

    def hull_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])

    def fitting_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        return SeamLayout.of([])


def paints() -> dict[str, Vec3]:
    """The paints' colors, linear."""
    return {role: tuple(min(1.0, PAINT_GAIN * v) for v in capture_albedo(seen)) for role, seen in PAINTS.items()}  # type: ignore[misc]


def lights(drive: float = DRIVE_FULL) -> dict[str, tuple[Vec3, float]]:
    """Each light's color (linear) and strength, the drive's at ``drive``."""
    return {role: (_lin(color), drive if role == "drive" else strength) for role, (color, strength) in LIGHTS.items()}


def drakh_carrier() -> CapitalStyle:
    """The carrier's capital style."""
    paint = paints()
    skin = lambda role, color, rough=ROUGHNESS, metal=METALLIC: Material(f"{PREFIX}_{role}", paint[color], paneled=True, metallic=metal, roughness=rough)  # noqa: E731
    dark = Material(f"{PREFIX}_bore", paint["hollow"], metallic=0.0, roughness=1.0)
    materials = {
        "hull": skin("skin", "hull", GLOSS), "drive": replace(skin("drive_skin", "hull", GLOSS), drive=True), "hull_panel": skin("belly", "belly"), "hull_dark": skin("fitting", "fitting"), "stripe": skin("band", "band"),
        "hazard": skin("scale", "scale"), "hazard_dark": skin("band_core", "band_core"), "barrel": skin("barrel", "barrel", 0.5, 0.4),
        "canopy_glass": skin("lamp", "lamp", 0.35), "canopy_frame": skin("frame", "fitting"), "nozzle": skin("nozzle", "barrel"), "nozzle_throat": dark,
        "bore": dark, "interior": dark, "rcs": skin("rcs", "barrel"),
    }  # fmt: skip
    style = Style(name=PREFIX, materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=0.0, streaks=0.0, grime=0.04,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.06, "smudge_scale_m": 12.0, "speckle": 0.0, "streak_length_m": 6.0})  # fmt: skip
    return CapitalStyle(PREFIX, style, CarrierSkin(), {"sheen": SKIN_COAT.to_json()})


def pod_style() -> Style:
    """The gun pods' paint: the hull's, with no band along their edges."""
    style = drakh_carrier().style
    return dataclasses.replace(style, extra={**style.extra, "crease_band_m": 0.0})


__all__ = ["DRIVE_FULL", "DRIVE_REST", "FINISH", "GLOSS", "LIGHTS", "PAINTS", "POD_COAT", "drakh_carrier", "lights", "paints", "pod_style"]

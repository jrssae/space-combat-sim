"""The Drakh raider's colors: pale tan and olive skin under black wavering lines, an orange-brown hood, teal lights.

Read off the show's frames in the untracked ``references/`` (nothing of them is copied), as sRGB seen; ``PAINT_GAIN`` turns a color seen
into the paint that shows it in the game's light. The frames are lit teal from the ship's own lights, so the skin is set a little redder
than it looks there. Half organic (Q47): the lines and folds stand for its seams, so the hull has no plating.
"""

from __future__ import annotations

from dataclasses import replace

from ..core.color import capture_albedo
from ..core.geometry import Material
from ..core.sheen import Sheen
from . import Style
from .capital import CapitalStyle, Seamless, Vec3
from .centauri import _lin

PREFIX = "drakh_raider"
PAINT_GAIN = 1.5
PAINTS = {
    "pale": 0xE2C48A,  # the blades' skin between the lines, near the points
    "olive": 0x8F8A4C,  # the body's
    "umber": 0x7A5A32,
    "shade": 0x33260F,  # beside the lines
    "black": 0x090705,
    "orange": 0x9A5A22,
    "hood": 0x9C6226,
    "red_brown": 0x7C5236,
    "scoop": 0x4A3324,
    "tick": 0xC2B878,
    "tick_red": 0xA07C68,
    "fin": 0x2E3A2A,
    "bronze": 0x6E5030,
    "stern": 0x35291D,
    "slat": 0x8C6A5C,
    "lamp": 0x24423E,  # what the lights' own skins look like unlit
    "knob": 0x5C7078,
}
# The lights: color and strength. The dome, the tubes and the slots are the drive's own light, in materials of their own (``drive`` and
# ``drive_dome``), painted as at full thrust: coasting, the game shows ``engine_idle_glow`` of it. The rest is always lit, and dim.
TEAL, WHITE, BLUE, SPILL = 0x44EAD2, 0xD8FFF2, 0x9CC8F0, 0x48D890
LIGHTS = {"teal": (TEAL, 2.4), "white": (WHITE, 2.8), "tube": (TEAL, 2.6), "slot": (TEAL, 1.9), "blue": (BLUE, 0.16), "spill": (SPILL, 0.06)}
ROUGHNESS, METALLIC = 0.7, 0.08
SKIN = Sheen(coat=0.3)


def paints() -> dict[str, Vec3]:
    """The coats' colors, linear."""
    return {role: tuple(min(1.0, PAINT_GAIN * v) for v in capture_albedo(seen)) for role, seen in PAINTS.items()}  # type: ignore[misc]


def lights() -> dict[str, tuple[Vec3, float]]:
    """Each light's color (linear) and strength, the drive's as at full thrust."""
    return {role: (_lin(color), strength) for role, (color, strength) in LIGHTS.items()}


def drakh_raider() -> CapitalStyle:
    """The raider's capital style."""
    paint = paints()
    skin = lambda role, color, rough=ROUGHNESS, metal=METALLIC: Material(f"{PREFIX}_{role}", paint[color], paneled=True, metallic=metal, roughness=rough)  # noqa: E731
    lamp = lambda role, rough=ROUGHNESS: replace(skin(role, "lamp", rough), drive=True)  # noqa: E731
    materials = {
        "hull": skin("blade", "pale"), "hull_panel": skin("body", "olive"), "hull_dark": skin("scoop", "scoop"), "stripe": skin("hood", "hood", 0.5),
        "hazard": skin("ridge", "umber"), "hazard_dark": skin("stern", "stern", 0.5, 0.4), "barrel": skin("slat", "slat"), "canopy_glass": skin("dome", "lamp", 0.35), "drive_dome": lamp("drive_dome", 0.35), "drive": lamp("drive"),
        "canopy_frame": skin("knob", "knob", 0.3), "nozzle": skin("nozzle", "stern"), "nozzle_throat": skin("throat", "black"), "bore": skin("bore", "black"),
        "interior": skin("interior", "black"), "rcs": skin("rcs", "stern"),
    }  # fmt: skip
    style = Style(name=PREFIX, materials=materials, panel_size_m=0.5, panel_line_width_m=0.035, panel_tint_jitter=0.0, edge_wear=0.0, streaks=0.0, grime=0.06,
                  extra={"clean_edges": 1.0, "bare_metal": 0.0, "smudge": 0.08, "smudge_scale_m": 2.0, "speckle": 0.05, "streak_length_m": 3.0})  # fmt: skip
    return CapitalStyle(PREFIX, style, Seamless(), {"sheen": SKIN.to_json()})


__all__ = ["LIGHTS", "PAINTS", "SKIN", "drakh_raider", "lights", "paints"]

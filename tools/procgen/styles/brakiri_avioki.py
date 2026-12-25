"""The Brakiri Avioki's paint (docs/assets-capital/ships/brakiri_avioki.md): grey-green brick courses, warm yellow bands, dark brown guns.

Every color is read off an image in the untracked ``references/ship references/brakiri_avioki/`` (nothing of them is copied), as sRGB;
where it comes from stands beside it. ``capture_albedo`` turns a color seen into the paint that shows it in the game; the game's key star
is warm, so the olives are set a little greener and bluer than the image's own color. The Bokmai wears the same family
(``styles/brakiri.py``).
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.color import capture_albedo
from ..core.geometry import Material
from ..core.sheen import Sheen
from ..parts.brakiri_avioki_paint import Courses, Windows
from . import Style
from .brakiri import _lin
from .capital import CapitalStyle, PanelMosaic

WINDOW_SRGB = 0xF2F6FF  # 01.jpg and Pasted image (4): the panes, near white and clipped
# Pasted image (5): the pods' back ends, a tall yellow slit in a red glow that fades into a dark throat.
ENGINE_RED, ENGINE_YELLOW, ENGINE_STRENGTH = 0xE03006, 0xFFB428, 6.0
BORE_DARK_SRGB = 0x020202
BORE_SRGB, BORE_STRENGTH = 0xFFC832, 6.0  # 02.jpg: the yellow points in the heavy barrels' mouths


# The images show no hard glint anywhere. The sheen layer with every effect off, and this share of the fleet's clear coat: on paint this
# rough that is a broad, dim light, and none in the throats and the bores.
MATTE = Sheen(coat=0.4)


@dataclass(frozen=True)
class PaintedMosaic(PanelMosaic):
    """The fleet's mosaic as faint paint: its near-field tile has no relief, so the round barrels stay smooth."""

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray] | None:
        maps = super().detail_tile(px, seed)
        if maps is not None:
            maps["normal"] = np.broadcast_to(np.array([128, 128, 255], dtype=np.uint8), maps["normal"].shape).copy()
        return maps


# The paints by role, as sRGB seen, each with a gain: how much brighter than ``capture_albedo`` it is. That rule darkens for a face in full
# light, and this hull curves away from it.
HULL_GAIN, BAND_GAIN, GUN_GAIN = 3.35, 2.49, 2.54
PAINT: dict[str, tuple[int, float]] = {
    # 01.jpg, the near ship: lit #566A56, middle #3D513C; Pasted image (4), the same model: the bow #4A5649, the fin #5C6957.
    "hull": (0x51685F, HULL_GAIN), "second": (0x445950, HULL_GAIN), "emblem": (0x24262C, HULL_GAIN),
    "yellow": (0xB4B044, BAND_GAIN),  # 02.jpg: the bands #B29F35
    # Pasted image (2), the dark render: the barrels, and the housings and the plate they stand on.
    "barrel": (0x454E44, GUN_GAIN), "steel": (0x525B50, GUN_GAIN), "hull_dark": (0x2C3228, GUN_GAIN), "bore": (0x2A302B, GUN_GAIN),
}  # fmt: skip
COURSES, PANES = Courses(), Windows()
HULL_ROUGHNESS = 0.88


def _painted(role: str) -> tuple[float, float, float]:
    """A role's paint: the albedo that shows the image's color on the lit side in the game."""
    seen, gain = PAINT[role]
    r, g, b = (min(1.0, gain * v) for v in capture_albedo(seen))
    return r, g, b


def coats() -> dict[str, tuple[float, float, float]]:
    """The colors of what is laid over the base coat."""
    return {**{role: _painted(role) for role in ("second", "yellow", "emblem")}, "window": _lin(WINDOW_SRGB)}


def lights() -> tuple:
    """What the engines and the heavy bores glow with: the engine's red, its yellow and their strength, the bore's color and strength."""
    return _lin(ENGINE_RED), _lin(ENGINE_YELLOW), ENGINE_STRENGTH, _lin(BORE_SRGB), BORE_STRENGTH


def bore_dark() -> tuple[float, float, float]:
    """The dark a heavy bore goes to."""
    return _lin(BORE_DARK_SRGB)


def avioki_style() -> CapitalStyle:
    """The Avioki's capital style."""
    paint = {role: _painted(role) for role in PAINT}
    metal = lambda role, shine=0.74: Material(f"ba_{role}", paint[role], paneled=True, metallic=0.15, roughness=shine)  # noqa: E731
    plain = capture_albedo(0x101210)
    materials = {
        "hull": Material("ba_hull", paint["hull"], paneled=True, metallic=0.1, roughness=HULL_ROUGHNESS),
        "hull_panel": Material("ba_panel", paint["second"], paneled=True, metallic=0.1, roughness=HULL_ROUGHNESS),
        "hull_dark": metal("hull_dark", 0.8), "steel": metal("steel"), "barrel": metal("barrel"),
        "stripe": Material("ba_yellow", paint["yellow"], paneled=True, roughness=HULL_ROUGHNESS),
        "hazard": Material("ba_hazard", paint["yellow"]),
        "hazard_dark": Material("ba_recess", plain, roughness=0.8),
        "canopy_glass": Material("ba_canopy", (0.006, 0.007, 0.009)),
        "canopy_frame": Material("ba_canopy_frame", paint["hull_dark"], metallic=0.5),
        # The throats, their walls too, hold the drive's light. They and the heavy bores are black metal: paint, however dark, still throws back some of the sun.
        "nozzle": Material("ba_nozzle", plain, metallic=1.0, roughness=0.95, drive=True),
        "nozzle_throat": Material("ba_throat", plain, metallic=1.0, roughness=0.95, drive=True),
        "nozzle_rim": Material("ba_rim", plain, metallic=1.0, roughness=0.95, drive=True),
        "bore": Material("ba_bore", paint["bore"], roughness=0.95),
        "gun_glow": Material("ba_gun_glow", paint["barrel"], metallic=1.0, roughness=0.95),
        "interior": Material("ba_interior", plain),
        "rcs": Material("ba_rcs", paint["hull_dark"], metallic=0.35),
    }  # fmt: skip
    style = Style(
        name="brakiri_avioki",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=0.12,
        streaks=0.04,
        grime=0.05,
        extra={"bare_metal": 0.0, "smudge": 0.06, "smudge_scale_m": 0.6, "speckle": 0.03, "streak_length_m": 0.35, "rivets": 0.0, "mottle": 0.1, "mottle_m": 45.0, "clean_edges": 1.0},
    )
    return CapitalStyle("brakiri_avioki", style, PaintedMosaic(plate_m=(7.0, 4.0), splits=2, tone=0.06, hatches=0.04, patches=0.08, darkest=0.3, tile_soft=0.2), surface={"sheen": MATTE.to_json()})


__all__ = ["COURSES", "PAINT", "PANES", "avioki_style", "bore_dark", "coats", "lights"]

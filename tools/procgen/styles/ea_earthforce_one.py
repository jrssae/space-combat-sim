"""Earthforce One's style: a pinkish gray ship with bright blue bands, blue wings, and rows of pale blue windows, in satin paint.

Colors are read off the television ship, a tone lighter and cooler than its frames for the game's warm sun. Beside the shared roles: ``blue`` the saucer's and the discs' bands, ``ring`` the hub's rim, ``floor`` the plating
inside it, ``machine`` the dark works, ``gap`` the plating between the window blocks and ``between`` that between their windows, ``pane`` a lit
window, ``wing_blue``, ``wing_gray`` and ``column`` with its ``column_blue`` bands, ``dish`` and its ``dish_black`` rings, ``pale`` the thin light rings round them, ``strip`` the light bars.
"""

from __future__ import annotations

import dataclasses

from ..core.color import capture_albedo
from ..core.geometry import Material
from .capital import CapitalStyle
from .ea_capital import Look, capital_style
from .ea_civilian import lin
from .patch_skin import Patches, PatchSkin

PREFIX = "ef1"
PAINT = {"hull": 0xC8C1D0, "hull_panel": 0xB4AEBC, "hull_dark": 0x6A6672, "stripe": 0x2470EC}
COATS = {"blue": 0x2470EC, "ring": 0x6A6672, "floor": 0xB8B2C0, "machine": 0x35343B, "works": 0x55525B, "gap": 0x6E6C74, "between": 0x25304E, "wing_blue": 0x2456B8,
         "wing_gray": 0x8E869C, "wing_frame": 0x78727F, "column": 0xA8A2B4, "column_blue": 0x2862B8, "pale": 0xDCD8E2, "dish": 0xC8C4CC, "dish_black": 0x17171A}
BARE = ("machine", "works")  # metal rather than paint
WINDOW_BLUE, WINDOW_STRENGTH = 0x9CCBFF, 1.4
STRIP_WHITE, STRIP_STRENGTH = 0xE8F0FF, 1.3
SATIN = 0.56  # rougher paint lights a wider rim of the saucer against a low sun, and more of it blinks from afar
SKIN = PatchSkin(tone=0.05, patches=(Patches((9.0, 5.0), 0.3, ((0.7, 0.08), (0.3, 0.16))), Patches((3.2, 2.0), 0.25, ((1.0, 0.1),))), proud=0.12, scratches=0.2)
LOOK = Look("president", "pinkish gray and blue", PAINT, plate_tone=SKIN.tone, plate_grime=0.04, metallic=0.08, edge_wear=0.1, streaks=0.05, grime=0.04)


def ea_earthforce_one() -> CapitalStyle:
    """The ship's style."""
    style = capital_style(LOOK, "ea_earthforce_one", PREFIX, SKIN)
    glass = capture_albedo(0x1A2230)
    coats = {role: Material(f"{PREFIX}_{role}", capture_albedo(color), paneled=role not in BARE, metallic=0.45 if role in BARE else 0.08, roughness=0.5 if role in BARE else SATIN)
             for role, color in COATS.items()}
    materials = {
        **style.style.materials, **coats,
        "pane": Material(f"{PREFIX}_pane", glass, emissive=lin(WINDOW_BLUE), emissive_strength=WINDOW_STRENGTH),
        "strip": Material(f"{PREFIX}_strip", capture_albedo(0xB8BCC4), emissive=lin(STRIP_WHITE), emissive_strength=STRIP_STRENGTH),
    }
    return dataclasses.replace(style, style=dataclasses.replace(style.style, materials=materials))


__all__ = ["COATS", "LOOK", "PAINT", "SKIN", "ea_earthforce_one"]

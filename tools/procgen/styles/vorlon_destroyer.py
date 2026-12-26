"""The Vorlon transport's look: the Vorlon ships' living skin (``styles/vorlon_ship.py``) at a hundred meters, and the ship's own lights.

Yellow-green with near-black blotches a meter or so across, wet enough for a broken white highlight along each lobe; the petals'
undersides deep blue with the same black, alight of themselves; the mouths dark. About one ship in five is red-based. Colors are linear
RGB, from the show's stills.
"""

from __future__ import annotations

from ..core.geometry import Material
from . import vorlon_ship as ship
from .capital import CapitalStyle
from .vorlon_ship import DRIVE_GLOW, TUBE_GLOW

SKIN = (0.185, 0.215, 0.012)  # brighter than the light fighter's, as its stills are
PRONG = (0.165, 0.19, 0.012)  # the prongs, a shade darker than the lobes they grow from
TONE_M = 1.0  # over what length the paint between the blotches wanders lighter and darker
# The ship's own lights, as (color, strength): the petals' undersides, and the striping inside the prongs.
PETAL_GLOW = ((0.10, 0.20, 1.0), 0.07)
PRONG_GLOW = ((0.30, 0.85, 0.75), 0.30)
SHEEN = ship.sheen(1.2)


def vorlon_destroyer(red: bool = False) -> CapitalStyle:
    """The transport's capital style; ``red`` puts every ship in the second coloring, for a look sheet (in the game its name decides)."""
    materials = {
        "skin": Material("vt_skin", SKIN, **ship.WET),
        "prong": Material("vt_prong", PRONG, **ship.WET),
        "petal": Material("vt_petal", SKIN, **ship.WET),
        "petal_inside": Material("vt_petal_inside", ship.INSIDE, metallic=ship.METALLIC, roughness=ship.INSIDE_ROUGHNESS, paneled=True),
        "mouth": Material("vt_mouth", ship.MOUTH, metallic=ship.METALLIC, roughness=0.6),
        "drive": Material("vt_drive", ship.DRIVE, metallic=ship.METALLIC, roughness=ship.ROUGHNESS, drive=True),
    }
    return ship.ship_style("vorlon_destroyer", SKIN, PRONG, materials, TONE_M, SHEEN, red)


__all__ = ["DRIVE_GLOW", "PETAL_GLOW", "PRONG_GLOW", "SHEEN", "SKIN", "TUBE_GLOW", "vorlon_destroyer"]

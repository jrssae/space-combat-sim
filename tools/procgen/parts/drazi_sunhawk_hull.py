"""The Drazi Sunhawk's hull (``parts/drazi_hawk_hull.py``): the smooth stern bulb, its gravity drive, held in four claws."""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import drazi_hawk_hull as hawk
from . import drazi_sunhawk_marks as marks
from .drazi_hawk_hull import BEAM, MISSILE, PLASMA
from .drazi_sunhawk_source import SOURCE

CLAW_CUTS = ((2, (143.0, 152.0, 164.0, 178.0)),)
SHIP = hawk.Hawk(SOURCE, {**hawk.CUTS, ("bulb", 4702): ((2, (165.0,)),), **{("claws", faces): CLAW_CUTS for faces in (11216, 11401, 11414)}},
                 lambda name, soup: marks.role(name, soup, SHIP.unit), skin=cp.SKIN_HULL)
LENGTH_M, UNIT = SHIP.length_m, SHIP.unit


def modules(s: Style) -> list[cp.Module]:
    """Every module in its section; the framework makes the port twins."""
    return hawk.modules(SHIP, s)


__all__ = ["BEAM", "LENGTH_M", "MISSILE", "PLASMA", "SHIP", "UNIT", "modules"]

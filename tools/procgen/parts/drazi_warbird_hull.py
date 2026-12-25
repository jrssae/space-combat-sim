"""The Drazi Warbird's hull (``parts/drazi_hawk_hull.py``): the Sunhawk's, but for a cowl with sixteen sunken windows over the stern bulb.
The windows' floors are drawn as a module of their own: the light of the gravity drive under the cowl."""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import drazi_hawk_hull as hawk
from . import drazi_warbird_marks as marks
from . import panes
from .drazi_hawk_hull import BEAM, MISSILE, PLASMA
from .drazi_warbird_source import COWL_FACES, SOURCE

PANE_BEND_DEG = 20.0
PANE_M2 = (13.0, 65.0)  # a pane's area on a ship of 197 m: the strips along the cowl are bigger, what frames a pane smaller


def windows(part: str, soup: np.ndarray) -> np.ndarray:
    """Which faces of the cowl are the floors of its windows."""
    shell = soup[..., :3]
    piece = panes.pieces(shell, PANE_BEND_DEG)
    way, size = panes.outward(shell, piece, SOURCE.table()["axis_y_m"])
    low, high = (m2 * SHIP.unit**2 for m2 in PANE_M2)
    return ((way > 0.5) & (size > low) & (size < high))[piece]


CUTS = {**hawk.CUTS, ("bulb", COWL_FACES): ((2, (165.0,)),), ("wing_r", 818): ((0, (12.0, 20.0)), (2, (90.0, 116.0, 136.0)))}
SHIP = hawk.Hawk(SOURCE, CUTS, lambda name, soup: marks.role(name, soup, SHIP.unit), windows, cp.SKIN_HULL)
LENGTH_M, UNIT = SHIP.length_m, SHIP.unit


def modules(s: Style) -> list[cp.Module]:
    """Every module in its section; the framework makes the port twins."""
    return hawk.modules(SHIP, s)


__all__ = ["BEAM", "LENGTH_M", "MISSILE", "PLASMA", "SHIP", "UNIT", "modules", "windows"]

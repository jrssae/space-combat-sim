"""The survey shuttle's cockpit interior, seen only from the pilot's eye. Its hull is the crew shuttle's and so is its window, to a few
centimeters: the cabin is that shuttle's (``ea_shuttle_cockpit.py``), but where the crew shuttle opens on its passenger hold a wall of
survey instruments closes this one."""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from . import ea_cockpit_kit as kit
from . import ea_shuttle_cockpit as crew
from .cockpit import _Shell
from .ea_cockpit_kit import face, paint, rect, wall

SCALE, SPEC, CABIN_LAMP = crew.SCALE, crew.SPEC, crew.CABIN_LAMP
WALL_Z = crew.BACK_Z + 0.35  # the instruments stand this far aft, behind the bulkhead's ledge


def _instruments(s: _Shell) -> None:
    """The wall behind the bulkhead's opening: racks with a screen, keys and a lit dial each, and the ledge out to them."""
    slate, charcoal, dark, metal = (paint(c) for c in ("slate", "charcoal", "dark", "metal"))
    wide = crew.SILL[0] + 0.02
    back = wall(s, (0.0, 0.0, WALL_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.normal = np.array([0.0, 0.0, -1.0])
    face(back, rect(0.0, crew.LEDGE_Y - 0.1, wide, crew.LINTEL_Y + 0.1), charcoal)
    for x in (0.16, 0.98, 1.80):
        back.box(x, -0.22, x + 0.74, 0.34, slate, dark, 0.0, 0.05, 0.02)
        rack = kit.lifted(back, 0.05)
        kit.readout(rack, x + 0.07, -0.02, x + 0.40, 0.28, 2 if x < 1.0 else 1)
        kit.keys(rack, x + 0.46, -0.02, x + 0.68, 0.28, 3, ("g-a", "gg-", "-bg", "g-g"))
        kit.vent(rack, x + 0.07, -0.18, x + 0.68, -0.07, 3, metal)
    for y, way in ((crew.LEDGE_Y, 1.0), (crew.LINTEL_Y, -1.0)):
        shelf = wall(s, (0.0, y, crew.BACK_Z), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
        shelf.normal = np.array([0.0, way, 0.0])
        face(shelf, rect(0.0, 0.0, wide, WALL_Z - crew.BACK_Z), dark)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    s = _Shell()
    _instruments(s)
    return kit.joined((crew._cabin(), s.mesh().translated(np.array([crew.MIDDLE_X, 0.0, 0.0]))))


def cabin(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin for the asset's builder: its mesh, its light and its screens."""
    return *kit.lit(interior(), eye, SCALE, crew.LAMPS, 0.03, False, crew.CABIN_EDGE_M), crew.screens(eye)

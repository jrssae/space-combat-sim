"""The paint of the Centauri Primus with a mass driver: the Primus's own (``styles/centauri_primus.py``), and the driver's red-brown drums, tan
cradle, pale housing and dark rails, a little lighter and browner than the hull above them, as in the show's stills."""

from __future__ import annotations

import dataclasses

from ..parts.centauri_primus_marks import Vec3
from . import centauri_primus as primus
from .capital import CapitalStyle
from .centauri import _lin

# sRGB, set as the Primus's are.
DRUM, RED, TAN, PALE, PINK, DARK, RAIL, GLASS = 0x7A4F4E, 0x5A2B2A, 0x75603E, 0x716468, 0x68424A, 0x1C1D22, 0x2A2A2F, 0x4C5866
SHADE = 0x17120F  # between and on the driver's plates
ROUGHNESS, METALLIC = 0.82, 0.15
PAINTS = {"driver_drum": DRUM, "driver_box": 0x24262B, "driver_tan": TAN, "driver_pale": PALE, "driver_pink": PINK, "driver_red": RED, "driver_rail": RAIL, "driver_dark": DARK}


def centauri_primus_driver() -> CapitalStyle:
    """The style of the whole ship."""
    base = primus.centauri_primus()
    own = {role: primus._paint(role, paint, role in ("driver_drum", "driver_tan", "driver_pale", "driver_pink"), ROUGHNESS, METALLIC) for role, paint in PAINTS.items()}
    return dataclasses.replace(base, style=dataclasses.replace(base.style, materials={**base.style.materials, **own}))


def marks() -> tuple[Vec3, Vec3, Vec3]:
    """The driver's shade, the red of its drums' faces and its lamps' dull glass."""
    return primus._lifted(SHADE), primus._lifted(RED), primus._lifted(GLASS)


__all__ = ["centauri_primus_driver", "marks"]

"""The station's frames and the small helpers its hardpoints share.

Everything is built in the station frame (metres, x to starboard, y up, z aft from the bow tip) and written in the frame of the piece
that carries it (``body``): the drum's (on its axis at the drum's centre; it turns, so a drum hardpoint turns with it) or the frame's
(the asset's frame). Neither flips an axis: the game's -Z is the bow, as the station frame's low z.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

DRUM, FRAME = "drum", "frame"


def rounded(v: Sequence[float]) -> list[float]:
    """A vector as the manifest writes it."""
    return [round(float(c), 4) for c in v]


@dataclass(frozen=True)
class Frames:
    """Where each piece's origin sits in the station frame."""

    drum: np.ndarray
    frame: np.ndarray

    def to(self, body: str, p: Sequence[float]) -> list[float]:
        shift = self.drum if body == DRUM else self.frame
        return rounded(np.asarray(p, dtype=float) - shift)


def arm_turn(angle_deg: float) -> np.ndarray:
    """The turn that carries an arm built on top (+y) to its angle round the axis."""
    a = math.radians(angle_deg - 90.0)
    return np.array([[math.cos(a), -math.sin(a), 0.0], [math.sin(a), math.cos(a), 0.0], [0.0, 0.0, 1.0]])


def arm_axes(deg: float) -> tuple[np.ndarray, np.ndarray]:
    """An arm's outward and across directions (its flank normals are +-across)."""
    a = math.radians(deg)
    return np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])


def rgb(colour: str | Sequence[float]) -> list[float]:
    """A light's colour as the manifest writes it, from ``#RRGGBB`` or three shares."""
    if isinstance(colour, str):
        return [round(int(colour[i:i + 2], 16) / 255.0, 4) for i in (1, 3, 5)]
    return [round(float(c), 4) for c in colour]


def marker(radius_m: float, colour: str | Sequence[float]) -> dict:
    """What a light shows on the hull: its radius and its colour as the marker shader takes it (linear, before its gain)."""
    return {"radius_m": radius_m, "rgb": rgb(colour)}


__all__ = ["DRUM", "FRAME", "Frames", "arm_axes", "arm_turn", "marker", "rgb", "rounded"]

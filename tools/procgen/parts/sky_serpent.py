"""Drazi Sky Serpent heavy fighter parts (docs/design-references.md, "Drazi Sky Serpent heavy fighter"; docs/assets-fighters.md,
"Sky Serpent"): bodies lofted through egg-shaped sections along z (the fuselage, the three gun pods), each section a superellipse
whose upper and lower halves have their own heights and whose widest line sits at its own height, so one table describes a
diamond-section nose and a round-cornered pod alike. The wings and fins are the Sentri's span lofts (``parts/sentri.py``), the
pylon a plate (``parts/nial.py``).

Authored frame of the reference: x to starboard, y up, z aft from the nose (z = 0), metres, x and y on the reference's box centre.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material
from . import Collision, Part
from .frazi import fitted_box, outward
from .narn import LoftSolid
from .starfury import section_loft

EGG_POINTS = 24


@dataclass(frozen=True)
class EggStation:
    """One section at ``z``: ``half_w`` either side of the centre line, from ``y_lo`` to ``y_hi``, widest at ``y_w``; ``power`` the
    superellipse's exponent (1 a diamond, 2 an ellipse, higher squarer)."""

    z: float
    half_w: float
    y_lo: float
    y_hi: float
    y_w: float
    power: float = 2.0

    def ring(self, x0: float = 0.0, points: int = EGG_POINTS) -> np.ndarray:
        t = 2.0 * np.pi * (np.arange(points) + 0.5) / points
        c, s = np.cos(t), np.sin(t)
        k = 2.0 / self.power
        x = x0 + self.half_w * np.sign(c) * np.abs(c) ** k
        up, down = max(self.y_hi - self.y_w, 1e-3), max(self.y_w - self.y_lo, 1e-3)
        y = self.y_w + np.where(s >= 0.0, up, down) * np.sign(s) * np.abs(s) ** k
        return np.column_stack([x, y, np.full(points, self.z)])


def shifted(rows: Sequence[EggStation], dz: float = 0.0, dy: float = 0.0) -> tuple[EggStation, ...]:
    """The same sections moved along z and up (one pod table, three pods)."""
    return tuple(EggStation(s.z + dz, s.half_w, s.y_lo + dy, s.y_hi + dy, s.y_w + dy, s.power) for s in rows)


def egg_loft(rows: Sequence[EggStation], material: Material, name: str, x0: float = 0.0) -> tuple[Part, LoftSolid]:
    """A smooth body through the sections and its burial test."""
    rings = [s.ring(x0) for s in rows]
    mesh = outward(section_loft(rings, [material] * EGG_POINTS, material, creases=[]))
    return Part(name, mesh), LoftSolid(2, tuple(s.z for s in rows), tuple(r[:, :2] for r in rings))


def egg_boxes(rows: Sequence[EggStation], runs: Sequence[tuple[int, int]], name: str, x0: float = 0.0) -> list[Collision]:
    """Collision boxes round a loft, one a run of sections."""
    rings = [s.ring(x0) for s in rows]
    return [fitted_box(np.concatenate(rings[a : b + 1]), f"{name}_{k}" if name else str(k)) for k, (a, b) in enumerate(runs)]


__all__ = ["EGG_POINTS", "EggStation", "egg_boxes", "egg_loft", "shifted"]

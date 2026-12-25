"""Sections across a crescent wing and the collision boxes round it, for the fighters whose wings are built from sections (the Sky Serpent;
the Sentri's own hull draws its model, ``parts/centauri_sentri_hull.py``). Meters: x to starboard, y up, z aft."""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from . import Collision
from .frazi import fitted_box


@dataclass(frozen=True)
class SpanStation:
    """One section of the crescent at ``x``: its leading edge at ``z_le``, its trailing edge at ``z_te``, its belly at ``y_low``
    and its top at ``y_high``. The crescent is a slab bent into an arc across the span, flat fore and aft, so a section across it
    is a rectangle with its two edges thinned: the leading edge a ``lip`` thick lip under a face sloping up to the top ``le_run``
    behind it, the trailing edge ``edge`` thick at the top, the belly sloping up to it from ``te_run`` ahead."""

    x: float
    z_le: float
    z_te: float
    y_low: float
    y_high: float
    lip: float = 0.15
    le_run: float = 0.6
    te_run: float = 0.6
    edge: float = 0.08

    def ring(self) -> np.ndarray:
        """Belly at the leading edge, up the lip and the leading edge's face, along the top, down the trailing edge, back along
        the belly (starboard frame)."""
        x = self.x
        return np.array([(x, self.y_low, self.z_le), (x, self.y_low + self.lip, self.z_le), (x, self.y_high, self.z_le + self.le_run),
                         (x, self.y_high, self.z_te), (x, self.y_high - self.edge, self.z_te), (x, self.y_low, self.z_te - self.te_run)])


def span_boxes(stations: Sequence[SpanStation], runs: Sequence[tuple[int, int]], name: str) -> list[Collision]:
    """Collision boxes round a crescent piece, one a run of stations, each tilted to its run's droop across the span but square
    fore and aft, so seen from ahead or astern they cover the slab's band and no more (the crescent droops along its span, so a
    box turned to its sweep stands far taller than the slab from ahead)."""
    out = []
    for k, (a, b) in enumerate(runs):
        pts = np.concatenate([s.ring() for s in stations[a : b + 1]])
        sa, sb = stations[a], stations[b]
        along = np.array([sb.x - sa.x, 0.5 * (sb.y_low + sb.y_high - sa.y_low - sa.y_high), 0.0])
        along /= np.linalg.norm(along)
        up = np.array([-along[1], along[0], 0.0])
        basis = np.column_stack([along, up, [0.0, 0.0, 1.0]])
        out.append(fitted_box(pts, f"{name}_{k}", basis))
    return out


__all__ = ["SpanStation", "span_boxes"]

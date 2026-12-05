"""Centauri Sentri medium fighter parts (docs/design-references.md, "Centauri Sentri medium fighter"; docs/assets-capital.md,
"Sentri"): the crescent wing in three spans a side, the pod fuselage on its root, the gun barrels and their fairings near the
root, the engines in the root's rear bay, the belly tray under it.

Authored frame of the reference: x to starboard, y up, z aft from the horns' tips (z = 0), metres, x and y on the reference's box
centre. Right-hand parts are built for x > 0 and the asset mirrors them. The Frazi's generic helpers (``parts/frazi.py``) build
the rest.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh, superellipse_ring
from . import Collision, Part
from .frazi import fitted_box, outward
from .narn import LoftSolid
from .starfury import section_loft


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


def span_loft(stations: Sequence[SpanStation], material: Material, name: str) -> Part:
    """A piece of the crescent as one closed loft across the span: hard edges along the edges' breaks, smooth over the arc."""
    rings = [s.ring() for s in stations]
    n = len(rings[0])
    mesh = outward(section_loft(rings, [material] * n, material, creases=list(range(n))))
    return Part(name, mesh)


def span_solid(stations: Sequence[SpanStation]) -> LoftSolid:
    """The burial test of a crescent piece (its sections across the span, in the plane's (y, z))."""
    keep = [stations[0]] + [b for a, b in zip(stations[:-1], stations[1:], strict=True) if b.x > a.x + 1e-6]
    return LoftSolid(0, tuple(s.x for s in keep), tuple(s.ring()[:, [1, 2]] for s in keep))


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


@dataclass(frozen=True)
class OvalStation:
    """A rounded section: centred at ``(x, (y_low + y_high) / 2)``, ``half_width`` across, from ``y_low`` to ``y_high``."""

    z: float
    x: float
    half_width: float
    y_low: float
    y_high: float


OVAL_SEGMENTS = 16
OVAL_EXPONENT = 2.0


def _oval_rings(stations: Sequence[OvalStation]) -> list[np.ndarray]:
    out = []
    for s in stations:
        ring = superellipse_ring(2.0 * s.half_width, s.y_high - s.y_low, OVAL_SEGMENTS, OVAL_EXPONENT)
        out.append(np.column_stack([ring[:, 0] + s.x, ring[:, 1] + 0.5 * (s.y_low + s.y_high), np.full(OVAL_SEGMENTS, s.z)]))
    return out


def oval_loft(stations: Sequence[OvalStation], material: Material, name: str) -> Part:
    """A smooth body through rounded sections along z (the gun fairings)."""
    rings = _oval_rings(stations)
    mesh = outward(section_loft(rings, [material] * OVAL_SEGMENTS, material, creases=[]))
    return Part(name, mesh, collision=[fitted_box(np.concatenate(rings), "")])


def oval_solid(stations: Sequence[OvalStation]) -> LoftSolid:
    """The burial test of an oval loft."""
    return LoftSolid(2, tuple(s.z for s in stations), tuple(r[:, :2] for r in _oval_rings(stations)))


def prism(section: Sequence[tuple[float, float]], z0: float, z1: float, material: Material) -> Mesh:
    """A straight prism along z from ``z0`` to ``z1`` through a convex section given in (x, y)."""
    rings = [np.array([(x, y, z) for x, y in section]) for z in (z0, z1)]
    return outward(section_loft(rings, [material] * len(section), material))


__all__ = ["OvalStation", "SpanStation", "oval_loft", "oval_solid", "prism", "span_boxes", "span_loft", "span_solid"]

"""Minbari Nial heavy fighter parts (docs/design-references.md, "Minbari Nial heavy fighter"; docs/assets-fighters.md, "Nial"):
a hull built round one axis, three-fold like the reference, so every part but the body is laid out in a radial plane through
that axis. A part names its plane by an angle (``theta``, degrees: 90 straight up, -30 down and out to starboard), measures its
distance from the axis as ``rho`` and its offset across the plane as ``tang``, and runs aft along z.

* ``RadialStation`` lofts (``radial_loft``): sections at constant z, a unit ring (``OCTAGON`` for the rails and the fins' rims,
  ``LEAF`` for the leaves, ``ROUND`` for the spindles) scaled to the station's radial depth and half width;
* ``plate``: a flat outline in a radial plane with a thickness across it (the fins, the forked prow's blades, the spikes);
* ``body``: the spindle round the axis itself.

Authored frame of the reference: x to starboard, y up, z aft from the prow's tips (z = 0), metres, x and y on the reference's box
centre; the axis lies ``AXIS_Y`` below it. Right-hand parts are built at ``theta`` -30 (or a starboard angle) and mirrored.
Generic enough for the Minbari's other semi-organic hulls built round an axis.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, lathe
from . import Collision, Part
from .frazi import fitted_box, outward
from .narn import LoftSolid
from .starfury import section_loft

# Unit rings in (tang, radial): the rails' octagon, measured off the reference's sections (corners at 0, 50, 90 and 130 degrees);
# the leaves' gull section, a ridged lens in the middle and thin wings drooping towards the axis; a round spindle.
_OCT_DEG = (0.0, 50.0, 90.0, 130.0, 180.0, 230.0, 270.0, 310.0)
OCTAGON = np.array([(math.cos(math.radians(a)), math.sin(math.radians(a))) for a in _OCT_DEG])
LEAF = np.array([(1.0, -0.52), (0.87, -0.15), (0.4, 0.24), (0.26, 0.7), (0.0, 1.0), (-0.26, 0.7), (-0.4, 0.24), (-0.87, -0.15), (-1.0, -0.52),
                 (-0.87, -0.6), (-0.4, -0.4), (-0.26, -0.77), (0.0, -1.0), (0.26, -0.77), (0.4, -0.4), (0.87, -0.6)])
ROUND = np.array([(math.cos(a), math.sin(a)) for a in np.linspace(0.0, 2.0 * math.pi, 12, endpoint=False)])
TIP_M = 0.005  # a pointed end's section, so its ring never folds to one point


def radial_axes(theta_deg: float) -> tuple[np.ndarray, np.ndarray]:
    """The plane's outward (``rho``) and across (``tang``, a quarter turn anticlockwise seen from ahead) unit vectors in x and y."""
    a = math.radians(theta_deg)
    return np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])


def radial_basis(theta_deg: float) -> np.ndarray:
    """A right-handed basis whose columns are the plane's outward, across and aft directions (for collision boxes)."""
    r, t = radial_axes(theta_deg)
    return np.column_stack([r, t, [0.0, 0.0, 1.0]])


def at(theta_deg: float, rho: np.ndarray | float, tang: np.ndarray | float, z: np.ndarray | float, axis_y: float) -> np.ndarray:
    """Points of a radial plane in the authored frame, ``(n, 3)``."""
    r, t = radial_axes(theta_deg)
    rho, tang, z = np.broadcast_arrays(np.asarray(rho, dtype=float), np.asarray(tang, dtype=float), np.asarray(z, dtype=float))
    p = rho.reshape(-1, 1) * r + tang.reshape(-1, 1) * t
    p[:, 1] += axis_y
    p[:, 2] = z.reshape(-1)
    return p


@dataclass(frozen=True)
class RadialStation:
    """One section of a radial loft at ``z``: from ``rho_lo`` to ``rho_hi`` out from the axis, ``half_t`` either side of the
    plane (``tang`` moves the whole loft across it)."""

    z: float
    rho_lo: float
    rho_hi: float
    half_t: float


def stations(rows: Sequence[tuple[float, float, float, float]]) -> tuple[RadialStation, ...]:
    return tuple(RadialStation(*row) for row in rows)


def radial_rings(rows: Sequence[RadialStation], theta_deg: float, shape: np.ndarray, axis_y: float, tang: float = 0.0) -> list[np.ndarray]:
    """Every station's section as an ``(n, 3)`` ring at its z."""
    out = []
    for s in rows:
        half_r = max(0.5 * (s.rho_hi - s.rho_lo), TIP_M)
        half_t = max(s.half_t, TIP_M)
        mid = 0.5 * (s.rho_lo + s.rho_hi)
        out.append(at(theta_deg, mid + half_r * shape[:, 1], tang + half_t * shape[:, 0], np.full(len(shape), s.z), axis_y))
    return out


def radial_loft(rows: Sequence[RadialStation], theta_deg: float, shape: np.ndarray, material: Material, name: str, axis_y: float,
                tang: float = 0.0, smooth: bool = True) -> tuple[Part, LoftSolid]:
    """A loft through the stations (smooth round the section, or faceted) and its burial test."""
    rings = radial_rings(rows, theta_deg, shape, axis_y, tang)
    n = len(shape)
    mesh = outward(section_loft(rings, [material] * n, material, creases=[] if smooth else None))
    solid = LoftSolid(2, tuple(s.z for s in rows), tuple(r[:, :2] for r in rings))
    return Part(name, mesh), solid


def loft_boxes(rows: Sequence[RadialStation], theta_deg: float, shape: np.ndarray, axis_y: float, runs: Sequence[tuple[int, int]], name: str,
               tang: float = 0.0) -> list[Collision]:
    """Collision boxes round a radial loft, one a run of stations, square to its plane."""
    rings = radial_rings(rows, theta_deg, shape, axis_y, tang)
    basis = radial_basis(theta_deg)
    return [fitted_box(np.concatenate(rings[a : b + 1]), f"{name}_{k}" if name else str(k), basis) for k, (a, b) in enumerate(runs)]


def plate(outline: Sequence[tuple[float, float]], theta_deg: float, thickness: float, material: Material, name: str, axis_y: float,
          tang: float = 0.0, box: str = "") -> Part:
    """A flat plate in a radial plane: ``outline`` as ``(z, rho)`` corners, ``thickness`` across the plane; its collision a box
    (named ``box``) square to the plane."""
    o = np.asarray(outline, dtype=float)
    h = 0.5 * thickness
    rings = [at(theta_deg, o[:, 1], tang + side, o[:, 0], axis_y) for side in (-h, h)]
    mesh = outward(section_loft(rings, [material] * len(o), material, ear_caps=True))
    return Part(name, mesh, collision=[fitted_box(np.concatenate(rings), box, radial_basis(theta_deg))])


def body(profile: Sequence[tuple[float, float]], segments: int, material: Material, name: str, axis_y: float) -> tuple[Part, LoftSolid]:
    """A body of revolution round the axis, ``profile`` as ``(z, radius)`` from its nose; collision boxes round a third of its sections
    each, and its burial test."""
    mesh = lathe(profile, segments, material).translated((0.0, axis_y, 0.0))
    angles = 2.0 * math.pi * np.arange(segments) / segments
    rings = [np.column_stack([r * np.cos(angles), axis_y + r * np.sin(angles)]) for _, r in profile]
    solid = LoftSolid(2, tuple(z for z, _ in profile), tuple(rings))
    rings3 = [np.column_stack([ring, np.full(segments, z)]) for (z, _), ring in zip(profile, rings, strict=True)]
    ends = np.linspace(0, len(profile) - 1, 4).round().astype(int)  # three runs of sections, each sharing its end ring with the next
    boxes = [fitted_box(np.concatenate(rings3[a : b + 1]), str(k)) for k, (a, b) in enumerate(zip(ends[:-1], ends[1:], strict=True))]
    return Part(name, mesh, collision=boxes), solid


__all__ = ["LEAF", "OCTAGON", "ROUND", "RadialStation", "at", "body", "loft_boxes", "plate", "radial_axes", "radial_basis", "radial_loft",
           "radial_rings", "stations"]

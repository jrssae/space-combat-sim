"""Small round shapes for the authored work ships (the construction tender, M10-T55): outlines stood across the hull, bars,
ellipsoids and drums. They came from the Panama's first build (M10-T51), which is now measured off its reference (M10-T97)."""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh, basis_from_z, lathe, rotation_x, rotation_z


def at_z(outline: np.ndarray, z: float) -> np.ndarray:
    """A plane outline (x, y) stood across the hull at ``z``."""
    return np.column_stack([outline, np.full(len(outline), z)])


def bar(a: Sequence[float], b: Sequence[float], radius: float, material: Material, segments: int = 8) -> Mesh:
    """A round bar between two points."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    length = float(np.linalg.norm(b - a))
    tube = lathe([(0.0, 0.0), (0.0, radius), (length, radius), (length, 0.0)], segments, material, creases=(1, 2))
    return tube.transformed(basis_from_z(b - a), a)


def ellipsoid(centre: Sequence[float], radii: Sequence[float], material: Material, roll_deg: float = 0.0, segments: int = 20,
              rings: int = 10) -> Mesh:
    """An ellipsoid with the given half axes along x, y and z, then rolled about z."""
    t = np.linspace(0.0, math.pi, rings + 1)
    ball = lathe([(-math.cos(v), math.sin(v) if 0 < k < rings else 0.0) for k, v in enumerate(t)], segments, material)
    return ball.transformed(rotation_z(math.radians(roll_deg)) @ np.diag(radii), centre)


def drum_y(centre: Sequence[float], radius: float, height: float, material: Material, bevel: float = 0.3, segments: int = 20) -> Mesh:
    """A short drum standing on the y axis, its rims bevelled."""
    h = 0.5 * height
    profile = [(-h, 0.0), (-h, radius - bevel), (-h + bevel, radius), (h - bevel, radius), (h, radius - bevel), (h, 0.0)]
    return lathe(profile, segments, material, creases=(1, 2, 3, 4)).transformed(rotation_x(-0.5 * math.pi), centre)


__all__ = ["at_z", "bar", "drum_y", "ellipsoid"]

"""The planes round the Nial's axis: its hull is three-fold, so each of its arms lies in a radial plane through that axis. A point names
its plane by an angle (``theta``, degrees: 90 straight up, -30 down and out to starboard), its distance from the axis as ``rho``, its
offset across the plane as ``tang``, and its place aft as z. ``plate`` is a flat outline in such a plane with a thickness across it.
Any hull built round an axis can use them."""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material
from . import Part
from .frazi import fitted_box, outward
from .starfury import section_loft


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


def plate(outline: Sequence[tuple[float, float]], theta_deg: float, thickness: float, material: Material, name: str, axis_y: float,
          tang: float = 0.0, box: str = "") -> Part:
    """A flat plate in a radial plane: ``outline`` as ``(z, rho)`` corners, ``thickness`` across the plane; its collision a box
    (named ``box``) square to the plane."""
    o = np.asarray(outline, dtype=float)
    h = 0.5 * thickness
    rings = [at(theta_deg, o[:, 1], tang + side, o[:, 0], axis_y) for side in (-h, h)]
    mesh = outward(section_loft(rings, [material] * len(o), material, ear_caps=True))
    return Part(name, mesh, collision=[fitted_box(np.concatenate(rings), box, radial_basis(theta_deg))])


__all__ = ["at", "plate", "radial_axes", "radial_basis"]

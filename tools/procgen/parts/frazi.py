"""Helpers the faction fighters and small craft share: fitted collision boxes, a retro bell.

Right-hand parts are built for x > 0 and the asset mirrors them.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from . import Collision, Part
from .propulsion import NozzleSpec, nozzle


# --- generic helpers ---------------------------------------------------------------------------------------------------
def outward(mesh: Mesh) -> Mesh:
    """``mesh`` with its faces turned outwards (a closed loft wound either way)."""
    v = mesh.vertices[mesh.faces]
    signed = float(np.einsum("ij,ij->i", v[:, 0], np.cross(v[:, 1], v[:, 2])).sum())
    return mesh if signed >= 0.0 else mesh.flipped()


def yaw_basis(direction: Sequence[float]) -> np.ndarray:
    """A basis whose local z runs along ``direction`` (laid flat in x and z) and whose local y stays up."""
    d = np.array([direction[0], 0.0, direction[1]] if len(direction) == 2 else direction, dtype=float)
    d[1] = 0.0
    z = d / np.linalg.norm(d)
    y = np.array([0.0, 1.0, 0.0])
    return np.column_stack([np.cross(y, z), y, z])


def fitted_box(points: np.ndarray, name: str, basis: np.ndarray | None = None, pad: float = 0.0) -> Collision:
    """The box round ``points`` along ``basis``'s axes (world axes by default), ``pad`` metres bigger on every side."""
    b = np.eye(3) if basis is None else np.asarray(basis, dtype=float)
    local = np.asarray(points, dtype=float).reshape(-1, 3) @ b
    lo, hi = local.min(axis=0) - pad, local.max(axis=0) + pad
    return Collision("box", b @ (0.5 * (lo + hi)), b, size=np.maximum(hi - lo, 0.02), name=name)


def retro_port(radius: float, style: Style) -> Part:
    """A small retro bell facing forward (along -z), its exit at z = 0."""
    spec = NozzleSpec(throat_r=0.55 * radius, exit_r=radius, length=1.4 * radius, wall=0.15 * radius, segments=12, profile_steps=3)
    part = nozzle(spec, style)
    flip = np.diag([1.0, 1.0, -1.0]) @ np.diag([-1.0, 1.0, 1.0])  # turned to face forward, handedness kept
    return part.transformed(flip, (0.0, 0.0, spec.length))


__all__ = ["fitted_box", "outward", "retro_port", "yaw_basis"]

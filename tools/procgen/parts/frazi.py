"""Helpers the faction fighters and small craft share: six-sided lofts, chamfered boxes, fitted collision boxes, a retro bell.

Right-hand parts are built for x > 0 and the asset mirrors them.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh
from ..styles import Style
from . import Collision, Part
from .narn import LoftSolid, painted_loft
from .propulsion import NozzleSpec, nozzle
from .starfury import section_loft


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


# --- six-sided lofts -----------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class HexStation:
    """A six-sided section: the ridge at ``top``, a shoulder at ``(shoulder_x, shoulder_y)``, a chine at ``(chine_x, chine_y)``
    and the keel's corner at ``(keel_x, keel_y)``; port mirrors starboard."""

    z: float
    top: float
    shoulder_x: float
    shoulder_y: float
    chine_x: float
    chine_y: float
    keel_x: float
    keel_y: float

    def ring(self) -> np.ndarray:
        half = [(self.keel_x, self.keel_y), (self.chine_x, self.chine_y), (self.shoulder_x, self.shoulder_y)]
        pts = [*half, (0.0, self.top), *[(-x, y) for x, y in reversed(half)]]
        return np.array([(x, y, self.z) for x, y in pts])


def hex_loft(stations: Sequence[HexStation], paints: Sequence[Sequence[Material]], cap: Material) -> tuple[Mesh, LoftSolid]:
    """A faceted loft through six-sided sections, each segment painted by its row of ``paints`` (one material an edge: keel
    flank, chine flank, shoulder, the two roof faces, ...), and its burial test."""
    rings = [s.ring() for s in stations]
    mesh = outward(painted_loft(rings, paints, cap))
    return mesh, LoftSolid(2, tuple(s.z for s in stations), tuple(r[:, :2] for r in rings))


# --- boxes and nozzles ---------------------------------------------------------------------------------------------------
def chamfered_box(lo: Sequence[float], hi: Sequence[float], chamfer: float, material: Material, cap: Material | None = None) -> Mesh:
    """A box from ``lo`` to ``hi`` along z with its four long edges chamfered (eight-sided sections)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    c = chamfer
    ring = [(x0 + c, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c), (x0, y0 + c)]
    rings = [np.array([(x, y, z) for x, y in ring]) for z in (z0, z1)]
    return outward(section_loft(rings, [material] * len(ring), cap or material))


def retro_port(radius: float, style: Style) -> Part:
    """A small retro bell facing forward (along -z), its exit at z = 0."""
    spec = NozzleSpec(throat_r=0.55 * radius, exit_r=radius, length=1.4 * radius, wall=0.15 * radius, segments=12, profile_steps=3)
    part = nozzle(spec, style)
    flip = np.diag([1.0, 1.0, -1.0]) @ np.diag([-1.0, 1.0, 1.0])  # turned to face forward, handedness kept
    return part.transformed(flip, (0.0, 0.0, spec.length))


__all__ = ["HexStation", "chamfered_box", "fitted_box", "hex_loft", "outward", "retro_port", "yaw_basis"]

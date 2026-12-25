"""What the small ships' bridges and cabins share: a flat wall measured in meters, a beam along a window's crease, and the paint names that
keep the hull out of the pilot's view.

Frame: the eye's position plus Godot axes (-Z forward), meters.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

import numpy as np

from ..core.geometry import Material, Mesh, unit
from .cockpit import _Shell
from .narn_frazi_cockpit import _Panel, _raised


def wall(shell: _Shell, start: Sequence[float], across: Sequence[float], up: Sequence[float], mirrored: bool = True) -> _Panel:
    """A flat wall whose places are given in meters from ``start``, along ``across`` and ``up`` (made unit long)."""
    m, u, v = np.asarray(start, dtype=float), unit(np.asarray(across, dtype=float)), unit(np.asarray(up, dtype=float))
    return _Panel(shell, (m, m + u, m + u + v, m + v), mirrored)


def beam(shell: _Shell, a: Sequence[float], b: Sequence[float], wide: float, deep: float, material: Material, bevel: float = 0.02,
         face: Material | None = None, mirrored: bool = True) -> _Panel:
    """A beam from ``a`` to ``b`` (``mirrored``: on both sides of the cabin), standing ``deep`` off the glass toward the pilot; gives its face, in meters from
    the middle of its foot: along it, then across."""
    p, q = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    along = unit(q - p)
    out = -0.5 * (p + q)
    out = unit(out - along * float(out @ along))
    side = 0.5 * wide * np.cross(along, out)
    _raised(shell.both if mirrored else shell.poly, np.array([p - side, p + side, q + side, q - side]), out, 0.0, deep, bevel, face or material, material)
    return _Panel(shell, [p + deep * out + k for k in (0.0 * along, along, along + unit(side), unit(side))], mirrored)


def cleared(mesh: Mesh, faces: np.ndarray | None = None) -> Mesh:
    """A piece of the hull that reaches into the cabin or stands before its windows, its paints under names of the canopy's: the cockpit view
    leaves these out, and the pilot sees the cabin and the sky, not the hull from inside. ``faces``: only these (one flag each)."""
    paints = tuple(m if "canopy" in m.name else replace(m, name=f"{m.name}_canopy") for m in mesh.materials)
    if faces is None:
        return replace(mesh, materials=paints)
    if not faces.any():
        return mesh
    return replace(mesh, materials=mesh.materials + paints, face_material=mesh.face_material + len(paints) * faces)


__all__ = ["beam", "cleared", "wall"]

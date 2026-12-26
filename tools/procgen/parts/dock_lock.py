"""The shape two docking locks share: a ring of six shallow lobes. A ship's collar and a craft's lock made with it are one size and one
outline, so the two faces close on each other all the way round. An outline of our own."""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh

LOBES = 6
LOBE_DEPTH = 0.035  # how far a lobe stands out over the mean radius, as a share of it
RADIUS_M = 1.3  # the mean radius of a lock's face
SIDES = 48


def lobed(radius_m: float, sides: int = SIDES) -> np.ndarray:
    """The outline at a mean radius, (sides + 1, 2), closed: its first and last points are one."""
    turn = np.linspace(0.0, 2.0 * np.pi, sides + 1)
    turn[-1] = 0.0
    r = radius_m * (1.0 + LOBE_DEPTH * np.cos(LOBES * turn))
    return np.column_stack([r * np.cos(turn), r * np.sin(turn)])


def turned(profile: Sequence[tuple[float, float]], at: Sequence[float], sides: int = SIDES) -> np.ndarray:
    """The triangles between rings of the outline round the y axis at ``at``: ``profile`` holds (mean radius, height) from ring to ring."""
    x, y, z = at
    rings = []
    for radius, up in profile:
        flat = lobed(radius, sides)
        rings.append(np.column_stack([x + flat[:, 0], np.full(len(flat), y + up), z + flat[:, 1]]))
    a, b = np.array(rings[:-1]), np.array(rings[1:])
    tris = np.concatenate([np.stack([a[:, :-1], b[:, :-1], b[:, 1:]], axis=2).reshape(-1, 3, 3), np.stack([a[:, :-1], b[:, 1:], a[:, 1:]], axis=2).reshape(-1, 3, 3)])
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    return tris[area > 1e-6]


def ring_mesh(profile: Sequence[tuple[float, float]], at: Sequence[float], material: Material, sides: int = SIDES) -> Mesh:
    """The same rings as one mesh, its faces to the outside of a profile that runs outward from a face that looks up."""
    tris = turned(profile, at, sides)[:, ::-1]
    corners = tris.reshape(-1, 3)
    _, first, faces = np.unique(np.round(corners / 1e-4).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    return Mesh(corners[first], faces.reshape(-1, 3), np.zeros(len(tris), dtype=int), (material,))


__all__ = ["LOBES", "LOBE_DEPTH", "RADIUS_M", "SIDES", "lobed", "ring_mesh", "turned"]

"""What the Omega's guns are drawn from: turned barrels, extruded blocks and the paints they wear, for the bow's housings
(``ea_omega_pods.py``) and the twelve turrets (``ea_omega_guns.py``). A piece is its triangles, facing outward, and a paint role.

The guns wear plain paints (``casing``, ``casing_dark``, ``bore``): the dark band the hull's plates have along every edge is three
meters wide, and would paint parts this small nearly black.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core import shell_close
from ..core.geometry import Mesh
from ..styles import Style
from . import ea_omega as om
from . import ea_omega_loft as loft

Piece = tuple[np.ndarray, str]
Point = Sequence[float]
AXES = {"x": (1, 2, 0), "y": (2, 0, 1), "z": (0, 1, 2)}  # an axis: the two across it (right-handed) and itself


def turned(centre: Point, axis: str, profile: Sequence[tuple[float, float, str]], sides: int) -> list[Piece]:
    """A round body about ``axis`` through ``centre``: ``profile`` gives each ring's place along the axis (absolute), its radius, and
    the paint of the band from it to the next ring. The outside runs toward +axis, so a barrel whose muzzle looks toward -axis goes
    from the bottom of its bore out over the lip and back along the outside. Bands of one paint are one piece."""
    u, v, w = AXES[axis]
    turn = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    rings = np.zeros((len(profile), sides, 3))
    for k, (at, radius, _) in enumerate(profile):
        rings[k, :, u] = centre[u] + radius * np.cos(turn)
        rings[k, :, v] = centre[v] + radius * np.sin(turn)
        rings[k, :, w] = at
    out: dict[str, list[np.ndarray]] = {}
    nxt = (np.arange(sides) + 1) % sides
    for k, (_, radius, role) in enumerate(profile[:-1]):
        a, b, c, d = rings[k], rings[k][nxt], rings[k + 1][nxt], rings[k + 1]
        tris = [] if radius <= 0.0 else [np.stack([a, b, c], 1)]
        if profile[k + 1][1] > 0.0:
            tris.append(np.stack([a, c, d], 1))
        out.setdefault(role, []).extend(tris)
    return [(np.concatenate(t), role) for role, t in out.items()]


def solid(points: Sequence[Point], role: str) -> Piece:
    """The convex block with these corners (every one of them: an inward corner would leave the block open)."""
    return loft.hull_triangles(np.asarray(points, dtype=float)), role


def block(lo: Point, hi: Point, role: str) -> Piece:
    """A box between two corners."""
    return loft.piece_triangles(np.asarray(lo, dtype=float), np.asarray(hi, dtype=float), 0), role


def slab(outline: Sequence[tuple[float, float]], axis: str, span: tuple[float, float], role: str) -> Piece:
    """A convex outline drawn out along ``axis``: its points are (x, z) for ``y`` and (y, z) for ``x``."""
    across = {"x": (1, 2, 0), "y": (0, 2, 1)}[axis]
    points = np.zeros((2 * len(outline), 3))
    points[:, across[0]] = [p[0] for p in outline] * 2
    points[:, across[1]] = [p[1] for p in outline] * 2
    points[:, across[2]] = [span[0]] * len(outline) + [span[1]] * len(outline)
    return solid(points, role)


def loft_block(rings: Sequence[Sequence[Point]], role: str) -> Piece:
    """A block through outlines of as many corners each, one above the other, closed at both ends. They may have inward corners."""
    r = np.asarray(rings, dtype=float)
    a, b = r[:-1], r[1:]
    a2, b2 = np.roll(a, -1, axis=1), np.roll(b, -1, axis=1)
    sides = np.concatenate([np.stack([a, a2, b2], 2).reshape(-1, 3, 3), np.stack([a, b2, b], 2).reshape(-1, 3, 3)])
    tris = shell_close.closed(sides, 1e-3)
    volume = (np.cross(tris[:, 0], tris[:, 1]) * tris[:, 2]).sum()
    return (tris if volume > 0.0 else tris[:, ::-1]), role


def mesh(pieces: Sequence[Piece], s: Style) -> Mesh:
    """The pieces as one painted mesh, one chart a piece."""
    tags = np.concatenate([np.full(len(t), k) for k, (t, _) in enumerate(pieces)])
    return om._mesh(np.concatenate([t for t, _ in pieces]), om.PLAIN, s, {k: role for k, (_, role) in enumerate(pieces)}, tags, charts=tags)


__all__ = ["Piece", "block", "loft_block", "mesh", "slab", "solid", "turned"]

"""Finding the sunken panes of a print model's windows, so that they can be lit on their own: steep flanks part each pane from the wall round
it, so it is a piece by itself among the faces that meet flatter than some angle."""

from __future__ import annotations

import numpy as np

from ..core.far_mesh import components
from .centauri_primus_hull import _flat

BEND_DEG = 35.0  # faces that meet flatter than this are of one piece


def pieces(shell: np.ndarray, bend_deg: float = BEND_DEG) -> np.ndarray:
    """Which smooth piece each face of a shell, (n, 3, 3), is of."""
    n = _flat(shell)
    corner = np.unique(np.round(shell.reshape(-1, 3), 3), axis=0, return_inverse=True)[1].reshape(-1, 3)
    edges = np.sort(corner[:, [[0, 1], [1, 2], [2, 0]]].reshape(-1, 2), axis=1)
    order = np.lexsort(edges.T)
    same = np.flatnonzero((edges[order[1:]] == edges[order[:-1]]).all(axis=1))
    pair = np.stack([order[same], order[same + 1]], axis=1) // 3
    pair = pair[(n[pair[:, 0]] * n[pair[:, 1]]).sum(axis=1) > np.cos(np.radians(bend_deg))]
    return np.unique(components(pair[:, [0, 1, 1]], len(shell)), return_inverse=True)[1]


def outward(shell: np.ndarray, piece: np.ndarray, middle_y: float) -> tuple[np.ndarray, np.ndarray]:
    """How far each piece looks away from the line along the ship at that height, -1 to 1, and its area."""
    area = 0.5 * np.linalg.norm(np.cross(shell[:, 1] - shell[:, 0], shell[:, 2] - shell[:, 0]), axis=1)
    out = shell.mean(axis=1) - (0.0, middle_y, 0.0)
    out[:, 2] = 0.0
    way = (out * _flat(shell)).sum(axis=1) / np.linalg.norm(out, axis=1)
    size = np.maximum(np.bincount(piece, area), 1e-9)
    return np.bincount(piece, area * way) / size, size


__all__ = ["BEND_DEG", "outward", "pieces"]

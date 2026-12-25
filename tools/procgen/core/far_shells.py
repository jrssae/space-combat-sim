"""The far mesh of a hull made of plain closed parts in an open lattice: its own shells, welded, instead of a skin drawn round them
(``far_mesh.FarCare.own_shells``)."""
from __future__ import annotations

import numpy as np

WELD_DIGITS = 3  # corners this many decimals of a meter alike are one


def welded(corners: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The triangles of ``corners`` as ``(vertices, faces)`` with shared corners, those that weld to a line or point left out."""
    vertices, faces = np.unique(np.round(corners.reshape(-1, 3), WELD_DIGITS), axis=0, return_inverse=True)
    faces = faces.reshape(-1, 3)
    return vertices, faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]

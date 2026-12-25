"""The Shadow fighter's and scout's source models as closed, mirrored, rounded shells (docs/third-party.md, "Reference-derived
data"; the ships are ``assets/shadow_fighter.py`` and ``assets/shadow_scout.py``).

Both are light print models of one closed shell, mirrored in x. :func:`half` reads the starboard half, cut clean along the middle
plane; :func:`whole` joins it with its mirror; :func:`skin` thins a rounded shell to its budget, the half alone, so that the
two sides stay each other's mirror to the last face.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.decimate import decimate
from .centauri_primus_source import missing as _missing

SOURCE = REPO_ROOT / "assets" / "source"
WELD_M = 1e-3
PLANE_M = 1e-3  # a corner this near the middle plane lies on it


def missing(path: Path) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


def read(path: Path, mapping: tuple[str, str, str], length_m: float) -> np.ndarray:
    """The model as downloaded, in the ship's frame (x starboard, y up from the box's middle, z aft from the foremost point)."""
    if reason := missing(path):
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = refview.read_stl(path)
    return refview.to_ship_frame(tris, refview.file_rotation(*mapping), length_m)[0]


def half(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The starboard half as points and faces: faces across the middle plane are cut along it."""
    points, faces = stl_clean.welded(tris, WELD_M)
    points = points.copy()
    points[np.abs(points[:, 0]) < PLANE_M, 0] = 0.0
    out = []
    for corners in points[faces]:
        ring = []
        for k in range(3):
            a, b = corners[k], corners[(k + 1) % 3]
            if a[0] >= 0.0:
                ring.append(a)
            if a[0] * b[0] < 0.0:
                low, high = (a, b) if tuple(a) < tuple(b) else (b, a)  # the same point from both faces of the edge
                at = low + (high - low) * (low[0] / (low[0] - high[0]))
                ring.append(np.array([0.0, at[1], at[2]]))
        if len(ring) >= 3 and max(p[0] for p in ring) > 0.0:
            out += [np.stack([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]
    return stl_clean.welded(np.array(out), WELD_M)


def whole(points: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The half (its points first, in their order) and its mirror as one closed shell."""
    off = np.flatnonzero(points[:, 0] > 0.0)
    other = np.arange(len(points))
    other[off] = len(points) + np.arange(len(off))
    return np.concatenate([points, points[off] * [-1.0, 1.0, 1.0]]), np.concatenate([faces, other[faces][:, [0, 2, 1]]])


def skin(points: np.ndarray, faces: np.ndarray, triangles: int, held: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """A mirrored shell thinned to about ``triangles`` faces, as its starboard half (points on the middle plane have x 0).
    ``held`` are vertices that stay (a spine's point)."""
    points = points.copy()
    points[np.abs(points[:, 0]) < PLANE_M, 0] = 0.0
    mine = np.all(points[faces][:, :, 0] >= 0.0, axis=1)
    used, local = np.unique(faces[mine], return_inverse=True)
    keep = None if held is None else np.flatnonzero(np.isin(used, held))
    return decimate(points[used], local.reshape(-1, 3), triangles // 2, keep)


def smooth_normals(points: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Each vertex's normal, the angle-weighted mean of the faces round it."""
    tri = points[faces]
    flat = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    flat /= np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-15)
    out = np.zeros_like(points)
    for k in range(3):
        a, b = tri[:, (k + 1) % 3] - tri[:, k], tri[:, (k + 2) % 3] - tri[:, k]
        cos = np.einsum("ij,ij->i", a, b) / np.maximum(np.linalg.norm(a, axis=1) * np.linalg.norm(b, axis=1), 1e-15)
        np.add.at(out, faces[:, k], flat * np.arccos(np.clip(cos, -1.0, 1.0))[:, None])
    return out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-15)


__all__ = ["PLANE_M", "SOURCE", "half", "missing", "read", "skin", "smooth_normals", "whole"]

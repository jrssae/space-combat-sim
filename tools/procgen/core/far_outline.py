"""How well a far mesh keeps its hull's outline: both drawn from above, the side and the front, and their pixel coverage compared."""

from __future__ import annotations

import math

import numpy as np

from .silhouette import _fill

OUTLINE_SUPERSAMPLE = 4


def coverage(vertices: np.ndarray, faces: np.ndarray, axes: tuple[int, int], lo: np.ndarray, px: float, size: tuple[int, int]) -> np.ndarray:
    """How much of each pixel the mesh covers seen along the third axis, from a raster ``OUTLINE_SUPERSAMPLE`` times finer (as an
    anti-aliased view shows it)."""
    k = OUTLINE_SUPERSAMPLE
    image = np.zeros((k * max(size), k * max(size)), dtype=bool)
    t = (vertices[:, list(axes)] - lo) / (px / k)
    tri = t[np.asarray(faces, dtype=np.int64)]
    twice = (tri[:, 1, 0] - tri[:, 0, 0]) * (tri[:, 2, 1] - tri[:, 0, 1]) - (tri[:, 1, 1] - tri[:, 0, 1]) * (tri[:, 2, 0] - tri[:, 0, 0])
    tri = tri[np.abs(twice) > 1e-12]
    for start in range(0, len(tri), 20000):
        _fill(image, tri[start:start + 20000])
    n = max(size)
    return image.reshape(n, k, n, k).mean(axis=(1, 3))


VIEWS = {"top": (0, 2), "side": (1, 2), "front": (0, 1)}


def outline_iou(full: tuple[np.ndarray, np.ndarray], far: tuple[np.ndarray, np.ndarray], res: int) -> dict[str, float]:
    """How well the far mesh's outline matches the full one's in the top, side and front views: the IoU of their pixel coverage
    on a view whose longest side is ``res`` pixels."""
    v_full, f_full = full
    lo = np.minimum(v_full.min(axis=0), far[0].min(axis=0))
    hi = np.maximum(v_full.max(axis=0), far[0].max(axis=0))
    px = float((hi - lo).max()) * 1.02 / res
    out = {}
    for name, axes in VIEWS.items():
        size = (int(math.ceil((hi[axes[0]] - lo[axes[0]]) / px)) + 2, int(math.ceil((hi[axes[1]] - lo[axes[1]]) / px)) + 2)
        a = coverage(v_full, f_full, axes, lo[list(axes)], px, size)
        b = coverage(far[0], far[1], axes, lo[list(axes)], px, size)
        union = float(np.maximum(a, b).sum())
        out[name] = round(float(np.minimum(a, b).sum()) / union, 4) if union else 1.0
    return out


__all__ = ["VIEWS", "coverage", "outline_iou"]

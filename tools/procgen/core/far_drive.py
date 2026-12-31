"""Which faces of a far mesh go on the ``drive`` surface, which the game dims with the thrust (docs/assets-capital/engine-light.md)."""

from __future__ import annotations

import numpy as np

DRIVE_LIT = 1.0 / 255.0  # a texel with this much of a drive's light in it (linear) puts its face on the drive's surface
SPOTS = np.array([[1 / 3, 1 / 3, 1 / 3], [1, 0, 0], [0, 1, 0], [0, 0, 1], [0.5, 0.5, 0], [0, 0.5, 0.5], [0.5, 0, 0.5]])  # where a face is looked at: middle, corners, edges


def drive_faces(faces: np.ndarray, uv01: np.ndarray, texels: np.ndarray, texel_face: np.ndarray, light: np.ndarray, atlas_px: int) -> np.ndarray:
    """Which of the skin's ``faces`` (their atlas places ``uv01``) show a drive's ``light`` (RGB, linear, of each of ``texels``): those that own a
    lit texel (``texel_face``: each texel's face), those round them, into which the maps' coarser levels blur it, and those that show a lit
    texel of another face. A texel has one owner, so a face smaller than a texel often owns none and shows what lies next to it in the atlas."""
    glows = light.max(axis=1) > DRIVE_LIT
    lit = np.zeros(len(faces), dtype=bool)
    lit[texel_face[glows]] = True
    image = np.zeros(atlas_px * atlas_px, dtype=bool)
    image[texels[glows]] = True
    parts = uv01[:, None] * SPOTS[None, :, :, None]  # added one by one: the same bits on every machine
    at = np.clip(((parts[:, :, 0] + parts[:, :, 1] + parts[:, :, 2]) * atlas_px).astype(np.int64), 0, atlas_px - 1)
    shows = image[at[..., 1] * atlas_px + at[..., 0]].any(axis=1)
    return np.isin(faces, faces[lit]).any(axis=1) | shows


__all__ = ["DRIVE_LIT", "drive_faces"]

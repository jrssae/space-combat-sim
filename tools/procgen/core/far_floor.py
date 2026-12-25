"""How closely a far mesh must match its hull (Q145): an outline floor that follows the swap, and a large-shapes check.

The further out a far mesh swaps in, the fewer pixels the hull covers there, so the less its outline must match: detail may go.
The floor follows the hull's length in pixels at the swap, the raster the generator compares outlines on (``outline_px``).

* **Outline floor.** ``OUTLINE_MIN`` (0.95) for a swap where the hull is ``FLOOR_NEAR_PX`` (320) pixels long or more, 0.15 lower
  for each tenfold fewer pixels, down to ``FLOOR_LOWEST`` (0.80) at ``FLOOR_FAR_PX`` (32, the smallest raster ``outline_px``
  gives). Today every hull swaps at ``FAR_FROM_LENGTHS`` (7.9) lengths, about 195 pixels long: a floor of 0.918.
* **Large shapes.** Whatever the floor, the big parts hold: on a coarse view (``SHAPE_PX`` along the longest side, where a wing,
  ring, arm or drum is still a few pixels) the far mesh covers at least ``SHAPE_MIN`` of the hull's silhouette in the top, side
  and front views. Only what the far mesh misses counts here, not the skin's outward slack (the outline floor weighs that), so
  the bar can stay high: a far mesh that loses a nacelle or a drum fails it (the Skylark without one nacelle: 0.74).
"""

from __future__ import annotations

import math
from collections.abc import Mapping
from pathlib import Path
from typing import Any

import numpy as np

from .far_mesh import OUTLINE_MIN, outline_px, read_piece
from .far_outline import VIEWS, coverage
from .glb import read_glb

FLOOR_NEAR_PX = 320  # a hull this many pixels long at the swap or more keeps the generator's own aim
FLOOR_FAR_PX = 32  # ... and this few or fewer only its rough outline
FLOOR_LOWEST = 0.80
SHAPE_PX = 48  # the large-shapes view, a little over a metre a pixel on the 60 m Skylark
SHAPE_MIN = 0.95  # the hulls cover 0.975 (the Skylark) to 0.9996 of their silhouette at 48 px


def outline_floor(length_m: float, from_m: float) -> float:
    """The outline IoU a far mesh must keep in every view when a hull ``length_m`` long swaps to it at ``from_m``."""
    px = outline_px(length_m, from_m)
    share = math.log10(px / FLOOR_FAR_PX) / math.log10(FLOOR_NEAR_PX / FLOOR_FAR_PX)
    return round(FLOOR_LOWEST + (OUTLINE_MIN - FLOOR_LOWEST) * min(1.0, max(0.0, share)), 4)


def full_shape(out_dir: Path, entry: Mapping[str, Any]) -> tuple[np.ndarray, np.ndarray]:
    """The triangles of the piece whose mesh section is ``entry`` (its bay halls too), as ``build_far`` reads them."""
    surfaces = list(entry["surfaces"])
    corners = read_piece(Path(out_dir) / str(entry["file"]), surfaces)[0]
    if entry.get("interior_file"):
        corners = np.concatenate([corners, read_piece(Path(out_dir) / str(entry["interior_file"]), surfaces)[0]])
    return corners.reshape(-1, 3), np.arange(len(corners) * 3).reshape(-1, 3)


def far_shape(out_dir: Path, lod: Mapping[str, Any]) -> tuple[np.ndarray, np.ndarray]:
    """The triangles of the far mesh ``lod`` lists."""
    primitives = read_glb(Path(out_dir) / str(lod["file"])).primitives
    corners = np.concatenate([np.asarray(p.positions, dtype=np.float64)[np.asarray(p.indices, dtype=np.int64)] for p in primitives])
    return corners, np.arange(len(corners)).reshape(-1, 3)


def shape_cover(full: tuple[np.ndarray, np.ndarray], far: tuple[np.ndarray, np.ndarray], res: int = SHAPE_PX) -> dict[str, float]:
    """The large-shapes match: the share of ``full``'s silhouette that ``far`` covers in each view, on a view whose longest side
    is ``res`` pixels (pixel coverage as ``outline_iou`` takes it)."""
    v_full, f_full = full
    lo = np.minimum(v_full.min(axis=0), far[0].min(axis=0))
    hi = np.maximum(v_full.max(axis=0), far[0].max(axis=0))
    px = float((hi - lo).max()) * 1.02 / res
    out = {}
    for name, axes in VIEWS.items():
        size = (int(math.ceil((hi[axes[0]] - lo[axes[0]]) / px)) + 2, int(math.ceil((hi[axes[1]] - lo[axes[1]]) / px)) + 2)
        a = coverage(v_full, f_full, axes, lo[list(axes)], px, size)
        b = coverage(far[0], far[1], axes, lo[list(axes)], px, size)
        total = float(a.sum())
        out[name] = round(float(np.minimum(a, b).sum()) / total, 4) if total else 1.0
    return out


def far_failures(out_dir: Path, entry: Mapping[str, Any], length_m: float) -> list[str]:
    """What the far meshes of the piece ``entry`` (a mesh section with its ``lods``, files under ``out_dir``) on a hull ``length_m``
    long miss, each level by itself: an outline under the floor for its swap, or a large shape lost. Empty when all hold."""
    full = full_shape(out_dir, entry)
    out = []
    for lod in entry["lods"]:
        level = f"{lod['file']}: " if len(entry["lods"]) > 1 else ""
        floor = outline_floor(length_m, float(lod["from_m"]))
        out += [f"{level}outline {view} {iou} < {floor}" for view, iou in lod["outline_iou"].items() if iou < floor]
        shapes = shape_cover(full, far_shape(out_dir, lod))
        out += [f"{level}large shapes {view} {share} < {SHAPE_MIN}" for view, share in shapes.items() if share < SHAPE_MIN]
    return out


__all__ = ["FLOOR_FAR_PX", "FLOOR_LOWEST", "FLOOR_NEAR_PX", "SHAPE_MIN", "SHAPE_PX", "far_failures", "far_shape", "full_shape",
           "outline_floor", "shape_cover"]

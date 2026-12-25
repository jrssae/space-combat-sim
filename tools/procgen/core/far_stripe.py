"""The wing's color on a far mesh: where the hull's livery stripe lies (its albedo's alpha), baked into the far albedo's alpha, so a wing
recolors it from afar as it does up close (``livery.stripe_paint``; ``core/far_mesh.py``)."""
from __future__ import annotations

from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from .image import read_png

STRIPE_MASK = "stripe"  # the bake's name for the share of a texel under the coats a wing's livery recolors


def striped(entry: Mapping[str, Any]) -> bool:
    """Whether the piece whose textured-mesh section is ``entry`` has a stripe."""
    return "stripe_paint" in entry.get("livery", {})


def share(uv: np.ndarray, surface: np.ndarray, files: Sequence[Mapping[str, str]], out_dir: Path) -> np.ndarray:
    """How far each sample lies under the coats a wing's livery recolors: the albedo's alpha there, as three equal columns like a map."""
    out = np.zeros((len(uv), 3))
    for k, names in enumerate(files):
        mine = surface == k
        image = read_png(out_dir / names["albedo"]) if mine.any() else None
        if image is not None and image.ndim == 3 and image.shape[2] == 4:
            at = np.clip((uv[mine][:, ::-1] * image.shape[:2]).astype(np.int64), 0, np.array(image.shape[:2]) - 1)  # row, column
            out[mine] = image[at[:, 0], at[:, 1], 3][:, None] / 255.0
    return out


def with_mask(albedo: np.ndarray, texels: np.ndarray, baked: np.ndarray) -> np.ndarray:
    """``albedo`` with the ``baked`` shares of its ``texels`` as its alpha."""
    mask = np.zeros(albedo.shape[0] * albedo.shape[1], dtype=np.uint8)
    mask[texels] = np.clip(np.rint(baked[:, 0] * 255.0), 0, 255).astype(np.uint8)
    return np.dstack([albedo, mask.reshape(albedo.shape[:2])])


def livery(entry: Mapping[str, Any]) -> dict[str, Any]:
    """The far mesh's own ``livery``: the wing's color is seen from afar too, its number is not."""
    return {key: entry["livery"][key] for key in ("hull_paint", "stripe_paint")}

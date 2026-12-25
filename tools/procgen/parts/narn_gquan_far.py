"""``narn_gquan``'s far mesh: what ``core/far_mesh.py`` is given to cut it from, and how dull its paint is.

The nine barrels of a wingtip pod, a fifth of a pixel wide where the far mesh takes over, would run together into one white wedge, so they
are left out. The open trenches' pipes become a few flat faces, which would flash like mirrors where the pipes only glint, so the far mesh's
bright metal is painted as dull gray.
"""

from __future__ import annotations

from pathlib import Path
from typing import Any

import numpy as np

from ..core import far_mesh
from ..core.color import linear_to_srgb, srgb_to_linear
from ..core.image import read_png, write_png

BARRELS_OUT_M, BARRELS_Z = 335.0, (555.0, 644.5)  # how far out from the middle, and from where to where behind the bow (the pods' noses)
ROUGHNESS, METALLIC = 0.65, 0.35  # at least and at most
MIRRORED = 0.2  # how much of its own color bare metal still shows, on average, with little but dark space to mirror


def prepare(planes: tuple[float, ...]) -> Any:
    """The far mesh's ``prepare``: its samples without the barrels and without the walls that hide the joints at ``planes`` (z behind the bow)."""

    def kept(corners: np.ndarray, samples: far_mesh.Samples, _cell_m: float) -> far_mesh.Samples:
        z = samples.position[:, 2] - corners[..., 2].min()
        gone = (np.abs(samples.position[:, 0]) > BARRELS_OUT_M) & (z > BARRELS_Z[0]) & (z < BARRELS_Z[1])
        for plane in planes:
            gone |= (np.abs(z - plane) < 0.05) & (np.abs(samples.normal[:, 2]) > 0.99)
        return samples.where(~gone)

    return kept


def matte(out_dir: Path, mesh: dict[str, Any]) -> None:
    """Holds the far mesh's paint at :data:`ROUGHNESS` and :data:`METALLIC`. Paint that loses metal scatters more light, so it is darkened to
    look as bright as the metal did; ``mesh`` (the piece's section of the manifest) gets the new mean color."""
    for lod in mesh["lods"]:
        for surface in lod["surfaces"]:
            orm, albedo = (read_png(Path(out_dir) / surface[k]).copy() for k in ("orm", "albedo"))
            linear = srgb_to_linear(albedo[..., :3] / 255.0)
            was = orm[..., 2] / 255.0
            now = np.minimum(was, METALLIC)
            darker = np.where(was > now, np.minimum(1.0, (1.0 - was + MIRRORED) / (1.0 - now)), 1.0)
            before = linear.reshape(-1, 3).mean(axis=0)
            linear *= darker[..., None]
            lod["mean_albedo"] = [round(float(c), 6) for c in np.array(lod["mean_albedo"]) * linear.reshape(-1, 3).mean(axis=0) / before]
            albedo[..., :3] = np.round(linear_to_srgb(linear) * 255.0)
            orm[..., 1] = np.maximum(orm[..., 1], round(255 * ROUGHNESS))
            orm[..., 2] = np.round(now * 255.0)
            write_png(Path(out_dir) / surface["orm"], orm)
            write_png(Path(out_dir) / surface["albedo"], albedo)


__all__ = ["BARRELS_OUT_M", "BARRELS_Z", "METALLIC", "MIRRORED", "ROUGHNESS", "matte", "prepare"]

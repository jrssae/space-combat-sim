"""What the Vorlons' ships share in how they are built (``assets/vorlon_destroyer.py``, ``assets/vorlon_heavy_cruiser.py``): faces of a source
model with their paint, a run of collision hulls along a part, the emitters whose beams meet between the claws' tips, and far meshes
without a wet gloss.
"""

from __future__ import annotations

import json
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import write_manifest
from ..styles.vorlon_ship import FAR_MATTE
from . import capital as cp
from .centauri_vorchan_hull import clipped

AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
SWING_DEG = 180.0  # the main beam goes any way its own hull leaves free; the game looks for the hull along each line
HULL_POINTS = 24


def roles(tris: np.ndarray, role: str) -> np.ndarray:
    return np.full(len(tris), role, dtype=object)


def normals(tris: np.ndarray) -> np.ndarray:
    return np.cross(tris[:, 1, :3] - tris[:, 0, :3], tris[:, 2, :3] - tris[:, 0, :3])


def run_hulls(name: str, tris: np.ndarray, cuts: Sequence[float], axis: int = 2, points: int = HULL_POINTS) -> list[col.Shape]:
    """A convex hull round the faces' share between each two cuts along ``axis``."""
    out = []
    for k, (lo, hi) in enumerate(zip(cuts, cuts[1:], strict=False)):
        share = clipped(clipped(tris, axis, lo, True), axis, hi, False)
        if len(share):
            out.append(col.hull(f"{name}_{k}", np.unique(np.round(share.reshape(-1, 3), 3), axis=0), points, strict=False))
    return out


def emitter(where: str, at: Sequence[float], meeting: Sequence[float]) -> cp.Hardpoint:
    """The tip a green beam starts from, looking at the point where the beams meet."""
    return cp.Hardpoint(f"emitter_{where}", cp.EMITTER, tuple(at), tuple(np.asarray(meeting) - np.asarray(at)), AHEAD)


def main_beam(meeting: Sequence[float], weapon: str) -> cp.Hardpoint:
    """The beam that goes on from there."""
    return cp.Hardpoint("main_beam", cp.BEAM, tuple(meeting), AHEAD, UP, {"weapon": weapon, "arc_deg": SWING_DEG, "aperture_m": 0.0})


def finished(out: AssetOutputs, ctx: BuildContext, chase_anchor: Sequence[float]) -> AssetOutputs:
    """The built ship with its own place for the chase camera, and its far meshes dull."""
    path = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(path.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = list(chase_anchor)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    _dull_far_meshes(out.manifest)
    write_manifest(Path(ctx.out_dir), out.manifest)
    return out


def _dull_far_meshes(node: object) -> None:
    """Takes the gloss off every far mesh the manifest names, on the hull and every other piece."""
    if isinstance(node, dict):
        if "from_m" in node:
            for surface in node.get("surfaces", ()):
                if "sheen" in surface:
                    surface["matte"] = FAR_MATTE
        for value in node.values():
            _dull_far_meshes(value)
    elif isinstance(node, list):
        for value in node:
            _dull_far_meshes(value)


__all__ = ["AHEAD", "HULL_POINTS", "SWING_DEG", "UP", "emitter", "finished", "main_beam", "normals", "roles", "run_hulls"]

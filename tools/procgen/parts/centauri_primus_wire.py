"""The Centauri Primus's wire mesh (``core/wire_mesh.py``): the hull, prongs, wings, fins, engines and tail of the source model, and
none of the plates, pipes and pads between them, which at the HUD's size are a tangle. The docking bay is a plain box, and the two rods at
each prong's tip one spike, thick enough to draw as a line that size."""

from __future__ import annotations

import numpy as np

from ..core import outline_mesh as om
from ..core.decimate import decimate
from . import centauri_primus_source as source

# The shells drawn and the most triangles each keeps (0: as the model has it). Only round parts are thinned: a flat one would fold.
PARTS = {"body": 0, "spike": 0, "prong": 160, "wing_inner": 0, "wing_outer": 0, "stern": 0, "fin": 160, "engine_inner": 0, "engine_outer": 0}
BAY, TIP_ROD = "bay", "prong_rod"
TIP_HALF_M = (2.0, 9.0)  # a prong's spike: half its width at the point and where it leaves the prong
WELD_M = 0.01
LEAST_M = 60.0  # a loose part of a shell narrower than this is left out
_BLOCK = np.array([(0, 1, 3), (0, 3, 2), (4, 6, 7), (4, 7, 5), (0, 4, 5), (0, 5, 1), (2, 3, 7), (2, 7, 6), (0, 2, 6), (0, 6, 4), (1, 5, 7), (1, 7, 3)])


def _block(lo: np.ndarray, hi: np.ndarray, fore: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """The box from ``lo`` to ``hi``, its fore end ``fore`` times as wide and high."""
    mid = 0.5 * (lo + hi)
    v = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])], dtype=float)
    ahead = v[:, 2] == lo[2]
    v[ahead, :2] = mid[:2] + (v[ahead, :2] - mid[:2]) * fore
    return v, _BLOCK


def _blocks(entries: list[dict]) -> list[tuple[np.ndarray, np.ndarray]]:
    """The docking bay's box and each prong's spike."""
    bay = np.array(next(e["box"] for e in entries if e["name"] == BAY))
    out = [_block(bay[:3], bay[3:])]
    point, root = TIP_HALF_M
    for side in (1.0, -1.0):
        rods = np.array([e["box"] for e in entries if e["name"] == TIP_ROD and side * e["box"][0] > 0.0])
        lo, hi = rods[:, :3].min(axis=0), rods[:, 3:].max(axis=0)
        mid = 0.5 * (lo + hi)
        out.append(_block(np.array([mid[0] - root, mid[1] - root, lo[2]]), np.array([mid[0] + root, mid[1] + root, hi[2]]), point / root))
    return out


def mesh() -> tuple[np.ndarray, np.ndarray]:
    """``(vertices, faces)`` in the ship's frame."""
    tris, labels = source.reference()
    entries = source.entries()
    parts = _blocks(entries)
    for entry in entries:
        if entry["name"] not in PARTS:
            continue
        own = tris[labels == entry["id"]].reshape(-1, 3)
        v, f = om.weld(own, np.arange(len(own)).reshape(-1, 3), WELD_M)
        v, f = om.compact(v, om.big_parts(v, f, LEAST_M))
        keep = PARTS[entry["name"]]
        parts.append(om.compact(*decimate(v, f, keep)) if keep and len(f) > keep else (v, f))
    starts = np.cumsum([0, *(len(v) for v, _ in parts)])
    return np.concatenate([v for v, _ in parts]), np.concatenate([f + at for (_, f), at in zip(parts, starts, strict=False)])


__all__ = ["PARTS", "mesh"]

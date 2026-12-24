"""How open to the sky a spot of the Minbari Sharlin's hull lies, for its dark hollows (``parts/minbari_sharlin_paint.py``): 1 on a bare
lobe, about a half on a rib's flank, near 0 in the gaps behind the ribs, in the fins' slots and in the hollow round the drive.

The hull's depth is drawn from a hundred and fifty ways round it, and a spot is open to a way that it does not lie behind. The answer follows
from the place alone, so it changes softly and does not care where one face or one part of the model ends and the next begins.
"""

from __future__ import annotations

import functools
from collections.abc import Callable

import numpy as np

from . import minbari_sharlin_source as source

PX_M = 2.5  # the depth pictures' pixel
OFF_M = 1.8  # a spot is looked at from this far before its face
NEAR_M, SOFT_M = 2.0, 5.0  # it counts as hidden from this far behind on, and wholly after so much more
EVEN_SKY_M = 2.0  # how far round a spot its shade is evened out
GRID = 5  # ways through each side of a cube, across and up
CHUNK = 150_000


@functools.lru_cache(maxsize=1)
def _ways() -> tuple[np.ndarray, np.ndarray]:
    """The ways out from the hull, through a grid on each side of a cube, and how much of the sky each stands for."""
    at = (np.arange(GRID) + 0.5) / GRID * 2.0 - 1.0
    u, v = (a.reshape(-1) for a in np.meshgrid(at, at, indexing="ij"))
    one = np.ones(len(u))
    ways = np.concatenate([np.roll(np.column_stack([side * one, u, v]), axis, axis=1) for axis in range(3) for side in (1.0, -1.0)])
    size = np.sqrt((ways * ways).sum(axis=1))
    return ways / size[:, None], size**-3.0


@functools.lru_cache(maxsize=1)
def _depths() -> list[tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """For each way: the axes of its picture as columns, the picture's low corner, and the depth of the hull nearest to that sky."""
    from tools.refview.raster import rasterize  # noqa: PLC0415

    tris = np.concatenate([v[..., :3] for v in source.drawn().values()])
    out = []
    for way in _ways()[0]:
        side = np.array([0.0, 1.0, 0.0]) if abs(way[1]) < 0.9 else np.array([0.0, 0.0, 1.0])
        right = np.cross(side, way)
        right /= np.sqrt((right * right).sum())
        axes = np.column_stack([right, np.cross(way, right), -way])
        seen = tris @ axes
        lo = seen[..., :2].min(axis=(0, 1)) - 2.0 * PX_M
        width, height = (int(v) + 4 for v in (seen[..., :2].max(axis=(0, 1)) - lo) / PX_M)
        seen[..., :2] = (seen[..., :2] - lo) / PX_M
        depth, _ = rasterize(seen, width, height)
        out.append((axes, lo, depth.reshape(height, width).astype(np.float32)))
    return out


def _open(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The share of the sky before each spot that the hull leaves open, 0 to 1, a way straight ahead counting most."""
    ways, sky = _ways()
    out = np.empty(len(p))
    for part in np.array_split(np.arange(len(p)), len(p) // CHUNK + 1):
        if not len(part):
            continue
        spot, facing = (p[part] + OFF_M * n[part]).astype(np.float32), n[part] @ ways.T
        seen, whole = np.zeros(len(part)), np.zeros(len(part))
        for k, (axes, lo, depth) in enumerate(_depths()):
            ahead = np.flatnonzero(facing[:, k] > 0.0)
            share = facing[ahead, k] * sky[k]
            at = spot[ahead] @ axes.astype(np.float32)
            # The four depths round the spot, each asked and weighed by nearness: the edges of the shade come out soft.
            u, v = (at[:, 0] - lo[0]) / PX_M - 0.5, (at[:, 1] - lo[1]) / PX_M - 0.5
            x, y = np.clip(np.floor(u), 0, depth.shape[1] - 2).astype(np.int64), np.clip(np.floor(v), 0, depth.shape[0] - 2).astype(np.int64)
            fu, fv = np.clip(u - x, 0.0, 1.0), np.clip(v - y, 0.0, 1.0)
            free = 0.0
            for i, j, weight in ((0, 0, (1.0 - fu) * (1.0 - fv)), (1, 0, fu * (1.0 - fv)), (0, 1, (1.0 - fu) * fv), (1, 1, fu * fv)):
                free = free + weight * np.clip(1.0 - (at[:, 2] - depth[y + j, x + i] - NEAR_M) / SOFT_M, 0.0, 1.0)
            seen[ahead] += share * free
            whole[ahead] += share
        out[part] = seen / np.maximum(whole, 1e-9)
    return out


def openness(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """:func:`_open` evened out over a couple of meters round each spot, so that no shade ends in a ragged edge."""
    side = np.where(np.abs(n[:, 1:2]) < 0.9, np.array([[0.0, 1.0, 0.0]]), np.array([[0.0, 0.0, 1.0]]))
    u = np.cross(side, n)
    u /= np.maximum(np.sqrt((u * u).sum(axis=1, keepdims=True)), 1e-9)
    v = np.cross(n, u)
    return sum(_open(p + EVEN_SKY_M * (a * u + b * v), n) for a, b in ((1.0, 0.0), (-0.5, 0.866), (-0.5, -0.866))) / 3.0


# --- the ribs -------------------------------------------------------------------------------------------------------------------------
RIBS_Z, RIBS_Y, SPAN_M, EVEN_M = (360, 960), (-300, 200), 42, 9  # where they lie; more than from rib to rib; how far the skin is evened out


@functools.lru_cache(maxsize=2)
def _rib_skin(part: str, off_lobes: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
    """The skin a row of ribs' backs lie in, a meter a step, by height and by place along the ship: how far out from the middle plane.
    The lower ribs are part of the ``shell``, the upper ones ``rib_r``."""
    from tools.refview.raster import rasterize  # noqa: PLC0415

    tris = source.drawn()[part][..., :3]
    seen = np.stack([tris[..., 2] - RIBS_Z[0], tris[..., 1] - RIBS_Y[0], -tris[..., 0]], axis=-1)
    width, height = RIBS_Z[1] - RIBS_Z[0], RIBS_Y[1] - RIBS_Y[0]
    depth, _ = rasterize(seen[seen[..., 0].max(axis=1) > 0.0], width, height)
    out = np.where(np.isfinite(depth), -depth, 0.0).reshape(height, width)
    y, z = (a.reshape(-1).astype(float) for a in np.meshgrid(np.arange(*RIBS_Y) + 0.5, np.arange(*RIBS_Z) + 0.5, indexing="ij"))
    out[off_lobes(np.column_stack([out.reshape(-1), y, z])).reshape(height, width) < 0.2] = 0.0
    pad = lambda a, m, axis: np.pad(a, [(m, m) if k == axis else (0, 0) for k in (0, 1)], mode="edge")  # noqa: E731
    slide = lambda a, m, axis: np.lib.stride_tricks.sliding_window_view(pad(a, m, axis), 2 * m + 1, axis=axis)  # noqa: E731
    out = slide(out, SPAN_M // 2, 1).max(axis=-1)
    # Towards a lobe the row runs out: what is next to it carries on there.
    known, rows = out > 0.0, np.arange(height)
    for k in np.flatnonzero(known.any(axis=0)):
        out[:, k] = np.interp(rows, rows[known[:, k]], out[known[:, k], k])
    return slide(slide(out, EVEN_M, 1).mean(axis=-1), EVEN_M, 0).mean(axis=-1)


def recess(p: np.ndarray, part: str, off_lobes: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
    """How many meters a spot lies in from the skin of the ribs beside it (``off_lobes``: 0 on a lobe)."""
    skin = _rib_skin(part, off_lobes)
    z, y = np.clip(p[:, 2] - RIBS_Z[0] - 0.5, 0.0, skin.shape[1] - 1.001), np.clip(p[:, 1] - RIBS_Y[0] - 0.5, 0.0, skin.shape[0] - 1.001)
    i, j = z.astype(np.int64), y.astype(np.int64)
    u, v = z - i, y - j
    out = (skin[j, i] * (1.0 - u) + skin[j, i + 1] * u) * (1.0 - v) + (skin[j + 1, i] * (1.0 - u) + skin[j + 1, i + 1] * u) * v
    return out - np.abs(p[:, 0])


__all__ = ["openness", "recess"]

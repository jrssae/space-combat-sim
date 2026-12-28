"""``docking_collar``: the one collar the target menu draws for every docking collar in the game, whichever hull carries it.

A turned ring with a hatch in its middle, six latches hooked over its face and the stub of tunnel to the hull behind it, about the
size of the collars the capitals wear and simple enough to read on a small panel. Only its lines are drawn, so it has no maps: one
plain mesh, named in ``docks.json`` as a hull's docking places are (``dock_mesh``), in the same frame (-Z out of the ring, +Y up).
"""

from __future__ import annotations

import numpy as np

from ..core import dock_mesh
from ..core import outline_mesh as om
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import build_manifest, write_manifest

ASSET_ID = "docking_collar"
GENERATOR_VERSION = 1
PLACE = "collar"
MESH_NAME = "docking_collar.glb"
SIDES = 32
LATCHES = 6
LATCH_HALF_M = 0.42  # half a latch's width
# The body turned round the way in, (radius, z) in meters from the hatch's middle back to the flange on the hull.
PROFILE = ((0.0, 0.55), (1.1, 0.55), (1.1, 0.4), (1.95, 0.4), (2.1, 0.0), (2.75, 0.0), (2.95, 0.2), (2.95, 1.1), (2.3, 1.3), (2.3, 2.5),
           (2.55, 2.5), (2.55, 2.8), (2.3, 2.8), (2.3, 4.2), (3.3, 4.4), (3.3, 4.9), (0.0, 4.9))
# A latch from its side: up the ring's rim, then hooked in over its face.
LATCH = ((2.95, 0.9), (3.35, 0.9), (3.35, -0.75), (2.45, -0.75), (2.45, -0.35), (2.95, -0.35))
LATCH_SIDE = ((0, 1, 5), (1, 2, 5), (2, 4, 5), (2, 3, 4))


def turned(profile: tuple[tuple[float, float], ...], sides: int) -> np.ndarray:
    """The triangles ``(n, 3, 3)`` of ``profile`` turned round the z axis."""
    angle = 2.0 * np.pi * np.arange(sides) / sides
    rings = [np.stack([r * np.cos(angle), r * np.sin(angle), np.full(sides, z)], axis=1) for r, z in profile]
    out = []
    for i in range(len(profile) - 1):
        a, b = rings[i], rings[i + 1]
        a_next, b_next = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
        if profile[i][0] > 0.0:
            out.append(np.stack([a, a_next, b_next if profile[i + 1][0] > 0.0 else b], axis=1))
        if profile[i + 1][0] > 0.0:
            out.append(np.stack([a, b_next, b], axis=1))
    return np.concatenate(out)


def latch(angle: float) -> np.ndarray:
    """One latch's triangles, ``angle`` round the ring."""
    c, s = np.cos(angle), np.sin(angle)
    sides = [np.array([(r * c - x * s, r * s + x * c, z) for r, z in LATCH]) for x in (-LATCH_HALF_M, LATCH_HALF_M)]
    left, right = sides
    out = [side[list(t)] for side in sides for t in LATCH_SIDE]
    for i in range(len(LATCH)):
        j = (i + 1) % len(LATCH)
        out += [np.stack([left[i], right[i], right[j]]), np.stack([left[i], right[j], left[j]])]
    return np.stack(out)


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the collar into ``ctx.out_dir``."""
    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    triangles = np.concatenate([turned(PROFILE, SIDES)] + [latch(2.0 * np.pi * k / LATCHES) for k in range(LATCHES)])
    corners = np.round(triangles.reshape(-1, 3) * dock_mesh.GRID) / dock_mesh.GRID + 0.0
    vertices, faces = om.weld(corners, np.arange(len(corners), dtype=np.int64).reshape(-1, 3))
    vertices, faces = om.compact(vertices, faces)
    files, entry = dock_mesh.write_piece(ctx.out_dir, MESH_NAME, vertices, faces)
    files.append(dock_mesh.write_docks(ctx.out_dir, {PLACE: entry}))
    manifest = build_manifest(asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, seed=ctx.seed, aabb_min=vertices.min(axis=0),
                              aabb_max=vertices.max(axis=0), centroid_offset=(0.0, 0.0, 0.0), files={"docks": dock_mesh.DOCKS_NAME})
    files.append(write_manifest(ctx.out_dir, manifest))
    return AssetOutputs(ASSET_ID, ctx.out_dir, manifest, tuple(files), ())


__all__ = ["ASSET_ID", "PLACE", "build"]

"""``isa_whitestar``'s far mesh: ``core/far_mesh.py`` makes its shape and its atlas, and this file paints the atlas again.

The shared paint is a mean over the samples of every triangle near a texel, and a small triangle gets as many as a middling one. Here
the machinery behind the bow's thin skin and the narrow lamps are thousands of small triangles, which would turn the bow black and the
lamps into broad patches. So this paint takes one sample per small cell of space, and none in the bow that another face hides.

The far mesh has the bay's door in it, shut: the door is an asset of its own, and at this distance nobody sees whether it is open.
"""

from __future__ import annotations

import shutil
from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np

from ..core import far_mesh
from ..core.color import linear_to_srgb
from ..core.glb import read_glb, write_glb
from ..core.image import read_png, write_png
from ..core.raster import dilate, rasterize

BOW_END = 78.0  # the machinery behind the open mouth ends here
CELL_M = 0.35  # one sample in each cell of this size
PIXEL_M, BEHIND_M = 0.7, 1.0  # the grid the bow is looked at on, and how far behind the front a sample counts as hidden
LIGHT_M = 0.9  # how wide the near mesh's strips of light are
NEAR_LIGHT_M = 2.5  # a texel is weighed against the skin's samples this near a light's
ROUGHNESS = 0.6  # at least: the far mesh's flat faces would flash like mirrors where the hull's curves only glint


def _facing(normal: np.ndarray) -> np.ndarray:
    axis = np.abs(normal).argmax(axis=1)
    return 2 * axis + (normal[np.arange(len(normal)), axis] < 0.0)


def _even(s: far_mesh.Samples) -> np.ndarray:
    """One sample for each cell of space, side it faces and surface."""
    cell = np.floor((s.position - s.position.min(axis=0)) / CELL_M).astype(np.int64)
    span = cell.max(axis=0) + 1
    key = ((cell[:, 0] * span[1] + cell[:, 1]) * span[2] + cell[:, 2]) * 6 + _facing(s.normal)
    return np.unique(key, return_index=True)[1]


def _hidden(s: far_mesh.Samples, before: float) -> np.ndarray:
    """Which samples ahead of ``before`` (z) lie behind another face, each looked at along the axis it faces most."""
    out, facing = np.zeros(len(s.position), dtype=bool), _facing(s.normal)
    bow = np.flatnonzero(s.position[:, 2] < before)
    for k in range(6):
        axis, sign = k // 2, -1.0 if k % 2 else 1.0
        flat = np.floor(np.delete(s.position[bow], axis, axis=1) / PIXEL_M).astype(np.int64)
        flat -= flat.min(axis=0)
        cell = flat[:, 0] * (flat[:, 1].max() + 1) + flat[:, 1]
        height = sign * s.position[bow, axis]
        front = np.full(cell.max() + 1, -np.inf)
        np.maximum.at(front, cell, height)
        out[bow] |= (facing[bow] == k) & (height < front[cell] - BEHIND_M)
    return out


def _cells(points: np.ndarray, lo: np.ndarray, size: float) -> np.ndarray:
    at = np.floor((points - lo) / size).astype(np.int64)
    return (at[:, 0] * 4096 + at[:, 1]) * 4096 + at[:, 2]


def _nearest(points: np.ndarray, to: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far the nearest of ``to`` lies from each point, and which it is."""
    far, which = np.empty(len(points)), np.empty(len(points), dtype=np.int64)
    for a in range(0, len(points), 512):
        d = ((points[a : a + 512, None] - to[None]) ** 2).sum(axis=2)
        which[a : a + 512] = d.argmin(axis=1)
        far[a : a + 512] = np.sqrt(d.min(axis=1))
    return far, which


def _lights(points: np.ndarray, s: far_mesh.Samples, glow: np.ndarray, texel_m: float) -> np.ndarray:
    """The light on each texel: only where a lamp is the nearest thing to it, and dimmed by how much wider than the lamp the texel is, so that
    the strips are as wide and as bright from afar as the near mesh's."""
    out = np.zeros((len(points), 3))
    lit = glow.max(axis=1) > 0.02
    if not lit.any():
        return out
    lamps, skin = s.position[lit], s.position[~lit]
    lo = np.minimum(points.min(axis=0), s.position.min(axis=0)) - 2.0 * NEAR_LIGHT_M
    steps = np.array([(i, j, k) for i in (-1, 0, 1) for j in (-1, 0, 1) for k in (-1, 0, 1)]) * NEAR_LIGHT_M
    near = np.unique(np.concatenate([_cells(lamps + step, lo, NEAR_LIGHT_M) for step in steps]))
    here = np.flatnonzero(np.isin(_cells(points, lo, NEAR_LIGHT_M), near))
    skin = skin[np.isin(_cells(skin, lo, NEAR_LIGHT_M), near)]
    if len(here) and len(skin):
        to_lamp, which = _nearest(points[here], lamps)
        won = to_lamp < _nearest(points[here], skin)[0]
        out[here[won]] = glow[lit][which[won]] * min(1.0, LIGHT_M / texel_m)
    return out


def _with_door(out_dir: Path, mesh: dict[str, Any], build_door: Callable[[Path], dict[str, Any]]) -> dict[str, Any]:
    """The hull's mesh entry with the shut door in the hall's place, which it hides. The door's own strip of light is left out."""
    folder = out_dir / DOOR_DIR
    door = build_door(folder)["mesh"]
    surfaces = [{**f, "name": f"door_{f['name']}", **{k: f"{DOOR_DIR}/{f[k]}" for k in ("albedo", "normal", "orm", "emissive")}, "detail": {}} for f in door["surfaces"]]
    faces = [p for p in read_glb(folder / door["file"]).primitives if p.material != "lamps" and len(p.indices)]
    for p in faces:
        p.material, p.joints = f"door_{p.material}", None
    write_glb(folder / "faces.glb", faces, "door")
    return {**mesh, "surfaces": [*mesh["surfaces"], *surfaces], "interior_file": f"{DOOR_DIR}/faces.glb"}


DOOR_DIR = "far_door"


def _paint(out_dir: Path, mesh: dict[str, Any], lod: dict[str, Any], before: float) -> None:
    surfaces = list(mesh["surfaces"])
    parts = [far_mesh.read_piece(out_dir / str(mesh[k]), surfaces) for k in ("file", "interior_file") if mesh.get(k)]
    s = far_mesh.sample(*(np.concatenate(p) for p in zip(*parts, strict=True)), CELL_M)
    s = far_mesh.Samples(*(v[~_hidden(s, before)] for v in (s.position, s.normal, s.uv, s.surface)))
    keep = _even(s)
    s = far_mesh.Samples(*(v[keep] for v in (s.position, s.normal, s.uv, s.surface)))
    files = [far_mesh._surface_files(f) for f in surfaces]
    values = far_mesh.with_edge_band(far_mesh.map_values(s, files, out_dir), s.surface, surfaces)

    (far,) = read_glb(out_dir / lod["file"]).primitives
    corners, uv = np.asarray(far.positions, dtype=float).reshape(-1, 3, 3), np.asarray(far.uv, dtype=float).reshape(-1, 3, 2)
    normal = np.asarray(far.normals, dtype=float).reshape(-1, 3, 3)
    count, px = len(corners), int(lod["atlas_px"])
    none = np.zeros(count, dtype=np.int32)
    buffers = rasterize(px, uv, corners, normal, none, none, np.arange(count, dtype=np.int32), np.zeros((count, 3), dtype=bool))
    dilate(buffers, far_mesh.GUTTER_PX)
    texels = np.flatnonzero(buffers.filled.reshape(-1))
    baked = far_mesh.bake(buffers.position.reshape(-1, 3)[texels], buffers.normal.reshape(-1, 3)[texels], s, values, float(lod["texel_m"]), s.position.min(axis=0))
    baked["emissive"] = _lights(buffers.position.reshape(-1, 3)[texels], s, values["emissive"], float(lod["texel_m"]))
    baked["orm"][:, 1] = np.maximum(baked["orm"][:, 1], ROUGHNESS)
    for key, value in baked.items():
        path = out_dir / lod["surfaces"][0][key]
        image = read_png(path)[..., :3].reshape(-1, 3).copy()
        shown = linear_to_srgb(np.clip(value, 0.0, 1.0)) if key in far_mesh.SRGB_KEYS else value
        image[texels] = np.clip(np.rint(255.0 * shown), 0, 255).astype(np.uint8)
        write_png(path, image.reshape(px, px, 3))
    lod["mean_albedo"] = [round(float(c), 6) for c in baked["albedo"].mean(axis=0)]


def add_far_mesh(out_dir: Path, manifest: dict[str, Any], ship_class: str, build_door: Callable[[Path], dict[str, Any]]) -> list[Path]:
    """Writes the hull's far mesh into ``out_dir`` and lists it in the piece's ``mesh.lods``; returns the files written. ``build_door`` writes
    the shut door into a folder and returns its manifest."""
    (piece,) = manifest["pieces"].values()
    entry = _with_door(out_dir, piece["mesh"], build_door)
    files = far_mesh.add_far_meshes(out_dir, {**manifest, "pieces": {"hull": {"mesh": entry}}}, ship_class)
    _paint(out_dir, entry, entry["lods"][0], BOW_END - float(manifest["centroid_offset"][2]))
    piece["mesh"]["lods"] = entry["lods"]
    shutil.rmtree(out_dir / DOOR_DIR)
    return files


__all__ = ["add_far_mesh"]

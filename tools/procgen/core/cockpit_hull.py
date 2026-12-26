"""The hull as its pilot sees it from the seat: ``<asset>_cockpit.glb``, drawn with the hull's own maps and materials.

From inside, the cabin's own bars and panes stand in the hull's window, so the view leaves out the faces whose material is named after the
canopy (``CLEARED``). The hull's OBJ is that view, face by face: it keeps the materials' names, and a hull may cut or leave out more in it.
Its paint is on the textured mesh, whose surfaces no longer know which face was the canopy. This puts the two together: every
face the view shows, with the UVs, normals and colors of the textured face it lies on, so nothing stands in a window that was not in the view
before, and the paint is the hull's to the texel. Each face is there from both sides, as the view looks at some of them from within.

Made from a hull's finished files (``build.add_cockpit_hull``), so a generator does nothing for it but write its cabin.
"""

from __future__ import annotations

from collections.abc import Iterator
from pathlib import Path

import numpy as np

from .glb import GlbPrimitive, read_glb, write_glb
from .obj import read_obj
from .textured_mesh import exact_points_sidecar

INTERIOR = "cockpit_interior.obj"  # a hull with a cabin has this file (``ShipLooks.COCKPIT_MESH_FILE``)
CLEARED = "canopy"
SAME_M = 5e-5  # how far apart the two files may write one point: the OBJ rounds to 1e-5
ON_FACE_M = 2e-4  # and how far a piece cut from a face may lie off it
CELL_M = 1e-3
ROWS = 32  # triangles looked up together: each is held against every face


def file_name(asset_id: str) -> str:
    return f"{asset_id}_cockpit.glb"


def wanted(out_dir: Path) -> bool:
    return (Path(out_dir) / INTERIOR).is_file()


def shown(obj_path: Path) -> np.ndarray:
    """The triangles of a hull's OBJ that the cockpit view shows, ``(n, 3, 3)``."""
    obj = read_obj(obj_path)
    kept = np.char.find(np.asarray(obj.face_materials).astype(str), CLEARED) < 0
    return np.asarray(obj.vertices, dtype=float)[np.asarray(obj.faces)[kept]]


def _near_pairs(a: np.ndarray, b: np.ndarray) -> Iterator[tuple[np.ndarray, np.ndarray]]:
    """Index pairs of the points of ``a`` and ``b`` that may lie within ``SAME_M``: ``b``'s in their cells, ``a``'s in every cell they touch."""
    prime = np.array([73856093, 19349663, 83492791], dtype=np.int64)
    keys = np.floor(b / CELL_M).astype(np.int64) @ prime
    order = np.argsort(keys, kind="stable")
    ranked = keys[order]
    corners = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]) * SAME_M
    for corner in corners:
        mine = np.floor((a + corner) / CELL_M).astype(np.int64) @ prime
        lo, hi = np.searchsorted(ranked, mine, side="left"), np.searchsorted(ranked, mine, side="right")
        count = hi - lo
        i = np.repeat(np.arange(len(a)), count)
        yield i, order[np.repeat(lo - np.concatenate([[0], np.cumsum(count)[:-1]]), count) + np.arange(count.sum())]


def same_faces(tris: np.ndarray, among: np.ndarray, turned: bool = False) -> np.ndarray:
    """For each triangle the one of ``among`` with the same corners, wound the same way (``turned``: the other way), or -1."""
    out = np.full(len(tris), -1, dtype=np.int64)
    if len(tris) == 0 or len(among) == 0:
        return out
    other = among[:, ::-1] if turned else among
    for i, j in _near_pairs(tris.mean(axis=1), other.mean(axis=1)):
        for turn in range(3):
            met = np.abs(tris[i] - np.roll(other[j], turn, axis=1)).max(axis=(1, 2)) < SAME_M
            out[i[met]] = j[met]
    return out


def lying_on(tris: np.ndarray, among: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For each triangle the one of ``among`` it is a piece of, facing the same way, and its corners' shares of that one's corners
    ``(n, 3, 3)``; -1 for one that lies on none."""
    a, e1, e2 = among[:, 0], among[:, 1] - among[:, 0], among[:, 2] - among[:, 0]
    n = np.cross(e1, e2)
    size = np.linalg.norm(n, axis=1)
    flat = size <= 1e-12
    size = np.where(flat, 1.0, size)
    unit = n / size[:, None]
    high = [size / np.maximum(np.linalg.norm(side, axis=1), 1e-12) for side in (e2, e1, e2 - e1)]  # over each side, m
    which, shares = np.full(len(tris), -1, dtype=np.int64), np.zeros((len(tris), 3, 3))
    for start in range(0, len(tris), ROWS):
        piece = tris[start:start + ROWS]
        off = np.zeros((len(piece), len(among)))
        uv = np.zeros((len(piece), len(among), 3, 2))
        for k in range(3):
            d = piece[:, None, k] - a[None]
            u = np.einsum("ptj,tj->pt", np.cross(d, e2[None]), unit) / size
            v = np.einsum("ptj,tj->pt", np.cross(e1[None], d), unit) / size
            for out_by in (-u * high[0], -v * high[1], (u + v - 1.0) * high[2], np.abs(np.einsum("ptj,tj->pt", d, unit))):
                off = np.maximum(off, out_by)
            uv[:, :, k, 0], uv[:, :, k, 1] = u, v
        way = np.cross(piece[:, 1] - piece[:, 0], piece[:, 2] - piece[:, 0])
        off[(way @ unit.T <= 0.0) | flat[None]] = np.inf
        best = off.argmin(axis=1)
        rows = np.arange(len(piece))
        found = off[rows, best] < ON_FACE_M
        which[start:start + ROWS] = np.where(found, best, -1)
        got = np.clip(uv[rows, best], 0.0, 1.0)
        shares[start:start + ROWS] = np.concatenate([1.0 - got.sum(axis=2, keepdims=True), got], axis=2)
    return which, shares


def _least_height(tris: np.ndarray) -> np.ndarray:
    longest = np.linalg.norm(tris - np.roll(tris, 1, axis=1), axis=2).max(axis=1)
    return np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) / np.maximum(longest, 1e-12)


def _corners(primitives: list[GlbPrimitive]) -> tuple[np.ndarray, np.ndarray, int]:
    """Every triangle's corners as rows of position, normal, UV and color, which primitive each is of, and how many values a color has."""
    colored = any(p.colors is not None for p in primitives)
    rows, of = [], []
    for k, p in enumerate(primitives):
        columns = [p.positions, p.normals, p.uv]
        if colored:
            columns.append(p.colors if p.colors is not None else np.ones((len(p.positions), 4)))
        rows.append(np.concatenate(columns, axis=1).astype(float)[p.indices.astype(np.int64)].reshape(-1, 3, 12 if colored else 8))
        of.append(np.full(len(rows[-1]), k))
    return np.concatenate(rows), np.concatenate(of), 4 if colored else 0


def _turned(corners: np.ndarray) -> np.ndarray:
    """The same faces seen from behind."""
    back = corners[:, ::-1].copy()
    back[..., 3:6] *= -1.0
    return back


def _primitive(like: GlbPrimitive, corners: np.ndarray, colored: bool) -> GlbPrimitive:
    rows, inverse = np.unique(corners.reshape(-1, corners.shape[2]).astype(np.float32), axis=0, return_inverse=True)
    return GlbPrimitive(rows[:, :3], rows[:, 3:6], rows[:, 6:8], inverse.reshape(-1), like.material, like.base_color, like.blend,
                        colors=rows[:, 8:] if colored else None)


def cut(hull: list[GlbPrimitive], view: np.ndarray) -> list[GlbPrimitive]:
    """The primitives of a textured hull cut down to the triangles of ``view``, from both sides (glass is drawn so already)."""
    corners, of, colored = _corners(hull)
    solid = np.linalg.norm(np.cross(view[:, 1] - view[:, 0], view[:, 2] - view[:, 0]), axis=1) > 1e-10
    view = view[solid]  # a face of no area draws nothing
    face = same_faces(view, corners[..., :3])
    drawn, source = [corners[face[face >= 0]]], [of[face[face >= 0]]]
    rest = view[face < 0]
    if len(rest):
        face, shares = lying_on(rest, corners[..., :3])
        if (face < 0).any():
            at = rest[face < 0].mean(axis=1)[0]
            raise ValueError(f"the cockpit view shows {int((face < 0).sum())} faces that are not on the textured hull, one at {np.round(at, 3).tolist()}")
        pieces = np.einsum("nkc,ncj->nkj", shares, corners[face])
        pieces[..., :3] = rest
        pieces[..., 3:6] /= np.maximum(np.linalg.norm(pieces[..., 3:6], axis=2, keepdims=True), 1e-12)
        drawn.append(pieces)
        source.append(of[face])
    front, kind = np.concatenate(drawn), np.concatenate(source)
    # A sheet that has a back of its own gets no second one; a sliver as thin as the match is loose is taken for its own back.
    backed = (same_faces(front[..., :3], front[..., :3], turned=True) >= 0) & (_least_height(front[..., :3]) > 2.0 * SAME_M)
    out = []
    for k, like in enumerate(hull):
        mine = kind == k
        if mine.any():
            both = front[mine] if like.blend else np.concatenate([front[mine], _turned(front[mine & ~backed])])
            out.append(_primitive(like, both, colored > 0))
    return out


def write(out_dir: Path, asset_id: str, hull_file: str) -> list[Path]:
    """Writes the cockpit view's hull beside the hull's own mesh ``hull_file``; the files written."""
    out_dir = Path(out_dir)
    primitives = cut(read_glb(out_dir / hull_file).primitives, shown(out_dir / f"{asset_id}.obj"))
    path = out_dir / file_name(asset_id)
    write_glb(path, primitives, path.stem)
    sidecar = Path(f"{path}.import")  # a pilot sees these seams from arm's length
    sidecar.write_text(exact_points_sidecar(), encoding="utf-8", newline="\n")
    return [path, sidecar]

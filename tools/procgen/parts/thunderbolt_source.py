"""The Thunderbolt's source model, the faces its hull draws (``parts/thunderbolt_hull.py`` builds the parts from them).

The model is a Thingiverse print model (docs/third-party.md, "Reference-derived data"), committed as downloaded in
``assets/source/ea_thunderbolt/`` under Git LFS. Where the file there is still an LFS pointer (a clone without ``git lfs``), the asset
cannot be built. What this changes on the way to a game hull:

* the cut it was sliced along for printing is closed (the forward pieces move back by the gap) and the whole scaled to the ship's length;
* corners closer than ``MERGE_M`` become one, the one with the largest faces round it, so the big plates stay exactly flat and the
  model's tens of thousands of hair-thin slivers go;
* only the starboard half is kept, each piece centered on its own middle first: the port side is its mirror image.

Frame, meters: x to starboard, y up, z aft from the foremost point.
"""

from __future__ import annotations

import functools
import importlib.util
from collections import defaultdict
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_thunderbolt" / "EA_Thunderbolt_fighter.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
LENGTH_M = 15.54
MAPPING = ("-x", "+z", "+y")  # the file's axes that are the ship's right, up and aft, once it is turned
TURN = "z=42"
MERGE_M = 0.012
MID_SNAP_M = 0.006  # a corner this close to the middle line lies on it
CUT_M = (8.019, 8.250)  # where the print cut's two faces lie at LENGTH_M with the cut still open
CUT_REACH_M = 0.02  # how far a corner of those faces stands off them
FACING = 0.999


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which the reader of the model imports, is not installed"
    return ""


def merged(tris: np.ndarray, reach_m: float) -> np.ndarray:
    """The soup with every corner within ``reach_m`` of a more important one moved onto it (the larger the largest face round a
    corner, the more important it is), without the faces that fold up."""
    v, f = stl_clean.welded(tris)
    doubled = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    size = np.sqrt((doubled * doubled).sum(axis=1))
    weight = np.zeros(len(v))
    for k in range(3):
        np.maximum.at(weight, f[:, k], size)
    order = np.argsort(-np.round(weight, 9), kind="stable")
    cells = [tuple(c) for c in np.floor(v / reach_m).astype(np.int64).tolist()]
    grid: dict[tuple[int, ...], list[int]] = defaultdict(list)
    for i, c in enumerate(cells):
        grid[c].append(i)
    onto = [-1] * len(v)
    at = v.tolist()
    near = [(i, j, k) for i in (-1, 0, 1) for j in (-1, 0, 1) for k in (-1, 0, 1)]
    for i in order.tolist():
        if onto[i] >= 0:
            continue
        onto[i] = i
        (x, y, z), (a, b, c) = at[i], cells[i]
        for da, db, dc in near:
            for j in grid.get((a + da, b + db, c + dc), ()):
                if onto[j] < 0:
                    p, q, r = at[j]
                    if (p - x) ** 2 + (q - y) ** 2 + (r - z) ** 2 <= reach_m * reach_m:
                        onto[j] = i
    g = np.array(onto)[f]
    kept = (g[:, 0] != g[:, 1]) & (g[:, 1] != g[:, 2]) & (g[:, 0] != g[:, 2])
    return v[g[kept]]


def _closed(tris: np.ndarray, forward: np.ndarray) -> np.ndarray:
    """The model without its print cut: both its faces brought into one plane, the ``forward`` pieces moved back to it."""
    fore, aft = CUT_M
    out = tris.copy()
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.maximum(np.sqrt((n * n).sum(axis=1)), 1e-12)[:, None]
    for mine, at in ((forward, fore), (~forward, aft)):
        face = mine & (np.abs(n[:, 2]) > FACING) & (np.abs(tris[..., 2] - at) < CUT_REACH_M).all(axis=1)
        corners = np.unique(np.round(tris[face].reshape(-1, 3), 4), axis=0)
        keys = {tuple(c) for c in corners.tolist()}
        flat = np.round(tris, 4).reshape(-1, 3)
        on = np.array([tuple(c) in keys for c in flat.tolist()]).reshape(-1, 3) & mine[:, None]
        out[..., 2] = np.where(on, at, out[..., 2])
    out[forward, :, 2] += aft - fore
    out[..., 2] -= aft - fore
    return out * (LENGTH_M / (LENGTH_M - (aft - fore)))


@functools.lru_cache(maxsize=1)
def raw() -> np.ndarray:
    """The model as downloaded, in the ship's frame at the ship's length, its print cut open: what stage scores measure against."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = refview.read_stl(MODEL_FILE)
    return refview.to_ship_frame(tris, refview.file_rotation(*MAPPING, TURN), LENGTH_M)[0]


@functools.lru_cache(maxsize=1)
def closed() -> tuple[np.ndarray, np.ndarray]:
    """The whole model with its print cut closed, and each triangle's shell."""
    tris = raw()
    v, f = stl_clean.welded(tris)
    labels = stl_clean.shell_labels(f, len(v))
    middle = {int(k): 0.5 * (tris[labels == k][..., 2].min() + tris[labels == k][..., 2].max()) for k in np.unique(labels)}
    forward = np.array([middle[int(k)] < CUT_M[0] for k in labels])
    return _closed(tris, forward), labels


@functools.lru_cache(maxsize=1)
def starboard() -> tuple[np.ndarray, np.ndarray]:
    """The starboard half as drawn, and each triangle's shell: the pieces on the middle line centered on it and halved there, the
    others the starboard ones of their pairs."""
    from tools.refview import compare  # noqa: PLC0415

    tris, labels = closed()
    pieces, marks = [], []
    for k in np.unique(labels):
        piece = tris[labels == k]
        lo, hi = float(piece[..., 0].min()), float(piece[..., 0].max())
        if hi < 0.0:
            continue
        if lo < 0.0:
            piece = piece - np.array([0.5 * (lo + hi), 0.0, 0.0])
        piece = merged(piece, MERGE_M)
        if lo < 0.0:
            piece[..., 0] = np.where(np.abs(piece[..., 0]) < MID_SNAP_M, 0.0, piece[..., 0])
            piece = compare.clip_slab(piece, 0, 0.0, 99.0)
            piece = piece[~(np.abs(piece[..., 0]) < 1e-9).all(axis=1)]
        piece = stl_clean.cleaned(piece)
        pieces.append(piece)
        marks.append(np.full(len(piece), int(k)))
    return np.concatenate(pieces), np.concatenate(marks)


__all__ = ["LENGTH_M", "LFS_POINTER", "MAPPING", "MERGE_M", "MODEL_FILE", "TURN", "closed", "merged", "missing", "raw", "starboard"]

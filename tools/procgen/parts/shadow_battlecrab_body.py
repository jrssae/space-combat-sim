"""The Shadow battlecrab's body as a field: the middle of the source model, where its tubes run into one another, made one
smooth body (``assets/shadow_battlecrab.py`` builds the hull; docs/assets-capital/ships/shadow_battlecrab.md).

The model ("VGer", CC BY-SA, ``assets/source/shadow_battlecrab``, docs/third-party.md) is two closed shells of faceted
tubes, one above the other and 1.3 m apart on the middle line. Here the shells become a distance on a grid (which grid
points lie inside it, then how far each is from the skin), softened so the facets' creases go, and the two are melted
together: every slit and gap up to 22 m wide is filled, so the top and the bottom are one body and the tubes of each are
webbed where they run side by side. The stills show one body (docs/milestones/m10/decisions.md, the battlecrab's row).

Frame: the ship's at 1 000 m across (x starboard, y up, z aft from the foremost tip).
"""

from __future__ import annotations

from pathlib import Path

import numpy as np

from ..core import sdf
from ..core.context import REPO_ROOT

MODEL_FILE = REPO_ROOT / "assets" / "source" / "shadow_battlecrab" / "Shadow_Battlecrab_3_sizes.stl"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
# The box the body's grid fills: the model's middle with room for the fillets. Its x range is even about the middle line.
BOX_LO, BOX_HI = (-176.0, -28.0, 216.0), (176.0, 120.0, 444.0)
CELL_M = 1.0
REACH_CELLS = 16  # how far from the skin the grid knows its distance; beyond it the answer is this far
CLOSE_M = 11.0  # slits and gaps up to twice this wide are filled: the two shells, and the tubes of each, become one body
SOFTEN = 4  # passes of the smoothing that takes the facets' creases off
NUDGE = 0.0137  # of a cell: the grid's columns stand this far off the round numbers, clear of the model's own edges


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    return ""


def inside(tris: np.ndarray, lo: np.ndarray, counts: np.ndarray, cell: float) -> np.ndarray:
    """Which grid points lie inside a closed shell, ``counts`` points a side from ``lo``, ``cell`` apart. Each column along
    y is cut by the shell's faces; a point is inside when an odd number of cuts lie below it."""
    nx, ny, nz = (int(c) for c in counts)
    flips = np.zeros((nx, ny + 1, nz), dtype=np.int32)
    # Only the faces over the grid, each on the columns its box covers.
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    first = np.floor((tris[..., [0, 2]].min(axis=1) - lo[[0, 2]]) / cell).astype(np.int64) + 1
    last = np.floor((tris[..., [0, 2]].max(axis=1) - lo[[0, 2]]) / cell).astype(np.int64)
    first, last = np.maximum(first, 0), np.minimum(last, [nx - 1, nz - 1])
    for k in np.nonzero((first <= last).all(axis=1))[0]:
        i = np.arange(first[k, 0], last[k, 0] + 1)
        j = np.arange(first[k, 1], last[k, 1] + 1)
        x, z = lo[0] + cell * i[:, None], lo[2] + cell * j[None, :]
        # The column's place in the face, as the three shares of its corners.
        d = (b[k, 2] - c[k, 2]) * (a[k, 0] - c[k, 0]) + (c[k, 0] - b[k, 0]) * (a[k, 2] - c[k, 2])
        if d == 0.0:
            continue
        w0 = ((b[k, 2] - c[k, 2]) * (x - c[k, 0]) + (c[k, 0] - b[k, 0]) * (z - c[k, 2])) / d
        w1 = ((c[k, 2] - a[k, 2]) * (x - c[k, 0]) + (a[k, 0] - c[k, 0]) * (z - c[k, 2])) / d
        w2 = 1.0 - w0 - w1
        hit = (w0 >= 0.0) & (w1 >= 0.0) & (w2 >= 0.0)
        if not hit.any():
            continue
        y = w0 * a[k, 1] + w1 * b[k, 1] + w2 * c[k, 1]
        row = np.clip(np.ceil((y[hit] - lo[1]) / cell).astype(np.int64), 0, ny)  # the first grid point above the cut
        ii, jj = np.broadcast_to(i[:, None], hit.shape)[hit], np.broadcast_to(j[None, :], hit.shape)[hit]
        np.add.at(flips, (ii, row, jj), 1)
    return (np.cumsum(flips, axis=1)[:, :ny, :] % 2).astype(bool)


def _along(mask: np.ndarray) -> np.ndarray:
    """For every grid point, how many points along y to the nearest marked one (``REACH_CELLS`` at most)."""
    ny = mask.shape[1]
    rows = np.arange(ny)[None, :, None]
    below = np.maximum.accumulate(np.where(mask, rows, -10 * ny), axis=1)
    above = np.minimum.accumulate(np.where(mask, rows, 10 * ny)[:, ::-1, :], axis=1)[:, ::-1, :]
    return np.minimum(np.minimum(rows - below, above - rows), REACH_CELLS).astype(np.float32)


def _spread(squared: np.ndarray, axis: int) -> np.ndarray:
    """The squared distances carried across ``axis``: each point takes the least of its neighbours' plus the square of how
    far off they are."""
    out = squared.copy()
    n = squared.shape[axis]
    for k in range(1, REACH_CELLS + 1):
        near, far = [slice(None)] * 3, [slice(None)] * 3
        near[axis], far[axis] = slice(0, n - k), slice(k, n)
        near, far = tuple(near), tuple(far)
        np.minimum(out[near], squared[far] + k * k, out=out[near])
        np.minimum(out[far], squared[near] + k * k, out=out[far])
    return out


def distance(mask: np.ndarray) -> np.ndarray:
    """The signed distance, in cells, from every grid point to the skin of the marked body: negative inside. Exact up to
    ``REACH_CELLS``, and that far beyond."""
    def to(marked: np.ndarray) -> np.ndarray:
        d = _along(marked)
        return np.sqrt(np.minimum(_spread(_spread(d * d, 0), 2), REACH_CELLS * REACH_CELLS))

    # The skin lies half a cell from the last point of each side.
    return np.where(mask, 0.5 - to(~mask), to(mask) - 0.5).astype(np.float32)


def softened(field: np.ndarray, passes: int = SOFTEN) -> np.ndarray:
    """The grid smoothed a little on every axis (a quarter, a half, a quarter of each point and its two neighbours), so
    the model's flat facets and the grid's steps become one round skin."""
    out = field
    for _ in range(passes):
        for axis in range(3):
            padded = np.concatenate([np.take(out, [0], axis=axis), out, np.take(out, [-1], axis=axis)], axis=axis)
            n = out.shape[axis]
            out = 0.25 * np.take(padded, np.arange(0, n), axis=axis) + 0.5 * out + 0.25 * np.take(padded, np.arange(2, n + 2), axis=axis)
    return out


def sampled(grid: np.ndarray, lo: np.ndarray, cell: float) -> sdf.Field:
    """A grid of distances (in metres) as a field: straight between the grid's points; outside the grid, the nearest
    point's answer and the way to the grid on top."""
    lo = np.asarray(lo, dtype=float)
    top = np.asarray(grid.shape) - 1
    hi = lo + cell * top

    def fn(p: np.ndarray) -> np.ndarray:
        g = (p - lo) / cell
        held = np.clip(g, 0.0, top - 1e-9)
        i = np.floor(held).astype(np.int64)
        f = held - i
        out = np.zeros(len(p))
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    w = (f[:, 0] if dx else 1.0 - f[:, 0]) * (f[:, 1] if dy else 1.0 - f[:, 1]) * (f[:, 2] if dz else 1.0 - f[:, 2])
                    out += w * grid[i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz]
        return out + cell * np.linalg.norm(g - held, axis=1)

    return sdf.Field(fn, lo, hi, lipschitz=1.25, slack=cell)


def dropped(mask: np.ndarray, lo: np.ndarray, cell: float, middles: np.ndarray, radii: np.ndarray) -> np.ndarray:
    """The mask with every grid point inside a ball (``middles``, ``radii``) cleared: the model's limbs beyond their
    handovers, which the limbs' own skins draw."""
    out = mask.copy()
    top = np.asarray(mask.shape)
    for middle, radius in zip(middles, radii, strict=True):
        first = np.maximum(np.floor((middle - radius - lo) / cell).astype(np.int64), 0)
        last = np.minimum(np.ceil((middle + radius - lo) / cell).astype(np.int64) + 1, top)
        if np.any(first >= last):
            continue
        axes = [lo[k] + cell * np.arange(first[k], last[k]) - middle[k] for k in range(3)]
        far = axes[0][:, None, None] ** 2 + axes[1][None, :, None] ** 2 + axes[2][None, None, :] ** 2
        out[first[0]:last[0], first[1]:last[1], first[2]:last[2]] &= far > radius * radius
    return out


def closed(field: np.ndarray, radius_cells: float) -> np.ndarray:
    """The body with every slit and gap narrower than twice ``radius_cells`` filled: its skin pushed out that far, then
    the swollen body's skin pulled back in as far. What bulges out stays as it was; what was a slit between two tubes
    becomes a web between them."""
    return distance(field < radius_cells) + radius_cells


_GRID: dict[bytes, np.ndarray] = {}


def body_grid(middles: np.ndarray, radii: np.ndarray) -> np.ndarray:
    """The model's two shells as one body: a grid of distances in metres over the body's box, even about the middle line,
    without what the balls (both sides') clear, its slits closed and its facets softened."""
    key = np.concatenate([middles.reshape(-1), radii]).tobytes()
    if key in _GRID:
        return _GRID[key]
    from tools.refview import battlecrab_measure as measure  # noqa: PLC0415
    from tools.refview import refview  # noqa: PLC0415

    tris, _ = measure.load(MODEL_FILE)
    labels = refview.shells(tris)
    lo = np.asarray(BOX_LO) + NUDGE * CELL_M
    counts = np.round((np.asarray(BOX_HI) - np.asarray(BOX_LO)) / CELL_M).astype(np.int64)
    mask = np.zeros(tuple(int(c) for c in counts), dtype=bool)
    for label in np.unique(labels):
        mask |= inside(tris[labels == label], lo, counts, CELL_M)
    mask = dropped(mask, lo, CELL_M, middles, radii)
    mask |= mask[::-1]
    grid = softened(closed(distance(mask), CLOSE_M / CELL_M)) * CELL_M
    _GRID.clear()
    _GRID[key] = 0.5 * (grid + grid[::-1])
    return _GRID[key]


def grid_origin() -> np.ndarray:
    """Where the grid's first point stands. The grid is evened about x = 0, so the nudge is taken back off x."""
    lo = np.asarray(BOX_LO) + NUDGE * CELL_M
    counts = np.round((np.asarray(BOX_HI) - np.asarray(BOX_LO)) / CELL_M)
    lo[0] = -0.5 * CELL_M * (counts[0] - 1)
    return lo


def body(middles: np.ndarray, radii: np.ndarray) -> sdf.Field:
    """The body as a field over its box, without what the balls clear."""
    return sampled(body_grid(middles, radii), grid_origin(), CELL_M)


__all__ = ["BOX_HI", "BOX_LO", "CELL_M", "CLOSE_M", "MODEL_FILE", "body", "body_grid", "closed", "distance", "dropped", "inside", "missing", "sampled", "softened"]

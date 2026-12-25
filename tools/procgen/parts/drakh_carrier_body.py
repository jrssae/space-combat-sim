"""The Drakh carrier's body as a field: the source model's hull, horns and fang rounded into one skin
(``assets/drakh_carrier.py`` builds the hull; docs/assets-capital/ships/drakh_carrier.md).

The model ("Badhaircut55", CC BY-NC-SA, ``assets/source/drakh_carrier``, docs/third-party.md) has the ship's outline right
but draws it with flat facets 300 to 1 000 m long, where every picture of the ship shows muscle-like curves. Here its shells
become a distance on a grid, and that distance is smoothed **in proportion to how thick the body is at each place**: the
back, the belly and the flanks, hundreds of meters thick, lose their creases over 150 m and more, while a horn's tip, an
arm's edge or the fang's blade, a few tens of meters thick, keep their shape. A fixed smoothing would either leave the big
facets standing or eat the thin parts.

The ribs on the back are melted on afterwards, softened only a little, so they stay ribs.

Frame: the ship's at 7 000 m (x starboard, y up from the middle of the model's box, z aft from the horns' tips).
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

import numpy as np

from ..core import sdf
from ..core.context import REPO_ROOT
from . import shadow_battlecrab_body as grids

MODEL_FILE = REPO_ROOT / "assets" / "source" / "drakh_carrier" / "Drakh_carrier_7km.stl"
TABLE = Path(__file__).with_name("drakh_carrier_data") / "shells.json"
LENGTH_M = 7000.0
BODY_KINDS = ("hull", "horn", "horn_root", "fang")
CELL_M = 8.0
PAD_CELLS = 6  # the grid beyond the model's box, so the skin closes inside it
REACH_CELLS = 16  # how far from the skin the grid knows its distance
COARSE = 4  # the thickness is measured on a grid this many times coarser
COARSE_REACH = 10  # in coarse cells: no body is thicker than twice this
# The smoothing: its width is this share of the body's local half thickness, between the two limits.
ROUND_SHARE = 0.4
ROUND_MIN_M, ROUND_MAX_M = 10.0, 120.0
ROUND_STEPS_M = (10.0, 20.0, 40.0, 80.0, 120.0)  # the widths worked out; a place takes its own between two of them
CLAIM_CELLS = 1.0  # a place is as thick as the widest ball inside the body that reaches it, the ball taken this much bigger
BEYOND_CELLS = 5  # the thickness is carried this far out of the body, so the smoothing is one width across the skin
# Smoothing draws a round body in: a share of the width is given back, and a thin blade or tip, which the grid would
# lose, is drawn this much fatter and so ends round.
GIVE_BACK = 0.24
GIVE_BACK_WIDE = 0.12
GIVE_WIDTH_M = (50.0, 110.0)
THIN_M, THICK_M = 12.0, 36.0  # widths: under the first a part is thin, over the second it is not
FATTEN_M = 3.0
RIB_SOFTEN = 3  # passes: the ribs' facets go, the ribs stay
RIB_BLEND_M = 22.0  # the fillet where a rib meets the back
NUDGE = 0.0137  # of a cell: the grid's columns stand this far off the round numbers, clear of the model's own edges


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return grids.missing(path)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    """The measured table (``tools/refview/drakh_carrier_measure.py``)."""
    return json.loads(TABLE.read_text(encoding="utf-8"))


def lattice() -> tuple[np.ndarray, np.ndarray]:
    """The grid's first point and its points a side. It is even about the middle line, so the body can be made so."""
    box = table()["box"]
    lo, hi = np.asarray(box["min"]), np.asarray(box["max"])
    counts = np.ceil((hi - lo) / CELL_M).astype(np.int64) + 2 * PAD_CELLS
    counts[0] += counts[0] % 2  # an even count: the points pair off across x = 0
    first = lo - PAD_CELLS * CELL_M + NUDGE * CELL_M
    first[0] = -0.5 * CELL_M * (counts[0] - 1)
    return first, counts


def _distance(mask: np.ndarray, reach: int) -> np.ndarray:
    """The signed distance, in cells, from every grid point to the skin of the marked body: negative inside, exact up to
    ``reach`` and that far beyond."""
    def spread(squared: np.ndarray, axis: int) -> np.ndarray:
        out = squared.copy()
        n = squared.shape[axis]
        for k in range(1, min(reach, n - 1) + 1):
            near, far = [slice(None)] * 3, [slice(None)] * 3
            near[axis], far[axis] = slice(0, n - k), slice(k, n)
            near, far = tuple(near), tuple(far)
            np.minimum(out[near], squared[far] + k * k, out=out[near])
            np.minimum(out[far], squared[near] + k * k, out=out[far])
        return out

    def to(marked: np.ndarray) -> np.ndarray:
        ny = marked.shape[1]
        rows = np.arange(ny, dtype=np.int32)[None, :, None]
        below = np.maximum.accumulate(np.where(marked, rows, -10 * ny), axis=1)
        above = np.minimum.accumulate(np.where(marked, rows, 10 * ny)[:, ::-1, :], axis=1)[:, ::-1, :]
        d = np.minimum(np.minimum(rows - below, above - rows), reach).astype(np.float32)
        return np.sqrt(np.minimum(spread(spread(d * d, 0), 2), float(reach * reach)))

    # The skin lies half a cell from the last point of each side.
    return np.where(mask, 0.5 - to(~mask), to(mask) - 0.5).astype(np.float32)


def _box_blur(field: np.ndarray, width: int, axis: int) -> np.ndarray:
    """The mean of ``width`` points (odd) along one axis, the ends held."""
    half = width // 2
    n = field.shape[axis]
    take = lambda index: np.take(field, index, axis=axis)  # noqa: E731
    padded = np.concatenate([np.repeat(take([0]), half + 1, axis=axis), field, np.repeat(take([n - 1]), half, axis=axis)], axis=axis)
    sums = np.cumsum(padded, axis=axis, dtype=np.float64)
    return ((np.take(sums, np.arange(width, n + width), axis=axis) - np.take(sums, np.arange(0, n), axis=axis)) / width).astype(np.float32)


def smoothed(field: np.ndarray, sigma_cells: float) -> np.ndarray:
    """The grid smoothed with a bell ``sigma_cells`` wide: three box means along each axis come close to one."""
    width = max(1, int(round(np.sqrt(4.0 * sigma_cells * sigma_cells + 1.0))))
    width += 1 - width % 2
    if width == 1:
        return grids.softened(field, 1)
    out = field
    for axis in range(3):
        for _ in range(3):
            out = _box_blur(out, width, axis)
    return out


def thickness(mask: np.ndarray) -> np.ndarray:
    """How thick the body is round every grid point, as a half thickness in cells: the radius of the widest ball that fits
    inside the body and, ``CLAIM_CELLS`` bigger, reaches the point. A horn beside the snout is as thick as the horn, not as
    the snout. Just outside the body the answer is the nearest inside one."""
    depth = np.maximum(-_distance(mask, COARSE_REACH), 0.0)
    out = np.zeros(mask.shape, dtype=np.float32)
    shape = np.asarray(mask.shape)
    size = shape + 2 * int(np.ceil(CLAIM_CELLS + COARSE_REACH)) + 2
    axes = [np.minimum(np.arange(n), n - np.arange(n)) for n in size]  # distances round the box's corner
    far = axes[0][:, None, None] ** 2 + axes[1][None, :, None] ** 2 + axes[2][None, None, :] ** 2
    for radius in range(1, COARSE_REACH + 1):
        # The middles of this radius' balls, each spread into its ball.
        middles = (depth > radius - 1.0) & (depth <= radius)
        if not middles.any():
            continue
        ball = (far <= (CLAIM_CELLS + radius) ** 2).astype(np.float64)
        padded = np.zeros(tuple(size), dtype=np.float64)
        padded[: shape[0], : shape[1], : shape[2]] = middles
        reached = np.fft.irfftn(np.fft.rfftn(padded) * np.fft.rfftn(ball), s=tuple(size))[: shape[0], : shape[1], : shape[2]] > 0.5
        out[reached & mask] = radius
    for _ in range(BEYOND_CELLS):
        wider = out.copy()
        for axis in range(3):
            near, far_side = [slice(None)] * 3, [slice(None)] * 3
            near[axis], far_side[axis] = slice(0, -1), slice(1, None)
            near, far_side = tuple(near), tuple(far_side)
            np.maximum(wider[near], out[far_side], out=wider[near])
            np.maximum(wider[far_side], out[near], out=wider[far_side])
        out = np.where(out > 0.0, out, wider)
    return out


def _grown(field: np.ndarray, factor: int, counts: np.ndarray) -> np.ndarray:
    """A coarse grid's values on the fine one, straight between the coarse points."""
    out = field
    for axis in range(3):
        at = (np.arange(counts[axis]) - 0.5 * (factor - 1)) / factor
        at = np.clip(at, 0.0, out.shape[axis] - 1.0)
        low = np.minimum(at.astype(np.int64), out.shape[axis] - 2)
        share = (at - low).astype(np.float32).reshape([-1 if k == axis else 1 for k in range(3)])
        out = np.take(out, low, axis=axis) * (1.0 - share) + np.take(out, low + 1, axis=axis) * share
    return out


def _in_meters(field: np.ndarray, thick: np.ndarray) -> np.ndarray:
    """A smoothed grid (cells, flatter than a true distance near the skin) as meters from the skin: each value over the
    grid's own slope there, where the body is ``thick`` (0 to 1); a thin part's slope is true as it is, but for its middle,
    where it has none. Far from the skin the grid stays what it was, which is never more than the truth."""
    slope = np.sqrt(sum(np.gradient(field, axis=axis) ** 2 for axis in range(3)))
    slope = 1.0 + thick * (grids.softened(slope.astype(np.float32), 2) - 1.0)
    return (CELL_M * np.clip(field / np.maximum(slope, 0.3), -float(REACH_CELLS), float(REACH_CELLS))).astype(np.float32)


def shells() -> dict[str, list[np.ndarray]]:
    """The model's shells in the ship's frame, by the kind the table gives each."""
    from tools.refview import drakh_carrier_measure as measure  # noqa: PLC0415
    from tools.refview import refview  # noqa: PLC0415

    tris = measure.load(MODEL_FILE)
    labels = refview.shells(tris)
    out: dict[str, list[np.ndarray]] = {}
    for row, label in zip(table()["shells"], np.unique(labels), strict=True):
        out.setdefault(row["kind"], []).append(tris[labels == label])
    return out


def _marked(kinds: tuple[str, ...], first: np.ndarray, counts: np.ndarray, cell: float) -> np.ndarray:
    """Which grid points lie inside any shell of these kinds, both sides alike."""
    mask = np.zeros(tuple(int(c) for c in counts), dtype=bool)
    for kind in kinds:
        for tris in shells()[kind]:
            mask |= grids.inside(tris, first, counts, cell)
    return mask | mask[::-1]


@functools.lru_cache(maxsize=1)
def body_grid() -> np.ndarray:
    """The rounded body with its ribs: a grid of meters from the skin, even about the middle line."""
    first, counts = lattice()
    mask = _marked(BODY_KINDS, first, counts, CELL_M)
    # How wide the smoothing is at each place, from the coarse grid's thickness.
    small = mask[: counts[0] // COARSE * COARSE, : counts[1] // COARSE * COARSE, : counts[2] // COARSE * COARSE]
    coarse = small.reshape(counts[0] // COARSE, COARSE, counts[1] // COARSE, COARSE, counts[2] // COARSE, COARSE).mean(axis=(1, 3, 5)) >= 0.5
    half_m = thickness(coarse) * COARSE * CELL_M
    width = _grown(smoothed(np.clip(ROUND_SHARE * half_m, ROUND_MIN_M, ROUND_MAX_M).astype(np.float32), 1.5), COARSE, counts)
    raw = _distance(mask, REACH_CELLS)
    del mask
    steps = np.asarray(ROUND_STEPS_M)
    out = np.zeros_like(raw)
    low = smoothed(raw, steps[0] / CELL_M)
    for k in range(1, len(steps)):
        high = smoothed(raw, steps[k] / CELL_M)
        share = np.clip((width - steps[k - 1]) / (steps[k] - steps[k - 1]), 0.0, 1.0)
        here = (width >= steps[k - 1]) if k == 1 else (width > steps[k - 1])
        here &= (width <= steps[k]) if k < len(steps) - 1 else True
        out[here] = (low * (1.0 - share) + high * share)[here]
        low = high
    del raw, low, high
    thick = np.clip((width - THIN_M) / (THICK_M - THIN_M), 0.0, 1.0)
    wide = np.clip((width - GIVE_WIDTH_M[0]) / (GIVE_WIDTH_M[1] - GIVE_WIDTH_M[0]), 0.0, 1.0)
    grid = _in_meters(out, thick) - (GIVE_BACK + (GIVE_BACK_WIDE - GIVE_BACK) * wide) * width * thick - FATTEN_M * (1.0 - thick)
    del wide
    del out, thick, width
    # The ribs, in their own box.
    rows = [s for s in table()["shells"] if s["kind"] == "rib"]
    lo = np.min([s["min"] for s in rows], axis=0) - 6.0 * CELL_M
    hi = np.max([s["max"] for s in rows], axis=0) + 6.0 * CELL_M
    a = np.maximum(np.floor((lo - first) / CELL_M).astype(np.int64), 0)
    b = np.minimum(np.ceil((hi - first) / CELL_M).astype(np.int64), counts)
    a[0], b[0] = counts[0] - b[0], b[0]  # even about the middle line
    ribs = CELL_M * grids.softened(_distance(_marked(("rib",), first + a * CELL_M, b - a, CELL_M), REACH_CELLS), RIB_SOFTEN)
    part = grid[a[0]:b[0], a[1]:b[1], a[2]:b[2]]
    h = np.clip(0.5 + 0.5 * (ribs - part) / RIB_BLEND_M, 0.0, 1.0)
    grid[a[0]:b[0], a[1]:b[1], a[2]:b[2]] = ribs * (1.0 - h) + part * h - RIB_BLEND_M * h * (1.0 - h)
    return 0.5 * (grid + grid[::-1])


def body() -> sdf.Field:
    """The body as a field over its box."""
    first, _ = lattice()
    # The smoothed grid is a little steeper than a true distance in places: the mesher is told so.
    return dataclasses.replace(grids.sampled(body_grid(), first, CELL_M), lipschitz=1.6)


__all__ = ["BODY_KINDS", "CELL_M", "LENGTH_M", "MODEL_FILE", "body", "body_grid", "lattice", "missing", "shells", "smoothed", "table", "thickness"]

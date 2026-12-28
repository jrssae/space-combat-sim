"""The asteroid base's collision: convex shapes that fill the rock and leave its bays open.

A convex hull round points on both sides of a bay would close it, so the rock is first parted into cells, each the overlap of a few half
spaces, whose walls are the bays' own: layers above, below and between the rows of bays, and between two bays in a row the upper and the
lower half of what stands there. A hull round the rock in a cell cannot leave the cell. Then the hull that holds the most empty space is cut in
two, again and again, until there are as many as the base may have. That takes about a minute a form, so what came out is kept in
``ea_asteroid_base_data/collision.json``; run this module to make it again after a change to the rock or its bays.

Frame as ``ea_asteroid_base_source.py``'s.
"""

from __future__ import annotations

import functools
import json
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from ..core import collision as col
from ..core.geometry import unit
from . import ea_asteroid_base_source as source
from .ea_asteroid_base_source import FIGHTER_BAYS, SHUTTLE_BACK_Z, SHUTTLE_BAY, Bay

GRID_M = 2.0
DATA = Path(__file__).with_name("ea_asteroid_base_data") / "collision.json"
SHAPES = {True: 104, False: 84}  # how many hulls the rock takes, with its fighter bays open and shut
WALL_M = 0.05  # a shape stops this far short of a bay's wall
Plane = tuple[np.ndarray, float]  # the side a cell lies on: normal . p <= distance


@dataclass(frozen=True)
class Cell:
    name: str
    planes: tuple[Plane, ...]


def _plane(axis: int, at: float, below: bool) -> Plane:
    normal = np.zeros(3)
    normal[axis] = 1.0 if below else -1.0
    return normal, at if below else -at


def _between(axis: int, low: float | None, high: float | None) -> tuple[Plane, ...]:
    return tuple(p for p in (None if low is None else _plane(axis, low, False), None if high is None else _plane(axis, high, True)) if p is not None)


def _beside(bay: Bay, right: bool, upper: bool) -> tuple[Plane, Plane]:
    """What lies past one of a bay's slanted sides, level with it."""
    normal, at = next((n, d) for n, d in bay.planes(WALL_M) if abs(n[1]) < 0.99 and (n[0] > 0.0) == right and (n[1] > 0.0) == upper)
    level = _plane(1, bay.y, not upper)
    return (-normal, -at), level


def _row(name: str, bays: Sequence[Bay], extra: tuple[Plane, ...] = ()) -> list[Cell]:
    """The rock beside and between the bays of one row."""
    low, high = bays[0].y - bays[0].half_h - WALL_M, bays[0].y + bays[0].half_h + WALL_M
    out = []
    for k in range(len(bays) + 1):
        for upper in (False, True):
            planes = (*_between(1, low, high), *extra)
            if k > 0:
                planes += _beside(bays[k - 1], True, upper)
            if k < len(bays):
                planes += _beside(bays[k], False, upper)
            out.append(Cell(f"{name}_{k}_{'upper' if upper else 'lower'}", planes))
    return out


def cells(open_bays: bool) -> list[Cell]:
    """The rock's cells, with the fighter bays open or not."""
    floor, roof = SHUTTLE_BAY.y - SHUTTLE_BAY.half_h - WALL_M, SHUTTLE_BAY.y + SHUTTLE_BAY.half_h + WALL_M
    out = [
        Cell("keel", _between(1, None, floor)),
        Cell("behind", (*_between(1, floor, roof), *_between(2, None, SHUTTLE_BACK_Z))),
        *_row("by_shuttles", (SHUTTLE_BAY,), _between(2, SHUTTLE_BACK_Z, None)),
    ]
    rows = (FIGHTER_BAYS[:3], FIGHTER_BAYS[3:])
    edges = [roof, *(e for row in rows for e in (row[0].y - row[0].half_h - WALL_M, row[0].y + row[0].half_h + WALL_M))]
    if not open_bays:
        return [*out, Cell("body", _between(1, roof, edges[4])), Cell("crown", _between(1, edges[4], None))]
    return [*out, Cell("deck_1", _between(1, edges[0], edges[1])), *_row("row_1", rows[0]), Cell("deck_2", _between(1, edges[2], edges[3])), *_row("row_2", rows[1]),
            Cell("crown", _between(1, edges[4], None))]


@functools.cache
def _spans() -> dict[tuple[int, int], np.ndarray]:
    """For a grid of lines along z, where each enters and leaves the closed rock."""
    tris = source.closed_rock()[..., :3]
    hits: dict[tuple[int, int], list[float]] = {}
    lo, hi = np.ceil((tris[..., :2].min(axis=1) - 1e-3) / GRID_M).astype(int), np.floor((tris[..., :2].max(axis=1) - 1e-3) / GRID_M).astype(int)
    for tri, a, b in zip(tris, lo, hi, strict=True):
        if np.any(b < a):
            continue
        ab, ac = tri[1] - tri[0], tri[2] - tri[0]
        area = ab[0] * ac[1] - ab[1] * ac[0]
        if abs(area) < 1e-12:
            continue
        for i in range(a[0], b[0] + 1):
            for j in range(a[1], b[1] + 1):
                x, y = i * GRID_M + 1e-3 - tri[0, 0], j * GRID_M + 1e-3 - tri[0, 1]  # a hair off the grid: never through a corner
                u, v = (x * ac[1] - y * ac[0]) / area, (y * ab[0] - x * ab[1]) / area
                if u >= 0.0 and v >= 0.0 and u + v <= 1.0:
                    hits.setdefault((i, j), []).append(float(tri[0, 2] + u * ab[2] + v * ac[2]))
    return {key: np.sort(np.array(z)) for key, z in hits.items() if len(z) % 2 == 0}


@functools.cache
def _filling() -> np.ndarray:
    """Points inside the rock, ``GRID_M`` apart, with the skin's own along each line."""
    out = []
    for (i, j), z in _spans().items():
        for a, b in z.reshape(-1, 2):
            steps = np.arange(np.ceil(a / GRID_M), np.floor(b / GRID_M) + 1) * GRID_M
            along = np.unique(np.concatenate([[a], steps, [b]]))
            out.append(np.column_stack([np.full(len(along), i * GRID_M), np.full(len(along), j * GRID_M), along]))
    return np.concatenate(out)


def _in(cell: Cell, points: np.ndarray, grain: float = 1e-6) -> np.ndarray:
    return np.all([points @ n <= d + grain for n, d in cell.planes], axis=0)


def _held(cell: Cell) -> np.ndarray:
    """The rock's points in a cell, those just outside a wall brought onto it so the hulls reach it."""
    points = np.concatenate([_filling(), source.closed_rock()[..., :3].reshape(-1, 3)])
    out = [points[_in(cell, points)]]
    for normal, at in cell.planes:
        off = points @ normal - at
        near = points[(off > 0.0) & (off <= 1.01 * GRID_M)]
        onto = near - ((near @ normal) - at)[:, None] * normal
        out.append(onto[_in(cell, onto)])
    return np.concatenate(out)


@functools.cache
def _empty() -> np.ndarray:
    """The grid's points outside the rock, within its box."""
    spans, points = _spans(), source.closed_rock()[..., :3].reshape(-1, 3)
    lo, hi = np.floor(points.min(axis=0) / GRID_M).astype(int), np.ceil(points.max(axis=0) / GRID_M).astype(int)
    levels = np.arange(lo[2], hi[2] + 1) * GRID_M
    out = []
    for i in range(lo[0], hi[0] + 1):
        for j in range(lo[1], hi[1] + 1):
            z = spans.get((i, j), np.zeros(0))
            free = levels[np.searchsorted(z, levels) % 2 == 0]
            out.append(np.column_stack([np.full(len(free), i * GRID_M), np.full(len(free), j * GRID_M), free]))
    return np.concatenate(out)


def _directions() -> np.ndarray:
    steps = np.array([d for d in np.ndindex(5, 5, 5)]) - 2
    steps = steps[np.gcd.reduce(np.abs(steps), axis=1) == 1]
    return unit(steps.astype(float))


@dataclass
class _Share:
    """The rock's points one hull will hold, and the empty points it would hold beside them."""

    cell: str
    held: np.ndarray
    empty: np.ndarray


def _share(cell: str, held: np.ndarray, empty: np.ndarray, ways: np.ndarray) -> _Share:
    reach = (held @ ways.T).max(axis=0)
    lo, hi = held.min(axis=0), held.max(axis=0)
    near = empty[np.all((empty > lo) & (empty < hi), axis=1)]
    return _Share(cell, held, near[np.all(near @ ways.T < reach - 0.25 * GRID_M, axis=1)])


def _halved(share: _Share, ways: np.ndarray) -> tuple[_Share, _Share] | None:
    """The share cut in two along whichever axis and place leaves the least empty space in the two hulls."""
    best, least = None, len(share.empty)
    lo, hi = share.held.min(axis=0), share.held.max(axis=0)
    for axis in range(3):
        for part in (0.25, 0.375, 0.5, 0.625, 0.75):
            at = lo[axis] + part * (hi[axis] - lo[axis])
            low, high = share.held[:, axis] <= at + 0.5 * GRID_M, share.held[:, axis] >= at - 0.5 * GRID_M
            if min(at - lo[axis], hi[axis] - at) < 2.0 * GRID_M or min(low.sum(), high.sum()) < 12:
                continue
            two = _share(share.cell, share.held[low], share.empty, ways), _share(share.cell, share.held[high], share.empty, ways)
            if len(two[0].empty) + len(two[1].empty) < least:
                best, least = two, len(two[0].empty) + len(two[1].empty)
    return best


def split_rock(open_bays: bool) -> list[col.Shape]:
    """The rock's hulls, made anew. ``open_bays``: the fighter bays are ways through it."""
    ways = _directions()
    shares = [_share(cell.name, held, _empty(), ways) for cell in cells(open_bays) if len(held := _held(cell)) >= 8 and np.ptp(held, axis=0).min() > 0.5]
    done: list[_Share] = []
    while shares and len(shares) + len(done) < SHAPES[open_bays]:
        shares.sort(key=lambda s: len(s.empty))
        worst = shares.pop()
        halves = _halved(worst, ways) if len(worst.empty) else None
        if halves is None:
            done.append(worst)
        else:
            shares += halves
    count: dict[str, int] = {}
    out = []
    for share in sorted(shares + done, key=lambda s: (s.cell, tuple(s.held.min(axis=0)))):
        count[share.cell] = count.get(share.cell, 0) + 1
        out.append(col.hull(f"rock_{share.cell}_{count[share.cell]:02d}", np.unique(np.round(share.held, 3), axis=0), strict=False))
    return out


@functools.cache
def _kept() -> dict[str, dict[str, list]]:
    return json.loads(DATA.read_text(encoding="utf-8"))


def rock_shapes(open_bays: bool) -> dict[str, list[col.Shape]]:
    """The rock's hulls as kept, by layer: ``keel`` with the shuttle bay, ``middle`` with the fighter bays, open or shut, and ``crown``."""
    out: dict[str, list[col.Shape]] = {"keel": [], "middle": [], "crown": []}
    for name, points in _kept()["open" if open_bays else "shut"].items():
        cell = name.removeprefix("rock_")
        layer = "crown" if cell.startswith("crown") else "middle" if cell.startswith(("row_", "deck_2", "body")) else "keel"
        corners = np.array(points, dtype=float)
        out[layer].append(col.Shape(name, col.HULL, corners.mean(axis=0), np.eye(3), points=corners, faces=col.hull_faces(corners)))
    return out


def _write(open_bays: bool) -> tuple[str, dict[str, list]]:
    return "open" if open_bays else "shut", {s.name: np.round(s.points, 3).tolist() for s in split_rock(open_bays)}


def main() -> None:
    from concurrent.futures import ProcessPoolExecutor  # noqa: PLC0415

    with ProcessPoolExecutor(2) as pool:
        made = dict(pool.map(_write, (True, False)))
    DATA.parent.mkdir(exist_ok=True)
    DATA.write_text(json.dumps(made, separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")
    print({form: len(shapes) for form, shapes in made.items()})


def bay_is_clear(shapes: Sequence[col.Shape], bay: Bay, half_w: float, half_h: float, rise: float = 0.0) -> bool:
    """Whether a craft of these half sizes can fly straight through a bay, ``rise`` over its middle, without meeting a shape."""
    x, y, z = np.meshgrid(np.linspace(-half_w, half_w, 9), np.linspace(-half_h, half_h, 5), np.arange(-66.0, 46.0, 1.5), indexing="ij")
    points = np.column_stack([x.ravel() + bay.x, y.ravel() + bay.y + rise, z.ravel()])
    return bool(col.gaps(shapes, points).min() > 0.0)


__all__ = ["Cell", "bay_is_clear", "cells", "rock_shapes", "split_rock"]

if __name__ == "__main__":
    main()

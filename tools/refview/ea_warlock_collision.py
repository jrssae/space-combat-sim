#!/usr/bin/env python3
"""Where the EA Warlock's hull is cut so that a convex hull round each piece lies close to it.

The ship is laid on a grid of ``VOXEL_M`` boxes: full where the skin passes or the inside test says so, and for every empty one how
many steps it lies off the ship. A cell is a box of the grid; the hull round the full boxes it holds is good when it holds no empty box
``OPEN_STEPS`` or more off the ship (the gap between a pod and the flank, the room under a fin). A cell that is not good is cut in two,
through its deepest open box, across the axis that leaves the least open space in both halves, and so on down to ``MIN_SIDE`` boxes.
Then neighbors of one damage section are joined again wherever a hull round both is still good, so the cuts made on the way down that
turned out not to be needed are undone.

    python3 tools/refview/ea_warlock_collision.py    # write parts/ea_warlock_data/collision.json
"""

from __future__ import annotations

import dataclasses
import json
import sys
import time
from pathlib import Path

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.core import collision as col
from tools.procgen.parts import ea_warlock_collision as cells
from tools.procgen.parts import ea_warlock_hull as hull
from tools.procgen.parts import ea_warlock_source as source

VOXEL_M = 4.0
OPEN_STEPS = 3  # an empty box this many steps off the ship is open space
MAX_STEPS = 14
MIN_SIDE = 3  # a cell is not cut thinner than this, in boxes
SLAB_M = 115.0  # the search starts from slabs across the ship, no longer than this
SKIN_STEP_M = 2.0
CHUNK = 20000


def _sphere(count: int) -> np.ndarray:
    k = np.arange(count) + 0.5
    polar, turn = np.arccos(1.0 - 2.0 * k / count), np.pi * (1.0 + 5.0**0.5) * k
    return np.stack([np.cos(turn) * np.sin(polar), np.sin(turn) * np.sin(polar), np.cos(polar)], axis=1).astype(np.float32)


WAYS = _sphere(256)  # a hull is measured by how far it reaches along each of these
NEAR = np.array([(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)])
ROUND = np.array([(i, j, k) for i in (-1, 0, 1) for j in (-1, 0, 1) for k in (-1, 0, 1) if (i, j, k) != (0, 0, 0)])


def _grown(full: np.ndarray, steps: np.ndarray) -> np.ndarray:
    """A grid's full boxes and their neighbors."""
    padded = np.pad(full, 1)
    out = full.copy()
    n = full.shape
    for i, j, k in steps:
        out |= padded[1 + i : 1 + i + n[0], 1 + j : 1 + j + n[1], 1 + k : 1 + k + n[2]]
    return out


class Grid:
    """The ship in boxes: ``full``, ``shell`` (the full ones with an empty neighbor) and ``depth`` (an empty one's steps off the ship)."""

    def __init__(self, tris: np.ndarray) -> None:
        solid = cells.Solid(tris, hull.hollows())
        tris = cells.opened(tris, hull.hollows())
        points = tris.reshape(-1, 3)
        self.origin = points.min(axis=0) - VOXEL_M
        shape = np.ceil((points.max(axis=0) - self.origin) / VOXEL_M).astype(int) + 1
        index = np.stack(np.meshgrid(*(np.arange(n) for n in shape), indexing="ij"), axis=-1).reshape(-1, 3)
        self.full = solid.holds(self.middle(index)).reshape(shape)
        skin = np.floor((col.surface_probes(tris, SKIN_STEP_M) - self.origin) / VOXEL_M).astype(int)
        self.full[skin[:, 0], skin[:, 1], skin[:, 2]] = True
        self.shell = self.full & _grown(~self.full, NEAR)
        self.depth = np.where(self.full, 0, MAX_STEPS).astype(np.uint8)
        reached = self.full
        for step in range(1, MAX_STEPS):
            wider = _grown(reached, NEAR if step % 2 else ROUND)
            self.depth[wider & ~reached] = step
            reached = wider

    def middle(self, index: np.ndarray) -> np.ndarray:
        return self.origin + (np.asarray(index) + 0.5) * VOXEL_M


def _reach(points: np.ndarray) -> np.ndarray:
    out = np.full(len(WAYS), -np.inf, dtype=np.float32)
    for k in range(0, len(points), CHUNK):
        out = np.maximum(out, (points[k : k + CHUNK].astype(np.float32) @ WAYS.T).max(axis=0))
    return out


@dataclasses.dataclass
class Cell:
    boxes: list[tuple[np.ndarray, np.ndarray]]  # each from its low box to one past its high box
    reach: np.ndarray
    lo: np.ndarray
    hi: np.ndarray
    open_m3: float = 0.0  # how much open space its hull holds, deeper counted more
    deepest: np.ndarray | None = None
    section: str = ""


def _measure(grid: Grid, cell: Cell) -> None:
    """How much open space a cell's hull holds, and its deepest open box."""
    part = grid.depth[cell.lo[0] : cell.hi[0], cell.lo[1] : cell.hi[1], cell.lo[2] : cell.hi[2]]
    index = np.argwhere(part >= OPEN_STEPS) + cell.lo
    cell.open_m3, cell.deepest = 0.0, None
    if not len(index):
        return
    inside = np.concatenate([(grid.middle(index[k : k + CHUNK]).astype(np.float32) @ WAYS.T <= cell.reach + 1e-3).all(axis=1) for k in range(0, len(index), CHUNK)])
    index = index[inside]
    if len(index):
        deep = grid.depth[index[:, 0], index[:, 1], index[:, 2]].astype(float) - OPEN_STEPS + 1.0
        cell.open_m3, cell.deepest = float(deep.sum()), index[int(deep.argmax())]


def cell_of(grid: Grid, lo: np.ndarray, hi: np.ndarray) -> Cell | None:
    """The cell of a box, drawn in to what it holds of the ship."""
    part = grid.full[lo[0] : hi[0], lo[1] : hi[1], lo[2] : hi[2]]
    if not part.any():
        return None
    held = np.argwhere(part)
    lo, hi = lo + held.min(axis=0), lo + held.max(axis=0) + 1
    part = grid.full[lo[0] : hi[0], lo[1] : hi[1], lo[2] : hi[2]]
    # A hull's corners are among the shell's boxes and the full ones on the box's own sides.
    mark = grid.shell[lo[0] : hi[0], lo[1] : hi[1], lo[2] : hi[2]].copy()
    for side in ((0,), (-1,), (slice(None), 0), (slice(None), -1), (slice(None), slice(None), 0), (slice(None), slice(None), -1)):
        mark[side] |= part[side]
    cell = Cell([(lo, hi)], _reach(grid.middle(np.argwhere(mark) + lo)), lo, hi)
    _measure(grid, cell)
    return cell


def cut(grid: Grid, lo: np.ndarray, hi: np.ndarray, out: list[Cell]) -> None:
    cell = cell_of(grid, np.asarray(lo), np.asarray(hi))
    if cell is None:
        return
    lo, hi = cell.lo, cell.hi
    best: tuple[float, int, list[Cell]] | None = None
    if cell.open_m3 > 0.0:
        for axis in range(3):
            if hi[axis] - lo[axis] < 2 * MIN_SIDE:
                continue
            for at in {int(np.clip(cell.deepest[axis], lo[axis] + MIN_SIDE, hi[axis] - MIN_SIDE)), int((lo[axis] + hi[axis]) // 2)}:
                a_hi, b_lo = hi.copy(), lo.copy()
                a_hi[axis], b_lo[axis] = at, at
                halves = [h for h in (cell_of(grid, lo, a_hi), cell_of(grid, b_lo, hi)) if h is not None]
                left = sum(h.open_m3 for h in halves)
                if best is None or (left, -min(at - lo[axis], hi[axis] - at)) < best[:2]:
                    best = (left, -min(at - lo[axis], hi[axis] - at), halves)
    if best is None:
        out.append(cell)
        return
    for half in best[2]:
        cut(grid, half.lo, half.hi, out)


def joined(grid: Grid, found: list[Cell]) -> list[Cell]:
    """The cells with neighbors of one section put together wherever a hull round both holds no open space."""
    live = list(found)
    changed = True
    while changed:
        changed = False
        live.sort(key=lambda c: float(np.prod(c.hi - c.lo)))
        k = 0
        while k < len(live):
            a = live[k]
            for j, b in enumerate(live):
                if j == k or a.section != b.section or (a.lo > b.hi).any() or (b.lo > a.hi).any():
                    continue
                both = Cell(a.boxes + b.boxes, np.maximum(a.reach, b.reach), np.minimum(a.lo, b.lo), np.maximum(a.hi, b.hi), section=a.section)
                _measure(grid, both)
                if both.open_m3 <= a.open_m3 + b.open_m3:
                    live[k] = both
                    del live[j]
                    k -= j < k
                    a, changed = both, True
                    break
            else:
                k += 1
    return live


def _stations() -> list[float]:
    """Where the first cuts lie along the ship: at the sections' stations, and between them so no slab is longer than ``SLAB_M``."""
    marks = [0.0, hull.BOW_Z, hull.BOOM_Z, hull.FORE_Z, hull.MID_Z, hull.AFT_Z, hull.NECK_Z, hull.BLOCK_Z, hull.BELLS_Z, hull.LENGTH_M]
    out = [0.0]
    for a, b in zip(marks[:-1], marks[1:], strict=True):
        steps = int(np.ceil((b - a) / SLAB_M))
        out += [a + (b - a) * (k + 1) / steps for k in range(steps)]
    return out


def search(tris: np.ndarray) -> tuple[Grid, list[Cell]]:
    start = time.time()
    grid = Grid(tris)
    print(f"grid {grid.full.shape}, {int(grid.full.sum())} full, {time.time() - start:.0f} s", flush=True)
    found: list[Cell] = []
    marks = np.round((np.array(_stations()) - grid.origin[2]) / VOXEL_M).astype(int)
    marks[0], marks[-1] = 0, grid.full.shape[2]
    for z0, z1 in zip(marks[:-1], marks[1:], strict=True):
        cut(grid, np.array([0, 0, z0]), np.array([*grid.full.shape[:2], z1]), found)
        print(f"to {grid.origin[2] + z1 * VOXEL_M:.0f} m: {len(found)} cells, {time.time() - start:.0f} s", flush=True)
    for cell in found:
        cell.section = str(hull.section_at(grid.middle(0.5 * (cell.lo + cell.hi) - 0.5))[0])
    live = joined(grid, found)
    print(f"joined: {len(live)} cells, {sum(c.open_m3 > 0.0 for c in live)} still hold open space, {time.time() - start:.0f} s", flush=True)
    return grid, live


def main() -> int:
    grid, live = search(source.solid())
    live.sort(key=lambda c: (c.section, float(c.lo[2]), float(c.lo[0]), float(c.lo[1])))
    table = [{"section": c.section, "boxes": [[round(float(v), 1) for v in (*(grid.origin + lo * VOXEL_M), *(grid.origin + hi * VOXEL_M))] for lo, hi in c.boxes]}
             for c in live]
    cells.CELLS_FILE.write_text("[\n" + ",\n".join(json.dumps(row) for row in table) + "\n]\n", encoding="utf-8")
    count: dict[str, int] = {}
    for c in live:
        count[c.section] = count.get(c.section, 0) + 1
    print(f"wrote {len(table)} cells to {cells.CELLS_FILE}: {count}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

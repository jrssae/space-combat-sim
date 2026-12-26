"""A capital piece's far mesh (M10-T89): a light stand-in the game draws once the hull is about a hundred pixels long or less.

Godot's import levels of detail cannot thin a hull made of many small boxes (each box keeps its twelve triangles), so a far
Omega still drew 16 to 31 k triangles at 15 km. The far mesh is made from the finished piece alone, so every capital gets one
without its generator knowing:

* **Shape.** The piece's triangles are sampled densely and laid on a grid; the grid's outside is flooded in from its border, so
  everything the flood cannot reach is solid (boxes inside boxes, closed rooms). A distance field signed by that flood, and next
  to the skin by the nearest visible sample's facing, is cut into a watertight skin (``isosurface.extract``) and thinned to the
  class's budget (``decimate``), which keeps the outline (top, side and front views of the far and the full mesh agree, IoU).
* **Paint.** The skin gets an atlas of its own, a few metres a texel, its colour, ORM and glow the mean of what the full hull's
  maps show near each texel on surfaces facing the same way (so a plate's two sides keep their own colours). Only surfaces seen
  from outside count. Its normal map is flat: the skin is drawn faceted.

The piece's manifest entry lists the far mesh in its ``lods`` (the textured mesh's contract): the file, its maps, its triangles
and where the game swaps it in (``from_m`` and ``margin_m``).
"""

from __future__ import annotations

import dataclasses
import json
import math
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from . import far_hollow, far_marks, far_shells, far_smooth, far_stripe
from .budgets import CLASS_BUDGETS
from .color import linear_to_srgb, srgb_to_linear
from .decimate import decimate
from .far_levels import FAR_FROM_LENGTHS, FAR_MARGIN_SHARE, FAR_SUFFIX, STANDARD, FarLevel
from .far_outline import outline_iou
from .far_tips import held_points, outermost
from .geometry import Material, Mesh
from .glb import GlbPrimitive, read_glb, write_glb
from .image import read_png, write_png
from .isosurface import extract
from .open_skin import seen_behind
from .raster import dilate, rasterize
from .textured_mesh import DRIVE_SURFACE, MAP_KEYS, import_sidecar
from .uv_atlas import Chart, Packed, charts_of, pack

FAR_SHARE = 0.03  # of the class's triangle budget: an Omega-size capital (100 k) draws about 3 k far away
MIN_PIECE_TRIANGLES = 200  # a small rotating piece still keeps its shape
GRID_CELLS = 384  # grid cells along the hull's length
GRID_CELLS_PER_M = 1.6  # a smaller hull's grid has this many cells a metre (a cell 0.63 m), down to ``MIN_GRID_CELLS``
MIN_GRID_CELLS = 192  # a fine grid on a small hull keeps details that no far triangle budget can hold (Panama: 4.3 k, outline 0.94)
OUTLINE_MIN = 0.95  # the outline IoU a far mesh keeps in the top, side and front views
BUDGET_STEPS = (1.0, 1.25, 1.5, 2.0)  # a hull whose outline needs more than its class's far triangles gets up to twice them
SAMPLES_PER_CELL = 2  # surface samples along a cell's side
MAX_STEPS = 240  # the most samples along one triangle's longest edge
ATLAS_PX = 1024  # the most a far atlas takes; a smaller piece's is smaller, near FAR_TEXEL_M a texel
MIN_ATLAS_PX = 128
FAR_TEXEL_M = 2.5  # under a pixel's 20th at the swap
ATLAS_FILL = 0.55  # the share of the atlas the charts fill, for the first guess at its texel
CHART_ANGLE_DEG = 66.0  # faces this close to parallel share a chart: few big charts, so the gutters cost little
GUTTER_PX = 2
OUTLINE_LINES, OUTLINE_FOV_DEG = 2160, 70.0  # the outline is compared as a 4K view shows the hull at the swap
THIN_DEPTHS = (1.0, 2.0)  # cells across a part to look for its inside before calling it thin
CLOSE_CELLS = 1  # gaps up to twice this many cells wide are filled
FILL_DEPTH = 0.1  # how far inside a node taken in counts, in cells: the skin passes close by it
MIN_BIT_CELLS = 2.5  # loose bits of skin smaller than this many cells are dropped: under a pixel at the swap
MAX_TUNNELS = 750  # a tunnel through the skin keeps four triangles whatever the thinning does: past this a capital's far triangles are gone
VISIBLE_REACH = (1.0, 2.0)  # a sample is seen from outside when the grid is open this many cells out along its facing
FLAT_NORMAL = (128, 128, 255)
MAX_NODES = 40_000_000  # the most grid nodes a piece's far mesh takes (memory)
FAR_STEPS = 24  # grid steps the field is graded over away from the skin
NEAREST_CHUNK = 2_000_000  # samples per pass of the nearest search, to bound its memory
NEIGHBOUR_REACH = 3  # bake buckets searched around a texel whose own has no paint
SRGB_KEYS = ("albedo", "emissive")
DRIVE_LIT = 1.0 / 255.0  # a texel with this much of a drive's light in it (linear) puts its face on the drive's surface
NO_SURFACE = -1  # a sample that shapes the skin and has no paint to give (``FarCare.prepare``)
HULL_PIECE = "hull"  # the piece the marks are on


@dataclass(frozen=True)
class Samples:
    """Points on a piece's surface: where, which way they face, their UV on the piece's atlas and their surface."""

    position: np.ndarray
    normal: np.ndarray
    uv: np.ndarray
    surface: np.ndarray
    area: np.ndarray | None = None  # the surface each stands for, m2 (``FarCare.by_area``)

    def where(self, keep: np.ndarray) -> Samples:
        return Samples(self.position[keep], self.normal[keep], self.uv[keep], self.surface[keep], None if self.area is None else self.area[keep])


@dataclass(frozen=True)
class FarCare:
    """What a hull may ask of its far mesh beyond the standard one. ``hold_tips`` keeps the skin's outermost points and some round them where
    they are, for a hull whose blades and stalks the thinning would shorten or notch (``held_points``). ``by_area`` weighs the paint by surface, for a hull with many tiny bright faces
    (window panes), which otherwise count as much as the wall round them and run together into a white patch. ``prepare`` changes the samples
    before the skin is cut, given the triangles' corners, the samples and the cell in metres (``far_backing.with_backs``). ``own_shells``
    thins the piece's own closed shells and cuts no skin, for a hull of plain closed parts in an open lattice, which a skin fattens and clogs.
    ``kept`` are boxes whose faces are laid over the skin as they are, and ``marks`` the hull's marks and their atlas to paint in (``FarLevel``), both in the
    piece's frame. ``smooth`` shades and paints it from the hull's own surface (``far_smooth``) and draws it with the hull's own shader, for
    a level that is several hundred pixels long when it takes over. ``hollow`` takes the inside of a hull with open ends as solid
    (``far_hollow``). ``backs`` draws the faces an eye outside sees from behind on their other side too, for a hull of thin sheets, where the
    thinning tears a sheet's two sides apart."""

    hold_tips: bool = False
    by_area: bool = False
    prepare: Callable[[np.ndarray, Samples, float], Samples] | None = None
    own_shells: bool = False
    kept: tuple[tuple[np.ndarray, np.ndarray], ...] = ()
    marks: tuple[Sequence[Mapping[str, Any]], Mapping[str, Any]] | None = None
    smooth: bool = False
    hollow: bool = False
    backs: bool = False


def far_triangles(ship_class: str) -> int:
    """The far mesh's triangles for a hull of ``ship_class``, every piece together."""
    return int(round(CLASS_BUDGETS[ship_class].triangles * FAR_SHARE))


def far_from_m(length_m: float, lengths: float = FAR_FROM_LENGTHS) -> float:
    """Where the game swaps a hull ``length_m`` long to its far mesh, or to a level that takes over ``lengths`` hull lengths off."""
    return round(lengths * float(length_m), 1)


def grid_cells(length_m: float) -> int:
    """The grid's cells along a hull ``length_m`` long: ``GRID_CELLS`` for a hull of 240 m and more, fewer for a smaller one (at
    most half as many), so a small hull's skin has no features finer than its far triangles can follow."""
    return int(min(GRID_CELLS, max(MIN_GRID_CELLS, round(GRID_CELLS_PER_M * float(length_m)))))


def far_name(stem: str, suffix: str = FAR_SUFFIX) -> str:
    return f"{stem}_{suffix}"


def atlas_size(area_m2: float, largest: int = ATLAS_PX, texel_m: float = FAR_TEXEL_M) -> int:
    """The far atlas's side for a skin of ``area_m2``: the power of two near ``texel_m`` a texel, at most ``largest``."""
    want = math.sqrt(max(area_m2, 1.0) / ATLAS_FILL) / texel_m
    return int(min(largest, max(MIN_ATLAS_PX, 2 ** math.ceil(math.log2(max(want, 1.0))))))


def outline_px(length_m: float, from_m: float) -> int:
    """The pixels the hull's length spans at the swap on the outline view (the compare's raster)."""
    k = 0.5 * OUTLINE_LINES / math.tan(math.radians(0.5 * OUTLINE_FOV_DEG))
    return max(32, int(round(k * float(length_m) / max(float(from_m), 1e-6))))


# --- the piece -----------------------------------------------------------------------------------------------------------
def read_piece(path: Path, surfaces: Sequence[Mapping[str, Any]]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The piece's triangles from its glb: corners ``(F, 3, 3)``, corner UVs ``(F, 3, 2)`` and each face's surface index."""
    names = [str(s.get("name", "")) for s in surfaces]
    corners, uvs, owner = [], [], []
    for k, primitive in enumerate(read_glb(path).primitives):
        faces = np.asarray(primitive.indices, dtype=np.int64).reshape(-1, 3)
        if not len(faces):
            continue
        index = names.index(primitive.material) if primitive.material in names else min(k, len(names) - 1)
        corners.append(np.asarray(primitive.positions, dtype=np.float64)[faces])
        uvs.append(np.asarray(primitive.uv, dtype=np.float64)[faces])
        owner.append(np.full(len(faces), index, dtype=np.int64))
    if not corners:
        raise ValueError(f"{path.name}: no triangles")
    return np.concatenate(corners), np.concatenate(uvs), np.concatenate(owner)


def without_backs(corners: np.ndarray, uvs: np.ndarray, owner: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A piece's faces without the backs its sheets were given (``textured_mesh``): a face that lies on an earlier one, turned, with the
    same texels. With both sides sampled at one spot, a sheet has no inside and no outside, and the far skin comes out torn."""
    whole = np.concatenate([corners, uvs], axis=2)
    first = np.lexsort(whole.reshape(-1, 5).T[::-1])
    rank = np.empty(3 * len(whole), dtype=np.int64)
    ordered = whole.reshape(-1, 5)[first]
    rank[first] = np.concatenate([[0], np.cumsum((ordered[1:] != ordered[:-1]).any(axis=1))])
    rank = rank.reshape(-1, 3)  # one number for each corner with its texel

    def turned_to_least(ids: np.ndarray) -> np.ndarray:
        return np.take_along_axis(ids, (ids.argmin(axis=1)[:, None] + np.arange(3)) % 3, axis=1)

    ways = np.concatenate([turned_to_least(rank), turned_to_least(rank[:, ::-1])])
    _, same = np.unique(ways, axis=0, return_inverse=True)
    own, other = same.reshape(2, -1)
    earliest = np.full(int(same.max()) + 1, len(rank))
    np.minimum.at(earliest, own, np.arange(len(rank)))
    keep = earliest[other] >= np.arange(len(rank))
    return corners[keep], uvs[keep], owner[keep]


def sample(corners: np.ndarray, uvs: np.ndarray, owner: np.ndarray, spacing: float, by_area: bool = False) -> Samples:
    """Points on every triangle no further apart than ``spacing`` (a lattice in each triangle, so long thin ones are covered);
    with ``by_area`` each knows its share of its triangle."""
    edges = np.linalg.norm(corners - np.roll(corners, 1, axis=1), axis=2).max(axis=1)
    steps = np.clip(np.ceil(edges / spacing), 1, MAX_STEPS).astype(np.int64)
    normal = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    doubled = np.linalg.norm(normal, axis=1, keepdims=True)
    normal /= np.maximum(doubled, 1e-30)
    out: list[tuple[np.ndarray, ...]] = []
    for k in np.unique(steps):
        faces = np.flatnonzero(steps == k)
        i, j = np.meshgrid(np.arange(k + 1), np.arange(k + 1), indexing="ij")
        keep = (i + j) <= k
        bary = np.stack([i[keep], j[keep], k - i[keep] - j[keep]], axis=1).astype(np.float64) / float(k)
        position = np.einsum("pc,fcx->fpx", bary, corners[faces]).reshape(-1, 3)
        uv = np.einsum("pc,fcx->fpx", bary, uvs[faces]).reshape(-1, 2)
        count = len(bary)
        out.append((position.astype(np.float32), np.repeat(normal[faces], count, axis=0).astype(np.float32), uv.astype(np.float32),
                    np.repeat(owner[faces], count).astype(np.int32), np.repeat(0.5 * doubled[faces, 0] / count, count)))
    joined = [np.concatenate([o[n] for o in out]) for n in range(5)]
    return Samples(*joined[:4], joined[4] if by_area else None)


# --- the shape -----------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Grid:
    lo: np.ndarray
    cell: float
    dims: tuple[int, int, int]

    def index(self, points: np.ndarray) -> np.ndarray:
        return np.clip(np.rint((points - self.lo) / self.cell).astype(np.int64), 0, np.asarray(self.dims) - 1)

    def flat(self, idx: np.ndarray) -> np.ndarray:
        return (idx[..., 0] * self.dims[1] + idx[..., 1]) * self.dims[2] + idx[..., 2]


def grid_for(lo: np.ndarray, hi: np.ndarray, cell: float) -> Grid:
    """A grid of ``cell`` over the box (coarser if it would pass ``MAX_NODES``), two cells of margin round it."""
    cell = max(cell, float(np.prod(hi - lo + 4.0 * cell) / MAX_NODES) ** (1.0 / 3.0))
    start = lo - 2.0 * cell
    dims = tuple(int(n) for n in np.ceil((hi + 2.0 * cell - start) / cell).astype(np.int64) + 1)
    return Grid(start, cell, dims)


def outside(blocked: np.ndarray) -> np.ndarray:
    """The grid nodes reached from its border without crossing a ``blocked`` one (runs along each axis, until nothing grows)."""
    free = ~blocked
    reached = np.zeros_like(blocked)
    for axis in range(3):
        border = [slice(None)] * 3
        for end in (0, -1):
            border[axis] = end
            reached[tuple(border)] = free[tuple(border)]
    while True:
        before = int(reached.sum())
        for axis in range(3):
            f = np.moveaxis(free, axis, -1)
            r = np.moveaxis(reached, axis, -1)
            n = f.shape[-1]
            rows = f.reshape(-1, n)
            run = np.cumsum(~rows, axis=1) + (np.arange(len(rows)) * (n + 1))[:, None]
            hit = np.bincount(run[rows], weights=r.reshape(-1, n)[rows], minlength=len(rows) * (n + 1)) > 0
            grown = np.zeros_like(rows)
            grown[rows] = hit[run[rows]]
            reached = np.moveaxis(grown.reshape(f.shape), -1, axis).copy()
        if int(reached.sum()) == before:
            return reached


def _grown(solid: np.ndarray, cells: int) -> np.ndarray:
    out = solid.copy()
    for axis in range(3):
        for _ in range(cells):
            step = out.copy()
            lo = [slice(None)] * 3
            hi = [slice(None)] * 3
            lo[axis], hi[axis] = slice(1, None), slice(None, -1)
            step[tuple(lo)] |= out[tuple(hi)]
            step[tuple(hi)] |= out[tuple(lo)]
            out = step
    return out


def closed(solid: np.ndarray, cells: int) -> np.ndarray:
    """``solid`` grown by ``cells`` and shrunk back (a cube's reach): its gaps and tunnels up to twice that wide filled."""
    return ~_grown(~_grown(solid, cells), cells) if cells > 0 else solid


def _nearest(grid: Grid, samples: Samples) -> tuple[np.ndarray, np.ndarray]:
    """Per node, the distance to the nearest sample in the eight cells round it (inf: none) and that sample's index."""
    count = int(np.prod(grid.dims))
    best = np.full(count, np.inf)
    which = np.full(count, -1, dtype=np.int64)
    for start in range(0, len(samples.position), NEAREST_CHUNK):
        position = samples.position[start:start + NEAREST_CHUNK].astype(np.float64)
        base = np.floor((position - grid.lo) / grid.cell).astype(np.int64)
        for corner in np.array([[a, b, c] for a in (0, 1) for b in (0, 1) for c in (0, 1)]):
            idx = np.clip(base + corner, 0, np.asarray(grid.dims) - 1)
            node = grid.flat(idx)
            d = np.linalg.norm(position - (grid.lo + idx * grid.cell), axis=1)
            np.minimum.at(best, node, d)
            won = d <= best[node]
            which[node[won]] = start + np.flatnonzero(won)
    return best, which


def flooded(corners: np.ndarray, samples: Samples, cell_m: float, hollow: bool = False) -> tuple[Grid, np.ndarray, np.ndarray, np.ndarray]:
    """A grid of ``cell_m`` over the piece: its nodes with a sample, those the flood from outside reaches, and which samples it sees.
    ``hollow`` takes what only its ends open into as solid (``far_hollow``)."""
    flat = corners.reshape(-1, 3)
    grid = grid_for(flat.min(axis=0), flat.max(axis=0), cell_m)
    blocked = np.zeros(grid.dims, dtype=bool)
    blocked.reshape(-1)[grid.flat(grid.index(samples.position))] = True
    open_ = outside(blocked)
    if hollow:  # sight lines slip through a wall one node thick, so they are drawn past a thicker one
        open_ &= _grown(far_hollow.in_sight(_grown(blocked, 1)), 1)
    seen = np.zeros(len(samples.position), dtype=bool)
    for reach in VISIBLE_REACH:
        seen |= open_.reshape(-1)[grid.flat(grid.index(samples.position + samples.normal * reach * grid.cell))]
    return grid, blocked, open_, seen


def own_shells(corners: np.ndarray, samples: Samples, cell_m: float) -> tuple[np.ndarray, np.ndarray, Grid, np.ndarray, np.ndarray]:
    """The piece's own shells, welded, without those smaller than ``MIN_BIT_CELLS`` cells; the rest as :func:`skin` gives it."""
    grid, _, open_, seen = flooded(corners, samples, cell_m)
    return *without_bits(*far_shells.welded(corners), MIN_BIT_CELLS * grid.cell), grid, open_, seen


def skin(corners: np.ndarray, samples: Samples, cell_m: float,
         hollow: bool = False) -> tuple[np.ndarray, np.ndarray, Grid, np.ndarray, np.ndarray]:
    """The piece's outer skin as ``(vertices, faces)`` on a grid of ``cell_m``, its grid, the open nodes and which samples are
    seen from outside. ``hollow`` takes what only its ends open into as solid (``far_hollow``)."""
    grid, blocked, open_, seen = flooded(corners, samples, cell_m, hollow)
    visible = samples.where(seen)
    best, which = _nearest(grid, visible)
    near = which >= 0

    def node_at(flat: np.ndarray) -> np.ndarray:
        return grid.lo + np.stack(np.unravel_index(flat, grid.dims), axis=1) * grid.cell

    facing = np.ones(len(best))
    at = np.flatnonzero(near)
    facing[at] = np.sign(np.einsum("ij,ij->i", node_at(at) - visible.position[which[at]], visible.normal[which[at]]))
    facing[facing == 0.0] = 1.0
    sign = np.where(open_.reshape(-1), 1.0, np.where(near, facing, -1.0))
    # A plate or mast thinner than a cell has no node inside it: a node beside it whose twin across it is outside too is taken
    # in (both of them, so a tilted plate stays one sheet: the skin keeps diagonal neighbours apart), so the part keeps about
    # a cell's thickness instead of vanishing.
    beside = np.flatnonzero(near & (sign > 0.0) & blocked.reshape(-1))
    thin = np.ones(len(beside), dtype=bool)
    for depth in THIN_DEPTHS:  # a slanted thick wall's node a cell in may round back outside; two cells in it cannot
        across = grid.flat(grid.index(node_at(beside) - visible.normal[which[beside]] * depth * grid.cell))
        thin &= sign[across] > 0.0
    values = sign * np.minimum(best, grid.cell)
    values[beside[thin]] = -FILL_DEPTH * grid.cell  # just inside: the skin hugs the nodes taken in
    values = values.reshape(grid.dims)
    # Gaps and tunnels a couple of cells wide (truss, frames, slots) are filled: under a pixel at the swap, and every hole
    # through the skin is triangles the thinning cannot take away.
    filled = closed(values < 0.0, CLOSE_CELLS) & (values >= 0.0)
    values[filled] = -FILL_DEPTH * grid.cell
    values = farther(values, grid.cell)

    def field(points: np.ndarray) -> np.ndarray:
        idx = np.rint((points - grid.lo) / grid.cell).astype(np.int64)
        inside = np.all((idx >= 0) & (idx < np.asarray(grid.dims)), axis=1)
        out = np.full(len(points), grid.cell)
        k = idx[inside]
        out[inside] = values[k[:, 0], k[:, 1], k[:, 2]]
        return out

    hi = grid.lo + (np.asarray(grid.dims) - 1) * grid.cell
    vertices, faces = extract(field, grid.lo + grid.cell, hi - grid.cell, grid.cell, block=8)
    vertices, faces = without_bits(vertices, faces, MIN_BIT_CELLS * grid.cell)
    return vertices, faces, grid, open_, seen


def tunnels(vertices: np.ndarray, faces: np.ndarray) -> int:
    """How many holes run through a closed skin, all its pieces together (its genus)."""
    edges = len(np.unique(np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1), axis=0))
    used = np.unique(faces)
    parts = len(np.unique(components(faces, len(vertices))[used]))
    return parts - (len(used) - edges + len(faces)) // 2


def farther(values: np.ndarray, cell: float, steps: int = FAR_STEPS) -> np.ndarray:
    """The field away from the skin as a step count: nodes ``n`` grid steps from a node that changes sign next to it read at
    least ``n`` cells over the square root of three (a lower bound on the true distance), so the extraction skips the blocks
    nowhere near the skin."""
    inside = values < 0.0
    edge = np.zeros_like(inside)
    for axis in range(3):
        lo = [slice(None)] * 3
        hi = [slice(None)] * 3
        lo[axis], hi[axis] = slice(1, None), slice(None, -1)
        change = inside[tuple(lo)] != inside[tuple(hi)]
        edge[tuple(lo)] |= change
        edge[tuple(hi)] |= change
    reach = edge.copy()
    out = values.copy()
    for step in range(2, steps + 1):
        grown = _grown(reach, 1)
        ring = grown & ~reach
        out[ring] = np.where(inside[ring], -1.0, 1.0) * max(cell, step * cell / math.sqrt(3.0))
        reach = grown
    out[~reach] = np.where(inside[~reach], -1.0, 1.0) * max(cell, (steps + 1) * cell / math.sqrt(3.0))
    return out


def components(faces: np.ndarray, count: int) -> np.ndarray:
    """Each vertex's connected piece of skin, as the lowest vertex index in it."""
    label = np.arange(count)
    while True:
        low = label[faces].min(axis=1)
        nxt = label.copy()
        for k in range(3):
            np.minimum.at(nxt, faces[:, k], low)
        nxt = nxt[nxt]
        if np.array_equal(nxt, label):
            return label
        label = nxt


def without_bits(vertices: np.ndarray, faces: np.ndarray, smallest_m: float) -> tuple[np.ndarray, np.ndarray]:
    """The skin without its loose pieces smaller than ``smallest_m`` across, or too few faces to close (the thinning's
    leftovers of a part it flattened)."""
    label = components(faces, len(vertices))
    keys, inverse = np.unique(label, return_inverse=True)
    lo = np.full((len(keys), 3), np.inf)
    hi = np.full((len(keys), 3), -np.inf)
    np.minimum.at(lo, inverse, vertices)
    np.maximum.at(hi, inverse, vertices)
    owner = inverse[faces[:, 0]]
    keep = ((hi - lo).max(axis=1) >= smallest_m) & (np.bincount(owner, minlength=len(keys)) >= 4)
    faces = faces[keep[owner]]
    used, faces = np.unique(faces, return_inverse=True)
    return vertices[used], faces.reshape(-1, 3)


# --- the paint -----------------------------------------------------------------------------------------------------------
def _linear(values: np.ndarray) -> np.ndarray:
    return srgb_to_linear(values / 255.0)


def _encoded(values: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(255.0 * linear_to_srgb(np.clip(values, 0.0, 1.0))), 0, 255).astype(np.uint8)


def _facing_bin(normal: np.ndarray) -> np.ndarray:
    axis = np.argmax(np.abs(normal), axis=1)
    return 2 * axis + (normal[np.arange(len(normal)), axis] < 0.0)


def map_values(samples: Samples, files: Sequence[Mapping[str, str]], out_dir: Path) -> dict[str, np.ndarray]:
    """Each map's value under every sample (linear for the colour maps), read from the surfaces' maps (their lighter set when
    there is one: the far atlas is coarser than either)."""
    cache: dict[str, np.ndarray] = {}
    out: dict[str, np.ndarray] = {}
    for key in ("albedo", "orm", "emissive", "band"):
        if key == "band" and not any(names.get("band") for names in files):
            continue
        values = np.zeros((len(samples.position), 3))
        for k, names in enumerate(files):
            mine = samples.surface == k
            if not mine.any() or not names.get(key):
                continue
            name = names[key]
            if name not in cache:
                cache[name] = read_png(out_dir / name)
            image = cache[name]
            h, w = image.shape[:2]
            uv = samples.uv[mine]
            px = np.clip((uv[:, 0] * w).astype(np.int64), 0, w - 1)
            py = np.clip((uv[:, 1] * h).astype(np.int64), 0, h - 1)
            texel = image[py, px][..., :3].astype(np.float64) if image.ndim == 3 else np.repeat(image[py, px][:, None], 3, axis=1)
            values[mine] = _linear(texel) if key in SRGB_KEYS else texel / 255.0
        out[key] = values
    return out


def with_edge_band(values: Mapping[str, np.ndarray], surface: np.ndarray, surfaces: Sequence[Mapping[str, Any]]) -> dict[str, np.ndarray]:
    """``values`` with the edge band painted in where a surface draws it in its shader (``edge_band``, M10-T68's v5: its field in the
    surface's ``band`` map, sampled as ``values["band"]``), and darkened by its world-space tile's ``mean``, so the far mesh's plain
    material shows the paint as the near one does at range."""
    out = {k: np.array(v, copy=True) for k, v in values.items()}
    for k, entry in enumerate(surfaces):
        band = entry.get("edge_band")
        mine = surface == k
        detail = entry.get("world_detail")
        if isinstance(detail, Mapping) and "mean" in detail and mine.any():
            out["albedo"][mine] *= float(detail["mean"])
        if not isinstance(band, Mapping) or "band" not in out or not entry.get("band") or not mine.any():
            continue
        on = mine & (out["band"][:, 0] < float(band.get("threshold", 0.5)))
        out["albedo"][on] *= float(band.get("shade", 1.0))
        out["orm"][on, 1] = np.minimum(1.0, out["orm"][on, 1] + float(band.get("rough", 0.0)))
    return out


def bake(points: np.ndarray, normals: np.ndarray, samples: Samples, values: Mapping[str, np.ndarray], bucket_m: float,
         lo: np.ndarray) -> dict[str, np.ndarray]:
    """Each map at ``points`` (facing ``normals``): the mean of the samples in its bucket facing the same way, else of the
    nearest bucket round it that has some, else of any facing; where nothing is near, the whole piece's mean, but none of a drive's light."""
    keys_of = [k for k in ("albedo", "orm", "emissive", DRIVE_SURFACE, far_stripe.STRIPE_MASK) if k in values]
    stacked = np.concatenate([values[k] for k in keys_of], axis=1)
    cell = np.floor((samples.position - lo) / bucket_m).astype(np.int64)
    span = int(cell.max()) + 2 * NEIGHBOUR_REACH + 2

    def key(c: np.ndarray, facing: np.ndarray) -> np.ndarray:
        c = c + NEIGHBOUR_REACH + 1
        return ((c[:, 0] * span + c[:, 1]) * span + c[:, 2]) * 7 + facing

    tables = []
    for facing in (_facing_bin(samples.normal), np.full(len(cell), 6)):
        keys, inverse = np.unique(key(cell, facing), return_inverse=True)
        sums = np.zeros((len(keys), stacked.shape[1]))
        np.add.at(sums, inverse, stacked if samples.area is None else stacked * samples.area[:, None])
        shares = np.bincount(inverse, minlength=len(keys)) if samples.area is None \
            else np.maximum(np.bincount(inverse, weights=samples.area, minlength=len(keys)), 1e-30)
        tables.append((keys, sums / shares[:, None]))
    anywhere = stacked.mean(axis=0)
    if DRIVE_SURFACE in keys_of:
        first = 3 * keys_of.index(DRIVE_SURFACE)
        anywhere[first:first + 3] = 0.0
    result = np.tile(anywhere, (len(points), 1))
    missing = np.ones(len(points), dtype=bool)
    at = np.floor((points - lo) / bucket_m).astype(np.int64)
    r = NEIGHBOUR_REACH
    offsets = np.array([[a, b, c] for a in range(-r, r + 1) for b in range(-r, r + 1) for c in range(-r, r + 1)])
    offsets = offsets[np.argsort(np.linalg.norm(offsets, axis=1), kind="stable")]
    for (keys, means), facing in zip(tables, (_facing_bin(normals), np.full(len(points), 6)), strict=True):
        for offset in offsets:
            if not missing.any():
                break
            want = np.flatnonzero(missing)
            k = key(at[want] + offset, facing[want])
            slot = np.clip(np.searchsorted(keys, k), 0, len(keys) - 1)
            found = keys[slot] == k
            result[want[found]] = means[slot[found]]
            missing[want[found]] = False
    return {k: result[:, 3 * n:3 * n + 3] for n, k in enumerate(keys_of)}


def drive_faces(faces: np.ndarray, texel_face: np.ndarray, light: np.ndarray) -> np.ndarray:
    """Which of the skin's ``faces`` go on the drive's surface, so the game can dim them with the thrust: those with a drive's ``light``
    (RGB, linear) in one of their texels (``texel_face``: each texel's face), and those round them, into which the maps' coarser levels blur it."""
    lit = np.zeros(len(faces), dtype=bool)
    lit[texel_face[light.max(axis=1) > DRIVE_LIT]] = True
    return np.isin(faces, faces[lit]).any(axis=1)


# --- the thinning ---------------------------------------------------------------------------------------------------------
def thinned(vertices: np.ndarray, faces: np.ndarray, triangles: int, full: tuple[np.ndarray, np.ndarray], res: int,
            smallest_m: float, hold_tips: bool = False) -> tuple[np.ndarray, np.ndarray, dict[str, float]]:
    """The skin thinned to the fewest of ``triangles`` times ``BUDGET_STEPS`` whose outline holds ``OUTLINE_MIN`` in every view
    against ``full`` (else the largest), with its IoU. ``hold_tips`` keeps ``held_points``."""
    tried = []
    v, f = vertices, faces
    for step in sorted(BUDGET_STEPS, reverse=True):
        v, f = decimate(v, f, int(round(triangles * step)), held_points(v) if hold_tips else None)
        v, f = without_bits(v, f, smallest_m)
        tried.append((v, f, outline_iou(full, (v, f), res)))
    for v, f, iou in reversed(tried):
        if min(iou.values()) >= OUTLINE_MIN:
            return v, f, iou
    return tried[0]


def with_kept(vertices: np.ndarray, faces: np.ndarray, corners: np.ndarray, boxes: Sequence[tuple[np.ndarray, np.ndarray]],
              proud_m: float) -> tuple[np.ndarray, np.ndarray]:
    """The skin with the full piece's triangles (``corners``) that lie wholly in one of ``boxes`` laid over it, ``proud_m`` off their own
    plane so the skin does not cover them."""
    for lo, hi in boxes:
        kept = corners[((corners >= lo) & (corners <= hi)).all(axis=(1, 2))]
        if not len(kept):
            raise ValueError(f"no face of the piece lies in the box {tuple(lo)} to {tuple(hi)} that a far level keeps")
        normal = np.cross(kept[:, 1] - kept[:, 0], kept[:, 2] - kept[:, 0])
        kept = kept + proud_m * (normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-30))[:, None, :]
        faces = np.concatenate([faces, np.arange(3 * len(kept)).reshape(-1, 3) + len(vertices)])
        vertices = np.concatenate([vertices, kept.reshape(-1, 3)])
    return vertices, faces


# --- the whole step ------------------------------------------------------------------------------------------------------
def _surface_files(surface: Mapping[str, Any]) -> dict[str, str]:
    low = surface.get("detail", {}).get("low", {}) if isinstance(surface.get("detail"), Mapping) else {}
    out = {key: str(low.get(key, surface[key])) for key in ("albedo", "orm", "emissive")}
    if surface.get("band"):
        out["band"] = str(surface["band"])
    return out


def _far_surface(surface: Mapping[str, Any], stem: str, hull_shader: bool = False) -> dict[str, Any]:
    # The far atlas is one set: no lighter set, and no world-space detail tile (far beyond where it shows), though the hull's shader may stay.
    out = {k: v for k, v in surface.items() if k not in ("detail", "world_detail", "edge_band", "band")}  # the band is baked in its maps
    if hull_shader and "shader" in surface.get("world_detail", {}):
        out["world_detail"] = {"shader": surface["world_detail"]["shader"], "tiles": False}
        if surface["world_detail"].get("lacquer", False):  # its maps carry the hull's
            out["world_detail"]["lacquer"] = True
    out.update({key: f"{stem}_{key}.png" for key in MAP_KEYS})
    out["blend"] = False
    out["transmittance"] = 0.0
    return out


@dataclass(frozen=True)
class Shape:
    """A far mesh before its paint: the thinned skin, how well its outline holds, and what it was cut from."""

    vertices: np.ndarray
    faces: np.ndarray
    iou: dict[str, float]
    cell_m: float
    lo: np.ndarray
    samples: Samples
    seen: np.ndarray


def far_shape(out_dir: Path, entry: Mapping[str, Any], triangles: int, from_m: float, length_m: float, cells: int = GRID_CELLS,
              care: FarCare = FarCare()) -> Shape:
    """The shape of the far mesh ``build_far`` paints, from the same arguments."""
    out_dir = Path(out_dir)
    surfaces = list(entry["surfaces"])
    corners, uvs, owner = read_piece(out_dir / str(entry["file"]), surfaces)
    if entry.get("interior_file"):  # the bays' halls, kept apart for their light (M10-T72), are part of the shape
        inner = read_piece(out_dir / str(entry["interior_file"]), surfaces)
        corners, uvs, owner = (np.concatenate([a, b]) for a, b in zip((corners, uvs, owner), inner, strict=True))
    if entry.get("backs"):
        corners, uvs, owner = without_backs(corners, uvs, owner)
    cell = float(length_m) / cells
    samples = sample(corners, uvs, owner, cell / SAMPLES_PER_CELL, care.by_area)
    if care.prepare is not None:
        samples = care.prepare(corners, samples, cell)
    vertices, faces, grid, _open, seen = own_shells(corners, samples, cell) if care.own_shells else skin(corners, samples, cell, care.hollow)
    if not care.own_shells and (holes := tunnels(vertices, faces)) > MAX_TUNNELS:
        raise ValueError(f"{entry['file']}: its far skin is a sieve of {holes} tunnels, which no thinning can close: skin drawn on one side "
                         "only, with nothing behind it. Give it a back: FarCare(prepare=far_backing.with_backs)")
    full = (corners.reshape(-1, 3), np.arange(len(corners) * 3).reshape(-1, 3))
    vertices, faces, iou = thinned(vertices, faces, triangles, full, outline_px(length_m, from_m), MIN_BIT_CELLS * grid.cell,
                                    care.hold_tips)
    vertices, faces = with_kept(vertices, faces, corners, care.kept, 0.5 * grid.cell)
    if care.smooth:
        hull = samples.where(seen)
        vertices = far_smooth.fitted(vertices, faces, hull.position, hull.normal, grid.cell, hull.area)
        iou = outline_iou(full, (vertices, faces), outline_px(length_m, from_m))
    return Shape(vertices, faces, iou, grid.cell, grid.lo, samples, seen)


def build_far(out_dir: Path, entry: Mapping[str, Any], triangles: int, from_m: float, length_m: float,
              atlas_px: int = ATLAS_PX, cells: int = GRID_CELLS, suffix: str = FAR_SUFFIX,
              care: FarCare = FarCare(), texel_m: float = FAR_TEXEL_M) -> tuple[dict[str, Any], list[Path]]:
    """The far mesh of the piece whose textured-mesh section is ``entry`` (files under ``out_dir``) on a hull ``length_m`` long
    (its grid is ``cells`` along that length, whatever the piece's own size): its ``lods`` entry and the files written. Its
    files are named after the piece's with ``suffix``, which must not be a name the piece's own files already use."""
    shape = far_shape(out_dir, entry, triangles, from_m, length_m, cells, care)
    return paint_far(Path(out_dir), entry, shape, from_m, atlas_px, suffix, care, texel_m)


def paint_far(out_dir: Path, entry: Mapping[str, Any], shape: Shape, from_m: float, atlas_px: int, suffix: str,
              care: FarCare, texel_m: float = FAR_TEXEL_M) -> tuple[dict[str, Any], list[Path]]:
    """``shape`` painted from the piece's maps and written: what ``build_far`` returns."""
    surfaces = list(entry["surfaces"])
    vertices, faces, samples = shape.vertices, shape.faces, shape.samples

    # Every face its own corners: faceted, so the flat normal map shades it as the plates it stands for, or facing as the hull does.
    corner_pos = vertices[faces]
    normal = np.cross(corner_pos[:, 1] - corner_pos[:, 0], corner_pos[:, 2] - corner_pos[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-30)
    visible = samples.where(shape.seen & (samples.surface != NO_SURFACE))
    corner_normals = far_smooth.corner_normals(vertices, faces, visible.position, visible.normal, shape.cell_m, visible.area) if care.smooth \
        else np.repeat(normal[:, None, :], 3, axis=1)
    welded = Mesh(vertices, faces, np.zeros(len(faces), dtype=np.int64), (Material("far", (0.5, 0.5, 0.5)),))  # charts grow over shared edges
    area = 0.5 * float(np.linalg.norm(np.cross(corner_pos[:, 1] - corner_pos[:, 0], corner_pos[:, 2] - corner_pos[:, 0]), axis=1).sum())
    largest, atlas_px = atlas_px, atlas_size(area, atlas_px, texel_m)
    charts = charts_of(welded, CHART_ANGLE_DEG)
    packed = _packed(charts, area, atlas_px, largest)
    atlas_px = packed.atlas_px
    uv01 = packed.face_uv01(len(faces))
    buffers = rasterize(atlas_px, uv01, corner_pos, corner_normals, np.arange(len(faces), dtype=np.int32),
                        np.zeros(len(faces), dtype=np.int32), packed.face_chart(len(faces)), np.zeros((len(faces), 3), dtype=bool))
    dilate(buffers, GUTTER_PX)

    values = with_edge_band(map_values(visible, [_surface_files(s) for s in surfaces], out_dir), visible.surface, surfaces)
    drive = next((k for k, s in enumerate(surfaces) if str(s["name"]).startswith(DRIVE_SURFACE)), None)
    if drive is not None:  # the drive's own light, apart: which of the skin's faces show it
        values[DRIVE_SURFACE] = values["emissive"] * (visible.surface == drive)[:, None]
    if far_stripe.striped(entry):
        values[far_stripe.STRIPE_MASK] = far_stripe.share(visible.uv, visible.surface, [_surface_files(s) for s in surfaces], out_dir)
    texels = np.flatnonzero(buffers.filled.reshape(-1))
    at, facing = buffers.position.reshape(-1, 3)[texels], buffers.normal.reshape(-1, 3)[texels]
    bucket_m = max(1.5 * packed.texel_m, 0.5 * shape.cell_m)
    baked = bake(at, facing, visible, values, bucket_m, shape.lo)
    if care.smooth:
        baked = far_smooth.bake(at, facing, visible.position, visible.normal, {k: values[k] for k in baked}, bucket_m, baked, visible.area)
    if care.marks is not None:
        baked = far_marks.paint(baked, at, facing, packed.texel_m, 2.0 * shape.cell_m, *care.marks, out_dir)
    mean_albedo = baked["albedo"].mean(axis=0)

    stem = far_name(Path(str(entry["file"])).stem, suffix)
    files: list[Path] = []
    maps: dict[str, np.ndarray] = {}
    for key in ("albedo", "orm", "emissive"):
        image = np.zeros((atlas_px * atlas_px, 3), dtype=np.uint8)
        fill = mean_albedo if key == "albedo" else baked[key].mean(axis=0)
        image[:] = _encoded(fill[None, :]) if key in SRGB_KEYS else np.clip(np.rint(fill * 255.0), 0, 255).astype(np.uint8)
        image[texels] = _encoded(baked[key]) if key in SRGB_KEYS else np.clip(np.rint(baked[key] * 255.0), 0, 255).astype(np.uint8)
        maps[key] = image.reshape(atlas_px, atlas_px, 3)
    if far_stripe.striped(entry):
        maps["albedo"] = far_stripe.with_mask(maps["albedo"], texels, baked[far_stripe.STRIPE_MASK])
    maps["normal"] = np.broadcast_to(np.array(FLAT_NORMAL, dtype=np.uint8), (16, 16, 3)).copy()
    for key in MAP_KEYS:
        png = out_dir / f"{stem}_{key}.png"
        files.append(write_png(png, maps[key]))
        sidecar = Path(str(png) + ".import")
        sidecar.write_text(import_sidecar(key), encoding="utf-8", newline="\n")
        files.append(sidecar)

    opaque = next((s for s in surfaces if not s.get("blend", False)), surfaces[0])
    on_drive = np.zeros(len(faces), dtype=bool) if drive is None else drive_faces(faces, buffers.part.reshape(-1)[texels], baked[DRIVE_SURFACE])
    if care.backs:
        behind = np.flatnonzero(seen_behind(corner_pos))
        corner_pos, uv01 = (np.concatenate([v, v[behind, ::-1]]) for v in (corner_pos, uv01))
        corner_normals, on_drive = np.concatenate([corner_normals, -corner_normals[behind, ::-1]]), np.concatenate([on_drive, on_drive[behind]])
    drawn = [(opaque, ~on_drive)] + ([(surfaces[drive], on_drive)] if on_drive.any() else [])
    primitives = [GlbPrimitive(corner_pos[mine].reshape(-1, 3), corner_normals[mine].reshape(-1, 3), uv01[mine].reshape(-1, 2),
                               np.arange(int(mine.sum()) * 3), str(surface["name"])) for surface, mine in drawn]
    files.append(write_glb(out_dir / f"{stem}.glb", primitives, stem))

    lo, hi = vertices.min(axis=0), vertices.max(axis=0)
    lod = {
        "file": f"{stem}.glb",
        "triangles": int(len(corner_pos)),
        "vertices": int(len(corner_pos) * 3),
        "from_m": round(float(from_m), 1),
        "margin_m": round(float(from_m) * FAR_MARGIN_SHARE, 1),
        "aabb_min": [round(float(x), 5) for x in lo],
        "aabb_max": [round(float(x), 5) for x in hi],
        "texel_m": round(float(packed.texel_m), 6),
        "atlas_px": int(atlas_px),
        "map_px": {key: int(maps[key].shape[0]) for key in MAP_KEYS},
        "mean_albedo": [round(float(c), 6) for c in mean_albedo],
        "surfaces": [_far_surface(surface, stem, care.smooth) for surface, _ in drawn],
        "outline_iou": shape.iou,
    }
    if far_stripe.striped(entry):
        lod["livery"] = far_stripe.livery(entry)
    return lod, files


def _packed(charts: list[Chart], area: float, atlas_px: int, largest: int) -> Packed:
    """The charts packed on the atlas, made larger (up to ``largest``) while a small hull's many charts do not fit its gutters."""
    while True:
        try:
            return pack(charts, math.sqrt(area / (ATLAS_FILL * atlas_px * atlas_px)), atlas_px, GUTTER_PX)
        except ValueError:
            if atlas_px >= largest:
                raise
            atlas_px *= 2


def piece_shares(entries: Mapping[str, Mapping[str, Any]], total: int) -> dict[str, int]:
    """The far triangles of each piece: the total split by the pieces' full triangles, less the backs, each at least ``MIN_PIECE_TRIANGLES``."""
    full = {name: max(int(e["mesh"]["triangles"]) - int(e["mesh"].get("backs", 0)), 1) for name, e in entries.items()}
    whole = float(sum(full.values()))
    return {name: max(MIN_PIECE_TRIANGLES, int(round(total * n / whole))) for name, n in full.items()}


def add_far_meshes(out_dir: Path, manifest: dict[str, Any], ship_class: str, atlas_px: int = ATLAS_PX,
                   cells: int = GRID_CELLS, length_m: float | None = None, suffix: str = FAR_SUFFIX,
                   triangles: int | None = None, care: FarCare | Mapping[str, FarCare] = FarCare(),
                   levels: Sequence[FarLevel] = STANDARD) -> list[Path]:
    """Writes every piece's far mesh, or its ``levels`` from the nearest to the farthest, into ``out_dir`` and lists it in the piece's ``mesh.lods`` (in ``manifest``, changed in
    place); returns the files written. Every piece has one, a rotating one too, posed with its piece. ``length_m`` is the
    whole's length when the manifest has no ``dimensions_m`` (the station's); ``triangles`` the pieces' total when it is not
    the class's; ``care`` what this hull asks beyond the standard far mesh, or each piece by its name."""
    pieces: dict[str, Any] = manifest["pieces"]
    length = float(length_m) if length_m is not None else float(manifest["dimensions_m"]["length"])
    files: list[Path] = []
    standard = triangles if triangles is not None else far_triangles(ship_class)
    shares = [piece_shares(pieces, level.triangles or standard) for level in levels]
    for name, piece in pieces.items():
        asked = care.get(name, FarCare()) if isinstance(care, Mapping) else care
        lods = []
        for level, share in zip(levels, shares, strict=True):
            named = suffix if level.suffix == FAR_SUFFIX else level.suffix
            lod, written = build_far(out_dir, piece["mesh"], share[name], far_from_m(length, level.lengths), length, atlas_px,
                                     level.cells or cells, named, _care_of(level, asked, manifest, out_dir) if name == HULL_PIECE else asked)
            lods.append(lod)
            files += written
        piece["mesh"]["lods"] = lods
    return files


# ``care`` with what ``level`` asks for the hull piece, moved from the authored frame into the piece's.
def _care_of(level: FarLevel, care: FarCare, manifest: Mapping[str, Any], out_dir: Path) -> FarCare:
    if level.kept:
        offset = np.asarray(manifest.get("centroid_offset", (0.0, 0.0, 0.0)), dtype=np.float64)
        care = dataclasses.replace(care, kept=tuple((np.asarray(lo) - offset, np.asarray(hi) - offset) for lo, hi in level.kept))
    if level.marks:
        hardpoints = json.loads((Path(out_dir) / "hardpoints.json").read_text(encoding="utf-8"))
        care = dataclasses.replace(care, marks=(hardpoints["marks"], hardpoints["mark_atlas"]))
    return care


def add_far_mesh(out_dir: Path, manifest: dict[str, Any], ship_class: str, atlas_px: int = ATLAS_PX,
                 cells: int = GRID_CELLS, care: FarCare = FarCare(), triangles: int | None = None,
                 texel_m: float = FAR_TEXEL_M) -> list[Path]:
    """The far mesh of a hull drawn as one mesh (the manifest's own ``mesh``, the raider strike carrier's), listed in its
    ``mesh.lods`` (``manifest`` changed in place); returns the files written. ``care`` is what this hull asks beyond the standard one,
    ``triangles`` its budget when it is not the class's, ``texel_m`` what a texel spans on a small craft, which is swapped much nearer."""
    length = float(manifest["dimensions_m"]["length"])
    lod, files = build_far(out_dir, manifest["mesh"], triangles or far_triangles(ship_class), far_from_m(length), length, atlas_px, cells, care=care,
                           texel_m=texel_m)
    manifest["mesh"]["lods"] = [lod]
    return files


def without_heavier(out_dir: Path, manifest: dict[str, Any], files: Sequence[Path]) -> list[Path]:
    """Drops every far mesh and level in ``manifest`` that is no lighter than its piece (a small rotor of a few boxes), with its files, and
    returns the ``files`` left. The game then draws the piece itself at every distance."""
    dropped: set[Path] = set()
    for piece in manifest["pieces"].values():
        mesh = piece["mesh"]
        for lod in [lod for lod in mesh["lods"] if int(lod["triangles"]) >= int(mesh["triangles"])]:
            mesh["lods"].remove(lod)
            names = [str(lod["file"]), *(str(surface[key]) for surface in lod["surfaces"] for key in MAP_KEYS)]
            dropped |= {Path(out_dir) / name for name in (*names, *(f"{name}.import" for name in names))}
    for path in dropped:
        path.unlink(missing_ok=True)
    return [path for path in files if path not in dropped]


__all__ = ["FAR_FROM_LENGTHS", "atlas_size", "FAR_MARGIN_SHARE", "FAR_SHARE", "FAR_SUFFIX", "FarCare", "add_far_mesh", "add_far_meshes", "build_far", "far_from_m", "far_name",
           "far_triangles", "grid_cells", "held_points", "outline_iou", "outermost", "outline_px", "piece_shares", "sample", "skin", "with_edge_band", "with_kept"]

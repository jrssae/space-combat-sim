"""Makes the asteroid base's committed source models from the author's download (thing:6528463, JH1984, CC BY-SA).

The download is a print model of 1,972,660 triangles: a hollow rock in two halves with pin holes inside, six parked craft and parts
buried in the rock. This writes two smaller STLs, in the download's own units and axes (z up, the shuttle bay toward +y):

* ``rock.stl``: the rock as one closed skin with no inside. The five fighter bays and the shuttle bay are filled up to the rock's own
  surface, roughened as the rock round them is, so the generator can cut them open again (or leave them shut);
* ``buildings.stl``: the three towers and their dishes, untouched. The door slabs, the bay's frame and the hinges are simple shapes the
  generator builds (``tools/procgen/parts/ea_asteroid_base_works.py``).

Usage: ``.venv/bin/python -m tools.refview.ea_asteroid_base_prepare references/EA_Asteroid_Base.stl assets/source/ea_asteroid_base``
(about two minutes).
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

from ..procgen.core import isosurface
from ..procgen.core.decimate import decimate
from ..procgen.core.plating import value_noise
from ..procgen.core.stl_clean import shell_labels, welded
from .refview import read_stl

CELL = 0.5  # the voxels' size, in the file's units
LO, SIZE = np.array([-84.0, -59.0, -3.0]), np.array([340, 290, 310])
SKIN_CELL, SKIN_TRIANGLES = 0.75, 120_000
FIGHTER_BAYS = ((-35.9, 47.5), (-2.1, 47.5), (31.5, 47.5), (-16.7, 62.3), (16.2, 62.3))  # their middles, x and z
SHUTTLE_BAY = (2.0, 28.15)
SLIT_Y = 27.0  # on the shuttle bay's side a hollow by the openings deeper than this is a gap between parts, not the rock's shape
ROCK_SIZES, SLAB_SIZE = (306_928, 351_334), 22_616  # the shells' triangles: the two halves, and the slab on the shuttle bay's side
TOWER_SIZE, DISH_SIZE = 1_110, 1_488


def shells(tris: np.ndarray) -> list[np.ndarray]:
    """The model's connected shells, faces without area left out."""
    vertices, faces = welded(tris)
    labels = shell_labels(faces, len(vertices))
    order = np.argsort(labels, kind="stable")
    ends = np.flatnonzero(np.diff(labels[order])) + 1
    return [vertices[faces[k]] for k in np.split(order, ends)]


def _bounds(shell: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    return shell.reshape(-1, 3).min(axis=0), shell.reshape(-1, 3).max(axis=0)


def surface_voxels(tris: np.ndarray) -> np.ndarray:
    """The voxels the triangles pass through, from points spread over each closer than half a voxel."""
    out = np.zeros(SIZE, dtype=bool)
    longest = np.linalg.norm(tris - np.roll(tris, 1, axis=1), axis=2).max(axis=1)
    steps = np.clip(np.ceil(longest / (0.45 * CELL)).astype(int), 1, 400)
    for step in np.unique(steps):
        i, j = np.meshgrid(np.arange(step + 1), np.arange(step + 1), indexing="ij")
        inside = i + j <= step
        weights = np.stack([i[inside], j[inside], step - i[inside] - j[inside]], axis=1) / step
        group = tris[steps == step]
        batch = max(1, 4_000_000 // len(weights))
        for start in range(0, len(group), batch):
            points = np.einsum("ab,nbc->nac", weights, group[start:start + batch]).reshape(-1, 3)
            at = np.floor((points - LO) / CELL).astype(int)
            out[tuple(at[np.all((at >= 0) & (at < SIZE), axis=1)].T)] = True
    return out


def flood(free: np.ndarray, seed: np.ndarray) -> np.ndarray:
    """Every free voxel reached from the seed through free ones."""
    out, before = seed & free, -1
    while before != (before := int(out.sum())):
        for axis in range(3):
            for flip in (False, True):
                a = np.moveaxis(np.flip(out, axis) if flip else out, axis, 0)
                b = np.moveaxis(np.flip(free, axis) if flip else free, axis, 0)
                for k in range(1, len(a)):
                    a[k] |= a[k - 1] & b[k]
    return out


def in_fighter_bay(x: np.ndarray, z: np.ndarray, pad: float) -> np.ndarray:
    out = np.zeros(x.shape, dtype=bool)
    for bx, bz in FIGHTER_BAYS:
        out |= np.maximum(abs(z - bz) / (5.6 + pad), abs(x - bx) / (14.1 + 1.3 * pad) + abs(z - bz) / (5.6 + pad) * 0.42) < 1.0
    return out


def in_shuttle_bay(x: np.ndarray, z: np.ndarray, half_w: float, half_h: float) -> np.ndarray:
    high = abs(z - SHUTTLE_BAY[1]) / half_h
    return np.maximum(high, abs(x - SHUTTLE_BAY[0]) / half_w + 0.3 * high) < 1.0


def solid_rock(surface: np.ndarray) -> np.ndarray:
    """The rock as a solid: what the outside does not reach once the openings are stopped up and every hollow the print shell closes in
    on all six sides counts as inside."""
    axes = [LO[k] + CELL * (np.arange(SIZE[k]) + 0.5) for k in range(3)]
    x, z = np.meshgrid(axes[0], axes[2], indexing="ij")
    stopped = surface.copy()
    stopped[:, (axes[1] > -20.0) & (axes[1] < 30.0)] |= in_fighter_bay(x, z, 0.8)[:, None, :]
    stopped[:, (axes[1] > -17.0) & (axes[1] < 30.0)] |= in_shuttle_bay(x, z, 29.6, 12.2)[:, None, :]
    seen = np.zeros(SIZE, dtype=np.uint8)
    for axis in range(3):
        seen += np.maximum.accumulate(surface, axis)
        seen += np.flip(np.maximum.accumulate(np.flip(surface, axis), axis), axis)
    stopped |= seen == 6
    edge = np.zeros(SIZE, dtype=bool)
    edge[[0, -1]] = edge[:, [0, -1]] = edge[:, :, [0, -1]] = True
    return ~flood(~stopped, edge)


def _blur(a: np.ndarray, sigma: float) -> np.ndarray:
    reach = int(3.0 * sigma + 1.0)
    kernel = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2)
    kernel /= kernel.sum()
    for axis in range(2):
        a = np.apply_along_axis(lambda line: np.convolve(line, kernel, "same"), axis, a)
    return a


def shut(solid: np.ndarray, toward: int, openings: np.ndarray, middle: int, shift: int, slits: int = 0) -> np.ndarray:
    """The solid with its openings on one side (``toward`` -1 or +1 along y) filled to a height field eased in from the rock round them
    and roughened with that of the rock ``shift`` voxels higher up. ``slits``: hollows by the openings deeper than this are filled too."""
    layers = np.moveaxis(solid, 1, 0)[::-1 if toward > 0 else 1]  # layer 0 is the outermost
    has = layers.any(axis=0)
    height = np.where(has, layers.argmax(axis=0), 0).astype(float)
    if slits:
        near = _blur(openings.astype(float), 9.0) > 0.03
        openings = openings | (near & has & (height > slits))
        openings = openings | (near & (_blur(openings.astype(float), 1.2) > 0.2))
    known = has & ~openings
    share = known.astype(float)
    filled = np.where(known, height, height[known].mean())
    for sigma in (24.0, 12.0, 6.0, 3.0):
        weight = _blur(share, sigma)
        filled = np.where(~known & (weight > 0.02), _blur(np.where(known, height, 0.0), sigma) / np.maximum(weight, 1e-9), filled)
    for _ in range(400):
        mean = 0.25 * (np.roll(filled, 1, 0) + np.roll(filled, -1, 0) + np.roll(filled, 1, 1) + np.roll(filled, -1, 1))
        filled = np.where(known, height, mean)
    rough = np.where(known, np.clip(height - _blur(np.where(has, height, filled), 7.0), -7.0, 7.0), 0.0)
    ease = np.clip((_blur(openings.astype(float), 2.5) - 0.35) / 0.5, 0.0, 1.0)
    top = np.where(openings, filled + np.roll(rough, shift, axis=1) * ease, height)
    depth = np.arange(len(layers))[:, None, None]
    layers = (layers | (openings & (depth >= top) & (depth <= middle))) & ~(openings & (depth < top))
    return np.moveaxis(layers[::-1 if toward > 0 else 1], 0, 1)


def rock_skin(solid: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The solid's skin as a closed mesh: smoothed over a voxel, the flat sheet on the shuttle bay's side roughened."""
    soft = solid.astype(np.float32)
    kernel = np.exp(-0.5 * (np.arange(-3, 4) / 0.9) ** 2)
    for axis in range(3):
        soft = sum(w * np.roll(soft, k - 3, axis) for k, w in enumerate(kernel / kernel.sum()))

    def field(points: np.ndarray) -> np.ndarray:
        x, y, z = points.T
        zone = np.clip((z - 14.0) / 6.0, 0, 1) * np.clip((98.0 - z) / 8.0, 0, 1) * np.clip((62.0 - abs(x - 8.0)) / 10.0, 0, 1) * np.clip((y - 20.0) / 8.0, 0, 1)
        across = points * [1.0, 0.3, 1.0]
        push = sum(amount * (value_noise(across, size, seed) - 0.5) for amount, size, seed in ((4.0, 8.0, 5), (2.6, 3.6, 6), (1.1, 1.8, 7)))
        at = (points + np.stack([0.0 * push, push * zone, 0.0 * push], axis=1) - LO) / CELL - 0.5
        low = np.clip(np.floor(at).astype(int), 0, SIZE - 2)
        part = np.clip(at - low, 0.0, 1.0)
        value = np.zeros(len(points))
        for corner in np.ndindex(2, 2, 2):
            weight = np.prod(np.where(corner, part, 1.0 - part), axis=1)
            value += weight * soft[tuple((low + corner).T)]
        return 2.0 * (0.62 - value)

    inside = np.argwhere(solid)
    vertices, faces = isosurface.extract(field, LO + CELL * inside.min(axis=0) - 1.0, LO + CELL * inside.max(axis=0) + 2.0, SKIN_CELL, slack=3.5)
    return decimate(vertices, faces, SKIN_TRIANGLES)


def write_stl(path: Path, tris: np.ndarray, title: str) -> None:
    """A binary STL, as small as the format gets."""
    data = np.zeros(len(tris), dtype=[("normal", "<f4", 3), ("corners", "<f4", (3, 3)), ("spare", "<u2")])
    data["corners"] = tris
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    data["normal"] = normal / np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(title.encode("ascii")[:80].ljust(80) + np.uint32(len(tris)).tobytes() + data.tobytes())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("download", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    found = shells(read_stl(args.download)[0].astype(np.float64))
    sizes = [len(s) for s in found]
    rock = [found[k] for k, n in enumerate(sizes) if n in ROCK_SIZES or n == SLAB_SIZE]
    # A tower is told from the buried copy of its base by its height: the copy is a flat plate.
    towers = [s for s, n in zip(found, sizes, strict=True) if n == TOWER_SIZE and min(_bounds(s)[1] - _bounds(s)[0]) > 15.0]
    dishes = [s for s, n in zip(found, sizes, strict=True) if n == DISH_SIZE and _bounds(s)[1][0] < 0.0]
    if (len(rock), len(towers), len(dishes)) != (3, 3, 3):
        raise SystemExit(f"not the model this was written for: {len(rock)} rocks, {len(towers)} towers, {len(dishes)} dishes")
    credit = "EA asteroid base, JH1984, thing 6528463, CC BY-SA; cleaned"
    write_stl(args.out / "buildings.stl", np.concatenate(towers + dishes), credit)
    solid = solid_rock(surface_voxels(np.concatenate(rock)))
    axes = [LO[k] + CELL * (np.arange(SIZE[k]) + 0.5) for k in range(3)]
    x, z = np.meshgrid(axes[0], axes[2], indexing="ij")
    middle = int((6.0 - LO[1]) / CELL)
    fighters = in_fighter_bay(x, z, 1.0)
    solid = shut(solid, -1, fighters, middle, -44)
    solid = shut(solid, 1, fighters | in_shuttle_bay(x, z, 30.2, 12.6), SIZE[1] - middle, 60, int(SIZE[1] - (SLIT_Y - LO[1]) / CELL))
    corner = np.zeros(SIZE, dtype=bool)
    corner[0, 0, 0] = True
    middle_of_it = np.zeros(SIZE, dtype=bool)
    middle_of_it[tuple(((np.array([0.0, 0.0, 75.0]) - LO) / CELL).astype(int))] = True
    vertices, faces = rock_skin(~flood(~flood(solid, middle_of_it), corner))
    if isosurface.edge_faults(faces):
        raise SystemExit("the rock's skin is not closed")
    write_stl(args.out / "rock.stl", vertices[faces], credit)
    print(f"rock {len(faces)} triangles, buildings {sum(map(len, towers + dishes))}")


if __name__ == "__main__":
    main()

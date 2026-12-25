"""Measure the Victory class's source model into the generator's table (``parts/isa_victory_data/faces.json``): for each of its triangles
whether a view from outside meets its front or its back (:func:`seen`; the hangar behind its door and the deck under the boom are looked at
from within, :func:`lane`), and whether it is the floor or the wall of a window (:func:`windows`): the model's windows are flat-floored
pockets of 1 to 40 m2 in its skin.

The frame is the ship's: x to starboard, y up from the middle of its box, z aft from the nose.

    .venv/bin/python3 -m tools.refview.isa_victory_measure           # the windows and the hangar again, the views from outside as they were
    .venv/bin/python3 -m tools.refview.isa_victory_measure --faces   # look at the model from outside again (about three minutes)
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from tools.procgen.core import stl_clean
from tools.procgen.parts import isa_victory_source as source
from tools.refview.minbari_sharlin_measure import _screen, _ways
from tools.refview.raster import rasterize

LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by Badhaircut55 "
    "(https://www.thingiverse.com/thing:4297684), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
VIEWS = ((120, 12, 1.4), (30, 10, 0.8))  # how many views from all round, in how many jobs, and the meters a pixel
WORKERS = 6
BACK_PIXELS, BACK_SHARE = 3, 0.05  # a back is seen when it shows in more pixels than this, and in this share of the face's
LANE_LO, LANE_HI, LANE_VIEWS, LANE_PX_M = (-52.0, -372.0, 868.0), (52.0, -254.0, 1600.0), 60, 0.25  # the room round the deck and the hall
FLAT_DEG, FLOOR_M2, WALL_M2, STEEP_COS = 12.0, (1.0, 40.0), 12.0, 0.6
CLOSED_SHARE = 0.93  # of a floor's rim, how much walls stand on


def _met(job: tuple[np.ndarray, float]) -> tuple[np.ndarray, np.ndarray]:
    """How many pixels each triangle shows its front and its back in, over some parallel views."""
    ways, px = job
    tris, _ = source.reference()
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    front, back = np.zeros(len(tris)), np.zeros(len(tris))
    for way in ways:
        screen, width, height = _screen(tris, way, px)
        _, index = rasterize(screen, width, height)
        pixels = np.bincount(index[index >= 0], minlength=len(tris))
        facing = normal @ way < 0.0
        front += pixels * facing
        back += pixels * ~facing
    return front, back


def seen() -> tuple[np.ndarray, np.ndarray]:
    """Which triangles views from outside meet, from their front and from their back."""
    jobs = [(_ways(n)[k::parts], px) for n, parts, px in VIEWS for k in range(parts)]
    with ProcessPoolExecutor(WORKERS) as pool:
        met = list(pool.map(_met, jobs))
    front, back = (sum(m[k] for m in met) for k in (0, 1))
    return front > 0, (back > BACK_PIXELS) & (back > BACK_SHARE * (front + back))


def lane() -> np.ndarray:
    """Which triangles the deck, the open door and the hall behind it show: the faces of the room round them that look toward a view, met
    by many parallel views of that room alone, with the door's leaves away. The leaves count as seen."""
    tris, shell = source.reference()
    lo, hi = source.boxes(tris, shell)
    leaves = np.array([source.name_of(a, b) == "door" for a, b in zip(lo, hi, strict=True)])[shell]
    near = np.flatnonzero(((tris.min(axis=1) < LANE_HI) & (tris.max(axis=1) > LANE_LO)).all(axis=1) & ~leaves)
    room = tris[near]
    normal, out = np.cross(room[:, 1] - room[:, 0], room[:, 2] - room[:, 0]), leaves.copy()
    for way in _ways(LANE_VIEWS):
        facing = np.flatnonzero(normal @ way < 0.0)
        met = np.unique(rasterize(*_screen(room[facing], way, LANE_PX_M))[1])
        out[near[facing[met[met >= 0]]]] = True
    return out


def _joined(count: int, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """A number per item, the same for items a pair joins."""
    parent = np.arange(count)
    while True:
        pa, pb = parent[a], parent[b]
        differ = pa != pb
        if not differ.any():
            return np.unique(parent, return_inverse=True)[1]
        np.minimum.at(parent, np.maximum(pa, pb)[differ], np.minimum(pa, pb)[differ])
        while not np.array_equal(up := parent[parent], parent):
            parent = up


def windows() -> tuple[np.ndarray, np.ndarray]:
    """The triangles of the windows' floors and of their walls: a flat patch whose rim is walls that rise from it all round."""
    tris, _ = source.reference()
    vertices, faces = stl_clean.welded(tris, source.WELD_M)
    cross = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    double = np.linalg.norm(cross, axis=1)
    area, normal, middle = 0.5 * double, cross / np.maximum(double, 1e-12)[:, None], tris.mean(axis=1)
    ends = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    keys, owner = ends[:, 0] * len(vertices) + ends[:, 1], np.tile(np.arange(len(faces)), 3)
    order = np.argsort(keys, kind="stable")
    _, first, uses = np.unique(keys[order], return_index=True, return_counts=True)
    a, b, edge = owner[order][first[uses == 2]], owner[order][first[uses == 2] + 1], ends[order][first[uses == 2]]
    cos = (normal[a] * normal[b]).sum(axis=1)
    soft = (cos > np.cos(np.radians(FLAT_DEG))) | (area[a] < 1e-7) | (area[b] < 1e-7)
    patch = _joined(len(faces), a[soft], b[soft])
    count = int(patch.max()) + 1
    size = np.bincount(patch, area)
    facing = np.stack([np.bincount(patch, normal[:, k] * area) for k in range(3)], axis=1) / np.maximum(size, 1e-9)[:, None]
    long = np.linalg.norm(vertices[edge[:, 0]] - vertices[edge[:, 1]], axis=1)
    rises = (((middle[b] - middle[a]) * normal[a]).sum(axis=1) > 0.0) & (cos < STEEP_COS) & ~soft
    walled, rim = np.zeros(count), np.zeros(count)
    for side in (a, b):
        np.add.at(walled, patch[side[~soft]], long[~soft] * rises[~soft])
        np.add.at(rim, patch[side[~soft]], long[~soft])
    lone = np.repeat(uses != 2, uses)
    np.add.at(rim, patch[owner[order][lone]], np.linalg.norm(vertices[ends[order][lone][:, 0]] - vertices[ends[order][lone][:, 1]], axis=1))
    floors = (size > FLOOR_M2[0]) & (size < FLOOR_M2[1]) & (np.linalg.norm(facing, axis=1) > 0.98) & (walled > CLOSED_SHARE * rim)
    walls = np.zeros(count, dtype=bool)
    for one, other in ((a, b), (b, a)):
        walls[patch[other[floors[patch[one]] & rises]]] = True
    walls &= (size < WALL_M2) & ~floors
    return floors[patch], walls[patch]


def main() -> int:
    path = source.DATA / "faces.json"
    tris, _ = source.reference()
    floor, wall = windows()
    if "--faces" in sys.argv:
        front, back = seen()
    else:
        source.flags.cache_clear()
        front, back = (source.flags()[k] for k in ("front", "back"))
    front = front | lane()
    print(f"{len(tris)} triangles, {int(front.sum())} seen from the front, {int(back.sum())} from the back; windows: {int(floor.sum())} floor and {int(wall.sum())} wall triangles")
    data = {"_licence": LICENCE, "triangles": len(tris), "front": source.pack(front), "back": source.pack(back), "floor": source.pack(floor), "wall": source.pack(wall)}
    path.write_text(json.dumps(data) + "\n", encoding="utf-8", newline="\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

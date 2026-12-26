"""Open skin: places on a drawn mesh where the nearest face to the eye is turned away from it.

The game draws one side of each triangle, so there the eye looks straight through the panel at whatever stands behind it: an
overhang without an underside, a plate without a back. The mesh is looked at square on from many directions all round; at every
pixel the nearest face of all must be one that faces the eye. Clear glass is drawn from both sides and never counts as open.

``python3 -m tools.procgen.core.open_skin <asset>... | all [--generated DIR] [--json FILE]`` lists the places on built assets.
"""

from __future__ import annotations

import argparse
import json
import sys
from collections.abc import Callable, Iterator
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from .glb import read_glb
from .silhouette import _runs

SPIRAL = 24  # directions besides the cube's 26 faces, edges, and corners
PIXELS = 1400  # across the mesh's longest side
FINEST_PX_M = 0.02
CUBE_WAYS = 26  # the first ways of ``directions``: along the cube's faces, edges, and corners
QUICK_PIXELS = 10  # the least place of a quick look, twice the smallest one the grid can show
# The turn from one way of the spiral to the next, pi (1 + sqrt 5), and half of it, as cosine and sine: written out, so that a build
# that asks what is open looks the same ways on every machine.
GOLDEN, GOLDEN_HALF = (-0.7373688780783203, -0.6754902942615232), (0.3623748900804798, -0.9320324238132277)
LEAN = 5.0  # a leaning way goes this far along its axis for each step off it
GAP_M = 0.02  # a face turned away counts only when it stands this far ahead of the next face turned to the eye
PLACE_M = 1.0  # open points within about this of each other (or two pixels, on a big hull) are one place
LEAST_M2 = 0.05  # a smaller place is a slit nobody sees
BATCH_PIXELS = 4_000_000
JOBS = 4
EDGE_ON = 1e-6  # a face this near edge on shows neither side
FAR_RAD = 0.0028  # on a far mesh a place counts when it is this wide seen from where that mesh comes in: two pixels at 1080 lines
SIGHT_PX_M, SIGHT_PIXELS = 0.05, 4  # how finely a generator asks what is in sight, and how much of a face makes it seen


@dataclass(frozen=True)
class Place:
    """One open place: its open area seen from the worst direction, the way that eye looks, and the box round what it
    sees open."""

    area_m2: float
    looking: tuple[float, float, float]
    lo: tuple[float, float, float]
    hi: tuple[float, float, float]
    faces: tuple[int, ...]

    def __str__(self) -> str:
        box = " to ".join("(" + ", ".join(f"{v:.1f}" for v in p) + ")" for p in (self.lo, self.hi))
        return f"{self.area_m2:.2f} m2 at {box}, seen looking ({', '.join(f'{v:.2f}' for v in self.looking)})"


def directions(spiral: int = SPIRAL) -> np.ndarray:
    """The ways the eye looks: along the cube's faces, edges, and corners, nearly along the length (into bells and open ends), and
    ``spiral`` more spread evenly over the sphere."""
    cube = np.array([d for d in np.ndindex(3, 3, 3) if d != (1, 1, 1)], dtype=float) - 1.0
    (x, z), (c, s) = GOLDEN_HALF, GOLDEN
    rest = np.zeros((spiral, 3))
    for k in range(spiral):
        up = 1.0 - (2.0 * k + 1.0) / spiral
        out = (1.0 - up * up) ** 0.5
        rest[k] = x * out, up, z * out
        x, z = x * c - z * s, x * s + z * c
    return np.concatenate([cube / np.sqrt((cube * cube).sum(axis=1))[:, None], _leaning(2), rest])


def _leaning(axis: int) -> np.ndarray:
    """Eight ways round each end of an axis, 11 degrees off it or a little more: the ones that look deep into a tube."""
    out = []
    for end in (-LEAN, LEAN):
        for u, v in np.ndindex(3, 3):
            if (u, v) != (1, 1):
                out.append(np.insert(np.array([u - 1.0, v - 1.0]), axis, end))
    d = np.array(out)
    return d / np.sqrt((d * d).sum(axis=1))[:, None]


def _nearest(flat: np.ndarray, depth: np.ndarray, faces: np.ndarray, size: tuple[int, int]) -> tuple[np.ndarray, np.ndarray]:
    """The nearest of ``faces`` at every pixel (its depth, its number or -1). ``flat``: corners in pixels, ``depth``: along the eye."""
    near, who = np.full(size[0] * size[1], np.inf), np.full(size[0] * size[1], -1, dtype=np.int64)
    if not len(faces):
        return near, who
    box = np.prod(np.ptp(flat[faces], axis=1) + 2.0, axis=1)
    for batch in np.split(faces, np.flatnonzero(np.diff(np.cumsum(box) // BATCH_PIXELS)) + 1):
        of, at, z = _pixels(flat[batch], depth[batch], size)
        ahead = z < near[at]
        at, z, face = at[ahead], z[ahead], batch[of[ahead]]
        np.minimum.at(near, at, z)
        first = z == near[at]
        who[at[first][::-1]] = face[first][::-1]  # of equals the first face named
    return near, who


def _pixels(tri: np.ndarray, depth: np.ndarray, size: tuple[int, int]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Every pixel whose middle a triangle covers: which triangle, the pixel's number, and the depth there."""
    y0 = np.clip(np.ceil(tri[:, :, 1].min(axis=1) - 0.5).astype(np.int64), 0, size[0])
    y1 = np.clip(np.floor(tri[:, :, 1].max(axis=1) - 0.5).astype(np.int64), -1, size[0] - 1)
    of, y = _runs(y0, np.maximum(y1, y0 - 1))
    middle, rows = y + 0.5, tri[of]
    left, right = np.full(len(y), np.inf), np.full(len(y), -np.inf)
    for i, j in ((0, 1), (1, 2), (2, 0)):
        a, b = rows[:, i], rows[:, j]
        met = (np.minimum(a[:, 1], b[:, 1]) <= middle) & (np.maximum(a[:, 1], b[:, 1]) >= middle) & (a[:, 1] != b[:, 1])
        x = a[met, 0] + (b[met, 0] - a[met, 0]) * (middle[met] - a[met, 1]) / (b[met, 1] - a[met, 1])
        left[met], right[met] = np.minimum(left[met], x), np.maximum(right[met], x)
    ok = left <= right
    of, y, left, right = of[ok], y[ok], left[ok], right[ok]
    x0 = np.clip(np.ceil(left - 0.5 - 1e-6).astype(np.int64), 0, size[1])
    x1 = np.clip(np.floor(right - 0.5 + 1e-6).astype(np.int64), -1, size[1] - 1)
    # The depth runs evenly over a flat face: each row's depth at x = 0, and the step from one pixel to the next.
    e1, e2 = tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
    d1, d2 = depth[:, 1] - depth[:, 0], depth[:, 2] - depth[:, 0]
    det = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
    good = np.abs(det) > 1e-9
    det = np.where(good, det, 1.0)
    across, up = (d1 * e2[:, 1] - d2 * e1[:, 1]) / det, (d2 * e1[:, 0] - d1 * e2[:, 0]) / det
    x1 = np.where(good[of], np.maximum(x1, x0 - 1), x0 - 1)
    start = depth[of, 0] + (0.5 - tri[of, 0, 0]) * across[of] + (y + 0.5 - tri[of, 0, 1]) * up[of]
    row, x = _runs(x0, x1)
    return of[row], y[row] * size[1] + x, start[row] + x * across[of][row]


def _along(points: np.ndarray, way: np.ndarray) -> np.ndarray:
    """How far each point lies along ``way``: a plain sum, the same bits on every machine."""
    return points[..., 0] * way[0] + points[..., 1] * way[1] + points[..., 2] * way[2]


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.sqrt((n * n).sum(axis=1)), 1e-12)[:, None]


def _seen_along(tris: np.ndarray, way: np.ndarray, px_m: float) -> tuple[np.ndarray, np.ndarray, tuple[int, int], tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """The skin square on from an eye looking along ``way``: its corners in pixels, their depth, the picture's size, and its frame."""
    right = np.cross(way, np.array([0.0, 1.0, 0.0]) if abs(way[1]) < 0.9 else np.array([1.0, 0.0, 0.0]))
    right /= np.sqrt((right * right).sum())
    up = np.cross(right, way)
    flat = np.stack([_along(tris, right), _along(tris, up)], axis=2)
    low = flat.reshape(-1, 2).min(axis=0)
    flat = (flat - low) / px_m + 1.0
    size = tuple(int(v) + 2 for v in np.ceil(flat.reshape(-1, 2).max(axis=0))[::-1])
    return flat, _along(tris, way), size, (right, up, low)


def _each(work: Callable[[np.ndarray], Any], ways: np.ndarray, threads: int) -> list[Any]:
    """``work`` done for every direction, in order."""
    with ThreadPoolExecutor(max(1, threads)) as pool:
        return list(pool.map(work, ways))


def lattice(half: int = 2) -> np.ndarray:
    """Directions through the points of a cube's surface grid, ``half`` steps from its middle to a side (98 for two steps), and 16
    leaning off each axis. Only square roots, so a build that asks what is in sight gets the same answer on every machine."""
    d = np.array([v for v in np.ndindex(*(2 * half + 1,) * 3) if max(abs(k - half) for k in v) == half], dtype=float) - half
    return np.concatenate([d / np.sqrt((d * d).sum(axis=1))[:, None]] + [_leaning(axis) for axis in range(3)])


def in_sight(tris: np.ndarray, candidates: np.ndarray, px_m: float = SIGHT_PX_M, least_px: int = SIGHT_PIXELS, threads: int = JOBS) -> np.ndarray:
    """Which of the ``candidates`` (a mask over the closed skin ``tris``) an eye outside sees from some direction: a generator that
    leaves out faces shut inside the hull must still draw these."""
    tris = np.asarray(tris, dtype=float)
    normal = _normals(tris)

    def look(way: np.ndarray) -> np.ndarray:
        flat, depth, size, _ = _seen_along(tris, way, px_m)
        toward = np.flatnonzero(_along(normal, way) < -EDGE_ON)
        # Only what stands over a candidate can cover it.
        mine = flat[toward[candidates[toward]]]
        if not len(mine):
            return np.zeros(len(tris), dtype=np.int64)
        lo, hi = mine.reshape(-1, 2).min(axis=0), mine.reshape(-1, 2).max(axis=0)
        near = np.all((flat[toward].max(axis=1) >= lo) & (flat[toward].min(axis=1) <= hi), axis=1)
        _, who = _nearest(flat, depth, toward[near], size)
        return np.bincount(who[who >= 0], minlength=len(tris))

    most = np.zeros(len(tris), dtype=np.int64)
    for seen in _each(look, lattice(), threads):
        most = np.maximum(most, seen)
    return candidates & (most >= least_px)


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


def seen_behind(tris: np.ndarray, glass: np.ndarray | None = None, px_m: float = 0.0, threads: int = JOBS) -> np.ndarray:
    """Which faces of a skin an eye outside sees from behind: all that :func:`open_places` finds open, from its own ways and from the
    ``lattice``'s. A generator that draws a model's thin sheets or hollow parts must draw these from both sides."""
    tris = np.asarray(tris, dtype=float)
    out = np.zeros(len(tris), dtype=bool)
    for place in open_places(tris, glass, np.concatenate([directions(), lattice()]), px_m, threads=threads):
        out[list(place.faces)] = True
    return out


def _look(tris: np.ndarray, normal: np.ndarray, glass: np.ndarray, way: np.ndarray, px_m: float, gap_m: float) -> tuple[np.ndarray, np.ndarray]:
    """What one eye looking along ``way`` sees open: at each open pixel the face and the point on it."""
    flat, depth, size, frame = _seen_along(tris, way, px_m)
    facing = _along(normal, way)
    front, _ = _nearest(flat, depth, np.flatnonzero((facing < -EDGE_ON) | glass), size)
    back, who = _nearest(flat, depth, np.flatnonzero((facing > EDGE_ON) & ~glass), size)
    open_ = ((who >= 0) & (back < front - gap_m)).reshape(size)
    # A pixel counts with all four of its neighbours: a seam one pixel wide is the grid's, not a hole.
    core = np.zeros_like(open_)
    core[1:-1, 1:-1] = open_[1:-1, 1:-1] & open_[:-2, 1:-1] & open_[2:, 1:-1] & open_[1:-1, :-2] & open_[1:-1, 2:]
    grown = core.copy()
    grown[1:] |= core[:-1]
    grown[:-1] |= core[1:]
    grown[:, 1:] |= core[:, :-1]
    grown[:, :-1] |= core[:, 1:]
    at = np.flatnonzero(grown.reshape(-1) & (who >= 0))
    right, up, low = frame
    pixel = (np.stack([at % size[1], at // size[1]], axis=1) + 0.5 - 1.0) * px_m + low
    return who[at], pixel[:, :1] * right + pixel[:, 1:] * up + back[at][:, None] * way


def open_places(tris: np.ndarray, glass: np.ndarray | None = None, ways: np.ndarray | None = None, px_m: float = 0.0,
                gap_m: float = GAP_M, least_m2: float = LEAST_M2, threads: int = JOBS) -> list[Place]:  # fmt: skip
    """Where the skin ``tris`` (n, 3, 3) is open, the largest place first. ``glass``: which faces are drawn from both sides."""
    tris = np.asarray(tris, dtype=float)
    glass = np.zeros(len(tris), dtype=bool) if glass is None else glass
    ways = directions() if ways is None else ways
    px_m = px_m or max(FINEST_PX_M, float(np.ptp(tris.reshape(-1, 3), axis=0).max()) / PIXELS)
    normal = _normals(tris)
    views = _each(lambda way: _look(tris, normal, glass, way, px_m, gap_m), ways, threads)
    faces, points = np.concatenate([f for f, _ in views]), np.concatenate([p for _, p in views])
    if not len(faces):
        return []
    view = np.repeat(np.arange(len(ways)), [len(f) for f, _ in views])
    group = _grouped(points, max(PLACE_M, 2.0 * px_m))
    area = np.bincount(group * len(ways) + view, minlength=(group.max() + 1) * len(ways)).reshape(-1, len(ways)) * px_m**2
    out = []
    for g in np.flatnonzero(area.max(axis=1) >= least_m2):
        worst, mine = int(np.argmax(area[g])), group == g
        lo, hi = points[mine].min(axis=0), points[mine].max(axis=0)
        out.append(Place(float(area[g, worst]), tuple(ways[worst].tolist()), tuple(lo.tolist()), tuple(hi.tolist()), tuple(np.unique(faces[mine]).tolist())))
    return sorted(out, key=lambda p: -p.area_m2)


def _grouped(points: np.ndarray, cell_m: float) -> np.ndarray:
    """Which place each open point belongs to: points in the same or in touching cells of ``cell_m`` are one place."""
    cells, of = np.unique(np.floor(points / cell_m).astype(np.int64), axis=0, return_inverse=True)
    index = {tuple(c): i for i, c in enumerate(cells.tolist())}
    group, count = np.full(len(cells), -1), 0
    for start in range(len(cells)):
        if group[start] >= 0:
            continue
        group[start], todo = count, [start]
        while todo:
            x, y, z = cells[todo.pop()].tolist()
            for dx, dy, dz in np.ndindex(3, 3, 3):
                k = index.get((x + dx - 1, y + dy - 1, z + dz - 1))
                if k is not None and group[k] < 0:
                    group[k] = count
                    todo.append(k)
        count += 1
    return group[of.reshape(-1)]


def corners_of(path: Path) -> tuple[np.ndarray, np.ndarray]:
    """A built mesh's triangles and which of them are glass."""
    tris, glass = [], []
    for p in read_glb(path).primitives:
        t = np.asarray(p.positions, dtype=float)[np.asarray(p.indices, dtype=np.int64)].reshape(-1, 3, 3)
        tris.append(t)
        glass.append(np.full(len(t), bool(p.blend)))
    return np.concatenate(tris), np.concatenate(glass)


def as_drawn(folder: Path) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """A built asset as the game draws it whole, near (with the halls behind its bay mouths) and ``far``: every piece where it stands
    at rest, with its props (doors, the bays behind them), as triangles and which of them are glass."""
    manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8")) if (folder / "manifest.json").exists() else {}
    pieces = manifest.get("pieces") or ({"hull": manifest} if "mesh" in manifest else {})
    out: dict[str, list[tuple[np.ndarray, np.ndarray]]] = {"near": [], "far": []}
    for piece in pieces.values():
        mesh = piece["mesh"]
        near = [mesh["file"]] + [mesh[key] for key in ("interior_file",) if mesh.get(key)]
        far = [lod["file"] for lod in mesh.get("lods", [])][-1:]
        for level, files in (("near", near), ("far", far)):
            for name in files:
                tris, glass = corners_of(folder / name)
                out[level].append((tris + np.asarray(piece.get("pivot", (0.0, 0.0, 0.0))), glass))
        for tris, glass, near_m in _props(folder, piece):
            out["near"].append((tris, glass))
            if mesh.get("lods") and near_m > mesh["lods"][-1]["from_m"]:  # a door is drawn as far as its hull
                out["far"].append((tris, glass))
    return {level: (np.concatenate([t for t, _ in parts]), np.concatenate([g for _, g in parts])) for level, parts in out.items() if parts}


def _props(folder: Path, piece: dict[str, Any]) -> Iterator[tuple[np.ndarray, np.ndarray, float]]:
    """A piece's props where they stand at rest (``core/near_props``): the copies of each kind in each section as triangles, which of them
    are glass, and how far off they are drawn, m."""
    props = piece.get("props")
    if not props:
        return
    origins = {s["name"]: np.asarray(s["origin"]) for s in piece["mesh"]["sections"]}
    pivot = np.asarray(piece.get("pivot", (0.0, 0.0, 0.0)))
    for group in props["groups"]:
        kind = props["kinds"][group["kind"]]
        tris, glass = corners_of(folder / kind["file"])
        for flat in group["transforms"]:  # the basis' columns, then the place
            basis = np.asarray(flat[:9]).reshape(3, 3)
            yield tris @ basis + np.asarray(flat[9:]) + origins[group["section"]] + pivot, glass, float(kind.get("near_m", props["near_m"]))


def built_open(folder: Path, threads: int = JOBS, quick: bool = False) -> dict[str, list[Place]]:
    """Where a built asset is open, near and far (``as_drawn``). ``quick``: from the 26 cube directions and half as sharp, for the suite,
    which goes over every hull; a hull's own build is looked at in full."""
    out = {}
    for level, (tris, glass) in as_drawn(folder).items():
        least = LEAST_M2 if level == "near" else max(LEAST_M2, (FAR_RAD * _far_from_m(folder)) ** 2)
        px_m = max(2.0 * FINEST_PX_M, 2.0 * float(np.ptp(tris.reshape(-1, 3), axis=0).max()) / PIXELS) if quick else 0.0
        least = max(least, QUICK_PIXELS * px_m**2)
        out[level] = open_places(tris, glass, directions(0)[:CUBE_WAYS] if quick else None, px_m, least_m2=least, threads=threads)
    return out


def _far_from_m(folder: Path) -> float:
    """How far off an asset's last mesh comes in, m: the nearest of its pieces'."""
    manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
    pieces = manifest.get("pieces") or {"hull": manifest}
    return min((float(p["mesh"]["lods"][-1].get("from_m", 0.0)) for p in pieces.values() if p.get("mesh", {}).get("lods")), default=0.0)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="open_skin", description="Lists where built hulls are open: a panel seen through from behind.")
    parser.add_argument("assets", nargs="+")
    parser.add_argument("--generated", type=Path, default=Path("assets/generated"))
    parser.add_argument("--jobs", type=int, default=JOBS)
    parser.add_argument("--top", type=int, default=12)
    parser.add_argument("--json", type=Path)
    args = parser.parse_args(argv)
    names = sorted(d.name for d in args.generated.iterdir() if d.is_dir()) if args.assets == ["all"] else args.assets
    found: dict[str, list[Place]] = {}
    for name in names:
        for level, places in built_open(args.generated / name, args.jobs).items():
            found[f"{name} {level}"] = places
            print(f"{name} {level}: {len(places)} open place(s), {sum(p.area_m2 for p in places):.1f} m2", flush=True)
            for place in places[: args.top]:
                print(f"    {place}", flush=True)
    if args.json:
        args.json.write_text(json.dumps({k: [[p.area_m2, p.looking, p.lo, p.hi, len(p.faces)] for p in v] for k, v in found.items()}))
    return 1 if any(found.values()) else 0


if __name__ == "__main__":
    sys.exit(main())

"""Measure what stands on the faces of the Omega's drum: the lattices, pipes and boxes the triangle budget has no room for, for the
generator to paint (``parts/ea_omega_relief.py``).

Reads the Agamemnon model in the ship's frame (gitignored, on the maintainer's machine) and writes ``drum_relief.json``: per face, each
small part standing on it as a flat shape in the face's own plane, with its height. Nothing of the model's mesh or its paint is copied: a
bar is a rectangle round its measured extent, a plate its outline in at most eight corners, a bent pipe or an open frame a few boxes on a
half meter grid. One quarter is measured (starboard, upper arm); the drum's other three are its mirror images.

    python3 -m tools.refview.omega_relief
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.procgen.parts import ea_omega_relief as relief  # noqa: E402
from tools.refview.hull_measure import connected_parts  # noqa: E402

MODEL = ROOT / "references" / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_omega_data" / "drum_relief.json"
DRUM_Z = (545.0, 873.0)
LARGEST_M = 60.0  # longer than this is the drum's own structure, except a rail
RAIL_M = 5.0  # a rail or a slat: long, and no wider than this
SMALLEST_M2 = 1.2  # about two of the drum's texels
FILLED = 0.62  # a part covering less of its outline than this is a frame or a pipe, measured as boxes
GRID_M, MOST_BOXES = 0.5, 14
STEPPED_M2, STEP_M = 40.0, 0.5  # a plate this big is measured level by level, those this much apart: a door in its frame
BRACE_M = 3.0  # the widest slanted bar
TURN_DEG = 8.0  # edges within this of one another run the same way


def turn(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """How far ``b`` turns left of ``a``, both flat."""
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def outline(points: np.ndarray) -> np.ndarray:
    """The convex outline round flat ``points``, counter-clockwise."""
    pts = np.unique(points.round(3), axis=0)
    if len(pts) < 3:
        return pts

    def half(seq: np.ndarray) -> list[np.ndarray]:
        out: list[np.ndarray] = []
        for p in seq:
            while len(out) > 1 and turn(out[-1] - out[-2], p - out[-2]) <= 1e-9:
                out.pop()
            out.append(p)
        return out[:-1]

    return np.array(half(pts) + half(pts[::-1]))


def area(ring: np.ndarray) -> float:
    x, y = ring[:, 0], ring[:, 1]
    return 0.5 * abs(float(x @ np.roll(y, -1) - y @ np.roll(x, -1)))


def rectangle(ring: np.ndarray) -> np.ndarray:
    """The smallest rectangle round a convex outline."""
    best = None
    for a, b in zip(ring, np.roll(ring, -1, 0), strict=True):
        if np.linalg.norm(b - a) < 1e-6:
            continue
        u = (b - a) / np.linalg.norm(b - a)
        w = np.array([-u[1], u[0]])
        p, q = ring @ u, ring @ w
        size = float(np.ptp(p) * np.ptp(q))
        if best is None or size < best[0]:
            best = size, np.array([p.min() * u + q.min() * w, p.max() * u + q.min() * w, p.max() * u + q.max() * w, p.min() * u + q.max() * w])
    return best[1]


def fewer(ring: np.ndarray, most: int = 8) -> np.ndarray:
    """An outline thinned to ``most`` corners, the least telling dropped first."""
    ring = ring.copy()
    while len(ring) > most:
        a, c = np.roll(ring, 1, 0), np.roll(ring, -1, 0)
        ring = np.delete(ring, int(np.argmin(np.abs(turn(ring - a, c - a)))), axis=0)
    return ring


def covered(tris: np.ndarray, lo: np.ndarray, shape: tuple[int, int]) -> np.ndarray:
    """Which cells of a ``GRID_M`` grid the part's flattened triangles cover."""
    x = lo[0] + (np.arange(shape[0]) + 0.5) * GRID_M
    y = lo[1] + (np.arange(shape[1]) + 0.5) * GRID_M
    hit = np.zeros(shape, dtype=bool)
    for t in tris:
        if area(t) < 1e-4:
            continue
        i, j = (slice(*np.searchsorted(line, (t[:, k].min(), t[:, k].max()))) for k, line in enumerate((x, y)))
        at = np.stack(np.meshgrid(x[i], y[j], indexing="ij"), -1)
        e = [turn(t[(k + 1) % 3] - t[k], at - t[k]) for k in range(3)]
        hit[i, j] |= (np.min(e, axis=0) >= -1e-9) | (np.max(e, axis=0) <= 1e-9)
    return hit


def boxes(hit: np.ndarray, lo: np.ndarray) -> list[np.ndarray]:
    """The covered cells as the fewest boxes a greedy search finds, the biggest first."""
    if hit.shape[0] > hit.shape[1]:  # the search tries every pair of rows: the short way
        return [box[:, ::-1][::-1] for box in boxes(hit.T, lo[::-1])]
    left, out = hit.copy(), []
    while left.any() and len(out) < MOST_BOXES:
        best = (0, None)
        for i in range(left.shape[0]):
            wide = np.full(left.shape[1], True)
            for j in range(i, left.shape[0]):
                wide &= left[j]
                if not wide.any():
                    break
                edges = np.flatnonzero(np.diff(np.concatenate([[0], wide.astype(int), [0]])))
                runs = edges[1::2] - edges[::2]
                k = int(np.argmax(runs))
                size = int(runs[k]) * (j - i + 1)
                if size > best[0]:
                    best = size, (i, j + 1, int(edges[2 * k]), int(edges[2 * k + 1]))
        if best[0] * GRID_M**2 < SMALLEST_M2:
            break
        i0, i1, j0, j1 = best[1]
        left[i0:i1, j0:j1] = False
        x0, x1, y0, y1 = lo[0] + i0 * GRID_M, lo[0] + i1 * GRID_M, lo[1] + j0 * GRID_M, lo[1] + j1 * GRID_M
        out.append(np.array([[x0, y0], [x1, y0], [x1, y1], [x0, y1]]))
    return out


def creases(at: np.ndarray) -> np.ndarray:
    """A part's own edges (n, 2, 3): not those between two triangles of one flat face."""
    normal = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    meets: dict[tuple, list[np.ndarray]] = {}
    for tri, n in zip(at.round(2), normal, strict=True):
        for k in range(3):
            meets.setdefault(tuple(sorted((tuple(tri[k]), tuple(tri[(k + 1) % 3])))), []).append(n)
    return np.array([edge for edge, sides in meets.items() if len(sides) == 1 or min(float(sides[0] @ n) for n in sides[1:]) < 0.98]).reshape(-1, 2, 3)


def directions(at: np.ndarray) -> list[float]:
    """The ways a part's long edges run, in radians, the most edge first: along the ship, up the face, or a brace's slant."""
    edges = creases(at)[..., :2]
    e = edges[:, 1] - edges[:, 0]
    long = np.hypot(*e.T)
    e, long = e[long > 2.0], long[long > 2.0]
    angle = np.degrees(np.arctan2(e[:, 1], e[:, 0])) % 180.0
    ways: list[tuple[float, float]] = []
    while len(angle):
        off = np.abs((angle - angle[int(np.argmax(long))] + 90.0) % 180.0 - 90.0)
        same = off < TURN_DEG
        ways.append((float(long[same].sum()), float(angle[int(np.argmax(long))])))
        angle, long = angle[~same], long[~same]
    return [np.radians(a) for _, a in sorted(ways, reverse=True)[:4]] or [0.0]


def as_boxes(at: np.ndarray) -> list[np.ndarray]:
    """An open frame, a pipe or a brace as boxes, along each way its edges run: the slanted ones only where they are long."""
    flat, ways = at[..., :2], directions(at)
    square = [w for w in ways if min(w % (0.5 * np.pi), 0.5 * np.pi - w % (0.5 * np.pi)) < np.radians(TURN_DEG)]
    out: list[np.ndarray] = []
    for way in ways if not square else [*[w for w in ways if w not in square], 0.0]:
        spin = np.array([[np.cos(way), -np.sin(way)], [np.sin(way), np.cos(way)]])
        turned = flat @ spin
        lo = turned.reshape(-1, 2).min(0) - 0.5 * GRID_M
        size = tuple(int(np.ceil(e)) + 1 for e in (turned.reshape(-1, 2).max(0) - lo) / GRID_M)
        for box in boxes(covered(turned, lo, size), lo):
            long, wide = sorted((np.ptp(box[:, 0]), np.ptp(box[:, 1])), reverse=True)
            if way == 0.0 or (long > 4.0 * wide and wide < BRACE_M):
                out.append(box @ spin.T)
    return out


def floors(at: np.ndarray) -> list[tuple[float, np.ndarray]]:
    """A big part's flat tops, lowest first, each with its height and its triangles: a door's frame, and what stands in it."""
    normal = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    size = np.linalg.norm(normal, axis=1)
    out = np.flatnonzero(normal[:, 2] > 0.9 * size)
    height = at[..., 2].mean(1)
    found: list[tuple[float, np.ndarray]] = []
    for k in out[np.argsort(height[out])]:
        if found and height[k] - found[-1][0] < STEP_M:
            found[-1] = (found[-1][0], np.append(found[-1][1], k))
        else:
            found.append((float(height[k]), np.array([k])))
    return [(h, at[idx]) for h, idx in found if 0.5 * size[idx].sum() > SMALLEST_M2]


def shapes(at: np.ndarray) -> list[tuple[float, np.ndarray]]:
    """One part, its triangles (n, 3, 3) as (along the ship, up the face, out of it), as the outlines to paint, each with its height."""
    flat, top = at[..., :2], float(at[..., 2].max())
    ring = outline(flat.reshape(-1, 2))
    if len(ring) < 3 or area(ring) < SMALLEST_M2:
        return []
    box = rectangle(ring)
    whole = box if area(ring) > 0.9 * area(box) else fewer(ring)
    if min(np.linalg.norm(box[1] - box[0]), np.linalg.norm(box[2] - box[1])) < 2.0 * GRID_M:
        return [(top, box)]
    lo = ring.min(0) - 0.5 * GRID_M
    size = tuple(int(np.ceil(e)) + 1 for e in (ring.max(0) - lo) / GRID_M)
    cells = covered(flat, lo, size).sum() * GRID_M**2
    if cells < FILLED * area(ring):
        return [(top, b) for b in as_boxes(at)]
    if area(ring) > STEPPED_M2:
        levels = floors(at)
        if len(levels) > 1:
            return [(levels[0][0], whole), *((height, b) for height, tris in levels[1:] for b in as_boxes(tris))]
    return [(top, whole)]


def measured() -> dict[str, list]:
    model = np.load(MODEL)
    middle = model.mean(1)
    model = model[(middle[:, 2] > DRUM_Z[0]) & (middle[:, 2] < DRUM_Z[1]) & (middle[:, 0] > 0.0) & (middle[:, 1] > -40.0)]
    found: dict[str, list] = {name: [] for name in relief.FACES}
    for part in connected_parts(model):
        points = np.asarray(part, dtype=float).reshape(-1, 3)
        extent = np.sort(np.ptp(points, axis=0))
        if extent[2] > LARGEST_M and extent[1] > RAIL_M:
            continue
        for name, face in relief.FACES.items():
            at = face.local(points)
            mid = 0.5 * (at.min(0) + at.max(0))
            if not (face.z[0] <= mid[0] <= face.z[1] and face.span[0] <= mid[1] <= face.span[1] and face.reach[0] <= mid[2] <= face.reach[1]):
                continue
            for top, ring in shapes(at.reshape(-1, 3, 3)):
                found[name].append([round(top, 1), *(round(float(c), 1) for c in ring.reshape(-1))])
            break
    return found


def write(out: Path, faces: dict[str, list]) -> None:
    """The faces' shapes as a data file of the ship's (``ea_omega_data``), each face's lowest first."""
    faces = {name: sorted(rows) for name, rows in faces.items()}
    for name, rows in faces.items():
        print(f"{name}: {len(rows)} shapes")
    licence = json.loads(OUT.with_name("drum_arms.json").read_text(encoding="utf-8"))["_licence"]
    body = ",\n".join(f' "{name}": [\n  ' + ",\n  ".join(json.dumps(r, separators=(",", ":")) for r in rows) + "\n ]" for name, rows in faces.items())
    out.write_text(f'{{"_licence": {json.dumps(licence)}, "shells": [], "pieces": [],\n"faces": {{\n{body}\n}}}}\n', encoding="utf-8")
    print(out, out.stat().st_size)


def main() -> None:
    write(OUT, measured())


if __name__ == "__main__":
    main()

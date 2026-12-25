"""Whether the sky shows through the Narn G'Quan's hull: the game does not draw the back of a face, so a shell that is open below lets the
stars through where the model has a face. Two checks on the drawn triangles:

* **across:** straight views of the whole ship from evenly spread directions. A pixel that some face covers but no face turned to the viewer
  does is a hole (thin slivers along the outline are left out);
* **within:** all-round views from points on faces that can be seen from outside, so from inside the trenches and between the machinery too.
  There a face seen from behind before any other is a hole.
"""

from __future__ import annotations

import multiprocessing

import numpy as np

from .raster import rasterize

DIRECTIONS, PIXEL_M = 160, 1.0
EYES, EYE_OFF_M, EYE_PIXELS, NEAR_M = 320, 1.2, 72, 0.05
SHARE_MAX = 2e-5  # of the covered pixels: what rounding along shared edges leaves
PROCESSES = 4
_MESH: list[np.ndarray] = []


def _ways(count: int) -> np.ndarray:
    """Directions spread evenly over the sphere."""
    k = np.arange(count) + 0.5
    y, turn = 1.0 - 2.0 * k / count, np.pi * (1.0 + 5.0**0.5) * k
    r = np.sqrt(1.0 - y * y)
    return np.stack([r * np.cos(turn), y, r * np.sin(turn)], axis=1)


def _frame(way: np.ndarray) -> np.ndarray:
    up = np.array([0.0, 1.0, 0.0]) if abs(way[1]) < 0.95 else np.array([0.0, 0.0, 1.0])
    right = np.cross(way, up)
    right /= np.linalg.norm(right)
    return np.stack([right, np.cross(way, right), way])


def _normals(tris: np.ndarray) -> np.ndarray:
    return np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])


def _solid(mask: np.ndarray) -> np.ndarray:
    """Pixels of a mask with their eight neighbors in it: slivers a pixel or two wide go."""
    out = mask.copy()
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            out &= np.roll(mask, (a, b), axis=(0, 1))
    return out


def _across(way: np.ndarray) -> tuple[int, int, list[int]]:
    """From one direction: the holes' pixels, the covered pixels, and the faces seen from behind in the holes."""
    tris = _MESH[0]
    flat = tris @ _frame(way).T
    lo, hi = flat[..., :2].min((0, 1)) - 2.0 * PIXEL_M, flat[..., :2].max((0, 1)) + 2.0 * PIXEL_M
    w, h = (int(v) for v in np.ceil((hi - lo) / PIXEL_M))
    flat[..., :2] = (flat[..., :2] - lo) / PIXEL_M
    front = np.flatnonzero(_normals(tris) @ way < 0.0)
    whole, seen = rasterize(flat, w, h)[1].reshape(h, w), rasterize(flat[front], w, h)[1].reshape(h, w)
    hole = _solid((whole >= 0) & (seen < 0))
    return int(hole.sum()), int((whole >= 0).sum()), whole[hole].tolist()


def _clipped(tris: np.ndarray, near: float) -> tuple[np.ndarray, np.ndarray]:
    """Triangles in a view (its third axis ahead) cut at the near plane, and which triangle each comes from."""
    ahead = tris[..., 2] > near
    count = ahead.sum(axis=1)
    out, ids = [tris[count == 3]], [np.flatnonzero(count == 3)]
    for wanted in (1, 2):
        rows = np.flatnonzero(count == wanted)
        if not len(rows):
            continue
        lone = (ahead[rows] if wanted == 1 else ~ahead[rows]).argmax(axis=1)
        p, a, b = (tris[rows, (lone + k) % 3] for k in range(3))
        at = lambda s, e: s + (e - s) * ((near - s[:, 2]) / (e[:, 2] - s[:, 2]))[:, None]  # noqa: E731
        pa, pb = at(p, a), at(p, b)
        parts = [np.stack([p, pa, pb], axis=1)] if wanted == 1 else [np.stack([pa, a, b], axis=1), np.stack([pa, b, pb], axis=1)]
        out += parts
        ids += [rows] * len(parts)
    return np.concatenate(out), np.concatenate(ids)


def _within(eye: np.ndarray) -> tuple[int, int, list[int]]:
    """From one point, all round: as :func:`_across`."""
    tris = _MESH[0] - eye
    towards = (_normals(tris) * tris[:, 0]).sum(axis=1) < 0.0
    bad, total, faces = 0, 0, []
    for way in np.concatenate([np.eye(3), -np.eye(3)]):
        view, ids = _clipped(tris @ _frame(way).T, NEAR_M)
        if not len(view):
            continue
        screen = view.copy()
        screen[..., :2] = (view[..., :2] / view[..., 2:] + 1.0) * 0.5 * EYE_PIXELS
        screen[..., 2] = -1.0 / view[..., 2]  # straight over the screen, unlike the distance
        first = rasterize(screen, EYE_PIXELS, EYE_PIXELS)[1].reshape(EYE_PIXELS, EYE_PIXELS)
        hole = _solid((first >= 0) & ~towards[ids[np.maximum(first, 0)]])
        bad, total = bad + int(hole.sum()), total + int((first >= 0).sum())
        faces += ids[first[hole]].tolist()
    return bad, total, faces


def eyes(tris: np.ndarray, count: int = EYES) -> np.ndarray:
    """Points a little off faces that can be seen from outside, spread over the ship."""
    found, ways, rng = [], _ways(26), np.random.default_rng(7)
    n = _normals(tris)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    for way in ways:
        m = _frame(way)
        flat = tris @ m.T
        lo, hi = flat[..., :2].min((0, 1)), flat[..., :2].max((0, 1))
        w, h = (int(v) + 1 for v in np.ceil((hi - lo) / 4.0))
        flat[..., :2] = (flat[..., :2] - lo) / 4.0
        depth, index = (a.reshape(-1) for a in rasterize(flat, w, h))
        pick = rng.choice(np.flatnonzero(index >= 0), count // len(ways) + 1, replace=False)
        at = np.column_stack([(np.column_stack([pick % w, pick // w]) + 0.5) * 4.0 + lo, depth[pick]]) @ m
        off = n[index[pick]]
        seen = off @ way < -0.05
        found.append((at + EYE_OFF_M * off)[seen])
    return np.concatenate(found)


def _start(tris: np.ndarray) -> None:
    _MESH[:] = [tris]


def check(tris: np.ndarray, names: np.ndarray | None = None) -> bool:
    """Both checks on the drawn triangles; ``names`` says what part each belongs to, for the report."""
    ok = True
    with multiprocessing.Pool(PROCESSES, _start, (tris,)) as pool:
        for what, job, items in (("across", _across, _ways(DIRECTIONS)), ("within", _within, eyes(tris))):
            found = pool.map(job, list(items), chunksize=4)
            bad, total = sum(f[0] for f in found), sum(f[1] for f in found)
            good = bad <= SHARE_MAX * total
            ok &= good
            print(f"rays {what}: {len(items)} views, {bad} of {total} pixels are holes ({bad / max(total, 1):.6f}), in {sum(f[0] > 0 for f in found)} views {'PASS' if good else 'FAIL'}")
            if bad:
                faces = np.concatenate([np.array(f[2], dtype=np.int64) for f in found if f[2]])
                worst = max(range(len(found)), key=lambda k: found[k][0])
                print("   worst", np.round(items[worst], 2).tolist(), found[worst][0])
                if names is not None:
                    kind, count = np.unique(names[faces], return_counts=True)
                    print("   seen from behind:", dict(sorted(zip(kind.tolist(), count.tolist(), strict=True), key=lambda p: -p[1])[:12]))
    return ok

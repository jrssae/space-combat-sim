"""Measure the Minbari Sharlin's source model into the generator's tables (``parts/minbari_sharlin_data/``).

* ``parts.json``: every part of the model by name with its box and triangle count (:func:`name_of`);
* ``lobes.json``: the curves of the six lobes: at
  stations along the ship the middle and the radius of the circle each lobe's outer side follows (:func:`lobes`);
* ``faces.json``: which triangles a view from outside meets, from their front or from their back (:func:`seen`). The rest are shut inside
  the hull and are not drawn. Such views miss faces that only show through a gap, or from their back at a flat angle, so the kept faces
  are then drawn as the game draws them, seen from the front only, and what is open there but not in the model is added (:func:`closed`).

The frame is the ship's: x to starboard, y up from the middle of its box, z aft from the foremost stalk's tip.

    .venv/bin/python3 -m tools.refview.minbari_sharlin_measure [--faces]    # --faces looks at the model from outside again (minutes)
    ... --close    # only the second look, over other views than the last time
"""

from __future__ import annotations

import base64
import json
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from tools.procgen.parts import minbari_sharlin_source as source
from tools.refview.raster import rasterize

LICENCE = (
    "CC BY (https://creativecommons.org/licenses/by/4.0/): measured from a third-party reference model by Canison "
    "(https://www.thingiverse.com/thing:3784126), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
VIEWS = ((160, 1.5), (40, 0.7))  # how many views from all round, and the meters a pixel
SMALL_M2 = 3.0  # an unseen face smaller than this between seen ones is kept: a pixel may have missed it
WORKERS = 2
CLOSE_VIEWS, CLOSE_PX_M, CLOSE_DEEP_M = (241, 307, 353, 401, 467, 523), 1.0, 1.0  # the second look: views in each round, and how far behind the model's face it counts as open
# Each starboard lobe: a first guess at its middle and radius amidships, and the way its open side faces out.
LOBES = {"upper": ((110.0, 94.0), 49.0, (0.75, 0.66)), "middle": ((180.0, -60.0), 38.0, (1.0, 0.05)), "lower": ((78.0, -308.0), 38.0, (0.8, -0.6))}
STATION_M = 20
# Near its tip the upper lobe runs so far aslant that its section is no circle: its middle and radius there, read off the sections.
TIPS = {"upper": ((300, 33.0, -127.0, 15.0), (340, 50.0, -90.0, 23.0), (380, 65.0, -48.0, 30.0)), "middle": (), "lower": ()}
LAST_Z = {"upper": 980, "middle": 980, "lower": 940}


def name_of(lo: np.ndarray, hi: np.ndarray) -> str:
    """A part's name from its box; the lobes with their webs are one part, and slivers that lie on them count to it."""
    x = max(abs(lo[0]), abs(hi[0]))
    near = 0.0 if lo[0] * hi[0] < 0.0 else min(abs(lo[0]), abs(hi[0]))
    (_, y0, z0), (_, y1, z1), (_, tall, long) = lo, hi, hi - lo
    y, z = 0.5 * (y0 + y1), 0.5 * (z0 + z1)
    rules = (
        ("shell", (hi - lo).min() > 400.0),
        ("dish", z < 470.0 and y0 > 90.0 and z1 < 520.0 and x < 60.0 and z1 > 400.0 and not (z0 < 420.0 and 138.0 < y0 and y1 < 160.0 and x < 22.0)),
        ("stalk_4", z0 < 420.0 and y0 > 138.0 and y1 < 160.0 and x < 22.0),
        ("tail", z0 > 820.0 and x < 45.0 and y1 < 100.0 and z > 900.0),
        ("aft_vane", near > 95.0 and z0 > 900.0 and y1 < 2.0 and x < 140.0),
        ("side_vane", near > 155.0 and y1 < -205.0 and y0 > -405.0 and z1 < 890.0 and z0 > 400.0),
        ("pod", near > 140.0 and y1 < -560.0 and y0 > -655.0 and z1 < 900.0),
        ("dorsal_blade", y1 > 940.0),
        ("ventral_blade", y0 < -960.0),
        ("dorsal_fin", y0 > -120.0 and y1 > 400.0 and tall > 300.0),
        ("ventral_fin", y0 < -690.0 and tall > 300.0),
        ("stalk_8", near > 105.0 and z0 > 950.0 and y0 > 100.0),
        ("stalk_1", x < 12.0 and z1 < 330.0 and y0 > -140.0 and z0 < 270.0),
        ("stalk_2", 15.0 < near and x < 45.0 and z1 < 370.0 and y1 < -180.0 and z0 < 270.0 and y > -250.0),
        ("stalk_3", 15.0 < near and x < 45.0 and z1 < 370.0 and y1 < -180.0 and z0 < 270.0),
        ("rib", near > 15.0 and 40.0 < tall < 220.0 and long < 90.0 and y0 > -160.0 and z0 > 330.0),
        ("spar", long > 100.0 and ((y0 > -330.0 and y1 < -295.0 and z0 > 500.0) or (y0 > -115.0 and y1 < -80.0 and z0 > 1100.0))),
        ("bow", z1 < 380.0 and x < 80.0),
        ("neck", z1 < 600.0 and x < 45.0 and y0 > 30.0),
    )
    return next((name for name, fits in rules if fits), "shell")


def _ways(count: int) -> np.ndarray:
    """Directions spread evenly over the sphere."""
    k = np.arange(count) + 0.5
    y, turn = 1.0 - 2.0 * k / count, np.pi * (1.0 + np.sqrt(5.0)) * k
    r = np.sqrt(1.0 - y * y)
    return np.stack([r * np.cos(turn), y, r * np.sin(turn)], axis=1)


def _screen(tris: np.ndarray, way: np.ndarray, px: float) -> tuple[np.ndarray, int, int]:
    """Triangles as a parallel view along ``way`` sees them, in pixels, and the picture's size."""
    up = np.array([0.0, 1.0, 0.0]) if abs(way[1]) < 0.95 else np.array([0.0, 0.0, -1.0])
    right = np.cross(way, up)
    right /= np.linalg.norm(right)
    screen = tris @ np.stack([right, -np.cross(right, way), way], axis=1)
    screen[..., :2] = (screen[..., :2] - screen[..., :2].min(axis=(0, 1))) / px + 1.0
    width, height = (int(v) + 3 for v in screen[..., :2].max(axis=(0, 1)))
    return screen, width, height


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


def seen() -> dict:
    """The triangles views from outside meet: their fronts, and the thin plates' and the inside-out blade's backs."""
    tris, _ = source.reference()
    jobs = [(_ways(n)[k::4], px) for n, px in VIEWS for k in range(4)]
    with ProcessPoolExecutor(WORKERS) as pool:
        met = list(pool.map(_met, jobs))
    front, back = (sum(m[k] for m in met) for k in (0, 1))
    shown = front + back > 0
    corners = np.unique(np.round(tris.reshape(-1, 3) / 2e-3).astype(np.int64), axis=0, return_inverse=True)[1].reshape(-1, 3)
    touched = np.zeros(corners.max() + 1, dtype=bool)
    touched[corners[shown]] = True
    cross = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    tiny = ~shown & touched[corners].all(axis=1) & (0.5 * np.sqrt((cross * cross).sum(axis=1)) < SMALL_M2)
    backs = back > np.maximum(2.0, 0.002 * front)
    fronts = (front > 0) | (tiny & ~backs)
    return {"_licence": LICENCE, "triangles": len(tris), "front": source.pack(fronts), "back": source.pack(backs)}


def _open(job: tuple[np.ndarray, np.ndarray, np.ndarray]) -> tuple[np.ndarray, np.ndarray, int]:
    """Which faces, by the side they show, stand where the kept ones leave the model open, over some views; and how many pixels are open.
    Only spots two pixels wide count: along an edge a single one may fall to either side."""
    ways, fronts, backs = job
    tris, _ = source.reference()
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    front, back, pixels = np.zeros(len(tris), dtype=bool), np.zeros(len(tris), dtype=bool), 0
    for way in ways:
        screen, width, height = _screen(tris, way, CLOSE_PX_M)
        whole, index = (a.reshape(height, width) for a in rasterize(screen, width, height))
        facing = normal @ way < 0.0
        depth, hit = (a.reshape(height, width) for a in rasterize(screen[(fronts & facing) | (backs & ~facing)], width, height))
        with np.errstate(invalid="ignore"):
            gap = (index >= 0) & ((hit < 0) | (depth - whole > CLOSE_DEEP_M))
        block = gap[1:, 1:] & gap[:-1, 1:] & gap[1:, :-1] & gap[:-1, :-1]
        wide = np.zeros_like(gap)
        for part in (wide[1:, 1:], wide[:-1, 1:], wide[1:, :-1], wide[:-1, :-1]):
            part |= block
        met = np.unique(index[wide])
        front[met[facing[met]]] = True
        back[met[~facing[met]]] = True
        pixels += int(wide.sum())
    return front, back, pixels


def closed(data: dict) -> dict:
    """The table with the faces added that close what the kept ones leave open."""
    fronts, backs = (np.unpackbits(np.frombuffer(zlib.decompress(base64.b64decode(data[k])), dtype=np.uint8))[: data["triangles"]].astype(bool) for k in ("front", "back"))
    for count in CLOSE_VIEWS:
        with ProcessPoolExecutor(WORKERS) as pool:
            met = list(pool.map(_open, [(_ways(count)[k::4], fronts, backs) for k in range(4)]))
        front, back = (np.any([m[k] for m in met], axis=0) for k in (0, 1))
        print(f"{count} views: {sum(m[2] for m in met)} open pixels, {int((front & ~fronts).sum())} fronts and {int((back & ~backs).sum())} backs added", flush=True)
        fronts, backs = fronts | front, backs | back
    return {**data, "front": source.pack(fronts), "back": source.pack(backs)}


def slice_at(tris: np.ndarray, z: float) -> np.ndarray:
    """The lines the plane at ``z`` cuts out of the triangles, (n, 2, 2) in x and y."""
    d = tris[:, :, 2] - z
    cut = (d > 0.0).any(axis=1) & (d <= 0.0).any(axis=1)
    t, d = tris[cut], d[cut]
    ends = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        crosses = (d[:, i] > 0.0) != (d[:, j] > 0.0)
        share = d[:, i] / np.where(crosses, d[:, i] - d[:, j], 1.0)
        ends.append(np.where(crosses[:, None], t[:, i, :2] + share[:, None] * (t[:, j, :2] - t[:, i, :2]), np.nan))
    points = np.stack(ends, axis=1)
    order = np.argsort(np.isnan(points[..., 0]), axis=1, kind="stable")[:, :2]
    return points[np.arange(len(points))[:, None], order]


def _circle(p: np.ndarray, middle: np.ndarray, radius: float, out: np.ndarray) -> tuple[np.ndarray, float] | None:
    """The circle the points near a first guess of it follow on its open side."""
    for _ in range(12):
        off = p - middle
        near = (np.abs(np.hypot(off[:, 0], off[:, 1]) - radius) < max(0.12 * radius, 2.5)) & (off @ out > -0.1 * radius)
        if near.sum() < 8:
            return None
        q = p[near]
        fit, *_ = np.linalg.lstsq(np.column_stack([2.0 * q, np.ones(len(q))]), (q * q).sum(axis=1), rcond=None)
        middle, radius = fit[:2], float(np.sqrt(fit[2] + fit[:2] @ fit[:2]))
    return middle, radius


def lobes() -> dict[str, list[list[float]]]:
    """Each starboard lobe's stations: z, the middle's x and y, and the radius, smoothed along the ship."""
    tris, _ = source.reference()
    tris = tris[(source.names() == "shell") & (tris[:, :, 0].min(axis=1) > 0.0)]
    out = {}
    for name, (middle0, radius0, way) in LOBES.items():
        rows, open_side = [], np.array(way) / np.hypot(*way)
        for stations in (range(640, 280, -STATION_M), range(660, 1000, STATION_M)):
            middle, radius = np.array(middle0), radius0
            for z in stations:
                lines = slice_at(tris, z + 0.013)
                p = (lines[:, None, 0] + np.linspace(0.0, 1.0, 5)[None, :, None] * (lines[:, None, 1] - lines[:, None, 0])).reshape(-1, 2)
                found = _circle(p, middle, radius, open_side)
                if found is None or (z < 640 and found[1] > radius + 0.5):
                    break  # past the lobe's tip
                middle, radius = found
                rows.append((z, *middle, radius))
        r = np.array(sorted([*TIPS[name], *(row for row in rows if row[0] <= LAST_Z[name])]), dtype=float)
        smooth = [np.polynomial.Polynomial.fit(r[:, 0], r[:, k], 5)(r[:, 0]) for k in (1, 2, 3)]
        out[name] = np.round(np.column_stack([r[:, 0], *smooth]), 2).tolist()
    return out


def main() -> int:
    tris, part = source.reference()
    count = int(part.max()) + 1
    lo, hi = np.full((count, 3), np.inf), np.full((count, 3), -np.inf)
    np.minimum.at(lo, part, tris.min(axis=1))
    np.maximum.at(hi, part, tris.max(axis=1))
    size = np.bincount(part)
    parts: dict[str, list[int]] = {}
    for i in range(count):
        if (name := name_of(lo[i], hi[i])) != "shell" or size[i] > 1000:
            parts.setdefault(name, []).append(i)
    rows = {name: {"triangles": int(size[ids].sum()), "box": np.round([*lo[ids].min(axis=0), *hi[ids].max(axis=0)], 1).tolist(), "ids": ids} for name, ids in sorted(parts.items())}
    source.DATA.mkdir(exist_ok=True)
    head = {"_licence": LICENCE, "frame": "x to starboard, y up from the box's middle, z aft from the foremost stalk's tip, m", "length_m": source.LENGTH_M}
    write = lambda data, name: (source.DATA / name).write_text(data + "\n", encoding="utf-8", newline="\n")  # noqa: E731
    write(json.dumps(head)[:-1] + ',\n "parts": {\n  ' + ",\n  ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in rows.items()) + "\n }}", "parts.json")
    source.table.cache_clear()
    write(json.dumps({**head, "lobes": lobes()}), "lobes.json")
    if "--faces" in sys.argv:
        write(json.dumps(closed(seen())), "faces.json")
    elif "--close" in sys.argv:
        write(json.dumps(closed(json.loads((source.DATA / "faces.json").read_text(encoding="utf-8")))), "faces.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

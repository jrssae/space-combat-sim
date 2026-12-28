"""Sort the survey shuttle's source model into the generator's table (``parts/ea_survey_shuttle_data/shells.json``).

The model (``assets/source/ea_skydancer/EA_Sky_dancer_shuttle.stl``, under Git LFS) is 1 276 separate shells. The craft draws its hull and
the box under it from the file (``parts/ea_survey_shuttle_source.py``); the table lists those shells:

* **part:** what the shell is (:data:`PARTS`), which decides its paint; ``fitting`` for the rest;
* **chunk:** the piece of the break-up it goes with, by where it lies (:func:`chunk_of`);
* **faces:** how many it has once thinned, so a change of the thinning is noticed;
* **unseen:** the runs of those faces that no view from outside shows.

Fittings under :data:`LEAST` across are left out: too small to see.

    .venv/bin/python3 tools/refview/ea_survey_shuttle_measure.py
"""

from __future__ import annotations

import functools
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402
from tools.refview.soft_render import Camera, draw  # noqa: E402

STL = ROOT / "assets" / "source" / "ea_skydancer" / "EA_Sky_dancer_shuttle.stl"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4381122), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
CUTS = (-9.0, 4.0)  # between the bow, the middle and the stern, aft from the middle of the length
HULL_SIDE, HULL_KEEL = 9.05, 6.8  # a shell of the hull has its middle within this of the ship's, and lies over this height
BOX_M3 = 500.0  # the box is the one shell under the hull with room for this much
LEAST = 0.65  # a shell this small from corner to corner is left out
# The hull's shells by name: the face counts that tell them, for those that are not fittings.
PARTS: dict[str, tuple[int, ...]] = {"body": (1860,), "hood": (323,), "nose": (1312,), "cheek": (945, 948), "flank": (98,), "stern": (3074,), "flap": (92,)}
VIEWS, PIXELS, DEEP, WORKERS = 72, 1100, 0.06, 6


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the generator's frame and its own units, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    p = tris.reshape(-1, 3) @ refview.file_rotation(*MAPPING).T
    lo, hi = p.min(axis=0), p.max(axis=0)
    tris = (p - [0.5 * (lo[0] + hi[0]), lo[1], 0.5 * (lo[2] + hi[2])]).reshape(-1, 3, 3)
    return tris, refview.shells(tris)


def chunk_of(lo: np.ndarray, hi: np.ndarray) -> str:
    z = 0.5 * (lo[2] + hi[2])
    return "bow" if z < CUTS[0] else "middle" if z < CUTS[1] else "stern"


def views() -> np.ndarray:
    """Directions spread evenly over the sphere."""
    k = np.arange(VIEWS) + 0.5
    up = 1.0 - 2.0 * k / VIEWS
    turn = np.pi * (1.0 + 5.0**0.5) * k
    side = np.sqrt(1.0 - up * up)
    return np.column_stack([side * np.cos(turn), up, side * np.sin(turn)])


def shown(tris: np.ndarray, ways: np.ndarray) -> np.ndarray:
    """Which faces the views along ``ways`` show: any of four points on a face lies no deeper than what the view draws there."""
    share = np.array([[1, 1, 1], [8, 1, 1], [1, 8, 1], [1, 1, 8]], dtype=float)
    points = np.einsum("kc,tcx->tkx", share / share.sum(axis=1, keepdims=True), tris).reshape(-1, 3)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    out = np.zeros(len(tris), dtype=bool)
    for way in ways:
        camera = Camera(60.0 * way + [0.0, 12.0, 0.0], np.array([0.0, 12.0, 0.0]), np.array([0.0, 0.0, 1.0]), ortho_m=56.0)
        depth = draw(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), camera, PIXELS, PIXELS).depth
        at = camera.project(points, PIXELS, PIXELS)
        column, row = (np.clip(at[:, k].astype(int), 0, PIXELS - 1) for k in (0, 1))
        clear = (at[:, 2] <= depth[row, column] + DEEP).reshape(-1, len(share)).any(axis=1)
        out |= clear & (normal @ way > 0.0)
    return out


def seen(tris: np.ndarray) -> np.ndarray:
    """Which faces a view from outside shows, the views shared out over a few processes."""
    with ProcessPoolExecutor(WORKERS) as pool:
        return np.any(list(pool.map(shown, [tris] * WORKERS, np.array_split(views(), WORKERS))), axis=0)


def main() -> int:
    from tools.procgen.parts import ea_survey_shuttle_source as source  # noqa: PLC0415

    tris, labels = ship()
    order = np.argsort(labels, kind="stable")
    ids, first, count = np.unique(labels[order], return_index=True, return_counts=True)
    rows, soups = [], []
    for i, a, n in zip(ids.tolist(), first.tolist(), count.tolist(), strict=True):
        own = tris[order[a : a + n]]
        lo, hi = own.reshape(-1, 3).min(axis=0), own.reshape(-1, 3).max(axis=0)
        box = lo[1] < HULL_KEEL and float(np.prod(hi - lo)) > BOX_M3 and hi[1] < HULL_KEEL and lo[1] > 1.0 and n > 12
        hull = abs(lo[0] + hi[0]) < 2.0 * HULL_SIDE and lo[1] > HULL_KEEL and np.linalg.norm(hi - lo) > LEAST
        if not (hull or box):
            continue
        part = "box" if box else next((name for name, counts in PARTS.items() if n in counts), "fitting")
        soups.append(source.thinned(own))
        rows.append({"id": i, "part": part, "chunk": "rack" if box else chunk_of(lo, hi), "faces": len(soups[-1])})
    clear = seen(np.concatenate(soups))
    at = 0
    for row in rows:
        row["unseen"] = source.runs(~clear[at : at + row["faces"]])
        at += row["faces"]
    kept = [r for r in rows if sum(b - a for a, b in r["unseen"]) < r["faces"]]
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING}
    top = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    body = ",\n  ".join(json.dumps(r, separators=(",", ":")) for r in kept)
    source.DATA.parent.mkdir(exist_ok=True)
    source.DATA.write_text("{" + top + ',\n "shells": [\n  ' + body + "\n ]}\n", encoding="utf-8", newline="\n")
    for part in (*PARTS, "box", "fitting"):
        own = [r for r in kept if r["part"] == part]
        print(f"{part:8s} shells {len(own):4d} thinned {sum(r['faces'] for r in own):6d} drawn {sum(r['faces'] - sum(b - a for a, b in r['unseen']) for r in own):6d}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

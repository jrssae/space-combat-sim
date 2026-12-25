#!/usr/bin/env python3
"""Where the Narn G'Quan's big shells are cut so that a convex hull round each piece lies close to them.

The ship is mirrored side to side: a shell of one side is cut to starboard and its cells mirrored, and one on the middle line is cut in its
starboard half. Each is first cut along the trenches' walls (:data:`FIRST`), so no piece reaches into their open space, then again and again
where a cut takes the most room away (``centauri_primus_collision``'s search).

    .venv/bin/python3 tools/refview/narn_gquan_collision.py [part ...]    # write parts/narn_gquan_data/collision.json, or only some parts of it
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.parts import narn_gquan_hull as hull
from tools.procgen.parts import narn_gquan_source as source
from tools.procgen.parts.centauri_primus_hull import piece
from tools.refview.centauri_primus_collision import Box, _halves, _joined, _leaf

FAR = 9999.0
LONG = (-FAR, FAR)
PROW, QUARTER = source.PROW_Z, source.QUARTER_Z
# The cuts made first: an axis, where on it, and the stretch of the ship (z) a piece must lie in to be cut.
FIRST: dict[str, tuple[tuple[int, float, float, float], ...]] = {
    "hull_prow": ((2, 303.0, *LONG), (2, 316.4, *LONG)),
    "hull_core": ((2, 484.5, *LONG), (2, 634.1, *LONG), (0, 82.7, PROW - 1.0, 485.0), (0, 97.3, 634.0, QUARTER + 1.0)),
    "hull_quarter": ((2, 820.0, *LONG), (2, 836.2, *LONG)),
    "pod_top": ((0, 27.5, *LONG),),
    "pod_low": ((0, 27.5, *LONG),),
    "engine_top": ((2, 1044.5, *LONG), (1, 25.8, 1044.0, FAR)),
    "engine": ((2, 1044.5, *LONG), (0, 33.3, 1044.0, FAR), (1, -31.4, 1044.0, FAR)),
}
CELLS = {"hull_prow": 8, "hull_core": 10, "hull_quarter": 8, "strut_top": 5, "strut_low": 5, "pod_top": 6, "pod_low": 6, "wing": 2, "wing_pod": 3, "tail": 1, "engine_top": 7, "engine": 10, "dome": 3, "house": 3, "tube": 2}
GIVEN = {"deck": [[-FAR, 16.1, -FAR, FAR, FAR, FAR]]}  # the trench's floor plate, open below: its upper half only
Z_OF = {"hull_prow": (-FAR, PROW + 0.5), "hull_core": (PROW, QUARTER), "hull_quarter": (QUARTER - 0.5, FAR)}


def parts() -> list[tuple[str, str, np.ndarray, bool]]:
    """Each part's key, the row of the tables above it goes by, its faces (starboard) and whether it stands on the middle line."""
    out = []
    for key, (_, entries) in hull.regions().items():
        if key.endswith("_l"):
            continue
        for entry, soup in entries:
            name = entry["name"]
            if name in hull.ALONE:
                own = key.removesuffix("_r")
                out.append((key, own, hull.hull_shell() if name == "hull" else soup[..., :3], not key.endswith("_r")))
            elif name in ("dome", "house"):
                out.append((name, name, soup[..., :3], True))
    return out


def cells(job: tuple[str, str, np.ndarray, bool]) -> tuple[list[Box], int, int]:
    """A part's cells, and the room its pieces take before and after the search (thousands of m3)."""
    _, own, tris, middle = job
    z0, z1 = Z_OF.get(own, LONG)
    boxes: list[Box] = [[0.0 if middle or own.startswith("hull") else -FAR, -FAR, z0, FAR, FAR, z1]]
    for axis, at, a, b in FIRST.get(own, ()):
        done = []
        for box in boxes:
            p = piece(tris, box)
            split = len(p) and p[:, 2].min() > a and p[:, 2].max() < b and p[:, axis].min() < at < p[:, axis].max()
            done += _halves(box, axis, at) if split else [box]
        boxes = done
    leaves = [leaf for box in boxes if (leaf := _leaf(tris, box))]
    before = round(sum(leaf.room for leaf in leaves) / 1000.0)
    while len(leaves) < CELLS[own]:
        k = max(range(len(leaves)), key=lambda i: leaves[i].cut[0] if leaves[i].cut else 0.0)
        cut = leaves[k].cut
        if cut is None:
            break
        old = leaves.pop(k)
        leaves += [leaf for box in _halves(old.box, *cut[1:]) if (leaf := _leaf(tris, box))]
    out = [leaf.box for leaf in leaves]
    return _joined(tris, out, 0) if middle else out, before, round(sum(leaf.room for leaf in leaves) / 1000.0)


def main() -> int:
    jobs = [j for j in parts() if not sys.argv[1:] or j[0] in sys.argv[1:]]
    out: dict[str, list[Box]] = json.loads(hull.CELLS_FILE.read_text(encoding="utf-8")) if sys.argv[1:] else {}
    with ProcessPoolExecutor(4) as pool:
        for j, (found, before, after) in zip(jobs, pool.map(cells, jobs), strict=True):
            key = j[0]
            out[key] = found
            if key.endswith("_r"):
                out[key[:-1] + "l"] = [[-b[3], b[1], b[2], -b[0], b[4], b[5]] for b in found]
            print(key, len(found), "room", before, "to", after, flush=True)
    out |= GIVEN
    hull.CELLS_FILE.write_text(json.dumps(out, separators=(",", ":")) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

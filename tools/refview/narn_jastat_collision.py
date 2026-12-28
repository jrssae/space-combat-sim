#!/usr/bin/env python3
"""Where a blade of the Narn Jastat station is cut so that a convex hull round each piece lies close to it.

The blade ahead is cut in its starboard half and the cells mirrored: again and again where a cut takes the most room away
(``centauri_primus_collision``'s search). All five blades use the same cells, turned.

    .venv/bin/python3 tools/refview/narn_jastat_collision.py    # write parts/narn_jastat_data/collision.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.parts import narn_jastat_hull as hull
from tools.procgen.parts import narn_jastat_source as source
from tools.refview.centauri_primus_collision import _halves, _joined, _leaf

FAR = 9999.0
CELLS = 11  # in the starboard half
FIRST = ((2, -290.0), (2, -400.0), (2, -578.0), (2, -700.0))  # the neck's mouth, its shoulder, the well's front and the tubes' roots


def main() -> int:
    tris = source.blade_shell()
    boxes = [[0.0, -FAR, -FAR, FAR, FAR, FAR]]
    for axis, at in FIRST:
        boxes = [half for box in boxes for half in (_halves(box, axis, at) if box[axis] < at < box[axis + 3] else (box,))]
    leaves = [leaf for box in boxes if (leaf := _leaf(tris, box))]
    before = sum(leaf.room for leaf in leaves)
    while len(leaves) < CELLS:
        k = max(range(len(leaves)), key=lambda i: leaves[i].cut[0] if leaves[i].cut else 0.0)
        cut = leaves[k].cut
        if cut is None:
            break
        old = leaves.pop(k)
        leaves += [leaf for box in _halves(old.box, *cut[1:]) if (leaf := _leaf(tris, box))]
    cells = _joined(tris, [leaf.box for leaf in leaves], 0)
    print(len(cells), "cells, room", round(before / 1000.0), "to", round(sum(leaf.room for leaf in leaves) / 1000.0))
    hull.CELLS_FILE.write_text(json.dumps({"blade": cells}, separators=(",", ":")) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

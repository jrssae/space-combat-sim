"""Measure the round parts of the Narn Jastat station's source model into the generator's table (``parts/narn_jastat_data/profiles.json``).

The model's ring, core, mast and links are coarse turned bodies. The generator turns them again with more sides, from the outlines this
script cuts out of the model: each a row of (radius, height over the blades' middle plane) corners, for the links (radius, how far along). The
blades are drawn from the model's own faces and need no table.

    .venv/bin/python3 tools/refview/narn_jastat_measure.py
"""

from __future__ import annotations

import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.procgen.parts import narn_jastat_source as source  # noqa: E402

OUT = ROOT / "tools" / "procgen" / "parts" / "narn_jastat_data" / "profiles.json"
LICENCE = (
    "CC BY-NC-SA (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4376111), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
CUT_DEG = 72.0  # the half plane the hub is cut along, in the middle between two spokes; from the bow's blade round to port
STRAIGHT_M = 0.25  # corners nearer than this to a straight line are left out
# The hub's shells by name: a box each one's middle lies in (radius at most, lowest, highest; m).
HUB = {"core": (-110.0, 25.0, 1000), "mast": (15.0, 140.0, 1000), "crown": (55.0, 75.0, 600), "aerial": (-160.0, -95.0, 400)}


def chains(tris: np.ndarray, along: np.ndarray) -> list[np.ndarray]:
    """Where the half plane through the axis (y) toward ``along`` cuts the triangles: runs of (radius, height)."""
    n = np.cross(along, (0.0, 1.0, 0.0))
    links: dict[tuple, list[tuple]] = defaultdict(list)
    for tri, h in zip(tris, tris @ n, strict=True):
        at = [tri[i] + (tri[j] - tri[i]) * h[i] / (h[i] - h[j]) for i, j in ((0, 1), (1, 2), (2, 0)) if (h[i] > 0.0) != (h[j] > 0.0)]
        ends = [(round(float(p @ along), 1), round(float(p[1]), 1)) for p in at]
        if len(ends) == 2 and ends[0] != ends[1] and min(e[0] for e in ends) > -0.5:
            links[ends[0]].append(ends[1])
            links[ends[1]].append(ends[0])
    out, seen = [], set()
    for start in sorted(links, key=lambda k: (len(links[k]) != 1, k)):
        run = [start] if start not in seen else []
        while run and (after := [p for p in links[run[-1]] if p not in seen and p != run[-1]]):
            seen.add(run[-1])
            run.append(after[0])
        seen.update(run)
        if len(run) > 2:
            out.append(np.array(run))
    return out


def straightened(line: np.ndarray) -> np.ndarray:
    """The corners a run needs to stay within :data:`STRAIGHT_M` of itself."""
    if len(line) < 3:
        return line
    a, b = line[0], line[-1]
    run = b - a if ((b - a) ** 2).sum() > 1e-9 else np.array([1e-9, 0.0])
    t = np.clip(((line - a) @ run) / (run @ run), 0.0, 1.0)
    off = np.sqrt(((line - a - t[:, None] * run) ** 2).sum(axis=1))
    k = int(np.argmax(off))
    if off[k] <= STRAIGHT_M:
        return np.array([a, b])
    return np.concatenate([straightened(line[: k + 1])[:-1], straightened(line[k:])])


def hub() -> dict[str, list[list[float]]]:
    """The outlines of the hub's turned parts, and the ring's."""
    tris, labels = source.reference()
    a = np.radians(CUT_DEG)
    along = np.array([-np.sin(a), 0.0, -np.cos(a)])
    out: dict[str, list[list[float]]] = {}
    for shell in np.unique(labels):
        part = tris[labels == shell]
        lo, hi = part.min(axis=(0, 1)), part.max(axis=(0, 1))
        if abs(lo[0] + hi[0]) > 20.0 or len(part) < 300:
            continue
        for name, (low, high, _) in HUB.items():
            if low - 8.0 < lo[1] and hi[1] < high + 8.0 and hi[1] > high - 40.0 and lo[1] < low + 60.0:
                runs = sorted(chains(part, along), key=lambda r: -len(r))
                for run in runs:
                    key = "ring" if name == "core" and run[:, 0].min() > 100.0 else name
                    line = straightened(run if run[0][1] <= run[-1][1] else run[::-1])
                    if key not in out or len(line) > len(out[key]):
                        out[key] = np.maximum(line, [0.0, -1e9]).round(1).tolist()
    return out


def link() -> list[list[float]]:
    """A link's outline: how far off its middle along it, and the radius there; without the cage round its middle."""
    tris, labels = source.reference()
    for shell in np.unique(labels):
        part = tris[labels == shell]
        if len(part) != source.LINK_FACES:
            continue
        points = np.unique(part.reshape(-1, 3).round(3), axis=0)
        middle = 0.5 * (points.min(axis=0) + points.max(axis=0))
        way = np.array([middle[2], 0.0, -middle[0]]) / np.sqrt(middle[0] ** 2 + middle[2] ** 2)
        rel = points - middle
        s = rel @ way
        off = np.sqrt(np.maximum((rel * rel).sum(axis=1) - s * s, 0.0))
        rows = []
        for at in np.unique(np.round(s / 1.5)):
            here = np.round(s / 1.5) == at
            if abs(float(s[here].mean())) > 26.0:
                rows.append([round(float(s[here].mean()), 1), round(float(off[here].max()), 1)])
        return rows
    raise ValueError("the model has no link")


def main() -> int:
    table = {"_licence": LICENCE, "scale_m": round(source.SCALE, 5), **hub(), "link": link()}
    lines = ",\n".join(f" {json.dumps(k)}: {json.dumps(v)}" for k, v in table.items())
    OUT.write_text("{\n" + lines + "\n}\n", encoding="utf-8", newline="\n")
    for name, rows in table.items():
        print(name, len(rows) if isinstance(rows, list) else rows)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

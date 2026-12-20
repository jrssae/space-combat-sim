"""Measure the Brakiri Avioki's source model into the generator's table (``parts/brakiri_avioki_data/shells.json``).

The model (``assets/source/brakiri_avioki/Brakiri_Avioki_cruiser.stl``, under Git LFS) is one closed shell, the hull, and 34 small
ones a side at the pods' guns. It is drawn as it is (``parts/brakiri_avioki_source.py``); the table says what each small shell is and
holds the lines the layout needs:

* **shells:** the starboard ones (the port ones are their mirror) with their names (:func:`name_of`) and boxes;
* **guns:** the starboard pod's two heavy barrels, its two thin barrels on the mount plate and the two thin rods that run through the
  heavy barrels' muzzle housings, each with its pivot, muzzle and radius;
* **lines:** the middle lines of the starboard rail, strut and pod, the ring hull's outline at ``RING_Z_M`` (outer and inner), the
  wing's middle there, and the fins' leading and trailing edges. The paint's courses and bands follow them.

    .venv/bin/python3 tools/refview/brakiri_avioki_measure.py
"""

from __future__ import annotations

import functools
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402

STL = ROOT / "assets" / "source" / "brakiri_avioki" / "Brakiri_Avioki_cruiser.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "brakiri_avioki_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4266853), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 1000.0
RING_Z_M = 780.0  # the station the ring hull's and the wing's outline are read at
WING_X_M = (100.0, 305.0)  # the wing's reach from the ring hull to the pod


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def name_of(lo: np.ndarray, hi: np.ndarray, faces: int) -> str:
    """What a shell is, from its box and its face count."""
    size = hi - lo
    if faces > 10_000:
        return "hull"
    if size[2] > 120.0:
        return "heavy_barrel"
    if size[2] > 60.0:
        return "light_barrel" if hi[2] > 500.0 else "muzzle_rod"
    if size[1] > 25.0:
        return "mount_plate"
    if size[2] > 30.0:
        return "spar"
    return "fitting"


def contours(tris: np.ndarray, axis: int, at: float) -> list[np.ndarray]:
    """The closed outlines where a plane cuts the soup, each an ordered ring of points in the two other axes."""
    keep = [k for k in range(3) if k != axis]
    ends = np.round(refview.section_segments(tris, axis, at).reshape(-1, 2, 3)[:, :, keep], 3)
    after: dict[tuple, list[tuple]] = {}
    for a, b in ends.tolist():
        if a != b:
            after.setdefault(tuple(a), []).append(tuple(b))
            after.setdefault(tuple(b), []).append(tuple(a))
    out, left = [], set(after)
    while left:
        ring = [min(left)]
        left.discard(ring[0])
        while nxt := next((q for q in after[ring[-1]] if q in left), None):
            ring.append(nxt)
            left.discard(nxt)
        if len(ring) > 3:
            out.append(np.array(ring))
    return out


def middle_line(hull: np.ndarray, stations: np.ndarray, pick) -> list[list[float]]:  # noqa: ANN001 - a test on (x, y) middles
    """The middle (x, y, z) of the outline ``pick`` chooses at each z."""
    out = []
    for z in stations:
        for ring in contours(hull, 2, float(z)):
            lo, hi = ring.min(axis=0), ring.max(axis=0)
            if pick(0.5 * (lo + hi), hi - lo):
                out.append([*(0.5 * (lo + hi)), float(z)])
    return out


def gun(tris: np.ndarray) -> dict:
    """A barrel from its shell, lying along the ship's axis: its middle at the mount's end and at the muzzle, its widest radius."""
    p = tris.reshape(-1, 3)
    front = p[p[:, 2] < p[:, 2].min() + 0.6]
    back = p[p[:, 2] > p[:, 2].max() - 0.6]
    mid = lambda q: 0.5 * (q.min(axis=0) + q.max(axis=0))  # noqa: E731
    r = lambda v: [round(float(c), 3) for c in v]  # noqa: E731
    return {"pivot": r(mid(back)), "muzzle": r(mid(front)), "radius": round(0.5 * float(np.ptp(front[:, 0])), 3)}


def main() -> int:
    tris, labels = ship()
    hull = tris[labels == np.argmax(np.bincount(labels))]
    shells, guns = [], {}
    for i in np.unique(labels):
        own = tris[labels == i]
        p = own.reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        name = name_of(lo, hi, len(own))
        if name != "hull" and lo[0] < 0.0:
            continue  # a port shell: its starboard twin's mirror
        shells.append({"id": int(i), "name": name, "faces": len(own), "box": [round(float(v), 2) for v in (*lo, *hi)]})
        if name in ("heavy_barrel", "light_barrel", "muzzle_rod"):
            place = "upper" if 0.5 * (lo[1] + hi[1]) > -56.0 else "lower"
            guns[f"{name}_{place}_r"] = gun(own)
    rings = contours(hull, 2, RING_Z_M)
    outline = max(rings, key=lambda r: float(np.ptp(r[:, 0])))
    inner = next(r for r in rings if 120.0 < float(np.ptp(r[:, 0])) < 200.0)
    outer = outline[(outline[:, 0] > 0.0)]
    wing = []
    for x in np.linspace(*WING_X_M, 22):
        y = outline_heights(outline, float(x))
        wing.append([float(x), 0.5 * (y[0] + y[-1])])
    lead, trail = [], []
    for y in (*np.linspace(-645.0, -60.0, 40), *np.linspace(305.0, 645.0, 24)):
        z = refview.section_segments(hull, 1, float(y)).reshape(-1, 3)
        z = z[np.abs(z[:, 0]) < 40.0][:, 2]
        lead.append([float(y), float(z.min())])
        trail.append([float(y), float(z.max())])
    lines = {
        "rail": middle_line(hull, np.arange(262.0, 601.0, 13.0), lambda c, s: c[0] > 20.0 and c[1] > 200.0),
        "strut": middle_line(hull, np.arange(384.0, 590.0, 12.0), lambda c, s: 20.0 < c[0] < 300.0 and c[1] < 60.0 and s[0] < 120.0),
        "pod": middle_line(hull, np.arange(570.0, 838.0, 10.0), lambda c, s: c[0] > 300.0 and s[0] < 60.0),
        "spine": middle_line(hull, np.arange(262.0, 998.0, 20.0), lambda c, s: abs(c[0]) < 5.0 and 100.0 < c[1] < 170.0 and s[0] < 135.0 and s[1] < 135.0),
        "ring_outer": outer.tolist(), "ring_inner": inner[inner[:, 0] > 0.0].tolist(), "wing": wing, "fin_lead": lead, "fin_trail": trail,
    }  # fmt: skip
    table = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "guns": guns,
             "lines": {k: [[round(float(c), 2) for c in p] for p in v] for k, v in lines.items()}}
    body = ",\n ".join(json.dumps(s, separators=(",", ":")) for s in shells)
    head = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in table.items())
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("{" + head + ',\n "shells": [\n ' + body + "\n]}\n", encoding="utf-8", newline="\n")
    for s in shells:
        print(s)
    print(json.dumps(guns, indent=1))
    print({k: (len(v), np.round(v[0], 1).tolist(), np.round(v[-1], 1).tolist()) for k, v in lines.items()})
    return 0


def outline_heights(ring: np.ndarray, x: float) -> list[float]:
    """Where a closed outline crosses the upright at ``x``."""
    a, b = ring, np.roll(ring, -1, axis=0)
    hit = (a[:, 0] - x) * (b[:, 0] - x) < 0.0
    t = (x - a[hit, 0]) / (b[hit, 0] - a[hit, 0])
    return sorted((a[hit, 1] + t * (b[hit, 1] - a[hit, 1])).tolist())


if __name__ == "__main__":
    sys.exit(main())

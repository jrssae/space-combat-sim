"""Measure the Centauri Vorchan's source model into the generator's table (``parts/centauri_vorchan_data/shells.json``).

The model (``assets/source/centauri_vorchan/Centauri_Vorchan_Cruiser.stl``, under Git LFS) is 2 683 separate shells and is drawn as
it is (``parts/centauri_vorchan_source.py``); the table says which shells are drawn and what each one is:

* **shells:** every drawn shell on the center line or to starboard (the port ones are its mirror), its part's name
  (:func:`name_of`), and the faces nothing outside the ship can see, which are left out: a shell nobody can see at all, and the
  hair-thin slats and bolts under ``MIN_PIECE_M``, are not in the table;
* **guns:** the two twin-barrel houses and the three guns of the starboard wing, each with its pivot, its muzzles and the way it
  points at rest, read off its barrel shells;
* **arcs:** the wing's and the fin's edges as lines, which the gold trim follows, and the point their plank rows fan out from;
* **notch:** the opening in the stern's edge.

What can be seen is found by splatting points of the surface into a depth buffer from ``VIEWS`` directions all round.

    .venv/bin/python3 tools/refview/centauri_vorchan_measure.py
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

STL = ROOT / "assets" / "source" / "centauri_vorchan" / "Centauri_Vorchan_Cruiser.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "centauri_vorchan_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4285571), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 304.0
MIN_PIECE_M = 0.8  # a shell smaller than this every way is a bolt
MIN_SLAT_M, SLAT_TALL_M = 0.12, 1.2  # a shell this thin and no taller is a hair-thin slat
SEEN_SHARE, SEEN_M2 = 0.03, 10.0  # a shell less of whose surface than both of these (share, area) can be seen is left out
CENTRE_M = 0.3
# The depth buffers: this many directions, a pixel and the points' spacing, and how far behind the nearest a point still shows.
VIEWS, PIXEL_M, SPACING_M, BEHIND_M = 48, 0.35, 0.2, 0.25


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame at the built length, and each triangle's shell."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    return tris, refview.shells(tris)


def seen_shares(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How much of each face can be seen from outside (0..1), and each face's area."""
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    normal = np.cross(e1, e2)
    area = 0.5 * np.linalg.norm(normal, axis=1)
    normal /= np.maximum(2.0 * area, 1e-12)[:, None]
    count = np.maximum(2, np.ceil(1.6 * area / SPACING_M**2)).astype(int)
    face = np.repeat(np.arange(len(tris)), count)
    rng = np.random.default_rng(1)
    u, v = rng.random(len(face)), rng.random(len(face))
    over = u + v > 1.0
    u[over], v[over] = 1.0 - u[over], 1.0 - v[over]
    points = (tris[face, 0] + u[:, None] * e1[face] + v[:, None] * e2[face]).astype(np.float32)
    k = np.arange(VIEWS) + 0.5
    polar, turn = np.arccos(1.0 - 2.0 * k / VIEWS), np.pi * (1.0 + 5.0**0.5) * k
    seen = np.zeros(len(points), dtype=np.int16)
    size = 2 * int(0.75 * LENGTH_M * 1.4 / PIXEL_M)
    for eye in np.stack([np.cos(turn) * np.sin(polar), np.sin(turn) * np.sin(polar), np.cos(polar)], axis=1):
        up = np.array([0.0, 1.0, 0.0]) if abs(eye[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
        right = np.cross(up, eye)
        right /= np.linalg.norm(right)
        x = ((points @ right.astype(np.float32)) / PIXEL_M + size // 2).astype(np.int64)
        y = ((points @ np.cross(eye, right).astype(np.float32)) / PIXEL_M + size // 2).astype(np.int64)
        depth, key = points @ eye.astype(np.float32), x * size + y
        nearest = np.full(size * size, -1e9, dtype=np.float32)
        np.maximum.at(nearest, key, depth)
        seen += (depth > nearest[key] - BEHIND_M) & ((normal @ eye)[face] > 0.05)
    return np.bincount(face, weights=seen >= 2, minlength=len(tris)) / count, area


def name_of(lo: np.ndarray, hi: np.ndarray, faces: int) -> str:
    """What a shell is, from its box (the ship's frame, m; the center line's and the starboard ones)."""
    c, size = 0.5 * (lo + hi), hi - lo
    x, y, z = float(c[0]), abs(float(c[1])), float(c[2])
    if size[0] > 380.0:
        return "wing" if hi[2] > 300.0 else "wing_frame"
    if size[0] < 8.0 and size[1] > 100.0:
        return "fin" if size[2] > 150.0 else "fin_rim"
    if abs(x) < 4.0 and lo[2] > 125.0 and (y > 20.0 or size[1] > 100.0) and size[0] < 8.5:
        return "fin_back" if size[1] > 100.0 else "fin_rib"
    if z < 72.0:  # the beak
        if size[2] > 60.0:
            return "beak"
        if abs(x) > 9.0 and hi[1] < 4.3 and z > 8.0:
            return "lip_rib"
        if z > 50.0 and y > 10.0:
            return "beak_hood"
        if faces >= 1000 and size[2] > 15.0:
            return "beak_pipe"
        return "beak_plate"
    if z < 82.5 and size[0] > 30.0:
        return "collar"
    if size[2] > 110.0 and size[0] > 60.0:
        return "core"
    if z < 123.5:
        if x > 13.0 and size.max() < 8.0 and faces < 90 and z > 81.0:
            return "neck_block"
        if size[0] > 25.0:
            return "neck_bar"
        if 70.0 < z < 93.0 and faces < 90 and size[2] > 15.0:
            return "neck_arm"
        if 104.0 < lo[2] < 106.0 and 100 < faces < 120:
            return "rail_foot"
        if faces > 250 and 2.0 < x < 13.0 and size[0] < 7.0:
            return "rail_cup"
        if z < 83.0:
            return "neck_pipe"
        return "neck_plate"
    if x > 148.0 or (z > 163.0 and x > 82.0):  # the wing's openings and their guns
        if size[2] > 25.0 and size[1] > 8.0:
            return "bay"
        if size[1] > 15.0:
            return "strap"
        if faces > 700 and size[1] > 5.5 and size[2] > 10.0:
            return "gun_house"
        if faces > 1000:
            return "gun_pipe"
        if size[1] < 4.0 and faces > 40 and lo[1] < 0.0 and size[0] < 7.0:
            return "gun_barrel"
        return "strap_cap" if y > 7.0 else "gun_foot"
    if size[1] > 25.0 and 70.0 < x < 82.0:
        return "strap"
    if 70.0 < x and y > 11.0:
        return "strap_cap"
    if size[0] > 130.0:
        return "pod" if y < 2.0 and size[1] < 16.0 else "wing_floor"
    if 283.0 < z:
        return "tail" if x < 8.0 else ("slot" if faces > 600 and size[1] > 12.0 and size[2] > 15.0 else "slot_rib")
    if abs(x) < 1.0 and size[2] > 70.0:
        return "tail"
    if size[2] > 55.0 and size[0] > 25.0 and lo[1] > 5.0:
        return "hump"
    if z > 203.0 and x < 34.0:
        return "hump_slat"
    if size[2] > 80.0 and size[0] > 25.0:
        return "pontoon"
    if z < 154.0 and y > 13.0 and x < 8.0 and lo[2] < 139.0 and size[2] > 5.0:
        return "turret_barrel"
    if x < 1.0 and y > 13.0 and size[0] > 15.0 and z < 166.0:
        return "turret_house"
    if x < 10.5 and y > 12.5 and z < 170.5:
        return "turret_detail"
    if 42.0 < x and z < 153.0:
        return "pod_front"
    if x > 38.0:
        if faces > 250 and size.max() > 5.0:
            return "pod_pipe"
        return "pod_plate"
    if faces > 1000 and size[2] > 60.0:
        return "pontoon_pipe"
    if x > 11.0:
        if 20.0 < x < 30.0 and y > 12.5 and size[2] < 2.5:
            return "pontoon_clamp"
        if faces > 250:
            return "pontoon_pipe"
        return "pontoon_plate"
    if size[2] > 40.0 and y < 11.0:
        return "rail"
    if faces > 250:
        return "core_fitting"
    return "core_plate"


def fan(points: np.ndarray) -> list[float]:
    """The center (across, z) and radius of the circle nearest an edge's points, its center on the center plane: the plank rows fan
    out from there."""
    a = np.column_stack([2.0 * points[:, 1], np.ones(len(points))])
    x = np.linalg.lstsq(a, (points**2).sum(axis=1), rcond=None)[0]
    return [0.0, round(float(x[0]), 3), round(float(np.sqrt(x[1] + x[0] ** 2)), 3)]


def edges(tris: np.ndarray, across: int, stations: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A crescent's leading and trailing edge as points (across, z) at the stations across it."""
    lead, trail = [], []
    for at in stations:
        z = refview.section_segments(tris, across, float(at)).reshape(-1, 3)[:, 2]
        lead.append((at, z.min()))
        trail.append((at, z.max()))
    return np.array(lead), np.array(trail)


def gun(barrels: list[np.ndarray], up: float) -> dict:
    """A gun from its barrel shells (one list a barrel): the way it points is its barrel's long axis, its pivot that axis where the
    barrel leaves the house, its muzzles the axis at the front."""
    muzzles, roots, ways = [], [], []
    for tris in barrels:
        p = tris.reshape(-1, 3)
        center = p.mean(axis=0)
        way = np.linalg.svd(p - center, full_matrices=False)[2][0]
        way = way if way[2] < 0.0 else -way
        s = (p - center) @ way
        ends = [p[(s > s.max() - 0.6)], p[(s < s.min() + 0.6)]]
        a, b = (0.5 * (e.min(axis=0) + e.max(axis=0)) for e in ends)
        muzzles.append(a)
        roots.append(b)
        ways.append((a - b) / np.linalg.norm(a - b))
    way = np.mean(ways, axis=0)
    r = lambda v: [round(float(c), 3) for c in v]  # noqa: E731
    return {"pivot": r(np.mean(roots, axis=0)), "forward": r(way / np.linalg.norm(way)), "up": [0.0, up, 0.0], "muzzles": [r(m) for m in muzzles]}


def main() -> int:
    tris, labels = ship()
    seen, area = seen_shares(tris)
    shells, skipped = [], {"thin or small": 0, "never seen": 0}
    parts: dict[str, list[tuple[int, np.ndarray]]] = {}
    for i in np.unique(labels):
        faces = np.flatnonzero(labels == i)
        p = tris[faces].reshape(-1, 3)
        lo, hi = p.min(axis=0), p.max(axis=0)
        if 0.5 * (lo[0] + hi[0]) < -CENTRE_M:
            continue  # a port shell: its starboard twin's mirror
        size = np.sort(hi - lo)
        if size[2] < MIN_PIECE_M or (size[0] < MIN_SLAT_M and size[1] < SLAT_TALL_M):
            skipped["thin or small"] += 1
            continue
        in_sight = float((seen[faces] * area[faces]).sum())
        if in_sight < min(SEEN_M2, SEEN_SHARE * float(area[faces].sum())):
            skipped["never seen"] += 1
            continue
        side = "r" if lo[0] > -0.02 and 0.5 * (lo[0] + hi[0]) > CENTRE_M else "a"
        name = name_of(lo, hi, len(faces))
        shells.append({"id": int(i), "name": name, "side": side, "faces": len(faces), "box": [round(float(v), 2) for v in (*lo, *hi)]})
        parts.setdefault(name, []).append((int(i), tris[faces]))
    barrels = {u: [t for _, t in parts["turret_barrel"] if t[..., 1].mean() * u > 0 and len(t) == 624] for u in (1.0, -1.0)}
    flip = np.array([-1.0, 1.0, 1.0])
    guns = {"accelerator_top": gun([barrels[1.0][0], barrels[1.0][0] * flip], 1.0), "accelerator_keel": gun([barrels[-1.0][0], barrels[-1.0][0] * flip], -1.0)}
    for k, (a, b) in enumerate(((84.0, 112.0), (118.0, 142.0), (148.0, 172.0))):
        own = [t for _, t in parts["gun_barrel"] if a < t[..., 0].mean() < b]
        guns[f"wing_gun_{k + 1}_r"] = gun([np.concatenate(own)], 1.0)
    wing, fin = (next(t for _, t in parts[n]) for n in ("wing", "fin"))
    fin = next(t for _, t in parts["fin"] if t[..., 1].mean() > 0.0)
    wing_lead, wing_trail = edges(wing, 0, np.linspace(54.0, 195.9, 72))
    fin_lead, fin_trail = edges(fin, 1, np.linspace(2.0, 126.5, 72))
    line = lambda q: [[round(float(a), 2), round(float(b), 2)] for a, b in q]  # noqa: E731
    arcs = {"wing_fan": fan(wing_trail), "fin_fan": fan(fin_trail), "wing_lead": line(wing_lead), "wing_trail": line(wing_trail), "fin_lead": line(fin_lead), "fin_trail": line(fin_trail)}
    slot = next(e["box"] for e in shells if e["name"] == "slot")
    table = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "left_out": skipped, "guns": guns, "arcs": arcs, "notch": slot}
    lines = ",\n ".join(json.dumps(s, separators=(",", ":")) for s in shells)
    head = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v, separators=(',', ':'))}" for k, v in table.items())
    OUT.write_text("{" + head + ',\n "shells": [\n ' + lines + "\n]}\n", encoding="utf-8", newline="\n")
    drawn = sum((2 if s["side"] == "r" else 1) * s["faces"] for s in shells)
    print(f"{len(shells)} shells, {drawn} faces with their port twins, left out {skipped}")
    for name in sorted(parts):
        print(f"  {name:16s} {len(parts[name]):4d} shells {sum(len(t) for _, t in parts[name]):6d} faces")
    print({k: arcs[k] for k in ("wing_fan", "fin_fan")}, arcs["fin_lead"][::8], arcs["fin_trail"][::8])
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Find the Warlock's 36 turrets in its source model and write their seats (``parts/ea_warlock_data/seats.json``).

The model is one welded shell, so no turret is a part of its own. Each stands on a round pedestal or is sunk a little into its deck:
:func:`turret_faces` takes the faces reached from a turret's roof without going below its cut plane (the house's underside, or the deck
of a sunk one), and :func:`seats` reads each turret's turning axis, the way it rests and how far it is sunk off its own faces, by
laying the first of its kind over it.

The frame is the ship's: x to starboard, y up, z aft from the nose, meters at 1 992 m. Bearings: 0 ahead, 90 starboard.

    .venv/bin/python3 tools/refview/ea_warlock_measure.py
"""

from __future__ import annotations

import functools
import json
import sys
from collections import deque
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.core import stl_clean  # noqa: E402
from tools.refview import hull_measure, refview  # noqa: E402

MODEL = ROOT / "assets" / "source" / "ea_warlock" / "EA-Warlock_destroyer_1992m.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_warlock_data" / "seats.json"
LICENCE = (
    "CC BY-SA (https://creativecommons.org/licenses/by-sa/3.0/): measured from a third-party reference model by Mike1701 "
    "(https://www.thingiverse.com/thing:417538), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+x", "+z", "-y")  # the file's axes for starboard, up, aft
LENGTH_M = 1992.0
WELD_M = 1e-3
BIG, SMALL = "big", "small"
# Where each turret is looked for: about its turning axis (x, z), its bore's height, the way it rests and the side of the hull it stands
# on (1 above, -1 below). Read off close-ups; :func:`seats` measures the exact ones.
LOOK = {
    "T1": (0, 102.5, 400, 0, 1), "T2": (0, 137.5, 710, 0, 1), "T3": (0, 162, 1265, 0, 1), "T4": (0, 162, 1341, 180, 1), "T5": (0, -163, 710, 0, -1),
    "T6": (65, -163, 919, 0, -1), "T7": (-65, -163, 919, 0, -1), "T8": (0, -149, 1106, 180, -1), "T9": (46, -74, 1405, 180, -1), "T10": (-46, -74, 1405, 180, -1),
    "R1": (-27, 137.5, 940, -90, 1), "R2": (27, 137.5, 940, 90, 1),
    "S1": (26, 131, 784, 0, 1), "S2": (-26, 131, 784, 0, 1), "S3": (26, 131, 865, 180, 1), "S4": (-26, 131, 865, 180, 1), "S5": (26, 131, 1028, 0, 1),
    "S6": (-26, 131, 1028, 0, 1), "S7": (26, 131, 1184, 0, 1), "S8": (-26, 131, 1184, 0, 1), "S9": (115.5, 53, 1331, 0, 1), "S10": (132, 47.5, 1356, 126, 1),
    "S11": (105, 47.5, 1393, 126, 1), "S12": (-144, 38, 1306, 0, 1), "S13": (-111, 34.5, 1418, -90, 1), "S14": (60, -126, 700, 0, -1), "S15": (-60, -126, 700, 0, -1),
    "S16": (26, -125, 970, 180, -1), "S17": (-26, -125, 970, 180, -1), "S18": (26, -125, 1056, 180, -1), "S19": (-26, -125, 1056, 180, -1),
    "S20": (115.5, -14, 1331, 0, -1), "S21": (132, -6.5, 1356, 126, -1), "S22": (105, -6.5, 1393, 126, -1), "S23": (-144, -19, 1306, 0, -1), "S24": (-111, -15, 1418, -90, -1),
}  # fmt: skip
FIRST = {BIG: "T2", SMALL: "S1"}  # the turret of each kind the others are laid over; both stand whole on a pedestal
# By kind: how far round the axis the cut plane is looked for, between which heights under the bore, and how near the axis the roof is.
SEARCH = {BIG: (30.0, (-14.0, -9.5), 10.0), SMALL: (14.0, (-8.5, -4.0), 5.0)}
ON_PLANE_M = 0.03
ROOF_M = 0.08  # a corner this near the highest one is on the roof
SQUARE_DEG = 1.0  # a turret this near a quarter turn stands square to the ship


def kind_of(name: str) -> str:
    return SMALL if name.startswith("S") else BIG


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The model in the ship's frame as ``(vertices, faces)``, corners at one place one vertex."""
    raw, _ = refview.read_stl(MODEL)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    return stl_clean.welded(tris, WELD_M)


@functools.lru_cache(maxsize=1)
def _neighbors() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Each face's own normal, and the faces across its edges as (start, list) of a packed table."""
    v, f = ship()
    n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    n /= np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
    edges = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), axis=1)
    key = edges[:, 0].astype(np.int64) * len(v) + edges[:, 1]
    order = np.argsort(key, kind="stable")
    same = key[order][1:] == key[order][:-1]
    a, b = order[:-1][same] % len(f), order[1:][same] % len(f)
    pairs = np.concatenate([np.stack([a, b], axis=1), np.stack([b, a], axis=1)])
    pairs = pairs[np.argsort(pairs[:, 0], kind="stable")]
    start = np.searchsorted(pairs[:, 0], np.arange(len(f) + 1))
    return n, start, pairs[:, 1]


def cut_height(name: str) -> float:
    """The height of a turret's cut plane: the level most corners round its axis lie on, under its bore."""
    v, _ = ship()
    x, y, z, _, side = LOOK[name]
    reach, (low, high), _ = SEARCH[kind_of(name)]
    near = np.hypot(v[:, 0] - x, v[:, 2] - z) < reach
    under = (v[near, 1] - y) * side
    levels, counts = np.unique(np.round(under[(under > low) & (under < high)], 2), return_counts=True)
    return float(y + side * levels[np.argmax(counts)])


@functools.lru_cache(maxsize=None)
def turret_faces(name: str, cut: float | None = None) -> np.ndarray:
    """The model's faces that are one turret: from its roof, across every face that lies on or over its cut plane (``cut``, else the
    level found by :func:`cut_height`) and is not the deck."""
    v, f = ship()
    normal, start, across = _neighbors()
    x, _, z, _, side = LOOK[name]
    over = ((v[:, 1] - (cut_height(name) if cut is None else cut)) * side)[f]
    deck = (np.abs(over) < ON_PLANE_M).all(axis=1) & (normal[:, 1] * side > 0.5)
    ok = (over > -ON_PLANE_M).all(axis=1) & ~deck
    middle = v[f].mean(axis=1)
    near = np.flatnonzero(ok & (np.hypot(middle[:, 0] - x, middle[:, 2] - z) < SEARCH[kind_of(name)][2]))
    seed = int(near[np.argmax(over[near].mean(axis=1))])
    seen = np.zeros(len(f), dtype=bool)
    seen[seed] = True
    queue = deque([seed])
    while queue:
        k = queue.popleft()
        for j in across[start[k] : start[k + 1]]:
            if ok[j] and not seen[j]:
                seen[j] = True
                queue.append(int(j))
    return np.flatnonzero(seen)


def rim_loops(faces: np.ndarray) -> list[list[int]]:
    """The open rims of a set of faces, each as its vertices in order, turning as the faces beside it do."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    key = np.sort(edges, axis=1)
    _, inverse, counts = np.unique(key, axis=0, return_inverse=True, return_counts=True)
    after: dict[int, list[int]] = {}
    for a, b in edges[counts[inverse.reshape(-1)] == 1].tolist():
        after.setdefault(a, []).append(b)
    out = []
    while after:
        first = min(after)
        loop, b = [first], after[first].pop()
        if not after[first]:
            del after[first]
        while b != first and b in after:
            loop.append(b)
            nxt = after[b].pop()
            if not after[b]:
                del after[b]
            b = nxt
        out.append(loop)
    return out


def frame(bearing_deg: float, side: int) -> np.ndarray:
    """A turret's axes as rows: its right, the way out of the hull, and aft along its barrels."""
    a = np.radians(bearing_deg)
    ahead, up = np.array([np.sin(a), 0.0, -np.cos(a)]), np.array([0.0, float(side), 0.0])
    return np.stack([np.cross(ahead, up), up, -ahead])


def _roof(points: np.ndarray, axes: np.ndarray) -> np.ndarray:
    """The middle of a turret's roof (its highest flat) and that height, in the ship's frame."""
    own = points @ axes.T
    top = own[own[:, 1] > own[:, 1].max() - ROOF_M]
    middle = np.array([0.5 * (top[:, 0].min() + top[:, 0].max()), own[:, 1].max(), 0.5 * (top[:, 2].min() + top[:, 2].max())])
    return middle @ axes


def _bearing(tris: np.ndarray, guess_deg: float) -> float:
    """The way a turret's barrels point. Its house's walls and its barrels' sides face square to it or along it, so the walls' normals
    folded onto a quarter turn give the way but for quarter turns; the guess picks among those."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.sqrt((n * n).sum(axis=1))
    upright = np.abs(n[:, 1]) < 0.05 * area
    turn = 4.0 * np.arctan2(n[upright, 0], -n[upright, 2])
    folded = np.degrees(np.arctan2((area[upright] * np.sin(turn)).sum(), (area[upright] * np.cos(turn)).sum())) / 4.0
    return float(folded + 90.0 * round((guess_deg - folded) / 90.0))


@functools.lru_cache(maxsize=1)
def _firsts() -> dict[str, dict]:
    """The first turret of each kind: its roof's middle over its turning axis (the pedestal's middle) and over its cut plane."""
    v, f = ship()
    out = {}
    for kind, name in FIRST.items():
        faces = f[turret_faces(name)]
        points = v[np.unique(faces)]
        guess, side = LOOK[name][3], LOOK[name][4]
        bearing = round(_bearing(v[faces], guess))  # both stand square to the ship
        axes = frame(bearing, side)
        ring = v[max(rim_loops(faces), key=len)]
        axis = 0.5 * (ring.min(axis=0) + ring.max(axis=0))
        roof = _roof(points, axes)
        out[kind] = {"roof_off_axis": ((roof - axis) @ axes.T)[[0, 2]], "roof_over_cut": float((roof[1] - cut_height(name)) * side)}
    return out


def hand_of(points: np.ndarray, axes: np.ndarray, origin: np.ndarray) -> int:
    """Which side of a small turret its long barrel is on: 1 to its right, -1 to its left."""
    own = (points - origin) @ axes.T
    muzzle = own[own[:, 2] < own[:, 2].min() + 1.0]
    return 1 if muzzle[:, 0].mean() > 0.0 else -1


@functools.lru_cache(maxsize=1)
def seats() -> list[dict]:
    """Every turret's seat: where its turning axis meets the cut plane of the first of its kind (``pivot``; a sunk turret's lies under
    its deck by ``sunk_m``), the way out of the hull, the bearing it rests at and, for a small one, its hand."""
    v, f = ship()
    out = []
    for name, (_, _, _, guess, side) in LOOK.items():
        kind = kind_of(name)
        first = _firsts()[kind]
        faces = f[turret_faces(name)]
        points = v[np.unique(faces)]
        measured = _bearing(v[faces], guess)
        bearing = float(round(measured)) if abs(measured - round(measured / 90.0) * 90.0) > SQUARE_DEG else round(measured / 90.0) * 90.0
        axes = frame(bearing, side)
        roof = _roof(points, axes)
        pivot = roof - np.array([first["roof_off_axis"][0], first["roof_over_cut"], first["roof_off_axis"][1]]) @ axes
        cut = cut_height(name)
        if (cut - pivot[1]) * side < -ON_PLANE_M:  # it stands on a taller pedestal: cut where the first of its kind is
            cut = float(pivot[1])
            faces = f[turret_faces(name, round(cut, 2))]
        seat = {"name": name, "kind": kind, "pivot": [round(float(c), 2) for c in pivot], "side": int(side), "rest_deg": float(bearing),
                "sunk_m": round(float((cut - pivot[1]) * side), 2), "cut_y": round(cut, 2), "faces": int(len(faces))}  # fmt: skip
        if kind == SMALL:
            seat["hand"] = hand_of(points, axes, pivot)
        out.append(seat)
    return out


def main() -> int:
    table = {"model": MODEL.name, "length_m": LENGTH_M, "mapping": list(MAPPING), "seats": seats()}
    hull_measure.write_table(OUT, table, LICENCE)
    for s in table["seats"]:
        print(s)
    print(f"wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

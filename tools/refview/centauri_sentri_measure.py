"""Sort the Centauri Sentri's source model into the generator's table (``parts/centauri_sentri_data/shells.json``).

The model (``assets/source/centauri_sentri/Centari_Sentri_Fighter.stl``, under Git LFS) is 241 separate shells and is drawn as it is
(``parts/centauri_sentri_source.py``). The table says, by the cleaned model's face and shell numbers:

* **shells:** each middle or starboard shell's name (:data:`NAMES`) with its face count and corners, m. The port ones are left out: the
  build mirrors the starboard ones;
* **skin, bay, frame, glass:** the regions of the crescent's and the pod's shells that wear paint of their own, each a patch of faces
  that sharp edges bound: the crescent's top and belly, the floors and the walls of its open bays, the lattice round them, the pod's
  window panes;
* **turned, backs:** the faces some view outside sees from behind. A renderer that draws front faces only shows a hole there. Those no view
  sees from the front are wound the wrong way and the build turns them over; the others it draws from both sides.

The frame is the ship's: x to starboard, y up from the model's middle, z aft from the horns' tips.

    .venv/bin/python3 tools/refview/centauri_sentri_measure.py
"""

from __future__ import annotations

import concurrent.futures
import functools
import json
import math
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.procgen.core import stl_clean  # noqa: E402
from tools.refview import refview  # noqa: E402

STL = ROOT / "assets" / "source" / "centauri_sentri" / "Centari_Sentri_Fighter.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "centauri_sentri_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4163809), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+y", "+z", "+x")  # the file's axes for starboard, up and aft
LENGTH_M = 15.45

# Each middle or starboard shell's name, by its number in the cleaned model; the small fittings in the gun's two bays and the engine bay
# are named by their size (:func:`name_of`).
NAMES: dict[str, tuple[int, ...]] = {
    "crescent": (0,), "pod": (2531,), "strut": (3324,), "strut_step": (3347, 3353, 3369), "tail_post": (3323,), "tail_spine": (3377,),
    "tail_fin": (3288, 3292, 3296, 3300), "gun": (5578,), "fairing": (5562,), "hose": (5239, 5906), "engine": (3587, 4362), "band": (3596, 4372),
    "bay_block": (3487, 3482, 3479, 3501, 3515, 4211, 4337, 4341, 4345), "bay_pipe": (3582, 4801, 4029, 4030, 4315, 4327),
}  # fmt: skip
SKIPPED = (3309,)  # a flat scrap with no area
PIPE_FACES = (12, 16, 80, 96, 128, 140, 144)  # the fittings with so many faces are tubes and rods, the others blocks and fins
CREASE_DEG, PANE_CREASE_DEG = 25.0, 14.0
SKIN_M2 = 100.0  # the crescent's top and its belly are patches larger than this
VIEWS, VIEW_PX, SEEN_PX = 90, 900, 3  # the views round the ship that look for backs, and the pixels that count as seen
WORKERS = 6


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The cleaned model in the ship's frame at the built length, and each triangle's shell."""
    raw, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    tris = stl_clean.cleaned(tris)
    vertices, faces = stl_clean.welded(tris)
    return tris, stl_clean.shell_labels(faces, len(vertices))


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def _areas(tris: np.ndarray) -> np.ndarray:
    return 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)


def patches(tris: np.ndarray, crease_deg: float) -> np.ndarray:
    """A label per face: faces joined across edges that turn less than the crease have the same one."""
    _, faces = stl_clean.welded(tris)
    n, cos = _normals(tris), math.cos(math.radians(crease_deg))
    beside: dict[tuple[int, int], list[int]] = {}
    for i, row in enumerate(faces.tolist()):
        for k in range(3):
            a, b = row[k], row[(k + 1) % 3]
            beside.setdefault((min(a, b), max(a, b)), []).append(i)
    home = list(range(len(tris)))

    def find(i: int) -> int:
        while home[i] != i:
            home[i] = home[home[i]]
            i = home[i]
        return i

    for owners in beside.values():
        for other in owners[1:]:
            if n[owners[0]] @ n[other] > cos:
                a, b = find(owners[0]), find(other)
                home[max(a, b)] = min(a, b)
    return np.array([find(i) for i in range(len(tris))])


def crescent_regions(tris: np.ndarray, labels: np.ndarray) -> dict[str, list[int]]:
    """The crescent's faces by what they are: its skin, the lattice's frame, and the bays' floors and walls inside the frame."""
    own = np.flatnonzero(labels == NAMES["crescent"][0])
    t = tris[own]
    patch, n, area = patches(t, CREASE_DEG), _normals(t), _areas(t)
    middle = t.mean(axis=1)
    skin, bay, wall = (np.zeros(len(own), dtype=bool) for _ in range(3))
    for p in np.unique(patch):
        faces = patch == p
        size = float(area[faces].sum())
        mean = (n[faces] * area[faces, None]).sum(axis=0) / size
        at = (middle[faces] * area[faces, None]).sum(axis=0) / size
        x = abs(at[0])
        tray = x < 4.2 and at[1] < 0.45 and at[2] > 11.0  # hung under the belly on two legs
        rail = x < 2.62 and at[2] > 13.7 and at[1] > 1.9 and mean[1] > -0.5  # the toothed rail over the bells, with its lip
        if size > SKIN_M2 or tray or rail or (2.6 < x < 2.8 and at[2] > 13.8):
            skin |= faces
        elif x < 2.62 and at[2] > 13.1 and at[1] > 0.8 and mean[2] < 0.9 and faces.sum() <= 12:  # the engine bay's roof, floor and ends
            wall |= faces
        elif faces.sum() <= 4 and size > 0.01:
            out = mean * (1.0, 0.0, 1.0) @ (at - (0.0, at[1], -6.8)) / np.hypot(at[0], at[2] + 6.8)
            floor = (-out if at[2] < 8.6 and out < 0.0 else out) > 0.55 and abs(mean[1]) < 0.75
            bay |= faces & floor
            wall |= faces & (not floor)
        if x < 2.62 and 13.1 < at[2] < 13.5 and mean[2] > 0.95 and size > 1.0:  # the engine bay's front wall
            bay |= faces
            wall &= ~faces
    return {"skin": own[skin].tolist(), "bay": own[bay].tolist(), "wall": own[wall].tolist()}


def glass_faces(tris: np.ndarray, labels: np.ndarray) -> list[int]:
    """The pod's window panes: the roof's and the two sides', between the thin bars."""
    own = np.flatnonzero(labels == NAMES["pod"][0])
    t = tris[own]
    patch, n, area, middle = patches(t, PANE_CREASE_DEG), _normals(t), _areas(t), t.mean(axis=1)
    pane = np.zeros(len(own), dtype=bool)
    for p in np.unique(patch):
        faces = patch == p
        lo, hi = middle[faces][:, 2].min(), middle[faces][:, 2].max()
        up = float((n[faces, 1] * area[faces]).sum() / area[faces].sum())
        pane |= faces & (6.5 < lo and hi < 8.5 and up > 0.5 and area[faces].sum() > 0.5)
    return own[pane].tolist()


def _seen_from(k: int) -> tuple[list[int], list[int]]:
    """The faces view ``k`` of :data:`VIEWS`, evenly over the sphere, sees from the front and those it sees from behind."""
    from tools.refview.soft_render import Camera, draw  # noqa: PLC0415

    tris, _ = ship()
    vertices, faces = tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3)
    n, middle = _normals(tris), 0.5 * (vertices.min(axis=0) + vertices.max(axis=0))
    up = 1.0 - 2.0 * (k + 0.5) / VIEWS
    turn, out = math.pi * (3.0 - math.sqrt(5.0)) * k, math.sqrt(1.0 - up * up)
    way = np.array([out * math.cos(turn), up, out * math.sin(turn)])
    shown = draw(vertices, faces, Camera(middle + 40.0 * way, middle, np.array([0.0, 1.0, 0.0]), 40.0, 26.0), VIEW_PX, VIEW_PX, near=0.05).face
    ids, pixels = np.unique(shown[shown >= 0], return_counts=True)
    toward = n[ids] @ way
    return ids[(pixels >= SEEN_PX) & (toward > 0.02)].tolist(), ids[(pixels >= SEEN_PX) & (toward < -0.02)].tolist()


def back_faces() -> tuple[list[int], list[int]]:
    """The faces seen from behind: those no view sees from the front (wound the wrong way), and those seen from both sides."""
    front: set[int] = set()
    back: set[int] = set()
    with concurrent.futures.ProcessPoolExecutor(WORKERS) as pool:
        for ahead, behind in pool.map(_seen_from, range(VIEWS)):
            front.update(ahead)
            back.update(behind)
    return sorted(back - front), sorted(back & front)


def name_of(number: int, faces: int) -> str:
    """A shell's name: from the table, or by its shape for the small fittings."""
    for name, ids in NAMES.items():
        if number in ids:
            return name
    return "fitting_pipe" if faces in PIPE_FACES else "fitting_block"


def main() -> int:
    tris, labels = ship()
    shells = []
    for i in np.unique(labels).tolist():
        own = tris[labels == i].reshape(-1, 3)
        if i in SKIPPED or own[:, 0].mean() < -0.02:
            continue
        box = np.round(np.concatenate([own.min(axis=0), own.max(axis=0)]), 3) + 0.0
        shells.append({"id": i, "name": name_of(i, len(own) // 3), "faces": len(own) // 3, "box": box.tolist()})
    turned, backs = back_faces()
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, **crescent_regions(tris, labels),
            "glass": glass_faces(tris, labels), "turned": turned, "backs": backs}
    lines = ",\n".join("  " + json.dumps(s, separators=(",", ":")) for s in shells)
    body = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("{" + body + ',\n "shells": [\n' + lines + "\n ]}\n", encoding="utf-8", newline="\n")
    print(f"{len(shells)} shells, {len(head['glass'])} panes' faces, {len(turned)} faces wound the wrong way, {len(backs)} seen from both sides -> {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

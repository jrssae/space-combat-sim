"""Sort the Narn Frazi's source model into the generator's table (``parts/narn_frazi_data/shells.json``).

The model (``assets/source/narn_frazi/Narn_Fighter.stl``, under Git LFS) is 150 separate shells and is drawn as it is
(``parts/narn_frazi_source.py``). The table says, by the cleaned model's face and shell numbers:

* **shells:** each middle or starboard shell's name (:data:`NAMES`) with its face count and corners, m. The port ones are left out: the
  build mirrors the starboard ones;
* **glass:** the faces of the cockpit that are window panes, by the planes they lie in (:data:`PANES`);
* **turned, backs:** the faces some view outside sees from behind. A renderer that draws front faces only shows a hole there. Those no view
  sees from the front are wound the wrong way and the build turns them over; the others, where the model's skin is folded or open, it draws
  from both sides.

The frame is the ship's: x to starboard, y up from the model's middle, z aft from the wing prongs' tips.

    .venv/bin/python3 tools/refview/narn_frazi_measure.py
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

STL = ROOT / "assets" / "source" / "narn_frazi" / "Narn_Fighter.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "narn_frazi_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Badhaircut55 (https://www.thingiverse.com/thing:4238801), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 22.0

# Each middle or starboard shell's name, by its number in the cleaned model.
NAMES: dict[str, tuple[int, ...]] = {
    "wing": (0,), "cockpit": (3764,), "window_side": (5280,), "window_top": (4257,), "roof_vent": (4997, 5207),
    "spine": (4204,), "spine_floor": (4241,), "spine_mast": (4511,), "spine_step": (4394, 4395, 4397, 4399),
    "belly_pipe": (4434, 4716, 5045), "belly_ring": (5136, 5138, 5140, 5142, 5144, 5146, 5148, 5150, 5152, 5154),
    "housing": (5785,), "housing_plate": (5978, 5980, 8914, 8916), "housing_tube": (5991, 6101, 8958, 9135), "housing_frame": (6282,),
    "housing_strip": (6355, 6471), "housing_fin": (7261, 7764, 7931, 8157, 8239, 8523),
    "gun": (6481,), "gun_foot": (6351,), "gun_fin": (6586, 6786, 7263, 7460, 7489, 7816, 7836, 8007, 8021, 8139),
    "tank": (5868,), "engine": (5501,), "nozzle": (5509,), "jet_down": (5960,), "jet_up": (6023,),
    "engine_fin": (5583, 5638, 5990, 6078, 6866, 7221, 8225, 8442), "side_rib": (9156, 9158, 9160, 9162, 9164), "strake": (9206,),
    "fin": (8196,), "fin_lamp": (9025, 9027, 9029, 9031), "fin_strip": (9116,),
}  # fmt: skip
# The window panes' planes on the starboard side (normal, distance from the origin): the front panes, those over the pilot, the sides.
PANES = (
    (0.0, 0.87, -0.50, -1.761), (0.0, 0.86, -0.51, -1.839), (0.0, 0.81, -0.59, -2.149), (0.0, 0.93, -0.37, -0.934), (0.0, 0.98, -0.19, 0.227),
    (0.48, 0.80, -0.36, -1.004), (0.47, 0.82, -0.32, -0.774), (0.52, 0.73, -0.44, -1.419), (0.45, 0.80, -0.39, -1.156), (0.45, 0.85, -0.27, -0.382),
    (0.44, 0.77, -0.46, -1.645),
)  # fmt: skip
PANE_OFF_M, PANE_TURN = 0.012, 0.012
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


def glass_faces(tris: np.ndarray, labels: np.ndarray) -> list[int]:
    """The cockpit's faces that lie in a pane's plane."""
    own = np.flatnonzero(labels == NAMES["cockpit"][0])
    n = _normals(tris[own])
    off = (n * tris[own, 0]).sum(axis=1)
    n[:, 0] = np.abs(n[:, 0])
    pane = np.zeros(len(own), dtype=bool)
    for *normal, distance in PANES:
        pane |= (np.abs(n - np.array(normal)).max(axis=1) < PANE_TURN) & (np.abs(off - distance) < PANE_OFF_M)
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
    shown = draw(vertices, faces, Camera(middle + 40.0 * way, middle, np.array([0.0, 1.0, 0.0]), 40.0, 23.0), VIEW_PX, VIEW_PX, near=0.05).face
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


def main() -> int:
    tris, labels = ship()
    shells = []
    for name, ids in NAMES.items():
        for i in ids:
            own = tris[labels == i].reshape(-1, 3)
            box = np.round(np.concatenate([own.min(axis=0), own.max(axis=0)]), 3) + 0.0
            shells.append({"id": i, "name": name, "faces": len(own) // 3, "box": box.tolist()})
    turned, backs = back_faces()
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "glass": glass_faces(tris, labels),
            "turned": turned, "backs": backs}
    lines = ",\n".join("  " + json.dumps(s, separators=(",", ":")) for s in shells)
    body = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("{" + body + ',\n "shells": [\n' + lines + "\n ]}\n", encoding="utf-8", newline="\n")
    print(f"{len(shells)} shells, {len(head['glass'])} panes' faces, {len(turned)} faces wound the wrong way, {len(backs)} seen from both sides -> {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

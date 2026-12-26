"""Sort the Delta-V raider's source model into the generator's table (``parts/raider_fighter_data/shells.json``).

The model (``assets/source/raider_fighter/Raider_Fighter_16m.stl``, under Git LFS) is 131 separate shells and is drawn as it is
(``parts/raider_fighter_source.py``). The table says, by the cleaned model's face and shell numbers:

* **shells:** each middle or starboard shell's name (:data:`NAMES`) with its face count and corners, m. The port ones are left out: the
  build mirrors the starboard ones;
* **backs:** the faces some view outside sees from behind, where the model's skin is folded, open or wound the wrong way. A renderer that
  draws front faces only shows a hole there, so the build draws them from both sides.

The frame is the ship's: x to starboard, y up from the wing's middle plane, z aft from the nose.

    .venv/bin/python3 tools/refview/raider_fighter_measure.py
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

STL = ROOT / "assets" / "source" / "raider_fighter" / "Raider_Fighter_16m.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "raider_fighter_data" / "shells.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by the author of "
    "https://www.thingiverse.com/thing:4134929, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")  # the file's axes for starboard, up and aft
LENGTH_M = 16.0
WING_PLANE_M = 0.1714  # the wing's middle plane lies this far under the middle of the model's box

# Each middle or starboard shell's name, by its number in the cleaned model.
NAMES: dict[str, tuple[int, ...]] = {
    "wing": (0,), "body": (1030,), "ridge": (1909,), "vane": (2862, 2912, 2983, 3086, 3167, 3239, 3378),
    "inner_gun": (3789,), "outer_gun": (4084,), "gun_plug": (3817,),
    "gun_bay": (3759, 3763, 3767, 3771, 3791, 3793, 3878, 3880, 3900, 3904, 3935, 3971, 3973, 4012, 4014, 4016, 4042, 4048, 4052, 4078, 4307, 4339),
    "tray": (1913,), "keel_box": (1982,), "keel_fin": (2430, 2559),
    "tail_frame": (1998,), "tail_pipe": (2230, 2269), "tail_fitting": (2213, 2302, 2304, 2440, 2443, 2517, 2532, 2551, 2577, 2631, 2670, 2704),
    "louvre": (2743, 2755, 2769, 3262, 3295, 3299, 3304, 3308, 3312),
    "ramp": (2990,), "ramp_foot": (3011, 3015, 3058, 3062), "cheek": (3340,), "pod": (3431,), "pod_core": (3497,),
}  # fmt: skip
VIEWS, VIEW_PX, SEEN_PX = 60, 1200, 3  # the views round the ship that look for backs, and the pixels that count as seen
VIEW_M = 15.0  # how much of the ship a view shows, without perspective
GRAZING = 0.02  # a face seen from behind flatter than this is an edge, not a hole
BACK_SHARE = 0.1  # and so is one that shows less than this share of itself
WORKERS = 3


@functools.lru_cache(maxsize=1)
def ship() -> tuple[np.ndarray, np.ndarray]:
    """The cleaned model in the ship's frame at the built length, and each triangle's shell."""
    raw, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    tris = stl_clean.cleaned(tris) + np.array([0.0, WING_PLANE_M, 0.0])
    vertices, faces = stl_clean.welded(tris)
    return tris, stl_clean.shell_labels(faces, len(vertices))


def _seen_from(k: int) -> list[int]:
    """The faces view ``k`` of :data:`VIEWS`, evenly over the sphere, sees from behind."""
    from tools.refview.soft_render import Camera, draw  # noqa: PLC0415

    tris, _ = ship()
    vertices, faces = tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3)
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    twice = np.maximum(np.linalg.norm(n, axis=1), 1e-12)
    middle = np.array([4.0, 0.0, 9.0])  # the starboard half and the middle: port is drawn as starboard's mirror
    up = 1.0 - 2.0 * (k + 0.5) / VIEWS
    turn, out = math.pi * (3.0 - math.sqrt(5.0)) * k, math.sqrt(1.0 - up * up)
    way = np.array([out * math.cos(turn), up, out * math.sin(turn)])
    shown = draw(vertices, faces, Camera(middle + 40.0 * way, middle, np.array([0.0, 1.0, 0.0]), 40.0, VIEW_M), VIEW_PX, VIEW_PX, near=0.05).face
    ids, pixels = np.unique(shown[shown >= 0], return_counts=True)
    toward = n[ids] @ way / twice[ids]
    whole = 0.5 * twice[ids] * np.abs(toward) * (VIEW_PX / VIEW_M) ** 2  # its pixels unhidden
    return ids[(pixels >= np.maximum(SEEN_PX, BACK_SHARE * whole)) & (toward < -GRAZING)].tolist()


def back_faces() -> list[int]:
    """The faces seen from behind."""
    with concurrent.futures.ProcessPoolExecutor(WORKERS) as pool:
        return sorted({i for behind in pool.map(_seen_from, range(VIEWS)) for i in behind})


def main() -> int:
    tris, labels = ship()
    named = sorted(i for ids in NAMES.values() for i in ids)
    beside = [int(i) for i in np.unique(labels) if tris[labels == i][..., 0].max() > 1e-3]
    if named != beside:
        raise SystemExit(f"shells without a name, or names without a shell: {sorted(set(named) ^ set(beside))}")
    shells = []
    for name, ids in NAMES.items():
        for i in ids:
            own = tris[labels == i].reshape(-1, 3)
            box = np.round(np.concatenate([own.min(axis=0), own.max(axis=0)]), 3) + 0.0
            shells.append({"id": i, "name": name, "faces": len(own) // 3, "box": box.tolist()})
    backs = back_faces()
    head = {"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "wing_plane_m": WING_PLANE_M, "backs": backs}
    lines = ",\n".join("  " + json.dumps(s, separators=(",", ":")) for s in shells)
    body = ",\n ".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in head.items())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("{" + body + ',\n "shells": [\n' + lines + "\n ]}\n", encoding="utf-8", newline="\n")
    print(f"{len(shells)} shells, {len(backs)} faces seen from behind -> {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

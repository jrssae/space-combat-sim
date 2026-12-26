"""The White Star's docking collar: three sleeves, one inside the other, that slide down out of the belly and in again. A model of its own
beside the hull's, as the bay door's plates are.

In, nothing of it is drawn and the belly is the hull's own uncut skin, so there is no seam to find. It lies wholly inside the hull, and as it
comes out it passes through the skin, which closes round the widest sleeve. What the game needs goes into the port's entry of
``hardpoints.json``: ``collar`` with ``mesh`` (this model's maps), ``roll_s`` (how long it takes) and ``plates``, each sleeve's ``file``,
``joint`` and ``way`` as a door plate's. The port's ``position`` is the middle of the face with the collar out.
"""

from __future__ import annotations

import json
from collections.abc import Mapping
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.capital import HARDPOINTS_NAME
from ..core.chunks import ChunkCut, chunk_mesh_name
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..styles import isa_whitestar as look
from . import dock_lock as lock
from . import isa_whitestar_source as source
from .centauri_primus_hull import mesh_of

PORT = "belly_port"
ATLAS_PX = 512
TEXEL_M = 0.02
SKIN_Y, AXIS_Z = -20.17, 105.5  # the belly's skin at the port, and where along the ship it is: no crease of the model within 5 m
REACH_M = 4.0  # how far the face stands out of the skin: a Flyer's blades rise a meter over its own lock
IN_Y = SKIN_Y + 0.85  # the sleeves' lower ends while the collar is in: clear above the skin all the way round
FACE_AT = (0.0, SKIN_Y - REACH_M, AXIS_Z)
OUT_S = 3.0
SLEEVE_M = 2.3
WAY_STEPS = 24
CREASE_DEG = 35.0
# Each sleeve: its mean radius, and how far its lower end stands out of the skin. The last one carries the face.
SLEEVES = (("root", 1.95, 1.35), ("middle", 1.62, 2.7), ("head", lock.RADIUS_M, REACH_M))
WALL_M = 0.03  # the room between a sleeve's lip and the next sleeve
LAMP_M = (0.34, 0.46)  # the lit band's edges, up from the face


def travel_m(out_m: float) -> float:
    """How far a sleeve slides whose lower end comes to stand ``out_m`` out of the skin."""
    return IN_Y - (SKIN_Y - out_m)


def _bands(k: int) -> list[tuple[str, list[tuple[float, float]]]]:
    """A sleeve's surfaces as (paint, rings), its lower end at height 0, from its middle outward and up."""
    name, r, _ = SLEEVES[k]
    if name != "head":
        inner = SLEEVES[k + 1][1] + WALL_M
        return [("lining", [(inner, 0.25), (inner, 0.0)]), ("hall_rib", [(inner, 0.0), (r - 0.06, 0.0), (r, 0.06), (r, 0.22)]),
                ("door_edge", [(r, 0.22), (r - 0.03, 0.26), (r - 0.03, SLEEVE_M)])]  # fmt: skip
    lo, hi = LAMP_M
    return [
        ("lining", [(0.0, 0.16), (0.3, 0.14), (0.88, 0.14)]),  # the hatch, a little inside the face
        ("hall_rib", [(0.88, 0.14), (0.93, 0.0), (r - 0.05, 0.0), (r, 0.05), (r, lo), (r - 0.04, lo + 0.02)]),
        ("window", [(r - 0.04, lo + 0.02), (r - 0.04, hi - 0.02)]),
        ("hall_rib", [(r - 0.04, hi - 0.02), (r, hi), (r, hi + 0.1), (r - 0.05, hi + 0.16)]),
        ("door_edge", [(r - 0.05, hi + 0.16), (r - 0.05, SLEEVE_M)]),
    ]


def sleeve(k: int) -> tuple[np.ndarray, np.ndarray]:
    """Sleeve ``k`` where it lies while the collar is in: its faces with their normals, and each one's paint."""
    at = (FACE_AT[0], IN_Y, FACE_AT[2])
    tris, roles = [], []
    for role, rings in _bands(k):
        found = lock.turned(rings, at)
        tris.append(found)
        roles.append(np.full(len(found), role, dtype=object))
    return source.skin(np.concatenate(tris), CREASE_DEG), np.concatenate(roles)


def way(k: int) -> list[list[Any]]:
    """Sleeve ``k``'s way: they start out as one, easing in and out, and each stops where it belongs."""
    far = travel_m(SLEEVES[-1][2])
    steps = []
    for t in np.linspace(0.0, 1.0, WAY_STEPS + 1):
        down = min(travel_m(SLEEVES[k][2]), far * t * t * (3.0 - 2.0 * t))
        steps.append([round(float(t), 4), cv.r((0.0, -down, 0.0)), 0.0])
    return steps


def add_collar(out_dir: Path, manifest: Mapping[str, Any], seed: int, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the sleeves beside the built hull (``manifest``) and what the game needs of them into its port; returns the files written."""
    stem, offset = f"{manifest['asset_id']}_collar", np.asarray(manifest["centroid_offset"], dtype=float)
    style = look.white_star().style
    parts, cuts, plates = [], [], []
    for k, (name, _, _) in enumerate(SLEEVES):
        soup, roles = sleeve(k)
        parts.append(TexturedPart(mesh_of(soup, roles, style).translated(-offset), phase_steps(name, False), (), name))
        cuts.append(ChunkCut(name, (name,), (0.0, 0.0, 0.0)))
        plates.append({"file": chunk_mesh_name(stem, name), "plate": name, "joint": cv.r(np.asarray(FACE_AT) - offset), "way": way(k)})
    texel = TEXEL_M * max(1.0, ATLAS_PX / atlas_px)
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(style, texel), atlas_px=atlas_px, texel_m=texel, seed=seed, occlusion=False, normal_scale=1,
                                         chunks=cuts, grid=False, detail_levels=cv.DETAIL_LEVELS, streamed=False)  # fmt: skip
    path = out_dir / HARDPOINTS_NAME
    points = json.loads(path.read_text(encoding="utf-8"))
    port = next(p for p in points["docking_ports"] if p["name"] == PORT)
    port["collar"] = {"mesh": section, "roll_s": OUT_S, "plates": plates}
    path.write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "FACE_AT", "IN_Y", "OUT_S", "PORT", "REACH_M", "SKIN_Y", "SLEEVES", "SLEEVE_M", "add_collar", "sleeve", "travel_m", "way"]

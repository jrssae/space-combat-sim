"""The sawtooth door in the lock of the transfer station at Io, after Babylon 5's docking bay: an upper and a lower leaf whose blunt teeth close into
each other. They slide up and down into the raised collar round the tube (``io_station_bay.HOUSING``) and stand wholly out of the opening when open.

The leaves are a small model of their own beside the hull's, as the Minbari Sharlin's are; ``doors`` in ``hardpoints.json`` tells the game how each moves
(``capital doors open`` and ``close`` in the console).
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
from ..styles.io_transfer_station import io_transfer_station
from . import io_station_bay as bay
from .io_station_solids import AXIS, Heap

HALF_W = bay.OPENING[0] + 0.8  # the leaves reach this far past the opening's sides, into their slots
HALF_H = bay.OPENING[1] + 0.9
TEETH = 6
TOOTH_M = 3.2  # from a tooth's root to its tip
THICK_M = 1.7
OPEN_M = bay.OPENING[1] + 0.5 * TOOTH_M + 0.5  # how far a leaf slides
ROLL_S = 5.0
STEPS = 20
ATLAS_PX = 1024
LEAVES = ("upper", "lower")
EDGE_M = 0.55


def seam() -> np.ndarray:
    """The line the leaves meet on (x, y), from port to starboard: blunt teeth, half up and half down."""
    pitch = 2.0 * HALF_W / TEETH
    high = 0.5 * TOOTH_M
    points = [(-HALF_W, -high)]
    for k in range(TEETH):
        x = -HALF_W + k * pitch
        points += [(x + 0.14 * pitch, -high), (x + 0.36 * pitch, high), (x + 0.64 * pitch, high), (x + 0.86 * pitch, -high)]
    return np.array([*points, (HALF_W, -high)])


def leaf(name: str) -> Heap:
    """One leaf shut, its face ahead ribbed and its teeth edged in pale metal."""
    heap = Heap()
    line, sign = seam(), 1.0 if name == "upper" else -1.0
    front, back = bay.DOOR_Z - 0.5 * THICK_M, bay.DOOR_Z + 0.5 * THICK_M
    for a, b in zip(line, line[1:], strict=False):
        far = [(b[0], sign * HALF_H), (a[0], sign * HALF_H)]
        lip = [(p[0], p[1] + sign * EDGE_M) for p in (a, b)]
        for z, looks in ((front, -AXIS), (back, AXIS)):
            heap.flat([(*a, z), (*b, z), (*lip[1], z), (*lip[0], z)], "hazard", looks)
            heap.flat([(*lip[0], z), (*lip[1], z), (*far[0], z), (*far[1], z)], "door", looks)
        way = b - a
        heap.flat([(*a, front), (*b, front), (*b, back), (*a, back)], "machine", np.array([way[1], -way[0], 0.0]) * sign)
    for x in (-1.0, 1.0):
        y = line[0][1] if x < 0.0 else line[-1][1]
        heap.flat([(x * HALF_W, y, front), (x * HALF_W, sign * HALF_H, front), (x * HALF_W, sign * HALF_H, back), (x * HALF_W, y, back)], "machine", (x, 0.0, 0.0))
    heap.flat([(-HALF_W, sign * HALF_H, front), (HALF_W, sign * HALF_H, front), (HALF_W, sign * HALF_H, back), (-HALF_W, sign * HALF_H, back)], "machine", (0.0, sign, 0.0))
    axes = np.array([(1.0, 0.0, 0.0), (0.0, 1.0, 0.0), -AXIS])
    pitch = 2.0 * HALF_W / TEETH
    for k in range(TEETH + 1):  # upright ribs, one from each root and tip
        x = float(np.clip(-HALF_W + k * pitch, -HALF_W + 0.7, HALF_W - 0.7))
        heap.block((x, sign * 6.9, front - 0.1), axes, (0.45, 4.3, 0.3), "door_rib", 0.12, bottom=False)
    for y in (4.6, 8.4):
        heap.block((0.0, sign * y, front - 0.05), axes, (HALF_W - 0.4, 0.4, 0.22), "door_rib", 0.1, bottom=False)
    return heap


def solid(name: str) -> np.ndarray:
    """A leaf shut as the corners of the block the game stops shots and craft on: to the middle of its teeth."""
    sign = 1.0 if name == "upper" else -1.0
    return np.array([(x, y, bay.DOOR_Z + z) for x in (-HALF_W, HALF_W) for y in (0.0, sign * HALF_H) for z in (-0.5 * THICK_M, 0.5 * THICK_M)])


def way(name: str) -> list[list[Any]]:
    """Where a leaf stands at each share of the time: gentle at both ends."""
    sign = 1.0 if name == "upper" else -1.0
    out = []
    for t in np.linspace(0.0, 1.0, STEPS + 1).tolist():
        share = 0.5 * t + 0.5 * t * t * (3.0 - 2.0 * t)
        out.append([round(t, 4), cv.r((0.0, sign * OPEN_M * share, 0.0)), 0.0])
    return out


def add_door(out_dir: Path, manifest: Mapping[str, Any], seed: int, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the leaves beside the built hull (``manifest``) and what the game needs of them into its hardpoints; returns the files written."""
    stem, mesh = f"{manifest['asset_id']}_door", manifest["mesh"]
    offset = np.asarray(manifest["centroid_offset"], dtype=float)
    style = io_transfer_station().style
    parts, cuts, plates = [], [], []
    for name in LEAVES:
        plate = f"leaf_{name}"
        part = leaf(name).module(plate, "bay", style).part
        parts.append(TexturedPart(part.mesh.translated(-offset), phase_steps(plate, False), (), plate))
        cuts.append(ChunkCut(plate, (plate,), (0.0, 0.0, 0.0)))
        plates.append({"file": chunk_mesh_name(stem, plate), "plate": plate, "joint": [0.0, 0.0, 0.0], "way": way(name), "hull": [cv.r(p) for p in solid(name) - offset]})
    texel = cv.texel_of(parts, atlas_px)
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(style, texel), atlas_px=atlas_px, texel_m=texel, seed=seed, occlusion=False,
                                         normal_scale=1, chunks=cuts, grid=False, detail_levels=cv.DETAIL_LEVELS, streamed=False)  # fmt: skip
    skin = next(s for s in mesh["surfaces"] if s["name"] == "hull")
    for surface in section["surfaces"]:
        surface.update({k: skin[k] for k in ("world_detail", "highlight", "coat", "glint") if k in skin})
    path = out_dir / HARDPOINTS_NAME
    points = json.loads(path.read_text(encoding="utf-8"))
    points["doors"] = [{"name": f"{bay.NAME}_door", "section": "bay", "position": cv.r(np.array([0.0, 0.0, bay.DOOR_Z]) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0],
                        "size_m": [2.0 * HALF_W, 2.0 * HALF_H, THICK_M], "roll_s": ROLL_S, "leaves": True, "mesh": section, "plates": plates}]  # fmt: skip
    path.write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "HALF_H", "HALF_W", "LEAVES", "OPEN_M", "THICK_M", "TOOTH_M", "add_door", "leaf", "seam", "solid", "way"]

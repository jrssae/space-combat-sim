"""The two leaves of the Victory's hangar door as a second model beside the hull's, for the hull is drawn in one piece and the door moves.

Shut, the door is the hull's own (its paint ``styles/isa_victory.SHUT_DOOR``) and none of this is drawn. As it begins to open the game leaves
that surface out and draws these leaves in its place: the same faces in the hull's own frame, each a mesh of its own on this model's maps.
What the game needs goes into the ``doors`` entry of ``hardpoints.json``, as the White Star's (``parts/isa_whitestar_door.py``), but for its
``rim``: this door's frame is the hull's.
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
from ..styles.isa_victory import SLIDING, isa_victory
from . import isa_victory_bay as bay
from . import isa_victory_source as source
from .centauri_primus_hull import mesh_of

ATLAS_PX = 512
TEXEL_M = 0.25  # finer than the hull's: craft pass close by


def add_door(out_dir: Path, manifest: Mapping[str, Any], seed: int, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the door's leaves beside the built hull (``manifest``) and what the game needs of them into its hardpoints; returns the files
    written. They take the shut door's place in one frame, so their maps are not streamed: a blurred first frame would show."""
    stem, offset = f"{manifest['asset_id']}_door", np.asarray(manifest["centroid_offset"], dtype=float)
    style = isa_victory().style
    (shut,) = source.drawn()[0]["door"]
    parts, cuts, plates = [], [], []
    for name, soup, up in zip(("upper", "lower"), bay.leaves(shut), (bay.UP_M, -bay.DOWN_M), strict=True):
        mesh = mesh_of(soup, np.full(len(soup), SLIDING, dtype=object), style).translated(-offset)
        parts.append(TexturedPart(mesh, phase_steps(name, False), (), name))
        cuts.append(ChunkCut(name, (name,), (0.0, 0.0, 0.0)))
        plates.append({"file": chunk_mesh_name(stem, name), "plate": name, "joint": cv.r(np.asarray(bay.DOOR_AT) - offset), "way": [[0.0, [0.0, 0.0, 0.0], 0.0], [1.0, [0.0, up, 0.0], 0.0]]})
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(style, TEXEL_M), atlas_px=atlas_px, texel_m=TEXEL_M * ATLAS_PX / atlas_px, seed=seed, occlusion=False,
                                         normal_scale=1, chunks=cuts, grid=False, detail_levels=cv.DETAIL_LEVELS, streamed=False)  # fmt: skip
    skin = next(s for s in manifest["mesh"]["surfaces"] if s["name"] == "hull")
    for surface in section["surfaces"]:
        surface["sheen"] = skin["sheen"]
    path = out_dir / HARDPOINTS_NAME
    hardpoints = json.loads(path.read_text(encoding="utf-8"))
    (door,) = hardpoints["doors"]
    door.update(mesh=section, plates=plates)
    path.write_text(json.dumps(hardpoints, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "add_door"]

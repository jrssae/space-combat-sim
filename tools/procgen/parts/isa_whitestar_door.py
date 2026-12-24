"""The plates of the White Star's bay door: a second model beside the hull's, for the hull is drawn in one piece and the door moves.

Shut, the door is the hull's own (``parts/isa_whitestar_bay.py``, ``Cut.shut``) and none of this is drawn. As it begins to open the game
leaves that skin out and draws these plates where it was: the same skin cut up, in the hull's own frame, with the same coats of paint,
texel and near tile, so that nothing changes as one takes the other's place. Each plate is a mesh of its own on this model's maps.

What the game needs goes into the ``doors`` entry of ``hardpoints.json``: ``mesh`` (this model's section, for its maps), ``rim`` (the file of
what stays round the mouth while the door is not shut: the strip of light, the walls of the cut, and the lip the skin reaches under the
plates with) and ``plates``, each with its ``file``, the ``joint`` it turns about and its ``way``: (share of the opening, how far it has moved
in m, how far it has turned about the upright axis in degrees and how far it has then rolled about the ship's length), the steps between two
entries even.
"""

from __future__ import annotations

import dataclasses
import json
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.capital import HARDPOINTS_NAME
from ..core.chunks import ChunkCut, chunk_mesh_name
from ..core.textured_mesh import LAMP_SURFACE, TexturedPart, phase_steps, write_textured_mesh
from ..core.textures import Marking
from ..styles import isa_whitestar as look
from . import isa_whitestar_bay as bay
from . import isa_whitestar_hull as hull
from . import isa_whitestar_paint as paint
from .centauri_primus_hull import mesh_of

ATLAS_PX = 1024
RIM = "rim"
SHARED = ("world_detail", *look.white_star().surface)  # what a surface of the hull's skin has beside its maps


def _coats(name: str, metal: bool, masks: paint.Masks, offset: np.ndarray) -> tuple[Marking, ...]:
    """The hull's coats, laid where the plate lies shut."""
    laid = paint.coats("door_works" if metal else "tail", masks, look.paints(), look.STRENGTH, metal)
    return tuple(cv.moved_marking(dataclasses.replace(m, part=name), -offset) for m in laid)


def pieces(offset: np.ndarray) -> tuple[list[TexturedPart], list[ChunkCut], list[dict[str, Any]]]:
    """The plates' parts in the hull's body frame, which of them make up each file, and each plate's entry for the game."""
    parts: list[TexturedPart] = []
    cuts: list[ChunkCut] = []
    ways: list[dict[str, Any]] = []
    masks, style = paint.Masks(), look.white_star().style

    def add(piece: str, soup: np.ndarray, role: str, coats: Sequence[Marking] = ()) -> str:
        mesh = mesh_of(soup, np.full(len(soup), role, dtype=object), style).translated(-offset)
        parts.append(TexturedPart(mesh, phase_steps(piece, False), tuple(coats), f"{piece}_{role}"))
        return parts[-1].name

    cut = hull.tail()
    for plate in cut.plates:
        solid = len(plate.soup) - plate.metal
        held = [add(plate.name, plate.soup[: plate.skin], "hull", _coats(f"{plate.name}_hull", False, masks, offset)), add(plate.name, plate.soup[plate.skin : solid], "door_edge")]
        if plate.metal:
            held.append(add(plate.name, plate.soup[solid:], "hull_dark", _coats(f"{plate.name}_hull_dark", True, masks, offset)))
        cuts.append(ChunkCut(plate.name, tuple(held), (0.0, 0.0, 0.0)))
        way = [[round(float(t), 4), cv.r(np.asarray(m, dtype=float)), *(round(float(a), 2) for a in (*turns, 0.0)[:2])] for t, m, *turns in plate.way]
        ways.append({"plate": plate.name, "joint": cv.r(np.asarray(plate.joint, dtype=float) - offset), "way": way})
    rim = (add(RIM, bay.rim_lamp(), "rim_light"), add(RIM, cut.lining, "lining"), add(RIM, cut.lip, "hull", _coats(f"{RIM}_hull", False, masks, offset)))
    cuts.append(ChunkCut(RIM, rim, (0.0, 0.0, 0.0)))
    return parts, cuts, ways


def add_door(out_dir: Path, manifest: Mapping[str, Any], seed: int, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the door's plates beside the built hull (``manifest``) and what the game needs of them into its hardpoints; returns the files
    written. The plates take the shut door's place in one frame, so their maps are not streamed: a blurred first frame would show the door."""
    stem, mesh = f"{manifest['asset_id']}_door", manifest["mesh"]
    parts, cuts, ways = pieces(np.asarray(manifest["centroid_offset"], dtype=float))
    texel = float(mesh["texel_m"]) * max(1.0, ATLAS_PX / atlas_px)  # the hull's own, so that the paint is as fine
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(look.white_star().style, texel), atlas_px=atlas_px, texel_m=texel, seed=seed,
                                         occlusion=False, normal_scale=1, chunks=cuts, grid=False, detail_levels=cv.DETAIL_LEVELS,
                                         streamed=False)  # fmt: skip
    skin = next(s for s in mesh["surfaces"] if s["name"] == "hull")
    for surface in section["surfaces"]:
        if surface["name"] != LAMP_SURFACE:
            surface.update({k: skin[k] for k in SHARED if k in skin})
    path = out_dir / HARDPOINTS_NAME
    points = json.loads(path.read_text(encoding="utf-8"))
    (door,) = points["doors"]
    door["mesh"] = section
    door["rim"] = chunk_mesh_name(stem, RIM)
    door["plates"] = [{"file": chunk_mesh_name(stem, w["plate"]), **w} for w in ways]
    path.write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "RIM", "add_door", "pieces"]

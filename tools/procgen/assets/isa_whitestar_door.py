"""The White Star's bay door: a model of its own beside the hull, for the hull is drawn in one piece and the door moves.

Its plates lie in the hull's own frame, so the game draws it at the hull's place and, shut, no seam shows: the same coats of paint, the same
texel and the same near tile go over both. Each plate follows a joint of its own (``mesh.joints``); how it goes as the door opens is in the
manifest's ``door`` entry: for each plate its joint and its way, as (share of the opening, how far it has moved in m, how far it has turned
about the upright axis in degrees and, where a fourth figure is given, how far it has then rolled about the ship's length), the steps between two entries even. The strip of light round the mouth is the ``lamps`` surface, which the
game lights only while the door stands open; shut, it lies hidden behind the plates.

Option ``opened`` (0 to 1) writes the door standing open by that share, without joints, for pictures.
"""

from __future__ import annotations

import dataclasses
import functools
from pathlib import Path

import numpy as np

from ..core import capital as cap
from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.glb import GlbJoint
from ..core.manifest import build_manifest, write_manifest
from ..core.mesh import Mesh
from ..core.obj import write_obj
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..core.textures import Marking
from ..parts import isa_whitestar_bay as bay
from ..parts import isa_whitestar_hull as hull
from ..parts import isa_whitestar_paint as paint
from ..parts import isa_whitestar_source as source
from ..parts.centauri_primus_hull import mesh_of
from ..styles import isa_whitestar as look
from . import isa_whitestar as ship

ASSET_ID = "isa_whitestar_door"
GENERATOR_VERSION = 1
ATLAS_PX = 1024
TEXEL_M = 0.11  # near the hull's own
RIM = "rim"


@functools.lru_cache(maxsize=1)
def centre() -> np.ndarray:
    """The middle of the hull's body frame in the ship's own, as the hull's build finds it."""
    spec = ship.spec()
    pieces = [cv.Piece(m.part.renamed(m.name, group=m.section), m.solid, m.side, m.fine) for m in cap.dressed(spec, 42)]
    bounds = [p.part.mesh.bounds() for p in pieces]
    length = max(b[1][2] for b in bounds) - min(b[0][2] for b in bounds)
    return np.asarray(cv.centroid(cv.sample_pieces(pieces, BuildContext(out_dir=Path("."), seed=42), cap.default_spacing(length))), dtype=float)


def _coats(name: str, offset: np.ndarray) -> tuple[Marking, ...]:
    laid = paint.coats("tail", _masks(), look.paints(), look.STRENGTH)
    return tuple(dataclasses.replace(m, part=name, params={**m.params, "origin": tuple(-offset)}) for m in laid)


@functools.lru_cache(maxsize=1)
def _masks() -> paint.Masks:
    return paint.Masks()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the door into ``ctx.out_dir``."""
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    offset, opened = centre(), ctx.option("opened", None)
    style, spec = look.white_star(), dataclasses.replace(ship.spec(), asset_id=ASSET_ID)
    parts, joints, ways = [], [GlbJoint("door", -1, (0.0, 0.0, 0.0))], []
    for plate in hull.tail().plates:
        soup = plate.soup if opened is None else bay.posed(plate, float(opened))
        skin, edge = (mesh_of(part, np.full(len(part), role, dtype=object), style.style).translated(-offset) for part, role in ((soup[: plate.skin], "hull"), (soup[plate.skin : len(soup) - plate.metal], "door_edge")))
        at = np.asarray(plate.joint, dtype=float) - offset
        joints.append(GlbJoint(plate.name, 0, tuple(float(v) for v in at)))
        # The coats are laid where the plate lies shut, so that the paint runs on over the seams.
        marks = _coats(plate.name, offset)
        if opened is not None:
            marks = tuple(_carried(m, plate, float(opened)) for m in marks)
        joint = 0 if opened is not None else len(joints) - 1
        parts.append(TexturedPart(skin, phase_steps(plate.name, False), marks, plate.name, joint=joint))
        parts.append(TexturedPart(edge, phase_steps(plate.name, False), (), f"{plate.name}_edge", joint=joint))
        if plate.metal:
            metal = mesh_of(soup[len(soup) - plate.metal :], np.full(plate.metal, "hazard_dark", dtype=object), style.style).translated(-offset)
            parts.append(TexturedPart(metal, phase_steps(plate.name, False), (), f"{plate.name}_metal", joint=joint))
        ways.append({"plate": plate.name, "joint": cv.r(at), "way": [[round(float(t), 4), cv.r(np.asarray(m, dtype=float)), *(round(float(a), 2) for a in turns)] for t, m, *turns in plate.way]})
    soup = bay.rim_lamp()
    rim = mesh_of(soup, np.full(len(soup), "rim_light", dtype=object), style.style).translated(-offset)
    parts.append(TexturedPart(rim, phase_steps(RIM, False), (), RIM))
    whole = Mesh.concatenate([p.mesh for p in parts])
    files = write_obj(out_dir / f"{ASSET_ID}.obj", whole, ASSET_ID, (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",))
    atlas_px = int(ctx.option("atlas_px", ATLAS_PX))
    paths, section = write_textured_mesh(out_dir, ASSET_ID, parts, cv.at_texel(style.style, TEXEL_M), atlas_px=atlas_px, texel_m=TEXEL_M, seed=ctx.seed, occlusion=False,
                                         normal_scale=1, grid=False, detail_levels=cv.DETAIL_LEVELS, joints=joints if opened is None else ())  # fmt: skip
    detail_files, detail = cap._write_detail(out_dir, spec, ctx.seed, int(ctx.option("detail_px", spec.detail_px)))
    for surface in section["surfaces"]:
        if surface["name"] != ship.BARE_METAL:  # the hexagons and the sheen are the skin's alone
            surface["world_detail"] = dict(detail)
            surface.update(style.surface)
    lo, hi = whole.bounds()
    size = {"length": round(float(hi[2] - lo[2]), 3), "span": round(float(hi[0] - lo[0]), 3), "height": round(float(hi[1] - lo[1]), 3)}
    extra = {"dimensions_m": size, "mesh": section, "door": {"hull": ship.ASSET_ID, "lamps": "open", "plates": ways}}
    manifest = build_manifest(asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, seed=ctx.seed, aabb_min=lo, aabb_max=hi, centroid_offset=tuple(float(v) for v in offset),
                              files={"obj": f"{ASSET_ID}.obj", "mesh": section["file"]}, extra=extra)  # fmt: skip
    return AssetOutputs(ASSET_ID, out_dir, manifest, (*files, *paths, *detail_files, write_manifest(out_dir, manifest)), ())


def _carried(marking: Marking, plate: bay.Plate, opened: float) -> Marking:
    """The coat of a plate that has moved: looked up where the plate lies shut."""
    move, r = bay.pose(plate, opened)
    j, cover = np.array(plate.joint), marking.params["cover"]
    return dataclasses.replace(marking, params={**marking.params, "cover": lambda p, n: cover((p - j - move) @ r + j, n @ r)})


def missing() -> str:
    """Why the door cannot be built here, or an empty string."""
    return source.missing()


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "build", "centre", "missing"]

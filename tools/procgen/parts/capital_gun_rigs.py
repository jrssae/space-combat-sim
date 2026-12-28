"""Builds the model of a capital's gun that turns on its hull (docs/architecture/capital-ships/turning-guns.md): what moves, as an
asset of its own in the grid turrets' rig format, which the mount's ``rig`` names. The hull carries only what stands still.

The manifest's ``collision`` holds a piece for what tilts with the barrels (:data:`TILTING`, in the pitch node's frame) and, for a gun
with a housing that turns but does not tilt, one for that (:data:`TURNING`, in the yaw node's frame). What goes round on the gun by itself
(a node whose motion is ``spin``) has its own piece about its own axis (:data:`SPINNING`).
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

from ..core import collision as col
from ..core.chunks import ChunkCut
from ..core.civilian import DETAIL_LEVELS, texel_of
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.obj import write_obj
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..styles import Style
from . import grid_turret_kit as kit

TILTING, TURNING, SPINNING = "pair", "carriage", "spinning"  # the pieces of the model's collision


def write_rig(ctx: BuildContext, rig: kit.Rig, style: Style, coat: Mapping[str, float], shapes: Mapping[str, Sequence[col.Shape]], backs: bool = False) -> AssetOutputs:
    """Write the model into ``ctx.out_dir``: the textured mesh of the whole gun, one cut per node about its own origin, the fallback OBJ
    and the manifest with its ``turret`` entry and ``shapes`` by piece. ``backs`` draws the faces an eye outside sees from behind from both
    sides, for a gun open below. Option: ``model_atlas_px``."""
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    named = [(name, mesh) for n in rig.nodes for name, mesh in n.meshes]
    whole = Mesh.concatenate([mesh for _, mesh in named])
    files = write_obj(out_dir / f"{rig.asset_id}.obj", whole, rig.asset_id, (f"{rig.asset_id} generator v{rig.version} seed {ctx.seed}",))
    parts = [TexturedPart(mesh, phase_steps(name, False), (), name) for name, mesh in named]
    atlas_px = int(ctx.option("model_atlas_px", rig.atlas_px))
    cuts = [ChunkCut(n.name, tuple(name for name, _ in n.meshes), tuple(float(v) for v in n.origin)) for n in rig.nodes]
    paths, section = write_textured_mesh(out_dir, rig.asset_id, parts, style, atlas_px=atlas_px, texel_m=texel_of(parts, atlas_px), seed=ctx.seed, occlusion=True,
                                         normal_scale=1, chunks=cuts, grid=False, detail_levels=DETAIL_LEVELS, high_quality_keys=("albedo",), backs=backs)  # fmt: skip
    for surface in section["surfaces"]:
        surface["coat"] = dict(coat)
    lo, hi = whole.bounds()
    size = {"height": round(float(hi[1] - lo[1]), 3), "span": round(float(hi[0] - lo[0]), 3), "depth": round(float(hi[2] - lo[2]), 3)}
    extra: dict[str, Any] = {"dimensions_m": size, "mesh": section, "turret": rig.entry(section), "collision": col.section({k: list(v) for k, v in shapes.items()})}
    manifest = build_manifest(asset_id=rig.asset_id, generator_version=rig.version, seed=ctx.seed, aabb_min=lo, aabb_max=hi, centroid_offset=(0.0, 0.0, 0.0),
                              files={"obj": f"{rig.asset_id}.obj", "mesh": section["file"]}, extra=extra)  # fmt: skip
    return AssetOutputs(rig.asset_id, out_dir, manifest, (*files, *paths, write_manifest(out_dir, manifest)), ())


__all__ = ["SPINNING", "TILTING", "TURNING", "write_rig"]

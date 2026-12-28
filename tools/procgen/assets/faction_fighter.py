"""What every faction fighter's generator shares (M10-T38 on: the Frazi first, the Sentri and T39 to T42 after it): the hull's
mass and inertia derived from its skin, the break-up chunks with their joints, and the files a pooled AI fighter writes (the OBJ,
the chunks, the textured mesh with the half-size low set of Q52, the hardpoints and the manifest with its class budget).

A generator composes its parts as ``Placed`` (``starfury_aurora``), centres them, names each part's chunk and builds its
hardpoints document; ``write_fighter`` does the rest. Mass is the hull's area at the Starfury's areal density (its 48 t design
mass over its hull's 578 m2), so a fighter's mass follows its size the way the Starfury's numbers were set; inertia is that mass
spread evenly over the visible skin.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np

from ..core.budgets import LOW_SHRINK, over_budget, texture_mb
from ..core.chunks import ChunkCut, ChunkSource, chunk_offsets, write_chunks
from ..core.civilian import add_far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..core.far_mesh import FarCare
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.obj import write_obj
from ..core.seams import MAJOR
from ..core.textured_mesh import DRIVE_SURFACE, TexturedPart, write_textured_mesh
from ..core.textures import NORMAL_SCALE
from ..styles import Style
from .starfury_aurora import Placed

GLINT_FADE = 1.0  # a sheen's highlights spread where the hull turns too sharply for a pixel (`hull_organic.gdshader`)
FAR_MATTE = 0.6  # how dull its far mesh is at least: the few flat faces would flash white under a wet gloss
AREAL_DENSITY_KG_M2 = 83.0  # the Starfury's design mass over its hull's area
SHIP_CLASS = "fighter"
ATLAS_PX = 2048
DETAIL_LEVELS = {"low": MAJOR}  # the low texture set: major seams only, half size (Q52)
JSON_DIGITS = 5
MASS_ROUND_KG = 100.0


def rounded(v: Any) -> list[float]:
    """A vector as the hardpoints write it."""
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


@dataclass(frozen=True)
class MassProperties:
    mass_kg: float
    center_of_mass: np.ndarray
    inertia: np.ndarray  # diagonal, kg m2: x pitch, y yaw, z roll


def mass_properties(placed: Sequence[Placed], thrust_y: float, area: float | None = None) -> MassProperties:
    """The hull's design mass and inertia from its skin: its area at ``AREAL_DENSITY_KG_M2``, spread evenly over the visible
    surface samples. The centre of mass is trimmed onto the main engines' line (``thrust_y``) by ballast, as on every fighter, so
    the mains make no pitch. ``area`` overrides the meshes' summed area (a hull of overlapping shells counts only what shows)."""
    hull = [p for p in placed if p.hull]
    if area is None:
        area = sum(p.part.mesh.area() for p in hull)
    mass = round(area * AREAL_DENSITY_KG_M2 / MASS_ROUND_KG) * MASS_ROUND_KG
    points = np.concatenate([p.samples.positions for p in hull if p.samples is not None])
    com = np.array([0.0, thrust_y, float(points[:, 2].mean())])
    d = points - com
    each = mass / len(points)
    inertia = each * np.array([(d[:, 1] ** 2 + d[:, 2] ** 2).sum(), (d[:, 0] ** 2 + d[:, 2] ** 2).sum(), (d[:, 0] ** 2 + d[:, 1] ** 2).sum()])
    return MassProperties(float(mass), com, inertia)


def chunk_sources(placed: Sequence[Placed], order: Sequence[str], chunk_of: Callable[[str], str]) -> list[ChunkSource]:
    """Each chunk's samples and mesh, in ``order``."""
    out = []
    for name in order:
        members = [p for p in placed if chunk_of(p.part.name) == name]
        points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
        out.append(ChunkSource(name, points, Mesh.concatenate(p.part.mesh for p in members if p.hull)))
    return out


def collision_entries(placed: Sequence[Placed]) -> list[dict[str, Any]]:
    """Every hull part's collision primitives, named after the part."""
    return [{**shape.to_json(digits=JSON_DIGITS), "name": f"{p.part.name}_{shape.name}" if shape.name else p.part.name}
            for p in placed if p.hull for shape in p.part.collision]


@dataclass(frozen=True)
class FighterFiles:
    """What ``write_fighter`` needs beyond the placed parts."""

    asset_id: str
    generator_version: int
    style: Style
    chunk_order: tuple[str, ...]
    chunk_of: Callable[[str], str]
    texel_m: float
    atlas_px: int = ATLAS_PX
    extra_files: dict[str, str] = field(default_factory=dict)  # more entries of the manifest's ``files`` (a cockpit's mesh)
    extra_paths: tuple[Path, ...] = ()  # and what the generator wrote for them
    sheen: dict[str, Any] | None = None  # the sheen layer its skin wears, near and far (``core/sheen.py``); the drive's light has none
    prongs: dict[str, float] | None = None  # where a living hull's prongs are, which its pilot sees from within (``HullSheenMaterial.set_inside``)
    coat: dict[str, float] | None = None  # the share and the roughness of the hulls' clear coat it wears; the game's own when None
    far_mesh: bool = False  # a far mesh of its own (``civilian.add_far_mesh``), for a hull with many triangles
    far_care: FarCare = FarCare()  # and what it asks of it


def write_fighter(ctx: BuildContext, files: FighterFiles, placed: list[Placed], offset: np.ndarray, textured: list[TexturedPart],
                  hardpoints: Callable[[list[dict[str, Any]]], dict[str, Any]]) -> AssetOutputs:
    """Writes the fighter into ``ctx.out_dir``: ``hardpoints`` builds the document from the chunks' entries (with their joints)."""
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    asset_id = files.asset_id
    obj_name = f"{asset_id}.obj"
    comments = (f"{asset_id} generator v{files.generator_version} seed {ctx.seed}",)
    sources = chunk_sources(placed, files.chunk_order, files.chunk_of)
    hull_mesh = Mesh.concatenate(p.part.mesh for p in placed if p.hull)
    aabb_min, aabb_max = hull_mesh.bounds()
    written: list[Path] = [*files.extra_paths]
    written += write_obj(out_dir / obj_name, hull_mesh, asset_id, comments)
    chunk_files, chunk_entries = write_chunks(out_dir, asset_id, sources, comments, with_meshes=True)
    written += chunk_files
    cuts = [ChunkCut(name, tuple(p.part.name for p in placed if p.hull and files.chunk_of(p.part.name) == name), tuple(float(v) for v in centroid))
            for name, centroid in chunk_offsets(sources).items()]
    atlas_px = int(ctx.option("atlas_px", files.atlas_px))
    textured_paths, mesh_entry = write_textured_mesh(
        out_dir, asset_id, textured, files.style, atlas_px=atlas_px, texel_m=float(ctx.option("texel_m", files.texel_m)), seed=ctx.seed,
        occlusion=bool(ctx.option("occlusion", True)), chunks=cuts, grid=False, detail_levels=DETAIL_LEVELS,
        detail_shrink={name: LOW_SHRINK for name in DETAIL_LEVELS},
    )
    if files.coat is not None:
        for surface in mesh_entry["surfaces"]:
            surface["coat"] = dict(files.coat)
    written += textured_paths
    hp = hardpoints(chunk_entries)
    hp_path = out_dir / "hardpoints.json"
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    written.append(hp_path)
    high_mb = texture_mb([atlas_px], normal_px=atlas_px * NORMAL_SCALE)
    low_mb = texture_mb([atlas_px // LOW_SHRINK], normal_px=atlas_px * NORMAL_SCALE // LOW_SHRINK)
    manifest = build_manifest(
        asset_id=asset_id, generator_version=files.generator_version, seed=ctx.seed, aabb_min=aabb_min, aabb_max=aabb_max, centroid_offset=offset,
        files={"obj": obj_name, "mesh": mesh_entry["file"], "hardpoints": hp_path.name, **files.extra_files},
        extra={
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "chunks": [c["name"] for c in chunk_entries],
            "mesh": mesh_entry,
            "budget": {"class": SHIP_CLASS, "triangles": mesh_entry["triangles"], "texture_mb": round(high_mb, 2), "texture_mb_low": round(low_mb, 2),
                       "low_shrink": LOW_SHRINK, "over": over_budget(SHIP_CLASS, mesh_entry["triangles"], high_mb, low_mb)},
        },
    )
    if files.far_mesh:
        written += add_far_mesh(ctx, manifest, SHIP_CLASS, care=files.far_care)
    if files.sheen is not None:
        for entry in (mesh_entry, *mesh_entry.get("lods", ())):
            for surface in entry["surfaces"]:
                if not surface["blend"] and not surface["name"].startswith(DRIVE_SURFACE):
                    surface["sheen"] = files.sheen
                    surface["glint_fade"], surface["matte"] = GLINT_FADE, 0.0 if entry is mesh_entry else FAR_MATTE
                    if files.prongs is not None and entry is mesh_entry:
                        surface["prongs"] = files.prongs
    written.append(write_manifest(out_dir, manifest))
    return AssetOutputs(asset_id, out_dir, manifest, tuple(written), ())


__all__ = ["AREAL_DENSITY_KG_M2", "ATLAS_PX", "DETAIL_LEVELS", "FighterFiles", "MassProperties", "SHIP_CLASS", "chunk_sources", "collision_entries",
           "mass_properties", "rounded", "write_fighter"]

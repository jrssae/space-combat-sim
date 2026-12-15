"""Babylon 5 at the reference model's length: the generated 8 km station (``babylon5_station``) made larger by one factor, so the two
shapes can be compared at the same size. It is an experiment: built by name only, after the 8 km station.

Nothing is modelled or baked here. The meshes are the 8 km station's with their positions scaled, the maps are its maps, and the
manifest is its manifest with each number put through ``RULES`` by its place in the file; a number no rule names stops the build. The
hull's metre-sized detail tiles keep their size, so the plating is not blown up with the hull. The drum turns slower: 1 g on its skin.

The props (door leaves, clamps, gantries, inner doors) grow by their meshes; their placements move out but keep a plain rotation, since
a scaled rotation on top would grow them twice.
"""

from __future__ import annotations

import math
import re
import shutil
from collections.abc import Callable
from dataclasses import replace
from pathlib import Path
from typing import Any

from ..core.context import AssetOutputs, BuildContext
from ..core.glb import read_glb, write_glb
from ..core.manifest import MANIFEST_NAME, read_manifest, write_manifest
from ..core.textured_mesh import import_sidecar
from ..parts.station_ref import LENGTH_M, STANDARD_GRAVITY
from . import babylon5_station as source

ASSET_ID = "babylon5_station_scaled"
FACTOR = LENGTH_M / source.LENGTH_M
DRUM_R_M = 417.0  # the 8 km drum's outer radius, its bands
SPIN_RAD_S = math.sqrt(STANDARD_GRAVITY / (DRUM_R_M * FACTOR))

KEEP, LENGTH, TEXEL, AREA, PLACEMENT, SPIN, SURFACE_VELOCITY = "keep", "length", "texel", "area", "placement", "spin", "surface velocity"

_BOX = {"aabb_min": LENGTH, "aabb_max": LENGTH}
_MESH = {
    "triangles": KEEP, "vertices": KEEP, "atlas_px": KEEP, **_BOX, "texel_m": TEXEL, "mean_albedo": KEEP,
    "surfaces.transmittance": KEEP, "surfaces.emissive_strength": KEEP,
    "surfaces.world_detail.fine_tile_m": KEEP, "surfaces.world_detail.panel_tile_m": KEEP,  # plating keeps its real size
    "sections.origin": LENGTH, "sections.z0": LENGTH, "sections.z1": LENGTH, "sections.aabb_min": LENGTH, "sections.aabb_max": LENGTH,
    "sections.triangles": KEEP, "sections.skirt_triangles": KEEP, "sections.interior_triangles": KEEP,
    "tiers.area_m2": AREA, "tiers.z0": LENGTH, "tiers.z1": LENGTH, "tiers.triangles": KEEP, "tiers.vertices": KEEP, "tiers.texel_m": TEXEL,
    "tiers.atlas_px": KEEP, "tiers.atlas_fill": KEEP, "tiers.map_px.*": KEEP, "tiers.mean_albedo": KEEP,
    # the far meshes: their swap moves out with the hull
    "lods.triangles": KEEP, "lods.vertices": KEEP, "lods.from_m": LENGTH, "lods.margin_m": LENGTH, "lods.aabb_min": LENGTH,
    "lods.aabb_max": LENGTH, "lods.texel_m": TEXEL, "lods.atlas_px": KEEP, "lods.map_px.*": KEEP, "lods.mean_albedo": KEEP,
    "lods.surfaces.transmittance": KEEP, "lods.surfaces.emissive_strength": KEEP, "lods.outline_iou.*": KEEP,
}
_PROPS = {
    "near_m": LENGTH, "margin_m": LENGTH, "surface.transmittance": KEEP, "surface.emissive_strength": KEEP,
    "kinds.*.triangles": KEEP, "kinds.*.aabb_min": LENGTH, "kinds.*.aabb_max": LENGTH, "kinds.*.near_m": LENGTH,
    "groups.transforms": PLACEMENT, "groups.aabb_min": LENGTH, "groups.aabb_max": LENGTH,
    "world_detail.tile_m": KEEP, "world_detail.px": KEEP,
}
_COLLISION = {
    "max_shapes": KEEP, "max_hull_points": KEEP, "pieces.aabb_min": LENGTH, "pieces.aabb_max": LENGTH, "pieces.bound.center": LENGTH,
    "pieces.bound.radius": LENGTH, "pieces.shapes.points": LENGTH, "pieces.hit_volumes.position": LENGTH, "pieces.hit_volumes.size": LENGTH,
    "pieces.hit_volumes.basis.*": KEEP, "pieces.sections.*": KEEP,
}
_HARDPOINTS = {
    "spin_rad_s": SPIN,
    **{f"cobra_bays.{k}": LENGTH for k in ("door", "door_half_m", "rail_start", "rail_end", "release", "staging", "staging_path",
                                           "leaves.travel_m", "leaves.reach_m")},
    **{f"cobra_bays.{k}": KEEP for k in ("door_number", "normal", "across", "leaves.slide", "release_direction", "forward", "up")},
    "cobra_bays.surface_velocity": SURFACE_VELOCITY,
    **{f"cobra_arm.{k}": LENGTH for k in ("door_floor_r", "door_depth_m", "door_half_m", "pitch_m", "row_z", "strip_x", "centres", "hall.*",
                                          "lower_hall.*", "section", "creases_x", "hang_r", "release_r", "staging_x", "staging_r")},
    **{f"cobra_arm.{k}": KEEP for k in ("doors", "arms.angle_deg", "arms.bow_view_deg")},
    # The sectors are angles between the arms and the spine, so they hold at any size while the two distances grow with the hull.
    "launch_clearance.blocked_sectors_deg": KEEP, "launch_clearance.margin_deg": KEEP,
    "launch_clearance.clear_distance_m": LENGTH, "launch_clearance.ship_clearance_m": LENGTH,
    **{f"main_docking_bay.main_docking_bay_{k}": LENGTH for k in ("approach", "mouth", "doors", "doors_open_m", "airlock", "path",
                                                                  "clear_half_m", "opening", "void_half_m")},
    **{f"main_docking_bay.{k}": KEEP for k in ("axis", "up", "spin_axis")},
    "main_docking_bay.spin_rad_s": SPIN, "main_docking_bay.pivot": LENGTH,
    **{f"cargo_bay.cargo_bay_{k}": LENGTH for k in ("approach", "hold", "release", "path", "entry", "clear_min", "clear_max")},
    **{f"cargo_bay.{k}": KEEP for k in ("cargo_bay_hold_forward", "axis", "up")},
    "grid_mounts.position": LENGTH, "grid_mounts.up": KEEP,
    # A flood fades with the share of its throw a surface stands at, so with the throw scaled the same energy gives the same pool.
    "lights.position": LENGTH, "lights.marker.radius_m": LENGTH, "lights.range_m": LENGTH, "lights.energy": KEEP,
    **{f"lights.{k}": KEEP for k in ("blink_period_s", "blink_off_s", "blink_ramp_s", "blink_full_s", "marker.rgb", "direction", "outer_deg",
                                     "inner_deg", "rgb")},
    "tour_points.position": LENGTH, "tour_points.look_at": LENGTH, "tour_points.direction": KEEP,
    "damage_sections.aabb_min": LENGTH, "damage_sections.aabb_max": LENGTH,
}


def _under(prefix: str, rules: dict[str, str]) -> dict[str, str]:
    return {f"{prefix}.{key}": rule for key, rule in rules.items()}


# What each number of the manifest is, by its keys from the top (lists add nothing to the path, ``*`` is any one key).
RULES: dict[str, str] = {
    "generator_version": KEEP, "seed": KEEP, **_BOX, "centroid_offset": LENGTH, "length_m": LENGTH,
    **_under("pieces.*", _BOX), **_under("pieces.*.mesh", _MESH), "pieces.drum.pivot": LENGTH, "pieces.drum.axis": KEEP,
    "pieces.drum.spin_rad_s": SPIN, **_under("pieces.drum.props", _PROPS),
    "far.centre": LENGTH, "far.radius_m": LENGTH, "far.directions": KEEP, "far.areas_m2": AREA, "far.raster_px": KEEP,
    **_under("collision", _COLLISION), **_under("hardpoints", _HARDPOINTS),
}


def _pattern(rule_path: str) -> re.Pattern[str]:
    return re.compile(r"\.".join("[^.]+" if key == "*" else re.escape(key) for key in rule_path.split(".")))


_PATTERNS = {path: _pattern(path) for path in RULES}


def rule_of(path: str) -> str:
    """The path in ``RULES`` that covers a number's path; an error when none does."""
    if path in RULES:
        return path
    for rule_path, pattern in _PATTERNS.items():
        if pattern.fullmatch(path):
            return rule_path
    raise ValueError(f"{ASSET_ID}: no rule says how the manifest's number {path!r} scales; add it to RULES")


def _is_number(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _length(value: float, factor: float) -> float:
    return round(float(value) * factor, 5)


def _placement(numbers: list[float], factor: float) -> list[float]:
    """A prop's transform, its rotation's three columns and then its origin: only the origin moves (its mesh is already larger)."""
    if len(numbers) != 12:
        raise ValueError(f"{ASSET_ID}: a prop's transform has 12 numbers, not {len(numbers)}")
    return list(numbers[:9]) + [_length(v, factor) for v in numbers[9:]]


_SCALARS: dict[str, Callable[[float, float], float]] = {
    KEEP: lambda v, _: v,
    LENGTH: _length,
    TEXEL: lambda v, s: round(v * s, 6),
    AREA: lambda v, s: round(v * s * s, 1),
    SPIN: lambda _v, _s: SPIN_RAD_S,
}


def scaled_manifest(manifest: dict[str, Any], factor: float = FACTOR) -> dict[str, Any]:
    """The 8 km station's manifest for a hull ``factor`` times as large: every number by its rule, every file under its new name."""

    def walk(value: Any, path: str) -> Any:
        if isinstance(value, dict):
            out = {key: walk(entry, f"{path}.{key}" if path else key) for key, entry in value.items()}
            if "surface_velocity" in out:
                x, y, _ = out["release"]
                out["surface_velocity"] = [round(-SPIN_RAD_S * y, 4) + 0.0, round(SPIN_RAD_S * x, 4) + 0.0, 0.0]
            return out
        if isinstance(value, list):
            if value and _is_number(value[0]) and RULES[rule_of(path)] == PLACEMENT:
                return _placement(value, factor)
            return [walk(entry, path) for entry in value]
        if _is_number(value):
            rule = RULES[rule_of(path)]
            return value if rule == SURFACE_VELOCITY else _SCALARS[rule](value, factor)  # a velocity follows from the scaled release
        return renamed(value) if isinstance(value, str) else value

    out = walk(manifest, "")
    out["asset_id"] = ASSET_ID
    clearance = out.get("hardpoints", {}).get("launch_clearance", {})
    if "applies_to" in clearance:
        z0, z1 = out["hardpoints"]["cobra_arm"]["row_z"]
        clearance["applies_to"] = f"every door of the arm (the strip, z {z0:.0f} to {z1:.0f})"
    return out


def renamed(name: str) -> str:
    """One of the 8 km station's file names under this asset's id; any other text as it is."""
    prefix = f"{source.ASSET_ID}_"
    return f"{ASSET_ID}_{name[len(prefix):]}" if name.startswith(prefix) else name


def map_sidecar(name: str) -> str:
    """The ``.import`` the 8 km station's generator writes for its map ``name`` (the file Godot leaves there holds its own ids)."""
    stem = name.removeprefix(f"{source.ASSET_ID}_").removesuffix(".png")
    key = stem.removesuffix("_low").rsplit("_", 1)[-1]
    better = [f"{piece}_{tier.name}_albedo" for piece, tiers in (("drum", source.DRUM_TIERS), ("frame", source.FRAME_TIERS))
              for tier in tiers if tier.high_quality_albedo]
    return import_sidecar("orm" if key == "colour" else key, stem.removesuffix("_low") in better)


def file_names(value: Any) -> set[str]:
    """Every file a station manifest names."""
    if isinstance(value, dict):
        return set().union(*(file_names(v) for v in value.values()))
    if isinstance(value, list):
        return set().union(*(file_names(v) for v in value))
    return {value} if isinstance(value, str) and value.endswith((".glb", ".png")) else set()


def build(ctx: BuildContext) -> AssetOutputs:
    """Scale the 8 km station that stands beside ``ctx.out_dir``."""
    out_dir = Path(ctx.out_dir)
    source_dir = out_dir.parent / source.ASSET_ID
    if not (source_dir / MANIFEST_NAME).is_file():
        raise FileNotFoundError(f"{ASSET_ID} is made from {source.ASSET_ID}, which is not in {source_dir}: build it there first")
    out_dir.mkdir(parents=True, exist_ok=True)
    original = read_manifest(source_dir)
    manifest = scaled_manifest(original)
    files: list[Path] = []
    for name in sorted(file_names(original)):
        target = out_dir / renamed(name)
        files.append(target)
        if name.endswith(".png"):
            shutil.copyfile(source_dir / name, target)
            sidecar = Path(f"{target}.import")
            sidecar.write_text(map_sidecar(name), encoding="utf-8", newline="\n")
            files.append(sidecar)
        else:  # the generator leaves a mesh to Godot's own import settings, so it gets no ``.import`` here either
            mesh = read_glb(source_dir / name)
            write_glb(target, [replace(p, positions=p.positions * FACTOR) for p in mesh.primitives], renamed(mesh.doc["meshes"][0]["name"]))
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())


def left_out() -> str:
    """Why ``build all`` passes it by."""
    return f"an experiment, built by name after {source.ASSET_ID}"

"""``ea_thunderbolt``: the Earth Alliance Thunderbolt (docs/assets-starfury.md, "Thunderbolt").

The hull is a fan-made model's own faces (docs/third-party.md, "Reference-derived data"), sorted into the ship's parts by
``parts/thunderbolt_hull.py`` and painted in the Earthforce fighter finish; every output (the textured mesh, the OBJ, the cockpit
interior, hardpoints, chunks) is derived from the placed parts, so they agree by construction. The hardpoints, the chunks (``cabin``
and four ``arm_<pod>``) and the livery zones are the Starfury's contract, so the game's fighter code takes it as it takes the Starfury.

Authored frame, meters: x to starboard, y up, z aft from the foremost point (Godot's -Z forward). The starboard half is drawn and the
port one mirrors it, but for the sensor pod under the chin, which the ship carries on one side. The samples' centroid's y and z are
moved to the origin, so the hardpoints frame equals the rendered frame.

Beyond the Starfury's hardpoints: ``engine_units``, the shaft each engine, its prongs and its fin turn about as one, and
``missile_stations``, where the missiles hang under the lower wings.

Budget: a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set is a mip level down, glow map included.
"""

from __future__ import annotations

import json
from dataclasses import replace
from pathlib import Path
from typing import Any

import numpy as np

from ..core import far_mesh
from ..core.budgets import LOW_SHRINK, over_budget, texture_mb
from ..core.chunks import ChunkCut, ChunkSource, chunk_offsets, write_chunks
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.livery import ZONES
from ..core.manifest import build_manifest, write_manifest
from ..core.obj import write_obj
from ..core.sampling import sample_mesh
from ..core.seams import MAJOR
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..core.textures import NORMAL_SCALE
from ..parts import Part, layouts, mass_centroid, thunderbolt_cockpit, thunderbolt_missile, total_mass
from ..parts import thunderbolt_hull as hull
from ..parts import thunderbolt_paint as paint
from ..parts.propulsion import pilot_tags
from ..parts.thunderbolt_source import LENGTH_M
from ..styles import Style
from ..styles.ea_thunderbolt import PLATE_TONE, THUNDERBOLT
from .starfury_aurora import PAINTABLE, Placed, centre

ASSET_ID = "ea_thunderbolt"
STYLE = THUNDERBOLT
# 4: a small bell in each small nozzle; 3: the hull is the source model itself, with a cockpit; 2: the look and collision of the lofted hull; 1: its three looks
GENERATOR_VERSION = 4
SHIP_CLASS = "fighter"  # its class budget (docs/assets-capital.md, "Class budgets")
OBJ_NAME = "ea_thunderbolt.obj"
COCKPIT_NAME = "cockpit_interior.obj"
MISSILE_NAME = "missile.obj"  # one round, which the game hangs at each station still full
HARDPOINTS_NAME = "hardpoints.json"
ATLAS_PX = 2048
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas
DETAIL_LEVELS = {"low": MAJOR}  # the second texture set, major seams only, for `settings.texture_detail`

FAR_TRIANGLES = 2400  # a fighter's share leaves its open wings and thin fins off the outline
FAR_TEXEL_M = 0.065  # half a pixel at the swap, 123 m off: with a coarser one the texture's compression runs the stripes into the skin beside them
DEFAULT_SPACING_M = 0.06  # the surface samples' spacing: the centroid, the chunks' offsets
JSON_DIGITS = 5
CHASE_ANCHOR = (0.0, 4.2, 18.0)  # behind and above the centroid; frames the 12 m span at 70 degrees
POD_SIDES = (("ur", "right"), ("lr", "right"), ("ul", "left"), ("ll", "left"))
CHUNK_ORDER = ("cabin",) + tuple(f"arm_{pod}" for pod, _ in POD_SIDES)
ARM_PARTS = ("wing", "pod", "tail", "shaft", "bells")
# The livery zone each kind of part is painted as (``core/livery.py``): the Starfury's, so a wing's livery fits both.
PART_ZONES = {"fuselage": "fuselage", "canopy": "fuselage", "chin": "fuselage", "trunk": "fuselage", "lettering": "fuselage", "fittings": "fittings",
              "sensor": "gun_mount", "gun": "gun_mount", "pod": "pod", "tail": "claw", "shaft": "claw", "bells": "claw", "pylons": "fittings"}
RCS_LEVER_MIN_M = 0.2  # the small nozzles stand 0.3 m ahead of the center of mass, and turn the ship from there
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.5
NAV_LAMP_RANGE_M = 6.0
NAV_CABIN_RANGE_M = 1.6


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return hull.missing()


# --- placing and sampling -----------------------------------------------------------------------------------------------
def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port arms mirrored from the starboard ones (so the samples are exactly
    symmetric; the sensor pod, on one side only, is not sampled)."""
    surface = layouts.thunderbolt(PLATE_TONE)

    def sampled(part: Part) -> Any:
        return sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))

    out: list[Placed] = []
    for part in hull.body_parts(style):
        part = part.renamed(part.name, group="cabin").with_seams(surface.get(part.name, layouts.EMPTY))
        out.append(Placed(part, sampled(part).symmetrized("x") if part.name != "lettering" else None))
    # Neither sampled nor weighed, so the ship's middle, its mass and every hardpoint stay where they were without them.
    out.append(Placed(hull.sensor(style).renamed("sensor", group="cabin"), None))
    out.append(Placed(hull.pylons(style).renamed("pylons", group="cabin"), None))
    out.append(Placed(Part("cockpit_interior", thunderbolt_cockpit.interior(hull.EYE, style), group="cabin"), None, hull=False))
    for level in ("u", "l"):
        right = []
        for part in hull.arm_parts(level, style):
            part = part.with_seams(surface.get(part.name.split("_")[0], layouts.EMPTY))
            right.append(Placed(part, sampled(part)))
        out += right
        out += [Placed(p.part.mirrored("x").renamed(p.part.name[:-1] + "l"), p.samples.mirrored("x")) for p in right]
        for part in (hull.shaft(level, style), hull.small_bells(level, style)):
            out += [Placed(part, None), Placed(part.mirrored("x").renamed(part.name[:-1] + "l"), None)]
    return out


def drawn(placed: list[Placed]) -> list[Placed]:
    """The parts as they are drawn: the pods open where their small bells stand. The hull is weighed with the pods whole, so opening them
    moves no mass and no hardpoint."""
    return [replace(p, part=hull.without_dishes(p.part)) if p.part.name.startswith("pod_") else p for p in placed]


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a corner's wing, pod and tail are ``arm_<pod>``, everything else the ``cabin``."""
    kind, _, pod = part_name.rpartition("_")
    return f"arm_{pod}" if kind in ARM_PARTS and pod in dict(POD_SIDES) else "cabin"


def zone_of(part_name: str) -> int:
    """The livery zone of a part (0: never painted)."""
    kind, _, where = part_name.partition("_")
    if kind in ("wing", "deck"):
        return ZONES["strut_upper" if where.startswith("u") else "strut_lower"]
    return ZONES[PART_ZONES[kind]]


def build_chunks(placed: list[Placed]) -> list[ChunkSource]:
    sources = []
    for name in CHUNK_ORDER:
        members = [p for p in placed if chunk_of(p.part.name) == name]
        points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
        sources.append(ChunkSource(name, points, Mesh.concatenate(p.part.mesh for p in members if p.hull)))
    return sources


# --- the textured parts and the cockpit view's hull -------------------------------------------------------------------------
def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings, livery zone and drawn surface."""
    marks = paint.markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, zone_of(p.part.name), p.part.seams)
            for p in placed if p.hull]


def cockpit_view_mesh(placed: list[Placed], offset: np.ndarray, style: Style) -> Mesh:
    """The hull as the OBJ holds it, which says what the cockpit view draws (``core/cockpit_hull.py``). The cabin's own frame and flanks
    are narrower than the interior the pilot sees, so they carry the canopy frame's material (the view leaves out what is named after
    the canopy); the nose ahead stays."""
    lo, hi = thunderbolt_cockpit.CLEAR_Z
    out = []
    for p in placed:
        if not p.hull:
            continue
        mesh = p.part.mesh
        if p.part.name in ("canopy", "fuselage", "chin"):
            for i, material in enumerate(mesh.materials):
                some = mesh.face_material == i
                if not some.any():
                    continue
                faces = hull.Faces(mesh.vertices[mesh.faces[some]], mesh.vertex_normals()[mesh.faces[some]])
                ahead, cabin = hull.cut(faces, lo - offset[2], axis=2)
                gone = (cabin.tris[..., 2].min(axis=1) < hi - offset[2]) & (cabin.middle[:, 1] > thunderbolt_cockpit.CLEAR_Y - offset[1])
                if "canopy" in material.name:
                    gone[:] = False
                looks = ((ahead, material), (cabin.pick(~gone), material), (cabin.pick(gone), style.material("canopy_frame")))
                for piece, look in looks:
                    if len(piece):
                        out.append(piece.mesh([look], np.zeros(len(piece), dtype=np.int64)))
        else:
            out.append(mesh)
    return Mesh.concatenate(out)


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _r(v: Any) -> list[float]:
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def _axis_label(direction: np.ndarray) -> str:
    axis = int(np.argmax(np.abs(direction)))
    return ("p" if direction[axis] > 0 else "n") + "xyz"[axis]


def nav_lights(by_name: dict[str, Part], eye: np.ndarray) -> dict[str, Any]:
    """Running lights: red and green on the upper pods' tops, white on the block at the deck's rear, a lamp standing over the
    deck to light it, and the cabin glow at the front seat."""
    pod_hi = by_name["pod_ur"].mesh.bounds()[1]
    pod = by_name["pod_ur"].anchor("center").position
    deck = by_name["deck_upper"].mesh.vertices
    block = deck[(np.abs(deck[:, 0]) < 0.4) & (deck[:, 2] > pod[2] + 0.8)]
    block_top, block_z = float(block[:, 1].max()), float(block[:, 2].max()) - 0.8
    return {
        "port": _r((-pod[0], float(pod_hi[1]) + NAV_LIGHT_CLEARANCE_M, pod[2])),
        "starboard": _r((pod[0], float(pod_hi[1]) + NAV_LIGHT_CLEARANCE_M, pod[2])),
        "top": _r((0.0, block_top + NAV_LIGHT_CLEARANCE_M, block_z)),
        "top_lamp": _r((0.0, block_top + NAV_LAMP_HEIGHT_M, block_z - 2.0)),
        "top_lamp_range_m": NAV_LAMP_RANGE_M,
        "cabin": _r(eye),
        "cabin_range_m": NAV_CABIN_RANGE_M,
    }


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    hull_parts = [p.part for p in placed if p.hull]
    lo, hi = Mesh.concatenate(p.mesh for p in hull_parts).bounds()

    # Trimmed onto the thrust axis by design (ballast), as the Starfury: the four bells' centre line.
    axis_y = float(np.mean([by_name[f"tail_{n}"].anchor("main").position[1] for n, _ in POD_SIDES]))
    com = np.array([0.0, axis_y, float(mass_centroid(hull_parts)[2])])
    inertia = np.zeros(3)
    for part in hull_parts:
        d = part.area_centroid() - com
        inertia += part.mass_kg * np.array([d[1] ** 2 + d[2] ** 2, d[0] ** 2 + d[2] ** 2, d[0] ** 2 + d[1] ** 2])

    pods, rcs, units, joints = [], [], [], {}
    for name, side in POD_SIDES:
        pod, tail = by_name[f"pod_{name}"], by_name[f"tail_{name}"]
        main, retro = tail.anchor("main"), pod.anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": _r(pod.anchor("center").position),
            "main": {"position": _r(main.position), "exhaust": _r(main.direction), "radius": hull.MAIN_R},
            "retro": {"position": _r(retro.position), "exhaust": _r(retro.direction), "radius": hull.RETRO_R},
        })
        shaft = tail.anchor("shaft")
        units.append({"pod": name, "part": tail.name, "pivot": _r(shaft.position), "axis": _r(shaft.direction)})
        for key in hull.RCS["u"]:
            a = pod.anchor(key)
            rcs.append({"name": f"{name}_{_axis_label(a.direction)}", "pod": name, "position": _r(a.position), "exhaust": _r(a.direction),
                        "radius": hull.RCS_EXIT_R, "tags": pilot_tags(a.position, a.direction, com, lever_min=RCS_LEVER_MIN_M)})
        joints[f"arm_{name}"] = by_name[f"wing_{name}"].anchor("root").position  # where the wing leaves the centre body
    arms = np.array(list(joints.values()))
    joints["cabin"] = np.array([0.0, arms[:, 1].mean(), arms[:, 2].mean()])

    eye = by_name["canopy"].anchor("eye")
    anchors = {**by_name["gun_mount"].anchors, **by_name["fittings"].anchors}
    stations = [_r(np.array([sign * x, y, z]) - offset) for x, y, z in hull.MISSILES for sign in (1.0, -1.0)]
    screens = thunderbolt_cockpit.screens(eye.position)
    muzzles = [{"name": n, "position": _r(anchors[f"muzzle_{n}"].position), "direction": _r(anchors[f"muzzle_{n}"].direction)} for n in hull.MUZZLES]
    collision = [{**shape.to_json(digits=JSON_DIGITS), "name": f"{part.name}_{shape.name}" if shape.name else part.name}
                 for part in hull_parts for shape in part.collision]
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(total_mass(hull_parts), 1),
        "inertia_estimate_kg_m2": _r(inertia),
        "center_of_mass": _r(com),
        "cockpit_camera": {"position": _r(eye.position), "forward": _r(eye.direction), "up": [0.0, 1.0, 0.0]},
        "screens": {name: {**{key: _r(screen[key]) for key in ("center", "size", "normal", "up")},
                           "corner": round(float(screen["corner"]), JSON_DIGITS)} for name, screen in screens.items()},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": muzzles,
        "pods": pods,
        "rcs": rcs,
        "engine_units": units,
        "missile_stations": stations,
        "collision": collision,
        "nav_lights": nav_lights(by_name, eye.position),
        "chunks": [{**c, "joint": _r(joints[c["name"]])} for c in chunks],
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh`` (default on).
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    atlas_px = int(ctx.option("atlas_px", ATLAS_PX))
    style = STYLE

    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    weighed, offset = centre(build_parts(style, ctx, spacing))
    placed = drawn(weighed)
    chunk_sources = build_chunks(placed)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    hull_mesh = Mesh.concatenate(p.part.mesh for p in placed if p.hull)
    aabb_min, aabb_max = hull_mesh.bounds()
    files: list[Path] = write_obj(out_dir / OBJ_NAME, cockpit_view_mesh(placed, offset, style), ASSET_ID, comments)
    interior = next(p.part.mesh for p in placed if p.part.name == "cockpit_interior")
    files += write_obj(out_dir / COCKPIT_NAME, interior, "cockpit_interior", comments)
    files += write_obj(out_dir / MISSILE_NAME, thunderbolt_missile.missile(style), "missile", comments)
    chunk_files, chunk_entries = write_chunks(out_dir, ASSET_ID, chunk_sources, comments, with_meshes=True)
    files += chunk_files

    cuts = [ChunkCut(name, tuple(p.part.name for p in placed if p.hull and chunk_of(p.part.name) == name), tuple(float(v) for v in centroid))
            for name, centroid in chunk_offsets(chunk_sources).items()]
    textured_paths, mesh_entry = write_textured_mesh(
        out_dir, ASSET_ID, textured_parts(placed, offset), style, atlas_px=atlas_px, texel_m=float(ctx.option("texel_m", TEXEL_M)),
        seed=ctx.seed, occlusion=bool(ctx.option("occlusion", True)), paintable=PAINTABLE, chunks=cuts, grid=False,
        livery_scheme=paint.livery_scheme(offset), livery_stripe=style.material("stripe").albedo, detail_levels=DETAIL_LEVELS,
        detail_shrink={name: LOW_SHRINK for name in DETAIL_LEVELS},
        high_quality_keys=("albedo",),  # with its mask no bigger, and the white hull is free of the usual compression's colored blotches
    )
    files += textured_paths

    hp = hardpoints(weighed, offset, chunk_entries)
    hp_path = out_dir / HARDPOINTS_NAME
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    files.append(hp_path)

    high_mb = texture_mb([atlas_px], normal_px=atlas_px * NORMAL_SCALE)
    low_mb = texture_mb([atlas_px // LOW_SHRINK], normal_px=atlas_px * NORMAL_SCALE // LOW_SHRINK)
    manifest = build_manifest(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        seed=ctx.seed,
        aabb_min=aabb_min,
        aabb_max=aabb_max,
        centroid_offset=offset,
        files={"obj": OBJ_NAME, "cockpit_mesh": COCKPIT_NAME, "mesh": mesh_entry["file"], "hardpoints": HARDPOINTS_NAME},
        extra={
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "chunks": [c["name"] for c in chunk_entries],
            "mesh": mesh_entry,
            "budget": {"class": SHIP_CLASS, "triangles": mesh_entry["triangles"], "texture_mb": round(high_mb, 2),
                       "texture_mb_low": round(low_mb, 2), "low_shrink": LOW_SHRINK,
                       "over": over_budget(SHIP_CLASS, mesh_entry["triangles"], high_mb, low_mb)},
        },
    )
    if ctx.option("far_mesh", True):
        files += far_mesh.add_far_mesh(out_dir, manifest, SHIP_CLASS, cells=far_mesh.grid_cells(hp["length_m"]), triangles=FAR_TRIANGLES,
                                       care=far_mesh.FarCare(hold_tips=True, by_area=True), texel_m=FAR_TEXEL_M)
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "LENGTH_M", "STYLE", "build", "build_parts", "chunk_of", "hardpoints", "missing",
           "zone_of"]

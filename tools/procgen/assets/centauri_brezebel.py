"""``centauri_brezebel``: the Centauri Brezebel transport (M5-T15, D59; docs/assets-civilian.md and
docs/design-references.md, "Centauri Brezebel transport").

Composition only, like ``narn_transport``: parts from ``parts/centauri.py`` placed with the ``centauri`` style, and every
output (the textured mesh, fallback mesh, hardpoints, chunks, the turret model) derived from the placed parts so they
agree by construction.

Layout (authored Godot frame, metres, before re-centring; -Z is forward, the nose at z = 0, the arm tips at z = 60, x and
y centred on the reference model's box, the hull's centre plane at y = ``CENTRE_Y``):

* one lens hull, elliptical in every section: the round bow (widest, 39.1 m, at z 17) with a pale band round its rim,
  and two arms tapering straight aft from it to z 60, their inner walls 21.3 m apart;
* the engine bay against the bow's rear face between the arms: a machinery block, the twelve RCS blocks and the main
  engine's drum and nozzle reaching to z 31.4;
* the dorsal fitting on the bow's top with five windows across its raked front and the turret ring on its top;
* on each arm a fairing bulging above and below its root, the inner rail, the hooked tip fins above and below (gold
  caps, a light on each upper hook) and the main nozzle in the arm's flat tip face.

Every part belongs to a group (``CHUNK_ORDER``); the hull is one textured mesh (``core/civilian.py``; Godot's importer
builds its levels of detail) and each group a cut of it, the break-up chunks. The body origin is the visible surface's
centroid, exactly on the centre plane: right-hand parts are sampled once and mirrored, centre-line parts symmetrised,
surface buried inside another part left out. The turret (D61, Q19: one, on top) is its own small textured mesh.
"""

from __future__ import annotations

from ..parts import layouts

import json
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any

import numpy as np

from ..core import bleed
from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.sampling import SurfaceSamples, sample_mesh
from ..parts import Anchor, Part, mass_centroid, total_mass
from ..parts import brezebel, centauri_cabin
from ..parts import centauri_brezebel_cockpit as cockpit
from ..parts.braking_nozzles import BrakingNozzle
from ..parts.centauri import (
    CENTRE,
    CENTRE_Y,
    RIGHT,
    CentauriTurretSpec,
    LensSpec,
    Piece,
    RetroSpec,
    TipNozzleSpec,
    arm,
    bow,
    centauri_turret,
)
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.centauri import CENTAURI

ASSET_ID = "centauri_brezebel"
GENERATOR_VERSION = 3  # 2: textured meshes (M5-T27); 3: braking nozzles
OBJ_NAME = f"{ASSET_ID}.obj"
HARDPOINTS_NAME = "hardpoints.json"

DEFAULT_SPACING_M = 0.26  # the surface samples' spacing: the body origin and the chunks' offsets
CHUNK_ORDER = ("bow", "arm_l", "arm_r")

# The turret (D61, Q19): its own panel size and seam (the hull's plates are about its size); arc and barrel from
# docs/assets-civilian.md.
TURRET_STEM = f"{ASSET_ID}_turret"
TURRET_PANEL_M = (0.65, 0.06)
TURRET_ARC_DEG = 200.0  # a dorsal mount: a hemisphere plus 10 degrees below its base

BURIED_MARGIN_M = 0.03
JSON_DIGITS = 5
IN_CABIN = ("bow", "dorsal", "windows", "rim_r", "rim_l")  # the parts that reach into the bridge or stand before its windows
CHASE_ANCHOR_SHARE = (0.3, 1.2)  # above and behind the centroid, in lengths
NAV_LIGHT_CLEARANCE_M = 0.15
NAV_LAMP_HEIGHT_M = 6.0
NAV_LAMP_RANGE_SHARE = 0.3
NAV_CABIN_RANGE_SHARE = 0.05

# The cuts the hull's shape is held to against the reference (M10-T97; ``tools/refview/sections.py``): (part, axis, value, window
# (u0, u1, v0, v1), pixel m), through every part seen up close. The reference is scored as built, each mirrored pair at the mean of
# its two (``tools/refview/centauri_brezebel_measure.py``, ``symmetrised``).
_CY = CENTRE_Y
SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float], ...] = (
    *(("nose", 2, z, (-13.0, 13.0, -4.0, 4.0), 0.03) for z in (1.0, 3.0)),
    *(("bow", 2, z, (-20.5, 20.5, -5.0, 5.0), 0.05) for z in (7.0, 12.0, 17.0)),
    *(("dorsal", 2, z, (-5.5, 5.5, 0.0, 4.6), 0.02) for z in (2.5, 5.0, 8.0, 10.5)),
    *(("dorsal_profile", 0, x, (0.5, 12.5, 0.0, 4.6), 0.02) for x in (0.0, 2.5, 4.2)),
    ("rim_ports", 1, -0.45, (-20.5, 20.5, 0.0, 19.5), 0.03),
    *(("bay", 2, z, (-11.0, 11.0, -4.0, 4.0), 0.03) for z in (19.5, 20.5, 22.0, 23.8, 25.0)),
    *(("bay_profile", 0, x, (18.5, 31.5, -4.0, 4.0), 0.03) for x in (2.0, 4.0, 6.0, 8.3, 9.5)),
    *(("bay_plan", 1, y, (-11.0, 11.0, 18.5, 31.5), 0.03) for y in (_CY, 1.2, 2.6, -2.8)),
    *(("engine", 2, z, (-2.0, 2.0, -2.0, 2.0), 0.01) for z in (26.0, 27.5, 29.0, 30.8)),
    *(("engine_profile", 0, x, (25.0, 31.5, -2.0, 2.0), 0.01) for x in (0.0, 0.8)),
    *(("arm", 2, z, (9.5, 20.0, -5.0, 5.0), 0.03) for z in (30.0, 36.0, 44.0, 52.0, 58.5)),
    *(("fairing", 2, z, (9.5, 19.5, -5.0, 5.0), 0.02) for z in (22.5, 26.0, 32.0, 38.0, 41.5)),
    *(("fairing_profile", 0, x, (20.0, 44.0, -5.0, 5.0), 0.02) for x in (12.5, 14.6, 16.5)),
    *(("fin", 2, z, (8.0, 14.0, -13.0, 13.0), 0.02) for z in (42.0, 44.0, 47.0, 50.0, 53.0, 56.0)),
    *(("fin_plan", 1, y, (8.0, 14.0, 40.0, 58.0), 0.02) for y in (3.0, 6.0, 9.0, 11.0, 12.2, -3.0, -6.0, -9.0, -11.0)),
    *(("fin_profile", 0, x, (40.0, 58.0, -13.0, 13.0), 0.02) for x in (10.0, 10.8, 11.5)),
    ("rail", 0, 10.45, (18.0, 59.0, -2.5, 2.5), 0.02),
    *(("rail_section", 2, z, (10.0, 11.2, -2.0, 2.0), 0.01) for z in (35.0, 48.0)),
    *(("tip", 2, z, (9.5, 14.5, -3.0, 3.0), 0.02) for z in (59.0, 59.7)),
    ("plan", 1, _CY, (-20.5, 20.5, -0.5, 60.5), 0.05),
    *(("profile", 0, x, (-0.5, 60.5, -13.0, 13.0), 0.05) for x in (0.0, 12.0)),
)


@dataclass(frozen=True)
class BrezebelSpec:
    lens: LensSpec = LensSpec()
    tip: TipNozzleSpec = TipNozzleSpec()
    retro: RetroSpec = RetroSpec()
    turret: CentauriTurretSpec = CentauriTurretSpec()


DEFAULT_SPEC = BrezebelSpec()


# --- assembly --------------------------------------------------------------------------------------------------------
def _grouped(pieces: list[Piece], group: str) -> list[Piece]:
    return [Piece(p.part.renamed(p.part.name, group=group), p.solid, p.side) for p in pieces]


def assemble(spec: BrezebelSpec, style: Style) -> list[Piece]:
    """Every centre and right piece of the ship in the authored frame, each in its chunk: the lens hull and the measured parts
    (``parts/brezebel.py``)."""
    measured = brezebel.fittings(style)
    lens = [bow(spec.lens, style), *arm(spec.lens, spec.tip, spec.retro, style)]
    lens = [Piece(replace(p.part, mesh=_shaded(p.part.mesh)), p.solid, p.side) for p in lens]
    # The retro on the bow's drawn rim, which runs a little inside the ellipse it is drawn from.
    retro, rim = lens[1].part.anchors["retro"], lens[0].part.mesh
    at = brezebel.hit(rim.vertices[rim.faces], (retro.position[0], retro.position[1], -1.0), (0.0, 0.0, 1.0))
    lens[1].part.anchors["retro"] = Anchor(at, retro.direction)
    front = [lens[0], *(p for p in measured if p.part.group == "bow")]
    arm_r = [*lens[1:], *(p for p in measured if p.part.group == "arm_r")]
    layouts.dress((p.part for p in front + arm_r), layouts.centauri())
    return _grouped(front, "bow") + _grouped(arm_r, "arm_r")


def _shaded(mesh: Mesh) -> Mesh:
    """The lens's hard edges shade flat, not rounded across, and so do the points a fan of faces meets at (the nozzle's
    throat, the bow's crest)."""
    mesh = bleed.split_hard_corners(mesh)
    bad = bleed.smoothed_corners(mesh)
    if not bad.any():
        return mesh
    faces, vertices, seen = mesh.faces.copy(), list(mesh.vertices), set()
    for f, k in zip(*np.nonzero(bad[mesh.faces]), strict=True):
        v = int(faces[f, k])
        if v in seen:
            vertices.append(mesh.vertices[v])
            faces[f, k] = len(vertices) - 1
        seen.add(v)
    return replace(mesh, vertices=np.asarray(vertices), faces=faces)


def _left(name: str) -> str:
    return name[:-2] + "_l"


def _mirror(p: Piece) -> Piece:
    """A right piece's left twin: an arm's in the left arm's chunk, the bay's and the rim's in the bow's."""
    part = p.part.mirrored("x").renamed(_left(p.part.name), group="arm_l" if p.part.group == "arm_r" else p.part.group)
    return Piece(part, None if p.solid is None else p.solid.mirrored("x"), RIGHT)


def with_twins(pieces: list[Piece]) -> list[Piece]:
    """The pieces plus each right piece's left twin."""
    out = []
    for p in pieces:
        out.append(p)
        if p.side == RIGHT:
            out.append(_mirror(p))
    return out


# --- the visible surface --------------------------------------------------------------------------------------------------
@dataclass
class Sampled:
    part: Part
    samples: SurfaceSamples
    spacing: float
    paint_name: str  # the right twin's name: both twins get the same panel phase


def _right_half_first(mesh: Mesh) -> Mesh:
    """The same faces with the right half's first, so systematic rounding gives a centre piece's halves equal shares."""
    right = mesh.face_centroids()[:, 0] > 0.0
    order = np.concatenate([np.flatnonzero(right), np.flatnonzero(~right)])
    return Mesh(mesh.vertices, mesh.faces[order], mesh.face_material[order], mesh.materials)


def build_parts(style: Style, ctx: BuildContext, spacing: float, suffix: tuple[str, ...] = (),
                spec: BrezebelSpec = DEFAULT_SPEC) -> list[Sampled]:  # fmt: skip
    """Every piece's visible surface: hidden samples dropped, centre pieces symmetrised and right pieces mirrored, in
    placement order."""
    pieces = assemble(spec, style)
    solids = [(p.part.name, p.solid, p.solid.bounds()) for p in with_twins(pieces) if p.solid is not None]
    out: list[Sampled] = []
    for p in pieces:
        mesh = p.part.mesh if p.side == RIGHT else _right_half_first(p.part.mesh)
        s = sample_mesh(mesh, spacing, ctx.rng("surface", p.part.name, *suffix), systematic=True)
        if len(s):
            lo, hi = s.positions.min(axis=0), s.positions.max(axis=0)
            hidden = np.zeros(len(s), dtype=bool)
            for name, solid, (slo, shi) in solids:
                if name == p.part.name or np.any(shi < lo) or np.any(slo > hi):
                    continue
                hidden |= solid.contains(s.positions, BURIED_MARGIN_M)
            s = s.subset(~hidden)
        if p.side == CENTRE:
            out.append(Sampled(p.part, s.symmetrized("x"), spacing, p.part.name))
        else:
            out.append(Sampled(p.part, s, spacing, p.part.name))
            out.append(Sampled(_mirror(p).part, s.mirrored("x"), spacing, p.part.name))
    return out


def centre(sampled: list[Sampled]) -> np.ndarray:
    """The visible surface's centroid (x is zero by symmetry): the authored position of the body origin."""
    total = sum(len(s.samples) for s in sampled)
    mean = sum(s.samples.positions.sum(axis=0) for s in sampled) / total
    return np.array([0.0, float(mean[1]), float(mean[2])])


def drawn(part: Part) -> Mesh:
    """A part as the game draws it: without its hidden faces and the panes' backs, which would close the windows off from the bridge; what
    stands round the bridge is left out of the cockpit view."""
    mesh = brezebel.drawn(part.mesh)
    if part.name == "windows":
        mesh = mesh.face_subset(mesh.face_normals() @ brezebel.dorsal_face()[1] > -0.9)
    return centauri_cabin.cleared(mesh) if part.name in IN_CABIN else mesh


def brake(spec: BrezebelSpec, by_name: dict[str, Part]) -> BrakingNozzle:
    """The braking nozzles, on the bow's rim round one of its lamps."""
    x, y, _ = by_name["arm_r"].anchor("retro").position
    return BrakingNozzle((float(x), float(y), spec.retro.mouth_z), spec.retro.radius, 1.9, foot=1.7, housing="trim_light")


def hull_parts(sampled: list[Sampled], offset: np.ndarray) -> list[cv.HullPart]:
    """The sampled parts as the textured mesh takes them, in the body frame."""
    return [cv.HullPart(s.part.name, s.part.group, drawn(s.part).translated(-offset), s.samples.positions - offset, s.paint_name,
                        seams=s.part.seams.transformed(np.eye(3), -offset))
            for s in sampled]  # fmt: skip


# --- hardpoints --------------------------------------------------------------------------------------------------------
def _r(v: Any) -> list[float]:
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def rcs_ports(spec: BrezebelSpec, by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports of the right side (authored frame): the six bay blocks' nozzle plates (up or down), and each
    fin's port by its hook's tip (outboard)."""
    ports = []
    for k, (at, out) in enumerate(brezebel.rcs_nozzles()):
        ports.append((f"block_{'up' if out[1] > 0.0 else 'down'}{k % 3}", at, out))
    for name in ("fin_top", "fin_bot"):
        port = by_name[f"{name}_r"].anchor("rcs")
        ports.append((name, port.position, port.direction))
    return ports


def chunk_joints(spec: BrezebelSpec, offset: np.ndarray) -> dict[str, list[float]]:
    """Where each chunk breaks away: an arm at its root on the bow's rear face, the bow between the two."""
    lens = spec.lens
    root = np.array([0.5 * (lens.inner_x + float(lens.half_width(lens.rear_z))), CENTRE_Y, lens.rear_z])
    joints = {"arm_r": root, "arm_l": root * np.array([-1.0, 1.0, 1.0]), "bow": np.array([0.0, CENTRE_Y, lens.rear_z])}
    return {name: _r(point - offset) for name, point in joints.items()}


def bridge(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge round the pilot's eye (body frame), looking out through the ship's five windows: its mesh, its light, its screens."""
    style = replace(CENTAURI, materials={**CENTAURI.materials, **centauri_cabin.cabin_materials()})
    mesh, light = centauri_cabin.lit(cockpit.interior(eye, style), eye, cockpit.LIGHT_EDGE_M)
    return mesh, light, cockpit.screens(eye)


def nav_lights(spec: BrezebelSpec, by_name: dict[str, Part], offset: np.ndarray, length: float) -> dict[str, Any]:
    """Running lights: red and green just past the bow's widest points, white on its top behind the fitting with a lamp
    standing over it, the cabin glow at the window row."""
    lens = spec.lens
    side = np.array([lens.plan_a + NAV_LIGHT_CLEARANCE_M, CENTRE_Y, lens.plan_b])
    top = np.array([0.0, float(lens.top(0.0, lens.plan_b)) + NAV_LIGHT_CLEARANCE_M, lens.plan_b])
    return {
        "port": _r(side * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": _r(side - offset),
        "top": _r(top - offset),
        "top_lamp": _r(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0]) - offset),
        "top_lamp_range_m": round(NAV_LAMP_RANGE_SHARE * length, 2),
        "cabin": _r(by_name["dorsal"].anchor("windows").position - offset),
        "cabin_range_m": round(NAV_CABIN_RANGE_SHARE * length, 2),
    }


def hardpoints(spec: BrezebelSpec, style: Style, chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document in the centred frame (authored positions minus ``offset``); ``chunks`` are the
    ``write_chunks`` entries."""
    parts = [p.part for p in with_twins(assemble(spec, style))]
    by_name = {p.name: p for p in parts}
    lo, hi = Mesh.concatenate(p.mesh for p in parts).bounds()
    length = float(hi[2] - lo[2])
    com = np.array([0.0, CENTRE_Y, float(mass_centroid(parts)[2])])  # on the thrust line: main thrust makes no pitch torque
    inertia = np.zeros(3)
    for part in parts:
        d = part.area_centroid() - com
        inertia += part.mass_kg * np.array([d[1] ** 2 + d[2] ** 2, d[0] ** 2 + d[2] ** 2, d[0] ** 2 + d[1] ** 2])

    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        main, retro = by_name[f"arm_{name}"].anchor("main"), by_name[f"arm_{name}"].anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": _r(0.5 * (main.position + retro.position) - offset),
            "main": {"position": _r(main.position - offset), "exhaust": _r(main.direction), "radius": spec.tip.nozzle.exit_r},
            "retro": brake(spec, by_name).hardpoint(-1.0 if name == "l" else 1.0, offset),
        })  # fmt: skip

    rcs = []
    for prefix, flip in (("r", 1.0), ("l", -1.0)):
        for name, position, exhaust in rcs_ports(spec, by_name):
            p = position * np.array([flip, 1.0, 1.0])
            e = exhaust * np.array([flip, 1.0, 1.0])
            rcs.append({"name": f"{prefix}_{name}", "pod": prefix, "position": _r(p - offset), "exhaust": _r(e),
                        "tags": pilot_tags(p, e, com)})  # fmt: skip

    collision = []
    for part in parts:
        for shape in part.collision:
            collision.append({**shape.to_json(offset=offset, digits=JSON_DIGITS),
                              "name": f"{part.name}_{shape.name}" if shape.name else part.name})  # fmt: skip

    mount = by_name["dorsal"].anchor("turret")
    turrets = [{"name": "dorsal", "position": _r(mount.position - offset), "up": _r(mount.direction),
                "arc_deg": TURRET_ARC_DEG, "barrel_m": spec.turret.barrel_m}]  # fmt: skip

    joints = chunk_joints(spec, offset)
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(length, 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(total_mass(parts), 1),
        "inertia_estimate_kg_m2": _r(inertia),
        "center_of_mass": _r(com - offset),
        "cockpit_camera": {"position": _r(np.array(cockpit.EYE) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": _r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": [],
        "pods": pods,
        "rcs": rcs,
        "collision": collision,
        "nav_lights": nav_lights(spec, by_name, offset, length),
        "turrets": turrets,
        "chunks": [{**c, "joint": joints[c["name"]]} for c in chunks],
    }


# --- build -------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship and its turret into ``ctx.out_dir``.

    Options: ``spacing`` (m, default 0.26; the surface samples' spacing), ``atlas_px`` (the hull's atlas, default 2 048),
    ``model_atlas_px`` (the turret's, default 1 024), ``occlusion`` (default off).
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    spec, style = DEFAULT_SPEC, CENTAURI
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    sampled = build_parts(style, ctx, spacing, spec=spec)
    offset = centre(sampled)
    nozzles = brake(spec, {s.part.name: s.part for s in sampled}).hull_parts(style, "bow", offset)
    hull = cv.write_hull(out_dir, ASSET_ID, hull_parts(sampled, offset) + nozzles, CHUNK_ORDER, style, ctx, comments, backs=True)
    files: list[Path] = list(hull.files)

    turret_part = centauri_turret(spec.turret, style)
    fine = replace(style, panel_size_m=TURRET_PANEL_M[0], panel_line_width_m=TURRET_PANEL_M[1])
    turret_files, section = cv.write_model(out_dir, TURRET_STEM, [(turret_part.name, turret_part.mesh)], fine, ctx, comments + ("turret",))
    files += turret_files
    turret_entry = cv.turret_entry(TURRET_STEM, turret_part, spec.turret.barrel_m, section)

    hp = hardpoints(spec, style, hull.chunks, offset)
    files += cv.write_cabin(out_dir, hp, *bridge(np.array(hp["cockpit_camera"]["position"])), comments)
    hp_path = out_dir / HARDPOINTS_NAME
    hp_path.write_text(json.dumps(hp, indent=2) + "\n", encoding="utf-8", newline="\n")
    files.append(hp_path)

    manifest = build_manifest(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        seed=ctx.seed,
        aabb_min=hull.aabb_min,
        aabb_max=hull.aabb_max,
        centroid_offset=offset,
        files={"obj": OBJ_NAME, "mesh": hull.mesh_section["file"], "hardpoints": HARDPOINTS_NAME},
        extra={
            "mesh": hull.mesh_section,
            "chunks": [c["name"] for c in hull.chunks],
            "surface_spacing_m": spacing,
            "dimensions_m": {"length": hp["length_m"], "span": hp["span_m"], "height": hp["height_m"]},
            "turret": turret_entry,
        },
    )
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())

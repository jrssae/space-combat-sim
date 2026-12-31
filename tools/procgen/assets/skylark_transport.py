"""``skylark_transport``: the Earth Alliance "Delta Gamma 9" type transport, 60 m (M5-T13, D59; rebuilt from its reference in
M10-T97; docs/assets-civilian.md and docs/design-references.md, "Skylark transport").

Composition only, like ``narn_transport``: the pieces of ``parts/skylark.py`` (every shell measured off the reference STL) in the
``ea_civilian`` style with the Skylark's own paint, and every output (the textured mesh, fallback mesh, hardpoints, chunks, the
turret model) derived from the placed pieces so they agree by construction.

Layout (authored frame, metres, before re-centring; -Z is forward, the nose vanes' tips at z = 0, x and y centred on the
reference model's box, as ``tools/refview`` draws it):

* a capsule 7.46 m across (z 1.7 to 20.5) with a dark recessed nose face, four splayed vanes, the raised bridge with a glazed
  front, two red-orange bands and two fins under it; behind it the spine and the collar with a ring of vanes at each end, and
  beside them the side tanks (a band each) with a dumbbell tank ahead of each;
* the hollow faceted body (z 32.1 to 54.6), 23.9 m wide, the dorsal fin, the centre engine's drum and exhaust cone, the blocks
  and grilles on its aft face, and the dorsal turret seated on the body's ridge (Q19, the only turret);
* the nacelles against the body's flanks on a thrust line 0.26 m below the box centre: a ribbed intake, two pods pointing up
  and down outboard, a ribbed dark bell, and two forked claws on short pylons reaching aft to z 60.

The hull is one textured mesh (``core/civilian.py``; Godot's importer builds its levels of detail), each chunk group a cut
of it. The body origin is the visible surface's centroid (right-hand pieces sampled once and mirrored, centre-line pieces
symmetrised, surface buried in another piece left out). The turret (D61) is ``parts/turret.py``'s EA turret at two
thirds of its size, its own textured mesh.
"""

from __future__ import annotations

import json
from dataclasses import replace
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..parts import Part, mass_centroid, skylark_bridge, total_mass
from ..parts import skylark as sp
from ..parts.mouths import BOTH, mouth
from ..parts.propulsion import pilot_tags
from ..parts.turret import write_turret
from ..styles.ea_civilian import ea_civilian, with_canopy

ASSET_ID = "skylark_transport"
FAR_CLASS = "cruiser"  # the class whose far triangles the far mesh takes (the hull has no class budget of its own)
GENERATOR_VERSION = 4  # 2: textured meshes (M5-T27); 3: measured off the reference (M10-T97); 4: the engines' mouths
OBJ_NAME = f"{ASSET_ID}.obj"
HARDPOINTS_NAME = "hardpoints.json"

DEFAULT_SPACING_M = 0.26  # the surface samples' spacing: the body origin and the chunks' offsets
CHUNK_ORDER = ("capsule", "body", "nacelle_l", "nacelle_r")

# Q19's scheme on the ea_civilian style: grey khaki plating (to the captures, 2026-11-04), red-orange bands, dark bells.
SKYLARK_PAINT = {"hull": 0xA9A68E, "hull_panel": 0x7A7659, "hull_dark": 0x4A4839, "stripe": 0xB8452B, "nozzle": 0x4A4A46}
ENGINE_GLOW_SRGB = 0xFFE9C2  # warm white (7Tango7.JPG): the throats' glow and a ShipSpec tint (T16)
# The EA civilian texture pack, its plating finer and more patched, as Transport 1.png shows the Skylark.
STYLE = with_canopy(replace(ea_civilian(SKYLARK_PAINT, ENGINE_GLOW_SRGB), panel_size_m=2.4, panel_line_width_m=0.25, panel_tint_jitter=0.1), "hull")

TURRET = sp.TURRET  # the EA turret at two thirds: barrel_m 3.0; the body's seat is sized to its base
TURRET_ARC_DEG = 200.0  # a hemisphere plus 10 degrees below the mount's base

BURIED_MARGIN_M = 0.01
JSON_DIGITS = 5
CHASE_ANCHOR_SHARE = (0.3, 1.2)  # above and behind the centroid, in lengths
NAV_CLEARANCE_M = 0.15
NAV_SIDE_Z = 46.5  # the nacelles' outboard flank between the pods and the bell ribs
NAV_LAMP_HEIGHT_M = 4.0
NAV_LAMP_RANGE_SHARE = 0.3
NAV_CABIN_RANGE_SHARE = 0.05
KEEL_Z = 50.5  # the keel port under the body's aft end

# --- the Skylark against its reference (M10-T97) ------------------------------------------------------------------------------
SKYLARK_REFERENCE = "EA_Skylark_transport.stl"  # under references/ (gitignored)
SKYLARK_REFERENCE_MAPPING = ("-x", "+z", "+y")
CLOSED, OUTLINE = "closed", "outline"  # how a cut is read (``ea_shuttles.CLOSED``)
_S_CAPSULE, _S_BODY, _S_NACELLE = (-4.5, 4.5, -4.6, 3.7), (-12.5, 12.5, -4.5, 3.6), (9.7, 16.9, -4.4, 3.4)
_S_PROFILE, _S_PLAN = (-1.0, 61.0, -6.0, 6.0), (-21.0, 21.0, -1.0, 61.0)
# The cuts the Skylark's shape is held to (the 90 % rule's per-part sections): part, axis, where, window (u0, u1, v0, v1), pixel,
# flags. A starboard part is cut on its own side; the port twin is its mirror image. The reference's spine plates, collar, dorsal
# fin and bells are open shells, read CLOSED (and the collar's front and the fin by OUTLINE); its body is open between z 41.3 and
# 42.3, where any cut fills whole rows, so the body's middle cut is at z 43.
SKYLARK_SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float, tuple[str, ...]], ...] = (
    ("nose", 2, 2.2, (-5.0, 5.0, -4.5, 3.5), 0.02, ()),
    *(("capsule", 2, z, _S_CAPSULE, 0.03, ()) for z in (5.0, 9.0, 13.0, 17.0, 21.0, 26.0)),
    *(("bridge", 2, z, (-2.2, 2.2, 3.0, 4.6), 0.02, ()) for z in (12.0, 15.0)),
    ("belly_fin", 2, 9.4, (2.0, 8.0, -5.5, -2.0), 0.02, ()),
    ("dumbbell", 2, 15.5, (4.2, 6.7, -1.7, 0.8), 0.02, ()),
    *(("tank", 2, z, (2.8, 8.1, -3.1, 2.2), 0.02, ()) for z in (22.0, 27.0, 32.0)),
    ("spine_vanes", 2, 20.7, (-2.0, 2.0, -3.8, 3.0), 0.02, ()),
    ("spine_plate", 2, 25.0, (0.6, 4.6, -1.0, 0.4), 0.02, (CLOSED,)),
    ("collar", 2, 31.0, (-3.6, 3.6, -4.0, 3.1), 0.02, (CLOSED, OUTLINE)),
    ("collar", 2, 34.0, (-3.6, 3.6, -4.0, 3.1), 0.02, ()),
    ("front_bar", 2, 33.3, (6.5, 8.3, -1.2, 0.1), 0.02, ()),
    *(("body", 2, z, _S_BODY, 0.04, ()) for z in (34.0, 38.0, 46.0, 50.0, 53.0)),
    ("body", 2, 43.0, _S_BODY, 0.04, (CLOSED,)),
    *(("intake", 2, z, (10.4, 15.7, -2.9, 2.4), 0.02, ()) for z in (36.5, 38.5)),
    *(("nacelle", 2, z, _S_NACELLE, 0.03, ()) for z in (41.0, 45.0, 49.0)),
    *(("bell", 2, z, _S_NACELLE, 0.03, (CLOSED,)) for z in (53.0, 55.0)),
    ("pods", 2, 41.9, (15.0, 17.2, -4.6, 3.5), 0.02, ()),
    *(("dorsal_fin", 2, z, (-1.6, 1.6, 1.2, 5.5), 0.02, (CLOSED, OUTLINE)) for z in (44.0, 48.0)),
    ("dorsal_fin", 2, 52.0, (-1.6, 1.6, 1.2, 5.5), 0.02, ()),
    ("aft_blocks", 2, 50.7, (1.4, 5.3, -1.6, 0.9), 0.02, ()),
    ("pylons", 2, 51.5, (14.7, 18.2, -1.2, 0.3), 0.02, ()),
    *(("claw_in", 2, z, (7.6, 10.5, -2.0, 1.2), 0.02, ()) for z in (53.0, 56.0)),
    *(("cone", 2, z, (-2.3, 2.3, -2.8, 1.9), 0.02, ()) for z in (54.5, 57.0, 58.8)),
    *(("claw_out", 2, z, (16.2, 20.6, -2.8, 1.9), 0.02, ()) for z in (52.0, 56.0, 59.0)),
    *(("profile", 0, x, _S_PROFILE, 0.05, (CLOSED,)) for x in (0.0, 5.4, 13.0)),
    *(("plan", 1, y, _S_PLAN, 0.05, ()) for y in (-2.5, 2.0)),
    ("plan", 1, -0.45, _S_PLAN, 0.05, (CLOSED,)),
)


def sample_hull(pieces: list[cv.Piece], ctx: BuildContext, spacing: float, suffix: tuple[str, ...] = ()) -> list[cv.Sampled]:
    """Every piece of the hull with its visible surface: hidden samples dropped, centre pieces symmetrised, right pieces mirrored,
    lone pieces as they stand."""
    return cv.sample_pieces(pieces, ctx, spacing, suffix, buried_margin=BURIED_MARGIN_M)


# --- hardpoints --------------------------------------------------------------------------------------------------------
def _r(v: Any) -> list[float]:
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def rcs_ports(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS (authored frame): the right side's nose vane, nacelle pods and outer pylon (``r_`` names, mirrored by the
    caller) and, on the centre line, the top and bottom nose vanes, the dorsal fin's crest and the keel aft."""
    ports = [
        ("r_vane", by_name["nose_r"].anchor("vane")),
        ("r_pod_up", by_name["pods_r"].anchor("tip_up")),
        ("r_pod_down", by_name["pods_r"].anchor("tip_down")),
        ("r_corner", by_name["pylons_r"].anchor("tip")),
        ("vane_top", by_name["nose"].anchor("vane_top")),
        ("vane_bottom", by_name["nose"].anchor("vane_bottom")),
        ("fin_top", by_name["dorsal_fin"].anchor("top")),
    ]
    out = [(name, a.position, a.direction) for name, a in ports]
    out.append(("keel", sp.on_skin((0.0, 20.0, KEEL_Z), (0.0, -1.0, 0.0)), np.array([0.0, -1.0, 0.0])))
    return out


def chunk_joints() -> dict[str, np.ndarray]:
    """Where each chunk breaks away (authored frame): the capsule where the collar meets the body, a nacelle along its seam with
    the body's flank, the body at the middle of the three."""
    nacelle = np.array([sp.NACELLE_AXIS[0] - 2.4, sp.NACELLE_AXIS[1], 45.5])
    joints = {
        "capsule": np.array([0.0, sp.CAPSULE_AXIS[1], sp.BODY_FRONT_Z]),
        "nacelle_r": nacelle,
        "nacelle_l": nacelle * np.array([-1.0, 1.0, 1.0]),
    }
    joints["body"] = np.mean(list(joints.values()), axis=0)
    return joints


def nav_lights(by_name: dict[str, Part], offset: np.ndarray, length: float) -> dict[str, Any]:
    """Running lights: red and green just outboard of the nacelles' flanks, white on the dorsal fin's crest with a lamp
    standing over it, the cabin glow in the bridge."""
    ax, ay = sp.NACELLE_AXIS
    side = sp.on_skin((ax, ay, NAV_SIDE_Z), (1.0, 0.0, 0.0)) + np.array([NAV_CLEARANCE_M, 0.0, 0.0])
    crest = by_name["dorsal_fin"].anchor("top").position
    top = crest + np.array([0.0, NAV_CLEARANCE_M, 0.0])
    return {
        "port": _r(side * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": _r(side - offset),
        "top": _r(top - offset),
        "top_lamp": _r(crest + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0]) - offset),
        "top_lamp_range_m": round(NAV_LAMP_RANGE_SHARE * length, 2),
        "cabin": _r(by_name["bridge"].anchor("eye").position - offset),
        "cabin_range_m": round(NAV_CABIN_RANGE_SHARE * length, 2),
    }


def hardpoints(everything: list[cv.Piece], chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document in the centred frame (authored positions minus ``offset``); ``chunks`` are the
    ``write_chunks`` entries."""
    parts = [p.part for p in everything]
    by_name = {p.name: p for p in parts}
    lo, hi = Mesh.concatenate(p.mesh for p in parts).bounds()
    length = float(hi[2] - lo[2])
    # On the thrust line (the nacelles' axis), so main thrust makes no pitch torque.
    com = np.array([0.0, sp.NACELLE_AXIS[1], float(mass_centroid(parts)[2])])
    inertia = np.zeros(3)
    for part in parts:
        d = part.area_centroid() - com
        inertia += part.mass_kg * np.array([d[1] ** 2 + d[2] ** 2, d[0] ** 2 + d[2] ** 2, d[0] ** 2 + d[1] ** 2])

    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        nacelle = by_name[f"nacelle_{name}"]
        main, retro = nacelle.anchor("main"), nacelle.anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": _r(nacelle.anchor("centre").position - offset),
            "main": {"position": _r(main.position - offset), "exhaust": _r(main.direction), "radius": sp.NACELLE_EXIT_R},
            "retro": {"position": _r(retro.position - offset), "exhaust": _r(retro.direction), "radius": sp.NACELLE_INTAKE_R},
        })  # fmt: skip

    rcs = []
    flip = np.array([-1.0, 1.0, 1.0])
    for name, position, exhaust in rcs_ports(by_name):
        twins = [(name, position, exhaust)]
        if name.startswith("r_"):
            twins.append(("l_" + name[2:], position * flip, exhaust * flip))
        for n, p, e in twins:
            rcs.append({"name": n, "pod": "l" if p[0] < -1e-6 else "r", "position": _r(p - offset), "exhaust": _r(e),
                        "tags": pilot_tags(p, e, com)})  # fmt: skip

    # A round bell on each nacelle, and the small bore in the tail's middle, which burns with both.
    mouths = [mouth(s, by_name[f"nacelle_{s}"].anchor("main").position - offset, (sp.NACELLE_EXIT_R, sp.NACELLE_EXIT_R), (s,)) for s in BOTH]
    mouths.append(mouth("middle", np.array([*sp.CAPSULE_AXIS, sp.CONE_EXIT_Z]) - offset, (sp.CONE_MOUTH_R, sp.CONE_MOUTH_R), BOTH))

    collision = []
    for part in parts:
        for shape in part.collision:
            collision.append({**shape.to_json(offset=offset, digits=JSON_DIGITS), "name": f"{part.name}_{shape.name}" if shape.name else part.name})

    mount = by_name["body"].anchor("turret")
    turrets = [{"name": "dorsal", "position": _r(mount.position - offset), "up": _r(mount.direction), "arc_deg": TURRET_ARC_DEG,
                "barrel_m": round(TURRET.barrel_m, JSON_DIGITS)}]  # fmt: skip
    joints = chunk_joints()
    eye = by_name["bridge"].anchor("eye").position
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
        "cockpit_camera": {"position": _r(eye - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": _r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": [],
        "pods": pods,
        "rcs": rcs,
        "mouths": mouths,
        "collision": collision,
        "nav_lights": nav_lights(by_name, offset, length),
        "turrets": turrets,
        "chunks": [{**c, "joint": _r(joints[c["name"]] - offset)} for c in chunks],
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
    style = STYLE
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    pieces = sp.assemble(style)
    everything = cv.with_twins(pieces)
    sampled = sample_hull(pieces, ctx, spacing)
    offset = cv.centroid(sampled)
    parts = [replace(p, mesh=sp.drawn(p.mesh)) for p in cv.hull_parts(sampled, offset)]
    hull = cv.write_hull(out_dir, ASSET_ID, parts, CHUNK_ORDER, style, ctx, comments)
    files: list[Path] = list(hull.files)

    turret_files, turret_entry = write_turret(out_dir, ASSET_ID, TURRET, style, ctx, comments)
    files += turret_files

    hp = hardpoints(everything, hull.chunks, offset)
    hp["nav_lights"]["cabin_color"] = list(skylark_bridge.CABIN_LAMP)
    files += cv.write_cabin(out_dir, hp, *skylark_bridge.cabin(np.array(hp["cockpit_camera"]["position"])), comments)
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
    files += cv.add_far_mesh(ctx, manifest, FAR_CLASS)  # 23 k triangles in the importer's levels all the way out to a dot
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())

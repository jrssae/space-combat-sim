"""``narn_transport``: the Narn freighter (M5-T14, D59; rebuilt from its reference in M10-T97; docs/assets-civilian.md and
docs/design-references.md, "Narn transport").

Composition only: the measured parts from ``parts/narn_transport.py`` with the ``narn`` style, and every output (the textured
mesh, fallback mesh, hardpoints, chunks, the turret model) derived from the placed parts so they agree by construction.

Layout (authored Godot frame, metres, before re-centring; -Z is forward, the prong tips at z = 0, the box's aft face at
z = 70, y = 0 the reference's box centre, the crescent's centre plane within 3 cm):

* a flat crescent 46 m across, 7.8 m thick on the centre line and thinning to a beveled edge at the rim, two thinner
  prongs reaching forward round a notch, a red band on each half's top;
* the cockpit in the notch (z 2.8 to 15.8) with the glass canopy hood on its top and a raised block behind it; the dorsal
  block on the crescent and the bar running aft from it, two plates beside the bar's end;
* two upright fins at x +-17.1 and, inboard of them, the flank towers with three bent vanes in front, a slotted crown
  (the turret mounts) and the main nozzles on their aft faces, on a thrust line 5 m above the centre plane;
* the light grey cargo box (25.7 x 14 m, z 31.2 to 70) with a wedge front, the aft lower edge cut back, a green panel and
  hazard checkers on each side and two sunk vent grilles on top.

Every part belongs to a group (``CHUNK_ORDER``); the hull is one textured mesh (``core/civilian.py``; Godot's importer
builds its levels of detail) and each group a cut of it, the break-up chunks. The body origin is the visible surface's
centroid, exactly on the centre plane: right-hand parts are mirrored, centre parts symmetrised, surface buried inside
another part left out. The turret (D61) is its own small textured mesh.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.sampling import SurfaceSamples
from ..parts import Part, layouts, mass_centroid, total_mass
from ..parts import narn_frazi_cockpit, narn_transport_cockpit
from ..parts import narn_transport as nt
from ..parts.cabin_kit import cleared
from ..parts.narn import NarnTurretSpec, narn_turret
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.narn import NARN
from ..styles.narn_frazi import FRAZI

ASSET_ID = "narn_transport"
GENERATOR_VERSION = 4  # 2: textured meshes (M5-T27); 3: rebuilt from the reference's measured shells (M10-T97); 4: braking nozzles
OBJ_NAME = f"{ASSET_ID}.obj"
HARDPOINTS_NAME = "hardpoints.json"

DEFAULT_SPACING_M = 0.31  # the surface samples' spacing: the body origin and the chunks' offsets
CHUNK_ORDER = ("cockpit", "wing_l", "wing_r", "box")

# The turret (D61): its own panel size and seam (the hull's 2.4 m plates are about its size); arc and barrel length from
# docs/assets-civilian.md.
TURRET_STEM = f"{ASSET_ID}_turret"
TURRET_PANEL_M = (0.65, 0.06)
TURRET_ARC_DEG = 220.0  # the tower tops: a hemisphere and then some, to fire down past the crescent's edge
TURRET = NarnTurretSpec()

JSON_DIGITS = 5
CHASE_ANCHOR_SHARE = (0.3, 1.2)  # above and behind the centroid, in lengths
NAV_LIGHT_CLEARANCE_M = 0.15
NAV_SIDE_Z = 27.0  # the crescent's widest point
NAV_TOP_Z = 50.0  # the white light on the box's top, the highest point on the centre line
NAV_LAMP_HEIGHT_M = 7.0
NAV_LAMP_RANGE_SHARE = 0.3
NAV_CABIN_RANGE_SHARE = 0.05
PLATE_LAYOUT = "dorsal"  # the plates beside the bar's end wear the dorsal block's plating
NARN_LAYOUTS = layouts.narn()


# The cuts the hull's shape is held to against the reference (M10-T97; ``tools/refview/sections.py``): (part, axis, value, window
# (u0, u1, v0, v1), pixel m), through every part seen up close. The reference is scored as built, each centre shell on the centre
# plane and each mirrored pair at the mean of its two (``tools/refview/narn_transport_measure.py``, ``symmetrised``).
SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float], ...] = (
    *(("prong", 2, z, (9.5, 23.5, -2.5, 2.0), 0.03) for z in (1.0, 3.0, 5.0, 8.0, 12.0, 14.5)),
    *(("crescent", 2, z, (-23.5, 23.5, -4.5, 4.2), 0.05) for z in (16.0, 21.0, 27.0, 33.0, 39.0, 45.0, 50.0)),
    *(("crescent_profile", 0, x, (-0.5, 52.0, -4.5, 4.2), 0.05) for x in (0.0, 5.0, 11.0, 14.0, 18.0, 21.0)),
    ("crescent_plan", 1, -0.15, (-23.5, 23.5, -0.5, 52.0), 0.05),
    *(("crescent_plan", 1, y, (-23.5, 23.5, -0.5, 52.0), 0.05) for y in (1.5, -2.0)),
    *(("cockpit", 2, z, (-9.0, 9.0, -3.2, 2.4), 0.02) for z in (3.5, 5.0, 7.0, 9.0, 11.0, 13.0, 15.0)),
    *(("cockpit_profile", 0, x, (2.5, 16.2, -3.2, 2.4), 0.02) for x in (0.0, 2.0, 4.0, 6.0, 7.8)),
    *(("canopy", 2, z, (-6.5, 6.5, -0.5, 2.2), 0.01) for z in (7.0, 9.0, 11.0, 12.5)),
    *(("canopy_plan", 1, y, (-6.5, 6.5, 5.8, 13.6), 0.01) for y in (0.3, 1.03, 1.4)),
    *(("dorsal", 2, z, (-4.0, 4.0, 2.0, 5.2), 0.02) for z in (21.0, 23.4, 26.0)),
    *(("dorsal_profile", 0, x, (19.8, 27.0, 2.0, 5.2), 0.02) for x in (0.0, 2.5)),
    *(("bar", 2, z, (-3.2, 3.2, 2.3, 4.8), 0.01) for z in (28.0, 32.0, 34.5)),
    ("plate", 1, 4.36, (0.0, 3.2, 30.5, 35.5), 0.01),
    *(("fin", 2, z, (16.5, 17.6, -9.0, 8.5), 0.01) for z in (29.0, 31.0, 34.0, 38.0, 41.0, 43.0)),
    *(("fin_profile", 0, x, (28.0, 44.5, -9.0, 8.5), 0.03) for x in (16.9, 17.06, 17.25)),
    *(("tower", 2, z, (12.8, 17.2, 0.5, 9.3), 0.02) for z in (36.0, 38.0, 40.0, 41.7, 43.5)),
    *(("tower_profile", 0, x, (33.5, 44.5, 0.5, 9.3), 0.02) for x in (13.5, 14.4, 15.3, 16.5)),
    *(("crown", 1, y, (13.8, 16.0, 40.0, 43.5), 0.01) for y in (8.2, 8.8)),
    *(("vane_profile", 0, x, (33.5, 40.0, 0.5, 6.5), 0.01) for x in (14.11, 15.06, 16.01)),
    *(("vane_plan", 1, y, (13.5, 16.6, 33.5, 40.0), 0.01) for y in (2.0, 4.0, 5.5, 6.0)),
    *(("vane", 2, z, (13.5, 16.6, 0.5, 6.5), 0.01) for z in (35.0, 36.5, 38.0)),
    *(("box", 2, z, (-13.3, 13.3, -9.5, 5.5), 0.05) for z in (32.0, 34.0, 40.0, 50.0, 60.0, 67.0, 69.5)),
    *(("box_profile", 0, x, (30.5, 70.5, -9.5, 5.5), 0.05) for x in (0.0, 6.0, 12.5)),
    *(("grilles", 1, y, (-12.0, 12.0, 61.5, 68.8), 0.02) for y in (4.8, 4.95)),
    *(("grille", 2, z, (6.0, 12.0, 4.0, 5.3), 0.01) for z in (63.0, 66.0)),
)


@dataclass
class Placed:
    """A placed part with its visible surface samples (``None`` for meshes that are not sampled)."""

    part: Part
    samples: SurfaceSamples | None
    spacing: float = 0.0
    hull: bool = True

    def translated(self, offset: np.ndarray) -> Placed:
        return Placed(self.part.translated(offset), None if self.samples is None else self.samples.translated(offset), self.spacing, self.hull)


def _dressed(piece: cv.Piece) -> cv.Piece:
    """A piece with its plating layout (T14's, by part name) and its drawn mesh: the hidden faces are left out."""
    name = PLATE_LAYOUT if piece.name == "plate_r" else piece.name
    part = replace(piece.part, mesh=nt.drawn(piece.part.mesh), seams=NARN_LAYOUTS[name])
    return cv.Piece(part, piece.solid, piece.side, piece.fine)


def pieces(style: Style = NARN, full: bool = False) -> list[cv.Piece]:
    """Every centre piece and the starboard of each pair, as measured (hidden faces kept: every shell closed)."""
    return nt.assemble(style, full)


def build_parts(style: Style, ctx: BuildContext, spacing: float, stream_suffix: tuple[str, ...] = ()) -> list[Placed]:
    """Every part in the authored frame with its visible surface sampled; right-hand pieces mirrored to the left.
    ``stream_suffix`` keeps another build's random draws apart."""
    sampled = cv.sample_pieces([_dressed(p) for p in pieces(style)], ctx, spacing, stream_suffix)
    return [Placed(s.piece.part, s.samples, s.spacing) for s in sampled]


# --- centring -------------------------------------------------------------------------------------------------------
def centre(placed: list[Placed]) -> tuple[list[Placed], np.ndarray]:
    """Moves the visible surface's centroid to the origin. x is zero by symmetry; the offset (Godot frame) is the authored
    position of the new origin (``manifest.centroid_offset``)."""
    sampled = [p.samples for p in placed if p.samples is not None]
    total = sum(len(s) for s in sampled)
    mean = sum(s.positions.sum(axis=0) for s in sampled) / total
    offset = np.array([0.0, float(mean[1]), float(mean[2])])
    return [p.translated(-offset) for p in placed], offset


def paint_name(name: str) -> str:
    """Twins share their panel phase: a left part paints as its right one."""
    return name[:-2] + "_r" if name.endswith("_l") else name


def hull_parts(placed: list[Placed]) -> list[cv.HullPart]:
    """The (centred) hull parts as the textured mesh takes them; the cockpit block, which the bridge fills, is left out of the cockpit view."""
    return [
        cv.HullPart(p.part.name, p.part.group, cleared(p.part.mesh) if p.part.name == "cockpit" else p.part.mesh, p.samples.positions if p.samples is not None else np.zeros((0, 3)),
                    paint_name(p.part.name), seams=p.part.seams)
        for p in placed if p.hull
    ]  # fmt: skip


# --- hardpoints --------------------------------------------------------------------------------------------------------
def _r(v: Any) -> list[float]:
    return [round(float(x), JSON_DIGITS) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def _port(at: tuple[float, float, float], way: tuple[float, float, float]) -> np.ndarray:
    """A port on the skin: the outermost face on the line through ``at`` along ``way``."""
    return nt.on_skin(at, way)


def rcs_ports() -> list[tuple[str, np.ndarray, tuple[float, float, float]]]:
    """Cosmetic RCS ports of the right side (authored frame), each on the skin: the prong tip forward and outboard, the fin
    tips up and down, the box's aft corner up, outboard and down."""
    fin_lo, fin_hi = nt.box_of_entry("fin")
    box_lo, box_hi = nt.box_of_entry("box")
    fin_x = 0.5 * float(fin_lo[0] + fin_hi[0])
    corner_x = float(box_hi[0]) - 1.4
    return [
        ("prong_fwd", _port((11.5, -0.15, -5.0), (0.0, 0.0, -1.0)), (0.0, 0.0, -1.0)),
        ("prong_out", _port((40.0, -0.15, 2.0), (1.0, 0.0, 0.0)), (1.0, 0.0, 0.0)),
        ("fin_up", _port((fin_x, 20.0, 33.0), (0.0, 1.0, 0.0)), (0.0, 1.0, 0.0)),
        ("fin_down", _port((fin_x, -20.0, 33.0), (0.0, -1.0, 0.0)), (0.0, -1.0, 0.0)),
        ("box_aft_up", _port((corner_x, 20.0, 68.8), (0.0, 1.0, 0.0)), (0.0, 1.0, 0.0)),
        ("box_aft_out", _port((40.0, 2.0, 69.5), (1.0, 0.0, 0.0)), (1.0, 0.0, 0.0)),
        ("box_aft_down", _port((corner_x, -20.0, 65.6), (0.0, -1.0, 0.0)), (0.0, -1.0, 0.0)),
    ]


def chunk_joints(offset: np.ndarray) -> dict[str, list[float]]:
    """Where each chunk detaches: a wing along its seam with the crescent's centre, the box where it hangs under the
    centre, the cockpit chunk (the crescent's centre) at the middle of the three."""
    crescent_end = float(nt.box_of_entry("crescent")[1][2])
    box_front = float(nt.box_of_entry("box")[0][2])
    wing = np.array([nt.SEAM_X, 0.0, 0.5 * (nt.NOTCH_BACK_Z + nt.WING_END_Z)])
    joints = {"wing_r": wing, "wing_l": wing * np.array([-1.0, 1.0, 1.0]), "box": np.array([0.0, 0.0, 0.5 * (box_front + crescent_end)])}
    joints["cockpit"] = np.mean(list(joints.values()), axis=0)
    return {name: _r(point - offset) for name, point in joints.items()}


def nav_lights(offset: np.ndarray, length: float) -> dict[str, Any]:
    """Running lights: red and green just past the crescent's widest points, white on the box's top, a lamp standing over it,
    the cabin glow at the eye."""
    side = nt.on_skin((40.0, -0.15, NAV_SIDE_Z), (1.0, 0.0, 0.0)) + np.array([NAV_LIGHT_CLEARANCE_M, 0.0, 0.0])
    top = nt.on_skin((0.0, 20.0, NAV_TOP_Z), (0.0, 1.0, 0.0))
    return {
        "port": _r(side * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": _r(side - offset),
        "top": _r(top + np.array([0.0, NAV_LIGHT_CLEARANCE_M, 0.0]) - offset),
        "top_lamp": _r(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0]) - offset),
        "top_lamp_range_m": round(NAV_LAMP_RANGE_SHARE * length, 2),
        "cabin": _r(np.array(nt.EYE) - offset),
        "cabin_range_m": round(NAV_CABIN_RANGE_SHARE * length, 2),
    }


def hardpoints(placed: list[Placed], chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed (already centred) parts; ``chunks`` are the
    ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    hull_parts_ = [p.part for p in placed if p.hull]
    lo, hi = Mesh.concatenate(p.mesh for p in hull_parts_).bounds()
    length = float(hi[2] - lo[2])

    thrust_y = nt.THRUST[1] - float(offset[1])
    com = np.array([0.0, thrust_y, float(mass_centroid(hull_parts_)[2])])  # on the thrust line: main thrust makes no pitch torque
    inertia = np.zeros(3)
    for part in hull_parts_:
        d = part.area_centroid() - com
        inertia += part.mass_kg * np.array([d[1] ** 2 + d[2] ** 2, d[0] ** 2 + d[2] ** 2, d[0] ** 2 + d[1] ** 2])

    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        tower = by_name[f"tower_{name}"]
        main = tower.anchor("main")
        pods.append({
            "name": name,
            "side": side,
            "center": _r(tower.anchor("centre").position),
            "main": {"position": _r(main.position), "exhaust": _r(main.direction), "radius": nt.NOZZLE.exit_r},
            "retro": nt.BRAKE.hardpoint(-1.0 if name == "l" else 1.0, offset),
        })  # fmt: skip

    rcs = []
    for prefix, flip in (("r", 1.0), ("l", -1.0)):
        for name, position, exhaust in rcs_ports():
            p = np.asarray(position) * np.array([flip, 1.0, 1.0]) - offset
            e = np.array(exhaust) * np.array([flip, 1.0, 1.0])
            rcs.append({"name": f"{prefix}_{name}", "pod": prefix, "position": _r(p), "exhaust": _r(e), "tags": pilot_tags(p, e, com)})

    collision = []
    for part in hull_parts_:
        for shape in part.collision:
            collision.append({**shape.to_json(digits=JSON_DIGITS), "name": f"{part.name}_{shape.name}" if shape.name else part.name})

    turrets = []
    for name, side in (("tower_l", "l"), ("tower_r", "r")):
        mount = by_name[f"tower_{side}"].anchor("turret")
        turrets.append({"name": name, "position": _r(mount.position), "up": _r(mount.direction), "arc_deg": TURRET_ARC_DEG,
                        "barrel_m": TURRET.barrel_m})  # fmt: skip

    joints = chunk_joints(offset)
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(length, 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(total_mass(hull_parts_), 1),
        "inertia_estimate_kg_m2": _r(inertia),
        "center_of_mass": _r(com),
        "cockpit_camera": {"position": _r(np.array(nt.EYE) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": _r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": [],
        "pods": pods,
        "rcs": rcs,
        "collision": collision,
        "nav_lights": nav_lights(offset, length),
        "turrets": turrets,
        "chunks": [{**c, "joint": joints[c["name"]]} for c in chunks],
    }


def bridge(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge round the pilot's eye (body frame), looking out through the canopy hood: its mesh, its light, its screens."""
    mesh, light = narn_frazi_cockpit.lit(narn_transport_cockpit.interior(eye, FRAZI), eye, edge_m=narn_transport_cockpit.LIGHT_EDGE_M)
    return mesh, light, narn_transport_cockpit.screens(eye)


# --- build -------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship and its turret into ``ctx.out_dir``.

    Options: ``spacing`` (m, default 0.31; the surface samples' spacing), ``atlas_px`` (the hull's atlas, default 2 048),
    ``model_atlas_px`` (the turret's, default 1 024), ``occlusion`` (default off).
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    style = NARN
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)

    placed, offset = centre(build_parts(style, ctx, spacing))
    nozzles = nt.BRAKE.hull_parts(style, nt.placing("tower")[1], offset)
    hull = cv.write_hull(out_dir, ASSET_ID, hull_parts(placed) + nozzles, CHUNK_ORDER, style, ctx, comments, backs=True)
    files: list[Path] = list(hull.files)

    turret_part = narn_turret(TURRET, style)
    fine = replace(style, panel_size_m=TURRET_PANEL_M[0], panel_line_width_m=TURRET_PANEL_M[1])
    turret_files, section = cv.write_model(out_dir, TURRET_STEM, [(turret_part.name, turret_part.mesh)], fine, ctx, comments + ("turret",))
    files += turret_files
    turret_entry = cv.turret_entry(TURRET_STEM, turret_part, TURRET.barrel_m, section)

    hp = hardpoints(placed, hull.chunks, offset)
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

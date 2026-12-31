"""``brakiri_bokmai``: the Brakiri Bokmai transport, 80 m, with removable cargo pods (M5-T22, D59, Q17, Q22; rebuilt in M10-T97;
docs/assets-civilian.md and docs/design-references.md, "Brakiri Bokmai transport").

Composition only: the measured pieces of ``parts/brakiri.py`` in the ``brakiri`` style (the Avioki's look, Q128), through the
shared civilian pipeline (``core/civilian.py``), every output derived from the placed pieces so they agree by construction.

A **cruiser** by the class budgets (docs/assets-capital.md, "Class budgets"; the Panama's class at 80 m of frame this size), counted
whole: the hull and three pods inside its triangles, the hull's, pod's and turret's texture sets with the detail tile inside its
memory, each low set a mip level down.

Layout (authored frame, metres, before re-centring; -Z is forward, the prow at z = 0, x and y centred on the reference model's
box): the tall bow blade (its flank insets carry the two turrets, Q22), the dorsal spine to the fork, the fork struts and posts,
the lower arms from the keel, and at the stern the necks, nacelles with their cups and engine domes, and the tall fins. The
spindle runs from the bow to its open aft end between the joints; up to three pods ride on it.

The hull is written without its pods, as one textured mesh cut into its chunks. The pod is one textured model
(``<id>_pod.glb`` and ``<id>_pod.obj``) whose origin is its mount; ``hardpoints.json`` names the three mounts in
``cargo_pods[]``, innermost first, each with the spindle's open end it slides off by (Q131 item 5), and the manifest's ``pod``
entry has its mesh, collision and mass. A destroyed Bokmai sheds each mounted pod whole, apart from its chunks.
"""

from __future__ import annotations

import json
import math
from dataclasses import replace
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.budgets import DETAIL_PX, LOW_SHRINK, low_set_mb, texture_mb
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.textures import Marking
from ..parts import brakiri as bp
from ..parts import brakiri_bokmai_cockpit as cockpit
from ..parts import brakiri_bokmai_windows as windows
from ..parts import layouts, mass_centroid, total_mass
from ..parts.cabin_kit import cleared
from ..parts.mouths import mouth
from ..parts.propulsion import pilot_tags
from ..styles.brakiri import BRAKIRI, BRAKIRI_POD, WINDOW_SRGB, YELLOW_SRGB, _lin

ASSET_ID = "brakiri_bokmai"
GENERATOR_VERSION = 4  # 2: textured meshes (M5-T27); 3: measured off the reference, the Avioki's look (M10-T97); 4: the cups its plumes leave
OBJ_NAME = f"{ASSET_ID}.obj"
HARDPOINTS_NAME = "hardpoints.json"
SHIP_CLASS = "cruiser"
ATLAS_PX = 3840  # a cruiser's 4 096 less a sixteenth each way, so the pod's and turret's sets fit the class's memory beside it
POD_ATLAS_PX = 1024  # the pod's model atlas: about 7 cm a texel
TURRET_ATLAS_PX = 512  # the turret is small: about a centimetre a texel even so

DEFAULT_SPACING_M = 0.30  # the surface samples' spacing: the body origin and the chunks' offsets
CHUNK_ORDER = ("bow", "arm_l", "arm_r", "engine_l", "engine_r")

POD_STEM = f"{ASSET_ID}_pod"
# Name, mount z on the spindle's axis: innermost first, so a part load fills the spindle from the bow and the pods come off
# outermost first (first in, last out, Q131 item 5).
POD_MOUNTS = (("pod_fwd", 24.63), ("pod_mid", 39.07), ("pod_aft", 53.57))
SPINDLE_CLEAR_M = 1.0  # a pod is off the spindle once its front face is this far past the open end

TURRET_STEM = f"{ASSET_ID}_turret"
TURRET_PANEL_M = (0.65, 0.06)  # the turret's own panel size and seam
TURRET_ARC_DEG = 200.0  # a hemisphere plus 10 degrees below the mount's base (outboard on the bow's flank, Q22)
TURRET = bp.BrakiriTurretSpec()

BURIED_MARGIN_M = 0.03
IN_BRIDGE = ("bow", "crown", "inset_r")  # the pieces round the bridge
CHASE_ANCHOR_SHARE = (0.3, 1.2)
NAV_CLEARANCE_M = 0.15
NAV_SIDE_Z = 40.0  # the arms' outer faces at mid-length
NAV_LAMP_HEIGHT_M = 6.2
NAV_LAMP_Z = 40.0
NAV_LAMP_RANGE_SHARE = 0.3
NAV_CABIN_RANGE_SHARE = 0.05

# The Avioki's markings (Q130 item 4): its lit windows are dots, alone or in pairs, in a few irregular groups at fixed places, one side here,
# the other there, never mirrored (the maintainer, 2026-12-04, from the show's stills): a big scatter on the hoop's front, a smaller
# one at its root, a broken dotted line along the spine, a few round the fork, a scatter up one upper fin and a long one down the
# opposite lower fin. The Bokmai's are at the same places on its own parts (the bow for the hoop). Each group: the part, the spot
# it is aimed at (authored frame), the side it is on, how its lights lie (``scatter``, ``line`` along z, ``column`` along y), how
# many, its spread (along, across, m) and a seed.
WINDOW_GROUPS = (
    ("bow", (2.2, 8.4, 5.5), (1.0, 0.0, 0.0), "scatter", 28, (6.6, 3.4), 1),  # the hoop's front: the big one
    ("bow", (-1.6, 4.2, 12.4), (-1.0, 0.0, 0.0), "scatter", 14, (4.2, 2.6), 2),  # the hoop's root, the other side
    ("spine", (-2.65, 12.15, 30.0), (-1.0, 0.6, 0.0), "line", 14, (11.0, 0.5), 3),  # the dotted line along the spine
    ("strut_r", (5.9, 11.9, 52.0), (0.0, 1.0, 0.0), "scatter", 8, (3.4, 1.4), 4),  # round the fork
    ("fin_top_r", (13.5, 8.8, 74.0), (1.0, 0.0, 0.0), "column", 10, (7.0, 1.2), 5),  # up one upper fin
    ("fin_bot_l", (-13.7, -6.7, 73.8), (-1.0, 0.0, 0.0), "column", 14, (10.5, 1.0), 6),  # down the opposite lower fin
    ("fin_top_l", (-12.35, 11.0, 73.0), (1.0, 0.0, 0.0), "scatter", 5, (2.4, 1.4), 7),  # a few on the other upper fin's inner face
    ("arm_l", (-12.2, 0.7, 44.0), (0.0, 1.0, 0.0), "line", 6, (4.0, 0.0), 8),  # and a short line on the port arm
)
WINDOW_LIGHT_M = 0.25  # each window's side
WINDOW_PAIR_M = 0.45  # a pair's two lights, centre to centre, side by side along the group
WINDOW_GAP_M = 0.75  # no light nearer than this to one of another single or pair
WINDOW_STRENGTH = 2.0
FIN_BANDS = ((1.4, 0.55), (2.45, 0.55))  # each band: from the tip (m) to its middle, its width


# --- the skin's measures ---------------------------------------------------------------------------------------------------
def _ring_at(name: str, axis: int, level: float) -> np.ndarray:
    rings = bp.rings_of(name, True)
    return min(rings, key=lambda r: abs(float(r[0, axis]) - level))


def skin_x(name: str, axis: int, level: float, along: int, at: float, width: float = 0.6) -> float:
    """The outermost x of a part's skin on its measured ring nearest ``level`` (on ``axis``), near ``at`` along ``along``."""
    ring = _ring_at(name, axis, level)
    near = ring[np.abs(ring[:, along] - at) < width]
    return float((near if len(near) else ring)[:, 0].max())


# --- hardpoints --------------------------------------------------------------------------------------------------------
def rcs_ports(by_name: dict[str, Any]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS (authored frame): the right fins' tips, the bow's right flank low down and the right nacelle's
    outboard flank (``r_`` names, mirrored by the caller), and the prow on the centre line."""
    top, bottom = by_name["fin_top_r"].anchor("tip"), by_name["fin_bot_r"].anchor("tip")
    prow = by_name["bow"].anchor("prow")
    flank_y, flank_z = 4.0, 7.0
    flank = np.array([skin_x("bow", 1, flank_y, 2, flank_z) + 0.05, flank_y, flank_z])
    nacelle = np.array([skin_x("engine", 2, 74.0, 1, bp.AXIS[1]) + 0.05, bp.AXIS[1], 74.0])
    return [
        ("r_fin_top", top.position + 0.05 * top.direction, top.direction),
        ("r_fin_bot", bottom.position + 0.05 * bottom.direction, bottom.direction),
        ("r_bow", flank, np.array([1.0, 0.0, 0.0])),
        ("r_nacelle", nacelle, np.array([1.0, 0.0, 0.0])),
        ("prow", prow.position, prow.direction),
    ]


def chunk_joints() -> dict[str, np.ndarray]:
    """Where each chunk breaks away (authored frame): an arm at its root on the keel, an engine where its strut leaves
    the spine, the bow where the spine leaves the crown (on the structure, not in a pod's space)."""
    arm = bp.rings_of("arm", True)[3].mean(axis=0)
    engine = np.array([3.0, 11.0, 48.0])
    flip = np.array([-1.0, 1.0, 1.0])
    return {"bow": np.array([0.0, 11.0, 15.0]), "arm_r": arm, "arm_l": arm * flip, "engine_r": engine, "engine_l": engine * flip}


def nav_lights(by_name: dict[str, Any], offset: np.ndarray, length: float) -> dict[str, Any]:
    """Running lights: red and green on the arms' outer faces at mid-length, white on the spine's crown with a lamp over
    the pods, the cabin glow in the bow."""
    ring = min(bp.rings_of("arm", True), key=lambda r: abs(float(r.mean(axis=0)[2]) - NAV_SIDE_Z))
    out = ring[np.argmax(ring[:, 0])]
    arm = np.array([out[0] + NAV_CLEARANCE_M, ring.mean(axis=0)[1], ring.mean(axis=0)[2]])
    top = np.array(by_name["spine"].anchor("top").position) + np.array([0.0, NAV_CLEARANCE_M, 0.0])
    spine_top = float(_ring_at("spine", 2, NAV_LAMP_Z)[:, 1].max())
    lamp = np.array([0.0, spine_top + NAV_LAMP_HEIGHT_M, NAV_LAMP_Z])
    return {
        "port": cv.r(arm * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": cv.r(arm - offset),
        "top": cv.r(top - offset),
        "top_lamp": cv.r(lamp - offset),
        "top_lamp_range_m": round(NAV_LAMP_RANGE_SHARE * length, 2),
        "cabin": cv.r(np.array(bp.EYE) - offset),
        "cabin_range_m": round(NAV_CABIN_RANGE_SHARE * length, 2),
    }


def cargo_mounts(offset: np.ndarray) -> list[dict[str, Any]]:
    """The three pod mounts (body frame), innermost first, each with where its pod is clear of the spindle's open aft end:
    a pod comes off sliding aft along the spindle's axis, so only the outermost one aboard can go (Q131 item 5)."""
    y, _, _, z_end = bp.SPINDLE
    half = 0.5 * bp.pod_size()[2]
    return [{"name": name, "position": cv.r(np.array([0.0, y, z]) - offset), "up": [0.0, 1.0, 0.0], "forward": [0.0, 0.0, -1.0],
             "slide": [0.0, 0.0, 1.0], "slide_m": round(z_end + SPINDLE_CLEAR_M + half - z, 3)} for name, z in POD_MOUNTS]  # fmt: skip


def hardpoints(pieces: list[cv.Piece], chunks: list[dict[str, Any]], offset: np.ndarray) -> dict[str, Any]:
    """The hardpoints document in the body frame (authored positions minus ``offset``); ``chunks`` are the
    ``write_chunks`` entries. Mass, centre of mass and inertia are the hull's without pods; each pod's mass is
    in the manifest's ``pod`` entry."""
    parts = [p.part for p in cv.with_twins(pieces)]
    by_name = {p.name: p for p in parts}
    lo, hi = Mesh.concatenate(p.mesh for p in parts).bounds()
    length = float(hi[2] - lo[2])
    axis_y = bp.AXIS[1]
    com = np.array([0.0, axis_y, float(mass_centroid(parts)[2])])  # on the thrust line (the nacelles' axis)

    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        nacelle = by_name[f"nacelle_{name}"]
        main, retro = nacelle.anchor("main"), nacelle.anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": cv.r(nacelle.anchor("centre").position - offset),
            "main": {"position": cv.r(main.position - offset), "exhaust": cv.r(main.direction), "radius": 1.0},
            "retro": {"position": cv.r(retro.position - offset), "exhaust": cv.r(retro.direction), "radius": bp.RETRO_RADIUS_M},
        })  # fmt: skip

    rcs = []
    flip = np.array([-1.0, 1.0, 1.0])
    for name, position, exhaust in rcs_ports(by_name):
        twins = [(name, np.asarray(position), np.asarray(exhaust))]
        if name.startswith("r_"):
            twins.append(("l_" + name[2:], np.asarray(position) * flip, np.asarray(exhaust) * flip))
        for n, p, e in twins:
            pod = "l" if p[0] < -1e-6 else "r"
            rcs.append({"name": n, "pod": pod, "position": cv.r(p - offset), "exhaust": cv.r(e), "tags": pilot_tags(p, e, com)})

    turrets = []
    for name in ("inset_l", "inset_r"):
        seat = by_name[name].anchor("turret")
        turrets.append({"name": "flank_" + name[-1], "position": cv.r(seat.position - offset), "up": cv.r(seat.direction),
                        "arc_deg": TURRET_ARC_DEG, "barrel_m": TURRET.barrel_m})  # fmt: skip

    joints = chunk_joints()
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(length, 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": round(total_mass(parts), 1),
        "inertia_estimate_kg_m2": cv.r(cv.inertia_estimate(parts, com)),
        "center_of_mass": cv.r(com - offset),
        "cockpit_camera": {"position": cv.r(np.array(bp.EYE) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": cv.r((0.0, CHASE_ANCHOR_SHARE[0] * length, CHASE_ANCHOR_SHARE[1] * length))},
        "muzzles": [],
        "pods": pods,
        "mouths": [mouth(f"{pod}_cup", np.array(bp.CUP_MOUTH) * (flip, 1.0, 1.0) - offset, bp.CUP_MOUTH_HALF_M, (pod,))
                   for pod, flip in (("l", -1.0), ("r", 1.0))],
        "rcs": rcs,
        "collision": cv.collision_json(parts, offset),
        "nav_lights": nav_lights(by_name, offset, length),
        "turrets": turrets,
        "cargo_pods": cargo_mounts(offset),
        "chunks": [{**c, "joint": cv.r(joints[c["name"]] - offset)} for c in chunks],
    }


# --- the Bokmai against its reference (M10-T97) ----------------------------------------------------------------------------
REFERENCE = "Brakiri_Bokmai_transport_80m.STL"  # under references/ (gitignored)
REFERENCE_MAPPING = ("+x", "+z", "-y")
_POD_WINDOW = (-10.0, 10.0, -5.0, 8.5)
# The cuts the Bokmai's shape is held to: (part, axis, value, window (across, up), pixel, flags), as the shuttles'. Every part seen
# up close (Q18's rule for large assets): the bow blade, its crown and keel, the web into the arms, the arms, the spine, the fork
# struts and posts, the nacelles with their cups and domes, the fins and their panels, the flank insets, the spindle and the pods.
SECTION_PLANES: tuple[tuple[str, int, float, tuple[float, float, float, float], float, tuple[str, ...]], ...] = (
    *(("bow", 2, z, (-3.5, 3.5, -1.0, 14.0), 0.1, ()) for z in (1.0, 3.0, 5.0, 7.0, 9.0, 11.0, 13.0, 15.0)),
    *(("bow_plan", 1, y, (-3.5, 3.5, -0.5, 17.0), 0.1, ()) for y in (0.0, 2.0, 4.0, 6.0, 8.0, 10.0, 12.0)),
    *(("bow_profile", 0, x, (-0.5, 17.0, -1.5, 14.0), 0.1, ()) for x in (0.0, 1.0)),
    ("flank_inset", 0, 2.05, (-0.5, 17.0, -1.5, 14.0), 0.1, ()),
    ("flank_inset", 2, 6.5, (0.0, 3.5, 6.5, 10.5), 0.05, ()),
    *(("spine", 2, z, (-5.0, 5.0, 8.0, 14.0), 0.1, ()) for z in (14.0, 18.0, 22.0, 26.0, 30.0, 34.0, 38.0, 42.0, 46.0, 48.0)),
    *(("web", 0, x, (7.0, 18.0, -3.0, 2.0), 0.1, ()) for x in (1.05, 2.05, 3.05, 4.05, 5.05, 6.05, 7.05)),
    *(("web", 2, z, (-9.0, 9.0, -3.5, 2.0), 0.1, ()) for z in (10.0, 12.0, 14.0, 16.0)),
    *(("arm", 2, z, (10.5, 15.5, -3.5, 3.5), 0.1, ()) for z in (20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 55.0)),
    ("arm_profile", 0, 12.9, (18.0, 62.0, -3.0, 4.0), 0.1, ()),
    *(("strut", 2, z, (0.0, 14.5, 7.0, 13.5), 0.1, ()) for z in (48.0, 50.0, 52.0, 54.0, 56.0, 58.0, 60.0)),
    *(("post", 1, y, (11.0, 15.0, 58.0, 63.0), 0.1, ()) for y in (4.0, 6.0, 8.0, 10.0)),
    *(("nacelle", 2, z, (9.5, 17.0, -2.5, 7.0), 0.1, ()) for z in (60.0, 62.0, 64.0, 66.0, 68.0, 70.0, 72.0, 74.0, 76.0)),
    *(("cup_and_dome", 2, z, (9.5, 17.0, -2.5, 7.0), 0.05, ()) for z in (77.0, 78.0, 79.0)),
    ("nacelle_profile", 0, 13.16, (57.0, 80.5, -3.0, 7.0), 0.1, ()),
    ("nacelle_plan", 1, 2.09, (9.5, 17.0, 57.0, 80.5), 0.1, ()),
    *(("fin_top", 1, y, (11.0, 15.0, 68.0, 80.5), 0.05, ()) for y in (7.0, 8.0, 10.0, 12.0, 14.0)),  # not 6: the nacelle's top
    *(("fin_bot", 1, y, (11.0, 15.0, 68.0, 80.5), 0.05, ()) for y in (-2.0, -5.0, -8.0, -11.0, -14.0)),
    *(("fins", 2, z, (11.0, 15.0, -16.0, 16.0), 0.05, ()) for z in (72.0, 74.0, 76.0)),
    ("spindle", 2, 16.3, (-2.0, 2.0, -0.5, 4.0), 0.02, ()),
    ("spindle", 2, 57.0, (-2.0, 2.0, -0.5, 4.0), 0.02, ()),
    *(("pods", 2, z + dz, _POD_WINDOW, 0.1, ()) for _, z in POD_MOUNTS for dz in (-5.0, 0.0, 5.0)),
    ("pods_plan", 1, 1.70, (-10.0, 10.0, 17.0, 61.0), 0.1, ()),
    ("pods_profile", 0, 5.0, (17.0, 61.0, -5.0, 8.5), 0.1, ()),
)  # fmt: skip


# --- markings --------------------------------------------------------------------------------------------------------------
def window_group(mesh: Mesh, group: tuple) -> list[Marking]:
    """One group of lit windows on ``mesh``: its lights laid out round the skin nearest its spot on its side, each one set on
    the skin and facing out from it; the same every build."""
    part, aim, side, kind, count, spread, seed = group
    normals = mesh.face_normals()
    side = np.asarray(side, dtype=float) / np.linalg.norm(side)
    facing = normals @ side > 0.5
    spot, f = _on_skin(mesh.vertices[mesh.faces][facing], np.asarray(aim, dtype=float))
    normal = normals[facing][f]
    along = np.array([0.0, 1.0, 0.0]) if kind == "column" else np.array([0.0, 0.0, 1.0])
    right = along - (along @ normal) * normal
    right /= np.linalg.norm(right)
    up = np.cross(normal, right)
    rng = np.random.default_rng(seed)
    out = []
    near = normals @ normal > 0.6
    tris = mesh.vertices[mesh.faces][near]
    for a, b in _light_layout(kind, count, spread, rng):
        at, f = _on_skin(tris, spot + a * right + b * up)
        n = normals[near][f]
        r = right - (right @ n) * n
        r /= np.linalg.norm(r)
        light = Marking.windows(part, at, r, np.cross(n, r), n, (WINDOW_LIGHT_M,) * 2, (WINDOW_LIGHT_M,) * 2,
                                (1.4 * WINDOW_LIGHT_M,) * 2, _lin(WINDOW_SRGB), WINDOW_STRENGTH, lit=1.0)
        out.append(replace(light, params={**light.params, "reach_m": WINDOW_LIGHT_M}))  # this light's own texels only
    return out


def _on_skin(tris: np.ndarray, p: np.ndarray) -> tuple[np.ndarray, int]:
    """The point of ``tris`` nearest ``p``, and which triangle it is on."""
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    n = np.cross(b - a, c - a)
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
    q = p - np.einsum("ij,ij->i", p - a, n)[:, None] * n
    inside = np.ones(len(tris), dtype=bool)
    for u, v in ((a, b), (b, c), (c, a)):
        inside &= np.einsum("ij,ij->i", np.cross(v - u, q - u), n) >= -1e-9
    best = np.where(inside[:, None], q, np.inf)
    for u, v in ((a, b), (b, c), (c, a)):
        t = np.clip(np.einsum("ij,ij->i", p - u, v - u) / np.maximum(np.einsum("ij,ij->i", v - u, v - u), 1e-12), 0.0, 1.0)
        edge = u + t[:, None] * (v - u)
        closer = np.linalg.norm(p - edge, axis=1) < np.linalg.norm(p - best, axis=1)
        best = np.where(closer[:, None], edge, best)
    f = int(np.argmin(np.linalg.norm(p - best, axis=1)))
    return best[f], f


def _light_layout(kind: str, count: int, spread: tuple[float, float], rng: np.random.Generator) -> list[tuple[float, float]]:
    """Where a group's lights sit round its spot (along, across, m), as the Avioki's: ones and pairs side by side, in a broken
    line or a scatter of a few clumps and strays, no light nearer than ``WINDOW_GAP_M`` to another one or pair."""
    n = math.ceil(count / 1.5)  # ones and pairs, about half of them pairs
    least = WINDOW_GAP_M + WINDOW_PAIR_M  # one to the next, so a pair's second light keeps its gap too
    if kind in ("line", "column"):
        gaps = np.array([least if rng.random() < 0.5 else rng.uniform(1.6, 2.6) for _ in range(n - 1)])
        wide = gaps > least
        over = gaps.sum() + WINDOW_PAIR_M - spread[0]
        if over > 0.0 and wide.any():  # into its length by closing the wide gaps
            gaps[wide] = np.maximum(gaps[wide] - over * gaps[wide] / gaps[wide].sum(), least + 0.1)
        along = np.concatenate([[0.0], np.cumsum(gaps)]) - 0.5 * gaps.sum()
        units = [np.array([a, rng.uniform(-0.5, 0.5) * spread[1]]) for a in along]
    else:
        clumps = [rng.uniform(-0.5, 0.5, 2) * spread for _ in range(max(1, n // 5))]
        units = []
        for _ in range(20_000):
            c = clumps[int(rng.integers(len(clumps)))] if rng.random() < 0.75 else rng.uniform(-0.5, 0.5, 2) * spread
            p = c + rng.normal(0.0, 0.5, 2)
            if np.all(np.abs(p) <= 0.5 * np.asarray(spread) + 0.3) and all(np.linalg.norm(p - q) >= least for q in units):
                units.append(p)
                if len(units) == n:
                    break
    pairs = set(rng.choice(len(units), size=min(len(units), count - len(units)), replace=False).tolist())
    out = []
    for k, u in enumerate(units):
        out.append((float(u[0]), float(u[1])))
        if k in pairs:
            out.append((float(u[0] + WINDOW_PAIR_M), float(u[1])))
    return out[:count]


def fin_bands(part: str, tip_y: float, up: float) -> list[Marking]:
    """The yellow bands short of a fin's tip (round the ship's up axis; ``up`` +1 for an upper fin, -1 for a lower)."""
    yellow = capture_albedo(YELLOW_SRGB)
    return [Marking.band(part, (0.0, 0.0, 0.0), (0.0, 1.0, 0.0), tip_y - up * at, width, yellow) for at, width in FIN_BANDS]


def markings(pieces: list[cv.Piece]) -> dict[str, tuple[Marking, ...]]:
    """Every piece's markings, the left twins' as well (the window groups on one side or the other, not mirrored)."""
    marks: dict[str, list[Marking]] = {piece.name: [] for piece in cv.with_twins(pieces)}
    meshes = {piece.name: piece.part.mesh for piece in cv.with_twins(pieces)}
    for group in WINDOW_GROUPS:
        marks[group[0]] += window_group(meshes[group[0]], group)
    for side in ("r", "l"):
        top = float(bp.rings_of("fin_top", True)[-1][:, 1].max())
        bottom = float(bp.rings_of("fin_bot", True)[0][:, 1].min())
        for name in (f"fin_top_{side}", f"fin_panel_in_{side}", f"fin_panel_out_{side}"):
            marks[name] += fin_bands(name, top, 1.0)
        marks[f"fin_bot_{side}"] += fin_bands(f"fin_bot_{side}", bottom, -1.0)
    return {k: tuple(v) for k, v in marks.items() if v}


# --- build -------------------------------------------------------------------------------------------------------------
def hull_pieces() -> list[cv.Piece]:
    """The hull as drawn: the faces another piece buries whole left out, the bridge's windows laid on the bow, and what stands round the
    bridge left out of the cockpit view."""
    pieces = bp.drawn(bp.assemble(BRAKIRI))
    pieces.append(windows.band(pieces, BRAKIRI))
    return [replace(p, part=replace(p.part, mesh=cleared(p.part.mesh))) if p.name in IN_BRIDGE else p for p in pieces]


def bridge(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge round the pilot's eye (body frame), looking out through the bow's window: its mesh, its light, its screens."""
    mesh, light = cockpit.lit(cockpit.interior(eye, windows.bow_skin(bp.drawn(bp.assemble(BRAKIRI))), cockpit.style()), eye)
    return mesh, light, cockpit.screens(eye)


def budget(hull: dict[str, Any], pod: dict[str, Any], turret: dict[str, Any]) -> dict[str, Any]:
    """This build against the cruiser's budget: the hull with a full load of pods, every texture set with the detail tile."""
    atlas = [int(m["atlas_px"]) for m in (hull, pod, turret)]
    return {"class": SHIP_CLASS, "triangles": int(hull["triangles"]) + len(POD_MOUNTS) * int(pod["triangles"]),
            "texture_mb": round(texture_mb(atlas, DETAIL_PX), 2), "texture_mb_low": round(low_set_mb(atlas, DETAIL_PX), 2)}


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the hull, the pod model and the turret into ``ctx.out_dir``.

    Options: ``spacing`` (m, default 0.30; the surface samples' spacing), ``atlas_px`` (the hull's atlas, default 3 840),
    ``model_atlas_px`` (the pod's and the turret's; by default 1 024 and 512), ``occlusion`` (default off).
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    ctx = BuildContext(ctx.out_dir, ctx.seed, {"atlas_px": ATLAS_PX, **ctx.options})
    style = BRAKIRI
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)
    pieces = hull_pieces()

    # The hull without its pods; each chunk group a cut of its textured mesh.
    sampled = cv.sample_pieces(pieces, ctx, spacing, buried_margin=BURIED_MARGIN_M)
    offset = cv.centroid(sampled)
    hull = cv.write_hull(out_dir, ASSET_ID, cv.hull_parts(sampled, offset, markings(pieces)), CHUNK_ORDER, style, ctx, comments,
                         low_shrink=LOW_SHRINK, backs=True)
    files: list[Path] = list(hull.files)

    # The pod: one model, its origin the mount; a cargo container, so no windows.
    pod = bp.cargo_pod(style)
    pod_ctx = BuildContext(out_dir, ctx.seed, {"model_atlas_px": POD_ATLAS_PX, **ctx.options})
    pod_files, pod_mesh = cv.write_model(out_dir, POD_STEM, [("pod", pod.part.mesh)], BRAKIRI_POD, pod_ctx, comments + ("pod",),
                                         seams=layouts.brakiri_pod())
    files += pod_files
    pod_entry = {
        "obj": f"{POD_STEM}.obj",
        "mesh": pod_mesh,
        "mass_kg": pod.part.mass_kg,
        "collision": [c.to_json(digits=cv.JSON_DIGITS) for c in pod.part.collision],
        "size_m": cv.r(bp.pod_size()),
    }

    turret_part = bp.brakiri_turret(TURRET, style)
    fine = replace(style, panel_size_m=TURRET_PANEL_M[0], panel_line_width_m=TURRET_PANEL_M[1])
    turret_ctx = BuildContext(out_dir, ctx.seed, {"model_atlas_px": TURRET_ATLAS_PX, **ctx.options})
    turret_files, section = cv.write_model(out_dir, TURRET_STEM, [("turret", turret_part.mesh)], fine, turret_ctx, comments + ("turret",))
    files += turret_files
    turret_entry = cv.turret_entry(TURRET_STEM, turret_part, TURRET.barrel_m, section)

    hp = hardpoints(pieces, hull.chunks, offset)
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
            "pod": pod_entry,
            "budget": budget(hull.mesh_section, pod_mesh, section),
        },
    )
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(ASSET_ID, out_dir, manifest, tuple(files), ())

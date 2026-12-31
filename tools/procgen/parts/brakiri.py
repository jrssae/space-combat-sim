"""Brakiri Bokmai transport parts (docs/design-references.md "Brakiri Bokmai transport", docs/assets-civilian.md
"brakiri_bokmai" and "Bokmai: the rebuild").

The frame: the tall bow blade with its crown and keel, the keel's web into the two lower arms, the dorsal spine to the fork,
the fork struts and posts, the joints, necks and nacelles with their open cups and engine domes, and the four fins; on it the
bow's flank insets (the turret mounts, Q22), the upper fins' raised panels and the spindle the pods ride on. Then the cargo pod
model (its own frame, origin at the mount) and the Brakiri turret model.

Rebuilt to the fighter recipe in M10-T97: every part is measured off the reference (``tools/refview/brakiri_bokmai_measure.py``
writes ``brakiri_bokmai_data.json``). The frame's parts are lofts through their measured rings, thinned where a ring's
neighbours stand in for it within a centimetre (T94); the small shells (the insets, panels, dome, the pod's fittings) are stacks
of measured slabs (``parts/slabs.py``). The burial volumes, the hit boxes and the masses keep the whole table.

Frame: x to starboard, y up from the reference model's box centre, z aft from the prow, metres (Godot's axes).
"""

from __future__ import annotations

import dataclasses
import json
import math
from collections.abc import Sequence
from dataclasses import dataclass
from functools import cache
from pathlib import Path

import numpy as np

from ..core import bleed, coplanar, uv_atlas
from ..core import civilian as cv
from ..core.civilian import CENTRE, RIGHT, Piece
from ..core.geometry import Mesh, assign_material_by_predicate, ellipsoid_cap, lathe, rotation_x
from ..core.portable_math import hypot
from ..styles import Material, Style
from . import Anchor, Collision, Part, layouts, slabs
from .narn import LoftSolid
from .solids import Solid, lathe_solid
from .starfury import section_loft
from .weapons import BarrelSpec, gun_barrel

_Z_TO_Y = rotation_x(-0.5 * math.pi)  # takes local +Z to +Y
DATA = Path(__file__).with_name("brakiri_bokmai_data.json")
LEAN_TOL_M = 0.01  # a ring its neighbours predict this closely is left out of the mesh: the recipe's centimetre
# The cruiser's budget (hull and three pods): each part thinned as far as its section cuts still read 0.91 of the reference's,
# at most 8 cm a ring and 4 cm a point (the reduction pass, 2026-12-04); the rest keep the recipe's centimetre.
THIN = ("bow", "crown", "keel", "spine", "web", "arm", "strut", "post", "fin_bot", "engine", "cup", "lip_top", "lip_bot", "pod_body")
LEAN_TOLS = {"fin_top": 0.05, **dict.fromkeys(THIN, 0.08)}
# Ring points their neighbours predict this closely go too; not the engine, cup and lips, which share their rings' points.
COLUMN_TOLS = dict.fromkeys(("bow", "crown", "keel", "spine", "web", "arm", "strut", "post", "fin_top", "fin_bot", "pod_body"), 0.04)
MIN_RING_POINTS = 12
BURIED_FACE_M = (0.02, 0.005)  # a face is left out where another piece buries its centre this deep and every corner this deep
FLIP = np.array([-1.0, 1.0, 1.0])

EYE = (0.0, 9.95, 3.0)  # on the bridge, behind the upper leading edge of the bow
# The right cup's opening at its last whole ring, without the cusps at its top and bottom: middle, half its width and height.
CUP_MOUTH, CUP_MOUTH_HALF_M = (13.29, 2.08, 78.3), (1.45, 2.25)
AXIS = (13.16, 2.09)  # the right nacelle's axis (x, y): the cups, domes and the thrust line
SPINDLE = (1.70, 0.965, 12.5, 58.0)  # axis y, radius, z from, z to (the reference's rod)
DRUM = (1.215, 15.35, 17.22)  # radius, z from, z to
SLEEVE_R = 1.48  # the pods' sleeves: the bore round the spindle the hull's pod-volume test leaves out
NECK_BAND = (63.4, 65.4)  # z of the band round each neck: two ring levels, so its edges run straight round


# --- the measured table ---------------------------------------------------------------------------------------------------
@cache
def measured() -> dict:
    """The measured table (``tools/refview/brakiri_bokmai_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


MIDDLE_PARTS = ("bow", "crown", "keel", "spine", "pod_body")  # parts on the centre line, built exactly mirror-symmetric


def rings_of(name: str, full: bool = False) -> list[np.ndarray]:
    """A frame part's rings, in order: thinned (T94) unless ``full``."""
    rings = [np.asarray(r["ring"], dtype=float) for r in measured()["parts"][name]]
    if name in MIDDLE_PARTS:
        rings = [_symmetric(r) for r in rings]
    if full:
        return rings
    kept = lean(rings, LEAN_TOLS.get(name, LEAN_TOL_M))
    if name in COLUMN_TOLS:
        cols = lean_columns(kept, COLUMN_TOLS[name], name in MIDDLE_PARTS)
        kept = [r[cols] for r in kept]
    if name != "engine":
        return kept
    edges = [r for r in rings if any(abs(float(r[0, 2]) - z) < 1e-6 for z in NECK_BAND)]  # the band's edges stay ring levels
    return sorted(kept + [r for r in edges if not any(r is k for k in kept)], key=lambda r: float(r[0, 2]))


def _symmetric(ring: np.ndarray) -> np.ndarray:
    """A centre-line ring made exactly mirror-symmetric in x: its starboard half, from its top on the centre line round to its
    bottom, and that half's mirror (the reference is symmetric to the millimetre; its cuts were read round off-centre points)."""
    n = len(ring)
    axis = int(np.argmin(np.ptp(ring, axis=0)))
    up = 2 if axis == 1 else 1
    half = _starboard(ring, up)
    half = _sized(half, n // 2 + 1)
    return np.concatenate([half, half[-2:0:-1] * FLIP])


def _starboard(ring: np.ndarray, up: int) -> np.ndarray:
    """The ring's run on the x >= 0 side between its top and bottom crossings of the centre line, top first."""
    n, x = len(ring), ring[:, 0]
    cuts = []  # (index the run starts after, the crossing point)
    for i in range(n):
        j = (i + 1) % n
        if (x[i] < 0.0) != (x[j] < 0.0):
            f = x[i] / (x[i] - x[j])
            cuts.append((i, ring[i] + f * (ring[j] - ring[i])))
    if len(cuts) < 2:
        raise ValueError("a centre-line ring does not cross the centre line")
    top = max(cuts, key=lambda c: c[1][up])
    bottom = min(cuts, key=lambda c: c[1][up])
    step = 1 if x[(top[0] + 1) % n] >= 0.0 else -1
    run, k = [top[1]], (top[0] + 1) % n if step == 1 else top[0]
    end = bottom[0] if step == 1 else (bottom[0] + 1) % n
    while True:
        run.append(ring[k])
        if k == end:
            break
        k = (k + step) % n
    run.append(bottom[1])
    run = np.array(run)
    run[[0, -1], 0] = 0.0
    run[1:-1, 0] = np.maximum(run[1:-1, 0], 0.0)
    keep = np.concatenate([[True], np.linalg.norm(np.diff(run, axis=0), axis=1) > 1e-3])
    keep[-1] = True  # the bottom crossing ends the run, not the point beside it
    if np.linalg.norm(run[-1] - run[-2]) <= 1e-3 and len(run) > 2:
        keep[-2] = False
    return run[keep]


def _sized(run: np.ndarray, m: int) -> np.ndarray:
    """An open run of points brought to ``m`` points: its longest spans split, or the points that bend it least dropped."""
    run = [np.asarray(p) for p in run]
    while len(run) < m:
        k = int(np.argmax([np.linalg.norm(run[i + 1] - run[i]) for i in range(len(run) - 1)]))
        run.insert(k + 1, 0.5 * (run[k] + run[k + 1]))
    while len(run) > m:
        bend = [_off_line(run[i], run[i - 1], run[i + 1]) for i in range(1, len(run) - 1)]
        run.pop(1 + int(np.argmin(bend)))
    return np.array(run)


def _off_line(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> float:
    """How far ``p`` stands off the segment from ``a`` to ``b``."""
    d = b - a
    t = float(np.clip(np.dot(p - a, d) / max(float(np.dot(d, d)), 1e-12), 0.0, 1.0))
    return float(np.linalg.norm(p - (a + t * d)))


def lean(rings: Sequence[np.ndarray], tol: float) -> list[np.ndarray]:
    """The rings without those their neighbours predict within ``tol`` (every point, blended by the ring centres' spacing);
    the most predictable goes first, then the rest are checked again."""
    keep = list(range(len(rings)))
    while len(keep) > 2:
        best, at = tol, -1
        for i in range(1, len(keep) - 1):
            a, b, c = rings[keep[i - 1]], rings[keep[i]], rings[keep[i + 1]]
            span = float(np.linalg.norm(c.mean(axis=0) - a.mean(axis=0)))
            f = float(np.linalg.norm(b.mean(axis=0) - a.mean(axis=0))) / span if span > 1e-9 else 0.5
            err = float(np.abs((1.0 - f) * a + f * c - b).max())
            if err < best:
                best, at = err, i
        if at < 0:
            break
        keep.pop(at)
    return [rings[k] for k in keep]


def lean_columns(rings: Sequence[np.ndarray], tol: float, mirrored: bool) -> list[int]:
    """The ring points to keep: those the points either side predict within ``tol`` on every ring go, the most predictable
    first; a centre-line part drops each point with its mirror twin and keeps its two points on the centre line."""
    pts = np.stack(rings)
    n = pts.shape[1]
    keep = list(range(n))
    fixed = {0, n // 2} if mirrored else set()

    def error(j: int) -> float:
        k = keep.index(j)
        a, b, p = pts[:, keep[k - 1]], pts[:, keep[(k + 1) % len(keep)]], pts[:, j]
        ab = b - a
        t = np.clip(np.einsum("ij,ij->i", p - a, ab) / np.maximum(np.einsum("ij,ij->i", ab, ab), 1e-12), 0.0, 1.0)
        return float(np.linalg.norm(p - (a + t[:, None] * ab), axis=1).max())

    while len(keep) > MIN_RING_POINTS:
        best, drop = tol, None
        for j in keep:
            if j in fixed or (mirrored and j > n // 2):
                continue
            group = [j, n - j] if mirrored else [j]
            err = max(error(g) for g in group)
            if err <= best:
                best, drop = err, group
        if drop is None:
            break
        for g in drop:
            keep.remove(g)
    return keep


def shell_named(name: str) -> tuple[dict, slabs.Shell]:
    entry = next(e for e in measured()["shells"] if e["name"] == name)
    return entry, slabs.Shell.of(entry)


def shell_box(name: str) -> tuple[np.ndarray, np.ndarray]:
    box = shell_named(name)[0]["box"]
    return np.array(box[:3]), np.array(box[3:])


def _flat(tris: np.ndarray, material: Material) -> Mesh:
    """Slab triangles as a flat-shaded mesh, a chart per flat side."""
    chart, uv = slabs.facet_charts(tris, pack=True)
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=np.int64), (material,), chart, uv)


def slab_mesh(name: str, material: Material, full: bool = False, facing: int | None = None, centred: bool = False) -> Mesh:
    """A measured shell's skin, thinned unless ``full``; ``facing``: the ship axis a plate or cap faces along, laid on the atlas
    as one chart seen from there (a rounded shell's facets would be hundreds of charts); ``centred``: built exactly mirror-symmetric
    about x = 0."""
    _, shell = shell_named(name)
    tris = slabs.triangles(shell if full else slabs.lean(shell, LEAN_TOL_M))
    if centred:  # read off the reference a hair askew: its starboard half and that half's mirror
        half, cap = slabs.cut(tris, 0, 0.0, math.inf)
        half = half[~cap]
        tris = np.concatenate([half, (half * FLIP)[:, ::-1]])
    if facing is None:
        return _flat(tris, material)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    face_on = np.abs(normal[:, facing]) > 0.5 * np.linalg.norm(normal, axis=1)
    front = tris[face_on]
    across = [a for a in range(3) if a != facing]
    plate = Mesh(front.reshape(-1, 3), np.arange(3 * len(front)).reshape(-1, 3), np.zeros(len(front), dtype=np.int64), (material,),
                 np.zeros(len(front), dtype=np.int64), front[:, :, across])
    return Mesh.concatenate([plate, _flat(tris[~face_on], material)]) if (~face_on).any() else plate  # its edges: a chart a side, unsmeared


def slab_solid(name: str, offset: Sequence[float] = (0.0, 0.0, 0.0)) -> Solid:
    _, shell = shell_named(name)
    lo, hi = shell.bounds()
    off = np.asarray(offset, dtype=float)
    return Solid(lambda p, m: slabs.contains(shell, np.asarray(p, dtype=float) - off, m), (lo + off, hi + off))


# --- helpers ----------------------------------------------------------------------------------------------------------------
def _box_of(points: np.ndarray, basis: np.ndarray | None = None, name: str = "") -> Collision:
    """The smallest box with the given axes (columns of ``basis``) round some points."""
    b = np.eye(3) if basis is None else np.asarray(basis, dtype=float)
    local = np.asarray(points, dtype=float).reshape(-1, 3) @ b
    lo, hi = local.min(axis=0), local.max(axis=0)
    return Collision("box", b @ (0.5 * (lo + hi)), size=tuple(hi - lo), basis=b, name=name)


def _basis_along(direction: Sequence[float]) -> np.ndarray:
    """An orthonormal basis whose z column is ``direction`` and whose x column stays horizontal."""
    d = np.asarray(direction, dtype=float)
    d = d / np.linalg.norm(d)
    x = np.cross((0.0, 1.0, 0.0), d)
    if np.linalg.norm(x) < 1e-6:
        x = np.array([1.0, 0.0, 0.0])
    x /= np.linalg.norm(x)
    return np.column_stack([x, np.cross(d, x), d])


def _boxes_along(rings: Sequence[np.ndarray], runs: int, name: str, square: bool = False) -> list[Collision]:
    """Hit boxes round ``runs`` even runs of a part's rings, each turned along its run (``square``: the ship's axes)."""
    edges = np.linspace(0, len(rings) - 1, runs + 1).round().astype(int)
    out = []
    for k, (a, b) in enumerate(zip(edges[:-1], edges[1:], strict=True)):
        pts = np.concatenate([np.asarray(r) for r in rings[a : b + 1]])
        basis = None if square else _basis_along(np.asarray(rings[b]).mean(axis=0) - np.asarray(rings[a]).mean(axis=0))
        out.append(_box_of(pts, basis, f"{name}{k}"))
    return out


def _axis_solid(axis: int, rings: Sequence[np.ndarray]) -> Solid:
    """The burial volume of a part read across a ship axis: its rings as (convex) sections at their levels."""
    others = [i for i in range(3) if i != axis]
    levels = [float(r[0, axis]) for r in rings]
    if levels[0] > levels[-1]:
        rings, levels = list(rings)[::-1], levels[::-1]
    loft = LoftSolid(axis, tuple(levels), tuple(np.asarray(r)[:, others] for r in rings))
    pts = np.concatenate([np.asarray(r) for r in rings])
    return Solid(lambda p, m: loft.contains(p, m), (pts.min(axis=0), pts.max(axis=0)))


def loft(rings: Sequence[np.ndarray], material: Material) -> Mesh:
    """A closed loft through rings of equal size, its faces outward whichever way the rings run, smooth but at its hard corners."""
    rings = aligned(rings)
    mesh = outward(section_loft(rings, [material] * len(rings[0]), material, creases=()), (len(rings) - 1) * 2 * len(rings[0]))
    return _hard_corners(mesh.face_subset(mesh.face_areas() > 1e-9))  # a sliver ring's collapsed faces have no side to shade


def _hard_corners(mesh: Mesh) -> Mesh:
    """A loft shaded flat across its hard corners (no box reading as a balloon), smooth along its curves; a corner its faces
    curve into by small steps is shaded flat too. Charted first, so the split corners keep the loft's few charts."""
    mesh = _charted(mesh)
    mesh = bleed.split_hard_corners(mesh)
    bad = bleed.smoothed_corners(mesh)
    if not bad.any():
        return mesh
    faces, vertices = mesh.faces.copy(), [mesh.vertices]
    corners = np.argwhere(bad[faces])
    vertices.append(mesh.vertices[faces[corners[:, 0], corners[:, 1]]])
    faces[corners[:, 0], corners[:, 1]] = len(mesh.vertices) + np.arange(len(corners))
    return dataclasses.replace(mesh, vertices=np.concatenate(vertices), faces=faces)


def aligned(rings: Sequence[np.ndarray]) -> list[np.ndarray]:
    """The rings each turned to start where its forerunner does, so a loft through rings read round wandering centres runs
    straight instead of twisting."""
    out = [np.asarray(rings[0])]
    for ring in rings[1:]:
        ring = np.asarray(ring)
        shifts = [np.roll(ring, -k, axis=0) for k in range(len(ring))]
        out.append(min(shifts, key=lambda r: float(np.linalg.norm(r - out[-1], axis=1).sum())))
    return out


def outward(mesh: Mesh, tube: int | None = None) -> Mesh:
    """A closed mesh with its faces turned outward (the sections read it by its winding). ``tube``: the loft's first faces; its two
    end caps are turned to agree with them first, where a wandering run of rings fooled the loft's own guess."""
    if tube is not None:
        index = np.arange(mesh.face_count)
        cap = (mesh.face_count - tube) // 2
        options = [_turned(mesh, ((index >= tube) & (index < tube + cap) & first) | ((index >= tube + cap) & last))
                   for first in (False, True) for last in (False, True)]  # fmt: skip
        mesh = min(options, key=lambda m: _clashes(m.vertices, m.faces))
    t = mesh.vertices[mesh.faces]
    if np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum() >= 0.0:
        return mesh
    return _turned(mesh, np.ones(mesh.face_count, dtype=bool))


def _clashes(vertices: np.ndarray, faces: np.ndarray) -> int:
    """How many shared edges two faces run along the same way (a closed surface wound two ways)."""
    pts = np.unique(np.round(vertices, 6), axis=0, return_inverse=True)[1].reshape(-1)[faces]
    edges = np.concatenate([pts[:, [0, 1]], pts[:, [1, 2]], pts[:, [2, 0]]])
    edges = edges[edges[:, 0] != edges[:, 1]]
    return len(edges) - len(np.unique(edges, axis=0))


def _turned(mesh: Mesh, which: np.ndarray) -> Mesh:
    faces, uv = mesh.faces.copy(), mesh.face_uv.copy()
    faces[which], uv[which] = faces[which][:, ::-1], uv[which][:, ::-1]
    return Mesh(mesh.vertices, faces, mesh.face_material, mesh.materials, mesh.face_chart, uv, mesh.vertex_normal)


# --- the frame --------------------------------------------------------------------------------------------------------------
# Each frame part: its piece, its chunk, its side, the ship axis its rings stand across (None: along a centre line), its hit
# boxes (runs of rings), whether they turn along it, and its mass (kg; the frame's 735 t shared as before).
FRAME = {
    "bow": ("bow", "bow", CENTRE, 1, 2, True, 200_000.0),
    "crown": ("crown", "bow", CENTRE, 2, 2, True, 40_000.0),
    "keel": ("keel", "bow", CENTRE, 2, 2, True, 20_000.0),
    "spine": ("spine", "bow", CENTRE, 2, 3, True, 160_000.0),
    "web": ("web_r", "arm_r", RIGHT, 0, 1, True, 10_000.0),
    "arm": ("arm_r", "arm_r", RIGHT, None, 6, False, 40_000.0),
    "strut": ("strut_r", "engine_r", RIGHT, None, 3, False, 20_000.0),
    "post": ("post_r", "engine_r", RIGHT, 1, 1, True, 15_000.0),
    "fin_top": ("fin_top_r", "engine_r", RIGHT, 1, 2, True, 12_000.0),
    "fin_bot": ("fin_bot_r", "engine_r", RIGHT, 1, 2, True, 12_000.0),
}  # fmt: skip


def frame_part(name: str, style: Style, full: bool = False) -> Piece:
    """One frame part, lofted through its measured rings."""
    piece_name, chunk, side, axis, runs, square, mass = FRAME[name]
    hull = style.material("hull")
    rings, whole = rings_of(name, full), rings_of(name, True)
    mesh = loft(rings, hull)
    solid = _axis_solid(axis, whole) if axis is not None else None
    anchors: dict[str, Anchor] = {}
    if name == "bow":
        pts = np.concatenate(whole)
        anchors = {"eye": Anchor(EYE), "prow": Anchor(pts[np.argmin(pts[:, 2])], (0.0, 0.0, -1.0))}
    elif name == "spine":
        top = max(whole, key=lambda r: float(r[:, 1].max()))
        anchors = {"top": Anchor((0.0, float(top[:, 1].max()), float(top[0, 2])), (0.0, 1.0, 0.0))}
    elif name in ("fin_top", "fin_bot"):
        tip = whole[-1] if name == "fin_top" else whole[0]
        anchors = {"tip": Anchor(tip.mean(axis=0), (0.0, 1.0 if name == "fin_top" else -1.0, 0.0))}
    return Piece(Part(piece_name, mesh, anchors, _boxes_along(whole, runs, "", square), mass, chunk), solid, side)


def engine(style: Style, full: bool = False) -> list[Piece]:
    """The right joint, neck and nacelle with its open cup (a band round the neck), and the engine dome in the cup. Anchors on the
    nacelle: ``main`` (just behind the dome, aft), ``retro`` (on the nacelle's front shoulder, forward), ``centre``."""
    hull, band, cup_mat = style.material("hull"), style.material("stripe"), style.material("nozzle")
    outer, inner = rings_of("engine", full), rings_of("cup", full)
    whole = rings_of("engine", True)
    mesh = outward(section_loft(outer + inner[::-1], [hull] * len(outer[0]), cup_mat, creases=()), (len(outer) + len(inner) - 1) * 2 * len(outer[0]))
    mesh = _hard_corners(mesh)
    cent = mesh.face_centroids()
    rim = float(inner[-1][0, 2])
    floor = float(inner[0][0, 2])
    cup = rings_of("cup", True)
    opening = np.array([[float(np.ptp(r[:, 0])), float(np.ptp(r[:, 1]))] for r in cup]).max(axis=0)
    in_cup = (hypot((cent[:, 0] - AXIS[0]) / (0.5 * opening[0] + 0.05), (cent[:, 1] - AXIS[1]) / (0.5 * opening[1] + 0.05)) <= 1.0) & (
        cent[:, 2] > floor - 0.01)  # fmt: skip
    mesh = assign_material_by_predicate(mesh, cup_mat, in_cup)
    neck = (cent[:, 2] > NECK_BAND[0]) & (cent[:, 2] < NECK_BAND[1])
    mesh = assign_material_by_predicate(mesh, band, neck & ~in_cup)
    shell, hollow = _axis_solid(2, whole), _axis_solid(2, rings_of("cup", True))
    solid = Solid(lambda p, m: shell.test(p, m) & ~hollow.test(p, 0.0), shell.local_bounds)  # the open cup is no part of it
    body = [r for r in whole if r[0, 2] > 66.0]
    collision = [
        _box_of(np.concatenate([r for r in whole if r[0, 2] < 62.5]), name="joint"),
        Collision("capsule", (AXIS[0], AXIS[1], 0.5 * (60.5 + rim)), radius=2.3, height=rim - 60.5, name="nacelle"),
        _box_of(np.concatenate(body), name="body"),
    ]
    lo, hi = shell_box("dome")
    main = Anchor((AXIS[0], AXIS[1], float(hi[2]) + 0.05), (0.0, 0.0, 1.0))  # just behind the dome, so the plume shows
    anchors = {"main": main, "retro": Anchor(retro_port(), (0.0, 0.0, -1.0)), "centre": Anchor((AXIS[0], AXIS[1], 72.0))}
    nacelle = Part("nacelle_r", mesh, anchors, collision, 90_000.0, "engine_r")
    dome_mesh = slab_mesh("dome", style.material("engine_dome"), full, facing=2)
    dome = Part("dome_r", dome_mesh, {}, [_box_of(np.array([lo, hi]), name="")], 2_000.0, "engine_r")
    return [Piece(nacelle, solid, RIGHT), Piece(dome, None, RIGHT, fine=0.7), hood(style, full), retro_bell(style)]


def hood(style: Style, full: bool = False) -> Piece:
    """The right cup's two aft lips, past where its wall opens outboard; their faces toward the nacelle's axis in the cup's metal."""
    meshes, solids, whole = [], [], []
    start = float(rings_of("engine", True)[-1][0, 2])  # the nacelle's last ring, where the cup's wall is last whole
    for name in ("lip_top", "lip_bot"):
        rings = rings_of(name, full)
        mesh = loft([rings[0] - np.array([0.0, 0.0, float(rings[0][0, 2]) - start]), *rings], style.material("hull"))  # no slit
        cent, normal = mesh.face_centroids(), mesh.face_normals()
        toward = np.stack([AXIS[0] - cent[:, 0], AXIS[1] - cent[:, 1]], axis=1)
        inner = np.einsum("ij,ij->i", normal[:, :2], toward) > 0.3 * np.linalg.norm(toward, axis=1)
        meshes.append(assign_material_by_predicate(mesh, style.material("nozzle"), inner))
        solids.append(_axis_solid(2, rings_of(name, True)))
        whole += rings_of(name, True)
    top, bottom = solids
    solid = Solid(lambda p, m: top.test(p, m) | bottom.test(p, m), (np.minimum(top.local_bounds[0], bottom.local_bounds[0]),
                                                                    np.maximum(top.local_bounds[1], bottom.local_bounds[1])))  # fmt: skip
    collision = [_box_of(np.concatenate(whole), name="")]
    return Piece(Part("hood_r", Mesh.concatenate(meshes), {}, collision, 3_000.0, "engine_r"), solid, RIGHT)


RETRO_RADIUS_M = 0.6
RETRO_AT = (14.8, 2.09)  # the right retro's axis (x, y): on the nacelle's outboard shoulder, the one spot whose way ahead the arm leaves clear
RETRO_CLEAR_M = 0.05  # the bell's mouth stands this far ahead of the skin
RETRO_WALL_M = 0.08


def retro_span() -> tuple[float, float]:
    """Where the right retro's rim first meets the nacelle's front shoulder and where the shoulder takes in all of it (z)."""
    angles = np.linspace(0.0, 2.0 * np.pi, 16, endpoint=False)
    x, y = RETRO_AT
    rim = np.stack([x + RETRO_RADIUS_M * np.cos(angles), y + RETRO_RADIUS_M * np.sin(angles)], axis=1)
    rings = [r for r in rings_of("engine", True) if r[0, 2] > NECK_BAND[1]]
    first = [_meets(rings, p) for p in rim]
    return min(first), max(first)


def _meets(rings: Sequence[np.ndarray], point: np.ndarray) -> float:
    """Where (z), walking aft between the measured rings, the skin first takes in a point (x, y)."""
    k = next(i for i, r in enumerate(rings) if _covers(r[:, :2], point[None]))
    a, b = rings[k - 1], rings[k]
    lo, hi = 0.0, 1.0
    for _ in range(20):
        mid = 0.5 * (lo + hi)
        lo, hi = (lo, mid) if _covers(((1.0 - mid) * a + mid * b)[:, :2], point[None]) else (mid, hi)
    return float((1.0 - hi) * a[0, 2] + hi * b[0, 2])


def retro_port() -> np.ndarray:
    """The right retro's mouth, just ahead of the skin, firing forward."""
    return np.array([*RETRO_AT, retro_span()[0] - RETRO_CLEAR_M])


def retro_bell(style: Style) -> Piece:
    """The right retro: a short bell from its mouth back into the sloping shoulder, so its whole rim stands on the hull."""
    z0, z1 = retro_span()
    mouth, r, w = z0 - RETRO_CLEAR_M, RETRO_RADIUS_M, RETRO_WALL_M
    profile = [(mouth + 0.3, 0.0), (mouth + 0.3, r - w), (mouth, r - w), (mouth, r + w), (z1 + 0.2, r + w), (z1 + 0.2, 0.0)]
    mats = [style.material("nozzle_throat"), style.material("nozzle"), style.material("nozzle"), style.material("nozzle"),
            style.material("nozzle")]  # fmt: skip
    mesh = lathe(profile, 20, mats, creases={1, 2, 3, 4}).translated((*RETRO_AT, 0.0))
    box = Collision("box", (*RETRO_AT, 0.5 * (mouth + z1 + 0.2)), size=(2 * (r + w), 2 * (r + w), z1 + 0.2 - mouth), name="")
    return Piece(Part("retro_r", mesh, {}, [box], 500.0, "engine_r"), None, RIGHT, fine=0.5)


def _covers(ring: np.ndarray, points: np.ndarray) -> bool:
    """Whether every point lies inside a closed ring (even-odd)."""
    a, b = ring, np.roll(ring, -1, axis=0)
    for p in points:
        on = (a[:, 1] > p[1]) != (b[:, 1] > p[1])
        u = a[on, 0] + (p[1] - a[on, 1]) / (b[on, 1] - a[on, 1]) * (b[on, 0] - a[on, 0])
        if not (u > p[0]).sum() % 2:
            return False
    return True


def flank_inset(style: Style, full: bool = False) -> Piece:
    """The raised inset high on the right flank of the bow; the turret sits on it (Q22). Anchors: ``turret`` (the seat on its
    outer face, up outboard)."""
    lo, hi = shell_box("flank_inset")
    seat = Anchor(turret_seat(), (1.0, 0.0, 0.0))
    mesh = slab_mesh("flank_inset", style.material("hull_panel"), full, facing=0)
    return Piece(Part("inset_r", mesh, {"turret": seat}, [], 0.0, "bow"), slab_solid("flank_inset"), RIGHT, fine=0.5)


TURRET_SEAT_YZ = (8.45, 6.58)  # the seat's height and station (the maintainer's sheet, 2026-11-03)


def turret_seat() -> tuple[float, float, float]:
    """The right turret's seat: on the inset's outer face at the approved height and station."""
    _, shell = shell_named("flank_inset")
    y, z = TURRET_SEAT_YZ
    for x in np.arange(3.0, 1.5, -0.005):
        if slabs.contains(shell, np.array([[x, y, z]]))[0]:
            return (round(float(x), 3), y, z)
    raise ValueError("the inset has no face at the seat")


def fin_panels(style: Style, full: bool = False) -> list[Piece]:
    """The two raised panels on each face of the right upper fin."""
    panel = style.material("hull_panel")
    return [Piece(Part(f"{name.replace('fin_inset', 'fin_panel')}_r", slab_mesh(name, panel, full, facing=0), {}, [], 400.0, "engine_r"), None, RIGHT,
                  fine=0.5) for name in ("fin_inset_in", "fin_inset_out")]  # fmt: skip


def spindle(style: Style) -> Piece:
    """The rod the pods slide onto, anchored in the bow, with its coupling drum behind the bow."""
    dark = style.material("hull_dark")
    y, rr, z0, z1 = SPINDLE
    dr, d0, d1 = DRUM
    profile = [(z0, 0.0), (z0, rr), (d0, rr), (d0, dr), (d1, dr), (d1, rr), (z1, rr), (z1, 0.0)]
    mesh = lathe(profile, 24, dark, creases={1, 2, 3, 4, 5, 6}).translated((0.0, y, 0.0))
    solid = lathe_solid([(z0, rr), (d0, rr), (d0, dr), (d1, dr), (d1, rr), (z1, rr)]).translated((0.0, y, 0.0))
    collision = [Collision("box", (0.0, y, 0.5 * (z0 + z1)), size=(2.0 * dr, 2.0 * dr, z1 - z0), name="")]
    return Piece(Part("spindle", mesh, {}, collision, 30_000.0, "bow"), solid, CENTRE)


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every centre and right piece of the hull (no pods), authored frame (the asset mirrors the right ones); ``full``: built
    from the whole table, the skin the thinned build is checked against."""
    pieces = [frame_part(name, style, full) for name in FRAME]
    pieces += [flank_inset(style, full), *engine(style, full), *fin_panels(style, full), spindle(style)]
    names = [p.name for p in pieces]
    if len(names) != len(set(names)):
        raise ValueError("piece names repeat")
    layouts.dress((p.part for p in pieces), seam_layouts())
    return _unfought(pieces)


def _unfought(pieces: list[Piece]) -> list[Piece]:
    """The pieces with no two faces z-fighting where the reference's parts share a surface (the smaller one's faces set back)."""
    both = cv.with_twins(pieces)
    moved = coplanar.separate_meshes([p.part.mesh for p in both])
    mesh = {id(p): m if p.side != CENTRE else _mirror_moves(p.part.mesh, m) for p, m in zip(both, moved, strict=True)}
    return [p if mesh[id(p)] is p.part.mesh else dataclasses.replace(p, part=dataclasses.replace(p.part, mesh=_hard_corners(mesh[id(p)])))
            for p in pieces]


def drawn(pieces: list[Piece]) -> list[Piece]:
    """The pieces as drawn: the faces another piece buries whole are left out (the cruiser's budget), the corners they joined
    kept flat; their burial volumes and the pieces the sections are cut from stay whole."""
    both = cv.with_twins(pieces)
    out = []
    for p in pieces:
        tri = p.part.mesh.vertices[p.part.mesh.faces]
        hidden = np.zeros(len(tri), dtype=bool)
        for q in both:
            if q.name == p.name or q.solid is None:
                continue
            deep = q.solid.contains(tri.mean(axis=1), BURIED_FACE_M[0])
            for k in range(3):
                deep &= q.solid.contains(tri[:, k], BURIED_FACE_M[1])
            hidden |= deep
        out.append(dataclasses.replace(p, part=dataclasses.replace(p.part, mesh=_hard_corners(p.part.mesh.face_subset(~hidden)))) if hidden.any() else p)
    return out


def _charted(mesh: Mesh) -> Mesh:
    """``mesh`` with the atlas's own charts written in, as it would unwrap it."""
    chart, uv = mesh.face_chart.copy(), mesh.face_uv.copy()
    for k, c in enumerate(uv_atlas.charts_of(mesh)):
        chart[c.faces], uv[c.faces] = k, c.uv_m.reshape(-1, 3, 2)
    return dataclasses.replace(mesh, face_chart=chart, face_uv=uv)


def _mirror_moves(before: Mesh, after: Mesh) -> Mesh:
    """A centre piece's faces moved off its neighbours on both sides alike: a corner moved on one side moves its mirror too, and
    every copy of a corner moves with it."""
    shift = after.vertices - before.vertices
    if not shift.any():
        return after
    spots, at = np.unique(np.round(before.vertices, 4), axis=0, return_inverse=True)
    at = at.reshape(-1)
    norm = np.linalg.norm(shift, axis=1)
    moved = np.zeros_like(spots)
    best = np.full(len(spots), -1.0)
    for i in np.argsort(norm):  # the biggest move at a spot wins
        moved[at[i]], best[at[i]] = shift[i], norm[i]
    partner = np.array([int(np.argmin(np.abs(spots - p).sum(axis=1))) for p in spots * FLIP])
    mirrored = moved[partner] * FLIP
    own, other = best, best[partner]
    pick = np.where((own > other + 1e-9)[:, None], moved, np.where((other > own + 1e-9)[:, None], mirrored, 0.5 * (moved + mirrored)))
    return dataclasses.replace(after, vertices=before.vertices + pick[at])


def seam_layouts() -> dict:
    """The Bokmai's seams by piece: the shared layouts, the crown and keel drawn as the bow, the fin panels as their fin."""
    lay = dict(layouts.brakiri())
    lay["crown"] = lay["keel"] = lay["bow"]
    return lay


# --- the cargo pod (its own frame: origin at the mount on the spindle's axis, +y up, -z forward) ------------------------
POD_MASS_KG = 120_000.0
POD_RAIL_SPAN = 0.5  # the pod's rails run to its end faces and this far short (its couplers stay with the rails' ends)


def pod_size() -> tuple[float, float, float]:
    """The pod's body: width, height, length."""
    pts = np.concatenate(rings_of("pod_body", True))
    return tuple(float(v) for v in np.ptp(pts, axis=0))


def pod_half_height(x: float, z: float) -> float:
    """The pod body's top above its axis at ``x`` and ``z`` (0 outside it)."""
    rings = rings_of("pod_body", True)
    zs = [float(r[0, 2]) for r in rings]
    if not zs[0] <= z <= zs[-1]:
        return 0.0
    k = min(int(np.searchsorted(zs, z, side="right")) - 1, len(zs) - 2)
    f = (z - zs[k]) / (zs[k + 1] - zs[k])
    ring = (1.0 - f) * rings[k] + f * rings[k + 1]
    top = ring[ring[:, 1] > 0.0]
    order = np.argsort(top[:, 0])
    return float(np.interp(x, top[order, 0], top[order, 1], left=0.0, right=0.0))


@dataclass(frozen=True)
class PodModel:
    part: Part
    solids: tuple[Solid, ...]


def _rail(name: str, half: float) -> np.ndarray:
    """A corner rail of the pod's (it runs on across the three pods in the reference), cut to the pod's length."""
    _, shell = shell_named(name)
    return slabs.cut(slabs.triangles(shell), 2, -half + POD_RAIL_SPAN, half - POD_RAIL_SPAN)[0]


def cargo_pod(style: Style, full: bool = False) -> PodModel:
    """The cargo pod in its own frame, every part measured: the rounded body with its domed ends, its sleeve round the spindle,
    two straps round it, a top plate with two saddles, a plate with two lugs on each side and the corner rails. The body is the
    pale ``pod`` paint, everything on it the darker ``pod_plate`` olive."""
    pod, trim = style.material("pod"), style.material("pod_plate")
    body_rings = rings_of("pod_body", full)
    meshes = [loft(body_rings, pod), slab_mesh("pod_sleeve", trim, full, centred=True)]
    strap = slab_mesh("pod_strap", trim, full)
    side = Mesh.concatenate([slab_mesh(name, trim, full, facing=0) for name in ("pod_side", "pod_lug_low", "pod_lug_high")])
    meshes += [strap, _mirrored(strap), side, _mirrored(side), slab_mesh("pod_top", trim, full, facing=1)]
    meshes += [slab_mesh("pod_saddle_fwd", trim, full, facing=1), slab_mesh("pod_saddle_aft", trim, full, facing=1)]
    half = 0.5 * pod_size()[2]
    for name in ("rail_out", "rail_in"):
        rail = _flat(_rail(name, half), trim)
        meshes += [rail, _mirrored(rail)]
    mesh = Mesh.concatenate(meshes)
    body_solid = _axis_solid(2, rings_of("pod_body", True))
    sleeve_solid = lathe_solid([(-half - 0.35, SLEEVE_R), (half + 0.35, SLEEVE_R)])
    lo, hi = mesh.bounds()
    collision = [Collision("box", 0.5 * (lo + hi), size=tuple(hi - lo), name="body")]
    anchors = {"mount": Anchor((0.0, 0.0, 0.0), (0.0, 1.0, 0.0))}
    return PodModel(Part("pod", mesh, anchors, collision, POD_MASS_KG, "pod"), (body_solid, sleeve_solid))


def _mirrored(mesh: Mesh) -> Mesh:
    return mesh.mirrored("x")


# --- the turret (its own frame: pivot at the origin on the mount, +y up, barrels along -z) -------------------------------
@dataclass(frozen=True)
class BrakiriTurretSpec:
    """A turning ring, a flattened lens housing with a yellow band round its rim, twin barrels with yellow muzzle
    rings (the maintainer's sheet, 2026-11-03)."""

    ring: tuple[float, float, float] = (0.8, -0.05, 0.35)  # radius, bottom, top
    housing: tuple[float, float, float] = (1.0, 0.45, 1.2)  # half-width, half-height, half-length
    housing_y: float = 0.8  # the housing's centre: the barrels' trunnion
    band: float = 0.08  # half-height of the yellow band round the housing's rim
    barrel: BarrelSpec = BarrelSpec(length=2.2, radius=0.12, base_radius=0.17, base_length=0.4, bore_radius=0.07,
                                    bore_depth=0.06, segments=14, mass_kg=0.0)  # fmt: skip
    barrel_x: float = 0.3
    barrel_m: float = 3.0
    muzzle_ring: tuple[float, float, float] = (0.2, 0.17)  # length from the muzzle, radius
    mass_kg: float = 3_000.0

    def solids(self) -> list[Solid]:
        rr, y0, y1 = self.ring
        hx, hy, hz = self.housing
        housing = Solid(lambda p, m: ((p[:, 0] / (hx - m)) ** 2 + (p[:, 1] / (hy - m)) ** 2 + (p[:, 2] / (hz - m)) ** 2) < 1.0,
                        ((-hx, -hy, -hz), (hx, hy, hz)), origin=(0.0, self.housing_y, 0.0))  # fmt: skip
        return [lathe_solid([(y0, rr), (y1, rr)]).transformed(_Z_TO_Y), housing]


def brakiri_turret(spec: BrakiriTurretSpec, style: Style) -> Part:
    """The turret model in its own frame. Anchors: ``pivot`` (up), ``trunnion`` (where the barrels elevate, on the
    turning axis), ``muzzle_l`` and ``muzzle_r`` (forward)."""
    hull, dark, yellow = style.material("hull"), style.material("hull_dark"), style.material("stripe")
    rr, y0, y1 = spec.ring
    ring = lathe([(y0, 0.0), (y0, rr), (y1, rr), (y1, 0.0)], 28, dark, creases={1, 2}).transformed(_Z_TO_Y)
    hx, hy, hz = spec.housing
    housing = ellipsoid_cap((hx, hy, hz), -hy + 0.01, hull, rings=12, segments=32).translated((0.0, spec.housing_y, 0.0))
    cent = housing.face_centroids()
    housing = assign_material_by_predicate(housing, yellow, np.abs(cent[:, 1] - spec.housing_y) < spec.band)
    meshes = [ring, housing]
    mount_z = spec.barrel.length - spec.barrel_m
    anchors = {"pivot": Anchor((0.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "trunnion": Anchor((0.0, spec.housing_y, 0.0))}
    length, radius = spec.muzzle_ring
    for name, x in (("muzzle_r", spec.barrel_x), ("muzzle_l", -spec.barrel_x)):
        b = gun_barrel(spec.barrel, style).translated((x, spec.housing_y, mount_z))
        meshes.append(b.mesh)
        anchors[name] = b.anchor("muzzle")
        z0 = -spec.barrel_m
        collar = lathe([(z0 + 0.02, 0.0), (z0 + 0.02, radius), (z0 + length, radius), (z0 + length, 0.0)], 14, yellow, creases={1, 2})
        meshes.append(collar.translated((x, spec.housing_y, 0.0)))
    return Part("turret", Mesh.concatenate(meshes), anchors=anchors, mass_kg=spec.mass_kg)


__all__ = ["AXIS", "EYE", "FRAME", "SLEEVE_R", "SPINDLE", "BrakiriTurretSpec", "PodModel", "assemble", "brakiri_turret", "cargo_pod",
           "engine", "measured", "pod_half_height", "pod_size", "retro_port", "retro_span", "rings_of", "turret_seat"]

"""Parts of the Earth Alliance crew shuttle, 38 m (M10-T57, rebuilt in T97; docs/design-references.md, "EA shuttle";
docs/assets-civilian.md, "EA shuttle: the rebuild").

Every part is a shell measured off the reference's own (``tools/refview/ea_shuttle_measure.py`` writes ``ea_shuttle_data.json``):
the blunt octagonal hull with its tapered nose and the slots along its upper chines, a cheek pod on each flank of the nose, the
cockpit hood, the docking and sensor blocks on the nose's face (off centre, as the reference has them), the roof's rails, tubes
and manifolds, the keel's tubes, six framed panels and their clamps along each flank, the raised spine, the hatch plate, a pod on
each of the four chines aft, the bulkhead's wing plates with the engine panels, and the flaps, vanes and rails behind them.

The reference is flat-sided, so each shell is a stack of slabs (``parts/slabs.py``). The mesh is built from the thinned table
(T94, ``slabs.lean``), while the burial volumes, the hit boxes and the masses keep the whole of it.

Frame (metres, the built size): x to starboard, y up, z aft from the nose block's face (z = 0), x and y centred on the reference
model's box; the hull's own centre line lies at y = -0.63. Right pieces are mirrored by the pipeline; a shell astride the centre
plane is measured on its starboard half and mirrored here, so the two sides match exactly.

The small helpers below (faceted lofts, plates, bars) are shared with ``parts/ea_atmo_shuttle.py`` and the work ships.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Sequence
from dataclasses import replace
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import CENTRE, LONE, RIGHT, Piece
from ..core.geometry import Material, Mesh, box
from ..styles import Style
from . import Anchor, Collision, Part, flat_fill, slabs
from . import ea_shuttle_cabin as cabin
from .braking_nozzles import BrakingNozzle
from .ea_shuttle_cabin import EYE
from .narn import LoftSolid
from .solids import Solid, union

LENGTH_M = 38.0
DATA = Path(__file__).with_name("ea_shuttle_data.json")
AXIS_Y = -0.632  # the hull's centre line: the engines' thrust line
X_AXIS, Y_AXIS, Z_AXIS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)
MIRROR = np.array([-1.0, 1.0, 1.0])
HULL_MASS_KG = 478_700.0  # shared out by each shell's measured skin
CHUNK_CUTS = (11.11, 26.09)  # where the hull breaks into bow, cabin and stern (z)
CHUNKS = ("bow", "cabin", "stern")
LEAN_TOL_M = 0.03  # the thinned mesh strays this far from the table at most: under a texel
LEAN_CROSSED_M = 0.02  # a cheek's pods cross its wall, which opens where either is moved by more
LEAN_FINE_M, LEAN_SLENDER_M = 0.01, 0.6  # a shell thinner than the second is thinned by the first
ENGINE_R = 1.22  # each engine panel's plume
# The braking nozzles, on the blocks of the nose's face.
BRAKE = BrakingNozzle((3.06, AXIS_Y, 0.47), 0.34, 1.2, sides=8, housing="hull_panel")
# A shell this long with no side under ``CHART_THIN_M`` gets a chart per flat side; a smaller one a single chart.
CHART_LONG_M, CHART_THIN_M = 2.0, 0.6
CHART_SIDE_M2 = 0.3  # a flat side smaller than this shares the shell's left-over chart
# Hit volumes: a shell at least this big gets its own box, and the hull a slab under each of its larger sides.
BOX_MIN_M = 0.6
SKIN_SIDE_M2 = {"bow": 6.0, "cabin": 6.0, "stern": 2.0}  # a hull side this large gets a hit slab (the stern's skirt is all small sides)
SKIN_DEPTH_M, SKIN_THIN_M = 0.8, 0.1  # how deep a hit slab reaches under the skin, and the least
SKIN_PROUD_M = 0.3  # a hit slab may stand this far past the hull's own box
SKIN_FILL, SKIN_SPLITS = 0.6, 1  # a side its slab fills less than this is cut in two, at most this many times over
BOX_WASTE = 1.75  # two fittings' hit boxes become one while the box round both holds under this many times their volume
PIPE_SIDES = 8  # a slender shell with at least this many sides is a pipe
PIPE_SLENDER = 3.0
SMALL_M = 1.2  # a fitting under this is mechanical clutter, painted dark
BURIED_M = 0.02
HIDDEN = "hidden_"  # a hidden face's role and material carry this (``drawn``)
HIDDEN_PUSH_M = 0.04  # a face this far out along its normal still inside another shell lies on it, turned into it
SLOTTED, SLOT_ROLE = "cabin", "slot"  # the chunk whose upper chines carry the slots, and their faces' role
SLOT_SUNK_M, SLOT_DEEP_M = 0.02, 1.5  # a hull face this far under an upper chine, and no further, lies in one of its slots
UNSEEN_TEXELS = 0.1  # how much of its true size a face shut inside the craft takes in the atlas


# --- shared helpers --------------------------------------------------------------------------------------------------------
def faceted(rings: Sequence[np.ndarray], paints: Material | Sequence, cap_start: Material | None = None,
            cap_end: Material | None = None) -> Mesh:
    """A solid skinned through closed rings of equal size, every face flat with its own corners so its edges stay hard.
    ``paints`` is one material, one per ring edge (edge k runs from corner k to k + 1), or such a list per segment; a
    ``None`` edge gets no faces. The rings may wind either way; a ``None`` cap leaves that end open."""
    rings = [np.asarray(ring, dtype=float).reshape(-1, 3) for ring in rings]
    n, segments = len(rings[0]), len(rings) - 1
    if isinstance(paints, Material):
        paints = [paints] * n
    per_segment = [list(paints)] * segments if not isinstance(paints[0], (list, tuple)) else [list(p) for p in paints]
    widest = max(rings, key=lambda ring: float(np.linalg.norm(_ring_normal(ring))))
    turned = float(_ring_normal(widest) @ (rings[-1].mean(axis=0) - rings[0].mean(axis=0))) < 0.0
    table: list[Material] = []
    verts: list[np.ndarray] = []
    faces: list[list[int]] = []
    mats: list[int] = []

    def add(poly: Sequence[np.ndarray], material: Material | None) -> None:
        if material is None:
            return
        if material not in table:
            table.append(material)
        base = sum(len(v) for v in verts)
        verts.append(np.asarray(poly[::-1] if turned else poly, dtype=float))
        for k in range(1, len(poly) - 1):
            faces.append([base, base + k, base + k + 1])
            mats.append(table.index(material))

    for (a, b), edge in zip(zip(rings[:-1], rings[1:], strict=True), per_segment, strict=True):
        for k in range(n):
            j = (k + 1) % n
            add([a[k], a[j], b[j], b[k]], edge[k])
    add(list(rings[0][::-1]), cap_start)
    add(list(rings[-1]), cap_end)
    mesh = Mesh(np.concatenate(verts), np.array(faces), np.array(mats), tuple(table))
    return mesh.face_subset(mesh.face_areas() > 1e-9)


def _ring_normal(ring: np.ndarray) -> np.ndarray:
    centre = ring.mean(axis=0)
    return np.cross(ring - centre, np.roll(ring, -1, axis=0) - centre).sum(axis=0)


def rect_ring(axis: int, at: float, lo: Sequence[float], hi: Sequence[float]) -> np.ndarray:
    """A rectangle standing across ``axis`` at ``at``; ``lo`` and ``hi`` bound it in the other two axes, in axis order."""
    a, b = [i for i in range(3) if i != axis]
    ring = np.zeros((4, 3))
    ring[:, axis] = at
    ring[:, a] = (lo[0], hi[0], hi[0], lo[0])
    ring[:, b] = (lo[1], lo[1], hi[1], hi[1])
    return ring


def block(lo: Sequence[float], hi: Sequence[float], material: Material) -> Mesh:
    """An axis-aligned box from its two corners."""
    lo, hi = np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)
    return box(tuple(hi - lo), material, tuple(0.5 * (lo + hi)))


def loft_solid(axis: int, rings: Sequence[np.ndarray]) -> Solid:
    """The burial volume of a loft whose convex sections stand across ``axis``."""
    rings = [np.asarray(ring, dtype=float) for ring in rings]
    others = [i for i in range(3) if i != axis]
    loft = LoftSolid(axis, tuple(float(ring[0, axis]) for ring in rings), tuple(ring[:, others] for ring in rings))
    points = np.concatenate(rings)
    return Solid(lambda p, m: loft.contains(p, m), (points.min(axis=0), points.max(axis=0)))


def box_of(points: np.ndarray, name: str, basis: np.ndarray | None = None) -> Collision:
    """The smallest box with the given axes (columns of ``basis``) round some points."""
    b = np.eye(3) if basis is None else np.asarray(basis, dtype=float)
    local = np.asarray(points, dtype=float).reshape(-1, 3) @ b
    lo, hi = local.min(axis=0), local.max(axis=0)
    return Collision("box", b @ (0.5 * (lo + hi)), size=tuple(hi - lo), basis=b, name=name)


def face_slabs(rings: Sequence[np.ndarray], names: Sequence[str | None], depth: float) -> list[Collision]:
    """A loft's flat sides as hit volumes: per ring edge with a name, one box lying in that side's plane, ``depth`` deep
    into the loft, so slanted faces are covered without a box standing proud of them."""
    rings = [np.asarray(ring, dtype=float) for ring in rings]
    n = len(rings[0])
    axis = np.concatenate(rings).mean(axis=0)
    out = []
    for k, name in enumerate(names):
        if name is None:
            continue
        j = (k + 1) % n
        face = np.concatenate([[ring[k], ring[j]] for ring in rings])
        along = rings[-1][k] + rings[-1][j] - rings[0][k] - rings[0][j]
        normal = np.cross(rings[0][j] - rings[0][k], along)
        normal /= np.linalg.norm(normal)
        if normal @ (face.mean(axis=0) - axis) < 0.0:
            normal = -normal
        u = along / np.linalg.norm(along)
        out.append(box_of(np.concatenate([face, face - depth * normal]), name, np.column_stack([u, normal, np.cross(u, normal)])))
    return out


def piece(name: str, group: str, meshes: Mesh | Sequence[Mesh], mass_kg: float, side: str = CENTRE, solid: Solid | None = None,
          collision: Sequence[Collision] = (), anchors: dict[str, Anchor] | None = None, fine: float = 1.0) -> Piece:
    mesh = meshes if isinstance(meshes, Mesh) else Mesh.concatenate(meshes)
    return Piece(Part(name, mesh, dict(anchors or {}), list(collision), mass_kg, group), solid, side, fine)


# --- the measured shells ---------------------------------------------------------------------------------------------------------
@cache
def measured() -> dict:
    """The measured shells (``tools/refview/ea_shuttle_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its table entry: ``side`` is ``c`` (astride the centre plane, its starboard half measured),
    ``r`` (one of a mirrored pair) or ``a`` (off centre with no twin)."""
    return tuple((entry, slabs.Shell.of(entry)) for entry in measured()["shells"])


def shell_named(name: str) -> slabs.Shell:
    return next(shell for entry, shell in shells() if entry["name"] == name)


def _box(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def chunk_of(z: float) -> str:
    """The break-up chunk a fitting at ``z`` goes with."""
    return CHUNKS[int(np.searchsorted(CHUNK_CUTS, z))]


def placing(entry: dict) -> tuple[str, str, str]:
    """Where a shell goes: its piece, the piece's chunk and side."""
    lo, hi = _box(entry)
    chunk = chunk_of(float(0.5 * (lo[2] + hi[2])))
    by_name = {"cheek": ("nose_pipes_r", "bow", RIGHT), "hood": ("hood", "bow", CENTRE), "spine": ("spine", "stern", CENTRE),
               "wing_plate": ("engine_r", "stern", RIGHT)}  # fmt: skip
    if entry["name"] in by_name:
        return by_name[entry["name"]]
    if entry["name"].startswith("hatch"):
        return "stern_plate", "stern", CENTRE
    if entry["side"] == "a":
        return "nose_blocks", "bow", LONE
    return (f"fittings_{chunk}", chunk, CENTRE) if entry["side"] == "c" else (f"fittings_{chunk}_r", chunk, RIGHT)


def is_pipe(entry: dict) -> bool:
    """A slender many-sided shell: a tube or a rail."""
    size = np.sort(_box(entry)[1] - _box(entry)[0])
    sides = max(len(o) for _, _, outlines in entry["slabs"] for o in outlines)
    return sides >= PIPE_SIDES and size[2] > PIPE_SLENDER * size[1]


def recess(shell: slabs.Shell) -> tuple[np.ndarray, np.ndarray] | None:
    """The box of a shell's sunk panel (the hood's window, an engine panel): the hollow its inner outlines leave."""
    u, v = slabs.PLANE_AXES[shell.axis]
    lo, hi = np.full(3, np.inf), np.full(3, -np.inf)
    for slab in shell.slabs:
        turn = [sum(float((f[:, 0] * np.roll(f[:, 1], -1) - f[:, 1] * np.roll(f[:, 0], -1)).sum()) for f in (o[:, :2], o[:, 2:])) for o in slab.outlines]
        rim = max(turn, key=abs)
        for o, area in zip(slab.outlines, turn, strict=True):
            if area * rim >= 0.0:
                continue  # an outer rim; a hollow runs the other way round
            for flat, t in ((o[:, :2], slab.t0), (o[:, 2:], slab.t1)):
                p = np.zeros((len(flat), 3))
                p[:, u], p[:, v], p[:, shell.axis] = flat[:, 0], flat[:, 1], t
                lo, hi = np.minimum(lo, p.min(axis=0)), np.maximum(hi, p.max(axis=0))
    return None if not np.isfinite(lo).all() else (lo, hi)


def _sunk(shell: slabs.Shell, tris: np.ndarray, floor: str, wall: str, rest: str) -> list[str]:
    """Roles for a shell with a sunk panel: its floor, its walls, and the rest of the shell."""
    box_ = recess(shell)
    if box_ is None:
        return [rest] * len(tris)
    lo, hi = box_[0] - 0.03, box_[1] + 0.03
    # The panel's floor is the hollow's end deeper in the shell.
    ends = shell.bounds()
    deep = box_[1][shell.axis] if box_[0][shell.axis] - ends[0][shell.axis] < ends[1][shell.axis] - box_[1][shell.axis] else box_[0][shell.axis]
    mid = tris.mean(axis=1)
    inside = np.all((np.abs(mid) * np.array([1.0, 0.0, 0.0]) + mid * np.array([0.0, 1.0, 1.0]) >= lo) & (np.abs(mid) * np.array([1.0, 0.0, 0.0])
                    + mid * np.array([0.0, 1.0, 1.0]) <= hi), axis=1)  # fmt: skip
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    across = (np.abs(n[:, shell.axis]) > 0.9 * np.linalg.norm(n, axis=1)) & (np.abs(mid[:, shell.axis] - deep) < 0.03)
    return [(floor if a else wall) if i else rest for i, a in zip(inside, across, strict=True)]


def roles(entry: dict, shell: slabs.Shell, tris: np.ndarray) -> list[str]:
    """Each triangle's surface role: the hull's grey, a panel's tone, dark mechanical parts, the window and the engine panels."""
    name = entry["name"]
    if name == "hood":
        return _sunk(shell, tris, "canopy_glass", "canopy_frame", "hull")
    if name == "wing_plate":
        return _sunk(shell, tris, "nozzle_throat", "nozzle", "hull_dark")
    if name in ("hull", "spine"):
        return ["hull"] * len(tris)
    if name == "cheek" or name.startswith("hatch_ring"):
        return ["hull_dark"] * len(tris)
    if name == "hatch_plate":
        return ["hull_panel"] * len(tris)
    size = _box(entry)[1] - _box(entry)[0]
    dark = is_pipe(entry) or float(size.max()) < SMALL_M
    return ["hull_dark" if dark else "hull_panel"] * len(tris)


def chine(tris: np.ndarray) -> tuple[np.ndarray, float, np.ndarray]:
    """The cabin's upper starboard chine: its outward normal, its plane's offset along it, and its corners."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.linalg.norm(normal, axis=1)
    normal /= np.maximum(area, 1e-12)[:, None]
    upper = np.flatnonzero((normal[:, 0] > 0.3) & (normal[:, 1] > 0.3) & (np.abs(normal[:, 2]) < 1e-3))
    # The chine is the largest flat side facing up and to starboard.
    planes = np.round(np.column_stack([normal[upper], (tris[upper, 0] * normal[upper]).sum(axis=1)]), 2)
    keys, index = np.unique(planes, axis=0, return_inverse=True)
    largest = int(np.argmax(np.bincount(index.reshape(-1), weights=area[upper])))
    return keys[largest, :3], float(keys[largest, 3]), tris[upper[index.reshape(-1) == largest]].reshape(-1, 3)


def in_slots(tris: np.ndarray) -> np.ndarray:
    """Which of the cabin's triangles line the slots cut into its upper chines: they are dark, as the approved paint has them."""
    out, level, face = chine(tris)
    frame = np.column_stack([(-out[1], out[0], 0.0), Z_AXIS])
    mid = tris.mean(axis=1)
    mid = np.abs(mid) * np.array([1.0, 0.0, 0.0]) + mid * np.array([0.0, 1.0, 1.0])  # the port chine through its mirror image
    depth = level - mid @ out
    under = np.all((mid @ frame > (face @ frame).min(axis=0)) & (mid @ frame < (face @ frame).max(axis=0)), axis=1)
    return under & (depth > SLOT_SUNK_M) & (depth < SLOT_DEEP_M)


def slot_normals(tris: np.ndarray, slots: np.ndarray) -> np.ndarray:
    """Per-corner normals for a flat-shaded chunk whose ``slots`` shade as the chine they are cut into, as the approved painted
    slots did. The game's clear coat lies over the whole hull at one sharpness, whatever the paint's roughness, so a slot's
    level floor would otherwise mirror the key light into a top view and read white, not dark."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    out = chine(tris)[0]
    out = out / np.linalg.norm(out)
    side = np.sign(tris[slots].mean(axis=1)[:, 0])
    normal[slots] = np.column_stack([side * out[0], np.full(len(side), out[1]), np.full(len(side), out[2])])
    return np.repeat(normal, 3, axis=0)


# --- meshes --------------------------------------------------------------------------------------------------------------------
def skin(entry: dict, shell: slabs.Shell, full: bool = False) -> np.ndarray:
    """A shell's triangles: thinned (T94) unless ``full``; a shell astride the centre plane as its two mirrored halves, without
    the wall between them."""
    slender = float(np.sort(_box(entry)[1] - _box(entry)[0])[1]) < LEAN_SLENDER_M  # a pipe or a rail keeps its roundness
    if full:
        tris = slabs.triangles(shell)
    else:
        tris = slabs.flat_sides(slabs.triangles(slabs.lean(shell, LEAN_FINE_M if slender else LEAN_CROSSED_M if entry["name"] == "cheek" else LEAN_TOL_M)))
        tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    if entry["side"] != "c":
        return tris
    half = tris[np.abs(tris[:, :, 0]).max(axis=1) > 1e-6]
    return np.concatenate([half, (half * MIRROR)[:, ::-1]])


def charted(tris: np.ndarray, unseen: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Atlas charts for one shell: a chart per large flat side of a big shell and one for all that is left; a fitting whole.
    ``unseen`` faces (a chunk's cut faces, shut inside the whole craft) get a sliver of the atlas."""
    if unseen is not None and unseen.any():
        chart, uv = charted(tris[~unseen])
        inner, inner_uv = slabs.facet_charts(tris[unseen], pack=True)
        charts, uvs = np.zeros(len(tris), dtype=int), np.zeros((len(tris), 3, 2))
        charts[~unseen], uvs[~unseen] = chart, uv
        charts[unseen], uvs[unseen] = inner + chart.max() + 1, UNSEEN_TEXELS * inner_uv
        return charts, uvs
    size = np.ptp(tris.reshape(-1, 3), axis=0)
    if float(size.max()) < CHART_LONG_M or float(size.min()) < CHART_THIN_M:
        return slabs.flat_chart(tris)
    chart, uv = slabs.facet_charts(tris, pack=True)
    area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    small = np.bincount(chart, weights=area)[chart] < CHART_SIDE_M2
    if small.any():
        _, uv[small] = slabs.flat_chart(tris[small])
        chart[small] = chart.max() + 1
    return np.unique(chart, return_inverse=True)[1].reshape(-1), uv


def material_of(style: Style, role: str) -> Material:
    """A role's material. The slots wear the window's dark glass made matte, so a sunk floor does not glint back at the eye. A
    hidden face's is its role's under a name of its own, so the drawn mesh can leave it out (``drawn``)."""
    if role.startswith(HIDDEN):
        material = material_of(style, role[len(HIDDEN) :])
        return replace(material, name=material.name + HIDDEN)
    if role not in (SLOT_ROLE, cabin.WELL_ROLE):
        return style.material(role)
    glass = style.material("canopy_glass")
    paint = glass if role == SLOT_ROLE else style.material("hull_dark")
    return replace(paint, name=f"{glass.name}_{'slot' if role == SLOT_ROLE else 'well'}", roughness=1.0)


def soup(style: Style, batches: Sequence[tuple[np.ndarray, list[str], np.ndarray]], chart_of: Callable = charted) -> Mesh:
    """Shells' triangles, each with its roles and its unseen faces, as one flat-shaded mesh with its atlas charts (``chart_of``:
    another craft's way of charting a shell)."""
    materials: list[Material] = []
    tris_all, index, charts, uvs = [], [], [], []
    base = 0
    for tris, names, unseen in batches:
        if not len(tris):
            continue
        for role in dict.fromkeys(names):
            if material_of(style, role) not in materials:
                materials.append(material_of(style, role))
        chart, uv = chart_of(tris, unseen)
        tris_all.append(tris)
        index.append(np.array([materials.index(material_of(style, role)) for role in names]))
        charts.append(chart + base)
        uvs.append(uv)
        base += int(chart.max()) + 1
    tris = np.concatenate(tris_all)
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.concatenate(index), tuple(materials), np.concatenate(charts),
                np.concatenate(uvs))  # fmt: skip


# --- what buries what, hit volumes ---------------------------------------------------------------------------------------------
def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table."""
    lo, hi = shell.bounds()
    if entry["side"] != "c":
        return Solid(lambda p, margin: slabs.contains(shell, p, margin), (lo, hi))
    # Measured on the starboard half: the port half answers through its mirror image.
    return Solid(lambda p, margin: slabs.contains(shell, np.abs(p) * np.array([1.0, 0.0, 0.0]) + p * np.array([0.0, 1.0, 1.0]), margin),
                 (lo * np.array([0.0, 1.0, 1.0]) - np.array([hi[0], 0.0, 0.0]), hi))  # fmt: skip


@cache
def _hiding() -> tuple[tuple[dict, Solid], ...]:
    return tuple((entry, solid_of(entry, shell)) for entry, shell in shells() if buries(entry))


def shut_in(entry: dict, tris: np.ndarray, margin: float = BURIED_M, push: float = 0.0) -> np.ndarray:
    """Which of a shell's triangles lie wholly inside another shell (a fitting's foot in the hull), ``margin`` deep: never seen,
    so they need no room in the atlas. With ``push``, whether they would, moved that far out along their own normal: a face
    lying on another shell and turned into it."""
    points = np.concatenate([tris, tris.mean(axis=1, keepdims=True), 0.5 * (tris + np.roll(tris, -1, axis=1))], axis=1)
    if push:
        normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        points = points + push * (normal / np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None])[:, None, :]
    flat = points.reshape(-1, 3)
    starboard = np.abs(flat) * np.array([1.0, 0.0, 0.0]) + flat * np.array([0.0, 1.0, 1.0])
    inside = np.zeros(len(flat), dtype=bool)
    for other, solid in _hiding():
        if other is not entry:
            # A shell of a mirrored pair stands for its twin too.
            inside |= solid.contains(flat if other["side"] == "a" else starboard, margin)
    return inside.reshape(len(tris), -1).all(axis=1)


def hide(mesh: Mesh, faces: np.ndarray) -> Mesh:
    """The mesh with the chosen ``faces`` marked hidden: they stay part of its shape and are not drawn (``drawn``)."""
    if not faces.any():
        return mesh
    twins = tuple(replace(m, name=m.name + HIDDEN) for m in mesh.materials)
    return replace(mesh, materials=mesh.materials + twins, face_material=mesh.face_material + len(mesh.materials) * faces)


def drawn(mesh: Mesh) -> Mesh:
    """A piece's mesh as the game draws it: without its hidden faces. The pieces keep them, so every shell stays closed for its
    sections, its chunk and its samples."""
    keep = np.array([not m.name.endswith(HIDDEN) for m in mesh.materials], dtype=bool)
    if keep.all():
        return mesh
    shown = mesh.face_subset(keep[mesh.face_material])
    index = np.cumsum(keep) - 1
    return replace(shown, face_material=index[shown.face_material], materials=tuple(m for m, k in zip(mesh.materials, keep, strict=True) if k))


def hidden(entry: dict, tris: np.ndarray) -> np.ndarray:
    """Faces the thinned mesh leaves out (Q125): buried deeper in another shell than the thinning may move its skin, or lying on
    another shell turned into it. Neither shows from outside."""
    return shut_in(entry, tris, LEAN_TOL_M) | shut_in(entry, tris, 0.0, HIDDEN_PUSH_M)


def buries(entry: dict) -> bool:
    """Whether a shell is big enough to hide what stands in it."""
    size = _box(entry)[1] - _box(entry)[0]
    return float(size.max()) >= 3.0 and float(np.sort(size)[1]) >= 1.0


def skin_slabs(tris: np.ndarray, name: str, least_m2: float) -> list[Collision]:
    """The hull's larger flat sides as hit volumes: a slab lying under each, so its slanted chines are covered without a box
    standing proud of them. A side astride the centre plane is one slab, any other a pair."""
    chart, _ = slabs.facet_charts(tris)
    area = _areas(tris)
    out = []
    bounds = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    for c in np.flatnonzero(np.bincount(chart, weights=area) >= least_m2):
        faces = tris[chart == c]
        n = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0]).sum(axis=0)
        n /= np.linalg.norm(n)
        centred = abs(n[0]) < 1e-3
        if not centred and float(faces.reshape(-1, 3)[:, 0].mean()) < 0.0:
            continue  # the starboard side's twin, added below
        for part in _slab_parts(faces, n, bounds, centred):
            points = part.reshape(-1, 3)
            if centred:
                points = np.concatenate([points, points * MIRROR])
            e1 = _slab_frame(part, n, bounds, centred)[0]
            basis = np.column_stack([e1, np.cross(n, e1), n])
            # No deeper than the wall is thick there: the stern's skirt is a thin wall, and a slab through it would stand outside.
            behind = [_wall(tris, face.mean(axis=0), -n) for face in part]
            depth = float(np.clip(min(behind), SKIN_THIN_M, SKIN_DEPTH_M))
            sunk = np.concatenate([points, points - depth * n])
            if centred:
                out.append(box_of(sunk, f"{name}{len(out)}", basis))
            else:
                k = len(out)
                out += [box_of(sunk, f"{name}r_{k}", basis), box_of(sunk * MIRROR, f"{name}l_{k}", basis * MIRROR[:, None] * np.array([-1.0, 1.0, 1.0]))]
    return out


def _areas(tris: np.ndarray) -> np.ndarray:
    return 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)


def _slab_frame(faces: np.ndarray, n: np.ndarray, bounds: tuple[np.ndarray, np.ndarray], centred: bool) -> tuple[np.ndarray, np.ndarray]:
    """The way a side's slab lies (its first edge) and the side flattened into that frame."""
    points = faces.reshape(-1, 3)
    if centred:
        points = np.concatenate([points, points * MIRROR])
    # Square to one of the side's own edges or level with one of the ship's axes: the smallest box that stays inside the
    # craft's own (a slab laid askew on the flared skirt would stand out past the stern).
    edges = (np.roll(faces, -1, axis=1) - faces).reshape(-1, 3)
    edges = edges[np.linalg.norm(edges, axis=1) > 0.2]
    level = [np.cross(n, a) for a in np.eye(3) if np.linalg.norm(np.cross(n, a)) > 0.2]
    best = None
    for e1 in (*edges, *level):
        e1 = e1 - (e1 @ n) * n
        e1 /= np.linalg.norm(e1)
        frame = np.column_stack([e1, np.cross(n, e1)])
        flat = points @ frame
        corners = np.array([[u, v] for u in (flat[:, 0].min(), flat[:, 0].max()) for v in (flat[:, 1].min(), flat[:, 1].max())]) @ frame.T
        corners += (points[0] @ n) * n
        proud = float(max((bounds[0] - corners.min(axis=0)).max(), (corners.max(axis=0) - bounds[1]).max(), 0.0))
        cost = (proud > SKIN_PROUD_M, float(np.ptp(flat, axis=0).prod()))
        if best is None or cost < (best[0][0], best[0][1] - 1e-9):
            best = (cost, e1, flat)
    return best[1], best[2]


def _slab_parts(faces: np.ndarray, n: np.ndarray, bounds: tuple[np.ndarray, np.ndarray], centred: bool, depth: int = 0) -> list[np.ndarray]:
    """A side cut into pieces a slab each fills well: a tapered side's one slab would stand out in the air past its slant."""
    e1, flat = _slab_frame(faces, n, bounds, centred)
    fill = float(_areas(faces).sum()) / float(np.ptp(flat, axis=0).prod())
    if fill >= SKIN_FILL or depth >= SKIN_SPLITS:
        return [faces]
    way = np.cross(n, e1)
    axis = e1 if np.ptp(flat[:, 0]) >= np.ptp(flat[:, 1]) else way
    mid = 0.5 * float((faces.reshape(-1, 3) @ axis).min() + (faces.reshape(-1, 3) @ axis).max())
    halves = [_clip(faces, axis * sign, mid * sign) for sign in (1.0, -1.0)]
    return [p for h in halves if len(h) for p in _slab_parts(h, n, bounds, centred, depth + 1)]


def _clip(tris: np.ndarray, normal: np.ndarray, at: float) -> np.ndarray:
    """The part of a flat patch on the side of the plane ``normal . p >= at``."""
    out = []
    for tri in tris:
        d = tri @ normal - at
        ring = []
        for i in range(3):
            j = (i + 1) % 3
            if d[i] >= 0.0:
                ring.append(tri[i])
            if d[i] * d[j] < 0.0:
                ring.append(tri[i] + d[i] / (d[i] - d[j]) * (tri[j] - tri[i]))
        out += [[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]
    return np.array(out).reshape(-1, 3, 3)


def _wall(tris: np.ndarray, at: np.ndarray, way: np.ndarray) -> float:
    """How far along ``way`` from ``at`` the skin's next face lies (inf: none)."""
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(way, e2)
    det = (e1 * p).sum(axis=1)
    ok = np.abs(det) > 1e-12
    inv = 1.0 / np.where(ok, det, 1.0)
    s = at - tris[:, 0]
    u = (s * p).sum(axis=1) * inv
    q = np.cross(s, e1)
    v = (q @ way) * inv
    t = (e2 * q).sum(axis=1) * inv
    hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-3)
    return float(t[hit].min()) if hit.any() else float("inf")


def merged(boxes: list[tuple[np.ndarray, np.ndarray]]) -> list[tuple[np.ndarray, np.ndarray]]:
    """Axis-aligned boxes with neighbours made one wherever the box round two holds little but them (a row of clamps)."""
    boxes = list(boxes)
    volume = lambda b: float(np.prod(np.maximum(b[1] - b[0], 1e-3)))  # noqa: E731
    while True:
        best = None
        for i in range(len(boxes)):
            for j in range(i + 1, len(boxes)):
                both = (np.minimum(boxes[i][0], boxes[j][0]), np.maximum(boxes[i][1], boxes[j][1]))
                waste = volume(both) / (volume(boxes[i]) + volume(boxes[j]))
                if waste <= BOX_WASTE and (best is None or waste < best[0]):
                    best = (waste, i, j, both)
        if best is None:
            return boxes
        _, i, j, both = best
        boxes = [b for k, b in enumerate(boxes) if k not in (i, j)] + [both]


def fitting_boxes(members: Sequence[tuple[dict, slabs.Shell]], centre: bool) -> list[Collision]:
    """Hit boxes for a piece's fittings: one round each shell of ``BOX_MIN_M`` or more, neighbours merged; a shell lying askew
    keeps its own turned box. A centre piece's boxes straddle the centre plane or come as a named pair."""
    square, out = [], []
    for entry, shell in members:
        lo, hi = shell.bounds()
        if float((hi - lo).max()) < BOX_MIN_M:
            continue
        if "frame" in entry:
            # The measured frame is square to a fraction of a millimetre; a hit box needs it exactly so.
            u, _, vt = np.linalg.svd(shell.frame.T)
            out.append(box_of(slabs.triangles(shell).reshape(-1, 3), f"turned{len(out)}", u @ vt))
        else:
            square.append((lo, hi))
    for k, (lo, hi) in enumerate(merged(square)):
        if centre and lo[0] > 1e-6:  # clear of the centre plane: itself and its mirror image
            out += [box_of(np.array([lo, hi]), f"box_r_{k}"), box_of(np.array([lo, hi]) * MIRROR, f"box_l_{k}")]
        else:
            if centre:
                lo = lo * np.array([0.0, 1.0, 1.0]) - np.array([hi[0], 0.0, 0.0])
            out.append(box_of(np.array([lo, hi]), f"box{k}"))
    return out


def reach(tris: np.ndarray, at: Sequence[float], way: Sequence[float]) -> float:
    """How far along ``way`` from ``at`` the farthest face on that line lies: where a lamp or a port sits on the skin."""
    o, d = np.asarray(at, dtype=float), np.asarray(way, dtype=float)
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(d, e2)
    det = (e1 * p).sum(axis=1)
    ok = np.abs(det) > 1e-12
    inv = 1.0 / np.where(ok, det, 1.0)
    s = o - tris[:, 0]
    u = (s * p).sum(axis=1) * inv
    q = np.cross(s, e1)
    v = (q @ d) * inv
    t = (e2 * q).sum(axis=1) * inv
    hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0)
    if not hit.any():
        raise ValueError(f"no face on the line from {at} along {way}")
    return float(t[hit].max())


@cache
def whole() -> np.ndarray:
    """Every shell's whole table as triangles, both sides of the craft: what the hardpoints are placed against."""
    out = []
    for entry, shell in shells():
        tris = skin(entry, shell, full=True)
        out.append(tris)
        if entry["side"] == "r":
            out.append((tris * MIRROR)[:, ::-1])
    return np.concatenate(out)


def on_skin(at: Sequence[float], way: Sequence[float]) -> np.ndarray:
    """The outermost point of the craft on the line through ``at`` along ``way``."""
    return np.asarray(at, dtype=float) + reach(whole(), at, way) * np.asarray(way, dtype=float)


# --- the pieces ----------------------------------------------------------------------------------------------------------------
CHUNK_SPANS = tuple(zip((-np.inf, *CHUNK_CUTS), (*CHUNK_CUTS, np.inf), strict=True))


def _area(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


def hull_skin(span: tuple[float, float], full: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """One chunk of the hull, closed where it meets the next, and which triangles close it."""
    entry = next(e for e, _ in shells() if e["name"] == "hull")
    return slabs.cut(skin(entry, shell_named("hull"), full), 2, *span)


@cache
def masses() -> dict[str, float]:
    """Each piece's mass (kg; a side piece's is one side's), the hull's shared out by measured skin."""
    area = {f"hull_{chunk}": _area(hull_skin(span, full=True)[0]) for chunk, span in zip(CHUNKS, CHUNK_SPANS, strict=True)}
    for entry, shell in shells():
        if entry["name"] != "hull":
            name = placing(entry)[0]
            area[name] = area.get(name, 0.0) + slabs.skin_area(shell) * (2.0 if entry["side"] == "c" else 1.0)
    total = sum(a * (2.0 if name.endswith("_r") else 1.0) for name, a in area.items())
    return {name: round(HULL_MASS_KG * a / total, 1) for name, a in area.items()}


def hull_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The hull in its three chunks."""
    entry = next(e for e, _ in shells() if e["name"] == "hull")
    inside = solid_of(entry, shell_named("hull"))  # each chunk buries by the whole hull, so the faces a cut closes stay unseen
    out = []
    for chunk, span in zip(CHUNKS, CHUNK_SPANS, strict=True):
        (tris, shut), table = hull_skin(span, full), hull_skin(span, full=True)[0]
        lo, hi = table.reshape(-1, 3).min(axis=0), table.reshape(-1, 3).max(axis=0)
        slots = in_slots(tris) if chunk == SLOTTED else np.zeros(len(tris), dtype=bool)
        open_ = cabin.floors(tris, slots, chine(tris)[0]) if slots.any() else slots
        kinds = [HIDDEN + SLOT_ROLE if o else SLOT_ROLE if s else cabin.CABIN_ROLE if c else "hull" for o, s, c in zip(open_, slots, cabin.in_cabin(tris), strict=True)]
        unseen = shut | shut_in(entry, tris)
        if slots.any():  # the slots stand open to the space inside; their floors stay as hidden faces, so the hull keeps its shape
            wells = cabin.wells()
            tris, kinds = np.concatenate([tris, wells]), kinds + [cabin.WELL_ROLE] * len(wells)
            slots, unseen = (np.concatenate([a, np.ones(len(wells), dtype=bool)]) for a in (slots, unseen))  # one dark tone: a sliver of the atlas does
        mesh = soup(style, [(tris, kinds, unseen)])
        if slots.any():
            mesh = replace(mesh, vertex_normal=slot_normals(tris, slots))
        # A box down the middle, inside the chines: it closes the hit volumes where a chunk breaks off.
        # It stops at the hatch: only the stern flaps, far off the axis, stand behind it.
        top = min(float(hi[2]), float(shell_named("hatch_plate").bounds()[1][2]))
        core = box_of(np.array([[-0.4 * hi[0], 0.6 * lo[1], lo[2]], [0.4 * hi[0], 0.6 * hi[1], top]]), "core")
        out.append(piece(f"hull_{chunk}", chunk, mesh, masses()[f"hull_{chunk}"], solid=inside,
                         collision=[*skin_slabs(table, "skin_", SKIN_SIDE_M2[chunk]), core]))  # fmt: skip
    return out


def engine_slot() -> tuple[str, tuple[float, float, float], tuple[float, float], tuple[str, ...], dict[str, float]]:
    """The starboard engine panel's opening as the plumes' mouth (``ea_shuttles.Craft.mouths``): a slot lower at its outer end."""
    plate = shell_named("wing_plate")
    hole = min(plate.slabs[-1].outlines, key=lambda o: float(np.ptp(o[:, 0])))[:, 2:]
    (x0, y0), (x1, y1) = hole.min(axis=0), hole.max(axis=0)
    inner, outer = (float(np.ptp(hole[np.abs(hole[:, 0] - x) < 0.01][:, 1])) for x in (x0, x1))
    return ("r_slot", (float(0.5 * (x0 + x1)), float(0.5 * (y0 + y1)), float(plate.bounds()[1][2])), (float(0.5 * (x1 - x0)), 0.25 * (inner + outer)), ("r",),
            {"corner_m": 0.12, "taper": outer / inner})


ENGINE_SLOT = engine_slot()


def anchors_of(name: str) -> dict[str, Anchor]:
    """The hardpoints a piece carries, read off the table."""
    if name == "hood":
        return {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}
    if name == "stern_plate":
        return {"hatch": Anchor((0.0, AXIS_Y, shell_named("hatch_plate").bounds()[1][2]), Z_AXIS)}
    if name == "engine_r":
        plate = shell_named("wing_plate")
        lo, hi = recess(plate) or plate.bounds()
        x = float(0.5 * (lo[0] + hi[0]))
        return {"main": Anchor((x, AXIS_Y, float(plate.bounds()[1][2])), Z_AXIS), "centre": Anchor((x, AXIS_Y, float(plate.bounds()[0][2]) - 1.0))}
    if name == "fittings_stern":
        tops = [shell.bounds()[1] for entry, shell in shells() if placing(entry)[0] == name]
        top = max(tops, key=lambda hi: hi[1])
        return {"top": Anchor((0.0, float(top[1]), float(top[2]) - 0.5), Y_AXIS)}
    return {}


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every piece of the shuttle (centre pieces and the starboard of each pair); ``full``: built from the whole table, the
    skin the thinned build is checked against."""
    groups: dict[str, list[tuple[dict, slabs.Shell]]] = {}
    for entry, shell in shells():
        if entry["name"] != "hull":
            groups.setdefault(placing(entry)[0], []).append((entry, shell))
    out = hull_pieces(style, full)
    for name, members in groups.items():
        _, chunk, side = placing(members[0][0])
        batches = []
        for entry, shell in members:
            tris = skin(entry, shell, full)
            kinds = [cabin.CABIN_ROLE if inside and kind == "hull" else kind for kind, inside in zip(roles(entry, shell, tris), cabin.in_cabin(tris), strict=True)]
            if not full:
                kinds = [HIDDEN + kind if gone else kind for kind, gone in zip(kinds, hidden(entry, tris), strict=True)]
            batches.append((tris, kinds, shut_in(entry, tris)))
        hiding = [solid_of(entry, shell) for entry, shell in members if buries(entry)]
        solid = None if not hiding else hiding[0] if len(hiding) == 1 else union(*hiding)
        out.append(piece(name, chunk, soup(style, batches), masses()[name], side, solid=solid, collision=fitting_boxes(members, side == CENTRE),
                         anchors=anchors_of(name), fine=0.7))  # fmt: skip
    return out

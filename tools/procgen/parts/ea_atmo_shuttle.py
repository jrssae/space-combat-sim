"""Parts of the Earth Alliance atmospheric shuttle, the Kestrel, 29 m long and 51.6 m across the wings (M10-T57, rebuilt in T97;
docs/design-references.md, "EA atmospheric shuttle"; docs/assets-civilian.md, "Kestrel: the rebuild").

Every part is a shell measured off the reference's own (``tools/refview/ea_atmo_shuttle_measure.py`` writes
``ea_atmo_shuttle_data.json``): the lens-shaped lifting body, the canopy hump along its back with the windshield at its front, an
intake hump on each shoulder, a swept wing each side rising to its tip, the fin and the tailplane across its top, three engine
nacelles with a hollow nozzle each, and on each engine a forked vane above and below it with the struts that carry them.

Each shell is a stack of slabs (``parts/slabs.py``), as the crew shuttle's are; the mesh is built from the thinned table (T94,
``slabs.lean``), while the burial volumes, the hit volumes and the masses keep the whole of it.

Frame (metres, the built size): x to starboard, y up, z aft from the nose tip (z = 0), x and y centred on the reference model's
box. Right pieces are mirrored by the pipeline; a shell astride the centre plane is measured on its starboard half and mirrored
here. The vanes and their struts stand on their engines' axes, mirrored, though the reference has them 0.12 to 0.19 m to starboard
(the maintainer, 2026-12-03): the centre engine's set is one piece, each outer engine's rides on its nacelle.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import CENTRE, RIGHT, Piece
from ..core.geometry import Material, Mesh
from ..styles import Style
from . import Anchor, Collision, flat_fill, slabs
from .braking_nozzles import BrakingNozzle
from .ea_shuttle import CHART_LONG_M, CHART_SIDE_M2, CHART_THIN_M, HIDDEN, MIRROR, X_AXIS, Y_AXIS, Z_AXIS, box_of, drawn, material_of, piece, reach, recess, soup
from .solids import Solid, union

LENGTH_M = 29.0
DATA = Path(__file__).with_name("ea_atmo_shuttle_data.json")
HULL_MASS_KG = 115_704.5  # T69's mass at 29 m, shared out by each shell's measured skin
EYE = (0.0, 0.708, 2.862)  # the pilot's eye under the canopy, close behind the windshield's middle pane
LEAN_TOL_M = 0.003  # the thinned mesh strays this far from the table at most
LEAN_TOLS = {"canopy": 0.01}  # the canopy is the one shell the reference draws in many small faces: the recipe's centimetre
SEAM_SNAP_M = 0.002  # a corner this near the centre plane lies on it: no sliver a millimetre wide along the mirrored seam
BURIED_M = 0.02
HIDDEN_PUSH_M = 0.04  # a face this far out along its normal still inside another shell lies on it, turned into it
UNSEEN_TEXELS = 0.1  # how much of its true size a face shut inside the craft takes in the atlas
WINDSHIELD_Z = 2.95  # the canopy's front slope, forward of this, holds the windshield's three panes
WINDSHIELD_FACING = -0.2  # a canopy face looking forward at least this much may be glass
# The hull's faces that stand in or before the cockpit: painted as the rest, on a material of their own that the cockpit view leaves out.
CABIN_ROLE, CABIN_X, CABIN_Z = "canopy_hull", 1.95, (1.7, 3.9)
PANE_DEPTH_M = 0.02  # a windshield face this far inside its section's convex outline is a pane, sunk into the solid front
WINDSHIELD_UP = (0.0, 0.5**0.5, 0.5**0.5)  # up the windshield's solid front, which leans 45 degrees
WINDSHIELD_OUT = (0.0, 0.5**0.5, -(0.5**0.5))  # the way it faces
WINDSHIELD_SQUARE = 0.5  # a face turned at least this much (cosine) the front's way is part of it
ROOT_PORT_X = 12.47  # the side thruster, just outboard of the body's rim on the wing's root (M10 Q93)
LIFT_PORT_X = ROOT_PORT_X + 0.9  # the lift thrusters beside it (M10 Q97)
WING_JOINT_X = 10.77  # where a wing turns up when it folds (M10-T17): inside the body's rim
RETRO = (2.27, -0.247, 0.908)  # where the braking jets' line meets the nose's rim, each side (on the skin, ``retro``)
BRAKE = BrakingNozzle((RETRO[0], RETRO[1], 0.56), 0.22, 1.4, foot=2.0)  # and the nozzles that stand out of it there
NOSE_PORTS_Z = 1.13  # the nose's side, up and down thrusters
ENGINE_SPLIT_M = 0.34  # the centre engine is two pods this far either side of its axis
BODY_JOINT_Z = 15.87  # where the body chunk breaks away
# Hit volumes: the body as patches of its skin, a box each lying on it and reaching in towards the middle.
BODY_RUNS_Z = (0.0, 2.5, 6.0, 10.5, 15.5, 21.8)
BODY_SECTORS_DEG = (-90.0, -45.0, -12.0, 12.0, 45.0, 90.0)  # starboard, keel to crown, round the rim's line
BODY_SLAB = 0.35  # how far towards the body's middle a patch's box reaches, as a share
SPINE_RUNS_Z = (2.0, 4.0, 8.0, 13.0, 20.4)
INTAKE_RUNS_Z = (10.4, 15.0, 20.1)
FIN_RUNS_Z = (14.4, 18.5, 21.5, 24.9)
WING_RUNS_X = (10.5, 13.3, 16.8, 20.3, 23.2, 25.9)
VANE_PARTS = ("vane_", "strut_", "brace_")  # the vanes, their middle struts and their side struts
TAIL_ROOT_X = 0.9  # the tailplane's middle box spans the fin's top; the rest are a pair of halves


# --- the measured shells ---------------------------------------------------------------------------------------------------------
@cache
def measured() -> dict:
    """The measured shells (``tools/refview/ea_atmo_shuttle_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its table entry: ``side`` is ``c`` (astride the centre plane, its starboard half measured),
    ``r`` (one of a mirrored pair, the port one built by the pipeline), ``p`` (one of a pair either side of the centre plane in one
    piece: the centre engine's side struts) or ``a`` (no twin: built where it sits)."""
    return tuple((entry, slabs.Shell.of(entry)) for entry in measured()["shells"])


def entry_named(name: str) -> tuple[dict, slabs.Shell]:
    return next((entry, shell) for entry, shell in shells() if entry["name"] == name)


def _box(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def placing(entry: dict) -> tuple[str, str, str]:
    """Where a shell goes: its piece, the piece's chunk and side."""
    by_name = {"body": ("body", "body", CENTRE), "canopy": ("spine", "body", CENTRE), "intake": ("intake_r", "body", RIGHT),
               "wing": ("wing_r", "wing_r", RIGHT), "fin": ("fin", "tail", CENTRE), "tailplane": ("tailplane", "tail", CENTRE),
               "nacelle_c": ("engine_c", "engines", CENTRE)}  # fmt: skip
    if entry["name"] in by_name:
        return by_name[entry["name"]]
    if entry["name"].startswith(VANE_PARTS) and entry["side"] in "cp":
        return "vanes", "engines", CENTRE  # the centre engine's vanes and struts
    return "engine_r", "engines", RIGHT  # the outer nacelle with its vanes and struts


# --- the axes the hardpoints hang on -------------------------------------------------------------------------------------------
def engine_axis(name: str = "nacelle") -> tuple[float, float]:
    """An engine's axis (x, y): the middle of its nacelle's box."""
    lo, hi = _box(entry_named(name)[0])
    return float(0.5 * (lo[0] + hi[0])) if name == "nacelle" else 0.0, float(0.5 * (lo[1] + hi[1]))


ENGINE_X, ENGINE_Y = engine_axis()
BODY_END_Z = float(_box(entry_named("body")[0])[1][2])


def nozzle() -> tuple[np.ndarray, np.ndarray]:
    """The outer nozzle's hollow (its box): where the exhaust leaves."""
    found = recess(entry_named("nacelle")[1])
    assert found is not None, "the nacelle's nozzle is hollow"
    return found


def throat_r() -> float:
    """The nozzle's narrowest radius: the plume's."""
    shell = entry_named("nacelle")[1]
    return min(0.5 * float(np.ptp(min(s.outlines, key=lambda o: np.ptp(o[:, 2]))[:, 2])) for s in shell.slabs if len(s.outlines) > 1)


ENGINE_EXIT_R = throat_r()
# The three round nozzles, a plume each (``ea_shuttles.Craft.mouths``): the middle one is two pods'.
MOUTHS = (("r_engine", (ENGINE_X, ENGINE_Y, float(nozzle()[1][2])), (ENGINE_EXIT_R, ENGINE_EXIT_R), ("r",), {}),
          ("middle", (0.0, ENGINE_Y, float(nozzle()[1][2])), (ENGINE_EXIT_R, ENGINE_EXIT_R), ("cl", "cr"), {}))


def rim_y(z: float) -> float:
    """The height of the body's rim at ``z``: where its section is widest."""
    entry, shell = entry_named("body")
    for slab in shell.slabs:
        if slab.t0 <= z <= slab.t1:
            f = (z - slab.t0) / max(slab.t1 - slab.t0, 1e-9)
            ring = max(((1.0 - f) * o[:, :2] + f * o[:, 2:] for o in slab.outlines), key=len)
            return float(ring[int(np.argmax(ring[:, 0])), 1])
    raise ValueError(f"z {z} is off the body")


EDGE_Y = rim_y(1.0)


# --- meshes --------------------------------------------------------------------------------------------------------------------
def skin(entry: dict, shell: slabs.Shell, full: bool = False) -> np.ndarray:
    """A shell's triangles: thinned (T94) unless ``full``; a shell astride the centre plane as its two mirrored halves, without
    the wall between them."""
    if full:
        tris = slabs.triangles(shell)
    else:
        tris = slabs.flat_sides(slabs.triangles(slabs.lean(shell, LEAN_TOLS.get(entry["name"], LEAN_TOL_M))))
        tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    if entry["side"] == "p":
        return np.concatenate([tris, (tris * MIRROR)[:, ::-1]])
    if entry["side"] != "c":
        return tris
    tris = tris.copy()
    tris[..., 0] = np.where(np.abs(tris[..., 0]) < SEAM_SNAP_M, 0.0, tris[..., 0])
    half = tris[(np.abs(tris[:, :, 0]).max(axis=1) > 1e-6) & (np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) > 1e-9)]
    return np.concatenate([half, (half * MIRROR)[:, ::-1]])


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _nozzle_roles(shell: slabs.Shell, tris: np.ndarray) -> list[str]:
    """A nacelle's roles: the nozzle's floor glows, its wall is the nozzle's metal, the rest dark."""
    lo, hi = recess(shell)
    lo, hi = lo - 0.03, hi + 0.03
    mid = tris.mean(axis=1)
    mid = np.abs(mid) * np.array([1.0, 0.0, 0.0]) + mid * np.array([0.0, 1.0, 1.0])  # a nacelle measured on its starboard half
    inside = np.all((mid >= lo) & (mid <= hi), axis=1)
    floor = (np.abs(_normals(tris)[:, 2]) > 0.9) & (np.abs(mid[:, 2] - (lo[2] + 0.03)) < 0.03)
    return ["nozzle_throat" if f else "nozzle" if i else "hull_dark" for i, f in zip(inside, floor, strict=True)]


def _boxed(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Charts for a curved shell's small faces: one per direction they face (up, down, either side, fore, aft), each seen square
    on from that direction, so a smooth run of faces stays one picture and no face lies over another in the atlas."""
    n = _normals(tris)
    axis = np.argmax(np.abs(n), axis=1)
    group = 2 * axis + (n[np.arange(len(n)), axis] > 0.0)
    plane = np.array([[2, 1], [0, 2], [0, 1]])[axis]  # the other two axes, for each face
    uv = np.take_along_axis(tris, np.broadcast_to(plane[:, None, :], (len(tris), 3, 2)), axis=2)
    return np.unique(group, return_inverse=True)[1].reshape(-1), uv


def charted(tris: np.ndarray, unseen: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Atlas charts for one shell: a chart per large flat side, the small faces of a curved skin by the way they face; faces shut
    inside the craft a sliver of the atlas."""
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
        boxed, uv[small] = _boxed(tris[small])
        chart[small] = chart.max() + 1 + boxed
    return np.unique(chart, return_inverse=True)[1].reshape(-1), uv


def _front_chart(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The windshield's solid front as one chart, seen square on to its slope: its facets lean either side of 45 degrees, and
    charted by the way each faces they would alternate between two pictures and read as blotches."""
    uv = np.stack([tris[:, :, 0], tris @ np.asarray(WINDSHIELD_UP)], axis=2)
    return np.zeros(len(tris), dtype=int), uv


def _charter(fronts: list[np.ndarray]) -> Callable:
    """A piece's way of charting its batches: the windshield's front (``fronts``, by identity) as one chart, the rest ``charted``."""

    def chart_of(tris: np.ndarray, unseen: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        return _front_chart(tris) if any(tris is f for f in fronts) else charted(tris, unseen)

    return chart_of


def _hull_2d(points: np.ndarray) -> np.ndarray:
    """The convex outline round points in a plane, anticlockwise."""
    pts = np.unique(np.round(points, 6), axis=0)
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]

    def chain(seq: np.ndarray) -> list[np.ndarray]:
        out: list[np.ndarray] = []
        for q in seq:
            while len(out) >= 2 and np.cross(np.append(out[-1] - out[-2], 0.0), np.append(q - out[-2], 0.0))[2] <= 0.0:
                out.pop()
            out.append(q)
        return out

    lower, upper = chain(pts), chain(pts[::-1])
    return np.array(lower[:-1] + upper[:-1])


def _sunk(shell: slabs.Shell, points: np.ndarray) -> np.ndarray:
    """Which points of the canopy (measured across z, on its starboard half) lie sunk into it: deeper than ``PANE_DEPTH_M``
    inside the convex outline of the canopy's section where they stand. On the windshield that is the three panes, not the
    face, the frames and the posts round them."""
    out = np.zeros(len(points), dtype=bool)
    for k, p in enumerate(points):
        slab = next((sl for sl in shell.slabs if sl.t0 - 1e-9 <= p[2] <= sl.t1 + 1e-9), None)
        if slab is None:
            continue
        f = (p[2] - slab.t0) / max(slab.t1 - slab.t0, 1e-9)
        corners = np.concatenate([o[:, :2] * (1.0 - f) + o[:, 2:] * f for o in slab.outlines])
        ring = _hull_2d(np.concatenate([corners, corners * MIRROR[:2]]))
        edge = np.roll(ring, -1, axis=0) - ring
        to_p = p[:2] - ring
        inside = (edge[:, 0] * to_p[:, 1] - edge[:, 1] * to_p[:, 0]) / np.linalg.norm(edge, axis=1)
        out[k] = float(inside.min()) > PANE_DEPTH_M
    return out


def roles(entry: dict, shell: slabs.Shell, tris: np.ndarray) -> list[str]:
    """Each triangle's surface role: the fleet grey, panels on the edges, the windshield, the intakes' mouths, the dark engines
    and vanes with their glowing nozzles."""
    name, n, mid = entry["name"], _normals(tris), tris.mean(axis=1)
    if name == "body":
        inside = (np.abs(tris[:, :, 0]).max(axis=1) < CABIN_X) & (tris[:, :, 2].min(axis=1) > CABIN_Z[0]) & (tris[:, :, 2].max(axis=1) < CABIN_Z[1]) & (n[:, 1] > 0.0)
        return ["hull_dark" if a and z > BODY_END_Z - 0.01 else CABIN_ROLE if c else "hull"
                for a, z, c in zip(n[:, 2] > 0.9, mid[:, 2], inside, strict=True)]
    if name == "canopy":
        glass = (mid[:, 2] < WINDSHIELD_Z) & (n[:, 2] < WINDSHIELD_FACING)
        glass[glass] = _sunk(shell, mid[glass])
        return ["canopy_glass" if g else CABIN_ROLE if z < WINDSHIELD_Z else "hull" for g, z in zip(glass, mid[:, 2], strict=True)]
    if name == "intake":
        return ["interior" if f < -0.7 else "hull" for f in n[:, 2]]
    if name in ("wing", "tailplane"):
        return ["hull" if abs(up) > 0.5 else "hull_panel" for up in n[:, 1]]
    if name == "fin":
        return ["hull_panel"] * len(tris)
    if name.startswith("nacelle"):
        return _nozzle_roles(shell, tris)
    return ["hull_dark"] * len(tris)


# --- what buries what ----------------------------------------------------------------------------------------------------------
def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table."""
    lo, hi = shell.bounds()
    if entry["side"] not in "cp":
        return Solid(lambda p, margin: slabs.contains(shell, p, margin), (lo, hi))
    return Solid(lambda p, margin: slabs.contains(shell, np.abs(p) * np.array([1.0, 0.0, 0.0]) + p * np.array([0.0, 1.0, 1.0]), margin),
                 (lo * np.array([0.0, 1.0, 1.0]) - np.array([hi[0], 0.0, 0.0]), hi))  # fmt: skip


def buries(entry: dict) -> bool:
    """Whether a shell is big enough to hide what stands in it."""
    size = _box(entry)[1] - _box(entry)[0]
    return float(size.max()) >= 3.0 and float(np.sort(size)[1]) >= 1.0


@cache
def _hiding() -> tuple[tuple[dict, Solid], ...]:
    return tuple((entry, solid_of(entry, shell)) for entry, shell in shells() if buries(entry))


def shut_in(entry: dict, tris: np.ndarray, margin: float = BURIED_M, push: float = 0.0) -> np.ndarray:
    """Which of a shell's triangles lie wholly inside another shell, ``margin`` deep: never seen, so they need no room in the
    atlas. With ``push``, whether they would, moved that far out along their own normal: a face lying on another shell."""
    points = np.concatenate([tris, tris.mean(axis=1, keepdims=True), 0.5 * (tris + np.roll(tris, -1, axis=1))], axis=1)
    if push:
        points = points + push * _normals(tris)[:, None, :]
    flat = points.reshape(-1, 3)
    starboard = np.abs(flat) * np.array([1.0, 0.0, 0.0]) + flat * np.array([0.0, 1.0, 1.0])
    inside = np.zeros(len(flat), dtype=bool)
    for other, solid in _hiding():
        if other is not entry:
            inside |= solid.contains(flat if other["side"] == "a" else starboard, margin)
    return inside.reshape(len(tris), -1).all(axis=1)


def hidden(entry: dict, tris: np.ndarray) -> np.ndarray:
    """Faces the drawn mesh leaves out (Q125): buried deeper in another shell than the thinning may move its skin, or lying on
    another shell turned into it. A wing keeps its root: folded, it turns out of the body."""
    if entry["name"] == "wing":
        return np.zeros(len(tris), dtype=bool)
    return shut_in(entry, tris, max(LEAN_TOLS.values())) | shut_in(entry, tris, 0.0, HIDDEN_PUSH_M)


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


def wing_section(x: float) -> tuple[float, float, float, float]:
    """The starboard wing's section at span ``x``: its leading and trailing edge (z), its lower and upper face (y) at the chord's
    middle."""
    entry, shell = entry_named("wing")
    tris = slabs.triangles(shell)
    d = tris[:, :, 0] - x
    points = []
    for tri, dist in zip(tris, d, strict=True):
        for i in range(3):
            j = (i + 1) % 3
            if dist[i] * dist[j] < 0.0:
                points.append(tri[i] + dist[i] / (dist[i] - dist[j]) * (tri[j] - tri[i]))
    p = np.array(points)
    lead, trail = float(p[:, 2].min()), float(p[:, 2].max())
    mid = 0.5 * (lead + trail)
    near = p[np.abs(p[:, 2] - mid) < 0.25 * (trail - lead)]
    return lead, trail, float(near[:, 1].min()), float(near[:, 1].max())


def _wing_face(x: float, sign: float) -> tuple[float, float, float]:
    """The point on the wing's upper (``sign`` 1) or lower face at span ``x``, at the middle of its chord."""
    lead, trail, _, _ = wing_section(x)
    return tuple(float(v) for v in on_skin((x, -5.0 * sign, 0.5 * (lead + trail)), (0.0, sign, 0.0)))


def wing_root_port() -> tuple[float, float, float]:
    """The side thruster: on the outer (lower) face of the wing's root, at the middle of its chord (M10 Q93)."""
    return _wing_face(ROOT_PORT_X, -1.0)


def wing_root_lift_port(sign: float) -> tuple[float, float, float]:
    """A lift thruster (M10 Q97): on the upper (``sign`` 1) or the lower face of the wing's root, beside the side thruster."""
    return _wing_face(LIFT_PORT_X, sign)


def retro() -> tuple[float, float, float]:
    """Where a braking port sits on the nose's rim, measured (starboard; mirrored): x, y, z. ``RETRO`` keeps it."""
    x, y = RETRO[0], rim_y(1.0)
    return (x, y, float(on_skin((x, y, 0.5 * LENGTH_M), (0.0, 0.0, -1.0))[2]))


# --- hit volumes ---------------------------------------------------------------------------------------------------------------
def turned(points: np.ndarray, name: str) -> Collision:
    """The box round some points along their own principal axes: a slender swept run follows its sweep and its dihedral."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    _, vectors = np.linalg.eigh(np.cov((p - p.mean(axis=0)).T))
    basis = vectors[:, ::-1]
    if np.linalg.det(basis) < 0.0:
        basis[:, 2] = -basis[:, 2]
    return box_of(p, name, basis)


def dihedral(points: np.ndarray, name: str) -> Collision:
    """The box round a run of a wing, along its span as the dihedral tilts it and square to the chord, so a box at the tip stays
    inside the craft's own."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    _, vectors = np.linalg.eigh(np.cov((p[:, :2] - p[:, :2].mean(axis=0)).T))
    span = vectors[:, -1] * np.sign(vectors[0, -1])
    basis = np.array([[span[0], -span[1], 0.0], [span[1], span[0], 0.0], [0.0, 0.0, 1.0]])
    return box_of(p, name, basis)


def mirrored(box: Collision, name: str) -> Collision:
    """A box's mirror image across the centre plane, exactly."""
    basis = MIRROR[:, None] * box.basis * np.array([-1.0, 1.0, 1.0])
    return Collision("box", box.center * MIRROR, basis=basis, size=box.size, name=name)


def centred(points: np.ndarray, name: str) -> Collision:
    """A box astride the centre plane round some points and their mirror images, square to x."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    p = np.concatenate([p, p * MIRROR])
    _, vectors = np.linalg.eigh(np.cov((p[:, 1:] - p[:, 1:].mean(axis=0)).T))
    across = vectors[:, ::-1]
    basis = np.zeros((3, 3))
    basis[0, 0] = 1.0
    basis[1:, 1:] = across
    if np.linalg.det(basis) < 0.0:
        basis[:, 2] = -basis[:, 2]
    return box_of(p, name, basis)


def _runs(tris: np.ndarray, axis: int, cuts: Sequence[float]) -> list[np.ndarray]:
    """A closed skin cut into runs across ``axis``, each closed where it was cut."""
    return [run for lo, hi in zip(cuts[:-1], cuts[1:], strict=True) if len(run := slabs.cut(tris, axis, lo, hi)[0])]


def body_boxes(tris: np.ndarray) -> list[Collision]:
    """The lens as hit volumes: its starboard skin cut into patches, round the rim's line from keel to crown per run of the body,
    each a box lying on its patch and reaching in towards the middle, mirrored to port; a core box down the middle."""
    out = []
    lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    half_w, rim = float(hi[0]), EDGE_Y
    for k, (z0, z1) in enumerate(zip(BODY_RUNS_Z[:-1], BODY_RUNS_Z[1:], strict=True)):
        run, shut = slabs.cut(tris, 2, z0, z1)
        run = run[~shut]
        mid = run.mean(axis=1)
        right = mid[:, 0] > 0.0
        angle = np.degrees(np.arctan2((mid[:, 1] - rim) / max(hi[1] - rim, rim - lo[1]), mid[:, 0] / half_w))
        for c, (a0, a1) in enumerate(zip(BODY_SECTORS_DEG[:-1], BODY_SECTORS_DEG[1:], strict=True)):
            patch = run[right & (angle >= a0) & (angle < a1)].reshape(-1, 3)
            if not len(patch):
                continue
            faces = run[right & (angle >= a0) & (angle < a1)]
            core = np.column_stack([np.zeros(len(patch)), np.full(len(patch), rim), patch[:, 2]])
            inner = patch + BODY_SLAB * (core - patch)
            # Square to the run's length, so a box at the nose stays behind it, and lying on the patch.
            out_way = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0]).sum(axis=0) * np.array([1.0, 1.0, 0.0])
            out_way /= np.linalg.norm(out_way)
            basis = np.column_stack([np.cross(out_way, Z_AXIS), out_way, Z_AXIS])
            box = box_of(np.concatenate([patch, inner]), f"skin{k}{c}_r", basis)
            out += [box, mirrored(box, f"skin{k}{c}_l")]
    out.append(box_of(np.array([[-0.4 * half_w, 0.6 * lo[1], lo[2] + 1.0], [0.4 * half_w, 0.6 * hi[1], hi[2]]]), "core"))
    return out


def piece_boxes(name: str, tris_by_entry: Sequence[tuple[dict, np.ndarray]]) -> list[Collision]:
    """A piece's hit volumes from its shells' whole tables: runs along the long shells, one box round each small one."""
    out: list[Collision] = []
    for entry, tris in tris_by_entry:
        kind = entry["name"]
        if kind == "body":
            out += body_boxes(tris)
        elif kind == "canopy":
            out += [centred(run, f"run{k}") for k, run in enumerate(_runs(tris, 2, SPINE_RUNS_Z))]
        elif kind == "fin":
            out += [centred(run, f"run{k}") for k, run in enumerate(_runs(tris, 2, FIN_RUNS_Z))]
        elif kind == "tailplane":
            out.append(centred(slabs.cut(tris, 0, -TAIL_ROOT_X, TAIL_ROOT_X)[0], "root"))
            half = turned(slabs.cut(tris, 0, TAIL_ROOT_X, np.inf)[0], "half_r")
            out += [half, mirrored(half, "half_l")]
        elif kind == "intake":
            out += [turned(run, f"run{k}") for k, run in enumerate(_runs(tris, 2, INTAKE_RUNS_Z))]
        elif kind == "wing":
            out += [dihedral(run, f"span{k}") for k, run in enumerate(_runs(tris, 0, WING_RUNS_X))]
        elif kind.startswith("nacelle"):
            lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
            centre = 0.5 * (lo + hi)
            out.append(Collision("capsule", (0.0 if kind == "nacelle_c" else centre[0], centre[1], centre[2]),
                                 radius=float(0.5 * max(hi[0] - lo[0], hi[1] - lo[1])), height=float(hi[2] - lo[2]), name="nacelle"))  # fmt: skip
        elif entry["side"] == "p":  # a side strut and its mirror image
            box = turned(tris[: len(tris) // 2], f"brace{len(out)}_r")
            out += [box, mirrored(box, box.name[:-2] + "_l")]
        else:
            tag = "up" if kind.startswith("vane_up") else "down" if kind.startswith("vane_down") else "strut"
            out.append(turned(tris, f"{tag}{len(out)}"))
    return out


# --- the pieces ----------------------------------------------------------------------------------------------------------------
def _area(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


@cache
def masses() -> dict[str, float]:
    """Each piece's mass (kg; a side piece's is one side's), shared out by measured skin."""
    area: dict[str, float] = {}
    for entry, shell in shells():
        name = placing(entry)[0]
        area[name] = area.get(name, 0.0) + slabs.skin_area(shell) * (2.0 if entry["side"] in "cp" else 1.0)
    total = sum(a * (2.0 if name.endswith("_r") else 1.0) for name, a in area.items())
    return {name: round(HULL_MASS_KG * a / total, 1) for name, a in area.items()}


def anchors_of(name: str, members: Sequence[tuple[dict, np.ndarray]]) -> dict[str, Anchor]:
    """The hardpoints a piece carries, read off its shells' whole tables."""
    points = np.concatenate([tris.reshape(-1, 3) for _, tris in members])
    if name == "spine":
        return {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}
    if name == "wing_r":
        tip = points[points[:, 0] > points[:, 0].max() - 0.05].mean(axis=0)
        lead, trail, low, high = wing_section(WING_JOINT_X)
        return {"tip": Anchor(tuple(tip), X_AXIS), "joint": Anchor((WING_JOINT_X, 0.5 * (low + high), 0.5 * (lead + trail)))}
    if name == "tailplane":
        middle = points[np.abs(points[:, 0]) < TAIL_ROOT_X]
        top = middle[middle[:, 1] > middle[:, 1].max() - 0.01]
        return {"top": Anchor((0.0, float(top[:, 1].max()), float(top[:, 2].mean())), Y_AXIS)}
    if name == "fin":
        lo, hi = points.min(axis=0), points.max(axis=0)
        return {"joint": Anchor((0.0, float(lo[1]) + 0.3, float(0.5 * (lo[2] + hi[2]))))}
    if name in ("engine_r", "engine_c"):
        x = ENGINE_X if name == "engine_r" else 0.0
        lo, hi = nozzle()
        exit_z = float(hi[2])
        return {"main": Anchor((x, ENGINE_Y, exit_z), Z_AXIS), "centre": Anchor((x, ENGINE_Y, exit_z - 2.2))}
    return {}


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every piece of the shuttle (centre pieces and the starboard of each pair); ``full``: built from the whole table, the
    skin the thinned build is checked against."""
    groups: dict[str, list[tuple[dict, slabs.Shell]]] = {}
    for entry, shell in shells():
        groups.setdefault(placing(entry)[0], []).append((entry, shell))
    out = []
    for name, members in groups.items():
        _, chunk, side = placing(members[0][0])
        batches, fronts = [], []
        tables = [(entry, skin(entry, shell, full=True)) for entry, shell in members]
        for entry, shell in members:
            tris = skin(entry, shell, full)
            kinds = roles(entry, shell, tris)
            gone = np.zeros(len(tris), dtype=bool) if full else hidden(entry, tris)
            kinds = [HIDDEN + kind if g else kind for kind, g in zip(kinds, gone, strict=True)]
            unseen = shut_in(entry, tris) | gone  # a face never drawn needs no room in the atlas
            # The panes get charts of their own: seen square on, they lie behind the frames round them and would share texels. The
            # solid front round them is one chart (``_front_chart``).
            pane = np.array([kind == "canopy_glass" for kind in kinds])
            face = np.zeros(len(tris), dtype=bool)
            if pane.any():
                ahead = (tris.mean(axis=1)[:, 2] < WINDSHIELD_Z) & (_normals(tris) @ np.asarray(WINDSHIELD_OUT) > WINDSHIELD_SQUARE)
                face = ahead & ~pane & ~unseen
            for part in (pane, face, ~pane & ~face):
                if part.any():
                    batches.append((tris[part], [k for k, keep in zip(kinds, part, strict=True) if keep], unseen[part]))
                    if part is face:
                        fronts.append(batches[-1][0])
        hiding = [solid_of(entry, shell) for entry, shell in members if buries(entry)]
        solid = None if not hiding else hiding[0] if len(hiding) == 1 else union(*hiding)
        out.append(piece(name, chunk, soup(style, batches, _charter(fronts)), masses()[name], side, solid=solid, collision=piece_boxes(name, tables),
                         anchors=anchors_of(name, tables), fine=1.0 if name == "body" else 0.7))  # fmt: skip
    return out


__all__ = ["BODY_END_Z", "BRAKE", "BODY_JOINT_Z", "EDGE_Y", "ENGINE_SPLIT_M", "NOSE_PORTS_Z", "RETRO", "ENGINE_EXIT_R", "ENGINE_X", "ENGINE_Y", "EYE", "LENGTH_M", "assemble", "drawn", "measured", "on_skin",
           "retro", "shells", "wing_root_lift_port", "wing_root_port"]

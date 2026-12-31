"""Parts of the Centauri shuttle, 36 m long and 52 m across its upswept wing tips (M10-T58, rebuilt in T97;
docs/design-references.md, "Centauri shuttle"; docs/assets-civilian.md, "Centauri shuttle: the rebuild").

Every part is built from numbers measured off the reference's own shells (``tools/refview/centauri_shuttle_measure.py`` writes
``centauri_shuttle_data.json``), as the Sky Serpent's and the Minbari Flyer's are: the flat delta hull with its rim and the pocket
in its stern; the spine with the canopy, running into the stern column; the keel housing; each wing, from the strake along the
hull's side to the tip; the blisters; and every fitting 0.3 m or more as a small loft of its own (the nose's fin and housings, the
canopy's frame, the spine's ridge, rails and ribs, the deck's fins, the radiator slats, the stern thrusters, the keel's rails).
Each nozzle is a bell of revolution with a throat plate, inside a collar of finned housings and two pipes.

The table samples every shell evenly, so the mesh is built from a lean subset of it (T94, ``sky_serpent.lean``), while the hit
volumes and the masses keep the full table.

The reference has no separate tail fin: what the description calls the tall swept fin is the wing tip seen from the side. The
wings fold up about ``JOINT`` (M10 Q99): everything outboard of the hull's rim turns, the strake inboard of it stays.

Frame (authored, metres): x to starboard, y up, z aft from the nose tip (z = 0), x and y centred on the reference
model's box. Right pieces are mirrored by the pipeline.
"""

from __future__ import annotations

import dataclasses
import json
from collections.abc import Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import CENTRE, RIGHT, Piece
from ..core.geometry import Material, Mesh, lathe
from ..styles import Style
from . import Anchor, Collision
from .braking_nozzles import BrakingNozzle
from .ea_shuttle import Z_AXIS, loft_solid, piece
from .frazi import fitted_box, outward
from .sky_serpent import lean
from .starfury import section_loft

DATA = Path(__file__).with_name("centauri_shuttle_data.json")
HULL_MASS_KG = 87_400.0  # as T58 built it; shared out by each piece's measured skin
LEAN_TOL_M = 0.035
FIT_TOL_M, FIT_TOL_SHARE = 0.04, 0.1
WING_TOL_M = 0.012
ONE_CHART_M = 0.6  # a fitting thinner than this is one chart of the atlas
SKIN_CUTS_Z = (12.0, 20.0, 26.0, 30.0)  # where the hull's skin is cut into runs for the atlas
SMALL_TOL_M = 0.008  # tighter on the small fittings, whose sections are a few pixels across
JOINT_X = 14.0  # the hull's rim at the stern: the wing outboard of it folds
ROOT_PORT_X = 15.0  # a metre outboard of the rim, on the wing's root
LIFT_PORT_X = 16.0  # beside the side thruster, a little further out
PORT_CHORD = 0.45  # how far back along the chord the root's thrusters sit
LIGHTS = 9  # running lights along each wing's trailing edge, for a style that has them
LIGHT_R = 0.28
LIGHT_CHORD = 0.93
LIGHT_FACES = (1.0, -1.0)  # a lamp on the upper and on the lower face: the wing between them is a metre thick
LIGHT_PROUD_M = 0.1  # a lamp is a low lens, so the row does not thicken the wing's outline
LIGHT_RINGS, LIGHT_SIDES = 5, 8
EYE = (0.0, -0.25, 8.06)  # the pilot's eye in the cabin under the canopy, about 0.6 m behind the middle pane
BELL_SIDES = 18
PLATE_THICK_M = 0.04  # a throat ring's sheet
PIPE_SIDES, PIPE_STEP_DEG, PIPE_INTO_DEG = 4, 24.0, 4.0
HOUSING_STEP_DEG = 13.0
STRAIGHT_TOL_M = 0.02  # a profile's row is dropped when it lies this near the line between its neighbours
FIN_SHARE = 0.28  # a collar fin's thickness as a share of the gap to the next
PANE_GAP_M, PANE_EDGE_M, PANE_DEEP_M = 0.12, 0.1, 0.15  # the canopy's three panes: the frame between them, round them, their depth
BODY_BOX_CUTS = (4.0, 9.0, 14.0, 19.0, 23.0, 27.0, 30.5)
SPINE_BOX_CUTS = (9.0, 12.0, 18.0, 24.0, 29.0)
WING_BOX_RUN = 5  # stations of the wing to a hit volume
TIP_RINGS = 3  # the wing's last sections, closing to its tip edge
FIT_BOX_M = 6.0  # a group of fittings is boxed in runs this long


@cache
def measured() -> dict:
    """The measured hull, lofts, nozzles and fittings."""
    return json.loads(DATA.read_text(encoding="utf-8"))


# --- the table's rings ---------------------------------------------------------------------------------------------------------
def _mirror(ring: np.ndarray) -> np.ndarray:
    return ring * np.array([-1.0, 1.0, 1.0])


def loft_rings(loft: dict) -> list[np.ndarray]:
    """A table loft's rings in the authored frame, one a station: up its greater edge and back down its lesser, the end
    stations (read a hair inside) set back at the shell's ends."""
    u, v, w = loft["axes"]
    shares = np.asarray(loft["shares"])
    rings = []
    for t, lo, hi, left, right in loft["stations"]:
        levels = lo + (hi - lo) * shares
        ring = np.empty((2 * len(shares), 3))
        ring[:, u], ring[:, v], ring[:, w] = np.concatenate([right, left[::-1]]), np.concatenate([levels, levels[::-1]]), t
        rings.append(ring)
    rings[0][:, w], rings[-1][:, w] = loft["span"]
    return rings


def _twins(axes: Sequence[int], n: int) -> np.ndarray | None:
    """Each ring point's mirror twin on a loft astride the centre plane (none for a loft across it: its stations pair up)."""
    u, v, _ = axes
    j, half = np.arange(n), n // 2
    if u == 0:
        return n - 1 - j
    if v == 0:
        return np.where(j < half, half - 1 - j, 3 * half - 1 - j)
    return None


def centred(rings: Sequence[np.ndarray], axes: Sequence[int]) -> list[np.ndarray]:
    """A centre-line shell's rings with its two sides averaged, so the hull is exactly symmetric."""
    twin = _twins(axes, len(rings[0]))
    if twin is not None:
        return [0.5 * (r + _mirror(r[twin])) for r in rings]
    return [0.5 * (a + _mirror(b)) for a, b in zip(rings, rings[::-1], strict=True)]


def _kept(rings: Sequence[np.ndarray], axis: int, tol: float) -> tuple[list[int], list[int]]:
    """Which stations and ring points the lean loft keeps (T94)."""
    thin = lean(rings, axis, None, tol)
    at = [float(r[0, axis]) for r in thin]
    stations = [i for i, r in enumerate(rings) if min(abs(float(r[0, axis]) - t) for t in at) < 1e-9]
    full, some = rings[stations[len(stations) // 2]], thin[len(thin) // 2]
    cols, j = [], 0
    for p in some:
        while not np.array_equal(full[j], p):
            j += 1
        cols.append(j)
        j += 1
    return stations, cols


def lean_rings(rings: Sequence[np.ndarray], axes: Sequence[int], tol: float, full: bool = False, centre: bool = False,
               twin: np.ndarray | None = None) -> list[np.ndarray]:
    """A shell's rings thinned to what the rest cannot stand in for; a centre-line shell keeps each kept point's (or station's)
    mirror twin too, so thinning never leaves it lopsided. ``full``: the whole table."""
    if full:
        return list(rings)
    stations, cols = _kept(rings, axes[2], tol)
    if centre:
        twin = _twins(axes, len(rings[0])) if twin is None else twin
        if twin is not None:
            cols = sorted(set(cols) | {int(twin[j]) for j in cols})
        else:
            stations = sorted(set(stations) | {len(rings) - 1 - i for i in stations})
    return [rings[i][cols] for i in stations]


def closed_loft(rings: Sequence[np.ndarray], material: Material | Sequence[Material], cap: Material | None = None, front: bool = True,
                back: bool = True) -> Mesh:
    """A smooth loft through the rings, faces outward; ``material`` one finish or one a ring edge; ``front`` or ``back`` false
    leaves that end open."""
    n = len(rings[0])
    edges = [material] * n if isinstance(material, Material) else list(material)
    mesh = outward(section_loft(list(rings), edges, cap or edges[0], creases=[]))
    if front and back:
        return mesh
    tube = 2 * n * (len(rings) - 1)  # section_loft's faces: the tube's, then the front cap's n, then the back cap's
    index = np.arange(mesh.face_count)
    keep = index < tube
    if front:
        keep |= (index >= tube) & (index < tube + n)
    if back:
        keep |= index >= tube + n
    return mesh.face_subset(keep)


def soup(batches: Sequence[tuple[np.ndarray, Material]]) -> Mesh:
    """Triangles (n, 3, 3), each batch in its finish and one atlas chart, laid flat on its two longest sides."""
    batches = [(np.asarray(t, dtype=float).reshape(-1, 3, 3), m) for t, m in batches if len(t)]
    tris = np.concatenate([t for t, _ in batches])
    materials = tuple(dict.fromkeys(m for _, m in batches))
    index = np.concatenate([np.full(len(t), materials.index(m)) for t, m in batches])
    chart = np.concatenate([np.full(len(t), k) for k, (t, _) in enumerate(batches)])
    uv = []
    for t, _ in batches:
        a, b = np.argsort(np.ptp(t.reshape(-1, 3), axis=0))[::-1][:2]
        uv.append(t[:, :, [a, b]])
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), index, materials, chart, np.concatenate(uv))


def one_chart(mesh: Mesh) -> Mesh:
    """A small part's mesh as one piece of the atlas, laid flat on its two longest sides: a rail or a slat unwrapped face by
    face is mostly the gutters round its strips."""
    a, b = np.argsort(np.ptp(mesh.vertices, axis=0))[::-1][:2]
    return Mesh(mesh.vertices, mesh.faces, mesh.face_material, mesh.materials, np.zeros(mesh.face_count, dtype=np.int64),
                mesh.vertices[mesh.faces][:, :, [a, b]])  # fmt: skip


def run_boxes(points: np.ndarray, axis: int, cuts: Sequence[float], name: str) -> list[Collision]:
    """Hit volumes round some points, one a run along ``axis`` between ``cuts``."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    edges = [-np.inf, *cuts, np.inf]
    out = []
    for a, b in zip(edges[:-1], edges[1:], strict=True):
        run = p[(p[:, axis] >= a) & (p[:, axis] <= b)]
        if len(run):
            out.append(fitted_box(run, f"{name}{len(out)}"))
    return out


def ring_runs(rings: Sequence[np.ndarray], axis: int, cuts: Sequence[float], name: str) -> list[Collision]:
    """Hit volumes round a loft, one a run of whole stations between ``cuts``, each run starting at the last one's end ring."""
    t = np.array([float(r[0, axis]) for r in rings])
    edges = [t[0] - 1.0, *cuts, t[-1] + 1.0]
    out, last = [], None
    for a, b in zip(edges[:-1], edges[1:], strict=True):
        run = [r for r, at in zip(rings, t, strict=True) if a < at <= b]
        if run:
            out.append(fitted_box(np.concatenate(run if last is None else [last, *run]), f"{name}{len(out)}"))
            last = run[-1]
    return out


# --- the hull ------------------------------------------------------------------------------------------------------------------
def _hull_ring(z: float, half: float, bottoms: Sequence[float], tops: Sequence[float], shares: np.ndarray) -> np.ndarray:
    """A hull section: across the deck from the port rim to the starboard one, then back under the belly."""
    x, top, bottom = shares * half, np.asarray(tops), np.asarray(bottoms)
    across = np.concatenate([-x[:0:-1], x])
    over, under = np.concatenate([top[:0:-1], top]), np.concatenate([bottom[:0:-1], bottom])
    return np.column_stack([np.concatenate([across, across[::-1]]), np.concatenate([over, under[::-1]]), np.full(2 * len(across), z)])


@cache
def body_rings() -> tuple[np.ndarray, ...]:
    """The hull's full sections, nose to stern."""
    body = measured()["body"]
    shares = np.asarray(body["shares"])
    rings = [_hull_ring(*s, shares) for s in body["stations"]]
    rings[0][:, 2], rings[-1][:, 2] = body["span"]
    return tuple(rings)


@cache
def recess_rings() -> tuple[np.ndarray, ...]:
    """The stern pocket's sections from its back wall to the hull's end, point for point as the hull's."""
    recess = measured()["recess"]
    shares = np.asarray(recess["shares"])
    rings = [_hull_ring(*s, shares) for s in recess["stations"]]
    rings[0][:, 2], rings[-1][:, 2] = recess["span"]
    return tuple(rings)


def _hull_twin() -> np.ndarray:
    n = len(body_rings()[0])
    j, half = np.arange(n), n // 2
    return np.where(j < half, half - 1 - j, 3 * half - 1 - j)


def _face(table: int, x: float, z: float) -> float:
    body = measured()["body"]
    zs = [s[0] for s in body["stations"]]
    k = int(np.clip(np.searchsorted(zs, z), 1, len(zs) - 1))
    f = float(np.clip((z - zs[k - 1]) / (zs[k] - zs[k - 1]), 0.0, 1.0))
    a, b = (float(np.interp(abs(x) / s[1], body["shares"], s[table])) for s in body["stations"][k - 1 : k + 1])
    return (1.0 - f) * a + f * b


def deck_y(x: float, z: float) -> float:
    """The deck's height over ``(x, z)``, for what stands or is painted on it."""
    return _face(3, x, z)


def belly_y(x: float, z: float) -> float:
    """The belly's height under ``(x, z)``."""
    return _face(2, x, z)


def half_width(z: float) -> float:
    """The hull's half width at ``z``."""
    body = measured()["body"]
    return float(np.interp(z, [s[0] for s in body["stations"]], [s[1] for s in body["stations"]]))


def _band(a: np.ndarray, b: np.ndarray, centre: np.ndarray, away: bool) -> np.ndarray:
    """The strip between two rings of one size, its faces turned away from (or towards) the z axis through ``centre``."""
    j = np.roll(np.arange(len(a)), -1)
    tris = np.concatenate([np.stack([a, a[j], b[j]], 1), np.stack([a, b[j], b], 1)])
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    out = tris.mean(axis=1)[:, :2] - centre[:2]
    flip = ((n[:, :2] * out).sum(1) < 0) == away
    tris[flip] = tris[flip][:, ::-1]
    return tris


def _facing_aft(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    tris = tris.copy()
    tris[n[:, 2] < 0] = tris[n[:, 2] < 0][:, ::-1]
    return tris


def body_mesh(hull: Material, dark: Material, full: bool = False) -> Mesh:
    """The hull, open at the stern into its pocket: the skin to the stern's lip, the lip's face, the pocket's roof and floor
    and its back wall, where the engines stand."""
    outer, inner = list(body_rings()), list(recess_rings())
    if not full:
        stations, cols = _kept(outer, 2, LEAN_TOL_M)
        cols = sorted(set(cols) | {int(_hull_twin()[j]) for j in cols})
        outer, inner = [outer[i][cols] for i in stations], [r[cols] for r in inner]
    # The delta's skin in runs along its length, each its own piece of the atlas: one chart for a whole face would be a
    # triangle in a rectangle, half of it wasted, and the whole hull's texture the coarser for it.
    cuts = sorted({int(np.argmin([abs(float(r[0, 2]) - z) for r in outer])) for z in SKIN_CUTS_Z} | {0, len(outer) - 1})
    skin = Mesh.concatenate([closed_loft(outer[a : b + 1], hull, front=a == 0, back=False) for a, b in zip(cuts[:-1], cuts[1:], strict=True)])
    centre = inner[0].mean(axis=0)
    lip = _facing_aft(_band(outer[-1], inner[-1], centre, True))
    walls = np.concatenate([_band(a, b, centre, False) for a, b in zip(inner[:-1], inner[1:], strict=True)])
    k = np.roll(np.arange(len(inner[0])), -1)
    wall = _facing_aft(np.stack([np.repeat(centre[None], len(k), axis=0), inner[0], inner[0][k]], axis=1))
    return Mesh.concatenate([skin, soup([(lip, hull), (walls, dark), (wall, dark)])])


# --- the wing ------------------------------------------------------------------------------------------------------------------
@cache
def wing_rings() -> tuple[np.ndarray, ...]:
    """The wing's full sections from the strake's inboard end out to the tip, with one at the fold."""
    rings = loft_rings(measured()["lofts"]["wing"])
    x = np.array([float(r[0, 0]) for r in rings])
    k = int(np.searchsorted(x, JOINT_X))
    f = (JOINT_X - x[k - 1]) / (x[k] - x[k - 1])
    return (*rings[:k], (1.0 - f) * rings[k - 1] + f * rings[k], *rings[k:])


def wing_section(x: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The wing's section at span ``x``: along its chord (z), its lower and its upper face (y)."""
    rings = wing_rings()
    xs = np.array([float(r[0, 0]) for r in rings])
    k = int(np.clip(np.searchsorted(xs, x), 1, len(xs) - 1))
    f = float(np.clip((x - xs[k - 1]) / (xs[k] - xs[k - 1]), 0.0, 1.0))
    ring = (1.0 - f) * rings[k - 1] + f * rings[k]
    half = len(ring) // 2
    return ring[:half, 2], ring[half:, 1][::-1], ring[:half, 1]


def _on_wing(x: float, chord: float, sign: float) -> tuple[float, float, float]:
    """A point on the wing's upper (``sign`` 1) or lower face at span ``x``, ``chord`` of the way back."""
    z, lower, upper = wing_section(x)
    at = z[0] + chord * (z[-1] - z[0])
    return (x, float(np.interp(at, z, upper if sign > 0.0 else lower)), float(at))


def wing_root_port() -> tuple[float, float, float]:
    """Where the side thruster sits: on the outer (lower) face of the wing's root (M10 Q93)."""
    return _on_wing(ROOT_PORT_X, PORT_CHORD, -1.0)


def wing_root_lift_port(sign: float) -> tuple[float, float, float]:
    """Where a lift thruster sits (M10 Q97): on the upper (``sign`` 1) or the lower face of the wing's root."""
    return _on_wing(LIFT_PORT_X, PORT_CHORD, sign)


def _joint() -> tuple[float, float, float]:
    """The fold's hinge: on the root section's upper edge, so the folding root swings clear of the hull."""
    z, _, upper = wing_section(JOINT_X)
    k = int(np.argmax(upper))
    return (JOINT_X, float(upper[k]), float(z[k]))


JOINT = _joint()
# Summaries of the tables, for the hardpoints and the tests: the hull's z and half width; the wing's sections out along the
# span as x, leading edge (z, y), trailing edge (z, y) and half thickness.
BODY_STATIONS = tuple((s[0], s[1]) for s in measured()["body"]["stations"])
WING_SPANS = (12.0, 14.0, 16.0, 18.0, 20.0, 22.0, 24.0, 25.9)


def _wing_summary(x: float) -> tuple[float, ...]:
    z, lower, upper = wing_section(x)
    return (x, float(z[0]), float(0.5 * (lower[0] + upper[0])), float(z[-1]), float(0.5 * (lower[-1] + upper[-1])), float(0.5 * (upper - lower).max()))


WING_STATIONS = tuple(_wing_summary(x) for x in WING_SPANS)


def _face_normal(x: float, chord: float, sign: float) -> np.ndarray:
    """Which way the wing's skin faces at a point of its upper (``sign`` 1) or lower face."""
    at = np.array(_on_wing(x, chord, sign))
    n = np.cross(np.array(_on_wing(x, chord - 0.03, sign)) - at, np.array(_on_wing(x - 0.3, chord, sign)) - at)
    n /= np.linalg.norm(n)
    return n if n[1] * sign > 0.0 else -n


def running_lights(style: Style) -> list[Mesh]:
    """Round lamps in a row just ahead of the wing's trailing edge, when the style names a ``running_light`` finish (the show's
    red-orange row, Q89); none otherwise. The wing is too thick to see across, so each lamp is a low lens on the upper face and
    another on the lower: the row reads from above, below, ahead, abeam and astern."""
    if "running_light" not in style.materials:
        return []
    lamp = style.material("running_light")
    profile = [(-LIGHT_R * np.cos(a), LIGHT_R * np.sin(a)) for a in np.linspace(0.0, np.pi, LIGHT_RINGS)]
    ball = lathe(profile, LIGHT_SIDES, lamp)
    out = []
    for x in np.linspace(JOINT_X + 1.2, WING_SPANS[-1] - 1.0, LIGHTS):
        for face in LIGHT_FACES:
            n = _face_normal(float(x), LIGHT_CHORD, face)
            flat = np.eye(3) - (1.0 - LIGHT_PROUD_M / LIGHT_R) * np.outer(n, n)
            out.append(ball.transformed(flat, _on_wing(float(x), LIGHT_CHORD, face)))
    return out


def _wing_frame(run: Sequence[np.ndarray]) -> np.ndarray:
    """The hit boxes' axes for a run of the wing: along the span, along the chord and through the skin, so the box lies in the
    wing's own plane (it rises to the tip and falls to the trailing edge) and is no fatter than the wing from ahead."""
    span = run[-1].mean(axis=0) - run[0].mean(axis=0)
    half = len(run[0]) // 2
    chord = np.mean([r[half - 1] - r[0] for r in run], axis=0)
    through = np.cross(chord, span)
    through /= np.linalg.norm(through)
    span /= np.linalg.norm(span)
    return np.column_stack([span, through, np.cross(span, through)])


def wing_pieces(style: Style, full: bool = False) -> list[Piece]:
    """Each wing in two: the strake along the hull's side, which stays, and the wing outboard of the rim, which folds; gold
    along its leading edge, the tip pod at its end."""
    hull, stripe = style.material("hull"), style.material("stripe")
    rings = list(wing_rings())
    axes = measured()["lofts"]["wing"]["axes"]
    k = next(i for i, r in enumerate(rings) if float(r[0, 0]) == JOINT_X)
    shares = np.asarray(measured()["lofts"]["wing"]["shares"])
    chord = np.concatenate([shares, shares[::-1]])  # each ring point's share of the chord

    def loft(part: Sequence[np.ndarray]) -> Mesh:
        if full:
            cols = list(range(len(part[0])))
            thin = list(part)
        else:
            stations, cols = _kept(part, 0, WING_TOL_M)
            thin = [part[i][cols] for i in stations]
        at = chord[cols]
        edges = [stripe if max(at[j], at[(j + 1) % len(cols)]) < 0.08 else hull for j in range(len(cols))]
        return closed_loft(thin, edges, cap=hull)

    fold = rings[k:]
    frame = _wing_frame(fold[:-TIP_RINGS])  # one frame for every run: the tip's own rings close to an edge and have none
    boxes = []
    for a in range(0, len(fold) - 1, WING_BOX_RUN):
        run = fold[a : a + WING_BOX_RUN + 1]
        boxes.append(fitted_box(np.concatenate(run), f"span{len(boxes)}", frame))
    tip = fold[-1]
    pod = [p for p in fittings() if p.region == "tip"]
    return [
        piece("strake_r", "body", loft(rings[: k + 1]), 0.0, RIGHT, solid=loft_solid(0, rings[: k + 1]), fine=0.7,
              collision=ring_runs(rings[: k + 1], 0, (10.0, 12.0), "run")),
        piece("wing_r", "wing_r", [loft(fold), *running_lights(style), *(f.mesh(hull, full) for f in pod)], 0.0, RIGHT, fine=0.7,
              collision=[*boxes, *(fitted_box(np.concatenate(f.rings), "pod") for f in pod)],
              anchors={"tip": Anchor((float(tip[:, 0].max()), float(tip[:, 1].mean()), float(tip[:, 2].mean())), (1.0, 0.0, 0.0)),
                       "joint": Anchor(JOINT)}),
    ]  # fmt: skip


# --- the fittings --------------------------------------------------------------------------------------------------------------
@dataclasses.dataclass(frozen=True)
class Fitting:
    """One measured small shell: its full rings, its loft frame, whether it lies on the centre plane, and the region of the
    hull it belongs to."""

    rings: tuple[np.ndarray, ...]
    axes: tuple[int, int, int]
    centre: bool
    region: str
    box: tuple[float, ...]

    def mesh(self, material: Material, full: bool = False) -> Mesh:
        # A thin fitting (a radiator's slat) is held tighter than a stout one: the tolerance is a share of its thickness.
        size = np.sort(np.asarray(self.box[3:]) - np.asarray(self.box[:3]))
        tol = float(np.clip(FIT_TOL_SHARE * size[0], SMALL_TOL_M, FIT_TOL_M))
        mesh = closed_loft(lean_rings(self.rings, self.axes, tol, full, self.centre), material)
        return one_chart(mesh) if size[0] < ONE_CHART_M else mesh


def _region(box: Sequence[float]) -> str:
    """Which part of the hull a fitting belongs to, from where its box lies."""
    lo, hi = np.asarray(box[:3]), np.asarray(box[3:])
    x, y, z = 0.5 * (lo + hi)
    if x > 20.0:
        return "tip"
    if z < 8.6:
        return "nose"
    if y < belly_y(x, min(z, 33.0)) + 0.15:
        return "keel" if z > 27.0 else "belly"
    above = y > deck_y(x, min(z, 33.0)) - 0.3
    if above and x > 2.0 and z > 29.0:
        return "fins"
    if z > 32.0 and not (above and x < 2.0):
        return "stern"
    return "spine" if x < 2.0 else "deck"


@cache
def fittings() -> tuple[Fitting, ...]:
    """Every measured small shell, the centre-line ones made symmetric."""
    out = []
    for loft in measured()["pieces"]:
        box = tuple(loft["box"])
        centre = abs(box[0] + box[3]) < 0.06
        rings = loft_rings(loft)
        out.append(Fitting(tuple(centred(rings, loft["axes"]) if centre else rings), tuple(loft["axes"]), centre, _region(box), box))
    return tuple(out)


def fitting_near(x: float, y: float, z: float) -> Fitting:
    """The fitting whose box centre is nearest a point (the retro housings, the canopy's bars)."""
    return min(fittings(), key=lambda f: float(np.linalg.norm(0.5 * (np.asarray(f.box[:3]) + np.asarray(f.box[3:])) - (x, y, z))))


def thruster_fins(material: Material) -> Mesh:
    """The rings of thin fins round the stern's small thrusters (starboard): each a three-cornered blade standing out of its
    tube, tallest just behind its front."""
    tris = []
    for t in measured()["thrusters"]:
        (r0, r1), (z0, z1), half = t["reach"], t["z"], 0.5 * t["thick"]
        root, crest, tail = (r0, z0), (r1, t["crest_z"]), (r0, z1)
        sides = [[np.array([r, s * half, z]) for r, z in (root, crest, tail)] for s in (-1.0, 1.0)]
        (a, b, c), (d, e, f) = sides
        blade = np.array([(a, b, c), (d, f, e), (a, e, b), (a, d, e), (b, f, c), (b, e, f)])
        for deg in t["fins_deg"]:
            turn = np.array([[np.cos(np.radians(deg)), -np.sin(np.radians(deg)), 0.0], [np.sin(np.radians(deg)), np.cos(np.radians(deg)), 0.0], [0.0, 0.0, 1.0]])
            tris.append(blade @ turn.T + np.array([*t["axis"], 0.0]))
    return soup([(np.concatenate(tris), material)])


def fitting_pieces(region: str, group: str, material: Material, full: bool, tops: Material | None = None, extra: Sequence[Mesh] = ()) -> list[Piece]:
    """A region's fittings as two pieces, the centre-line ones and the starboard ones (mirrored); ``tops`` is the finish of the
    ones that cap another (a deck fin's rail)."""
    out = []
    for side, suffix in ((CENTRE, ""), (RIGHT, "_r")):
        members = [f for f in fittings() if f.region == region and f.centre == (side == CENTRE)]
        if not members:
            continue
        meshes = [f.mesh(tops if tops is not None and _is_rail(f) else material, full) for f in members]
        points = np.concatenate([r for f in members for r in f.rings])
        if side == RIGHT:
            meshes += list(extra)
            points = np.concatenate([points, *(m.vertices for m in extra)])
        lo, hi = points.min(axis=0), points.max(axis=0)
        axis = int(np.argmax(hi - lo))
        cuts = np.arange(lo[axis] + FIT_BOX_M, hi[axis] - 0.5 * FIT_BOX_M, FIT_BOX_M)
        out.append(piece(f"{region}_fit{suffix}", group, meshes, 0.0, side, fine=0.6, collision=run_boxes(points, axis, cuts, "run")))
    return out


def _is_rail(f: Fitting) -> bool:
    """A deck fin's top rail: the long thin bar along its crest."""
    size = np.asarray(f.box[3:]) - np.asarray(f.box[:3])
    return f.region == "fins" and size[2] > 3.0 and size[0] < 0.35


# --- the spine, the canopy, the stern column, the keel -------------------------------------------------------------------------
def _centre_loft(name: str) -> tuple[list[np.ndarray], list[int]]:
    loft = measured()["lofts"][name]
    return centred(loft_rings(loft), loft["axes"]), loft["axes"]


SPINE_HALF = (1.0, 0.75)  # the spine's half width at its foot and across its crown, aft of the canopy
_BAR_FORE, _BAR_AFT = fitting_near(0.0, -0.5, 7.05), fitting_near(0.0, 0.06, 7.88)  # the canopy window's lower and upper frame


def window_plane() -> tuple[list[tuple[float, float]], np.ndarray, np.ndarray]:
    """The cockpit's window on the canopy's sloping front: its three panes' sides (x), and the (y, z) of its lower and upper edge, from the
    fore bar's aft edge to the aft bar's fore edge."""
    fore, aft = _BAR_FORE.box, _BAR_AFT.box
    lo, hi = fore[0] + PANE_EDGE_M, fore[3] - PANE_EDGE_M
    width = (hi - lo - 2.0 * PANE_GAP_M) / 3.0
    sides = [(lo + k * (width + PANE_GAP_M), lo + k * (width + PANE_GAP_M) + width) for k in range(3)]
    return sides, np.array([0.5 * (fore[1] + fore[4]), fore[5]]), np.array([0.5 * (aft[1] + aft[4]), aft[2]])


def canopy_panes(glass: Material) -> list[Mesh]:
    """The window's three dark panes."""
    sides, (y0, z0), (y1, z1) = window_plane()
    ring = lambda x: np.array([[x, y0, z0], [x, y1, z1], [x, y1 - PANE_DEEP_M, z1], [x, y0 - PANE_DEEP_M, z0]])  # noqa: E731
    return [closed_loft([ring(a), ring(b)], glass) for a, b in sides]


def spine_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The spine with the canopy at its front, the window's three panes in dark glass, and the column it ends in at the stern,
    which stands from the keel to the spine's crown between the two banks of engines."""
    hull, dark, glass = style.material("hull"), style.material("hull_dark"), style.material("canopy_glass")
    spine, axes = _centre_loft("spine")
    column, _ = _centre_loft("column")
    keel, _ = _centre_loft("keel")
    top = max(spine, key=lambda r: float(r[:, 1].max()))
    panes = canopy_panes(glass)
    pane_points = np.concatenate([m.vertices for m in panes])
    return [
        piece("spine", "body", closed_loft(lean_rings(spine, axes, LEAN_TOL_M, full, True), hull), 0.0, solid=loft_solid(2, spine),
              collision=ring_runs(spine, 2, SPINE_BOX_CUTS, ""),
              anchors={"eye": Anchor(EYE, (0.0, 0.0, -1.0)), "top": Anchor((0.0, float(top[:, 1].max()), float(top[0, 2])), (0.0, 1.0, 0.0))}),
        piece("canopy", "body", panes, 0.0, collision=[fitted_box(pane_points, "panes")]),
        piece("column", "stern", closed_loft(lean_rings(column, axes, LEAN_TOL_M, full, True), dark), 0.0, solid=loft_solid(2, column),
              collision=[fitted_box(np.concatenate(column), "box")]),
        piece("keel", "stern", closed_loft(lean_rings(keel, axes, LEAN_TOL_M, full, True), hull), 0.0, solid=loft_solid(2, keel), fine=0.7,
              collision=[fitted_box(np.concatenate(keel), "box")]),
    ]  # fmt: skip


STRIP_FROM_Z = float(_BAR_AFT.box[5]) + 0.6  # the brass strip starts behind the canopy's window
NOSE_PORT_Z = 2.0
SKIN = measured()["skin"]  # the outlines scribed in the skin: the belly's hatches and panels, the keel's frames, the canopy's dimples
_RETRO = fitting_near(1.25, -2.68, 2.99)  # the housing under each side of the nose
RETRO_AT = (float(_RETRO.rings[0][:, 0].mean()), float(_RETRO.rings[0][:, 1].mean()), float(_RETRO.box[2]))  # its front
# The braking nozzles: a pipe from each housing, on its line, out to the nose's edge ahead of it.
BRAKE = BrakingNozzle((RETRO_AT[0], RETRO_AT[1], 0.24), 0.2, 2.2)


def nose_fin_top(z: float) -> float:
    """The crest of the fin down the nose's middle at ``z``, where the nose's upward thruster sits."""
    fin = fitting_near(0.0, -1.5, 3.92).rings
    return float(np.interp(z, [float(r[0, 2]) for r in fin], [float(r[:, 1].max()) for r in fin]))


# --- the engines ---------------------------------------------------------------------------------------------------------------
def _straight(rows: Sequence[Sequence[float]]) -> list[Sequence[float]]:
    """A profile's rows with the ones on a straight run between their neighbours left out."""
    keep = [rows[0]]
    for k in range(1, len(rows) - 1):
        a, b, c = np.asarray(keep[-1]), np.asarray(rows[k]), np.asarray(rows[k + 1])
        f = (b[0] - a[0]) / (c[0] - a[0])
        if np.abs(a + f * (c - a) - b).max() > STRAIGHT_TOL_M:
            keep.append(rows[k])
    return [*keep, rows[-1]]


def bell_mesh(nozzle: dict, metal: Material, dark: Material, throat: Material, full: bool = False) -> Mesh:
    """A nozzle: the bell's outside, its lip and its inside down to the mouth's floor, and the glowing throat plate in it."""
    x, y = nozzle["axis"]
    bell, plate = nozzle["bell"], nozzle["plate"]
    thin = (lambda rows: rows) if full else _straight
    # Radii stand a little proud, so the many-sided bell holds the round one's area rather than sitting inside it.
    proud = 1.0 / np.sqrt(np.cos(np.pi / BELL_SIDES))
    outer, inner = ([(z, r * proud) for z, r in thin(rows)] for rows in (bell["outer"], bell["inner"]))
    z0, z1 = bell["z"]
    # The inside runs on forward of the plate to the mouth's measured floor; the root behind it is solid, as the reference's is.
    floor = bell["floor"]
    root = (floor, inner[0][1] - (inner[0][0] - floor) * (inner[1][1] - inner[0][1]) / (inner[1][0] - inner[0][0]))
    profile = [(z0, 0.0), (z0, outer[0][1]), *outer[1:-1], (z1, outer[-1][1]), (z1, inner[-1][1]), *inner[-2::-1], root, (root[0], 0.0)]
    paints = [metal] * (len(outer) + 1) + [dark] * (len(inner) + 1)
    # The throat: a dished ring whose inner edge stands aft of its rim, and the glow in its opening.
    (rim_z, hole_z), back = plate["z"], PLATE_THICK_M
    ring = [(rim_z - back, 0.0), (rim_z - back, plate["radius"]), (rim_z, plate["radius"]), (hole_z, plate["hole"]), (hole_z - back, plate["hole"]),
            (hole_z - back, 0.0)]  # fmt: skip
    return Mesh.concatenate([lathe(profile, BELL_SIDES, paints, creases=range(1, len(profile) - 1)),
                             lathe(ring, BELL_SIDES, [dark, dark, dark, dark, throat], creases=(1, 2, 3, 4))]).translated((x, y, 0.0))  # fmt: skip


def _arc(axis: Sequence[float], radius: float, a0: float, a1: float, z: float, step: float) -> np.ndarray:
    n = max(2, int(np.ceil((a1 - a0) / step)) + 1)
    a = np.radians(np.linspace(a0, a1, n))
    return np.column_stack([axis[0] + radius * np.cos(a), axis[1] + radius * np.sin(a), np.full(n, z)])


def _wedge(r0: float, r1: float, half: float, z0: float, z1: float) -> np.ndarray:
    """A collar fin in its own frame: a thin wedge standing out along x from ``r0`` to its edge at ``r1``."""
    a, b, c = (r0, -half), (r0, half), (r1, 0.0)
    lo, hi = [np.array([*p, z0]) for p in (a, b, c)], [np.array([*p, z1]) for p in (a, b, c)]
    quads = [(lo[i], lo[j], hi[j], hi[i]) for i, j in ((0, 1), (1, 2), (2, 0))]
    return np.array([(lo[0], lo[2], lo[1]), (hi[0], hi[1], hi[2]), *(t for p, q, r, s in quads for t in ((p, r, q), (p, s, r)))])


def collar_meshes(nozzle: dict, dark: Material, metal: Material, full: bool = False) -> list[Mesh]:
    """A nozzle's collar: three finned housings standing round the bell and the two pipes that ring it between them."""
    axis = nozzle["axis"]
    out, tris = [], []
    for h in nozzle["housings"]:
        a0, a1 = h["arc_deg"]
        rows = [list(r) for r in h["rows"]]
        rows[0][0], rows[-1][0] = h["z"]
        rows = rows if full else _straight(rows)
        rings = [np.concatenate([_arc(axis, body, a0, a1, z, HOUSING_STEP_DEG), _arc(axis, inside, a0, a1, z, HOUSING_STEP_DEG)[::-1]])
                 for z, inside, body, _ in rows]
        out.append(closed_loft(rings, dark))
        body, fin = min(r[2] for r in h["rows"]), float(np.median([r[3] for r in h["rows"]]))
        pitch = (a1 - a0) / h["fins"]
        thick = FIN_SHARE * np.radians(pitch) * fin
        z0, z1 = h["z"]
        for k in range(h["fins"]):
            a = np.radians(a0 + (k + 0.5) * pitch)
            box = _wedge(body - 0.05, fin, 0.5 * thick, z0 + 0.06, z1 - 0.06)
            turn = np.array([[np.cos(a), -np.sin(a), 0.0], [np.sin(a), np.cos(a), 0.0], [0.0, 0.0, 1.0]])
            tris.append(box @ turn.T + np.array([axis[0], axis[1], 0.0]))
    out.append(soup([(np.concatenate(tris), metal)]))
    arcs = sorted(h["arc_deg"] for h in nozzle["housings"])
    for p in nozzle["pipes"]:
        for (_, a), (b, _) in zip(arcs, [*arcs[1:], [arcs[0][0] + 360.0, 0.0]], strict=True):
            if a < p["arc_deg"][0] - 1.0 or b > p["arc_deg"][1] + 1.0:
                continue  # no pipe across the side the stern column stands on
            angles = np.radians(np.linspace(a - PIPE_INTO_DEG, b + PIPE_INTO_DEG, max(2, int(np.ceil((b - a) / PIPE_STEP_DEG)) + 1)))
            phi = 2.0 * np.pi * np.arange(PIPE_SIDES) / PIPE_SIDES
            rings = [np.column_stack([axis[0] + (p["ring"] + p["tube"] * np.cos(phi)) * np.cos(t), axis[1] + (p["ring"] + p["tube"] * np.cos(phi)) * np.sin(t),
                                      p["z"] + p["tube"] * np.sin(phi)]) for t in angles]  # fmt: skip
            out.append(one_chart(closed_loft(rings, metal)))
    return out


NOZZLE_X, NOZZLE_Y = measured()["nozzles"][0]["axis"]  # the main nozzle either side of the stern column: the thrust line
NOZZLE_EXIT_Z = measured()["nozzles"][0]["bell"]["z"][1]
NOZZLE_EXIT_R = measured()["nozzles"][0]["bell"]["inner"][-1][1]
# The three round nozzles each side, a plume each (``ea_shuttles.Craft.mouths``).
MOUTHS = tuple((f"r_{k}", (*n["axis"], n["bell"]["z"][1]), (n["bell"]["inner"][-1][1],) * 2, ("r",), {}) for k, n in enumerate(measured()["nozzles"]))


def engine_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The three nozzles each side, largest inboard, each in its collar."""
    dark, metal, throat = (style.material(r) for r in ("hull_dark", "nozzle", "nozzle_throat"))
    meshes, boxes = [], []
    for k, nozzle in enumerate(measured()["nozzles"]):
        meshes += [bell_mesh(nozzle, metal, dark, throat, full), *collar_meshes(nozzle, dark, metal, full)]
        x, y = nozzle["axis"]
        reach = max(max(r[3] for h in nozzle["housings"] for r in h["rows"]), max(r for _, r in nozzle["bell"]["outer"]))
        z0 = min(nozzle["bell"]["z"][0], *(h["z"][0] for h in nozzle["housings"]))
        boxes.append(fitted_box(np.array([[x - reach, y - reach, z0], [x + reach, y + reach, nozzle["bell"]["z"][1]]]), f"nozzle{k}"))
    main = measured()["nozzles"][0]
    plate_z = main["plate"]["z"][1]
    anchors = {"main": Anchor((NOZZLE_X, NOZZLE_Y, NOZZLE_EXIT_Z), Z_AXIS), "centre": Anchor((NOZZLE_X, NOZZLE_Y, plate_z))}
    return [piece("engine_r", "stern", meshes, 0.0, RIGHT, fine=0.7, anchors=anchors, collision=boxes)]


# --- the craft -----------------------------------------------------------------------------------------------------------------
def body_pieces(style: Style, full: bool = False) -> list[Piece]:
    """The delta hull with its stern pocket, and the long blister either side of the spine."""
    hull, panel, dark = (style.material(r) for r in ("hull", "hull_panel", "hull_dark"))
    rings = list(body_rings())
    nose = rings[0]
    blister_loft = measured()["lofts"]["blister"]
    blister = loft_rings(blister_loft)
    strap_loft = measured()["lofts"]["strap"]
    strap = loft_rings(strap_loft)
    deck = [closed_loft(lean_rings(blister, blister_loft["axes"], LEAN_TOL_M, full), panel),
            closed_loft(lean_rings(strap, strap_loft["axes"], SMALL_TOL_M, full), panel)]
    return [
        piece("body", "body", body_mesh(hull, dark, full), 0.0, solid=loft_solid(2, [r for r in rings if r[0, 2] < recess_rings()[0][0, 2]]),
              collision=ring_runs(rings, 2, BODY_BOX_CUTS, "run"),
              anchors={"nose": Anchor((0.0, float(nose[:, 1].mean()), 0.0), (0.0, 0.0, -1.0))}),
        piece("blister_r", "body", deck, 0.0, RIGHT, solid=loft_solid(2, blister), fine=0.7,
              collision=[fitted_box(np.concatenate([*blister, *strap]), "box")]),
    ]  # fmt: skip


def _pieces(style: Style, full: bool) -> list[Piece]:
    hull, dark, metal, stripe = (style.material(r) for r in ("hull", "hull_dark", "nozzle", "stripe"))
    return [
        *body_pieces(style, full), *spine_pieces(style, full), *wing_pieces(style, full), *engine_pieces(style, full),
        *fitting_pieces("nose", "body", hull, full), *fitting_pieces("spine", "body", hull, full), *fitting_pieces("deck", "body", hull, full),
        *fitting_pieces("belly", "body", hull, full), *fitting_pieces("fins", "stern", hull, full, tops=stripe),
        *fitting_pieces("stern", "stern", metal, full, extra=[thruster_fins(metal)]), *fitting_pieces("keel", "stern", dark, full),
    ]  # fmt: skip


_AREAS: dict[str, float] = {}


def _areas(style: Style) -> dict[str, float]:
    """Each piece's skin (m2) from the whole table: what its share of the mass goes by."""
    if not _AREAS:
        _AREAS.update({p.name: p.part.mesh.area() for p in _pieces(style, True)})
    return _AREAS


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every piece of the shuttle in the authored frame (centre pieces and the starboard of each pair), the hull's mass shared
    out by measured skin; ``full``: lofted through the whole table, the skin the thinned build is checked against."""
    pieces = _pieces(style, full)
    area = _areas(style)
    total = sum(area[p.name] * (2.0 if p.side == RIGHT else 1.0) for p in pieces)
    return [Piece(dataclasses.replace(p.part, mass_kg=round(HULL_MASS_KG * area[p.name] / total, 1)), p.solid, p.side, p.fine) for p in pieces]

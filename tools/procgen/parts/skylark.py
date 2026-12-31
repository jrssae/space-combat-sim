"""Parts of the Earth Alliance Skylark transport, 60 m (M5-T13, rebuilt in M10-T97; docs/design-references.md, "Skylark transport";
docs/assets-civilian.md, "Skylark: the rebuild").

Every part is a shell measured off the reference's own (``tools/refview/skylark_measure.py`` writes ``skylark_data.json``): the
capsule with its recessed nose face, the four nose vanes and their struts, the bridge and the fittings round it, the belly fins;
the spine with its two rings of vanes, the spine plates and the collar; the side tanks with their dumbbells, brackets and the bars
ahead of the body; the body (a hollow faceted slab), the dorsal fin, the centre engine's drum and cone with the vanes round its
neck, the blocks and grilles on the body's aft face; the nacelles with their ribbed intakes, the pods above and below, the bell
ribs, the claws and the pylons that carry them.

Each shell is a stack of slabs (``parts/slabs.py``), as the crew shuttle's are; the mesh is built from the thinned table (T94,
``slabs.lean``), while the burial volumes, the hit volumes and the masses keep the whole of it. Pieces are named for the seam
layouts (``layouts.skylark``): ``capsule``, ``collar``, ``tank_r``, ``body``, ``dorsal_fin``, ``nacelle_r``, ``claw_out_r``,
``claw_in_r``; the rest stay plain.

Frame (metres, the built size): x to starboard, y up, z aft from the nose vanes' tips (z = 0), x and y centred on the reference
model's box. Right pieces are mirrored by the pipeline; a shell astride the centre plane is measured on its starboard half and
mirrored here; the capsule, a few vanes turned off the centre plane and the nose face's lopsided grid are built where they sit.
"""

from __future__ import annotations

import itertools
import json
from collections.abc import Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core import coplanar
from ..core.civilian import CENTRE, LONE, RIGHT, Piece
from ..core.open_skin import in_sight
from ..styles import Style
from . import Anchor, Collision, flat_fill, layouts, slabs
from .ea_shuttle import charted as shuttle_charted
from .ea_shuttle import skin as shuttle_skin
from .ea_shuttle import CHART_LONG_M, CHART_THIN_M, HIDDEN, MIRROR, UNSEEN_TEXELS, box_of, drawn, fitting_boxes, piece, recess, reach, solid_of, soup
from .skylark_bridge import EYE
from .solids import Solid, union
from .turret import TurretSpec

LENGTH_M = 60.0
DATA = Path(__file__).with_name("skylark_data.json")
HULL_MASS_KG = 1_771_000.0  # T13's mass, shared out by each shell's measured skin
SIDE = {"c": CENTRE, "r": RIGHT, "a": LONE}
X_AXIS, Y_AXIS, Z_AXIS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)
CAPSULE_AXIS = (0.0, -0.45)  # x, y of the capsule, the spine, the collar and the centre engine
CAPSULE_R = 3.73
BAND_Z = ((6.6, 7.8), (15.6, 16.8))  # the two red-orange bands on the capsule (the seam layout's rings sit beside them)
TANK_BAND_Z = (23.8, 25.0)  # the side tanks' band
TANK_NECK_Z = 29.3  # the tanks' necks run aft of this
GLASS_Z = 12.6  # the bridge's faces ahead of this are its glazed front
BELL_Z = 49.5  # the nacelles' dark bells run aft of this
TURRET_Z = 37.5  # Q19: the only turret, seated on the body's ridge ahead of the dorsal fin
SEAT_RISE_M = 0.03  # the turret's base over the lowest hull under its rim
TURRET = TurretSpec().scaled(2.0 / 3.0)  # the EA turret at two thirds of its size: barrel_m 3.0, base 2.4 m across
TURRET_BASE_R = 0.5 * TURRET.base_diameter
BURIED_M = 0.02
NEEDLE_M = 0.02  # an edge this short is a needle the thinning left, closed up (``welded``); under the thinning's bound
LEAN_TOL_M = 0.03  # the thinning's bound (``ea_shuttle.skin``): under a texel
# Shells thinned to their own bound: the round tanks and dumbbells finer, as 3 cm takes a few percent off them; the body a little
# coarser (4 cm leaves a sliver loose); the fin, capsule, nacelles and intakes as coarse as their sections and volumes allow.
LEAN_BY_NAME = {"tank": 0.025, "dumbbell": 0.02, "body": 0.035, "capsule": 0.04, "dorsal_fin": 0.06, "nacelle": 0.08, "intake": 0.08}
# Stretches of a coarsely thinned shell kept fine, as (from, to, bound) along its axis: under the nacelles' pods, which would
# stand off a skin thinned further.
LEAN_ZONES = {"nacelle": ((40.8, 43.0, 0.045),)}
HIDDEN_PUSH_M = 0.04
FILLED = "dorsal_fin"  # built solid, but weighed as the hollow skin it is measured from: inside and out
MIDDLE_M = 1e-3  # a half's faces this near the centre plane are the wall between the halves: never drawn
HOLLOW = ("body",)  # shells walled round a shut hollow: their inner walls are never seen, and what stands inside is buried
NOSE_Z = 3.6  # the nose's fittings stand ahead of this
NACELLE_X = 8.5  # the nacelles' fittings stand outboard of this, aft of the body's front
TANK_X = (3.4, 7.8)  # the side tanks' fittings stand between these, ahead of the body
BODY_FRONT_Z = 32.07
BODY_BANDS_X = (0.0, 2.0, 4.5, 7.0, 9.0)  # the body's hit boxes: a centre band, then bands out to the edge
DARK_M = 1.2  # a fitting smaller than this is mechanical clutter, painted dark


# --- the measured shells ---------------------------------------------------------------------------------------------------------
def skin(entry: dict, shell: slabs.Shell, full: bool = False) -> np.ndarray:
    """A shell's triangles as ``ea_shuttle.skin`` draws them, thinned to the shell's own bound where it has one."""
    if full or entry["name"] not in LEAN_BY_NAME:
        return shuttle_skin(entry, shell, full)
    tris = slabs.flat_sides(slabs.triangles(_leaned(entry["name"], shell)))
    tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    if entry["side"] != "c":
        return tris
    half = tris[np.abs(tris[:, :, 0]).max(axis=1) > 1e-6]
    return np.concatenate([half, (half * MIRROR)[:, ::-1]])


def _leaned(name: str, shell: slabs.Shell) -> slabs.Shell:
    """A shell thinned to its own bound, and finer along the stretches its ``LEAN_ZONES`` keep close to the table."""
    def bound(slab: slabs.Slab) -> float:
        mid = 0.5 * (slab.t0 + slab.t1)
        return next((tol for t0, t1, tol in LEAN_ZONES.get(name, ()) if t0 <= mid <= t1), LEAN_BY_NAME[name])

    out: list[slabs.Slab] = []
    for tol, run in itertools.groupby(shell.slabs, key=bound):
        out += slabs.lean(slabs.Shell(shell.axis, tuple(run), shell.frame), tol).slabs
    return slabs.Shell(shell.axis, tuple(out), shell.frame)


@cache
def measured() -> dict:
    """The measured shells (``tools/refview/skylark_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its table entry: ``side`` is ``c`` (astride the centre plane, its starboard half measured), ``r``
    (one of a mirrored pair) or ``a`` (built where it sits)."""
    return tuple((entry, slabs.Shell.of(entry)) for entry in measured()["shells"])


def entry_named(name: str) -> tuple[dict, slabs.Shell]:
    return next((entry, shell) for entry, shell in shells() if entry["name"] == name)


def _box(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def _centre(entry: dict) -> np.ndarray:
    lo, hi = _box(entry)
    return 0.5 * (lo + hi)


def _size(entry: dict) -> np.ndarray:
    lo, hi = _box(entry)
    return hi - lo


BY_NAME = {"capsule": ("capsule", "capsule"), "collar": ("collar", "capsule"), "tank": ("tank", "capsule"), "belly_fin": ("belly_fin", "capsule"),
           "body": ("body", "body"), "dorsal_fin": ("dorsal_fin", "body"), "drum": ("engine", "body"), "cone": ("engine", "body"),
           "aft_block": ("aft_blocks", "body"), "nacelle": ("nacelle", "nacelle"), "intake": ("intake", "nacelle"), "pod": ("pods", "nacelle"),
           "claw_out": ("claw_out", "nacelle"), "claw_in": ("claw_in", "nacelle")}  # fmt: skip


def _region(entry: dict) -> tuple[str, str]:
    """A shell's piece (before its side's suffix) and chunk (``nacelle`` before its side's), by name or by where it stands."""
    if entry["name"] in BY_NAME:
        return BY_NAME[entry["name"]]
    c, size = _centre(entry), _size(entry)
    x, y, z = abs(float(c[0])), float(c[1]), float(c[2])
    if z < NOSE_Z:
        return "nose", "capsule"
    if x > NACELLE_X and z > BODY_FRONT_Z:
        if 37.5 < z < 39.0:
            return "intake_ribs", "nacelle"
        if 49.5 < z < 52.0 and float(size[2]) < 3.5 and x < 16.0:
            return "bell_ribs", "nacelle"
        return "pylons", "nacelle"
    if z > BODY_FRONT_Z:
        return ("engine" if z > 52.9 and float(size[2]) > 2.5 else "aft_blocks"), "body"
    if y > 2.4 and x < 2.0 and 10.0 < z < 17.5:
        return "bridge", "capsule"
    if TANK_X[0] < x < TANK_X[1] or entry["name"] in ("dumbbell", "spine_plate", "front_bar"):
        return "tank_fittings", "capsule"
    return "spine_vanes", "capsule"


def placing(entry: dict) -> tuple[str, str, str]:
    """Where a shell goes: its piece, the piece's chunk and side. A piece of a mirrored pair is named ``_r``; a shell built where it
    sits joins a piece of its own (``_a``), a port one the port nacelle's."""
    base, chunk = _region(entry)
    side = SIDE[entry["side"]]
    port = float(_centre(entry)[0]) < 0.0
    if chunk == "nacelle":
        chunk = "nacelle_l" if side == LONE and port else "nacelle_r"
    if side == RIGHT:
        return f"{base}_r", chunk, side
    if side == LONE and base != "capsule":
        return f"{base}_a" if not port or chunk == "capsule" else f"{base}_port", chunk, side
    return base, chunk, side


# --- the axes the hardpoints hang on -------------------------------------------------------------------------------------------
def _bell() -> tuple[np.ndarray, np.ndarray]:
    found = recess(entry_named("nacelle")[1])
    assert found is not None, "the bell is hollow"
    return found


def _intake() -> tuple[np.ndarray, np.ndarray]:
    found = recess(entry_named("intake")[1])
    assert found is not None, "the intake is hollow"
    return found


NACELLE_AXIS = (round(float(0.5 * (_bell()[0][0] + _bell()[1][0])), 3), round(float(0.5 * (_bell()[0][1] + _bell()[1][1])), 3))  # the thrust line
NACELLE_FRONT_Z = float(_box(entry_named("intake")[0])[0][2])
NACELLE_EXIT_Z = float(_box(entry_named("nacelle")[0])[1][2])
NACELLE_EXIT_R = round(float(0.5 * (_bell()[1][0] - _bell()[0][0])), 3)
NACELLE_INTAKE_R = round(float(0.5 * (_intake()[1][0] - _intake()[0][0])), 3)
THROAT_Z = float(_bell()[0][2])
CONE_BORE_R = 1.7  # the centre engine's bore floor lies inside this radius (its wall 1.0 to 1.5 m)
CONE_MOUTH_R, CONE_EXIT_Z = 0.86, float(_box(entry_named("cone")[0])[1][2])  # the bore's own radius and where it opens
CONE_RIM_Z = 57.3  # the bore wall runs aft of this to the rim at z 59.2
GLOW = "nozzle_throat"  # the engines' glowing floors


# --- roles --------------------------------------------------------------------------------------------------------------------
def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _inside(tris: np.ndarray, box: tuple[np.ndarray, np.ndarray], grow: float = 0.03) -> np.ndarray:
    mid = tris.mean(axis=1)
    return np.all((mid >= box[0] - grow) & (mid <= box[1] + grow), axis=1)


def _axial(tris: np.ndarray, axis: Sequence[float]) -> tuple[np.ndarray, np.ndarray]:
    """Each face's distance from an axis along z, and how far its normal points away from it."""
    mid = tris.mean(axis=1)
    out = mid[:, :2] - np.asarray(axis, dtype=float)
    r = np.linalg.norm(out, axis=1)
    return r, (_normals(tris)[:, :2] * out).sum(axis=1) / np.maximum(r, 1e-9)


FLANK_X = (1.2, 4.5)  # the olive patches along the body's ridge, this far out either side


def body_roles(tris: np.ndarray) -> list[str]:
    """The body's sand plating with olive patches along the ridge's flanks and on the side faces (T13's scheme)."""
    n, mid = _normals(tris), tris.mean(axis=1)
    x = np.abs(mid[:, 0])
    flank = (n[:, 1] > 0.3) & (x > FLANK_X[0]) & (x < FLANK_X[1])
    side = np.abs(n[:, 0]) > 0.7
    return ["hull_panel" if f or s else "hull" for f, s in zip(flank, side, strict=True)]


def roles(entry: dict, shell: slabs.Shell, tris: np.ndarray) -> list[str]:
    """Each triangle's surface role (T13's approved paint): sand plating, two red-orange bands round the capsule and one round each
    tank, olive patches, a dark recessed nose face, the bridge's glazed front, dark ribbed intakes and bells with glowing floors, a
    dark exhaust cone with a glowing bore, dark clutter."""
    name = entry["name"]
    n, mid = _normals(tris), tris.mean(axis=1)
    if name == "capsule":
        r, _ = _axial(tris, CAPSULE_AXIS)
        band = np.array([any(a <= z <= b for a, b in BAND_Z) for z in mid[:, 2]]) & (r > CAPSULE_R - 0.05)
        nose = _inside(tris, recess(shell)) if recess(shell) is not None else np.zeros(len(tris), dtype=bool)
        return ["hull_dark" if k else "stripe" if b else "hull" for b, k in zip(band, nose, strict=True)]
    if name == "tank":
        r, _ = _axial(tris, (abs(float(_centre(entry)[0])), CAPSULE_AXIS[1]))
        band = (mid[:, 2] >= TANK_BAND_Z[0]) & (mid[:, 2] <= TANK_BAND_Z[1]) & (r > 2.1)
        cup = _inside(tris, recess(shell)) if recess(shell) is not None else np.zeros(len(tris), dtype=bool)
        return ["hull_dark" if c else "stripe" if b else "hull_panel" if z > TANK_NECK_Z else "hull" for b, c, z in zip(band, cup, mid[:, 2], strict=True)]
    if name == "bridge":
        glass = (mid[:, 2] < GLASS_Z) & (n[:, 1] > -0.5)
        return ["canopy_glass" if g else "canopy_hull" for g in glass]
    if name == "body":
        return body_roles(tris)
    if name == "nacelle":
        bell = _bell()
        inside = _inside(tris, bell)
        floor = (np.abs(n[:, 2]) > 0.9) & (np.abs(mid[:, 2] - THROAT_Z) < 0.05)
        return [GLOW if f and i else "nozzle" if i or z > BELL_Z else "hull" for i, f, z in zip(inside, floor, mid[:, 2], strict=True)]
    if name == "intake":
        return ["hull_dark" if i else "nozzle" for i in _inside(tris, _intake())]
    if name == "cone":
        # Seen from astern, the centre engine glows from its bore's floor; the bore wall and the rim's lip stay dark.
        r, _ = _axial(tris, CAPSULE_AXIS)
        floor = (n[:, 2] > 0.9) & (r < CONE_BORE_R) & (mid[:, 2] < CONE_RIM_Z)
        return [GLOW if f else "nozzle" for f in floor]
    if name in ("drum", "collar", "dumbbell", "spine_plate"):
        return ["hull_panel"] * len(tris)
    if name in ("dorsal_fin", "belly_fin", "claw_out", "claw_in", "pod", "front_bar"):
        return ["hull"] * len(tris)
    base = _region(entry)[0]
    if base in ("intake_ribs", "bell_ribs"):
        return ["nozzle"] * len(tris)
    if base == "bridge":
        return ["hull_panel"] * len(tris)
    if base == "nose":
        return ["hull" if float(_box(entry)[1][2]) < 1.5 else "hull_dark"] * len(tris)  # the vanes sand, the face's fittings dark
    if base == "spine_vanes":
        return ["hull_panel"] * len(tris)
    if base == "pylons":
        return ["hull"] * len(tris)
    return ["hull_dark" if float(_size(entry).max()) < DARK_M or base == "aft_blocks" else "hull_panel"] * len(tris)


# --- atlas charts --------------------------------------------------------------------------------------------------------------
DIRECTIONS = np.array([d for d in np.ndindex(3, 3, 3) if d != (1, 1, 1)], dtype=float) - 1.0
DIRECTIONS /= np.linalg.norm(DIRECTIONS, axis=1, keepdims=True)  # the cube's faces, edges and corners: no face is more than 35 degrees off one
AXES6 = np.concatenate([np.eye(3), -np.eye(3)])  # the six axis directions: a gently curved slab's top in one chart


CHART_PAD_M = 0.2  # what a chart's gutter costs round it, at about the hull's texel
SPARSE = 0.3  # a patch filling less of its box than this is faces stacked over one another
SQUEEZE_SHARE = 0.1  # the share of a shell's skin whose squeeze a way of charting answers for


def _cost(tris: np.ndarray, chart: np.ndarray, uv: np.ndarray) -> float:
    """The atlas a shell's charts take (each one's box with its gutter), grown by how far the worst-laid tenth of the skin is
    squeezed: a face laid flat at a slant, or unrolled off its axis, takes fewer texels than its size."""
    total = 0.0
    for c in np.unique(chart):
        span = np.ptp(uv[chart == c].reshape(-1, 2), axis=0)
        total += float((span[0] + CHART_PAD_M) * (span[1] + CHART_PAD_M))
    world = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    e1, e2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    laid = 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0])
    share = np.minimum(laid / np.maximum(world, 1e-12), 1.0)
    order = np.argsort(share)
    worst = share[order][np.searchsorted(np.cumsum(world[order]), SQUEEZE_SHARE * world.sum())]
    return total / max(float(worst), 1e-3)


def _laid(tris: np.ndarray, groups: np.ndarray, frames: dict[int, np.ndarray]) -> tuple[np.ndarray, np.ndarray]:
    """Faces laid flat group by group (``frames``: each group's two axes as rows), each group cut into its patches."""
    chart, uv = np.zeros(len(tris), dtype=int), np.zeros((len(tris), 3, 2))
    count = 0
    for g in np.unique(groups):
        faces = np.flatnonzero(groups == g)
        flat = tris[faces] @ frames[int(g)].T
        for patch in slabs.patches(flat):
            laid = slabs.narrowest(flat[patch])
            u, v = laid[:, 1] - laid[:, 0], laid[:, 2] - laid[:, 0]
            area = 0.5 * np.abs(u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]).sum()
            if area < SPARSE * float(np.prod(np.ptp(laid.reshape(-1, 2), axis=0))):
                # Faces stacked over one another seen from the group's way (a slab stack's steps): a chart per flat side instead.
                sides, laid = slabs.facet_charts(tris[faces[patch]], pack=True)
                chart[faces[patch]], uv[faces[patch]] = count + sides, laid
                count += int(sides.max()) + 1
                continue
            chart[faces[patch]], uv[faces[patch]] = count, laid
            count += 1
    return chart, uv


def _faced(tris: np.ndarray, directions: np.ndarray = DIRECTIONS) -> tuple[np.ndarray, np.ndarray]:
    """Faces grouped by the nearest of ``directions`` they face, each group seen square on from it."""
    facing = np.argmax(_normals(tris) @ directions.T, axis=1)
    frames = {}
    for d in np.unique(facing):
        n = directions[d]
        e1 = np.cross(n, np.eye(3)[int(np.argmin(np.abs(n)))])
        e1 /= np.linalg.norm(e1)
        frames[int(d)] = np.array([e1, np.cross(n, e1)])
    return _laid(tris, facing, frames)


def _unrolled(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A lathe's faces: its sides unrolled about its axis (along z, through its box's middle), its ends seen along the axis."""
    pts = tris.reshape(-1, 3)
    axis = 0.5 * (pts.min(axis=0) + pts.max(axis=0))[:2]
    end = np.abs(_normals(tris)[:, 2]) >= 0.7
    chart, uv = np.zeros(len(tris), dtype=int), np.zeros((len(tris), 3, 2))
    if end.any():
        sign = (_normals(tris[end])[:, 2] > 0.0).astype(int)
        chart[end], uv[end] = _laid(tris[end], sign, {0: np.array([X_AXIS, Y_AXIS]), 1: np.array([Y_AXIS, X_AXIS])})
    side = ~end
    if side.any():
        t = tris[side]
        rel = t[:, :, :2] - axis
        angle = np.arctan2(rel[:, :, 0], rel[:, :, 1])
        wraps = np.ptp(angle, axis=1) > np.pi  # a face across the seam under the axis: its corners on one side of it
        angle[wraps] = np.where(angle[wraps] < 0.0, angle[wraps] + 2.0 * np.pi, angle[wraps])
        radius = np.linalg.norm(rel, axis=2)
        flat = np.stack([angle * radius.mean(axis=1, keepdims=True), t[:, :, 2]], axis=-1)
        base = int(chart.max()) + 1 if end.any() else 0
        for k, patch in enumerate(slabs.patches(flat)):
            chart[np.flatnonzero(side)[patch]], uv[np.flatnonzero(side)[patch]] = base + k, flat[patch]
    return np.unique(chart, return_inverse=True)[1].reshape(-1), uv


def charted(tris: np.ndarray, unseen: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Atlas charts for one shell, whichever way takes the least of the atlas: a chart per flat side (the crew shuttle's), its faces
    grouped by the nearest of 26 directions they face, or a lathe unrolled about its axis (the slab stacks cut a round shell or the
    body into thousands of thin sides, each a chart of its own); a small fitting whole. Faces shut inside the hull get a sliver."""
    if unseen is not None and unseen.any():
        chart, uv = charted(tris[~unseen]) if (~unseen).any() else (np.zeros(0, dtype=int), np.zeros((0, 3, 2)))
        inner, inner_uv = slabs.facet_charts(tris[unseen], pack=True)
        charts, uvs = np.zeros(len(tris), dtype=int), np.zeros((len(tris), 3, 2))
        charts[~unseen], uvs[~unseen] = chart, uv
        charts[unseen], uvs[unseen] = inner + (chart.max() + 1 if len(chart) else 0), UNSEEN_TEXELS * inner_uv
        return charts, uvs
    size = np.ptp(tris.reshape(-1, 3), axis=0)
    if float(size.max()) < CHART_LONG_M or float(size.min()) < CHART_THIN_M:
        return slabs.flat_chart(tris)
    return min((shuttle_charted(tris), _faced(tris), _faced(tris, AXES6), _unrolled(tris)), key=lambda c: _cost(tris, *c))


# --- what buries what ----------------------------------------------------------------------------------------------------------
def _outer(shell: slabs.Shell) -> slabs.Shell:
    """A shell with its hollows filled: each slab's largest outline only."""
    def area(o: np.ndarray) -> float:
        p = o[:, :2]
        return abs(float((p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1)).sum()))

    return slabs.Shell(shell.axis, tuple(slabs.Slab(s.t0, s.t1, (max(s.outlines, key=area),)) for s in shell.slabs), shell.frame)


def burial(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table; a hollow shell's with its hollow filled."""
    return solid_of(entry, _outer(shell) if entry["name"] in HOLLOW else shell)


def buries(entry: dict) -> bool:
    """Whether a shell is big enough to hide what stands in it."""
    size = _size(entry)
    return float(size.max()) >= 3.0 and float(np.sort(size)[1]) >= 1.0


@cache
def _hiding() -> tuple[tuple[dict, Solid], ...]:
    return tuple((entry, burial(entry, shell)) for entry, shell in shells() if buries(entry))


def shut_in(entry: dict, tris: np.ndarray, margin: float = BURIED_M, push: float = 0.0) -> np.ndarray:
    """Which of a shell's triangles lie wholly inside another shell, ``margin`` deep: never seen. With ``push``, whether they would,
    moved that far out along their own normal: a face lying on another shell, turned into it."""
    if not len(tris):
        return np.zeros(0, dtype=bool)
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
    another shell turned into it; a hollow shell's own inner walls. What of these an eye outside still sees is drawn (``_left_out``)."""
    gone = shut_in(entry, tris, LEAN_TOL_M) | shut_in(entry, tris, 0.0, HIDDEN_PUSH_M)
    if entry["name"] in HOLLOW:
        mid = tris.mean(axis=1)
        mid = np.abs(mid) * np.array([1.0, 0.0, 0.0]) + mid * np.array([0.0, 1.0, 1.0])
        gone |= slabs.contains(_outer(entry_named(entry["name"])[1]), mid, 0.05)
    return gone


# --- the skin -------------------------------------------------------------------------------------------------------------------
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


def top_y(x: float, z: float) -> float:
    """The skin's highest point over (x, z)."""
    return float(on_skin((x, -20.0, z), Y_AXIS)[1])


def turret_seat() -> np.ndarray:
    """The dorsal turret's seat on the body's ridge: a hair above the hull's lowest point under the rim of its base, so the base
    meets the hull all round and its front edge, where the ridge rises, is buried only a little."""
    rim = [top_y(TURRET_BASE_R * np.sin(a), TURRET_Z + TURRET_BASE_R * np.cos(a)) for a in np.linspace(0.0, 2.0 * np.pi, 24, endpoint=False)]
    return np.array([0.0, min(rim) + SEAT_RISE_M, TURRET_Z])


# --- hit volumes ---------------------------------------------------------------------------------------------------------------
def capsule_hits() -> list[Collision]:
    """The capsule: a capsule round its barrel and domes, a box round the neck ahead of it and one round the spine behind."""
    lo, hi = _box(entry_named("capsule")[0])
    ax, ay = CAPSULE_AXIS
    domes = (6.27, 17.43)  # the barrel's ends, where the domes start to round off
    neck_r, neck_z = 2.2, domes[0] - CAPSULE_R
    return [Collision("capsule", (ax, ay, 0.5 * sum(domes)), radius=CAPSULE_R, height=domes[1] - domes[0] + 2.0 * CAPSULE_R, name="barrel"),
            box_of(np.array([[ax - neck_r, ay - neck_r, lo[2]], [ax + neck_r, ay + neck_r, neck_z + 0.6]]), "neck"),
            box_of(np.array([[ax - neck_r, ay - neck_r, domes[1] + 2.0], [ax + neck_r, ay + neck_r, hi[2]]]), "spine")]  # fmt: skip


def nacelle_hits(tris: np.ndarray) -> list[Collision]:
    """A nacelle: a capsule along its axis round the body and bell, and a box at each end where the capsule's round ends fall
    short of the square shoulders and the bell's wide mouth."""
    ax, ay = NACELLE_AXIS
    pts = tris.reshape(-1, 3)
    r = float(np.linalg.norm(pts[:, :2] - np.array([ax, ay]), axis=1).max())
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    body = Collision("capsule", (ax, ay, 0.5 * float(lo[2] + hi[2])), radius=r, height=float(hi[2] - lo[2]), name="body")
    mouth = pts[pts[:, 2] > hi[2] - r]
    cap = mouth.copy()
    cap[:, 2] = hi[2] - r
    front = pts[pts[:, 2] < lo[2] + r]
    back = front.copy()
    back[:, 2] = lo[2] + r
    return [body, box_of(np.concatenate([mouth, cap]), "mouth"), box_of(np.concatenate([front, back]), "front")]


def body_hits(tris: np.ndarray) -> list[Collision]:
    """The body's diamond as boxes in bands across it, so the thin outer edges get thin boxes."""
    tris = np.concatenate([tris, tris * MIRROR])
    edges = BODY_BANDS_X + (float(np.abs(tris[..., 0]).max()) + 1e-6,)
    a, b = tris.reshape(-1, 3), np.roll(tris, -1, axis=1).reshape(-1, 3)
    cuts = [a]
    for x in (-np.array(edges[1:-1]))[::-1].tolist() + list(edges[1:-1]):
        # Where the faces cross a band's edge, so a band's box holds the parts of big faces inside it.
        with np.errstate(divide="ignore", invalid="ignore"):
            t = (x - a[:, 0]) / (b[:, 0] - a[:, 0])
        hit = (t >= 0.0) & (t <= 1.0)
        cuts.append(a[hit] + t[hit, None] * (b[hit] - a[hit]))
    points = np.concatenate(cuts)
    out = []
    for k, (x0, x1) in enumerate(zip(edges[:-1], edges[1:])):
        if k == 0:
            out.append(box_of(points[np.abs(points[:, 0]) <= x1 + 1e-9], "middle"))
            continue
        band = points[(points[:, 0] >= x0 - 1e-9) & (points[:, 0] <= x1 + 1e-9)]
        out += [box_of(band, f"band_r_{k}"), box_of(band * MIRROR, f"band_l_{k}")]
    return out


def piece_hits(name: str, members: Sequence[tuple[dict, slabs.Shell, np.ndarray]], centre: bool) -> list[Collision]:
    """A piece's hit volumes from its shells' whole tables: the capsule and the nacelles round, the body in slabs under its larger
    sides with a box down its middle, every other shell a box (neighbours merged; a shell lying askew its own turned box)."""
    out: list[Collision] = []
    rest = []
    for entry, shell, tris in members:
        kind = entry["name"]
        if kind == "capsule":
            out += capsule_hits()
        elif kind == "nacelle":
            out += nacelle_hits(tris)
        elif kind == "body":
            out += body_hits(tris)
        else:
            rest.append((entry, shell))
    return out + fitting_boxes(rest, centre)


# --- the pieces ----------------------------------------------------------------------------------------------------------------
@cache
def members() -> dict[str, list[tuple[dict, slabs.Shell]]]:
    """Each piece's shells, in table order."""
    out: dict[str, list] = {}
    for entry, shell in shells():
        out.setdefault(placing(entry)[0], []).append((entry, shell))
    return out


@cache
def masses() -> dict[str, float]:
    """Each piece's mass (kg; a right piece's is one side's), shared out by measured skin."""
    share = lambda entry: (2.0 if entry["side"] == "c" else 1.0) * (2.0 if entry["name"] == FILLED else 1.0)  # noqa: E731
    area = {name: sum(slabs.skin_area(shell) * share(entry) for entry, shell in group) for name, group in members().items()}
    total = sum(a * (2.0 if name.endswith("_r") else 1.0) for name, a in area.items())
    return {name: round(HULL_MASS_KG * a / total, 1) for name, a in area.items()}


def _tip(entry: dict, way: Sequence[float]) -> np.ndarray:
    """The point of a shell's whole table farthest along ``way``."""
    tris = skin(entry, slabs.Shell.of(entry), full=True).reshape(-1, 3)
    d = tris @ np.asarray(way, dtype=float)
    return tris[d > d.max() - 0.02].mean(axis=0)


def anchors_of(name: str, group: Sequence[tuple[dict, slabs.Shell]]) -> dict[str, Anchor]:
    """The hardpoints a piece carries, read off the table."""
    if name == "bridge":
        return {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}
    if name == "body":
        return {"turret": Anchor(turret_seat(), Y_AXIS)}
    if name == "dorsal_fin":
        return {"top": Anchor(_tip(group[0][0], Y_AXIS), Y_AXIS)}
    if name == "nacelle_r":
        ax, ay = NACELLE_AXIS
        return {"main": Anchor((ax, ay, NACELLE_EXIT_Z), Z_AXIS), "retro": Anchor((ax, ay, NACELLE_FRONT_Z), (0.0, 0.0, -1.0)),
                "centre": Anchor((ax, ay, 45.5))}
    if name == "nose":
        tops = [e for e, _ in group if float(_box(e)[1][2]) < 1.5]
        return {"vane_top": Anchor(_tip(max(tops, key=lambda e: _centre(e)[1]), Y_AXIS), Y_AXIS),
                "vane_bottom": Anchor(_tip(min(tops, key=lambda e: _centre(e)[1]), (0.0, -1.0, 0.0)), (0.0, -1.0, 0.0))}
    if name == "nose_r":
        vane = max((e for e, _ in group), key=lambda e: _box(e)[1][0])
        return {"vane": Anchor(_tip(vane, X_AXIS), X_AXIS)}
    if name == "pods_r":
        up, down = sorted((e for e, _ in group), key=lambda e: -_centre(e)[1])
        return {"tip_up": Anchor(_tip(up, (0.6, 0.8, 0.0)), (0.6, 0.8, 0.0)), "tip_down": Anchor(_tip(down, (0.6, -0.8, 0.0)), (0.6, -0.8, 0.0))}
    if name == "pylons_r":
        fin = max((e for e, _ in group), key=lambda e: _size(e)[0] * _size(e)[2])
        return {"tip": Anchor(_tip(fin, X_AXIS), X_AXIS)}
    return {}


FINE = {"nose": 0.6, "nose_r": 0.6, "nose_a": 0.6, "intake_ribs_r": 0.6, "bell_ribs_r": 0.7, "spine_vanes": 0.7, "spine_vanes_r": 0.7,
        "spine_vanes_a": 0.7, "aft_blocks_r": 0.7, "pylons_r": 0.8, "bridge": 0.7}  # thin parts sampled finer so their outline counts


BANDED = {"capsule": tuple(z for band in BAND_Z for z in band), "tank": TANK_BAND_Z + (TANK_NECK_Z,), "bridge": (GLASS_Z,)}  # where the paint changes


def welded(tris: np.ndarray) -> np.ndarray:
    """A skin without the needle faces thinning and banding leave: each edge under ``NEEDLE_M`` closed up into one corner, the one
    nearer the centre plane so mirrored halves still meet, and the faces left flat left out."""
    corners, index = np.unique(np.round(tris.reshape(-1, 3), 7), axis=0, return_inverse=True)
    index = index.reshape(-1, 3)
    root = np.arange(len(corners))
    rank = np.lexsort((corners[:, 2], corners[:, 1], np.abs(corners[:, 0])))  # the corner nearest the centre plane first
    order = np.empty_like(rank)
    order[rank] = np.arange(len(rank))

    def find(k: int) -> int:
        while root[k] != k:
            k = root[k]
        return k

    for f, i in np.argwhere(np.linalg.norm(np.roll(tris, -1, axis=1) - tris, axis=2) < NEEDLE_M):
        a, b = find(index[f, i]), find(index[f, (i + 1) % 3])
        if a != b and float(np.linalg.norm(corners[a] - corners[b])) < NEEDLE_M:
            keep, drop = (a, b) if order[a] < order[b] else (b, a)
            root[drop] = keep
    final = np.array([find(k) for k in range(len(corners))])
    faces = final[index]
    out = corners[faces]
    return out[np.linalg.norm(np.cross(out[:, 1] - out[:, 0], out[:, 2] - out[:, 0]), axis=1) > 1e-10]


def banded(tris: np.ndarray, planes: Sequence[float], axis: int = 2) -> np.ndarray:
    """A skin with its faces split where the paint changes (planes across ``axis``), so a band or patch follows its painted edges
    and not the long flat faces."""
    for at in planes:
        d = tris[:, :, axis] - at
        d[np.abs(d) < 1e-9] = 0.0
        across = (d > 0.0).any(axis=1) & (d < 0.0).any(axis=1)
        out = [tris[~across]]
        for tri, dist in zip(tris[across], d[across], strict=True):
            ring = []
            for i in range(3):
                j = (i + 1) % 3
                ring.append((tri[i], dist[i]))
                if dist[i] * dist[j] < 0.0:
                    ring.append((tri[i] + dist[i] / (dist[i] - dist[j]) * (tri[j] - tri[i]), 0.0))
            for side in (1.0, -1.0):
                poly = [p for p, k in ring if k * side >= 0.0]
                out += [np.array([poly[0], poly[k], poly[k + 1]]) for k in range(1, len(poly) - 1)]
        tris = np.concatenate([out[0], np.array(out[1:]).reshape(-1, 3, 3)])
    # Each flat side redrawn in the fewest triangles again, a band at a time.
    zone = np.digitize(tris[:, :, axis].mean(axis=1), sorted(planes))
    chart = np.unique(slabs.facet_charts(tris)[0] * (len(planes) + 1) + zone, return_inverse=True)[1].reshape(-1)
    return flat_fill.redraw(tris, chart)


def as_built(entry: dict, shell: slabs.Shell, full: bool) -> np.ndarray:
    """A shell's triangles as its piece holds them: thinned, split where the paint changes, its needles closed up."""
    tris = skin(entry, shell, full)
    if entry["name"] in BANDED:
        tris = banded(tris, BANDED[entry["name"]])
    if entry["name"] == "body" and not full:
        # The olive patches' edges along the ridge: only the upper skin wears them.
        up = tris[:, :, 1].mean(axis=1) > CAPSULE_AXIS[1]
        tris = np.concatenate([tris[~up], banded(tris[up], (-FLANK_X[1], -FLANK_X[0], *FLANK_X), axis=0)])
    if not full and entry["side"] == "c":
        half = welded(tris[tris[:, :, 0].mean(axis=1) > 0.0])  # one half closed up and mirrored, so both stay alike
        tris = np.concatenate([half, (half * MIRROR)[:, ::-1]])
    elif not full:
        tris = welded(tris)
    return tris


@cache
def _built() -> dict[int, np.ndarray]:
    """Every shell's drawn skin (``as_built``)."""
    return {id(entry): as_built(entry, shell, False) for entry, shell in shells()}


def _beside(tris: np.ndarray, faces: np.ndarray, shell: np.ndarray) -> np.ndarray:
    """The faces that share a corner with one of ``faces`` on the same shell: drawn with it, so a patch seen inside the hull hangs on
    to the skin round it."""
    corner = np.column_stack([np.repeat(shell, 3), np.round(tris.reshape(-1, 3) * 1000.0).astype(np.int64)])
    _, index = np.unique(corner, axis=0, return_inverse=True)
    index = index.reshape(-1, 3)
    held = np.zeros(int(index.max()) + 1, dtype=bool)
    held[index[faces]] = True
    return held[index].any(axis=1)


@cache
def _left_out() -> dict[int, np.ndarray]:
    """For each shell, the faces the drawn mesh leaves out: those ``hidden`` names that no eye outside sees. The body is
    hollow but open aft, and a face taken for buried by its corners and middles can show through its end."""
    skins = list(_built().values())
    gone = np.concatenate([hidden(entry, tris) for (entry, _), tris in zip(shells(), skins, strict=True)])
    count = np.array([len(tris) for tris in skins])
    paired = np.repeat([entry["side"] == "r" for entry, _ in shells()], count)
    tris = np.concatenate(skins)
    between = np.repeat([entry["side"] == "c" for entry, _ in shells()], count) & (np.abs(tris[:, :, 0]).max(axis=1) < MIDDLE_M)
    tris[between] = tris[between][:, :1]  # shrunk to nothing: they neither show nor stand in the way
    seen = in_sight(np.concatenate([tris, (tris[paired] * MIRROR)[:, ::-1]]), np.concatenate([gone, gone[paired]]))
    shown = gone & seen[: len(tris)]
    shown[paired] |= gone[paired] & seen[len(tris) :]
    gone &= ~(shown | _beside(tris, shown, np.repeat(np.arange(len(count)), count)))
    gone |= between
    return {id(entry): part for (entry, _), part in zip(shells(), np.split(gone, np.cumsum(count)[:-1]), strict=True)}


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every centre, lone and right piece of the Skylark (the pipeline mirrors the right ones); ``full``: built from the whole table,
    the skin the thinned build is checked against."""
    out = []
    left_out = {} if full else _left_out()
    for name, group in members().items():
        _, chunk, side = placing(group[0][0])
        batches = []
        for entry, shell in group:
            tris = as_built(entry, shell, True) if full else _built()[id(entry)]
            kinds = roles(entry, shell, tris)
            gone = np.zeros(len(tris), dtype=bool) if full else left_out[id(entry)]
            kinds = [HIDDEN + kind if g else kind for kind, g in zip(kinds, gone, strict=True)]
            unseen = gone | shut_in(entry, tris)
            glow = np.array([kind.endswith(GLOW) for kind in kinds])
            # A glowing floor is charted apart from the dark rim round it, so the atlas's padding keeps its glow off the rim.
            for part in (glow, ~glow):
                if part.any():
                    batches.append((tris[part], [kind for kind, p in zip(kinds, part, strict=True) if p], unseen[part]))
        seen = [tris[~gone] for tris, _, gone in batches]
        if len(batches) > 1 and any(not np.array_equal(a, b) for a, b in zip(coplanar.separate_pieces(seen), seen, strict=True)):
            # Shells of one piece laid face to face where the eye sees them (the nose's struts on its vanes) would z-fight.
            batches = [(moved, kinds, gone) for moved, (_, kinds, gone) in zip(coplanar.separate_pieces([b[0] for b in batches]), batches, strict=True)]
        hiding = [burial(entry, shell) for entry, shell in group if buries(entry)]
        solid = None if not hiding else hiding[0] if len(hiding) == 1 else union(*hiding)
        hits = piece_hits(name, [(entry, shell, skin(entry, shell, full=True)) for entry, shell in group], side == CENTRE)
        out.append(piece(name, chunk, soup(style, batches, charted), masses()[name], side, solid=solid, collision=hits,
                         anchors=anchors_of(name, group), fine=FINE.get(name, 1.0)))  # fmt: skip
    layouts.dress((p.part for p in out), layouts.skylark())
    return out


__all__ = ["BAND_Z", "CAPSULE_AXIS", "EYE", "LENGTH_M", "NACELLE_AXIS", "NACELLE_EXIT_R", "NACELLE_EXIT_Z", "NACELLE_FRONT_Z", "NACELLE_INTAKE_R",
           "TURRET", "TURRET_BASE_R", "TURRET_Z", "assemble", "drawn", "measured", "on_skin", "shells"]

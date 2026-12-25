"""The Saturn's shared lead ship and engine, built from the shells measured off the Saturn 4 transport's STL (M10-T97, Q129;
``tools/refview/saturn_measure.py`` writes ``saturn_lead_data.json``).

Every Saturn carries the same lead ship (Q16): the antenna and dish under the nose, the command disc with its fins, the neck,
the forward and aft frames, the drum frame (three drums round the truss drum, their plates and spokes) and the engine (collar,
core and four side tanks, feed pipes, manifold, throat and bell). Each is a stack of slabs (``parts/slabs.py``), as the crew
shuttle's shells are; the mesh is the thinned table, while burial volumes keep the whole of it.

Frame: the generator's (x to starboard, y up from the spine's axis, z aft from the dish's face); the engine's table runs from
its collar's front, so a Saturn places it where its last section ends and the Saturn 3 scales it (Q20). The paint follows the
approved scheme: rim windows, the rust ring and white hub on the disc's top, dark fins, RCS faces on the drums' ends, the
engine's dark fittings and its glowing bell.
"""

from __future__ import annotations

import json
import math
from collections.abc import Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import scaled_part, scaled_solid
from ..core.geometry import Material, Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Collision, Part, flat_fill, saturn_bridge, slabs
from .saturn import CENTRE, COLLAR_RADIUS, ENGINE_LENGTH, RIGHT, Piece
from .solids import Solid, union

DATA = Path(__file__).with_name("saturn_lead_data.json")
MIRROR = np.array([-1.0, 1.0, 1.0])
LEAN_TOL_M, LEAN_FINE_M, LEAN_SLENDER_M = 0.05, 0.01, 0.6  # as the crew shuttle: thin shells keep their roundness
# The engine's round tanks and pipes are thinned coarser: seen from metres away, their sections still hold (M10-T97's reduction).
LEAN_TOLS = {"engine_core_tank": 0.05, "engine_tank": 0.05, "engine_pipe": 0.05, "engine_manifold": 0.05}
FINE_BELOW_M = 1.5  # a piece thinner than this is sampled at half spacing, so its outline counts
NEEDLE_M = 0.015  # an edge this short is a needle the slabs left, closed up (``welded``); under the bell's 2 cm lip
DISH_HALF_SEGMENTS = 20  # the dish drawn round: 40 sides, as the lathe before the measure (the maintainer, 2026-12-04)
DISH_CREASE_DEG = 35.0  # the dish shades smooth across its bands, with a crease at the lip and the back's edge
DISH_LIP_M, SPIKE_M = 3.35, 0.6  # radii: the lip and rim outside, the spike inside
SPIKE_FINE = 0.25  # the antenna sampled finer: its spike is the ship's thin forward extreme (as the old build's)
TIP_RING_M = 0.003  # a spike's first section this wide (on its half) is the first the build keeps
UNTHINNED = ("engine_body", "antenna")  # drawn from their whole tables: the bell's 2 cm lip and the spike's tip, the hull's two ends
FOOT_SINK_M = 0.025  # each top fin's foot sunk this much deeper into the disc than the one before, so no two feet z-fight
SET_BACK_M = {("drum_posts", "r"): 0.03}  # the spokes' faces, behind the posts' (more than the flicker scan's 2 cm)
CENTRE_CUT = ("drum_posts",)  # right shells reaching across the centre plane inside the truss drum: cut and closed there

# The disc's paint, measured off its table: the centre and the rim's window band, the rust ring's outer edge (radius 11 m lies
# where the top's second facet ring crosses y 1.83) and the white hub inside radius 2.5.
DISC_CENTRE = (0.0, 19.06)  # x, z
WINDOW_HALF_HEIGHT = 0.3
WINDOW_STEP_DEG = 3.75  # two windows to every frame
RUST_EDGE_Y = 1.83
HUB_RADIUS = 2.5
# The engine's body: where the rod ends and the throat starts (from the collar's front).
ENGINE_COLLAR_END = 2.2
ENGINE_THROAT_Z = 16.5

# Mass by part (kg; a right part's twin weighs the same): the lead ship and engine weigh what the parts they replace did, so each
# Saturn keeps its ShipSpec mass.
MASS = {
    "antenna": 12_000.0, "disc": 1_438_000.0, "disc_fins_top": 5_000.0, "disc_fins_top_r": 2_500.0, "disc_fins_bottom": 5_000.0,
    "disc_fins_bottom_r": 2_500.0, "corner_wedge_r": 40_000.0, "neck": 60_000.0, "neck_r": 8_000.0, "frame_fwd": 20_000.0,
    "frame_fwd_r": 25_000.0, "frame_aft": 20_000.0, "frame_aft_r": 25_000.0, "cross_plate": 4_000.0, "side_box_fwd_r": 6_000.0,
    "side_box_aft_r": 6_000.0, "drum_top": 60_000.0, "drum_low_r": 60_000.0, "drum_truss": 60_000.0, "drum_truss_neck": 3_000.0,
    "drum_posts": 12_000.0, "drum_posts_r": 12_000.0, "engine_body": 370_000.0, "engine_core_tank": 200_000.0,
    "engine_tank": 120_000.0, "engine_tank_r": 60_000.0, "engine_pipe_r": 10_000.0, "engine_manifold": 40_000.0,
    "engine_struts_r": 5_000.0,
}  # fmt: skip
AFT_ONLY = ("frame_aft", "side_box_aft")  # behind the drum frame: the Saturn 3's truss runs on there instead


@cache
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells(region: str) -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell of ``lead`` or ``engine`` with its table entry; ``side`` is ``c`` (astride the centre plane, its
    starboard half measured) or ``r`` (one of a mirrored pair)."""
    return tuple((entry, tipped(entry, slabs.Shell.of(entry))) for entry in table()[region]["shells"])


def tipped(entry: dict, shell: slabs.Shell) -> slabs.Shell:
    """A shell whose point the measure could not section (the antenna's spike: its first slabs are slivers on the centre plane,
    a few centimetres short of the tip) given it back: one slab from the tip to the first real section, closing on it."""
    if not np.allclose(shell.frame, np.eye(3)):
        return shell
    start = _box(entry)[0][shell.axis]
    if shell.slabs[0].t0 - start < 1e-3:
        return shell
    for k, slab in enumerate(shell.slabs):
        if len(slab.outlines) != 1:
            return shell
        ring = slab.outlines[0][:, :2]
        if float(np.ptp(ring, axis=0).min()) > TIP_RING_M:
            tip = np.repeat(ring.mean(axis=0)[None, :], len(ring), axis=0)
            return slabs.Shell(shell.axis, (slabs.Slab(float(start), slab.t0, (np.hstack([tip, ring]),)), *shell.slabs[k:]), shell.frame)
    return shell


def _box(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def skin(entry: dict, shell: slabs.Shell) -> np.ndarray:
    """A shell's triangles, thinned (the engine's lathe whole, so its bell keeps its thin lip); one astride the centre plane as
    its starboard half, without the wall on the plane (:func:`both_halves` adds the other)."""
    slender = float(np.sort(_box(entry)[1] - _box(entry)[0])[1]) < LEAN_SLENDER_M
    whole = entry["name"] in UNTHINNED
    tris = slabs.triangles(shell if whole else slabs.lean(shell, LEAN_FINE_M if slender else LEAN_TOLS.get(entry["name"], LEAN_TOL_M)))
    if entry is _dish():  # round and smooth, not flat-filled: its bands are not flat
        tris = slabs.triangles(round_loops(shell, _dish_centre()))
        return tris[np.abs(tris[:, :, 0]).max(axis=1) > 1e-6]
    tris = slabs.flat_sides(tris)
    tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    if entry["name"] != "antenna":  # the spike's tip is a needle by design
        tris = welded(tris)
    if entry["side"] != CENTRE:
        return tris
    return tris[np.abs(tris[:, :, 0]).max(axis=1) > 1e-6]


def _dish_centre() -> np.ndarray:
    """The dish's axis across it (x, y): the middle of its box."""
    lo, hi = _box(_dish())
    return np.array([0.0, 0.5 * (lo[1] + hi[1])])


def _radius(ring: np.ndarray, centre: np.ndarray) -> float:
    return float(np.linalg.norm(ring - centre, axis=1).mean())


def round_loops(shell: slabs.Shell, centre: np.ndarray, half: int = DISH_HALF_SEGMENTS) -> slabs.Shell:
    """A round shell's half-loops redrawn as true half circles of their measured radii: the measure's few corners read as
    facets on a dish seen face-on."""
    out = []
    for slab in shell.slabs:
        loops = []
        for loop in slab.outlines:
            r0, r1 = _radius(loop[:, :2], centre), _radius(loop[:, 2:], centre)
            if max(r0, r1) < SPIKE_M:  # the spike keeps its measured loops: a round one splits its tip into slivers
                loops.append(loop)
                continue
            ends = loop[:, 2:] if r1 >= r0 else loop[:, :2]
            a = np.linspace(-0.5 * np.pi, 0.5 * np.pi, half + 1)
            if ends[0, 1] > ends[-1, 1]:  # the measured loop runs top to bottom: keep its winding
                a = a[::-1]
            ring = np.stack([np.cos(a), np.sin(a)], axis=1)
            loops.append(np.hstack([centre + r0 * ring, centre + r1 * ring]))
        out.append(slabs.Slab(slab.t0, slab.t1, tuple(loops)))
    return slabs.Shell(shell.axis, tuple(out), shell.frame)


def smooth_normals(tris: np.ndarray, crease_deg: float = DISH_CREASE_DEG) -> np.ndarray:
    """A normal per corner shared by the faces that meet there turned less than ``crease_deg`` apart, so a round part
    shades smooth and keeps its edges."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])  # area-weighted
    unit = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    keys = np.unique(np.round(tris.reshape(-1, 3), 5), axis=0, return_inverse=True)[1].reshape(-1)
    face = np.repeat(np.arange(len(tris)), 3)
    out = np.empty((len(keys), 3))
    cos = np.cos(np.radians(crease_deg))
    for k in np.unique(keys):
        corners = np.flatnonzero(keys == k)
        faces = face[corners]
        near = unit[faces] @ unit[faces].T >= cos
        summed = near.astype(float) @ n[faces]
        out[corners] = summed / np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1e-12)
    return out.reshape(-1, 3, 3)


def welded(tris: np.ndarray, needle: float = NEEDLE_M) -> np.ndarray:
    """A skin without the needle faces the slabs and the thinning leave: each edge under ``needle`` closed up into one corner (the
    one nearer the centre plane, so mirrored halves still meet) and the faces left flat dropped."""
    corners, index = np.unique(np.round(tris.reshape(-1, 3), 7), axis=0, return_inverse=True)
    index = index.reshape(-1, 3)
    root = np.arange(len(corners))
    rank = np.lexsort((corners[:, 2], corners[:, 1], np.abs(corners[:, 0])))
    order = np.empty_like(rank)
    order[rank] = np.arange(len(rank))

    def find(k: int) -> int:
        while root[k] != k:
            k = root[k]
        return k

    for f, i in np.argwhere(np.linalg.norm(np.roll(tris, -1, axis=1) - tris, axis=2) < needle):
        a, b = find(index[f, i]), find(index[f, (i + 1) % 3])
        if a != b and float(np.linalg.norm(corners[a] - corners[b])) < needle:
            keep, drop = (a, b) if order[a] < order[b] else (b, a)
            root[drop] = keep
    out = corners[np.array([find(k) for k in range(len(corners))])[index]]
    return out[np.linalg.norm(np.cross(out[:, 1] - out[:, 0], out[:, 2] - out[:, 0]), axis=1) > 1e-10]


def both_halves(tris: np.ndarray, roles: list[str]) -> tuple[np.ndarray, list[str]]:
    """A centre shell's half and its mirror image (painted first, so the two halves' cuts match exactly)."""
    return np.concatenate([tris, (tris * MIRROR)[:, ::-1]]), roles + roles


def set_back(name: str, entry: dict, tris: np.ndarray, order: int = 0) -> np.ndarray:
    """Faces that would lie in the planes of a neighbour's, moved off them so the two never z-fight (burial volumes keep the
    measured size): the drum frame's spokes drawn a little thinner than its posts, the top fins' feet sunk into the disc, each
    deeper by its ``order`` in the part."""
    lo, hi = _box(entry)
    out = tris.copy()
    if name == "disc_fins_top":
        foot = out[:, :, 1] < lo[1] + 1e-3
        out[:, :, 1][foot] -= FOOT_SINK_M * (order + 1)
    inset = SET_BACK_M.get((name, entry["side"]))
    if inset is not None:
        axis = int(np.argmin(hi - lo))
        mid, half = 0.5 * (lo[axis] + hi[axis]), 0.5 * (hi[axis] - lo[axis])
        out[:, :, axis] = mid + (out[:, :, axis] - mid) * (half - inset) / half
    return out


def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table."""
    lo, hi = shell.bounds()
    if entry["side"] != CENTRE:
        return Solid(lambda p, margin: slabs.contains(shell, p, margin), (lo, hi))
    # Measured on its starboard half, open on the centre plane: a point there is taken a little inside, not on an edge.
    def test(p: np.ndarray, margin: float) -> np.ndarray:
        q = p * np.array([0.0, 1.0, 1.0])
        q[:, 0] = np.maximum(np.abs(p[:, 0]), 2.0 * margin + 1e-4)
        return slabs.contains(shell, q, margin)

    return Solid(test, (lo * np.array([0.0, 1.0, 1.0]) - np.array([hi[0], 0.0, 0.0]), hi))


# --- paint ---------------------------------------------------------------------------------------------------------------------
def split(tris: np.ndarray, normal: Sequence[float], at: float) -> np.ndarray:
    """The same skin with every triangle the plane crosses cut along it, so paint can change there."""
    n = np.asarray(normal, dtype=float)
    d = tris @ n - at
    d[np.abs(d) < 1e-9] = 0.0
    cross = (d > 0.0).any(axis=1) & (d < 0.0).any(axis=1)
    out = [tris[~cross]]
    for tri, dist in zip(tris[cross], d[cross], strict=True):
        for sign in (1.0, -1.0):
            ring = []
            for i in range(3):
                j = (i + 1) % 3
                if dist[i] * sign >= 0.0:
                    ring.append(tri[i])
                if dist[i] * dist[j] < 0.0:
                    ring.append(tri[i] + dist[i] / (dist[i] - dist[j]) * (tri[j] - tri[i]))
            out += [np.array([[ring[0], ring[k], ring[k + 1]]]) for k in range(1, len(ring) - 1)]
    return np.concatenate(out)


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def disc_paint(tris: np.ndarray) -> tuple[np.ndarray, list[str]]:
    """The disc: windows round the rim, the rust ring and white hub on top, plain hull elsewhere."""
    cx, cz = DISC_CENTRE
    for y in (-WINDOW_HALF_HEIGHT, WINDOW_HALF_HEIGHT, RUST_EDGE_Y):
        tris = split(tris, (0.0, 1.0, 0.0), y)
    # Only the window band is cut into frames, and only the flat top round the hub into its octagon.
    n, c = _normals(tris), tris.mean(axis=1)
    band = (np.abs(n[:, 1]) < 0.5) & (np.abs(c[:, 1]) < WINDOW_HALF_HEIGHT)
    hub = (n[:, 1] > 0.5) & (hypot(c[:, 0] - cx, c[:, 2] - cz) < HUB_RADIUS + 3.0)
    rim, flat, rest = tris[band], tris[hub & ~band], tris[~band & ~hub]
    for k in range(int(round(180.0 / WINDOW_STEP_DEG))):
        a = math.radians(k * WINDOW_STEP_DEG)
        rim = split(rim, (math.cos(a), 0.0, -math.sin(a)), cx * math.cos(a) - cz * math.sin(a))
    for k in range(8):  # an octagon round the hub
        a = math.radians(22.5 + 45.0 * k)
        flat = split(flat, (math.sin(a), 0.0, math.cos(a)), cx * math.sin(a) + cz * math.cos(a) + HUB_RADIUS)
    tris = np.concatenate([rest, rim, flat])
    n, c = _normals(tris), tris.mean(axis=1)
    rho = hypot(c[:, 0] - cx, c[:, 2] - cz)
    angle = np.degrees(np.arctan2(c[:, 0] - cx, -(c[:, 2] - cz))) % 360.0
    rim = (np.abs(n[:, 1]) < 0.5) & (np.abs(c[:, 1]) < WINDOW_HALF_HEIGHT) & (n[:, 2] < 0.9)
    window = rim & (np.floor(angle / WINDOW_STEP_DEG + 1e-6).astype(int) % 3 != 0)
    top = n[:, 1] > 0.5
    roles = np.full(len(tris), "hull", dtype=object)
    roles[top & (c[:, 1] > RUST_EDGE_Y) & (rho > HUB_RADIUS)] = "disc_ring"
    roles[top & (rho < HUB_RADIUS)] = "disc_hub"
    roles[window] = "window"
    return tris, list(roles)


def merged(tris: np.ndarray, roles: Sequence[str]) -> tuple[np.ndarray, list[str]]:
    """The same skin and paint with each flat side of one paint drawn in the fewest triangles: the paint's cuts and the slabs'
    steps leave many slivers on a flat side. Redrawn in one pass, so a corner another side still uses stays."""
    names = np.asarray(roles, dtype=object)
    kinds, role_id = np.unique(names, return_inverse=True)
    side = slabs.facet_charts(tris)[0]
    chart = side * len(kinds) + role_id
    out = flat_fill.redraw(tris, chart)
    # Each new face lies inside the old faces of its own side and paint: the one holding its middle most deeply names its paint.
    mid = out.mean(axis=1)
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    n = np.cross(b - a, c - a)
    nn = np.maximum(np.einsum("ij,ij->i", n, n), 1e-30)
    found = np.empty(len(out), dtype=int)
    for k in range(len(out)):
        w = np.stack([np.einsum("ij,ij->i", np.cross(c - b, mid[k] - b), n), np.einsum("ij,ij->i", np.cross(a - c, mid[k] - c), n),
                      np.einsum("ij,ij->i", np.cross(b - a, mid[k] - a), n)]) / nn  # fmt: skip
        off = np.abs(np.einsum("ij,ij->i", mid[k] - a, n)) / np.sqrt(nn)
        depth = np.where(off < 1e-3, w.min(axis=0), -np.inf)
        found[k] = int(np.argmax(depth))
    return out, list(names[found])


def engine_body_paint(tris: np.ndarray) -> list[str]:
    """The engine's lathe: a hull-grey collar with dark faces, the dark rod, the bell's outside and its glowing inside."""
    n, c = _normals(tris), tris.mean(axis=1)
    rho = hypot(c[:, 0], c[:, 1])
    outward = (n[:, 0] * c[:, 0] + n[:, 1] * c[:, 1]) / np.maximum(rho, 1e-9)
    roles = np.full(len(tris), "hull_dark", dtype=object)
    roles[(c[:, 2] < ENGINE_COLLAR_END) & (np.abs(n[:, 2]) < 0.7)] = "hull"
    bell = c[:, 2] > ENGINE_THROAT_Z
    roles[bell] = "nozzle"
    roles[bell & ((outward < -0.05) | ((n[:, 2] > 0.7) & (rho < 2.0)))] = "nozzle_throat"
    return list(roles)


def roles_of(name: str, entry: dict, tris: np.ndarray) -> tuple[np.ndarray, list[str]]:
    """A shell's faces with their paint roles (the disc's may be cut for its windows and rings)."""
    n = _normals(tris)
    if name == "disc":
        return disc_paint(tris)
    if name == "engine_body":
        return tris, engine_body_paint(tris)
    if name in ("disc_fins_top", "disc_fins_bottom"):
        return tris, ["disc_fin"] * len(tris)
    if name in ("engine_pipe", "engine_struts", "engine_manifold"):
        return tris, ["hull_dark"] * len(tris)
    if name.startswith("drum_") and name != "drum_truss_neck" and name != "drum_posts":
        return tris, ["rcs" if abs(v) > 0.7 else "hull" for v in n[:, 2]]
    if name == "antenna" and entry is _dish():
        # The old lathe's paint: the bowl light; the lip, rim, back and spike dark.
        r = np.linalg.norm(tris.mean(axis=1)[:, :2] - _dish_centre(), axis=1)
        bowl = (n[:, 2] < -0.2) & (r < DISH_LIP_M) & (r > SPIKE_M)
        return tris, ["hull" if b else "hull_dark" for b in bowl]
    return tris, ["hull"] * len(tris)


@cache
def _dish() -> dict:
    """The antenna's dish: its biggest shell."""
    antenna = [entry for entry, _ in shells("lead") if entry["name"] == "antenna"]
    return max(antenna, key=lambda e: float(np.prod(_box(e)[1] - _box(e)[0])))


def box_projection(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Each face's way (the axis and sign its normal leans along most, 0 to 5) and its corners seen along that axis (metres)."""
    n = _normals(tris)
    axis = np.argmax(np.abs(n), axis=1)
    way = 2 * axis + (n[np.arange(len(n)), axis] < 0.0)
    uv = np.zeros((len(tris), 3, 2))
    for a in range(3):
        sel = axis == a
        u, v = slabs.PLANE_AXES[a]
        uv[sel] = tris[sel][:, :, [u, v]]
    return way, uv


# Round shells are unwrapped round their axis (the axis and the shell's box centre across it) instead of a chart per facet:
# a low-poly drum or lens would otherwise cost the atlas hundreds of islands.
ROUND = {"disc": 1, "drum_top": 2, "drum_low": 2, "drum_truss": 2, "drum_truss_neck": 2, "engine_body": 2, "engine_core_tank": 2,
         "engine_tank": 2, "engine_manifold": 2}  # fmt: skip
CAP_NORMAL = 0.7  # a face turned further along the axis than this is an end, laid flat across it (the disc: 0.3, its faces)


def round_charts(tris: np.ndarray, roles: Sequence[str], axis: int, centre: Sequence[float]) -> tuple[np.ndarray, np.ndarray]:
    """A round shell's charts: its sides unwrapped round ``axis`` through ``centre`` (the two other coordinates), each end laid
    flat; one chart per part and paint role, so faces that share texels share their paint."""
    u, v = slabs.PLANE_AXES[axis]
    n = _normals(tris)
    cap = 0.3 if axis == 1 else CAP_NORMAL
    part = np.where(np.abs(n[:, axis]) < cap, 0, np.where(n[:, axis] > 0.0, 1, 2))
    du, dv = tris[:, :, u] - centre[0], tris[:, :, v] - centre[1]
    mid = np.arctan2(dv.mean(axis=1), du.mean(axis=1))
    angle = mid[:, None] + (np.arctan2(dv, du) - mid[:, None] + np.pi) % (2.0 * np.pi) - np.pi
    radius = float(hypot(du, dv)[part == 0].mean()) if (part == 0).any() else 1.0
    side_uv = np.stack([angle * radius, tris[:, :, axis]], axis=2)
    flat_uv = np.stack([tris[:, :, u], tris[:, :, v]], axis=2)
    uv = np.where((part == 0)[:, None, None], side_uv, flat_uv)
    keys = [f"{p}:{r}" for p, r in zip(part, roles, strict=True)]
    return np.unique(keys, return_inverse=True)[1].reshape(-1), uv


def soup(style: Style, batches: Sequence[tuple[np.ndarray, list[str], tuple[int, tuple[float, float]] | None, np.ndarray | None]]) -> Mesh:
    """Shells' triangles with their roles as one flat-shaded mesh (a batch with corner normals shades smooth). A round shell is unwrapped; the part's other shells share six
    charts a paint role, each the faces turned one way seen along that axis: a few full islands for a part of many small
    fittings, where a chart per flat side would cost the atlas hundreds (faces seen over each other share their texels)."""
    materials: list[Material] = []
    tris_all, index, charts, uvs, normals = [], [], [], [], []
    shared: dict[tuple[int, str], int] = {}
    base = 0
    for tris, names, rounded, corner_normals in batches:
        if not len(tris):
            continue
        for role in dict.fromkeys(names):
            if style.material(role) not in materials:
                materials.append(style.material(role))
        if rounded is None:
            way, uv = box_projection(tris)
            chart = np.array([shared.setdefault((int(w), r), -1 - len(shared)) for w, r in zip(way, names, strict=True)])
        else:
            chart, uv = round_charts(tris, names, *rounded)
            chart = chart + base
            base += int(chart.max() - base) + 1
        tris_all.append(tris)
        normals.append(np.repeat(_normals(tris)[:, None, :], 3, axis=1) if corner_normals is None else corner_normals)
        index.append(np.array([materials.index(style.material(role)) for role in names]))
        charts.append(chart)
        uvs.append(uv)
    tris = np.concatenate(tris_all)
    chart = np.concatenate(charts)
    chart = np.where(chart < 0, base - 1 - chart, chart)  # the shared charts after the round shells'
    smooth = any(b[3] is not None for b in batches if len(b[0]))
    vertex_normal = np.concatenate(normals).reshape(-1, 3) if smooth else None
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.concatenate(index), tuple(materials), chart, np.concatenate(uvs),
                vertex_normal)


def _round(name: str, entry: dict) -> tuple[int, tuple[float, float]] | None:
    """How a shell is unwrapped if round: its axis and centre across it (the antenna's dish round its own)."""
    axis = ROUND.get(name, 2 if name == "antenna" and entry is _dish() else None)
    if axis is None:
        return None
    lo, hi = _box(entry)
    u, v = slabs.PLANE_AXES[axis]
    c = 0.5 * (lo + hi)
    if entry["side"] == CENTRE:
        c[0] = 0.0
    return axis, (float(c[u]), float(c[v]))


# --- pieces --------------------------------------------------------------------------------------------------------------------
def _hit(name: str, members: Sequence[dict]) -> Collision:
    """A box round a part's shells, both sides of a mirrored one."""
    lo = np.min([_box(e)[0] for e in members], axis=0)
    hi = np.max([_box(e)[1] for e in members], axis=0)
    if any(e["side"] == RIGHT for e in members):
        lo[0] = min(lo[0], -hi[0])
        hi[0] = max(hi[0], -lo[0])
    return Collision("box", 0.5 * (lo + hi), size=hi - lo, name=name)


# The hit boxes (``hardpoints.collision``), each round the parts named: the same coarse set the lead ship had.
HITS = {
    "antenna": ("antenna",),
    "disc": ("disc", "disc_fins_top", "disc_fins_bottom", "corner_wedge", "neck"),
    "frame_fwd": ("frame_fwd", "cross_plate"),
    "side_box_fwd": ("side_box_fwd",),
    "frame_aft": ("frame_aft",),
    "side_box_aft": ("side_box_aft",),
    "drum_truss": ("drum_top", "drum_low", "drum_truss", "drum_truss_neck", "drum_posts"),
}


def _pieces(region: str, style: Style, skip: Sequence[str] = ()) -> list[Piece]:
    groups: dict[tuple[str, str], list[tuple[dict, slabs.Shell]]] = {}
    for entry, shell in shells(region):
        if entry["name"] not in skip:
            groups.setdefault((entry["name"], entry["side"]), []).append((entry, shell))
    by_name: dict[str, list[dict]] = {}
    for (name, _side), members in groups.items():
        by_name.setdefault(name, []).extend(e for e, _ in members)
    out = []
    for (name, side), members in groups.items():
        batches = []
        for order, (entry, shell) in enumerate(members):
            tris = set_back(name, entry, skin(entry, shell), order)
            if name in CENTRE_CUT and entry["side"] == RIGHT:
                tris = slabs.cut(tris, 0, 0.0, np.inf)[0]
            dish = entry is _dish()
            tris, roles = roles_of(name, entry, tris) if dish else merged(*roles_of(name, entry, tris))
            if entry["side"] == CENTRE:
                tris, roles = both_halves(tris, roles)
            batches.append((tris, roles, _round(name, entry), smooth_normals(tris) if dish else None))
        mesh = saturn_bridge.named(soup(style, batches)) if name == "disc" else soup(style, batches)
        solid = union(*(solid_of(entry, shell) for entry, shell in members))
        key = name if side == CENTRE else f"{name}_r"
        mass = MASS.get(key, 2_000.0)  # a fitting not listed
        hits = []
        if name in HITS and (side == CENTRE or not any(e["side"] == CENTRE for e in by_name[name])):
            # Half of a mirrored part's box: the pipeline mirrors a right part's shapes with it.
            members_all = [e for part in HITS[name] for e in by_name.get(part, ())]
            box = _hit("", members_all)
            if side == RIGHT:
                lo, hi = box.center - 0.5 * box.size, box.center + 0.5 * box.size
                lo[0] = max(lo[0], 0.0)
                box = Collision("box", 0.5 * (lo + hi), size=hi - lo)
            hits.append(box)
        thin = float(np.sort(np.ptp(mesh.vertices, axis=0))[1]) < FINE_BELOW_M
        fine = SPIKE_FINE if name == "antenna" else 0.5 if thin else 1.0
        out.append(Piece(Part(key if side == CENTRE else name, mesh, {}, hits, mass, ""), solid, side, fine))
    return out


def lead_pieces(style: Style, aft: bool = True) -> list[Piece]:
    """The lead ship, from the antenna to the aft frame (``aft`` off: to the drum frame, the Saturn 3's)."""
    return _pieces("lead", style, () if aft else AFT_ONLY)


def engine_pieces(style: Style, k: float = 1.0) -> list[Piece]:
    """The engine from its collar's front (z = 0), ``k`` times its size (the Saturn 3's slim engine, Q20); masses by volume."""
    if k <= 0.0:
        raise ValueError("the engine's scale must be positive")
    pieces = _pieces("engine", style)
    length, radius = ENGINE_LENGTH, COLLAR_RADIUS  # the hit capsule round collar and bell
    out = []
    for p in pieces:
        part = p.part
        if part.name == "engine_body":
            part = Part(part.name, part.mesh, {}, [Collision("capsule", (0.0, 0.0, 0.5 * length), radius=radius, height=length)],
                        part.mass_kg, part.group)  # fmt: skip
        if k != 1.0:
            out.append(Piece(scaled_part(part, k), scaled_solid(p.solid, k), p.side, p.fine))
        else:
            out.append(Piece(part, p.solid, p.side, p.fine))
    return out


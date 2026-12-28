"""The civilian station's hull as capital modules: its source model's own shells (``parts/centauri_station_source.py``) sorted into
damage sections, with their paint and collision, and the fittings this project adds: lit windows and small machinery on the belt, rails on the
plates and small machinery round the pipes between them.

Authored frame: x to starboard, y up from the belt's middle, z aft from the front face; meters. The four sides differ a little in the
model, so nothing is mirrored. Every added piece has its size in meters, whatever the station's own size is.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core import coplanar, open_skin, stl_clean
from ..core.curved_refine import skinned
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from . import centauri_station_source as source

HULL_POINTS = 24
CREASE_DEG = 32.0
ROD_SIDES = 12  # a mast or an antenna is a closed round rod of this many sides on the model's own line
APART_M, APART_ROUNDS = 0.025, 30  # faces nearer than this are set apart; the belt's strips lie many deep, and a row of them gives way one by one
ARM_FACES = 350  # a curved arm is thinned to about this many faces, from 908
PAINT = {
    "plate": "hull", "core": "hull_dark", "platform": "hull_panel", "fin": "hull_panel", "arm": "barrel", "arm_box": "stripe",
    "pipe": "barrel", "machinery": "hull_dark", "antenna": "rcs", "mast": "rcs", "foot": "hull_panel", "belt": "interior",
}  # fmt: skip
SOLID = ("plate", "core", "foot", "platform", "arm_box")  # one convex hull a shell
THIN = ("antenna", "mast")  # long rods: a capsule each, so a shot beside one passes

WINDOW_M = (1.5, 1.8)  # a pane's width and height
WINDOW_PITCH_M, DECK_M = 2.7, 3.1
GROUP_PITCHES = (4, 18)  # panes stand in groups this many wide, each on its own decks, with dark stretches between
LIT_SHARE, DECK_SHARE, PANE_SHARE = 0.72, 0.75, 0.88  # of the groups, of a lit group's decks, and of the panes on such a deck
PROUD_M = 0.12
BELT_TRIES = 900  # pieces of small machinery tried on a side of the belt, of which those stay that find a free place
BELT_PIECES = 92  # and at most this many
BELT_BLOCK_M, BELT_PIPE_M = ((2.5, 8.0), (1.6, 4.2), (0.7, 2.2)), ((9.0, 38.0), (0.8, 1.3), (0.7, 1.1))  # width, height and how far out they stand
BELT_CLEAR_M, BELT_STEP_M = 0.35, 5.0  # the gap round a piece, and the deepest step of the belt's skin one may bridge
BELT_LEVEL_M = 0.05  # no side of a piece lies this near the plane of a belt face it meets, or the two would flicker
RAIL_M, RAIL_MIN_M = 0.9, 40.0  # a rail's thickness, and the shortest edge that gets one
RAIL_TURN_DEG = 35.0
STRIP_EVEN = 0.12  # a plate's corner bevel faces both of its sides alike, to within this
RAIL_SHORT_M = 0.3  # a rail ends this far short of its edge's end, clear of the face there
# The channel between two plates, on its sloping floor (the core's side): how far up the slope things stand, and how far off its middle line.
CHANNEL_M = (42.0, 164.0)
CHANNEL_HALF_M = 49.0
PIPE_X_M, PIPE_RISE_M, COLLAR_M = 10.2, 1.8, (6.3, 2.4)  # the two main pipes' lines, how high they lie, and a collar's radius and length
COLLAR_PITCH_M, RIB_PITCH_M = 15.0, 12.0
RIB_M = (1.2, 1.8)  # a rib's width and height
CONDUITS_M = (20.0, 45.0)  # the thin lines beside the pipes
BOX_SHARE = 0.45  # of the bays between two ribs hold a box
STACKED = ("belt", "core")  # the parts whose great slabs lie on each other: most of those faces are shut in between
SLAB_M = 300.0  # a shell this wide both ways is such a slab; the belt's strips stay whole, their backs show at a slant
SIGHT_PX_M = 0.4  # how finely it is asked which of those an eye outside sees


def section_of(name: str, middle: np.ndarray) -> str:
    """The damage section a shell belongs to, by its part and where it stands."""
    if name == "belt":
        return "belt"
    if name == "core":
        return "reactor"
    if name in ("mast", "foot"):
        return "bridge" if middle[1] > 0.0 else "lower_masts"
    return f"{'upper' if middle[1] > 0.0 else 'lower'}_{'fore' if middle[2] < source.MIDDLE_Z else 'aft'}"


SECTIONS = ("bridge", "upper_fore", "upper_aft", "belt", "reactor", "lower_fore", "lower_aft", "lower_masts")


def _hash(*keys: int) -> float:
    h = 2166136261
    for k in keys:
        h = ((h ^ (k & 0xFFFF)) * 16777619) & 0xFFFFFFFF
        h ^= h >> 13
    return (h & 0xFFFF) / 65535.0


def _rod(tris: np.ndarray) -> np.ndarray:
    """A closed round rod in a straight tube's place: the file's tubes are slivers their whole length, inside and out."""
    p = tris.reshape(-1, 3)
    low, high = p.min(axis=0), p.max(axis=0)
    axis = int(np.argmax(high - low))
    u, v = (axis + 1) % 3, (axis + 2) % 3
    turn = 2.0 * np.pi * np.arange(ROD_SIDES) / ROD_SIDES
    ends = np.empty((2, ROD_SIDES, 3))
    for end, at in enumerate((low[axis], high[axis])):
        ends[end, :, axis] = at
        ends[end, :, u] = (low[u] + high[u]) / 2.0 + (high[u] - low[u]) / 2.0 * np.cos(turn)
        ends[end, :, v] = (low[v] + high[v]) / 2.0 + (high[v] - low[v]) / 2.0 * np.sin(turn)
    a, b = ends
    out = []
    for k in range(ROD_SIDES):
        j = (k + 1) % ROD_SIDES
        out += [(a[k], a[j], b[j]), (a[k], b[j], b[k])]
    for k in range(1, ROD_SIDES - 1):
        out += [(a[0], a[k + 1], a[k]), (b[0], b[k], b[k + 1])]
    return np.array(out)


@functools.lru_cache(maxsize=1)
def shells() -> tuple[tuple[str, np.ndarray], ...]:
    """The model's shells as drawn: the arms thinned, the masts and antennas as plain rods, and faces that lay in one plane set a little
    apart, or the belt's overlapping strips would flicker."""
    whole = [(n, stl_clean.thinned(t, ARM_FACES, keep_under=100) if n == "arm" else _rod(t) if n in THIN else t) for n, t in source.shells()]
    return tuple(zip([n for n, _ in whole], coplanar.separate_pieces([t for _, t in whole], APART_M, rounds=APART_ROUNDS), strict=True))


@functools.lru_cache(maxsize=1)
def drawn() -> tuple[tuple[str, np.ndarray], ...]:
    """The shells without the stacked slabs' faces that nothing outside ever sees: they took most of the atlas."""
    whole = shells()
    tris = np.concatenate([t for _, t in whole])
    stacked = np.concatenate([np.full(len(t), n in STACKED and np.ptp(t.reshape(-1, 3), axis=0)[[0, 2]].min() > SLAB_M) for n, t in whole])
    keep = ~stacked | open_skin.in_sight(tris, stacked, SIGHT_PX_M, 1)
    out, at = [], 0
    for name, own in whole:
        out.append((name, own[keep[at:at + len(own)]]))
        at += len(own)
    return tuple(out)


def _mesh(tris: np.ndarray, paint: str, s: Style) -> Mesh:
    places, normals = skinned(tris, CREASE_DEG, by_area=True).corners()
    corners = np.concatenate([places, normals], axis=2).reshape(-1, 6)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-3), np.round(corners[:, 3:] / 0.02)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    faces = faces.reshape(-1, 3)
    return Mesh(corners[first, :3], faces, np.zeros(len(faces), dtype=int), (s.material(paint),), vertex_normal=corners[first, 3:])


def _on_strip(tris: np.ndarray) -> np.ndarray:
    """Which of a plate's faces are the bevel down its outer corner: the one that looks both ways alike."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal = np.abs(normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12))
    return (np.abs(normal[:, 0] - normal[:, 2]) < STRIP_EVEN) & (normal[:, 0] > 0.2) & (normal[:, 1] > 0.2)


def _shape(name: str, part: str, tris: np.ndarray) -> col.Shape:
    p = tris.reshape(-1, 3)
    if part in THIN:
        low, high = p.min(axis=0), p.max(axis=0)
        axis, middle = int(np.argmax(high - low)), (low + high) / 2.0
        radius = float(np.sort(high - low)[1]) / 2.0
        a, b = middle.copy(), middle.copy()
        a[axis], b[axis] = low[axis] + radius, high[axis] - radius
        return col.capsule_between(name, a, b, radius)
    return col.hull(name, np.unique(np.round(p, 3), axis=0), HULL_POINTS, strict=False)


def _belt_shapes(p: np.ndarray) -> list[col.Shape]:
    """The belt as one slab: its shells are strips on a square body."""
    low, high = p.min(axis=0), p.max(axis=0)
    return [col.box("belt", (low + high) / 2.0, high - low)]


# --- added fittings --------------------------------------------------------------------------------------------------------------------
def _outermost(tris: np.ndarray, out: np.ndarray, along: np.ndarray, points: np.ndarray) -> np.ndarray:
    """How far out (along ``out``) the belt's skin stands at each (along, y) point; -inf where there is none."""
    a, y, d = tris @ along, tris[..., 1], tris @ out
    best = np.full(len(points), -np.inf)
    for k in range(len(tris)):
        (x0, x1, x2), (y0, y1, y2) = a[k], y[k]
        area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(area) < 1e-6:
            continue
        u = ((points[:, 0] - x0) * (y2 - y0) - (x2 - x0) * (points[:, 1] - y0)) / area
        v = ((x1 - x0) * (points[:, 1] - y0) - (points[:, 0] - x0) * (y1 - y0)) / area
        on = (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0)
        best[on] = np.maximum(best[on], (d[k, 0] + u * (d[k, 1] - d[k, 0]) + v * (d[k, 2] - d[k, 0]))[on])
    return best


@functools.lru_cache(maxsize=1)
def _belt_sides() -> tuple[tuple[np.ndarray, np.ndarray, np.ndarray], ...]:
    """The belt's four sides: which way each faces, which way runs along it, and its triangles about the station's middle."""
    tris = np.concatenate([t for n, t in shells() if n == "belt"]) - (0.0, 0.0, source.MIDDLE_Z)
    half = float(np.abs(tris[..., 0]).max())
    out = []
    for ox, oz in ((0, -1), (1, 0), (0, 1), (-1, 0)):
        way, along = np.array([ox, 0.0, oz], dtype=float), np.array([-oz, 0.0, ox], dtype=float)
        out.append((way, along, tris[(tris @ way).max(axis=1) > 0.5 * half]))
    return tuple(out)


def _lit_spots(side: int, half: float, top: float) -> np.ndarray:
    """Where a side's panes would stand, (along, y): uneven groups on the upper and on the lower decks, dark stretches between them."""
    decks = int(top // DECK_M)
    spots = []
    for band, rows in enumerate((range(0, decks + 1), range(-decks, 0))):
        k, last, group = -int(half // WINDOW_PITCH_M), int(half // WINDOW_PITCH_M), 0
        while k <= last:
            wide = GROUP_PITCHES[0] + int((GROUP_PITCHES[1] - GROUP_PITCHES[0]) * _hash(side, band, group, 1))
            if _hash(side, band, group, 2) < LIT_SHARE:
                for deck in rows:
                    if _hash(side, deck, group, 3) < DECK_SHARE:
                        spots += [(j * WINDOW_PITCH_M, deck * DECK_M) for j in range(k, min(k + wide, last + 1)) if _hash(side, deck, j, 4) < PANE_SHARE]
            k, group = k + wide, group + 1
    return np.array(spots)


@functools.lru_cache(maxsize=1)
def _panes() -> tuple[tuple[np.ndarray, np.ndarray], ...]:
    """Each side's panes that lie whole on one flat face: their middles (along, y), and how far out they stand."""
    sides = _belt_sides()
    half, top = (max(float(np.abs(own[..., k]).max()) for _, _, own in sides) for k in (0, 1))
    out = []
    for side, (way, along, own) in enumerate(sides):
        spots = _lit_spots(side, half, top)
        points = (spots[:, None] + _ring()[None]).reshape(-1, 2)
        depth = _outermost(own, way, along, points).reshape(-1, 4)
        flat = np.isfinite(depth).all(axis=1)
        flat[flat] = np.ptp(depth[flat], axis=1) < 0.05
        out.append((spots[flat], depth[flat].max(axis=1) + PROUD_M))
    return tuple(out)


def _ring() -> np.ndarray:
    w, h = WINDOW_M[0] / 2.0, WINDOW_M[1] / 2.0
    return np.array([(-w, -h), (w, -h), (w, h), (-w, h)])


@functools.lru_cache(maxsize=1)
def windows() -> np.ndarray:
    """The lit panes, (n, 4, 3): on each side of the belt, wherever a whole pane lies on one flat face."""
    panes = []
    for (way, along, _), (spots, depth) in zip(_belt_sides(), _panes(), strict=True):
        for spot, d in zip(spots, depth, strict=True):
            corners = spot + _ring()
            pane = corners[:, :1] * along + corners[:, 1:] * np.array([0.0, 1.0, 0.0]) + d * way + (0.0, 0.0, source.MIDDLE_Z)
            n = np.cross(pane[1] - pane[0], pane[2] - pane[0])
            panes.append(pane if n @ way > 0.0 else pane[::-1])
    return np.stack(panes)


def _in_plane(low: np.ndarray, high: np.ndarray, flat_low: np.ndarray, flat_high: np.ndarray) -> bool:
    """Whether a side of the box ``low`` to ``high`` lies in the plane of a triangle it meets, given the triangles' own boxes."""
    meets = ((flat_low < high + BELT_LEVEL_M) & (flat_high > low - BELT_LEVEL_M)).all(axis=1)
    level = (flat_high - flat_low < 0.01) & (np.minimum(np.abs(flat_low - low), np.abs(flat_low - high)) < BELT_LEVEL_M)
    return bool((meets & level.any(axis=1)).any())


@functools.lru_cache(maxsize=1)
def belt_fittings() -> tuple[tuple[str, np.ndarray], ...]:
    """The belt's small machinery, each piece's paint and quads: blocks and pipes in the dark between the windows, clear of the panes and
    of each other, sunk into the skin behind them."""
    out = []
    up = np.array([0.0, 1.0, 0.0])
    for side, ((way, along, own), (spots, _)) in enumerate(zip(_belt_sides(), _panes(), strict=True)):
        half, top, face = float(np.abs(own @ along).max()), float(np.abs(own[..., 1]).max()), float((own @ way).max())
        local = np.stack([own @ along, own[..., 1], own @ way], axis=2)  # along, up, out
        flat_low, flat_high = local.min(axis=1), local.max(axis=1)
        taken = [(x, y, WINDOW_M[0] / 2.0, WINDOW_M[1] / 2.0) for x, y in spots]
        found = 0
        for k in range(BELT_TRIES):
            draw = [_hash(side, k, 11 + n) for n in range(6)]
            pipe = draw[5] < 0.4
            wide, tall, proud = (low + (high - low) * d for (low, high), d in zip(BELT_PIPE_M if pipe else BELT_BLOCK_M, draw[2:5], strict=True))
            x, y = (2.0 * draw[0] - 1.0) * (half - wide / 2.0 - 1.0), (2.0 * draw[1] - 1.0) * (top - tall / 2.0 - 0.6)
            if any(abs(x - a) < wide / 2.0 + w + BELT_CLEAR_M and abs(y - b) < tall / 2.0 + h + BELT_CLEAR_M for a, b, w, h in taken):
                continue
            across, rise = np.meshgrid(np.linspace(-0.5, 0.5, max(3, int(wide / 0.8))), np.linspace(-0.5, 0.5, 4))
            skin = _outermost(own, way, along, np.column_stack([x + wide * across.ravel(), y + tall * rise.ravel()]))
            if not np.isfinite(skin).all() or np.ptp(skin) > BELT_STEP_M:
                continue
            back, front = skin.min() - 0.4, min(skin.max() + proud, face + 0.5 + 0.2 * draw[4])
            low, high = np.array([x - wide / 2.0, y - tall / 2.0, back]), np.array([x + wide / 2.0, y + tall / 2.0, front])
            if front < skin.max() + 0.3 or _in_plane(low, high, flat_low, flat_high):
                continue
            middle = x * along + y * up + (back + front) / 2.0 * way + (0.0, 0.0, source.MIDDLE_Z)
            quads = _box(middle, np.stack([wide / 2.0 * along, tall / 2.0 * up, (front - back) / 2.0 * way]))
            out.append(("barrel" if pipe else "interior" if draw[3] < 0.3 else "block", quads))
            taken.append((x, y, wide / 2.0, tall / 2.0))
            found += 1
            if found == BELT_PIECES:
                break
    return tuple(out)


def _quads(quads: np.ndarray, paint: str, s: Style) -> Mesh:
    n = len(quads)
    faces = (np.array([[0, 1, 2], [0, 2, 3]])[None] + 4 * np.arange(n)[:, None, None]).reshape(-1, 3)
    return Mesh(quads.reshape(-1, 3), faces, np.zeros(2 * n, dtype=int), (s.material(paint),))


def _outward(quads: np.ndarray, middle: np.ndarray) -> np.ndarray:
    """A convex body's quads, each turned to face away from its middle."""
    normal = np.cross(quads[:, 1] - quads[:, 0], quads[:, 2] - quads[:, 0])
    inward = np.einsum("ij,ij->i", normal, quads.mean(axis=1) - middle) < 0.0
    return np.where(inward[:, None, None], quads[:, ::-1], quads)


def _box(middle: np.ndarray, half: np.ndarray) -> np.ndarray:
    """A closed box as six quads: ``half`` holds its three half edges as rows."""
    ring = ((-1, -1), (1, -1), (1, 1), (-1, 1))
    quads = [[middle + way * half[k] + i * half[(k + 1) % 3] + j * half[(k + 2) % 3] for i, j in ring] for k in range(3) for way in (-1.0, 1.0)]
    return _outward(np.array(quads), middle)


def _collar(middle: np.ndarray, way: np.ndarray, up: np.ndarray) -> np.ndarray:
    """A closed eight-sided ring round a pipe that runs along ``way``."""
    turn, side = 2.0 * np.pi * (np.arange(8) + 0.5) / 8.0, np.cross(way, up)
    ring = COLLAR_M[0] * (np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * up)
    a, b = middle + ring - COLLAR_M[1] / 2.0 * way, middle + ring + COLLAR_M[1] / 2.0 * way
    quads = [[a[k], a[(k + 1) % 8], b[(k + 1) % 8], b[k]] for k in range(8)] + [[end[0], end[k], end[k + 1], end[k + 2]] for end in (a, b) for k in (1, 3, 5)]
    return _outward(np.array(quads), middle)


@functools.lru_cache(maxsize=1)
def fittings() -> tuple[tuple[str, np.ndarray], ...]:
    """The small machinery in the eight channels, each piece's paint and quads: collars on the main pipes, ribs and conduits on the floor
    beside them, and boxes between the ribs, their size and place different in every channel."""
    core = next(t for n, t in shells() if n == "core" and t[..., 1].mean() > 0.0).reshape(-1, 3) - (0.0, 0.0, source.MIDDLE_Z)
    foot, head = core[:, 1].min(), core[:, 1].max()
    low, high = np.array([0.0, foot, core[core[:, 1] < foot + 0.1, 2].min()]), np.array([0.0, head, core[core[:, 1] > head - 0.1, 2].min()])
    slope = (high - low) / np.linalg.norm(high - low)
    side = np.array([1.0, 0.0, 0.0])
    up = np.cross(slope, side) * np.sign(np.cross(slope, side)[1])

    def at(x: float, along: float, rise: float) -> np.ndarray:
        return low + x * side + along * slope + rise * up

    def block(x: float, along: float, wide: float, long: float, tall: float, sunk: float) -> np.ndarray:
        return _box(at(x, along, tall / 2.0 - sunk), np.stack([wide / 2.0 * side, tall / 2.0 * up, long / 2.0 * slope]))

    first, last = CHANNEL_M
    inner = PIPE_X_M + COLLAR_M[0]
    out = []
    for channel in range(8):
        own: list[tuple[str, np.ndarray]] = []
        for hand in (-1.0, 1.0):
            own += [("hull_dark", _collar(at(hand * PIPE_X_M, d, PIPE_RISE_M), slope, up)) for d in np.arange(first, 145.0, COLLAR_PITCH_M)]
            own += [("barrel", block(hand * x, (first + last) / 2.0, 1.0, last - first, 1.7, 0.5)) for x in CONDUITS_M]
            for k, d in enumerate(np.arange(first, last, RIB_PITCH_M)):
                own.append(("hull_dark", block(hand * (inner + CHANNEL_HALF_M) / 2.0, d, CHANNEL_HALF_M - inner, *RIB_M, 0.2)))
                draw = [_hash(channel, k, int(hand) + 2, n) for n in range(5)]
                if draw[0] < BOX_SHARE and d + RIB_PITCH_M < last:
                    wide, long, tall = 6.0 + 10.0 * draw[1], 4.5 + 4.0 * draw[2], 2.6 + 3.5 * draw[3]
                    x = inner + wide / 2.0 + 1.0 + draw[4] * (CHANNEL_HALF_M - inner - wide - 2.0)
                    own.append(("hull_panel" if draw[4] > 0.7 else "hull_dark", block(hand * x, d + RIB_PITCH_M / 2.0, wide, long, tall, 0.8)))
        turn = 0.5 * np.pi * (channel % 4)
        about = np.array([[np.cos(turn), 0.0, np.sin(turn)], [0.0, 1.0, 0.0], [-np.sin(turn), 0.0, np.cos(turn)]])
        flip = np.array([1.0, 1.0 if channel < 4 else -1.0, 1.0])
        for paint, quads in own:
            placed = (quads * flip) @ about.T
            out.append((paint, _outward(placed, placed.reshape(-1, 3).mean(axis=0)) + (0.0, 0.0, source.MIDDLE_Z)))
    return tuple(out)


def rails(tris: np.ndarray) -> np.ndarray:
    """Square rails along a plate's long sharp edges, as closed boxes' quads (n, 4, 3)."""
    v, f = stl_clean.welded(tris)
    normal = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    beside: dict[tuple[int, int], list[int]] = {}
    for k, tri in enumerate(f.tolist()):
        for a, b in zip(tri, tri[1:] + tri[:1], strict=True):
            beside.setdefault((min(a, b), max(a, b)), []).append(k)
    out = []
    for (a, b), faces in sorted(beside.items()):
        length = float(np.linalg.norm(v[b] - v[a]))
        if len(faces) != 2 or length < RAIL_MIN_M or normal[faces[0]] @ normal[faces[1]] > np.cos(np.radians(RAIL_TURN_DEG)):
            continue
        way = (v[b] - v[a]) / length
        up = normal[faces[0]] + normal[faces[1]]
        if np.linalg.norm(up) < 1e-3:
            continue
        up /= np.linalg.norm(up)
        half = RAIL_M / 2.0
        out.append(_box((v[a] + v[b]) / 2.0, np.stack([half * np.cross(way, up), half * up, (length / 2.0 - RAIL_SHORT_M) * way])))
    return np.concatenate(out) if out else np.empty((0, 4, 3))


# --- the modules -----------------------------------------------------------------------------------------------------------------------
def _module(name: str, mesh: Mesh, shapes: list[col.Shape], section: str, skin: str) -> cp.Module:
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, tuple(shapes), (), None, cp.LONE, 1.0, section, skin, bool(shapes))


def modules(s: Style) -> list[cp.Module]:
    """Every module in its place: the model's shells by section and part, then the added rails, windows and small machinery."""
    groups: dict[tuple[str, str], list[tuple[np.ndarray, np.ndarray]]] = {}
    for (name, tris), (_, seen) in zip(shells(), drawn(), strict=True):
        middle = (tris.reshape(-1, 3).min(axis=0) + tris.reshape(-1, 3).max(axis=0)) / 2.0
        groups.setdefault((section_of(name, middle), name), []).append((tris, seen))
    out, edges = [], {}
    for (section, name), both in sorted(groups.items(), key=lambda g: g[0]):
        own = [whole for whole, _ in both]  # the collision and the rails go by the whole shells
        key = f"{section}_{name}"
        if name == "belt":
            shapes = _belt_shapes(np.concatenate(own).reshape(-1, 3))
        elif name in SOLID or name in THIN:
            shapes = [_shape(f"{key}_{k}", name, t) for k, t in enumerate(own)]
        else:
            shapes = []
        shown = [seen for _, seen in both if len(seen)]
        if name == "plate":  # the strips are meshes of their own, so that their edges are sharp
            out.append(_module(f"{section}_strips", Mesh.concatenate([_mesh(t[_on_strip(t)], "edge", s) for t in shown]), [], section, cp.SKIN_FITTING))
            shown = [t[~_on_strip(t)] for t in shown]
        mesh = Mesh.concatenate([_mesh(t, PAINT[name], s) for t in shown])
        out.append(_module(key, mesh, shapes, section, cp.SKIN_HULL if name == "plate" else cp.SKIN_FITTING))
        if name == "plate":
            edges[section] = np.concatenate([rails(t) for t in own])
    out += [_module(f"{section}_rails", _quads(q, "edge", s), [], section, cp.SKIN_NONE) for section, q in edges.items() if len(q)]
    small: dict[tuple[str, str], list[np.ndarray]] = {}
    for paint, quads in fittings():
        small.setdefault((section_of("pipe", quads.reshape(-1, 3).mean(axis=0)), paint), []).append(quads)
    out += [_module(f"{section}_fittings_{paint}", _quads(np.concatenate(q), paint, s), [], section, cp.SKIN_FITTING) for (section, paint), q in sorted(small.items(), key=lambda g: g[0])]
    on_belt: dict[str, list[np.ndarray]] = {}
    for paint, quads in belt_fittings():
        on_belt.setdefault(paint, []).append(quads)
    out += [_module(f"belt_fittings_{paint}", _quads(np.concatenate(q), paint, s), [], "belt", cp.SKIN_FITTING) for paint, q in sorted(on_belt.items())]
    out.append(_module("belt_windows", _quads(windows(), "window", s), [], "belt", cp.SKIN_NONE))
    return out


__all__ = ["PAINT", "SECTIONS", "belt_fittings", "drawn", "fittings", "modules", "rails", "section_of", "shells", "windows"]

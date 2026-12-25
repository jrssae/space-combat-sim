"""The reference Babylon 5's main docking bay inner doors: two toothed leaves across the model's docking tunnel, as the maintainer
asked after the show (2026-12-15).

The model's tunnel runs from its mouth to a shut back wall, ringed every 20 m by wall frames that narrow it to the mouth's own
outline (a wide band across a taller core, turned 45 degrees about the axis). The show's captures of the tunnel ("docking bay red
lights inner doors closing" most) count three frames between the mouth's and the inner doors, so the doors stand in the fourth
frame past the mouth's, 82.5 m in. The rest of the tunnel, 273.5 m to the back wall (261.5 m to the lane's end), is the bay behind
them: the model's own walls, lit red by the tunnel's floods, deep enough for a 131 m hull with room at both ends (``MIN_BAY_M``).

Each leaf is a plate across the frame's opening from the sawtooth seam on the axis to past the core's top or bottom, its edges
inside the frame; the game slides the upper one up the tunnel's short side and the lower one down (``AirlockLeaves``), into the
frame, until the opening is clear. The leaves are the tunnel's own metal, as the show has them (maintainer, 2026-12-15 and -16):
their faces wear the panelling of the tunnel's back wall, which faces down the axis as they do and which the model maps flat across
the whole wall in the drum's atlas (``back_wall_tile``); the wall panels between the frames carry dark slots that read as black
squares when repeated. The game draws them with their section's hull material, so the tunnel's red floods light them as they light
the walls (``PropKind.hull_surface``). The station hull shader lights a vertex where the mesh puts it, so each leaf is built in its
section's frame and placed with no turn. The seam's teeth are the show's (maintainer's stills, 2026-12-16): wide trapezoids, about
five across the doorway, as deep as the seam the model paints on its back wall.

Frames: the station frame (x starboard, y up, z aft from the bow tip), and the leaves' own frame (x along the tunnel's long side,
y along its short side, z aft), turned to the tunnel by ``station_ref_collision.tunnel_axes``.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh
from ..core.near_props import PropGroup, PropKind
from . import station_ref_collision as sc
from .station_ref_props import airlock_leaf_kind
from ..core.portable_math import hypot

FRAME_PITCH_M = 20.0  # the model's tunnel frames, middle to middle
MOUTH_FRAME_Z = 1293.5  # the middle of the mouth's own frame
SHOW_FRAMES = 3  # the frames the show's captures count between the mouth's and the inner doors
DOORS_Z = MOUTH_FRAME_Z + (SHOW_FRAMES + 1) * FRAME_PITCH_M  # the doors' plane: the middle of the next frame
FRAME_HALF = (69.8, 35.9)  # the frame's free half width across the band and half height up the core
LEAF_HALF_X = 74.0  # a leaf's half width along the long side: 4 m into the frame's sides
LEAF_FAR = 45.8  # its far edge from the axis, about 10 m into the frame past the core, clear of the frame's own face at 46 m
LEAF_HALF_Z = 1.0  # half its thickness along the tunnel
TOOTH_PERIOD, TOOTH_DEPTH, TOOTH_FLAT = 20.0, 14.0, 6.0  # the show's wide trapezoid teeth, about five across the doorway
FRAME_NOTCH = 40.5  # over the core the frame's notches reach this far off the axis, along the short side
OPEN_M = FRAME_NOTCH + 0.5 * TOOTH_DEPTH + 1.0  # how far each leaf slides: its teeth end inside the frame, past its notches
MIN_BAY_M = 152.0  # the bay behind the doors: the Vorlon transport's 131 m with the game's 10 m to spare at each end, and a metre more
LEAF_RANGE_M = 60_000.0  # the leaves are the doors: drawn as far as the hull
BACK_WALL_R = 90.0  # the tunnel's back wall lies within this of the axis
# The leaves' relief, so the panelling is not a flat photo and the seam shows when shut: a V groove
# along the seam (each face bevelled back to the leaf's middle over GROOVE_M), a raised lip following the teeth beside it, and
# raised plates in a grid over the rest of each face, two heights alternating.
GROOVE_M = 1.5  # the bevel's width across each face, from the seam
LIP_W, LIP_RISE = 2.0, 0.9  # the lip beside the groove: its width and how far it stands proud of the face
PANEL_COLS = 12  # plates across the leaf's long side
PANEL_ROWS = (11.5, 19.5, 27.5, 35.5, 44.5)  # the plates' row edges up the short side, from the axis (the frame hides past 35.9)
PANEL_GAP = 0.8  # the bare face left round each plate
PANEL_RISES = (0.6, 1.2)  # each plate's edges chamfered at 45 degrees, so they catch the floods unlike the faces; the lower one clear of the frame's fore face
RELIEF_M = max(LIP_RISE, *PANEL_RISES)  # the furthest any relief stands off a face


@dataclass(frozen=True)
class LeafSpec:
    """A pair of toothed leaves' sizes, in the leaves' own frame (x along the seam, y from the seam out to the far edge, z square to
    the leaf): the docking bay's below (``DOCKING``); the cargo bay's doors are the same leaves at their own size."""

    half_x: float  # half the seam's length
    far: float  # the far edge's distance from the seam's middle line
    half_z: float  # half the leaf's thickness
    tooth_period: float
    tooth_depth: float
    tooth_flat: float
    groove: float
    lip_w: float
    lip_rise: float
    panel_cols: int
    panel_rows: tuple[float, ...]  # the plates' row edges out from the seam's middle line
    panel_gap: float
    panel_rises: tuple[float, float]

    @property
    def relief(self) -> float:
        """The furthest any relief stands off a face."""
        return max(self.lip_rise, *self.panel_rises)


DOCKING = LeafSpec(LEAF_HALF_X, LEAF_FAR, LEAF_HALF_Z, TOOTH_PERIOD, TOOTH_DEPTH, TOOTH_FLAT, GROOVE_M, LIP_W, LIP_RISE, PANEL_COLS,
                   PANEL_ROWS, PANEL_GAP, PANEL_RISES)


def kind(upper: bool) -> str:
    """The names the game's ``AirlockLeaves`` finds the leaves by."""
    return airlock_leaf_kind(upper)


def seam_line(spec: LeafSpec = DOCKING) -> list[tuple[float, float]]:
    """The seam's corners (x along the long side, y along the short side) from one end of the leaf to the other."""
    period, flat, half_x = spec.tooth_period, spec.tooth_flat, spec.half_x
    amp, flank = 0.5 * spec.tooth_depth, 0.5 * (period - 2.0 * flat)
    if flank <= 0.0:
        raise ValueError("the teeth's flats leave no room for their flanks")
    corners: list[tuple[float, float]] = []
    count = int(math.ceil(half_x / period)) + 1
    for k in range(-count, count + 1):
        c = k * period
        corners += [(c - 0.5 * flat, -amp), (c + 0.5 * flat, -amp), (c + 0.5 * period - 0.5 * flat, amp),
                    (c + 0.5 * period + 0.5 * flat, amp)]
    xs, ys = [c[0] for c in corners], [c[1] for c in corners]
    ends = [(x, float(np.interp(x, xs, ys))) for x in (-half_x, half_x)]
    return [ends[0]] + [c for c in corners if -half_x + 1e-9 < c[0] < half_x - 1e-9] + [ends[1]]


@dataclass(frozen=True)
class WallTile:
    """A wall's panelling as the drum's atlas paints it: ``uv(s, t)`` for ``s`` in 0..``width`` m and ``t`` in 0..``height`` m
    across it, an affine map; its corner lies at (``left``, ``bottom``) in the leaves' frame (long side, short side)."""

    origin: tuple[float, float]
    per_s: tuple[float, float]
    per_t: tuple[float, float]
    width: float
    height: float
    left: float = 0.0
    bottom: float = 0.0

    def uv(self, s: float, t: float) -> list[float]:
        return [self.origin[0] + self.per_s[0] * s + self.per_t[0] * t, self.origin[1] + self.per_s[1] * s + self.per_t[1] * t]


def back_wall_tile(positions: np.ndarray, atlas_uvs: np.ndarray) -> WallTile:
    """The tunnel's back wall as the atlas paints it: its faces (``positions``: n x 3 x 3, station frame) on the wall's plane facing
    the mouth, ``atlas_uvs`` (n x 3 x 2) their place in the drum's atlas. The model maps the wall flat, so one affine map from the
    leaves' frame (long side, short side) fits every corner; its bounds give the panelling's size."""
    long, short = sc.tunnel_axes()
    c = positions.mean(axis=1)
    n = np.cross(positions[:, 1] - positions[:, 0], positions[:, 2] - positions[:, 0])
    length = np.maximum(np.linalg.norm(n, axis=1), 1e-9)
    pick = (np.abs(c[:, 2] - sc.TUNNEL_DOORS_Z) < 0.5) & (n[:, 2] / length < -0.99) & (hypot(c @ long, c @ short) < BACK_WALL_R)
    if not pick.any():
        raise ValueError("no back wall in the tunnel")
    corners = positions[pick].reshape(-1, 3)
    return flat_tile(np.column_stack([corners @ long, corners @ short]), atlas_uvs[pick].reshape(-1, 2))


def flat_tile(st: np.ndarray, uvs: np.ndarray) -> WallTile:
    """A wall's panelling from its corners in the leaves' frame (``st``: n x 2, along the seam and out from it) and their atlas
    UVs (n x 2), which one affine map must fit; their bounds give the panelling's size."""
    lo, hi = st.min(axis=0), st.max(axis=0)
    a = np.column_stack([st - lo, np.ones(len(st))])
    coef, *_ = np.linalg.lstsq(a, uvs, rcond=None)  # rows: per s, per t, origin
    if float(np.abs(a @ coef - uvs).max()) > 1e-4:
        raise ValueError("the wall's panelling is not one flat map")
    return WallTile((float(coef[2, 0]), float(coef[2, 1])), (float(coef[0, 0]), float(coef[0, 1])),
                    (float(coef[1, 0]), float(coef[1, 1])), float(hi[0] - lo[0]), float(hi[1] - lo[1]), float(lo[0]), float(lo[1]))


def _clip(poly: list[tuple[float, float]], axis: int, value: float, keep_above: bool) -> list[tuple[float, float]]:
    """A convex polygon cut by the line where coordinate ``axis`` is ``value``, the side kept."""
    out: list[tuple[float, float]] = []
    for k, p in enumerate(poly):
        q = poly[(k + 1) % len(poly)]
        pin, qin = (p[axis] >= value) == keep_above, (q[axis] >= value) == keep_above
        if pin:
            out.append(p)
        if pin != qin:
            f = (value - p[axis]) / (q[axis] - p[axis])
            out.append((p[0] + f * (q[0] - p[0]), p[1] + f * (q[1] - p[1])))
    return out


def _tiled(poly: list[tuple[float, float]], tile: WallTile) -> list[tuple[list[tuple[float, float]], list[list[float]]]]:
    """A convex polygon on a leaf's face cut where the panelling would repeat (laid edge to edge from its corner): each piece with
    its corners' UVs on the tile. A leaf inside the back wall's outline is one piece."""
    xs, ys = [p[0] - tile.left for p in poly], [p[1] - tile.bottom for p in poly]
    out = []
    for i in range(math.floor(min(xs) / tile.width), math.ceil(max(xs) / tile.width)):
        for j in range(math.floor(min(ys) / tile.height), math.ceil(max(ys) / tile.height)):
            x0, y0 = tile.left + i * tile.width, tile.bottom + j * tile.height
            piece = poly
            for axis, value, above in ((0, x0, True), (0, x0 + tile.width, False), (1, y0, True), (1, y0 + tile.height, False)):
                piece = _clip(piece, axis, value, above) if len(piece) >= 3 else []
            if len(piece) >= 3:
                out.append((piece, [tile.uv(x - x0, y - y0) for x, y in piece]))
    return out


class _Builder:
    """Triangles with their UVs, each wound to face the way it is asked."""

    def __init__(self) -> None:
        self.verts: list = []
        self.faces: list = []
        self.uvs: list = []

    def polygon(self, pts: list, uvs: list, normal: tuple[float, float, float]) -> None:
        p = np.asarray(pts, dtype=float)
        area = sum((np.cross(p[k] - p[0], p[k + 1] - p[0]) for k in range(1, len(p) - 1)), np.zeros(3))
        if float(np.linalg.norm(area)) < 1e-9:
            return  # collapsed where the lip's offset runs out at the leaf's end
        if float(area @ np.asarray(normal)) < 0.0:
            p, uvs = p[::-1], uvs[::-1]
        base = len(self.verts)
        self.verts.extend(p)
        for k in range(1, len(p) - 1):
            self.faces.append([base, base + k, base + k + 1])
            self.uvs.append([uvs[0], uvs[k], uvs[k + 1]])

    def mesh(self, place: np.ndarray) -> Mesh:
        """The mesh moved by ``place`` (3 x 4: turn, then translation)."""
        verts = np.asarray(self.verts) @ place[:, :3].T + place[:, 3]
        return Mesh(verts, np.array(self.faces), np.zeros(len(self.faces), dtype=np.int64), (Material("prop", (0.5, 0.5, 0.5)),),
                    np.zeros(len(self.faces), dtype=np.int64), np.array(self.uvs, dtype=float))


def offset_line(line: list[tuple[float, float]], dist: float) -> list[tuple[float, float]]:
    """``line`` moved ``dist`` square to each of its segments, toward +y (mitred at its corners); its ends stay on their own x."""
    segs = []
    for (xa, ya), (xc, yc) in zip(line[:-1], line[1:], strict=True):
        tx, ty = xc - xa, yc - ya
        n = np.array([-ty, tx]) / math.hypot(tx, ty)
        if n[1] < 0.0:
            n = -n
        segs.append((np.array([xa, ya]) + dist * n, np.array([tx, ty])))

    def meet(a: tuple[np.ndarray, np.ndarray], b: tuple[np.ndarray, np.ndarray]) -> np.ndarray:
        m = np.column_stack([a[1], -b[1]])
        k = np.linalg.solve(m, b[0] - a[0])
        return a[0] + k[0] * a[1]

    def at_x(seg: tuple[np.ndarray, np.ndarray], x: float) -> np.ndarray:
        return seg[0] + (x - seg[0][0]) / seg[1][0] * seg[1]

    x_lo, x_hi = line[0][0], line[-1][0]
    inner = [meet(a, b) for a, b in zip(segs[:-1], segs[1:], strict=True)]
    first, last = 0, len(segs) - 1
    while first < last and inner[first][0] <= x_lo:  # a short end segment shifted past the leaf's end: the next one ends it
        first += 1
    while last > first and inner[last - 1][0] >= x_hi:
        last -= 1
    # One point for each of the line's, so the two run side by side: those cut off collapse onto the end.
    pts = [at_x(segs[first], x_lo)] * (first + 1) + inner[first:last] + [at_x(segs[last], x_hi)] * (len(segs) - last)
    out = [(float(p[0]), float(p[1])) for p in pts]
    if len(out) != len(line) or any(b[0] < a[0] for a, b in zip(out[:-1], out[1:], strict=True)):
        raise ValueError("the offset folds over the teeth")
    return out


def _flat_uv(pts: list[tuple[float, float]], tile: WallTile) -> list[list[float]]:
    """UVs for a face standing square to the leaf (a step's or a plate's side): the panelling under it, from the cell its middle
    lies in, kept on that cell."""
    cx = sum(p[0] for p in pts) / len(pts) - tile.left
    cy = sum(p[1] for p in pts) / len(pts) - tile.bottom
    x0 = tile.left + math.floor(cx / tile.width) * tile.width
    y0 = tile.bottom + math.floor(cy / tile.height) * tile.height
    return [tile.uv(min(max(x - x0, 0.0), tile.width), min(max(y - y0, 0.0), tile.height)) for x, y in pts]


def _riser(b: _Builder, a: tuple[float, float], c: tuple[float, float], z0: float, z1: float, facing: tuple[float, float],
           tile: WallTile) -> None:
    """A wall standing square to the leaf along a-c, from ``z0`` to ``z1``, facing (x, y)."""
    uv = _flat_uv([a, c], tile)
    b.polygon([[a[0], a[1], z0], [c[0], c[1], z0], [c[0], c[1], z1], [a[0], a[1], z1]], [uv[0], uv[1], uv[1], uv[0]],
              (facing[0], facing[1], 0.0))


def _plates(b: _Builder, away: float, tile: WallTile, spec: LeafSpec) -> None:
    """The raised plates in a grid over each face, past the lip; two heights, alternating, their edges chamfered at 45 degrees."""
    edges = np.linspace(-spec.half_x, spec.half_x, spec.panel_cols + 1)
    gap = spec.panel_gap
    for j, (r0, r1) in enumerate(zip(spec.panel_rows[:-1], spec.panel_rows[1:], strict=True)):
        for i in range(spec.panel_cols):
            x0, x1 = float(edges[i]) + gap, float(edges[i + 1]) - gap
            y0, y1 = sorted((away * (r0 + gap), away * (r1 - gap)))
            rise = spec.panel_rises[(i + j) % 2]
            foot = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
            head = [(x0 + rise, y0 + rise), (x1 - rise, y0 + rise), (x1 - rise, y1 - rise), (x0 + rise, y1 - rise)]
            for side in (-1.0, 1.0):
                base, top = side * spec.half_z, side * (spec.half_z + rise)
                for piece, uvs in _tiled(head, tile):
                    b.polygon([[x, y, top] for x, y in piece], uvs, (0.0, 0.0, side))
                for k, out in enumerate(((0.0, -1.0), (1.0, 0.0), (0.0, 1.0), (-1.0, 0.0))):
                    a, c, hc, ha = foot[k], foot[(k + 1) % 4], head[(k + 1) % 4], head[k]
                    b.polygon([[a[0], a[1], base], [c[0], c[1], base], [hc[0], hc[1], top], [ha[0], ha[1], top]],
                              _flat_uv([a, c, hc, ha], tile), (out[0], out[1], side))


def leaf(upper: bool, tile: WallTile, place: np.ndarray | None = None, spec: LeafSpec = DOCKING) -> Mesh:
    """One leaf, shut, from the seam out to its far edge, up (``upper``) or down the short side: built in its own frame on the doors'
    plane, then moved by ``place`` (3 x 4, its own frame in its section's; none keeps its own). Both faces wear the panelling where
    the back wall has it, with relief: each face bevels back to the leaf's middle along the seam, so the two leaves meet in a V
    groove that shows when they are shut; a raised lip follows the teeth beside it, and raised plates cover the rest. ``spec`` gives
    the sizes (the docking bay's by default)."""
    away = 1.0 if upper else -1.0
    far, h, half_x, rise = away * spec.far, spec.half_z, spec.half_x, spec.lip_rise
    b = _Builder()
    line = seam_line(spec)
    lip_in, lip_out = offset_line(line, away * spec.groove), offset_line(line, away * (spec.groove + spec.lip_w))
    mid = tile.uv(0.5 * tile.width, 0.5 * tile.height)
    for k in range(len(line) - 1):
        (xa, ya), (xc, yc) = line[k], line[k + 1]
        ia, ic, oa, oc = lip_in[k], lip_in[k + 1], lip_out[k], lip_out[k + 1]
        out_dir = (away * -(yc - ya), away * (xc - xa))  # square to the seam, into the leaf
        for side in (-1.0, 1.0):
            lip, face = side * (h + rise), side * h
            b.polygon([[xa, ya, 0.0], [xc, yc, 0.0], [ic[0], ic[1], lip], [ia[0], ia[1], lip]], [mid] * 4, (0.0, 0.0, side))
            for piece, uvs in _tiled([ia, ic, oc, oa], tile):
                b.polygon([[x, y, lip] for x, y in piece], uvs, (0.0, 0.0, side))
            _riser(b, oa, oc, face, lip, out_dir, tile)
            for piece, uvs in _tiled([oa, oc, (oc[0], far), (oa[0], far)], tile):
                b.polygon([[x, y, face] for x, y in piece], uvs, (0.0, 0.0, side))
    _plates(b, away, tile, spec)
    b.polygon([[-half_x, far, -h], [half_x, far, -h], [half_x, far, h], [-half_x, far, h]], [mid] * 4,
              (0.0, away, 0.0))
    for k, facing in ((0, -1.0), (-1, 1.0)):
        x, y0, y1, y2 = line[k][0], line[k][1], lip_in[k][1], lip_out[k][1]
        b.polygon([[x, y2, -h], [x, far, -h], [x, far, h], [x, y2, h]], [mid] * 4, (facing, 0.0, 0.0))
        for side in (-1.0, 1.0):
            b.polygon([[x, y0, 0.0], [x, y1, side * (h + rise)], [x, y2, side * (h + rise)], [x, y2, 0.0]], [mid] * 4,
                      (facing, 0.0, 0.0))
    return b.mesh(place if place is not None else np.column_stack([np.eye(3), np.zeros(3)]))


def turn() -> np.ndarray:
    """The leaves' frame in the station's: its x the tunnel's long side, its y the short side."""
    long, short = sc.tunnel_axes()
    return np.column_stack([long, short, [0.0, 0.0, 1.0]])


def placed(shift: np.ndarray) -> np.ndarray:
    """The leaves' own frame in the frame of their section (the station frame moved by ``shift``): turned to the tunnel, on the
    doors' plane (3 x 4)."""
    return np.column_stack([turn(), np.array([0.0, 0.0, DOORS_Z]) - shift])


def kinds(tile: WallTile, shift: np.ndarray) -> list[PropKind]:
    """The two leaves, built in their section's frame (``shift``). They stand inside the tunnel, out of the sun, drawn with the hull's
    material; they are the doors, drawn as far as the hull."""
    return [PropKind(kind(upper), leaf(upper, tile, placed(shift)), LEAF_RANGE_M, interior=True, hull_surface=True)
            for upper in (True, False)]


def groups(section: str) -> list[PropGroup]:
    """The two leaves, one instance each, shut: built in ``section``'s frame already, so placed with no turn and no move."""
    return [PropGroup(kind(upper), section, (np.column_stack([np.eye(3), np.zeros(3)]),)) for upper in (True, False)]


__all__ = ["back_wall_tile", "DOCKING", "DOORS_Z", "flat_tile", "FRAME_HALF", "FRAME_NOTCH", "FRAME_PITCH_M", "groups", "kind",
           "kinds", "leaf", "LEAF_FAR", "LEAF_HALF_X", "LeafSpec", "MIN_BAY_M", "MOUTH_FRAME_Z", "offset_line", "OPEN_M", "placed",
           "RELIEF_M", "seam_line", "SHOW_FRAMES", "turn", "WallTile"]

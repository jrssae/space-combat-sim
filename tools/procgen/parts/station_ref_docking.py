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
from . import station_props as sp
from . import station_ref_collision as sc

FRAME_PITCH_M = 20.0  # the model's tunnel frames, middle to middle
MOUTH_FRAME_Z = 1293.5  # the middle of the mouth's own frame
SHOW_FRAMES = 3  # the frames the show's captures count between the mouth's and the inner doors
DOORS_Z = MOUTH_FRAME_Z + (SHOW_FRAMES + 1) * FRAME_PITCH_M  # the doors' plane: the middle of the next frame
FRAME_HALF = (69.8, 35.9)  # the frame's free half width across the band and half height up the core
LEAF_HALF_X = 74.0  # a leaf's half width along the long side: 4 m into the frame's sides
LEAF_FAR = 46.0  # its far edge from the axis, 10 m into the frame past the core
LEAF_HALF_Z = 1.0  # half its thickness along the tunnel
TOOTH_PERIOD, TOOTH_DEPTH, TOOTH_FLAT = 20.0, 14.0, 6.0  # the show's wide trapezoid teeth, about five across the doorway
FRAME_NOTCH = 40.5  # over the core the frame's notches reach this far off the axis, along the short side
OPEN_M = FRAME_NOTCH + 0.5 * TOOTH_DEPTH + 1.0  # how far each leaf slides: its teeth end inside the frame, past its notches
MIN_BAY_M = 152.0  # the bay behind the doors: the Vorlon transport's 131 m with the game's 10 m to spare at each end, and a metre more
LEAF_RANGE_M = 60_000.0  # the leaves are the doors: drawn as far as the hull
BACK_WALL_R = 90.0  # the tunnel's back wall lies within this of the axis


def kind(upper: bool) -> str:
    """The 8 km station's names, so the game's ``AirlockLeaves`` finds them."""
    return sp.airlock_kind(upper)


def seam_line() -> list[tuple[float, float]]:
    """The seam's corners (x along the long side, y along the short side) from one end of the leaf to the other."""
    amp, flank = 0.5 * TOOTH_DEPTH, 0.5 * (TOOTH_PERIOD - 2.0 * TOOTH_FLAT)
    if flank <= 0.0:
        raise ValueError("the teeth's flats leave no room for their flanks")
    corners: list[tuple[float, float]] = []
    count = int(math.ceil(LEAF_HALF_X / TOOTH_PERIOD)) + 1
    for k in range(-count, count + 1):
        c = k * TOOTH_PERIOD
        corners += [(c - 0.5 * TOOTH_FLAT, -amp), (c + 0.5 * TOOTH_FLAT, -amp),
                    (c + 0.5 * TOOTH_PERIOD - 0.5 * TOOTH_FLAT, amp), (c + 0.5 * TOOTH_PERIOD + 0.5 * TOOTH_FLAT, amp)]
    xs, ys = [c[0] for c in corners], [c[1] for c in corners]
    ends = [(x, float(np.interp(x, xs, ys))) for x in (-LEAF_HALF_X, LEAF_HALF_X)]
    return [ends[0]] + [c for c in corners if -LEAF_HALF_X + 1e-9 < c[0] < LEAF_HALF_X - 1e-9] + [ends[1]]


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
    pick = (np.abs(c[:, 2] - sc.TUNNEL_DOORS_Z) < 0.5) & (n[:, 2] / length < -0.99) & (np.hypot(c @ long, c @ short) < BACK_WALL_R)
    if not pick.any():
        raise ValueError("no back wall in the tunnel")
    corners = positions[pick].reshape(-1, 3)
    st = np.column_stack([corners @ long, corners @ short])
    lo, hi = st.min(axis=0), st.max(axis=0)
    a = np.column_stack([st - lo, np.ones(len(st))])
    uvs = atlas_uvs[pick].reshape(-1, 2)
    coef, *_ = np.linalg.lstsq(a, uvs, rcond=None)  # rows: per s, per t, origin
    if float(np.abs(a @ coef - uvs).max()) > 1e-4:
        raise ValueError("the back wall's panelling is not one flat map")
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
        if float(np.cross(p[1] - p[0], p[2] - p[0]) @ np.asarray(normal)) < 0.0:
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


def leaf(upper: bool, tile: WallTile, place: np.ndarray | None = None) -> Mesh:
    """One leaf, shut, from the seam out to its far edge, up (``upper``) or down the short side: built in its own frame on the doors'
    plane, then moved by ``place`` (3 x 4, its own frame in its section's; none keeps its own). Both faces wear the panelling where
    the back wall has it; its edges, 2 m thick, the panelling's middle."""
    away = 1.0 if upper else -1.0
    far, h = away * LEAF_FAR, LEAF_HALF_Z
    b = _Builder()
    line = seam_line()
    mid = tile.uv(0.5 * tile.width, 0.5 * tile.height)
    for (xa, ya), (xc, yc) in zip(line[:-1], line[1:], strict=True):
        for piece, uvs in _tiled([(xa, ya), (xc, yc), (xc, far), (xa, far)], tile):
            for z, facing in ((-h, -1.0), (h, 1.0)):
                b.polygon([[x, y, z] for x, y in piece], uvs, (0.0, 0.0, facing))
        b.polygon([[xa, ya, -h], [xc, yc, -h], [xc, yc, h], [xa, ya, h]], [mid] * 4, (away * (yc - ya), -away * (xc - xa), 0.0))
    b.polygon([[-LEAF_HALF_X, far, -h], [LEAF_HALF_X, far, -h], [LEAF_HALF_X, far, h], [-LEAF_HALF_X, far, h]], [mid] * 4,
              (0.0, away, 0.0))
    for (x, y), facing in ((line[0], -1.0), (line[-1], 1.0)):
        b.polygon([[x, y, -h], [x, far, -h], [x, far, h], [x, y, h]], [mid] * 4, (facing, 0.0, 0.0))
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


__all__ = ["DOORS_Z", "FRAME_HALF", "FRAME_NOTCH", "FRAME_PITCH_M", "LEAF_FAR", "LEAF_HALF_X", "MIN_BAY_M", "MOUTH_FRAME_Z", "OPEN_M", "SHOW_FRAMES",
           "WallTile", "back_wall_tile", "groups", "kind", "kinds", "leaf", "placed", "seam_line", "turn"]

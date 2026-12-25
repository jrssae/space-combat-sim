"""The Bokmai's bridge windows: one wide band of dark glass round the upper leading edge of the bow, in five panes between slim posts.

The band is laid out by where a look from the bridge's middle meets the bow's skin (degrees to starboard of the nose, and the height), so
the plates outside (``band``) and the frame inside (``parts/brakiri_bokmai_cockpit.py``) are the same windows.

Frame: the authored one, meters (-Z forward, the prow at z = 0).
"""

from __future__ import annotations

import math
from collections.abc import Callable
from dataclasses import dataclass, replace

import numpy as np

from ..core.bleed import smoothed_corners
from ..core.civilian import CENTRE, Piece
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Part
from .brakiri import EYE

FOOT_Y, HEAD_Y, HEAD_DROP_M = 9.35, 10.98, 0.30  # the glass, and how much lower its top is at the aft ends
POSTS_DEG = (30.0, 62.0)  # the posts between the panes
END_DEG, END_SLANT_DEG = 94.0, 6.0  # where the glass ends: at its foot, and how much farther forward at its top
FRAME_M, POST_M = 0.10, 0.11  # how wide the frame round the band and a post are
GLASS_OUT_M, FRAME_OUT_M = 0.045, 0.075  # how far the glass and the frame stand off the skin
STEP_DEG, ROWS = 4.0, 6
Point = np.ndarray


@dataclass(frozen=True)
class Band:
    """The band as a grid: ``turns`` (degrees; at the glass's foot) by ``rows`` (0 at its foot, 1 at its top), and which cells are glass."""

    turns: np.ndarray
    rows: np.ndarray
    glass: np.ndarray  # (turns - 1, rows - 1)


def grid(step_deg: float = STEP_DEG, rows: int = ROWS) -> Band:
    """The starboard half of the band, from the nose aft: the panes, the posts between them and the frame round them."""
    turns, kinds, start = [0.0], [], 0.0
    half = math.degrees(0.5 * POST_M / 2.6)  # a post is about this far from the middle
    for end in (*(p - half for p in POSTS_DEG), END_DEG):
        k = max(1, round((end - start) / step_deg))
        turns += [start + (end - start) * i / k for i in range(1, k + 1)]
        kinds += [True] * k
        start = end + (2.0 * half if end != END_DEG else math.degrees(FRAME_M / 2.4))
        turns.append(start)
        kinds.append(False)
    share = FRAME_M / (HEAD_Y - FOOT_Y)
    heights = np.array([-share, *np.linspace(0.0, 1.0, rows + 1), 1.0 + share])
    up = np.array([False, *[True] * rows, False])
    return Band(np.array(turns), heights, np.array(kinds)[:, None] & up[None, :])


def _hit(tris: np.ndarray, start: Point, way: Point) -> float:
    """How far from ``start`` along ``way`` the outermost of ``tris`` is."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    h = np.cross(way, e2)
    det = np.einsum("ij,ij->i", e1, h)
    with np.errstate(divide="ignore", invalid="ignore"):
        u = np.einsum("ij,ij->i", start - a, h) / det
        q = np.cross(start - a, e1)
        v, t = (q @ way) / det, np.einsum("ij,ij->i", e2, q) / det
    ok = (np.abs(det) > 1e-12) & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1.0 + 1e-9) & (t > 0.0)
    return float(t[ok].max())


def on_skin(tris: np.ndarray) -> Callable[[float, float, float], Point]:
    """The place of the band's grid on the bow (``tris``: its faces): ``(turn, row, off)``, ``off`` meters out from the skin along the look."""
    def place(turn: float, row: float, off: float) -> Point:
        y = FOOT_Y + row * (HEAD_Y - FOOT_Y) - max(row, 0.0) * HEAD_DROP_M * (turn / END_DEG) ** 2
        a = math.radians(turn - max(row, 0.0) * END_SLANT_DEG * (turn / END_DEG) ** 2)
        way, start = np.array([math.sin(a), 0.0, -math.cos(a)]), np.array([0.0, y, EYE[2]])
        return start + (_hit(tris, start, way) + off) * way
    return place


def bow_skin(pieces: list[Piece]) -> np.ndarray:
    """The faces the band lies on: the bow's and its crown's."""
    return np.concatenate([p.part.mesh.vertices[p.part.mesh.faces] for p in pieces if p.name in ("bow", "crown")])


def band(pieces: list[Piece], style: Style) -> Piece:
    """The band as plates on the bow of ``pieces``: dark glass, a frame and posts standing a little proud of it."""
    cells, place = grid(), on_skin(bow_skin(pieces))
    tris: list[Point] = []
    paint: list[int] = []
    uv: list[Point] = []
    sheet: list[int] = []  # the faces it shares its corners with: its side's glass or frame; an edge has its own

    def quad(points: list[Point], places: list[tuple[float, float]], kind: int, edge: bool = False) -> None:
        for sign in (1.0, -1.0):
            p = np.array(points) * [sign, 1.0, 1.0]
            for k in (1, 2):
                order = (0, k, k + 1) if sign > 0.0 else (0, k + 1, k)
                tris.append(p[list(order)])
                paint.append(kind)
                sheet.append(4 + len(sheet) if edge else 2 * kind + int(sign > 0.0))
                uv.append(np.array([[sign * places[i][0], places[i][1]] for i in order]))

    level = np.where(cells.glass, GLASS_OUT_M, FRAME_OUT_M)
    n, m = cells.glass.shape
    skin = {(i, j): place(t, r, 0.0) for i, t in enumerate(cells.turns) for j, r in enumerate(cells.rows)}

    def at(i: int, j: int, off: float) -> Point:
        p = skin[i, j]
        way = (p - [0.0, p[1], EYE[2]]) / hypot(p[0], p[2] - EYE[2])
        return p + off * way

    flat = lambda i, j: (math.radians(cells.turns[i]) * 2.6, cells.rows[j] * (HEAD_Y - FOOT_Y))  # noqa: E731
    for i in range(n):
        for j in range(m):
            corners = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
            quad([at(*c, level[i, j]) for c in corners], [flat(*c) for c in corners], 0 if cells.glass[i, j] else 1)
            for (di, dj), (a, b) in (((1, 0), ((i + 1, j), (i + 1, j + 1))), ((0, 1), ((i + 1, j + 1), (i, j + 1))), ((-1, 0), ((i, j + 1), (i, j))), ((0, -1), ((i, j), (i + 1, j)))):
                x, y = i + di, j + dj
                if x < 0:
                    continue  # the middle: the other half goes on
                low = level[x, y] if x < n and 0 <= y < m else -0.02
                if low < level[i, j]:  # the frame's edge, down to the glass or into the skin
                    top, foot = level[i, j], low
                    quad([at(*a, foot), at(*a, top), at(*b, top), at(*b, foot)],
                         [flat(*a), flat(*a), flat(*b), flat(*b)], 1, True)
    # Shared corners, so the light runs smoothly over each side's glass; where the bow turns sharply each face keeps its own.
    corners_of = np.hstack([np.repeat(sheet, 3)[:, None], np.round(np.array(tris).reshape(-1, 3), 6) + 0.0])
    points, faces = np.unique(corners_of, axis=0, return_inverse=True)
    mesh = Mesh(points[:, 1:], faces.reshape(-1, 3), np.array(paint), (style.material("canopy_glass"), style.material("canopy_frame")),
                np.array(paint), np.array(uv))
    hard = smoothed_corners(mesh)[mesh.faces]
    own = mesh.faces.copy()
    own[hard] = len(mesh.vertices) + np.arange(int(hard.sum()))
    mesh = replace(mesh, vertices=np.concatenate([mesh.vertices, mesh.vertices[mesh.faces[hard]]]), faces=own)
    return Piece(Part("bridge_windows", mesh, {}, [], 0.0, "bow"), None, CENTRE, fine=0.5)


__all__ = ["EYE", "END_DEG", "FOOT_Y", "FRAME_M", "HEAD_Y", "POSTS_DEG", "Band", "band", "bow_skin", "grid", "on_skin"]

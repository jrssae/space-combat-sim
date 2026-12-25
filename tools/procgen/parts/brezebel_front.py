"""The Brezebel's fittings a table of thinned slabs draws badly, built from their own corners instead: the dorsal fitting (its raked
front with the five window recesses, the slanted posts, the shelf's rail and the louvers on its roof), the round ports along the
bow's rim, and the vanes of the grilles behind the fairings' front lips.

Each function gives the triangles of one fitting, wound to face outward; a fitting astride the centre plane is given as its
starboard half. The corners are measured off the reference (``tools/refview/centauri_brezebel_measure.py`` reads it).

Frame: the generator's (``parts/centauri.py``).
"""

from __future__ import annotations

from collections.abc import Sequence
from functools import cache

import numpy as np

from ..core.portable_math import hypot
from ..styles.centauri import CENTAURI
from .centauri import CENTRE_Y, LensSpec, bow
from .solids import Solid

SINK_M = 0.02  # how deep a fitting's foot stands in what carries it

# The dorsal fitting. Its front is one raked plane, from the foot up to the roof's edge.
FOOT_Y, FRONT_Z, RAKE = 1.23, 1.485, 0.3035  # the foot, the front's place there and how far it leans aft a meter up
SHELF = ((3.86, 3.89), (3.04, 3.91))  # the shoulder's shelf: outer and inner edge (x, y)
ROOF_X, ROOF_Y, ROOF_AFT_Y = 2.71, 4.22, 3.97  # the roof's edge, its height at the front and aft
FOOT_X, FOOT_AFT_Z, AFT_Z = 4.85, 11.0, 11.68
LIP_M = 0.05  # the bevel along the top of the front
WINDOW_PITCH, WINDOW_HALF, WINDOW_Y = 0.9325, 0.27, (2.42, 3.54)
RECESS_M = 0.165  # how far aft of the front a window's floor lies
PROUD_M = 0.05  # the posts and the foot bar on the front
FOOT_BAR = ((0.0, 1.82), (3.54, 1.82), (3.44, 2.05), (0.0, 2.05))
POSTS = (((4.025, 1.53), (4.245, 1.53), (3.415, 3.81), (3.195, 3.81)), ((4.37, 1.53), (4.585, 1.53), (3.76, 3.81), (3.545, 3.81)))
RAIL = (3.26, 3.60, 2.60, 7.31, 0.09)  # x, z and height of the rail on the shelf
STRIP = (1.78, 2.46, 5.05, 11.51, 0.065)  # and of the strip on the roof
LOUVER_X, LOUVER_Z, LOUVER_PITCH, LOUVERS, LOUVER_M = (1.94, 2.35), 9.29, 0.1985, 10, (0.09, 0.05)  # the louvers on its aft end: long, high

# The ports on the bow's rim: as the reference's, an oval as tall as the rim's flat, lying on the skin.
PORT_ALONG_M, PORT_UP_M, PORT_Y = 0.625, 0.28, -0.445
PORT_SIDES = 20
PORT_PROUD_M, PORT_BEVEL_M = 0.05, 0.025

# The grille's vanes, inboard to outboard in the lower table's order: foot (x, y, z) and head (x, y, z) of each front edge.
VANE_WIDE_M, VANE_DEEP_M = 0.13, 0.28
VANES = (
    (11.57, 2.46, 22.01, 11.86, 3.30, 22.09), (11.75, 2.21, 22.03, 12.16, 3.40, 22.16), (11.95, 2.01, 22.04, 12.45, 3.44, 22.20),
    (12.15, 1.82, 22.06, 12.72, 3.47, 22.24), (12.34, 1.68, 22.08, 12.96, 3.46, 22.28), (12.55, 1.53, 22.10, 13.22, 3.46, 22.31),
    (12.77, 1.39, 22.12, 13.48, 3.45, 22.35), (13.01, 1.26, 22.15, 13.75, 3.40, 22.38), (13.22, 1.15, 22.17, 13.99, 3.37, 22.41),
    (13.46, 1.03, 22.19, 14.26, 3.33, 22.44), (13.71, 0.92, 22.21, 14.52, 3.26, 22.47), (13.93, 0.84, 22.22, 14.76, 3.20, 22.49),
    (14.18, 0.74, 22.24, 15.01, 3.13, 22.50), (14.42, 0.66, 22.25, 15.25, 3.06, 22.52), (14.65, 0.59, 22.27, 15.48, 2.97, 22.53),
    (14.90, 0.52, 22.28, 15.72, 2.88, 22.54), (15.16, 0.45, 22.30, 15.97, 2.78, 22.55), (15.39, 0.40, 22.31, 16.19, 2.69, 22.56),
    (15.66, 0.36, 22.33, 16.43, 2.56, 22.57), (15.89, 0.32, 22.36, 16.63, 2.45, 22.59), (16.13, 0.29, 22.38, 16.84, 2.34, 22.60),
    (16.40, 0.28, 22.39, 17.08, 2.19, 22.60), (16.68, 0.27, 22.40, 17.29, 2.03, 22.60), (16.94, 0.27, 22.42, 17.50, 1.88, 22.60),
    (17.23, 0.30, 22.44, 17.71, 1.68, 22.60), (17.53, 0.35, 22.47, 17.92, 1.46, 22.60), (17.83, 0.47, 22.50, 18.07, 1.19, 22.59),
)  # fmt: skip


def _fan(points: Sequence[Sequence[float]], out: Sequence[float]) -> list[np.ndarray]:
    """A flat convex outline as triangles facing ``out``."""
    p = np.asarray(points, dtype=float)
    normal = sum(np.cross(p[k] - p[0], p[k + 1] - p[0]) for k in range(1, len(p) - 1))
    p = p if float(normal @ np.asarray(out, dtype=float)) > 0.0 else p[::-1]
    tris = [np.array([p[0], p[k], p[k + 1]]) for k in range(1, len(p) - 1)]
    return [t for t in tris if np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) > 1e-9]


def _prism(foot: np.ndarray, top: np.ndarray) -> list[np.ndarray]:
    """A closed solid between two outlines of as many corners."""
    middle = 0.5 * (foot.mean(axis=0) + top.mean(axis=0))
    out = _fan(top, top.mean(axis=0) - middle) + _fan(foot, foot.mean(axis=0) - middle)
    for i in range(len(foot)):
        j = (i + 1) % len(foot)
        side = np.array([foot[i], foot[j], top[j], top[i]])
        out += _fan(side, side.mean(axis=0) - middle)
    return out


# --- the dorsal fitting -----------------------------------------------------------------------------------------------------
def front_z(y: float) -> float:
    """Where the raked front stands at a height."""
    return FRONT_Z + RAKE * (y - FOOT_Y)


def _side_x(y: float) -> float:
    """The flank's place at a height."""
    (x1, y1), _ = SHELF
    return FOOT_X + (x1 - FOOT_X) * (y - FOOT_Y) / (y1 - FOOT_Y)


def _roof_y(z: float) -> float:
    z0 = front_z(ROOF_Y) + 0.5 * LIP_M
    return ROOF_Y + (ROOF_AFT_Y - ROOF_Y) * (z - z0) / (AFT_Z - z0)


def window_spans() -> list[tuple[float, float]]:
    """The window recesses' sides on the starboard half: the middle one's half, then the two beside it."""
    return [(0.0, WINDOW_HALF), *((k * WINDOW_PITCH - WINDOW_HALF, k * WINDOW_PITCH + WINDOW_HALF) for k in (1, 2))]


def _front() -> list[np.ndarray]:
    """The raked front round its recesses, and the recesses' walls and floors."""
    y0, y1 = WINDOW_Y
    top, shoulder = ROOF_Y - LIP_M, SHELF[0][1] - LIP_M
    at = lambda x, y, deep=0.0: (x, y, front_z(y) + deep)  # noqa: E731
    out, ahead = [], (0.0, 0.0, -1.0)
    spans = window_spans()
    edges = [x for span in spans for x in span]
    out += _fan([at(x, y0) for x in edges] + [at(_side_x(y0), y0), at(_side_x(FOOT_Y), FOOT_Y), at(0.0, FOOT_Y)], ahead)
    out += _fan([at(0.0, top), at(ROOF_X, top), at(SHELF[1][0], shoulder)] + [at(x, y1) for x in edges[::-1]], ahead)
    for (_, a), (b, _) in zip(spans, spans[1:], strict=False):
        out += _fan([at(a, y0), at(b, y0), at(b, y1), at(a, y1)], ahead)
    last = edges[-1]
    out += _fan([at(last, y0), at(_side_x(y0), y0), at(_side_x(shoulder), shoulder), at(SHELF[1][0], shoulder), at(last, y1)], ahead)
    for a, b in spans:
        out += _fan([at(a, y0, RECESS_M), at(b, y0, RECESS_M), at(b, y1, RECESS_M), at(a, y1, RECESS_M)], ahead)
        out += _fan([at(a, y0), at(b, y0), at(b, y0, RECESS_M), at(a, y0, RECESS_M)], (0.0, 1.0, 0.0))
        out += _fan([at(a, y1), at(b, y1), at(b, y1, RECESS_M), at(a, y1, RECESS_M)], (0.0, -1.0, 0.0))
        for x, way in ((a, 1.0), (b, -1.0)):
            if x > 0.0:
                out += _fan([at(x, y0), at(x, y1), at(x, y1, RECESS_M), at(x, y0, RECESS_M)], (way, 0.0, 0.0))
    return out


def _shell() -> list[np.ndarray]:
    """The fitting's roof, shoulder, flank, back and floor."""
    (sx, sy), (ix, iy) = SHELF
    lip = 0.5 * LIP_M
    # Each edge of the roof line, fore and aft: the corner (x, y) of the front's top, of the surface behind its bevel, and aft.
    corners = [(0.0, ROOF_Y, ROOF_AFT_Y), (ROOF_X, ROOF_Y, ROOF_AFT_Y), (ix, iy, iy - 0.02), (sx, sy, sy - 0.02)]
    fore = [np.array([x, y - LIP_M, front_z(y - LIP_M)]) for x, y, _ in corners]
    edge = [np.array([x, y, front_z(y) + lip]) for x, y, _ in corners]
    aft = [np.array([x, y, AFT_Z]) for x, _, y in corners]
    fore[3][0] = _side_x(float(fore[3][1]))
    out = []
    for k, way in enumerate(((0.0, 1.0, 0.0), (0.7, 0.7, 0.0), (0.0, 1.0, 0.0))):
        out += _fan([fore[k], fore[k + 1], edge[k + 1], edge[k]], np.asarray(way) + np.array([0.0, 0.0, -1.0]))
        out += _fan([edge[k], edge[k + 1], aft[k + 1]], way) + _fan([edge[k], aft[k + 1], aft[k]], way)
    foot, foot_aft = np.array([FOOT_X, FOOT_Y, front_z(FOOT_Y)]), np.array([FOOT_X, FOOT_Y, FOOT_AFT_Z])
    waist = np.array([_side_x(WINDOW_Y[0]), WINDOW_Y[0], front_z(WINDOW_Y[0])])
    out += _fan([foot, waist, fore[3], edge[3], aft[3], foot_aft], (1.0, 0.3, 0.0))
    low = [np.array([0.0, FOOT_Y, z]) for z in (front_z(FOOT_Y), FOOT_AFT_Z)]
    out += _fan([aft[0], aft[1], aft[2], aft[3], foot_aft, low[1]], (0.0, 0.0, 1.0))
    return out + _fan([low[0], foot, foot_aft, low[1]], (0.0, -1.0, 0.0))


def _fittings() -> list[np.ndarray]:
    """What stands on the fitting: the foot bar and the posts on its front, the shelf's rail, the roof's strip and its louvers."""
    out_way = np.array([0.0, RAKE, -1.0]) / hypot(RAKE, 1.0)
    out = []
    for places in (FOOT_BAR, *POSTS):
        face = np.array([(x, y, front_z(y)) for x, y in places])
        out += _prism(face - SINK_M * out_way, face + PROUD_M * out_way)
    shelf = lambda z: SHELF[1][1] - 0.01  # noqa: E731, ARG005 - the shelf is level, near enough

    def block(x0: float, x1: float, z0: float, z1: float, under, high: float, inset: float = 0.0) -> list[np.ndarray]:
        ring = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
        inner = [(x0 + inset, z0 + inset), (x1 - inset, z0 + inset), (x1 - inset, z1 - inset), (x0 + inset, z1 - inset)]
        return _prism(np.array([(x, under(z) - SINK_M, z) for x, z in ring]), np.array([(x, under(z) + high, z) for x, z in inner]))

    out += block(*RAIL[:4], shelf, RAIL[4], 0.03) + block(*STRIP[:4], _roof_y, STRIP[4], 0.02)
    long, high = LOUVER_M
    for k in range(LOUVERS):
        z = LOUVER_Z + k * LOUVER_PITCH
        out += block(*LOUVER_X, z, z + long, lambda at: _roof_y(at) + STRIP[4], high)
    return out


@cache
def dorsal() -> np.ndarray:
    """The dorsal fitting's starboard half, without the wall on the centre plane its two halves would share."""
    tris = np.array(_front() + _shell() + _fittings())
    return tris[np.abs(tris[:, :, 0]).max(axis=1) > 1e-6]


def _in_dorsal(points: np.ndarray, margin: float) -> np.ndarray:
    """Inside the fitting's body, its window recesses left out."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    ahead = z - (FRONT_Z + RAKE * (y - FOOT_Y))
    (sx, sy), (ix, iy) = SHELF
    roof = np.where(x <= ROOF_X, _roof_y(z), np.interp(x, [ROOF_X, ix, sx], [ROOF_Y, iy, sy]))
    inside = (y > FOOT_Y + margin) & (y < roof - margin) & (x < _side_x(y) - margin) & (ahead > margin) & (z < AFT_Z - margin)
    row = (y > WINDOW_Y[0] - margin) & (y < WINDOW_Y[1] + margin) & (ahead < RECESS_M + margin)
    for a, b in window_spans():
        inside &= ~(row & (x > a - margin) & (x < b + margin))
    return inside


def dorsal_solid() -> Solid:
    """The volume that hides what stands in the fitting."""
    return Solid(_in_dorsal, (np.array([-FOOT_X, FOOT_Y, FRONT_Z]), np.array([FOOT_X, ROOF_Y, AFT_Z])))


# --- the ports and the vanes --------------------------------------------------------------------------------------------------
@cache
def _bow_skin() -> np.ndarray:
    mesh = bow(LensSpec(), CENTAURI).part.mesh
    return mesh.vertices[mesh.faces]


def _on_bow(point: np.ndarray, way: np.ndarray) -> np.ndarray:
    """Where a line meets the drawn bow from outside."""
    from .brezebel import hit

    at = hit(_bow_skin(), point + 2.0 * way, -way)
    if at is None:
        raise ValueError(f"no bow under {point}")
    return at


def port(middle: Sequence[float]) -> np.ndarray:
    """One round port lying on the bow's skin near ``middle``: a low wall, a bevel and a face that follow the skin."""
    lens = LensSpec()
    axes = np.array([lens.plan_a, lens.height, lens.plan_b])
    core = np.array([0.0, CENTRE_Y, lens.plan_b])
    rel = np.array([middle[0], PORT_Y - CENTRE_Y, middle[2] - lens.plan_b])
    plan = hypot(rel[0] / axes[0], rel[2] / axes[2])
    rel[[0, 2]] *= np.sqrt(1.0 - (rel[1] / axes[1]) ** 2) / plan  # out onto the ellipsoid
    out = rel / axes**2
    out /= np.linalg.norm(out)
    along = np.cross([0.0, 1.0, 0.0], out)
    along /= np.linalg.norm(along)
    up = np.cross(out, along)
    turn = np.linspace(0.0, 2.0 * np.pi, PORT_SIDES, endpoint=False)

    def ring(inset: float, proud: float) -> np.ndarray:
        spots = [core + rel + (PORT_ALONG_M - inset) * np.cos(a) * along + (PORT_UP_M - inset) * np.sin(a) * up for a in turn]
        return np.array([_on_bow(p, out) + proud * out for p in spots])

    rings = [ring(0.0, -SINK_M), ring(0.0, PORT_PROUD_M - PORT_BEVEL_M), ring(PORT_BEVEL_M, PORT_PROUD_M)]
    middle = _on_bow(core + rel, out) + PORT_PROUD_M * out
    tris = _fan(rings[0], -out)
    for i in range(PORT_SIDES):
        j = (i + 1) % PORT_SIDES
        for (a, b), facing in zip(zip(rings, rings[1:], strict=False), (0.0, 1.0), strict=True):
            tris += _fan([a[i], a[j], b[j], b[i]], 0.5 * (a[i] + a[j]) - core - rel + facing * out)
        tris += _fan([middle, rings[-1][i], rings[-1][j]], out)
    return np.array(tris)


def vane(index: int, upper: bool) -> np.ndarray:
    """One vane of a fairing's grille, a slanted plate on edge from the arm up to under the fairing's lip."""
    foot, head = np.array(VANES[index][:3]), np.array(VANES[index][3:])
    along = head - foot
    side = np.array([along[1], -along[0], 0.0]) * 0.5 * VANE_WIDE_M / hypot(along[0], along[1])
    deep = np.array([0.0, 0.0, VANE_DEEP_M])
    front = np.array([foot - side, foot + side, head + side, head - side])
    if not upper:
        flip = np.array([1.0, -1.0, 1.0])
        front, deep = front * flip + np.array([0.0, 2.0 * CENTRE_Y, 0.0]), deep
    return np.array(_prism(front + deep, front))


__all__ = ["VANES", "dorsal", "dorsal_solid", "front_z", "port", "vane", "window_spans"]

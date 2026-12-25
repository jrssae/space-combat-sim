"""What the Victory's hangar is lined with (docs/assets-capital/ships/isa_victory.md, "The hangar"): the show's bay, drawn anew at the model's size.

It has two sections with the door between them. The **outer** one is the end of the deck under the boom: a straight lane of ribbed plates between
two rows of lamps, slanted frames beside it with a rail over them, the fighters' places behind the frames and under the roof, and paneled walls.
The **inner** one is the hall behind the door: eight-sided frames with strips of light, wall bays with ladders of lamps and dark openings, a
pale floor and a back wall in three panels. The lane runs on ahead of the outer section to the end of the flat deck.

Everything is plain faces, each with a role (``styles/isa_victory.py``, ``HANGAR``), and a list of the lamps, whose light
``isa_victory_fittings`` paints on the faces. Authored frame: the ship's.
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import NamedTuple

import numpy as np

from ..core.fbx import ear_clip
from . import isa_victory_bay as bay

# --- the inner section: its cross section, one side of it -----------------------------------------------------------------------------------
FLOOR_Y, WALL_X = -310.55, 30.4
SHOULDER_Y, ROOF_X, ROOF_Y = -288.5, 20.0, -275.0  # the wall slants in from its shoulder to the roof
INNER_Z = (1395.4, 1581.0)
POOL_Y = -299.0  # the middle lamps' light leaves from here, so that it falls in pools
FRAMES_Z, FRAME_M = tuple(1399.5 + 26.0 * k for k in range(7)), (3.0, 1.3)  # the frames, how wide along the hall and how far they stand in
# --- the outer section -----------------------------------------------------------------------------------------------------------------------------
OUTER_Z, OUTER_X, OUTER_FLOOR_Y, OUTER_ROOF_Y = (bay.PORCH_Z, 1392.4), 29.3, -310.25, -283.6
POSTS_Z = tuple(z + side for z in bay.ROWS_Z for side in (-6.6, 6.6))  # the slanted frames: one on each side of every row of fighters
WALL_Z = (1323.0, 1345.0, 1367.0, 1389.0)  # the uprights along the walls
POST = ((16.2, -310.2), (21.2, -299.4), (22.6, -298.0), (29.2, -298.0))  # a frame's line: from the lane's edge up along the door's slant, then level to the wall
POST_M, RAIL_X, RAIL_Y = (1.9, 1.5), (22.3, 23.9), (-298.0, -296.9)
LANE_X, LANE_Y, LANE_Z = 13.6, -310.2, (1122.0, 1392.4)
LAMP_X, RIB_STEP_M = 14.4, 5.5


class Lamp(NamedTuple):
    """A lit panel: its middle, the way it shines, its size in m2 and its light's color (a key of ``GLOW`` in the style)."""

    at: tuple[float, float, float]
    way: tuple[float, float, float]
    area: float
    light: str


class Lining:
    """The faces so far, each with its paint, and the lamps among them."""

    def __init__(self) -> None:
        self.soups: list[np.ndarray] = []
        self.roles: list[np.ndarray] = []
        self.lamps: list[Lamp] = []

    def quad(self, role: str, a: Sequence[float], b: Sequence[float], c: Sequence[float], d: Sequence[float], way: Sequence[float]) -> None:
        soup = bay.quad(a, b, c, d, way)
        self.soups.append(soup)
        self.roles.append(np.full(len(soup), role, dtype=object))

    def lamp(self, role: str, light: str, middle: Sequence[float], along: Sequence[float], across: Sequence[float], way: Sequence[float],
             shines: tuple[Sequence[float], Sequence[float]] | None = None) -> None:  # fmt: skip
        """A flat lit panel, ``along`` and ``across`` from its middle to its edges; its light leaves it as it lies, or from ``shines``' place
        and way."""
        m, u, v = (np.asarray(p, dtype=float) for p in (middle, along, across))
        self.quad(role, m - u - v, m + u - v, m + u + v, m - u + v, way)
        at, n = (np.asarray(p, dtype=float) for p in (shines or (m, way)))
        area = 4.0 * float(np.sqrt((np.cross(u, v) ** 2).sum()))
        self.lamps.append(Lamp(tuple(at), tuple(n / np.sqrt((n * n).sum())), area, light))

    def box(self, role: str, lo: Sequence[float], hi: Sequence[float], sides: str) -> None:
        """The named sides (``x+ y- ...``) of a box."""
        lo, hi = np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)
        for side in sides.split():
            axis = "xyz".index(side[0])
            u, v = (k for k in range(3) if k != axis)
            corners = []
            for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
                p = np.empty(3)
                p[axis], p[u], p[v] = (hi if side[1] == "+" else lo)[axis], (lo, hi)[a][u], (lo, hi)[b][v]
                corners.append(p)
            way = np.zeros(3)
            way[axis] = 1.0 if side[1] == "+" else -1.0
            self.quad(role, *corners, way)

    def strip(self, role: str, line: Sequence[tuple[float, float]], z: tuple[float, float], inside: tuple[float, float]) -> None:
        """A line of the cross section drawn out along the ship, its faces looking toward ``inside``."""
        for (x0, y0), (x1, y1) in zip(line[:-1], line[1:], strict=True):
            n = np.array([y1 - y0, x0 - x1, 0.0])
            n /= np.sqrt((n * n).sum())
            if n[0] * (inside[0] - x0) + n[1] * (inside[1] - y0) < 0.0:
                n = -n
            self.quad(role, (x0, y0, z[0]), (x1, y1, z[0]), (x1, y1, z[1]), (x0, y0, z[1]), n)

    def band(self, role: str, line: Sequence[tuple[float, float]], other: Sequence[tuple[float, float]], z: float, way: float) -> None:
        """The flat strip between two lines of the cross section at ``z``, facing forward or aft."""
        for k in range(len(line) - 1):
            self.quad(role, (*line[k], z), (*line[k + 1], z), (*other[k + 1], z), (*other[k], z), (0.0, 0.0, way))

    def outline(self, role: str, corners: Sequence[Sequence[float]], way: Sequence[float]) -> None:
        """A flat shape by its corners in order."""
        p, n = np.asarray(corners, dtype=float), np.asarray(way, dtype=float)
        soup = p[np.array(ear_clip(p))]
        turned = (np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0]) @ n) < 0.0
        soup[turned] = soup[turned][:, ::-1]
        self.soups.append(np.concatenate([soup, np.broadcast_to(n, soup.shape)], axis=2))
        self.roles.append(np.full(len(soup), role, dtype=object))


def _both(p: Sequence[float], s: float) -> tuple[float, ...]:
    return (s * p[0], *p[1:])


def _ring(inset: float = 0.0) -> list[tuple[float, float]]:
    """The inner section's walls and roof, from the floor to starboard round to the floor to port."""
    w, half = WALL_X - inset, ROOF_X - 0.45 * inset
    side = [(w, FLOOR_Y), (w, SHOULDER_Y - 0.45 * inset), (half, ROOF_Y - inset)]
    return [*side, *((-x, y) for x, y in reversed(side))]


# --- the inner section ------------------------------------------------------------------------------------------------------------------------------
def _frame(out: Lining, z: float) -> None:
    """One eight-sided frame with its strips of light and its red marks."""
    wide, deep = FRAME_M
    lo, hi, inner = z - 0.5 * wide, z + 0.5 * wide, _ring(deep)
    out.strip("bay_trim", inner, (lo, hi), (0.0, -295.0))
    out.band("bay_metal", _ring(), inner, lo, -1.0)
    out.band("bay_metal", _ring(), inner, hi, 1.0)
    roof = inner[2][1] - 0.06
    for x, half in ((0.0, 2.2), (6.9, 1.0), (10.6, 1.9), (15.2, 1.9)):
        for s in (1.0, -1.0) if x else (1.0,):
            out.lamp("bay_lamp", "cool", (s * x, roof, z), (half, 0.0, 0.0), (0.0, 0.0, 0.55), (0.0, -1.0, 0.0), ((s * x, POOL_Y if x < 7.0 else roof, z), (0.0, -1.0, 0.0)))
            out.lamps.append(Lamp((s * x, ROOF_Y - 2.6, z), (0.0, 1.0, 0.0), 0.9 * half, "cool"))  # what the roof gets back
    a, b = np.array(inner[1]), np.array(inner[2])
    down = np.array([a[1] - b[1], b[0] - a[0]])  # square to the slant, into the hall
    down = down / np.sqrt((down * down).sum())
    for s in (1.0, -1.0):
        m, u = a + 0.45 * (b - a) + 0.06 * down, 0.22 * (b - a)
        out.lamp("bay_lamp", "cool", (s * m[0], m[1], z), (s * u[0], u[1], 0.0), (0.0, 0.0, 0.55), (s * down[0], down[1], 0.0))
        x = s * (inner[0][0] - 0.05)
        for y in (-306.0, -300.0, -294.0):
            out.quad("bay_mark", (x, y, lo + 0.4), (x, y + 0.4, lo + 0.4), (x, y + 0.4, hi - 0.4), (x, y, hi - 0.4), (-s, 0.0, 0.0))
        for z0 in (lo - 5.0, hi + 4.4):
            out.quad("bay_mark", (s * 11.3, ROOF_Y - 0.5, z0), (s * 13.7, ROOF_Y - 0.5, z0), (s * 13.7, ROOF_Y - 0.5, z0 + 0.45), (s * 11.3, ROOF_Y - 0.5, z0 + 0.45), (0.0, -1.0, 0.0))


OPENING_M = (13.0, -295.0, 6.0)  # a wall bay's dark opening: how long, its top and how deep it goes


def _wall_bay(out: Lining, s: float, z0: float, z1: float) -> None:
    """The wall between two frames: a panel with two ladders of small lamps, then a dark opening."""
    long, top, deep = OPENING_M
    x, foot = s * WALL_X, FLOOR_Y
    split = max(z0, z1 - long)
    out.quad("bay_metal", (x, top, z0), (x, SHOULDER_Y, z0), (x, SHOULDER_Y, z1), (x, top, z1), (-s, 0.0, 0.0))
    if split - z0 > 1.0:
        out.quad("bay_panel", (x, foot, z0), (x, top, z0), (x, top, split), (x, foot, split), (-s, 0.0, 0.0))
    if split - z0 > 8.0:
        face, middle = x - s * 0.08, 0.5 * (z0 + split)
        out.quad("bay_pink", (face, -293.8, middle - 2.2), (face, -292.6, middle - 2.2), (face, -292.6, middle + 2.2), (face, -293.8, middle + 2.2), (-s, 0.0, 0.0))
        for z in (middle - 1.7, middle + 1.7):
            out.quad("bay_dark", (face, foot, z - 1.1), (face, -298.0, z - 1.1), (face, -298.0, z + 1.1), (face, foot, z + 1.1), (-s, 0.0, 0.0))
            for k in range(5):
                out.lamp("bay_dot" if k == 0 else "bay_rung", "cool", (face - s * 0.05, -299.4 - 2.3 * k, z), (0.0, 0.0, 0.75), (0.0, 0.35 if k else 0.6, 0.0), (-s, 0.0, 0.0))
    back = x + s * deep
    out.quad("bay_dark", (back, foot, split), (back, top, split), (back, top, z1), (back, foot, z1), (-s, 0.0, 0.0))
    out.quad("bay_dark", (x, top, split), (back, top, split), (back, top, z1), (x, top, z1), (0.0, -1.0, 0.0))
    out.quad("bay_concrete", (x, foot, split), (back, foot, split), (back, foot, z1), (x, foot, z1), (0.0, 1.0, 0.0))
    for z, way in ((split, 1.0), (z1, -1.0)):
        out.quad("bay_dark", (x, foot, z), (back, foot, z), (back, top, z), (x, top, z), (0.0, 0.0, way))


def _back_wall(out: Lining) -> None:
    """Three panels between four uprights: a dark opening under a line of pink light and a lit plate."""
    z = INNER_Z[1]
    out.outline("bay_metal", [(x, y, z) for x, y in _ring()], (0.0, 0.0, -1.0))
    for x in (-18.6, 0.0, 18.6):
        out.quad("bay_dark", (x - 7.8, FLOOR_Y, z - 0.1), (x + 7.8, FLOOR_Y, z - 0.1), (x + 7.8, -298.0, z - 0.1), (x - 7.8, -298.0, z - 0.1), (0.0, 0.0, -1.0))
        out.quad("bay_panel", (x - 7.8, -297.4, z - 0.1), (x + 7.8, -297.4, z - 0.1), (x + 7.8, -293.4, z - 0.1), (x - 7.8, -293.4, z - 0.1), (0.0, 0.0, -1.0))
        out.lamp("bay_pink", "pink", (x, -292.6, z - 0.15), (7.8, 0.0, 0.0), (0.0, 0.4, 0.0), (0.0, 0.0, -1.0))
    for x in (-27.9, -9.3, 9.3, 27.9):
        top = ROOF_Y if abs(x) < ROOF_X else SHOULDER_Y + 2.4
        out.box("bay_trim", (x - 1.3, FLOOR_Y, z - 1.6), (x + 1.3, top, z), "x- x+ z-")


def _inner(out: Lining) -> None:
    z0, z1 = INNER_Z
    out.quad("bay_concrete", (-WALL_X, FLOOR_Y, z0), (WALL_X, FLOOR_Y, z0), (WALL_X, FLOOR_Y, z1), (-WALL_X, FLOOR_Y, z1), (0.0, 1.0, 0.0))
    out.strip("bay_metal", _ring()[1:-1], (z0, z1), (0.0, -295.0))
    for s in (1.0, -1.0):
        out.box("bay_trim", (min(s * 11.7, s * 13.3), ROOF_Y - 0.4, z0), (max(s * 11.7, s * 13.3), ROOF_Y, z1), "x- x+ y-")
        half = 0.5 * FRAME_M[0]
        ends = [z0, *(e for z in FRAMES_Z for e in (z - half, z + half)), z1]
        for a, b in zip(ends[::2], ends[1::2], strict=True):
            _wall_bay(out, s, a, b)
    for z in FRAMES_Z:
        _frame(out, z)
    _back_wall(out)


# --- the wall the door stands in, from the hall ----------------------------------------------------------------------------------------------------------
HOLE = ((0.0, -275.85), (7.5, -275.85), (9.1, -276.5), (10.4, -277.7), (14.0, -285.1), (15.9, -286.3), (26.4, -286.3), (27.8, -287.0), (28.4, -288.4), (28.4, -295.4),
        (27.8, -296.8), (26.4, -297.4), (23.4, -297.4), (21.3, -298.7), (17.0, -307.7), (15.4, -309.0), (14.0, -309.45))  # half the hole in it, the model's own  # fmt: skip
HOLE_OUTLINE = (*HOLE, *((-x, y) for x, y in reversed(HOLE[1:])))
PANELS = (((12.4, -276.8), (17.0, -276.8), (17.0, -284.9), (16.2, -284.9)), ((23.2, -300.4), (29.0, -300.4), (29.0, -309.6), (19.0, -309.6)))
ROUND_AT, ROUND_M, SPOT_AT = (23.6, -282.2), 2.3, (19.9, -282.2)


def _door_wall(out: Lining) -> None:
    """The wall round the door's hole: its recessed panels, a round fitting and a white lamp on each side, and a thin line of light along the hole."""
    z = INNER_Z[0]
    hole = HOLE_OUTLINE
    rim = _ring()
    top = [i for i, (x, _) in enumerate(rim) if x > 0.0][-1]
    walls = [(0.0, ROOF_Y), *reversed(rim[: top + 1])]  # from the middle of the roof down to starboard's floor
    for s in (1.0, -1.0):
        shape = [*walls, *reversed([p for p in HOLE])]
        shape.insert(len(walls), (0.0, FLOOR_Y))
        shape.insert(len(walls) + 1, (0.0, -309.45))
        out.outline("bay_door", [(s * x, y, z) for x, y in shape], (0.0, 0.0, 1.0))
        for panel in PANELS:
            _sunk(out, [(s * x, y) for x, y in panel], z)
        ring = [(np.cos(a), np.sin(a)) for a in np.linspace(0.0, 2.0 * np.pi, 13)[:-1]]
        x, y = s * ROUND_AT[0], ROUND_AT[1]
        for role, share, off in (("bay_dark", 1.0, 0.06), ("bay_trim", 0.72, 0.5), ("bay_olive", 0.5, 0.8)):
            out.outline(role, [(x + share * ROUND_M * c, y + share * ROUND_M * k, z + off) for c, k in ring], (0.0, 0.0, 1.0))
        spot = (s * SPOT_AT[0], SPOT_AT[1], z + 0.12)
        out.lamp("bay_dot", "cool", spot, (0.55, 0.0, 0.0), (0.0, 0.55, 0.0), (0.0, 0.0, 1.0))
    edge = [np.array(p) for p in hole]
    middle = np.array([0.0, -292.6])
    for front, way in ((z + 0.05, 1.0), (1392.6, -1.0)):
        ring_out = [tuple(p + 0.16 * (p - middle) / np.sqrt(((p - middle) ** 2).sum())) for p in edge]
        out.band("bay_edge", [tuple(p) for p in (*edge, edge[0])], [*ring_out, ring_out[0]], front, way)


def _sunk(out: Lining, corners: Sequence[tuple[float, float]], z: float) -> None:
    """A panel let into the door's wall: a dark line round it, wide under it where the shade lies."""
    p = np.asarray(corners, dtype=float)
    middle = p.mean(axis=0)
    small = middle + (p - middle) * 0.9 + np.array([0.0, 0.25])
    loop = [*map(tuple, p), tuple(p[0])]
    out.band("bay_dark", loop, [*map(tuple, small), tuple(small[0])], z + 0.05, 1.0)


# --- the outer section ------------------------------------------------------------------------------------------------------------------------------
RED_BAYS = {(1.0, 1), (1.0, 2), (-1.0, 0)}  # where the wall between two frames is lit red: its side and how far aft


def _posts(out: Lining) -> None:
    """The slanted frames beside the lane, the rail along them and its red lamps."""
    wide, thick = POST_M
    line = np.array(POST)
    under = line + np.array([[thick * 1.05, 0.0], [thick * 1.02, -0.25], [0.35, -thick], [0.0, -thick]])  # the same line, a thickness out from the lane
    for s in (1.0, -1.0):
        a, b = [_both(p, s) for p in line], [_both(p, s) for p in under]
        for z in POSTS_Z:
            lo, hi = z - 0.5 * wide, z + 0.5 * wide
            out.strip("bay_steel", a, (lo, hi), (0.0, -290.0))
            out.strip("bay_steel", b, (lo, hi), (s * 27.0, -306.0))
            out.band("bay_steel", a, b, lo, -1.0)
            out.band("bay_steel", a, b, hi, 1.0)
            out.box("bay_beacon", (s * 23.1 - 0.24, RAIL_Y[1], z - 0.24), (s * 23.1 + 0.24, RAIL_Y[1] + 0.45, z + 0.24), "x- x+ y+ z- z+")
            out.lamps.append(Lamp((s * 23.1, RAIL_Y[1] + 0.9, z), (0.0, 1.0, 0.0), 0.8, "red"))
        x = sorted((s * RAIL_X[0], s * RAIL_X[1]))
        out.box("bay_steel", (x[0], RAIL_Y[0], OUTER_Z[0]), (x[1], RAIL_Y[1], OUTER_Z[1] - 1.0), "x- x+ y- y+ z-")


def _rests(out: Lining) -> None:
    """What the fighters beside the lane stand on and hang from."""
    for berth in bay.BERTHS:
        for x, y, _ in berth.stands:
            at, (over, under) = berth.y + y, (4.2, 3.72)  # a fighter's top and its belly
            for z in (berth.z - 2.2, berth.z + 2.2):
                if at < berth.y:
                    out.box("bay_steel", (x - 1.6, OUTER_FLOOR_Y, z - 0.5), (x + 1.6, at - under, z + 0.5), "x- x+ y+ z- z+")
                else:
                    out.box("bay_steel", (x - 0.5, at + 0.5 * over, z - 0.5), (x + 0.5, OUTER_ROOF_Y, z + 0.5), "x- x+ z- z+")


def _outer_walls(out: Lining) -> None:
    z0, z1 = OUTER_Z
    for s in (1.0, -1.0):
        x = s * OUTER_X
        out.quad("bay_olive", (x, OUTER_FLOOR_Y, z0), (x, OUTER_ROOF_Y, z0), (x, OUTER_ROOF_Y, z1), (x, OUTER_FLOOR_Y, z1), (-s, 0.0, 0.0))
        for z in WALL_Z:
            lo, hi = sorted((x, x - s * 0.7))
            out.box("bay_steel", (lo, -298.5, z - 0.8), (hi, OUTER_ROOF_Y, z + 0.8), ("x-" if s > 0 else "x+") + " z- z+")
        face = x - s * 0.1
        for k, (a, b) in enumerate(zip(WALL_Z[:-1], WALL_Z[1:], strict=True)):
            a, b = a + 1.2, b - 1.2
            out.quad("bay_violet", (face, -294.4, a), (face, -292.0, a), (face, -292.0, b), (face, -294.4, b), (-s, 0.0, 0.0))
            out.quad("bay_grate", (face, -297.4, a), (face, -295.0, a), (face, -295.0, b), (face, -297.4, b), (-s, 0.0, 0.0))
            for z in np.linspace(a + 4.0, b - 4.0, 5):
                out.lamp("bay_string", "warm", (x - s * 0.5, -284.6, float(z)), (0.0, 0.0, 0.45), (0.0, 0.3, 0.0), (-s, 0.0, 0.0))
            out.box("bay_steel", (min(x, x - s * 0.45), -285.2, a), (max(x, x - s * 0.45), -284.0, b), ("x-" if s > 0 else "x+") + " y- y+")
            if (s, k) in RED_BAYS:
                out.lamps.append(Lamp((s * 25.5, -299.5, 0.5 * (a + b)), (s, 0.15, 0.0), 26.0, "red"))
        out.quad("bay_deck", (s * LAMP_X, OUTER_FLOOR_Y, z0), (x, OUTER_FLOOR_Y, z0), (x, OUTER_FLOOR_Y, z1), (s * LAMP_X, OUTER_FLOOR_Y, z1), (0.0, 1.0, 0.0))
        # Its back, seen over the deck's own wall from beside the ship.
        out.quad("bay_shell", (x + s * 0.4, -290.0, z0), (x + s * 0.4, OUTER_ROOF_Y + 0.4, z0), (x + s * 0.4, OUTER_ROOF_Y + 0.4, z1), (x + s * 0.4, -290.0, z1), (s, 0.0, 0.0))
        out.box("bay_shell", (min(x, x - s * 1.6), OUTER_FLOOR_Y, z0 - 0.6), (max(x, x - s * 1.6), OUTER_ROOF_Y + 0.4, z0), ("x-" if s > 0 else "x+") + " z-")


def _roof(out: Lining) -> None:
    """Dark ribs under the boom's tubes, plates between them and one line of lamps down the middle."""
    (z0, z1), x, y = OUTER_Z, OUTER_X, OUTER_ROOF_Y
    out.quad("bay_olive", (-x, y, z0), (x, y, z0), (x, y, z1), (-x, y, z1), (0.0, -1.0, 0.0))
    out.quad("bay_shell", (-x, y + 0.4, z0), (x, y + 0.4, z0), (x, y + 0.4, z1), (-x, y + 0.4, z1), (0.0, 1.0, 0.0))
    out.quad("bay_shell", (-x, y - 0.5, z0), (x, y - 0.5, z0), (x, y + 0.4, z0), (-x, y + 0.4, z0), (0.0, 0.0, -1.0))
    count = int((z1 - z0) / RIB_STEP_M)
    for k in range(count + 1):
        z = z0 + k * RIB_STEP_M
        out.box("bay_dark", (-x, y - 0.5, z), (x, y, z + 0.9), "y- z- z+")
        if k < count:
            out.lamp("bay_roof", "warm", (0.0, y - 0.1, z + 3.2), (0.8, 0.0, 0.0), (0.0, 0.0, 1.35), (0.0, -1.0, 0.0))
    for s in (1.0, -1.0):
        out.box("bay_dark", (s * 13.0 - 0.7, y - 0.85, z0), (s * 13.0 + 0.7, y, z1), "x- x+ y-")


def _lane(out: Lining) -> None:
    """The ribbed plates down the middle of the deck and the lamps along both edges, close together in the outer section; ahead, where the flat
    deck ends, the plates end in two shallow curves."""
    (z0, z1), x, y = LANE_Z, LANE_X, LANE_Y
    curve = [(x * t, z0 + 5.0 * (1.0 - (2.0 * abs(t) - 1.0) ** 2) - 2.0 * (abs(t) < 0.01)) for t in np.linspace(-1.0, 1.0, 17)]
    out.outline("bay_lane", [*((px, y, pz) for px, pz in curve), (x, y, z0 + 8.0), (-x, y, z0 + 8.0)], (0.0, 1.0, 0.0))
    for lo, hi in ((z0 + 8.0, OUTER_Z[0]), (OUTER_Z[0], z1)):  # under the open sky and under the roof: each has its own light
        out.quad("bay_lane", (-x, y, lo), (x, y, lo), (x, y, hi), (-x, y, hi), (0.0, 1.0, 0.0))
    for z in np.arange(z0 + 8.0, z1 - 1.0, RIB_STEP_M):
        out.box("bay_rib", (-x, y, float(z)), (x, y + 0.25, float(z) + 1.1), "y+ z- z+")
    inside, ahead = np.arange(OUTER_Z[0] + 3.0, z1 - 3.0, 7.4), np.arange(z0 + 12.0, OUTER_Z[0] - 6.0, 14.8)
    for s in (1.0, -1.0):
        for z in np.concatenate([ahead, inside]):
            lo, hi = float(z) - 1.7, float(z) + 1.7
            near, far = s * (LAMP_X - 0.55), s * (LAMP_X + 0.55)
            out.quad("bay_dark", (far, y, lo - 0.3), (far, y + 0.95, lo - 0.3), (far, y + 0.95, hi + 0.3), (far, y, hi + 0.3), (s, 0.0, 0.0))
            for end, way in ((lo - 0.3, -1.0), (hi + 0.3, 1.0)):
                out.quad("bay_dark", (near, y, end), (far, y, end), (far, y + 0.95, end), (near, y + 0.35, end), (0.0, 0.0, way))
            m = (0.5 * (near + far), y + 0.67, float(z))
            out.lamp("bay_guide", "warm", m, (0.0, 0.0, 1.7), (0.5 * (far - near) * 0.95, 0.29, 0.0), (-0.48 * s, 0.88, 0.0),
                     ((near, y + 2.2, float(z)), (-s, -0.35, 0.0)))  # fmt: skip


# --- all of it --------------------------------------------------------------------------------------------------------------------------------------------
def lining() -> Lining:
    """Every face with its paint, and every lamp."""
    out = Lining()
    _inner(out)
    _door_wall(out)
    _posts(out)
    _rests(out)
    _outer_walls(out)
    _roof(out)
    _lane(out)
    return out


def part_of(points: np.ndarray) -> np.ndarray:
    """Which part each face's middle lies in: ``hall`` behind the door's frame, ``porch`` the outer section, ``lane`` the plates ahead of it,
    where the sun shines."""
    z = np.asarray(points, dtype=float).reshape(-1, 3)[:, 2]
    return np.where(z > OUTER_Z[1] + 1.0, "hall", np.where(z > OUTER_Z[0] - 1.0, "porch", "lane"))


__all__ = ["FRAMES_Z", "HOLE_OUTLINE", "LANE_X", "LANE_Y", "Lamp", "Lining", "OUTER_FLOOR_Y", "OUTER_ROOF_Y", "OUTER_X", "OUTER_Z", "POSTS_Z", "lining", "part_of"]

"""The Bokmai's bridge, seen only from the pilot's eye: a corporate boardroom behind one wide curved window. Light green walls in plain broad
panels, dark green posts, edges and inlays, a desk that follows the window, the uniform screens in a slim dash, soft light panels in the
ceiling; behind the pilot a long table with its chairs, before a wall display.

The window is the ship's (``parts/brakiri_bokmai_windows.py``): the posts and the frame inside stand behind those outside. No show picture
exists; original geometry.

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh, unit
from ..styles import Style
from ..styles.brakiri import BRAKIRI
from ..styles.earthforce import EARTHFORCE
from . import brakiri_bokmai_windows as windows
from . import narn_frazi_cockpit as shared
from .cabin_kit import wall
from .cockpit import INDICATORS, CockpitSpec, _console, _on, _Shell, _wing_plane, cockpit_screens
from .narn_frazi_cockpit import _bezel, _Panel, _raised

SPEC = CockpitSpec(floor_y=-1.25)
LIGHT_EDGE_M = 0.30
INNER_M, SILL_M = 0.13, 0.17  # how far inside the bow's skin the posts' faces and the wall under the window stand
DESK_DEEP_M, DESK_Y = 0.62, -0.80  # the desk along the window: from its wall inward, and its height
CEILING_Y = 1.34
BROW = (2.07, 1.30, 0.62)  # the brow's edge over the window: half its breadth, how far ahead it stands, its height
LEVEL_X, LEVEL_AHEAD = 1.75, 0.62  # where the brow meets the ceiling
WALL_FORE, WALL_AFT = (2.12, 0.45), (1.78, 3.95)  # the side walls (x, z) behind the windows
TABLE = (2.45, 1.05, 0.46, -0.50)  # the long table: its middle's z, half its length and width, its top's height

PAINT = {
    "wall": (0.21, 0.37, 0.24), "panel": (0.29, 0.49, 0.32), "trim": (0.030, 0.085, 0.052), "dark": (0.022, 0.036, 0.028), "metal": (0.075, 0.125, 0.092),
    "red": (0.10, 0.20, 0.13), "rim": (0.30, 0.62, 0.40), "seat": (0.035, 0.075, 0.052), "carpet": (0.050, 0.100, 0.066), "table": (0.045, 0.120, 0.075),
    "light": (0.80, 0.95, 0.78), "line": (0.32, 0.74, 0.46), "chart": (0.20, 0.50, 0.32), "amber": (0.85, 0.66, 0.28),
}  # fmt: skip
GLOWING = ("light", "line", "chart", "amber", "rim")


def style() -> Style:
    """The bridge's surfaces; the game lights them by their names."""
    paint = {f"cockpit_{part}": Material(f"bk_cockpit_{part}", color) for part, color in PAINT.items()}
    lamps = {f"cockpit_ind_{name}": EARTHFORCE.materials[f"cockpit_ind_{name}"] for name in INDICATORS}
    return Style(name="brakiri_bokmai_bridge", materials={**BRAKIRI.materials, **paint, **lamps}, panel_size_m=1.0, panel_line_width_m=0.1)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


def _window(s: _Shell, skin: np.ndarray, st: Style) -> tuple[list[np.ndarray], list[np.ndarray]]:
    """The frame and the posts from inside, with a thin lit line under the glass; gives the frame's foot and head lines from the nose aft."""
    wall_, trim, line = (st.material(f"cockpit_{c}") for c in ("panel", "trim", "line"))
    cells, place = windows.grid(5.0, 1), windows.on_skin(skin)
    eye = np.array(windows.EYE)
    rows = cells.rows
    near = {(i, j): place(t, r, -INNER_M) - eye for i, t in enumerate(cells.turns) for j, r in enumerate(rows)}
    far = {(i, j): place(t, r, -0.01) - eye for i, t in enumerate(cells.turns) for j, r in enumerate(rows)}
    n, m = cells.glass.shape
    for i in range(n):
        for j in range(m):
            if cells.glass[i, j]:
                continue
            post = j == 1
            s.both([near[i, j], near[i + 1, j], near[i + 1, j + 1], near[i, j + 1]], trim if post else wall_)
            for x, y, a, b in ((i + 1, j, (i + 1, j), (i + 1, j + 1)), (i - 1, j, (i, j), (i, j + 1)), (i, j + 1, (i, j + 1), (i + 1, j + 1)), (i, j - 1, (i, j), (i + 1, j))):
                if 0 <= x < n and 0 <= y < m and cells.glass[x, y]:
                    s.both([near[a], near[b], far[b], far[a]], trim)
        lip = [near[i, 1], near[i + 1, 1]]
        s.both([lip[0] * 0.998, lip[1] * 0.998, lip[1] * 0.998 - [0.0, 0.010, 0.0], lip[0] * 0.998 - [0.0, 0.010, 0.0]], line)
    return [near[i, 0] for i in range(n + 1)], [near[i, m] for i in range(n + 1)]


def _inward(points: Sequence[np.ndarray], by: float, y: float) -> list[np.ndarray]:
    """A line round the pilot moved toward the middle of the room, at another height."""
    out = []
    for p in points:
        level = np.array([p[0], 0.0, p[2]])
        out.append(level * (1.0 - by / float(np.linalg.norm(level))) + [0.0, y, 0.0])
    return out


def _strip(s: _Shell, a: Sequence[np.ndarray], b: Sequence[np.ndarray], material: Material) -> None:
    for k in range(len(a) - 1):
        s.both([a[k], a[k + 1], b[k + 1]], material)
        s.both([a[k], b[k + 1], b[k]], material)


def _desk(s: _Shell, foot: list[np.ndarray], st: Style) -> None:
    """The wall under the window and the desk along it: a dark edge with a lit line under it, a dark inlay, key pads and small charts."""
    wall_, panel, trim, dark, line = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "trim", "dark", "line"))
    back = _inward(foot, SILL_M - INNER_M, DESK_Y)
    _strip(s, foot, back, wall_)
    rings = [back, _inward(foot, 0.16, DESK_Y), _inward(foot, 0.20, DESK_Y), _inward(foot, DESK_DEEP_M - 0.05, DESK_Y), _inward(foot, DESK_DEEP_M, DESK_Y),
             _inward(foot, DESK_DEEP_M, DESK_Y - 0.035), _inward(foot, DESK_DEEP_M - 0.03, DESK_Y - 0.040), _inward(foot, DESK_DEEP_M - 0.03, DESK_Y - 0.055),
             _inward(foot, DESK_DEEP_M - 0.10, DESK_Y - 0.060), _inward(foot, DESK_DEEP_M - 0.10, SPEC.floor_y)]  # fmt: skip
    for a, b, paint in zip(rings[:-1], rings[1:], (panel, trim, panel, trim, trim, trim, line, dark, wall_), strict=True):
        _strip(s, a, b, paint)
    # Flush pads let into the top, one to each stretch: keys, then a small chart, in turn.
    fore, aft = _inward(foot, 0.25, DESK_Y), _inward(foot, DESK_DEEP_M - 0.10, DESK_Y)
    for turn, k in enumerate(range(4, len(foot) - 3, 3)):
        pad = _Panel(s, (aft[k], aft[k + 2], fore[k + 2], fore[k]), True)
        pad.normal = np.array([0.0, 1.0, 0.0])
        _keypad(pad, 0.04, 0.06, 0.96, 0.94, 5, 3, st) if turn % 2 == 0 else _chart(pad, 0.04, 0.06, 0.96, 0.94, 9, turn, st)


def _keypad(panel: _Panel, u0: float, v0: float, u1: float, v1: float, columns: int, rows: int, st: Style) -> None:
    """A dark pad with rows of flat pale keys, a few of them lit."""
    dark, key, lit = st.material("cockpit_dark"), st.material("cockpit_metal"), (st.material("cockpit_line"), st.material("cockpit_amber"))
    panel.box(u0, v0, u1, v1, dark, dark, 0.0, 0.006, 0.004)
    du, dv = (u1 - u0) / columns, (v1 - v0) / rows
    for i in range(columns):
        for j in range(rows):
            hot = (3 * i + 5 * j) % 7
            panel.box(u0 + (i + 0.14) * du, v0 + (j + 0.16) * dv, u0 + (i + 0.86) * du, v0 + (j + 0.84) * dv, lit[hot] if hot < 2 else key, dark, 0.006, 0.013, 0.003)


def _chart(panel: _Panel, u0: float, v0: float, u1: float, v1: float, bars: int, seed: int, st: Style) -> None:
    """A dark screen with a bar chart over a base line, and a rising line of marks."""
    dark, chart, line, amber = (st.material(f"cockpit_{c}") for c in ("dark", "chart", "line", "amber"))
    panel.box(u0, v0, u1, v1, dark, dark, 0.0, 0.006, 0.004)
    w, h = u1 - u0, v1 - v0
    panel.box(u0 + 0.05 * w, v0 + 0.10 * h, u1 - 0.05 * w, v0 + 0.125 * h, line, dark, 0.006, 0.008, 0.0)
    for k in range(bars):
        tall = 0.22 + 0.36 * k / bars + 0.10 * math.sin(2.1 * k + seed)
        u = u0 + w * (0.08 + 0.84 * k / bars)
        panel.box(u, v0 + 0.14 * h, u + 0.055 * w * 9 / bars, v0 + (0.14 + tall) * h, chart, dark, 0.006, 0.008, 0.0)
        panel.box(u, v0 + (0.24 + tall) * h, u + 0.055 * w * 9 / bars, v0 + (0.27 + tall) * h, amber if k == bars - 2 else line, dark, 0.006, 0.008, 0.0)


def _dash(s: _Shell, st: Style) -> None:
    """The slim dash behind the screens and the desk's return beside the pilot: light tops with a dark edge, keys and a rest on them."""
    wall_, panel, trim, dark, line, seat = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "trim", "dark", "line", "seat"))
    wing = _wing_plane(SPEC)
    normal = unit(wing[1])

    def on(x: float, y: float) -> np.ndarray:
        return _on(SPEC, x, y, wing)

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], SPEC.floor_y, p[2]])

    top = [on(x, y) for x, y in ((185.0, -178.0), (700.0, -198.0), (726.0, -230.0), (850.0, -300.0))]
    s.both([top[0], top[1], top[2], foot(top[2]), foot(top[0])], trim)
    s.both([top[2], top[3], foot(top[3]), foot(top[2])], wall_)
    for a, b in zip(top, top[1:], strict=False):  # a thin lit line along the top
        down = np.array([0.0, 0.006, 0.0])
        _raised(s.both, np.array([a, b, b - down, a - down]), normal, 0.0, 0.004, 0.0, line, line)
    gauge = np.array([on(x, y) for x, y in ((748.0, -300.0), (790.0, -322.0), (790.0, -520.0), (748.0, -520.0))])
    _bezel(s.both, gauge, normal, 0.004, 0.006, dark)
    _raised(s.both, gauge, normal, 0.001, 0.002, 0.0, dark, dark)
    for k in range(8):
        y = -505.0 + 20.0 * k
        bar = np.array([on(x, yy) for x, yy in ((755.0, y), (783.0, y), (783.0, y + 11.0), (755.0, y + 11.0))])
        _raised(s.both, bar, normal, 0.002, 0.005, 0.001, st.material("cockpit_amber" if k == 6 else "cockpit_chart" if k > 6 else "cockpit_line"), dark)

    # The return: from the dash's shoulder back beside the seat.
    corner = top[3]
    x0, x1, y, z0, z1 = float(corner[0]) - 0.02, float(corner[0]) + 0.40, float(corner[1]) - 0.02, float(corner[2]), 0.42
    slab = wall(s, (x0, y, z0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
    long, wide = z1 - z0, x1 - x0
    slab.box(0.0, 0.0, long, wide, panel, trim, -0.045, 0.0, 0.004)
    slab.box(0.0, 0.035, long - 0.03, 0.047, trim, trim, 0.0, 0.002, 0.0)
    _keypad(slab, 0.16, 0.09, 0.62, wide - 0.06, 6, 4, st)
    _chart(slab, 0.70, 0.09, 1.06, wide - 0.06, 7, 2, st)
    slab.box(1.16, 0.08, long - 0.08, wide - 0.06, seat, seat, 0.0, 0.030, 0.020)
    s.both([np.array([x0 + 0.06, y - 0.045, z0]), np.array([x0 + 0.06, y - 0.045, z1]), np.array([x0 + 0.06, SPEC.floor_y, z1]), np.array([x0 + 0.06, SPEC.floor_y, z0])], wall_)
    under = wall(s, (x0 + 0.06, y - 0.045, z0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    under.box(0.0, 0.0, long, 0.012, line, line, 0.0, 0.004, 0.0)
    for a in (0.08, 0.5 * long + 0.03):
        under.box(a, 0.10, a + 0.5 * long - 0.11, 0.58, panel, trim, 0.0, 0.010, 0.006)
    s.both([np.array([x, yy, z1 - 0.02]) for x, yy in ((x0 + 0.06, y - 0.045), (x1 - 0.06, y - 0.045), (x1 - 0.06, SPEC.floor_y), (x0 + 0.06, SPEC.floor_y))], wall_)


def _brow_line(half_x: float, ahead: float, y: float) -> np.ndarray:
    """A level line round the pilot from the nose to the side wall: straight ahead, round at the corner, straight again beside them."""
    turn = np.radians(np.arange(0.0, 90.1, 3.0))
    far = ((np.sin(turn) / half_x) ** 3 + (np.cos(turn) / ahead) ** 3) ** (-1.0 / 3.0)
    line = [[r * math.sin(a), y, -r * math.cos(a)] for r, a in zip(far, turn, strict=True)]
    return np.array([*line, [half_x, y, 0.5 * WALL_FORE[1]], [half_x, y, WALL_FORE[1]]])


def _ceiling(s: _Shell, st: Style) -> None:
    """The brow over the window, its level edge just under the window's own, and the ceiling: plain panels in a dark bed round long soft lights."""
    panel, wall_, trim, line = (st.material(f"cockpit_{c}") for c in ("panel", "wall", "trim", "line"))
    (xf, zf), (xa, za) = WALL_FORE, WALL_AFT
    edge = _brow_line(*BROW)
    edge[-1, 0] = xf  # it ends on the side wall
    rise = np.array([0.0, 1.0, 0.0])
    level = _brow_line(LEVEL_X, LEVEL_AHEAD, CEILING_Y)
    foot = edge + 0.035 * rise
    rows = [edge, foot, foot + 0.010 * rise, *(foot + 0.010 * rise + k * (level - foot - 0.010 * rise) for k in (0.2, 0.4, 0.6, 0.78, 0.92, 1.0))]
    for a, b, paint in zip(rows[:-1], rows[1:], (trim, line, *[panel] * 6), strict=True):
        _strip(s, a, b, paint)
    s.both([edge[-1], level[-1], np.array([xf, CEILING_Y, zf]), np.array([xf, edge[-1][1], zf])], trim)
    outline = [*level, np.array([xf, CEILING_Y, zf]), np.array([xa, CEILING_Y, za])]
    flip = np.array([-1.0, 1.0, 1.0])
    s.poly([*outline, *(p * flip for p in reversed(outline[1:]))], trim)

    over = wall(s, (0.0, CEILING_Y, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
    whole = wall(s, (0.0, CEILING_Y, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), False)
    front = 0.05 - LEVEL_AHEAD
    whole.box(front, -0.60, 1.29, 0.60, wall_, trim, 0.0, 0.018, 0.006)
    for z0, z1, x0, x1 in ((1.33, za - 0.04, 0.22, 0.60), (front, 0.68, 0.64, 0.90), (0.72, za - 0.04, 0.64, 0.90), (-0.30, 0.68, 1.25, LEVEL_X - 0.04),
                           (0.72, za - 0.04, 1.25, xa - 0.05)):  # fmt: skip
        over.box(z0, x0, z1, x1, wall_, trim, 0.0, 0.018, 0.006)
    for z0, z1 in ((-0.42, 0.62), (0.78, 3.72)):
        _light(over, z0, 0.96, z1, 1.19, st)
    _light(over, 1.40, 0.0, 3.72, 0.16, st, open_side=True)


def _light(panel: _Panel, u0: float, v0: float, u1: float, v1: float, st: Style, open_side: bool = False) -> None:
    """A soft light panel in a dark reveal; ``open_side``: its inner edge is the cabin's middle, where its mirror goes on."""
    dark, light = st.material("cockpit_trim"), st.material("cockpit_light")
    edge = 0.0 if open_side else 0.025
    panel.box(u0 - 0.025, v0 - edge, u1 + 0.025, v1 + 0.025, dark, dark, 0.0, 0.008, 0.0)
    parts = max(1, round((u1 - u0) / 0.5))
    for k in range(parts):  # in short lengths, so the light they throw is even
        a, b = (u0 + (u1 - u0) * (k + d) / parts for d in (0.0, 1.0))
        panel.put(panel.outline([(a, v0), (b, v0), (b, v1), (a, v1)]) + 0.012 * panel.normal, light)


def _room(s: _Shell, foot: list[np.ndarray], head: list[np.ndarray], st: Style) -> None:
    """Behind the windows: broad wall panels with dark gaps and a lit line, a chart wall either side, the floor."""
    wall_, panel, trim, line, carpet = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "trim", "line", "carpet"))
    (xf, zf), (xa, za) = WALL_FORE, WALL_AFT
    floor = SPEC.floor_y
    low, high = np.array([xf, floor, zf]), np.array([xf, CEILING_Y, zf])
    # The post that closes the window's aft end.
    end = [np.array([foot[-1][0], floor, foot[-1][2]]), foot[-1], head[-1], np.array([head[-1][0], CEILING_Y, head[-1][2]])]
    for a, b in zip(end[:-1], end[1:], strict=True):
        s.both([a, b, [low[0], b[1], low[2]], [low[0], a[1], low[2]]], trim)
    s.both([end[3], high, np.array([0.9, CEILING_Y, 0.0])], wall_)
    side = wall(s, low, (xa - xf, 0.0, za - zf), (0.0, 1.0, 0.0))
    long, tall = math.hypot(xa - xf, za - zf), CEILING_Y - floor
    side.put(side.outline([(0.0, 0.0), (long, 0.0), (long, tall), (0.0, tall)]), trim)
    for u0, u1 in ((0.03, 1.14), (1.18, 2.36), (2.40, long - 0.03)):
        side.box(u0, 0.12, u1, 0.82, wall_, trim, 0.0, 0.022, 0.008)
        side.box(u0, 1.00, u1, tall - 0.10, panel, trim, 0.0, 0.022, 0.008)
    side.box(0.0, 0.895, long, 0.915, line, trim, 0.0, 0.008, 0.0)
    side.bezel([(1.30, 1.22), (2.24, 1.22), (2.24, 2.10), (1.30, 2.10)], 0.022, 0.050, trim)
    lifted = _Panel(s, tuple(p + 0.024 * side.normal for p in (side.a, side.b, side.c, side.d)), True)
    _chart(lifted, 1.30, 1.22, 2.24, 2.10, 9, 1, st)

    ground = wall(s, (0.0, floor, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    s.poly([np.array([x, floor, z]) for x, z in ((-2.6, -3.0), (2.6, -3.0), (2.6, 0.5), (xa + 0.4, za), (-xa - 0.4, za), (-2.6, 0.5))], carpet)
    ground.box(-1.45, 0.80, 1.45, 3.75, wall_, trim, 0.0, 0.006, 0.003)
    ground.box(-1.40, 0.85, 1.40, 3.70, carpet, trim, 0.006, 0.008, 0.001)


def _oval(z: float, half_z: float, half_x: float, y: float, count: int = 28) -> np.ndarray:
    """A long rounded outline lying flat."""
    turn = np.linspace(0.0, 2.0 * math.pi, count, endpoint=False)
    c, k = np.cos(turn), np.sin(turn)
    return np.array([[half_x * np.sign(a) * abs(a) ** 0.62, y, z + half_z * np.sign(b) * abs(b) ** 0.62] for a, b in zip(c, k, strict=True)])


def _table(s: _Shell, st: Style) -> None:
    """The boardroom's long table with a lit line let into it, and its chairs."""
    top, trim, line, panel = (st.material(f"cockpit_{c}") for c in ("table", "trim", "line", "panel"))
    z, half, wide, y = TABLE
    up = np.array([0.0, 1.0, 0.0])
    outline = _oval(z, half, wide, y)
    _raised(s.poly, outline, up, -0.05, 0.0, 0.012, top, panel)
    inlay = _oval(z, half - 0.16, wide - 0.13, y)
    lit = _oval(z, half - 0.175, wide - 0.145, y)
    for i in range(len(inlay)):
        j = (i + 1) % len(inlay)
        s.poly([inlay[i] + 0.003 * up, inlay[j] + 0.003 * up, lit[j] + 0.003 * up, lit[i] + 0.003 * up], line)
    for dz in (-0.55, 0.55):
        _raised(s.poly, _oval(z + dz, 0.20, 0.16, SPEC.floor_y, 16), up, 0.0, y - 0.06 - SPEC.floor_y, 0.03, trim, trim)
    for dz in (-0.62, 0.0, 0.62):
        _chair(s, np.array([wide + 0.34, 0.0, z + dz]), np.array([-1.0, 0.0, 0.0]), st)
    _chair(s, np.array([0.0, 0.0, z + half + 0.30]), np.array([0.0, 0.0, -1.0]), st)


def _chair(s: _Shell, at: np.ndarray, front: np.ndarray, st: Style) -> None:
    """A slim high-backed chair facing ``front``; one off the middle has a twin."""
    seat, trim, panel = (st.material(f"cockpit_{c}") for c in ("seat", "trim", "panel"))
    put = s.both if abs(at[0]) > 1e-6 else s.poly
    across, up, floor = np.cross([0.0, 1.0, 0.0], front), np.array([0.0, 1.0, 0.0]), SPEC.floor_y

    def spot(a: float, f: float, y: float) -> np.ndarray:
        return at + a * across + f * front + [0.0, floor + y, 0.0]

    cushion = np.array([spot(a, f, 0.42) for a, f in ((-0.21, -0.18), (0.21, -0.18), (0.21, 0.22), (-0.21, 0.22))])
    _raised(put, cushion, up, 0.0, 0.06, 0.02, seat, seat)
    back = np.array([spot(a, -0.20 - 0.10 * (y - 0.5), y) for a, y in ((-0.20, 0.44), (0.20, 0.44), (0.22, 0.85), (0.16, 1.16), (-0.16, 1.16), (-0.22, 0.85))])
    normal = unit(np.cross(back[1] - back[0], back[3] - back[0]))
    normal = normal if float(normal @ front) > 0.0 else -normal
    _raised(put, back, normal, 0.0, 0.05, 0.025, seat, trim)
    _raised(put, back, -normal, 0.0, 0.02, 0.012, panel, trim)
    _raised(put, np.array([spot(a, f, 0.0) for a, f in ((-0.04, -0.04), (0.04, -0.04), (0.04, 0.04), (-0.04, 0.04))]), up, 0.0, 0.42, 0.0, trim, trim)


def _bulkhead(s: _Shell, st: Style) -> None:
    """The aft wall: a wide display with a ring and blade emblem between charts, a sliding door either side, a lit line under it all."""
    wall_, panel, trim, dark, line, chart, amber = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "trim", "dark", "line", "chart", "amber"))
    x1, z = WALL_AFT
    floor, tall = SPEC.floor_y, CEILING_Y
    back = wall(s, (0.0, 0.0, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    half = wall(s, (0.0, 0.0, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.put(back.outline([(-x1, floor), (x1, floor), (x1, tall), (-x1, tall)]), trim)
    back.box(-0.98, floor + 0.12, 0.98, -0.42, wall_, trim, 0.0, 0.022, 0.008)
    back.box(-0.98, -0.355, 0.98, -0.335, line, trim, 0.0, 0.008, 0.0)
    back.bezel([(-0.96, -0.24), (0.96, -0.24), (0.96, 1.10), (-0.96, 1.10)], 0.022, 0.040, trim)
    back.box(-0.96, -0.24, 0.96, 1.10, dark, dark, 0.0, 0.006, 0.0)
    _chart(half, 0.50, -0.16, 0.92, 0.36, 7, 3, st)
    _chart(half, 0.50, 0.46, 0.92, 1.02, 7, 0, st)
    middle, radius = 0.43, 0.36

    def ring(r: float, deg: float) -> tuple[float, float]:
        return (r * math.sin(math.radians(deg)), middle + r * math.cos(math.radians(deg)))

    for lo, hi, paint, start, stop in ((radius - 0.035, radius, line, 14, 346), (0.62 * radius, 0.70 * radius, chart, 40, 320)):
        steps = np.linspace(start, stop, 41)
        for a, b in zip(steps[:-1], steps[1:], strict=True):
            back.put(back.outline([ring(lo, a), ring(hi, a), ring(hi, b), ring(lo, b)]) + 0.008 * back.normal, paint)
    back.plate([(-0.03, middle - 0.30), (0.03, middle - 0.30), (0.055, middle + 0.20), (0.0, middle + 0.46), (-0.055, middle + 0.20)], line, dark, 0.006, 0.012, 0.004)
    back.box(-0.10, middle - 0.42, 0.10, middle - 0.40, amber, dark, 0.006, 0.010, 0.0)
    half.plate([(1.06, floor), (1.70, floor), (1.70, 0.86), (1.06, 0.86)], wall_, trim, 0.0, 0.030, 0.012)
    half.box(1.12, floor + 0.05, 1.64, 0.80, panel, trim, 0.030, 0.040, 0.006)
    half.box(1.18, -0.30, 1.20, 0.10, line, trim, 0.040, 0.048, 0.002)
    half.box(1.06, 0.93, 1.70, tall - 0.08, panel, trim, 0.0, 0.022, 0.008)


def _seat(s: _Shell, st: Style) -> None:
    """The pilot's own seat, at the pilot's back."""
    seat, trim = st.material("cockpit_seat"), st.material("cockpit_panel")
    back = wall(s, (0.0, 0.0, 0.52), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    shape = [(-0.21, -0.95), (0.21, -0.95), (0.23, -0.45), (0.14, -0.10), (-0.14, -0.10), (-0.23, -0.45)]
    back.plate(shape, trim, trim, -0.10, 0.0, 0.0)
    back.plate([(0.92 * x, -0.525 + 0.94 * (y + 0.525)) for x, y in shape], seat, seat, 0.0, 0.035, 0.025)


def interior(eye: Sequence[float] | np.ndarray, skin: np.ndarray, st: Style) -> Mesh:
    """The interior mesh at ``eye``; ``skin``: the bow's faces (authored frame), which the window follows."""
    s = _Shell()
    foot, head = _window(s, skin, st)
    _desk(s, foot, st)
    _console(s, SPEC, st)
    _dash(s, st)
    _ceiling(s, st)
    _room(s, foot, head, st)
    _table(s, st)
    _bulkhead(s, st)
    _seat(s, st)
    return s.mesh().translated(np.asarray(eye, dtype=float))


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior with its light baked on it, the ceiling's panels shining on what is under them."""
    return shared.lit(mesh, eye, GLOWING, "light", (0.92, 1.0, 0.90), LIGHT_EDGE_M)


__all__ = ["GLOWING", "SPEC", "interior", "lit", "screens", "style"]

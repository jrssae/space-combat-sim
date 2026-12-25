"""The Sky Serpent's cockpit interior, seen only from the pilot's eye: the dorsal housing's own frame from inside, so the pilot looks out through
the U-shaped run of windows the ship shows outside, and round the Starfury's screens and lamp row a near-black Drazi cabin: dark green-gray
columns with yellow strips of glyphs, green circuit panels, red-framed displays and a seat with lit slots.

The windows stand under half a meter from the eye, nearer than the screens. The cabin is drawn ``SCALE`` times as large about the eye, which
shows the same view from there and leaves the screens their uniform place (``parts/cockpit.py``); ``screens`` gives them for the hardpoints.
``lit`` bakes the cabin's light on it (``parts/cabin_light.py``).

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh, unit
from ..styles import Style
from . import narn_frazi_cockpit as shared
from . import sky_serpent_shells
from .cabin_kit import beam, wall
from .cockpit import CockpitSpec, _console, _on, _Shell, _wing_plane, cockpit_screens
from .narn_frazi_cockpit import _bezel, _Panel, _raised

SPEC = CockpitSpec(floor_y=-1.25)
EYE = (0.0, 1.72, 4.22)  # in the housing's front, level with the middle of its windows (the ship's authored frame)
SCALE = 3.0
# The panes' starboard corners as the model has them: the front one's outer edge, then the long side one's, from its front foot round.
FRONT_PANE = ((0.253, 1.609, 3.833), (0.235, 1.851, 3.967))
SIDE_PANE = ((0.256, 1.621, 3.856), (0.737, 1.660, 4.899), (0.639, 1.873, 4.899), (0.239, 1.856, 3.985))
BACK_Z = 1.96  # the bulkhead, just ahead of the side windows' aft end
CONSOLE_FORE = 0.15  # the side consoles start this share of the way back along the window, clear of the dash
# The side console: one slope from its inner edge up to the side window's foot, its inner edge this far in and down from that.
CONSOLE_IN_M, CONSOLE_DOWN_M = 0.35, 0.36
SKIN_FOOT_Y = -0.45  # the housing's skin below this is hidden by the dash and the consoles
FINE_M = 0.30  # the longest edge a face keeps, for the baked light: a cabin this large needs no finer
GLOWING = ("trace", "yellow", "amber", "scarlet", "white", "cell", "rim")  # what glows of itself, by its material's name without the prefix
# The strips' glyphs: strokes on a grid three wide and five high, (from x, from y, to x, to y).
GLYPHS = (
    ((0, 0, 1, 5), (1, 4, 3, 5), (2, 1, 3, 3)), ((0, 4, 3, 5), (1, 0, 2, 3)), ((0, 0, 3, 1), (0, 2, 1, 5), (2, 2, 3, 4)),
    ((0, 0, 1, 2), (0, 3, 3, 4), (2, 0, 3, 3)), ((0, 0, 1, 5), (2, 0, 3, 5)), ((1, 0, 3, 1), (1, 1, 2, 5), (0, 3, 1, 4)), ((0, 1, 3, 2), (0, 3, 2, 5)),
)  # fmt: skip


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


def _seen(point: Sequence[float]) -> np.ndarray:
    """A place on the ship as the cabin draws it."""
    return SCALE * (np.asarray(point, dtype=float) - np.array(EYE))


# --- what the panels carry (places in meters on a flat panel) ---------------------------------------------------------------------------
def _flat(panel: _Panel, x0: float, y0: float, x1: float, y1: float, material: Material, lift: float) -> None:
    """A mark too thin to show its sides."""
    panel.put([panel.at(x, y, lift) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))], material)


def _label(panel: _Panel, x0: float, y0: float, x1: float, y1: float, style: Style, first: int = 0, upright: bool = False) -> None:
    """A lit yellow strip of dark glyphs in a black, red-edged frame, a red lamp at its end; ``upright``: it runs along y."""
    dark, red, yellow = (style.material(f"cockpit_{c}") for c in ("dark", "scarlet", "yellow"))
    long, wide = (y1 - y0, x1 - x0) if upright else (x1 - x0, y1 - y0)

    def box(a0: float, b0: float, a1: float, b1: float, top: Material, high: float) -> None:
        if upright:  # along: from the strip's top down; across: to the right
            _flat(panel, x0 + b0, y1 - a1, x0 + b1, y1 - a0, top, high)
        else:
            _flat(panel, x0 + a0, y1 - b1, x0 + a1, y1 - b0, top, high)

    edge = 0.10 * wide
    panel.box(x0, y0, x1, y1, red, dark, 0.0, 0.006, 0.001)
    box(0.6 * edge, 0.6 * edge, long - 0.6 * edge, wide - 0.6 * edge, dark, 0.0075)
    lamp = 0.62 * wide
    box(1.8 * edge, 1.8 * edge, long - lamp - edge, wide - 1.8 * edge, yellow, 0.009)
    box(long - 0.8 * lamp, 2.5 * edge, long - 2.2 * edge, wide - 2.5 * edge, red, 0.009)
    high = wide - 3.6 * edge - 0.24 * wide
    cell, step = 0.68 * high, 0.98 * high
    count = int((long - lamp - 2.8 * edge) / step)
    start = 1.8 * edge + 0.5 * (long - lamp - 2.8 * edge - count * step) + 0.15 * high
    for k in range(count):
        if k % 5 == 3:
            continue
        for a0, b0, a1, b1 in GLYPHS[(first + 3 * k + k // 3) % len(GLYPHS)]:
            at = start + k * step
            box(at + a0 / 3.0 * cell, 1.8 * edge + 0.12 * wide + b0 / 5.0 * high, at + a1 / 3.0 * cell, 1.8 * edge + 0.12 * wide + b1 / 5.0 * high, dark, 0.0105)


def _circuits(panel: _Panel, x0: float, y0: float, x1: float, y1: float, seed: int, style: Style, cell: float = 0.06) -> None:
    """A sunk board crowded with green blocks of many heights, lit green traces between them and a few pale lamps."""
    dark, metal, board, trace = (style.material(f"cockpit_{c}") for c in ("dark", "metal", "circuit", "trace"))
    random = np.random.default_rng(seed)
    panel.bezel([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.012, 0.022, metal)
    panel.box(x0, y0, x1, y1, dark, dark, 0.001, 0.002, 0.0)
    across, up = max(int((x1 - x0) / cell), 1), max(int((y1 - y0) / cell), 1)
    dx, dy = (x1 - x0) / across, (y1 - y0) / up
    taken = np.zeros((across, up), dtype=bool)
    for i in range(across):
        for j in range(up):
            if taken[i, j]:
                continue
            wide = 2 if i + 1 < across and not taken[i + 1, j] and random.random() < 0.35 else 1
            taken[i: i + wide, j] = True
            a0, b0, a1, b1 = x0 + (i + 0.10) * dx, y0 + (j + 0.10) * dy, x0 + (i + wide - 0.10) * dx, y0 + (j + 0.90) * dy
            kind = random.random()
            if kind < 0.55:  # a block, a smaller one on it
                high = 0.008 + 0.016 * random.random()
                panel.box(a0, b0, a1, b1, board, board, 0.002, high, 0.004)
                panel.box(a0 + 0.3 * (a1 - a0), b0 + 0.25 * (b1 - b0), a1 - 0.15 * (a1 - a0), b1 - 0.35 * (b1 - b0), metal, dark, high, high + 0.006, 0.002)
            elif kind < 0.85:  # two or three traces, one turning down
                for k in range(3):
                    y = b0 + (0.15 + 0.3 * k) * (b1 - b0)
                    _flat(panel, a0, y, a1 - 0.18 * k * (a1 - a0), y + 0.10 * (b1 - b0), trace, 0.004)
                _flat(panel, a1 - 0.10 * (a1 - a0), b0, a1, b0 + 0.75 * (b1 - b0), trace, 0.005)
            else:  # a ribbed connector with its lamp
                panel.box(a0, b0, a1, b1, metal, dark, 0.002, 0.010, 0.003)
                for k in range(3):
                    x = a0 + (0.12 + 0.22 * k) * (a1 - a0)
                    panel.box(x, b0 + 0.15 * (b1 - b0), x + 0.10 * (a1 - a0), b1 - 0.15 * (b1 - b0), board, dark, 0.010, 0.016, 0.002)
                panel.dome(a1 - 0.14 * (a1 - a0), 0.5 * (b0 + b1), 0.09 * (b1 - b0), 0.09 * (b1 - b0), 0.010, 0.016, style.material("cockpit_white"), dark)


def _display(panel: _Panel, x0: float, y0: float, x1: float, y1: float, style: Style) -> None:
    """A dark display framed in lit red: yellow and red bars above, a small yellow map with a green river below."""
    dark, red, yellow, trace = (style.material(f"cockpit_{c}") for c in ("dark", "scarlet", "yellow", "trace"))
    w, h = x1 - x0, y1 - y0

    def box(a0: float, b0: float, a1: float, b1: float, top: Material, high: float = 0.0095) -> None:
        _flat(panel, x0 + a0 * w, y0 + b0 * h, x0 + a1 * w, y0 + b1 * h, top, high)

    panel.bezel([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.014, 0.018, style.material("cockpit_metal"))
    box(0.0, 0.0, 1.0, 1.0, dark, 0.003)
    box(0.04, 0.04, 0.96, 0.96, red, 0.005)
    box(0.08, 0.075, 0.92, 0.925, dark, 0.0075)
    for b0, b1, a1, paint in ((0.82, 0.88, 0.62, red), (0.73, 0.79, 0.86, yellow), (0.64, 0.70, 0.46, yellow), (0.64, 0.70, 0.86, red), (0.55, 0.61, 0.74, red)):
        box(0.50 if b0 == 0.64 and paint is red else 0.14, b0, a1, b1, paint)
    box(0.14, 0.14, 0.60, 0.49, yellow)
    for k, a in enumerate((0.30, 0.36, 0.40, 0.36, 0.30, 0.34)):
        box(a, 0.14 + 0.058 * k, a + 0.11, 0.20 + 0.058 * k, trace, 0.011)
    for k in range(4):
        box(0.66, 0.15 + 0.09 * k, 0.86 - 0.05 * (k % 3), 0.20 + 0.09 * k, red if k % 2 else yellow)


def _lamps(panel: _Panel, x0: float, y0: float, x1: float, y1: float, across: int, rows: Sequence[str], style: Style) -> None:
    """Rows of small round lamps and keys on a dark plate."""
    dark = style.material("cockpit_dark")
    panel.bezel([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.008, 0.012, style.material("cockpit_metal"))
    panel.box(x0, y0, x1, y1, dark, dark, 0.001, 0.003, 0.0)
    dx, dy = (x1 - x0) / across, (y1 - y0) / len(rows)
    r = 0.27 * min(dx, dy)
    for j, row in enumerate(rows):
        for i in range(across):
            panel.dome(x0 + (i + 0.5) * dx, y0 + (j + 0.5) * dy, r, r, 0.003, 0.012, style.material(f"cockpit_{row}"), dark)


# --- the housing from inside --------------------------------------------------------------------------------------------------------------
def _frame(s: _Shell, style: Style) -> None:
    """The housing's own skin round the windows, a raised frame round each, and the slanted column between the front one and the side ones."""
    dark, metal, column = (style.material(f"cockpit_{c}") for c in ("dark", "metal", "column"))
    skin = SCALE * (sky_serpent_shells.shells("dorsal")[0][0] - np.array(EYE))
    for tri in skin[(skin[:, :, 2].min(axis=1) < BACK_Z) & (skin[:, :, 1].max(axis=1) > SKIN_FOOT_Y)]:
        if np.linalg.norm(np.cross(tri[1] - tri[0], tri[2] - tri[0])) > 1e-5:
            s.poly(tri, dark)
    foot, top = (_seen(p) for p in FRONT_PANE)
    port = np.array([-1.0, 1.0, 1.0])
    front = 0.99 * np.array([foot, top, top * port, foot * port])
    _bezel(s.poly, front, _to_eye(front), 0.030, 0.030, metal)
    side = 0.99 * np.array([_seen(p) for p in SIDE_PANE])
    _bezel(s.both, side, _to_eye(side), 0.030, 0.030, metal)
    foot, top = 0.5 * (front[0] + side[0]), 0.5 * (front[1] + side[3])
    reach = float(np.linalg.norm(top - foot))
    face = beam(s, 0.97 * (foot - 0.30 * (top - foot)), 0.97 * (top + 0.10 * (top - foot)), 0.105, 0.035, column, 0.012)
    _label(face, 0.62 * reach, -0.022, 1.12 * reach, 0.022, style, 2)
    for k in range(3):  # a few raised blocks under the strip
        face.box((0.38 + 0.07 * k) * reach, -0.026, (0.43 + 0.07 * k) * reach, 0.026, style.material("cockpit_circuit"), dark, 0.0, 0.010 + 0.004 * (k % 2), 0.004)
    # A header over the front window, with a lit amber band and its lamps.
    over = 0.95 * (front[1] + np.array([0.02, 0.105, 0.03]))
    head = beam(s, over * port, over, 0.15, 0.045, column, 0.014, mirrored=False)
    wide = 2.0 * float(over[0])
    head.box(0.5 * wide - 0.17, -0.024, 0.5 * wide + 0.17, 0.024, style.material("cockpit_amber"), dark, 0.0, 0.005, 0.002)
    for k in range(9):  # dark ticks over the band
        x = 0.5 * wide - 0.15 + 0.034 * k
        head.box(x, -0.012 if k % 3 else -0.024, x + 0.008, 0.012 if k % 2 else 0.004, dark, dark, 0.005, 0.0065, 0.0005)
    for flip in (-1.0, 1.0):
        for k in range(3):
            head.dome(0.5 * wide + flip * (0.27 + 0.055 * k), 0.0, 0.013, 0.013, 0.0, 0.010, style.material("cockpit_scarlet" if k == 0 else "cockpit_white"), dark)


def _to_eye(outline: np.ndarray) -> np.ndarray:
    """A flat outline's normal, on the pilot's side."""
    normal = unit(np.cross(outline[1] - outline[0], outline[2] - outline[0]))
    return -normal if float(normal @ outline.mean(axis=0)) > 0.0 else normal


def _overhead(s: _Shell, style: Style) -> None:
    """The roof: a spine down the middle and a circuit board with its label strip either side of it."""
    column = style.material("cockpit_column")
    beam(s, (0.0, 0.70, -0.42), (0.0, 0.72, 1.0), 0.13, 0.05, column, 0.015, mirrored=False)
    board = wall(s, (0.10, 0.66, -0.36), (1.0, -0.10, 0.0), (0.0, 0.0, 1.0))
    board.box(0.0, -0.02, 0.44, 0.80, style.material("cockpit_wall"), style.material("cockpit_dark"), -0.04, 0.0, 0.01)
    _circuits(board, 0.03, 0.02, 0.29, 0.46, 11, style)
    _label(board, 0.335, 0.02, 0.395, 0.46, style, 4, upright=True)
    _lamps(board, 0.03, 0.52, 0.39, 0.74, 6, ("trace", "scarlet", "white"), style)


# --- the dash and the sides ---------------------------------------------------------------------------------------------------------------
def _dash(s: _Shell, style: Style) -> None:
    """The dash behind the screens, and beside each side screen a green-gray shoulder with an upright strip of glyphs."""
    dark, column = style.material("cockpit_wall"), style.material("cockpit_column")
    wing = _wing_plane(SPEC)
    normal = unit(wing[1])

    def on(x: float, y: float) -> np.ndarray:
        return _on(SPEC, x, y, wing)

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], SPEC.floor_y, p[2]])

    top = [on(x, y) for x, y in ((185.0, -176.0), (700.0, -196.0), (722.0, -232.0), (990.0, -262.0))]
    s.both([top[0], top[1], top[2], foot(top[2]), foot(top[0])], dark)
    s.both([top[2], top[3], foot(top[3]), foot(top[2])], column)
    corner, right = on(742.0, -545.0), unit(top[3] * [1.0, 0.0, 1.0] - top[2] * [1.0, 0.0, 1.0])
    panel = wall(s, corner, right, np.cross(normal, right))
    _label(panel, 0.0, 0.0, 0.050, 0.255, style, 1, upright=True)
    for k in range(4):
        panel.dome(0.082, 0.03 + 0.055 * k, 0.012, 0.012, 0.0, 0.010, style.material(("cockpit_scarlet", "cockpit_white", "cockpit_trace", "cockpit_amber")[k]), dark)


def _sides(s: _Shell, style: Style) -> None:
    """The side consoles under the windows: one long slope of boards, displays, lamps and label strips between green-gray ribs."""
    dark, base, column = (style.material(f"cockpit_{c}") for c in ("dark", "wall", "column"))
    fore, aft = 0.985 * _seen(SIDE_PANE[0]), 0.985 * _seen(SIDE_PANE[1])
    drop = np.array([0.0, 0.03, 0.0])
    fore, aft = fore - drop + CONSOLE_FORE * (aft - fore), aft - drop
    inward = np.array([-CONSOLE_IN_M, -CONSOLE_DOWN_M, 0.0])
    a, b = fore + inward, aft + inward
    along = unit(b - a)
    up = unit(-inward - along * float(-inward @ along))
    long, deep = float(np.linalg.norm(b - a)), float(-inward @ up)
    s.both([a, b, aft, fore], base)
    s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
    panel = wall(s, a, along, up)
    panel.box(0.0, 0.0, long, 0.030, column, column, 0.0, 0.020, 0.008)  # the lip along the inner edge
    for x in (0.33, 0.75, 1.38, 1.92):  # the slanted columns between the instruments
        panel.box(x - 0.035, 0.03, x + 0.035, deep, column, dark, 0.0, 0.030, 0.010)
        panel.box(x - 0.010, 0.12, x + 0.010, deep - 0.10, style.material("cockpit_metal"), dark, 0.030, 0.034, 0.002)
    _circuits(panel, 0.05, 0.08, 0.27, deep - 0.05, 3, style)
    _display(panel, 0.42, 0.08, 0.66, deep - 0.06, style)
    _circuits(panel, 0.83, 0.17, 1.31, deep - 0.05, 5, style)
    _label(panel, 0.83, 0.065, 1.31, 0.130, style, 0)
    _lamps(panel, 1.46, 0.08, 1.84, 0.25, 7, ("amber", "trace", "white"), style)
    _label(panel, 1.46, 0.30, 1.84, 0.36, style, 5)
    _circuits(panel, 2.00, 0.08, long - 0.20, deep - 0.05, 7, style)
    for x in np.arange(0.2, long, 0.42):  # ribs down the wall under the console
        at = a + x * along
        rib = np.array([at - 0.03 * along, at + 0.03 * along])
        _raised(s.both, np.array([rib[0] - [0.0, 0.05, 0.0], rib[1] - [0.0, 0.05, 0.0], rib[1] - [0.0, 0.50, 0.0], rib[0] - [0.0, 0.50, 0.0]]),
                unit(np.cross(along, [0.0, 1.0, 0.0])) * (-1.0 if float(np.cross(along, [0.0, 1.0, 0.0]) @ a) > 0.0 else 1.0), 0.0, 0.020, 0.008, base, dark)
    s.poly([np.array([x, SPEC.floor_y, z]) for x, z in ((-0.9, a[2] - 0.4), (0.9, a[2] - 0.4), (b[0] + 0.1, BACK_Z), (-b[0] - 0.1, BACK_Z))], dark)


def _aft(s: _Shell, style: Style) -> None:
    """Behind the pilot: the bulkhead with its green lattice, a leaning column with a label strip either side of the seat, and the seat."""
    dark, base, column, trace = (style.material(f"cockpit_{c}") for c in ("dark", "wall", "column", "trace"))
    past = np.array([0.02, 0.0, 0.0])
    foot, top = _seen(SIDE_PANE[1]) + past, _seen(SIDE_PANE[2]) + past
    s.poly([np.array([x, y, BACK_Z]) for x, y in ((-foot[0], SPEC.floor_y), (foot[0], SPEC.floor_y), (foot[0], foot[1]), (top[0], top[1]), (1.45, 1.05), (-1.45, 1.05),
                                                  (-top[0], top[1]), (-foot[0], foot[1]))], base)  # fmt: skip
    back = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    # The lattice: green bars over dimly lit teal cells, pale lamps in them.
    x0, y0, x1, y1, across, rows = 0.36, -0.62, 1.62, 0.52, 7, 6
    back.box(x0, y0, x1, y1, style.material("cockpit_cell"), dark, 0.0, 0.003, 0.0)
    dx, dy = (x1 - x0) / across, (y1 - y0) / rows
    for i in range(across + 1):
        back.box(x0 + i * dx - 0.014, y0, x0 + i * dx + 0.014, y1, trace, dark, 0.0, 0.050, 0.008)
    for j in range(rows + 1):
        back.box(x0, y0 + j * dy - 0.012, x1, y0 + j * dy + 0.012, trace, dark, 0.0, 0.040, 0.008)
    for i in range(across):
        for j in range(rows):
            if (i + 2 * j) % 5 == 0:
                back.box(x0 + (i + 0.2) * dx, y0 + (j + 0.2) * dy, x0 + (i + 0.8) * dx, y0 + (j + 0.8) * dy, dark, dark, 0.003, 0.030, 0.008)
            for k in range(2):
                x, y = x0 + (i + 0.34 + 0.32 * k) * dx, y0 + (j + 0.5) * dy
                back.plate([(x - 0.011, y), (x, y - 0.013), (x + 0.011, y), (x, y + 0.013)], style.material("cockpit_white"), dark, 0.003, 0.034, 0.004)
    # The columns lean in from the consoles to the roof; the strip on the face turned to the pilot, circuit boxes hung beside it.
    low, high = np.array([1.12, -1.10, 1.46]), np.array([0.66, 0.86, 1.10])
    face = beam(s, low, high, 0.21, 0.11, column, 0.03)
    _label(face, 0.92, -0.075, 1.66, 0.005, style, 3)
    _circuits(face, 0.40, -0.075, 0.82, 0.075, 13, style)
    face.box(0.94, 0.030, 1.60, 0.070, style.material("cockpit_metal"), dark, 0.0, 0.012, 0.004)
    # The seat: a broad dark head with three lit slots at each end and a strip of glyphs at its edge, the narrower back below.
    seat = wall(s, (0.0, 0.0, 0.46), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    pad, metal = style.material("cockpit_seat"), style.material("cockpit_metal")
    head = ((-0.33, -0.36), (-0.19, -0.42), (0.19, -0.42), (0.33, -0.36), (0.36, -0.30), (0.36, -0.10), (0.32, -0.05), (-0.32, -0.05), (-0.36, -0.10), (-0.36, -0.30))
    seat.plate([(-0.21, -1.15), (0.21, -1.15), (0.19, -0.40), (-0.19, -0.40)], pad, metal, -0.10, 0.0, 0.03)
    seat.plate(head, pad, metal, -0.10, 0.030, 0.025)
    for flip in (1.0, -1.0):
        for y in (-0.135, -0.205, -0.275):
            a, b = sorted((flip * 0.145, flip * 0.262))
            seat.bezel([(a, y), (b, y), (b, y + 0.032), (a, y + 0.032)], 0.006, 0.036, metal)
            seat.box(a, y, b, y + 0.032, trace, dark, 0.030, 0.032, 0.0)
        a, b = sorted((flip * 0.283, flip * 0.325))
        _label(_lifted(seat, 0.030), a, -0.30, b, -0.09, style, 6, upright=True)
    seat.box(-0.11, -0.36, 0.11, -0.09, metal, pad, 0.030, 0.042, 0.012)


def _lifted(panel: _Panel, lift: float) -> _Panel:
    """The same places on a plane that much nearer the pilot."""
    return _Panel(panel.shell, [p + lift * panel.normal for p in (panel.a, panel.b, panel.c, panel.d)], panel.mirrored)


def interior(eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``: hard edges, no shared vertices."""
    s = _Shell()
    _frame(s, style)
    _overhead(s, style)
    _console(s, SPEC, style)
    _dash(s, style)
    _sides(s, style)
    _aft(s, style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


def reaching_in(mesh: Mesh, eye: Sequence[float] | np.ndarray) -> np.ndarray:
    """The faces of a piece of the hull that reach into the cabin, drawn as large as it is: a flag each."""
    corners = mesh.vertices[mesh.faces] - np.asarray(eye, dtype=float)
    half, roof = float(_seen(SIDE_PANE[1])[0]) + 0.05, 1.10
    low, high = corners.min(axis=1), corners.max(axis=1)
    return (low[:, 0] < half) & (high[:, 0] > -half) & (high[:, 1] > SPEC.floor_y) & (low[:, 1] < roof) & (low[:, 2] < BACK_Z)


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior cut fine enough to carry the light baked on it, and that light, the lit traces shining green on what is near."""
    return shared.lit(mesh, eye, GLOWING, "trace", (0.55, 1.0, 0.40), FINE_M)


__all__ = ["EYE", "SCALE", "SPEC", "interior", "lit", "reaching_in", "screens"]

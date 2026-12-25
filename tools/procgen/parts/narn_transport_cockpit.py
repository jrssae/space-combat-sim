"""The Narn transport's bridge, seen only from the pilot's eye: the Frazi's cockpit grown to a bridge. The pilot's station is the
fighter's own (``parts/narn_frazi_cockpit.py``: the uniform screens in a black dash, side consoles with ribbed red strips, lamp banks and
keys), raised over a lower deck with two crew stations and consoles along the windows; red strips, lamp panels and green alcoves on the
walls, the red sign on the bulkhead.

The windows are the ship's: the creases of its canopy hood carry the beams, and the hood runs up under the roof's lip.

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from .cabin_kit import beam, wall
from .cockpit import _console, _Shell
from .narn_frazi_cockpit import SPEC, _dash, _keys, _lamp_bank, _Panel, _ribbed, _sides, screens
from .narn_transport import EYE

INSIDE = 0.985  # the beams stand this share of the way to the glass
LIGHT_EDGE_M = 0.40  # the longest edge a face keeps for the baked light
# The canopy hood's corners (authored frame): along its foot from the front pane's corner aft, and the same ones under the roof.
HOOD_FOOT = ((3.31, -0.231, 6.215), (5.19, -0.231, 8.90), (5.93, -0.231, 11.99))
HOOD_HEAD = ((1.60, 1.668, 10.77), (2.60, 1.668, 11.79), (2.79, 1.668, 13.26))
# From the eye: the roof's lip over the windows and the ceiling behind it, both from ahead to aft.
LIP = ((2.60, 0.90, -1.74), (2.90, 0.90, -1.33), (2.95, 0.90, 0.02), (3.00, 0.90, 0.62))
TOP_X, TOP_Y, TOP_Z = 2.30, 1.12, -0.80
DECK_Y = -1.90  # the lower deck; the pilot's stands at the fighter's floor
DAIS_X, DAIS_Z = 1.45, -1.75
# The consoles' inner edge along the windows, and the walls behind the windows: the wing wall's outer edge up the hood's aft end.
DESK = ((2.70, -1.22, -4.72), (4.28, -1.22, -2.62), (4.75, -1.22, 0.22))
WING = ((5.66, -0.90, -0.12), (4.02, 0.28, 0.58))
WALL_X, WALL_Z, BACK_Z = 3.00, 0.80, 2.75


def _hood(points: Sequence[Sequence[float]]) -> list[np.ndarray]:
    return [INSIDE * (np.array(p) - np.array(EYE)) for p in points]


def _windows(s: _Shell, style: Style) -> None:
    """The beams along the hood's creases, the green lattice on the ones beside the front pane, and the sill along its foot."""
    dark, edge, green = (style.material(f"cockpit_{c}") for c in ("dark", "edge", "lattice"))
    foot, head = _hood(HOOD_FOOT), _hood(HOOD_HEAD)
    # Each wide beam runs on into the ceiling; a rod ends in the beam or at the post it meets.
    for a, b, wide, deep, reach in ((foot[0], head[0], 0.24, 0.13, 1.11), (foot[1], head[1], 0.26, 0.13, 1.22), (foot[0], head[1], 0.09, 0.07, 1.0),
                                    (foot[1], head[2], 0.09, 0.07, 0.86)):
        b = a + reach * (b - a)
        face = beam(s, a, b, wide, deep, dark)
        long, half = float(np.linalg.norm(b - a)), 0.5 * wide
        for side in (-1.0, 1.0):  # a thin lit line along each side of the glass
            u = side * (half - 0.028)
            face.put([face.at(x, y, 0.003) for x, y in ((0.05, u), (long, u), (long, u + side * 0.010), (0.05, u + side * 0.010))], edge)
        if wide < 0.2:
            continue
        stops = np.linspace(0.25, long - 0.3, 14)
        for k, (u0, u1) in enumerate(zip(stops[:-1], stops[1:], strict=True)):
            v0, v1 = (-0.062, 0.062) if k % 2 == 0 else (0.062, -0.062)
            w = 0.022
            face.plate([(u0 - w, v0), (u0 + w, v0), (u1 + w, v1), (u1 - w, v1)], green, green, 0.0, 0.016, 0.004)
        for v in (-0.070, 0.070):
            face.box(stops[0], v - 0.008, stops[-1], v + 0.008, green, green, 0.0, 0.022, 0.004)


def _consoles(s: _Shell, style: Style) -> None:
    """The consoles along the foot of the windows: key rows, lamp banks and ribbed strips on black tops with brown-red edges."""
    wall_, dark = style.material("cockpit_wall"), style.material("cockpit_dark")
    foot = _hood(HOOD_FOOT)
    foot[2] = np.array(WING[0])
    desk = [np.array(p) for p in DESK]
    flip = np.array([-1.0, 1.0, 1.0])
    runs = [(desk[0] * flip, desk[0], foot[0], foot[0] * flip, False), (desk[0], desk[1], foot[1], foot[0], True), (desk[1], desk[2], foot[2], foot[1], True)]
    for a, b, c, d, twin in runs:
        put = s.both if twin else s.poly
        put([a, b, c, d], dark)
        put([a, b, np.array([b[0], DECK_Y, b[2]]), np.array([a[0], DECK_Y, a[2]])], wall_)
        top = _Panel(s, (a, b, c, d), twin)
        long = float(np.linalg.norm(b - a))
        top.box(0.0, 0.0, 1.0, 0.07, wall_, wall_, 0.0, 0.035, 0.015)
        top.box(0.0, 0.93, 1.0, 1.0, wall_, wall_, 0.0, 0.050, 0.020)
        front = _Panel(s, (np.array([a[0], DECK_Y + 0.10, a[2]]), np.array([b[0], DECK_Y + 0.10, b[2]]), b - [0.0, 0.10, 0.0], a - [0.0, 0.10, 0.0]), twin)
        for u in np.linspace(0.06, 0.94, max(4, round(long / 0.42))):  # ribs down the front
            front.box(u - 0.035 / long, 0.0, u + 0.035 / long, 1.0, dark, wall_, 0.0, 0.030, 0.012)
        if twin:
            for u0, u1, kind in ((0.06, 0.26, "green"), (0.30, 0.50, "white"), (0.74, 0.94, "green")):
                _lamp_bank(top, u0, 0.52, u1, 0.86, f"cockpit_{kind}", style)
            _keys(top, 0.06, 0.14, 0.50, 0.44, 9, style)
            _ribbed(top, 0.55, 0.70, 0.18, 0.82, 0.3, style)
            _keys(top, 0.74, 0.14, 0.94, 0.44, 4, style)
        else:
            for k in range(6):
                _lamp_bank(top, 0.05 + 0.155 * k, 0.20, 0.17 + 0.155 * k, 0.82, "cockpit_white" if k % 2 else "cockpit_green", style)


def _lamp_triangle(panel: _Panel, places: Sequence[tuple[float, float]], lamps: Sequence[tuple[float, float]], style: Style, size: float = 0.030) -> None:
    """A red three-cornered panel in a black bezel with a row of small lamps on it."""
    dark, plate = style.material("cockpit_dark"), style.material("cockpit_plate")
    panel.bezel(places, 0.022, 0.030, dark)
    panel.plate(places, plate, plate, 0.001, 0.004, 0.0)
    for k, (u, v) in enumerate(lamps):
        panel.plate([(u - 0.6 * size, v), (u, v + size), (u + 0.6 * size, v), (u, v - size)], style.material("cockpit_green" if k % 3 == 2 else "cockpit_white"), dark, 0.004, 0.016, 0.004)


def _walls(s: _Shell, style: Style) -> None:
    """Behind the windows: the wing wall with its lamp panels, then the side wall with the show's wide ribbed strips."""
    red, dark = style.material("cockpit_wall"), style.material("cockpit_dark")
    low, high = (np.array(p) for p in WING)
    lip = np.array(LIP[-1])
    inner = [np.array([WALL_X, y, WALL_Z]) for y in (DECK_Y, low[1], high[1], lip[1])]
    s.both([np.array([low[0], DECK_Y, low[2]]), inner[0], inner[1], low], dark)
    s.both([low, inner[1], inner[2], high], dark)
    s.both([high, inner[2], inner[3], lip], dark)
    beam(s, low, high, 0.22, 0.12, dark)  # the post at the windows' aft end
    beam(s, high, lip, 0.18, 0.12, dark)
    face = _Panel(s, (inner[1], low, high, inner[2]), True)
    _lamp_triangle(face, ((0.10, 0.12), (0.62, 0.12), (0.10, 0.60)), [(0.18 + 0.09 * k, 0.24) for k in range(4)], style, 0.035)
    _lamp_triangle(face, ((0.72, 0.22), (0.78, 0.82), (0.20, 0.82)), [(0.44 + 0.10 * k, 0.70) for k in range(4)], style, 0.035)

    side = wall(s, (WALL_X, 0.0, WALL_Z), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0))
    deep = BACK_Z - WALL_Z
    side.put(side.outline([(0.0, DECK_Y), (deep, DECK_Y), (deep, lip[1]), (0.0, lip[1])]), dark)
    upright = wall(s, (WALL_X, 0.0, WALL_Z), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0))  # the strips run down the wall, widest at their foot
    for z0 in (0.16, 1.06):
        _ribbed(upright, -0.62, 0.92, z0, z0 + 0.66, 0.45, style)
    for z in (0.05, 0.94, 1.84):
        side.box(z - 0.045, DECK_Y, z + 0.045, lip[1], red, dark, 0.0, 0.10, 0.03)


def _roof(s: _Shell, style: Style) -> None:
    """The brow over the windows with its key rows and lamp banks, and the ceiling: black ribs across two long red strips."""
    red, dark = style.material("cockpit_wall"), style.material("cockpit_dark")
    lip = [np.array(p) for p in LIP]
    fore, aft = np.array([TOP_X, TOP_Y, TOP_Z]), np.array([TOP_X, TOP_Y, BACK_Z])
    flip = np.array([-1.0, 1.0, 1.0])
    s.poly([lip[0] * flip, lip[0], fore, fore * flip], dark)
    s.both([lip[0], lip[1], fore], dark)
    for a, b in ((lip[1], lip[2]), (lip[2], lip[3]), (lip[3], np.array([WALL_X, lip[3][1], BACK_Z]))):
        near, far = (np.array([TOP_X, TOP_Y, max(p[2], TOP_Z)]) for p in (a, b))
        s.both([a, b, far], dark)
        s.both([a, far, near], dark)
    s.poly([fore * flip, fore, aft, aft * flip], dark)
    for a, b in zip(lip[:-1], lip[1:], strict=True):
        beam(s, a, b, 0.12, 0.05, dark)
    beam(s, lip[0] * flip, lip[0], 0.12, 0.05, dark, mirrored=False)

    brow = _Panel(s, (lip[0] * [0.0, 1.0, 1.0], lip[0], fore, fore * [0.0, 1.0, 1.0]), True)
    _keys(brow, 0.05, 0.16, 0.24, 0.50, 6, style)
    _lamp_bank(brow, 0.29, 0.14, 0.42, 0.52, "cockpit_green", style)
    _lamp_bank(brow, 0.45, 0.14, 0.58, 0.52, "cockpit_white", style)
    _keys(brow, 0.80, 0.16, 0.95, 0.50, 4, style)
    top = wall(s, (0.0, TOP_Y, TOP_Z), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
    _ribbed(top, 0.16, 1.62, 0.98, 1.46, 0.35, style)
    _ribbed(top, 1.88, BACK_Z - TOP_Z - 0.10, 0.98, 1.46, 0.35, style)
    whole = wall(s, (0.0, TOP_Y, TOP_Z), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), False)
    for z in (0.06, 1.75):
        whole.box(z - 0.05, -TOP_X, z + 0.05, TOP_X, dark, dark, 0.0, 0.08, 0.02)
    for x in (0.55, 1.72):
        top.box(0.06, x - 0.03, BACK_Z - TOP_Z, x + 0.03, red, red, 0.0, 0.05, 0.015)


def _bulkhead(s: _Shell, style: Style) -> None:
    """The aft bulkhead: the show's red sign over a ribbed door, a green alcove and a lamp panel either side."""
    red, dark, sign, pale, green = (style.material(f"cockpit_{c}") for c in ("wall", "dark", "sign", "white", "green"))
    back, half = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False), wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    lip_y = LIP[-1][1]
    back.put(back.outline([(-WALL_X, DECK_Y), (WALL_X, DECK_Y), (WALL_X, lip_y), (TOP_X, TOP_Y), (-TOP_X, TOP_Y), (-WALL_X, lip_y)]), dark)
    # The sign, read from the pilot's side: three bars, a pale stroke, the angular marks.
    y0, y1 = 0.36, 0.92
    back.bezel([(-0.78, y0), (0.78, y0), (0.78, y1), (-0.78, y1)], 0.045, 0.06, dark)
    back.box(-0.78, y0, 0.78, y1, sign, sign, 0.001, 0.006, 0.0)
    back.box(-0.30, 0.655, 0.66, 0.70, pale, pale, 0.006, 0.012)
    for x0, b0, x1, b1 in ((0.59, 0.56, 0.68, 0.84), (0.46, 0.56, 0.55, 0.84), (0.33, 0.56, 0.42, 0.84), (-0.02, 0.55, 0.05, 0.86), (-0.02, 0.55, 0.20, 0.60),
                           (0.13, 0.55, 0.20, 0.76), (-0.45, 0.70, -0.13, 0.76), (-0.20, 0.52, -0.13, 0.76), (-0.45, 0.52, -0.38, 0.76), (-0.65, 0.52, -0.38, 0.57)):  # fmt: skip
        back.box(-x1, b0, -x0, b1, dark, dark, 0.006, 0.028)
    back.box(-0.68, 0.41, -0.60, 0.53, green, dark, 0.006, 0.018)
    # The door.
    back.plate([(-0.70, DECK_Y), (0.70, DECK_Y), (0.70, -0.10), (0.48, 0.22), (-0.48, 0.22), (-0.70, -0.10)], red, red, 0.0, 0.05, 0.02)
    for x in (-0.50, -0.25, 0.0, 0.25, 0.50):
        back.box(x - 0.05, DECK_Y, x + 0.05, 0.05, dark, dark, 0.05, 0.085, 0.015)
    half.box(0.76, -0.30, 0.82, 0.10, style.material("cockpit_strip"), dark, 0.002, 0.012)
    # The alcoves with their lit shelves, and ribs of the bulkhead beside them.
    x0, x1 = 1.18, 1.82
    half.bezel([(x0, -1.15), (x1, -1.15), (x1, 0.72), (x0, 0.72)], 0.05, 0.11, dark)
    half.box(x0, -1.15, x1, 0.72, style.material("cockpit_alcove"), dark, 0.001, 0.004, 0.0)
    for y in (-0.82, -0.46, -0.10, 0.26):
        half.box(x0 + 0.02, y, x1 - 0.02, y + 0.035, pale, dark, 0.004, 0.08)
    _lamp_bank(half, 2.12, 0.20, 2.72, 0.62, "cockpit_green", style)
    _keys(half, 2.12, -0.30, 2.72, 0.06, 5, style)
    for x in (1.00, 1.98, 2.86):
        half.box(x - 0.05, DECK_Y, x + 0.05, 0.88, red, dark, 0.0, 0.07, 0.02)


def _seat(s: _Shell, x: float, floor: float, z: float, style: Style) -> None:
    """A crew seat's tall back with its three slots, the top one lit; ``x`` 0 for the pilot's own."""
    red, dark = style.material("cockpit_wall"), style.material("cockpit_dark")
    panel = wall(s, (x, floor, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), x != 0.0)
    shape = ((-0.24, 0.35), (0.24, 0.35), (0.30, 0.80), (0.21, 1.12), (-0.21, 1.12), (-0.30, 0.80))
    panel.plate(shape, dark, dark, -0.14, 0.0, 0.0)
    panel.plate([(0.88 * u, 0.735 + 0.88 * (v - 0.735)) for u, v in shape], red, red, 0.0, 0.035, 0.020)
    for v, kind in ((1.00, "white"), (0.92, "dark"), (0.84, "dark")):
        panel.box(-0.09, v, 0.09, v + 0.04, style.material(f"cockpit_{kind}"), dark, 0.035, 0.042, 0.004)
    panel.box(-0.12, 0.0, 0.12, 0.40, dark, dark, -0.10, 0.0, 0.0)


def _decks(s: _Shell, style: Style) -> None:
    """The pilot's raised deck and the lower one round it, with lit strips along the step and dark plates across the floor."""
    red, dark, strip = (style.material(f"cockpit_{c}") for c in ("wall", "dark", "strip"))
    y, back = SPEC.floor_y - 0.004, BACK_Z
    s.poly([np.array([x, y, z]) for x, z in ((-DAIS_X, DAIS_Z), (DAIS_X, DAIS_Z), (DAIS_X, back), (-DAIS_X, back))], dark)
    s.poly([np.array([x, DECK_Y, z]) for x, z in ((-5.6, -5.6), (5.6, -5.6), (5.6, WALL_Z), (WALL_X, back), (-WALL_X, back), (-5.6, WALL_Z))], dark)
    ground = wall(s, (0.0, DECK_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    for x0, x1, z0, z1 in ((1.60, 2.90, -1.6, -0.5), (1.60, 2.90, -0.4, 0.7), (3.0, 4.4, -1.6, -0.5), (1.60, 2.90, 0.8, 2.6), (0.05, 1.3, -4.3, -2.0), (1.4, 2.6, -4.3, -2.9)):
        ground.box(x0, z0, x1, z1, red, dark, 0.0, 0.012, 0.010)
    lip = wall(s, (0.0, y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    lip.box(DAIS_X - 0.07, DAIS_Z, DAIS_X, back, strip, red, 0.0, 0.008, 0.004)


def interior(eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``."""
    s = _Shell()
    _windows(s, style)
    _consoles(s, style)
    _walls(s, style)
    _roof(s, style)
    _bulkhead(s, style)
    _decks(s, style)
    _console(s, SPEC, style)
    _dash(s, style)
    _sides(s, style)
    _seat(s, 2.05, DECK_Y, -3.55, style)
    _seat(s, 0.0, SPEC.floor_y, 0.62, style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


__all__ = ["HOOD_FOOT", "HOOD_HEAD", "LIGHT_EDGE_M", "interior", "screens"]

"""The Brezebel's bridge, seen only from the pilot's eye: an Earth freighter's bridge done the Centauri way. Tall six-sided windows in thick
beveled frames, gold-ringed shafts between them, a long console under them, teal seats, and purple walls with lit lattices.

The pilot looks out through the ship's own five windows, in the raked front of the fitting on its bow (``parts/brezebel_front.py``): the
bridge's front wall lies in the plane of the window recesses' floors, and each window stands inside its recess.

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

from collections.abc import Sequence
from functools import partial

import numpy as np

from ..core.geometry import Mesh, unit
from ..styles import Style
from . import brezebel_front as front
from . import centauri_cabin as cabin
from .centauri_cabin import _lattice
from .centauri_sentri_cockpit import _wall
from .cockpit import CockpitSpec, _console, _Shell, cockpit_screens

SPEC = CockpitSpec(floor_y=-1.30)
AHEAD_M = 0.79  # from the eye to the windows, level
EYE_Y = 2.68
EYE = (0.0, EYE_Y, front.front_z(EYE_Y) + front.RECESS_M + AHEAD_M)  # authored frame
FOOT_POINT_M, HEAD_POINT_M = 0.12, 0.20  # how tall a window's pointed foot and head are
FRAME_M = 0.055
LIGHT_EDGE_M = 0.25  # the longest edge a face keeps for the baked light: a bigger room than a fighter's
WALL_X, BACK_Z = 3.20, 2.60  # the side walls and the bulkhead
WALL_FOOT_Y, WALL_HEAD_Y, CEILING = -0.36, 0.96, (1.18, 0.05)  # the front wall, and where the ceiling levels off (y, z)
SHAFT_FOOT_Y = -0.10  # the shafts between the windows end here, over the dash
DESK_FORE_X, DESK_SIDE_X, DESK_Y, DESK_BACK_Z = 2.10, 2.45, -0.56, 1.50  # the console's inner edge: along the front, then the side


def _plane_z(y: float) -> float:
    """Where the front wall stands at a height."""
    return front.RAKE * y - AHEAD_M


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


def window_outline(index: int) -> list[tuple[float, float]]:
    """One window (0 the middle one, 1 and 2 to starboard) in its wall: x, and the height (y) from the eye."""
    x, half = index * front.WINDOW_PITCH, front.WINDOW_HALF
    y0, y1 = (y - EYE_Y for y in front.WINDOW_Y)
    return [(x, y0), (x + half, y0 + FOOT_POINT_M), (x + half, y1 - HEAD_POINT_M), (x, y1), (x - half, y1 - HEAD_POINT_M), (x - half, y0 + FOOT_POINT_M)]


def _grid_screen(panel, x0: float, y0: float, x1: float, y1: float, style: Style) -> None:
    """A dark screen in a gold frame, a lilac grid on it and an amber mark: the ship's course plot."""
    dark, gold, lilac, amber = (style.material(f"cockpit_{c}") for c in ("dark", "gold", "lilac", "amber"))
    panel.box(x0 - 0.03, y0 - 0.03, x1 + 0.03, y1 + 0.03, gold, gold, 0.0, 0.030, 0.012)
    panel.box(x0, y0, x1, y1, dark, dark, 0.030, 0.032, 0.0)
    for x in np.linspace(x0, x1, 8)[1:-1]:
        panel.box(x - 0.002, y0 + 0.01, x + 0.002, y1 - 0.01, lilac, lilac, 0.032, 0.034, 0.0)
    for y in np.linspace(y0, y1, 6)[1:-1]:
        panel.box(x0 + 0.01, y - 0.002, x1 - 0.01, y + 0.002, lilac, lilac, 0.032, 0.034, 0.0)
    panel.dome(x0 + 0.62 * (x1 - x0), y0 + 0.58 * (y1 - y0), 0.022, 0.022, 0.034, 0.042, amber, gold)


def _front(s: _Shell, style: Style) -> None:
    """The raked front wall: the five windows, the shafts between them, a course plot in each upper corner."""
    purple, gold, amber = (style.material(f"cockpit_{c}") for c in ("purple", "gold", "amber"))
    up = unit(np.array([0.0, 1.0, front.RAKE]))
    slant = 1.0 / up[1]  # a meter up is this far along the wall
    out = np.cross((1.0, 0.0, 0.0), up)
    low, high, pitch = WALL_FOOT_Y * slant, WALL_HEAD_Y * slant, front.WINDOW_PITCH
    middle, half = (_wall(s, (0.0, 0.0, _plane_z(0.0)), (1.0, 0.0, 0.0), up, twin) for twin in (False, True))
    for k in range(3):
        outline = [(x, slant * y) for x, y in window_outline(k)]
        cabin.window(half if k else middle, outline, ((k - 0.5) * pitch, low), ((k + 0.5) * pitch, high), FRAME_M, style)
    for k in (0, 1, 2):
        x = (k + 0.5) * pitch
        half.box(x - 0.125, low, x + 0.125, high, purple, gold, 0.0, 0.020, 0.008)
        at = [np.array([x, y, _plane_z(y)]) + 0.020 * out for y in (SHAFT_FOOT_Y, WALL_HEAD_Y)]
        cabin.pilaster(s, at[0], at[1], out, 0.060, 5, style)
        foot = SHAFT_FOOT_Y * slant
        half.box(x - 0.095, foot - 0.05, x + 0.095, foot + 0.012, gold, gold, 0.020, 0.095, 0.014)  # the shaft stands on this, clear of the dash
        half.plate([(x - 0.12, high), (x, high - 0.20), (x + 0.12, high)], gold, gold, 0.020, 0.095, 0.012)  # and wears a jeweled head
        half.dome(x, high - 0.065, 0.026, 0.026, 0.095, 0.112, amber, gold)
    half.put(half.outline([(2.5 * pitch, low), (WALL_X, low), (WALL_X, high), (2.5 * pitch, high)]), purple)
    _grid_screen(half, 2.5 * pitch + 0.17, 0.34, WALL_X - 0.12, 0.74, style)
    _lattice(half, 2.5 * pitch + 0.15, -0.20, WALL_X - 0.10, 0.24, 3, style)
    middle.box(-WALL_X, high - 0.022, WALL_X, high, gold, gold, 0.0, 0.028, 0.010)


def _room(s: _Shell, style: Style) -> None:
    """The side walls, the coffered ceiling, the floor with its carpet, and the bulkhead: the great fan between two doors."""
    purple, dark, gold, teal = (style.material(f"cockpit_{c}") for c in ("purple", "wall", "gold", "teal"))
    (top, level_z), floor = CEILING, SPEC.floor_y
    line = [(WALL_FOOT_Y, _plane_z(WALL_FOOT_Y)), (WALL_HEAD_Y, _plane_z(WALL_HEAD_Y)), (top, level_z), (top, BACK_Z), (floor, BACK_Z), (floor, _plane_z(WALL_FOOT_Y))]
    corner = [np.array([WALL_X, y, z]) for y, z in line]
    s.both([corner[0], corner[1], corner[2], corner[3], corner[4], corner[5]], purple)
    for k, material in ((1, purple), (2, dark), (4, style.material("cockpit_dark"))):
        a, b = corner[k], corner[k + 1]
        s.poly([a, b, b * [-1.0, 1.0, 1.0], a * [-1.0, 1.0, 1.0]], material)

    over = _wall(s, (0.0, top, level_z), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    over.normal = np.array([0.0, -1.0, 0.0])
    beside = _wall(s, (0.0, top, level_z), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), True)
    beside.normal = np.array([0.0, -1.0, 0.0])
    _lattice(over, -0.62, 0.14, 0.62, 1.60, 5, style)
    _lattice(beside, 1.10, 0.14, 2.34, 1.60, 5, style)
    for x in (0.84, 2.62):  # gold beams the length of the room
        beside.box(x, 0.0, x + 0.05, BACK_Z - level_z, gold, gold, 0.0, 0.045, 0.015)

    side = _wall(s, (WALL_X, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), True)
    for z0, z1 in ((-0.32, 0.38), (0.62, 1.32), (1.56, 2.26)):
        _lattice(side, z0, -0.12, z1, 0.78, 3, style)
    for z in (0.50, 1.44, 2.40):
        cabin.pilaster(s, (WALL_X, floor, z), (WALL_X, top, z), (-1.0, 0.0, 0.0), 0.055, 6, style)
    side.box(-0.80, -0.27, BACK_Z, -0.235, gold, gold, 0.0, 0.024, 0.010)

    back = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    back.normal = np.array([0.0, 0.0, -1.0])
    aft = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), True)
    aft.normal = np.array([0.0, 0.0, -1.0])
    back.put(back.outline([(-WALL_X, floor), (WALL_X, floor), (WALL_X, top), (-WALL_X, top)]), purple)
    cabin.fan(back, 0.0, 0.22, 0.78, style, 11)
    for x in (1.02, 2.98):
        cabin.pilaster(s, (x, floor, BACK_Z), (x, top, BACK_Z), (0.0, 0.0, -1.0), 0.060, 6, style)
    door = ((1.42, floor), (2.58, floor), (2.58, 0.40), (2.24, 0.84), (1.76, 0.84), (1.42, 0.40))
    aft.plate(door, gold, gold, 0.0, 0.040, 0.020)
    inside = [(2.0 + 0.90 * (x - 2.0), floor + 0.955 * (y - floor)) for x, y in door]
    aft.plate(inside, teal, teal, 0.040, 0.046, 0.004)
    aft.box(1.994, floor, 2.006, 0.76, gold, gold, 0.046, 0.052, 0.001)

    ground = _wall(s, (0.0, floor, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    ground.normal = np.array([0.0, 1.0, 0.0])
    ground.box(-0.80, -0.30, 0.80, BACK_Z, gold, gold, 0.0, 0.006, 0.003)
    ground.box(-0.76, -0.30, 0.76, BACK_Z, purple, purple, 0.006, 0.010, 0.003)


def _desks(s: _Shell, corner: np.ndarray, style: Style) -> None:
    """The long console: from the dash's shoulder (``corner``) out along the windows, then back along each side wall."""
    purple, dark, gold, teal = (style.material(f"cockpit_{c}") for c in ("purple", "wall", "gold", "teal"))
    foot_y, foot_z = WALL_FOOT_Y + 0.03, _plane_z(WALL_FOOT_Y + 0.03)
    cabin.sill(s, corner, (foot_y, foot_z), WALL_X, style)
    inner = [corner + np.array([0.0, -0.01, 0.0]), np.array([DESK_FORE_X, DESK_Y, -0.30]), np.array([DESK_SIDE_X, DESK_Y, 0.10]), np.array([DESK_SIDE_X, DESK_Y, DESK_BACK_Z])]
    outer = [np.array([corner[0] + 0.30, foot_y, foot_z]), np.array([WALL_X, foot_y, foot_z]), np.array([WALL_X, -0.30, 0.10]), np.array([WALL_X, -0.30, DESK_BACK_Z])]
    panels = []
    for a, b, c, d in zip(inner, inner[1:], outer[1:], outer, strict=False):
        s.both([a, b, c], purple)
        s.both([a, c, d], purple)
        s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
        along = unit(b - a)
        deep = unit((c - b) - along * float((c - b) @ along))
        panel = _wall(s, a, along, deep, True)
        long = float(np.linalg.norm(b - a))
        panel.box(0.0, 0.0, long, 0.024, gold, gold, 0.0, 0.014, 0.006)
        panels.append((panel, long, float((c - b) @ deep)))
    a, d = inner[-1], outer[-1]
    s.both([a, d, np.array([d[0], SPEC.floor_y, d[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)

    keys = partial(cabin.key_desk, style=style)
    ahead, long, _ = panels[0]
    keys(ahead, 0.10 * long, 0.05, 0.50 * long, 0.27, 6, 3)
    for k in range(6):  # a vent block between the keys
        x = (0.56 + 0.03 * k) * long
        ahead.box(x, 0.06, x + 0.014 * long, 0.26, gold, gold, 0.0, 0.016, 0.004)
    keys(ahead, 0.76 * long, 0.05, 0.97 * long, 0.27, 4, 3)
    beside, far, wide = panels[2]
    keys(beside, 0.06, 0.06, 0.56, 0.62 * wide, 5, 4)
    beside.box(0.64, 0.06, 1.34, 0.62 * wide, teal, teal, 0.0, 0.040, 0.030)  # a padded rest
    for x in (0.86, 1.10):
        beside.box(x, 0.11, x + 0.006, 0.55 * wide, gold, gold, 0.038, 0.042, 0.001)
    beside.box(0.06, 0.70 * wide, far - 0.06, 0.74 * wide, gold, gold, 0.0, 0.010, 0.004)


def interior(eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``."""
    s = _Shell()
    _front(s, style)
    _console(s, SPEC, style)
    corner = cabin.dash(s, SPEC, style)
    _room(s, style)
    _desks(s, corner, style)
    cabin.seat(s, 0.0, 0.0, 0.46, style)
    cabin.seat(s, 1.45, 0.0, 0.95, style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


__all__ = ["EYE", "LIGHT_EDGE_M", "SPEC", "interior", "screens", "window_outline"]

"""The Centauri shuttle's cabin, seen only from the pilot's eye, after the show's: deep purple walls, gold trim, a lit lattice overhead, teal
seats and a fan-shaped ornament behind them; the Starfury's screens and lamp row on a wide dash.

The pilot looks out through the canopy's own window: its sloping plane, its three panes and the bars between them are the hull's
(``parts/centauri_shuttle.py``), each pane framed from inside as a six-sided window like those of a Primus's bridge.

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from ..styles import Style
from . import centauri_cabin as cabin
from .centauri_cabin import _lattice
from .centauri_sentri_cockpit import _wall
from .cockpit import CockpitSpec, _console, _Shell, cockpit_screens

SPEC = CockpitSpec(floor_y=-1.25)
FOOT_IN, HEAD_IN = 0.62, 0.68  # a window's top and bottom edges as shares of its width: its sides come to a point half way up
FRAME_M = 0.055
WALL_X, BACK_Z = 1.46, 1.25  # the side walls and the bulkhead
CEILING = ((0.40, 0.06), (0.74, 0.80), (0.74, BACK_Z))  # the ceiling from the window's head aft: (y, z)
LEDGE_Y = -0.30  # the side consoles' outer edge along the wall
DESK_X, DESK_Y = 1.00, -0.54  # and their inner edge


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


def _windshield(s: _Shell, panes: Sequence[Sequence[float]], foot: np.ndarray, head: np.ndarray, style: Style) -> None:
    """The three windows in the canopy's sloping plane, ``panes`` their sides (x from, x to), ``foot`` and ``head`` that plane's edges (y, z)."""
    up = np.array([0.0, *(head - foot)])
    long = float(np.linalg.norm(up))
    wall = _wall(s, (0.0, *foot), (1.0, 0.0, 0.0), up / long, False)
    joints = [-WALL_X, *(0.5 * (a[1] + b[0]) for a, b in zip(panes, panes[1:], strict=False)), WALL_X]
    gold, amber = style.material("cockpit_gold"), style.material("cockpit_amber")
    for (x0, x1), left, right in zip(panes, joints, joints[1:], strict=False):
        middle, half = 0.5 * (x0 + x1), 0.5 * (x1 - x0)
        outline = [(middle + half * u, long * v) for u, v in ((-FOOT_IN, 0.02), (FOOT_IN, 0.02), (1.0, 0.5), (HEAD_IN, 0.98), (-HEAD_IN, 0.98), (-1.0, 0.5))]
        cabin.window(wall, outline, (left, -0.07), (right, long + 0.07), FRAME_M, style)
    for x in joints[1:-1]:  # a jeweled gold spandrel over and under each bar
        for y, tip in ((0.0, 0.20), (long, -0.20)):
            wall.plate([(x - 0.085, y), (x + 0.085, y), (x, y + tip)], gold, gold, 0.0, 0.014, 0.008)
            wall.dome(x, y + 0.33 * tip, 0.022, 0.022, 0.014, 0.028, amber, gold)


def _room(s: _Shell, foot: np.ndarray, head: np.ndarray, style: Style) -> None:
    """The walls, the ceiling with its lattice, the floor and the bulkhead with the fan between two lattices."""
    purple, dark, gold = (style.material(f"cockpit_{c}") for c in ("purple", "wall", "gold"))
    slope = unit(np.array([0.0, *(head - foot)]))[1:]
    low, high = foot - 0.07 * slope, head + 0.07 * slope
    line = [high, *(np.array(p) for p in CEILING)]
    for k, ((y0, z0), (y1, z1)) in enumerate(zip(line, line[1:], strict=False)):
        s.poly([np.array(p) for p in ((-WALL_X, y0, z0), (WALL_X, y0, z0), (WALL_X, y1, z1), (-WALL_X, y1, z1))], dark if k else purple)
    (y0, z0), (y1, z1) = CEILING[:2]
    way = np.array([0.0, y1 - y0, z1 - z0])
    long = float(np.linalg.norm(way))
    over = _wall(s, (0.0, y0, z0), (1.0, 0.0, 0.0), way / long, False)
    _lattice(over, -0.62, 0.07, 0.62, long - 0.06, 9, style)
    for x in (0.80, 1.18):  # gold ribs along the ceiling either side of it
        rib = _wall(s, (0.0, y0, z0), (1.0, 0.0, 0.0), way / long, True)
        rib.box(x, 0.0, x + 0.035, long, gold, gold, 0.0, 0.022, 0.008)
    wall = [np.array([WALL_X, *p]) for p in (low, high, *CEILING, (SPEC.floor_y, BACK_Z), (SPEC.floor_y, low[1]))]
    s.both([wall[0], wall[1], wall[2], wall[5], wall[6]], purple)
    s.both([wall[2], wall[3], wall[4], wall[5]], purple)
    side = _wall(s, (WALL_X, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), True)
    _lattice(side, -0.02, -0.20, 0.50, 0.30, 5, style)
    side.box(0.60, -0.28, 0.635, 0.60, gold, gold, 0.0, 0.022, 0.008)
    _lattice(side, 0.74, -0.20, 1.14, 0.56, 4, style)
    for y in (LEDGE_Y + 0.02,):
        side.box(-0.95, y, BACK_Z, y + 0.03, gold, gold, 0.0, 0.020, 0.008)
    back = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    back.put(back.outline([(-WALL_X, SPEC.floor_y), (WALL_X, SPEC.floor_y), (WALL_X, CEILING[2][0]), (-WALL_X, CEILING[2][0])]), purple)
    cabin.fan(back, 0.0, 0.18, 0.46, style)
    half = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), True)
    half.box(0.60, SPEC.floor_y, 0.635, CEILING[2][0], gold, gold, 0.0, 0.022, 0.008)
    _lattice(half, 0.74, -0.30, 1.34, 0.56, 6, style)
    s.poly([np.array([x, SPEC.floor_y, z]) for x, z in ((-WALL_X, -1.3), (WALL_X, -1.3), (WALL_X, BACK_Z), (-WALL_X, BACK_Z))], style.material("cockpit_dark"))


def _desks(s: _Shell, corner: np.ndarray, foot: np.ndarray, style: Style) -> None:
    """The sill between the dash and the windows, and the side consoles from the dash's shoulder (``corner``) back along the walls."""
    purple, dark, gold, teal = (style.material(f"cockpit_{c}") for c in ("purple", "wall", "gold", "teal"))
    y, z = foot + 0.02 * np.array([-1.0, -1.0])
    cabin.sill(s, corner, (y, z), WALL_X, style)
    fore, mid, aft = corner + np.array([0.0, -0.01, 0.0]), np.array([DESK_X, DESK_Y, -0.12]), np.array([DESK_X, DESK_Y, BACK_Z - 0.3])
    out = [np.array([WALL_X, y, z]), np.array([WALL_X, LEDGE_Y, -0.12]), np.array([WALL_X, LEDGE_Y, BACK_Z - 0.3])]
    desks = []
    for a, b, c, d in ((fore, mid, out[1], out[0]), (mid, aft, out[2], out[1])):
        s.both([a, b, c], purple)
        s.both([a, c, d], purple)
        s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
        along = unit(b - a)
        up = unit((c - b) - along * float((c - b) @ along))
        panel = _wall(s, a, along, up, True)
        long = float(np.linalg.norm(b - a))
        panel.box(0.0, 0.0, long, 0.022, gold, gold, 0.0, 0.012, 0.005)
        desks.append((panel, long, float((c - b) @ up)))
    s.both([aft, out[2], np.array([out[2][0], SPEC.floor_y, out[2][2]]), np.array([aft[0], SPEC.floor_y, aft[2]])], dark)
    (ahead, long, deep), (beside, far, wide) = desks
    cabin.key_desk(ahead, 0.40 * long, 0.05, 0.95 * long, 0.86 * deep, 6, 3, style)
    beside.box(0.06, 0.05, 0.62, 0.90 * wide, teal, teal, 0.0, 0.040, 0.030)  # a padded rest
    for x in (0.24, 0.42):
        beside.box(x, 0.10, x + 0.006, 0.82 * wide, gold, gold, 0.038, 0.042, 0.001)
    cabin.key_desk(beside, 0.70, 0.05, far - 0.05, 0.88 * wide, 4, 2, style)


def interior(eye: Sequence[float] | np.ndarray, panes: Sequence[Sequence[float]], foot: Sequence[float], head: Sequence[float], style: Style) -> Mesh:
    """The interior mesh at ``eye``. ``panes``, ``foot`` and ``head`` are the canopy window's: each pane's sides (x), and the (y, z) of its lower
    and its upper edge, all from the eye."""
    s = _Shell()
    foot, head = np.asarray(foot, dtype=float), np.asarray(head, dtype=float)
    _windshield(s, panes, foot, head, style)
    _console(s, SPEC, style)
    corner = cabin.dash(s, SPEC, style)
    _room(s, foot, head, style)
    _desks(s, corner, foot, style)
    cabin.seat(s, 0.0, 0.0, 0.42, style)
    cabin.seat(s, 0.72, 0.02, BACK_Z - 0.18, style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


__all__ = ["SPEC", "interior", "screens"]

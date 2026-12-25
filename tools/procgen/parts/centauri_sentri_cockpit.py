"""The Sentri's cockpit interior, seen only from the pilot's eye: the Starfury's screens and lamp row on a plum dash, and round them a cabin
in the show's Centauri manner: tall six-sided windows in thick beveled frames, purple walls with gold trim, gold lattices of lit lilac panes
and a teal seat.

No still shows a Sentri's cockpit, so the windows are the Primus's bridge windows brought down to one pilot: one ahead, one to either side,
one overhead. They reach lower than the pane the hull shows outside, from inside only: the game leaves the nose out of the cockpit view.
The screens stand where the Starfury's do on the picture (``parts/cockpit.py``), the uniform layout of every cockpit; ``screens`` gives them
for the hardpoints. ``lit`` bakes the cabin's light on it (``parts/cabin_light.py``).

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh, unit
from ..styles import Style
from . import narn_frazi_cockpit as shared
from .cockpit import CockpitSpec, _console, _on, _Shell, _wing_plane, cockpit_screens
from .narn_frazi_cockpit import _bezel, _inset, _Panel, _raised

SPEC = CockpitSpec(floor_y=-1.20)
WALL_M = 1.16  # the windows' walls stand this far from the eye, three of them round the pilot
MULLION_DEG = 28.5  # the front wall reaches this far to either side; a side wall is as wide
WALL_TOP_Y, CEILING_Y, CEILING_IN_M = 0.75, 0.94, 0.66  # the walls' top edge; the ceiling, and how far from the eye it starts
BACK_Z = 0.62  # the bulkhead behind the pilot
CONSOLE_IN_M, CONSOLE_Y = 0.90, -0.88  # the side consoles' inner edge: its distance and height
# The windows' outlines, (across, up) on their wall in meters: six corners, a point at the top and one at the bottom.
FRONT_WINDOW = ((0.0, -0.207), (0.45, -0.135), (0.45, 0.46), (0.0, 0.645), (-0.45, 0.46), (-0.45, -0.135))
SIDE_WINDOW = ((0.0, -0.50), (0.45, -0.39), (0.45, 0.46), (0.0, 0.645), (-0.45, 0.46), (-0.45, -0.39))
ROOF_WINDOW = ((0.0, -0.42), (0.24, -0.22), (0.24, 0.12), (0.0, 0.32), (-0.24, 0.12), (-0.24, -0.22))
FRONT_FOOT_Y, SIDE_FOOT_Y = -0.38, -0.67  # the walls' lower edges: the front one's hides behind the dash
FRAME_M = 0.085  # a window's frame from its opening to the gold line round it
GLOWING = ("pane", "lilac", "amber", "rim")  # what glows of itself, by its material's name without the prefix


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


def _wall(shell: _Shell, middle: Sequence[float], across: Sequence[float], up: Sequence[float], mirrored: bool) -> _Panel:
    """A flat wall whose places are given in meters from ``middle``."""
    m, u, v = (np.array(p, dtype=float) for p in (middle, across, up))
    return _Panel(shell, (m, m + u, m + u + v, m + v), mirrored)


def _around(yaw_deg: float, distance: float, y: float = 0.0) -> np.ndarray:
    """A point ``yaw_deg`` to starboard of the nose, that far from the eye across the deck."""
    a = math.radians(yaw_deg)
    return np.array([distance * math.sin(a), y, -distance * math.cos(a)])


CORNER = 1.0 / math.cos(math.radians(MULLION_DEG))  # how much farther a wall's corner is than its middle


def _rings(panel: _Panel, outline: np.ndarray, rings: Sequence[tuple[float, float, Material]]) -> None:
    """Sloped bands round an outline, from the outermost in: each ring's distance out from it, its height and the paint of the band inside."""
    lines = [(_inset(outline, panel.normal, -out) + high * panel.normal, paint) for out, high, paint in rings]
    for (low, paint), (top, _) in zip(lines, lines[1:], strict=False):
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            panel.put([low[i], low[j], top[j], top[i]], paint)


def _window(panel: _Panel, window: Sequence[tuple[float, float]], half: float, foot: float, top: float, style: Style) -> None:
    """A wall with a six-sided window in it: the wall round the hole, the thick beveled frame and the gold line round that."""
    wall, frame, bevel, gold = (style.material(f"cockpit_{c}") for c in ("purple", "frame", "bevel", "gold"))
    outline = panel.outline(window)
    hole = _inset(outline, panel.normal, -FRAME_M)
    low, up = panel.at(0.0, foot), panel.at(0.0, top)
    for side, (a, b) in ((1.0, (1, 2)), (-1.0, (5, 4))):
        foot_corner, top_corner = panel.at(side * half, foot), panel.at(side * half, top)
        panel.put([foot_corner, hole[a], hole[b], top_corner], wall)
        panel.put([low, hole[0], hole[a], foot_corner], wall)
        panel.put([up, hole[3], hole[b], top_corner], wall)
    _rings(panel, outline, ((FRAME_M + 0.002, 0.0, gold), (FRAME_M - 0.004, 0.014, gold), (FRAME_M - 0.016, 0.014, frame), (FRAME_M - 0.022, 0.040, frame),
                            (0.030, 0.040, bevel), (0.0, -0.012, bevel)))  # fmt: skip


def _windows(s: _Shell, style: Style) -> None:
    """The three walls with their windows, a gold bead down each corner between them, the cove above and the ceiling's window."""
    gold, purple, dark = style.material("cockpit_gold"), style.material("cockpit_purple"), style.material("cockpit_wall")
    half = WALL_M * math.tan(math.radians(MULLION_DEG))
    up = (0.0, 1.0, 0.0)
    front = _wall(s, (0.0, 0.0, -WALL_M), (1.0, 0.0, 0.0), up, False)
    side = _wall(s, _around(2.0 * MULLION_DEG, WALL_M), _around(2.0 * MULLION_DEG + 90.0, 1.0), up, True)
    _window(front, FRONT_WINDOW, half, FRONT_FOOT_Y, WALL_TOP_Y, style)
    _window(side, SIDE_WINDOW, half, SIDE_FOOT_Y, WALL_TOP_Y, style)
    for foot, yaw in ((FRONT_FOOT_Y - 0.3, MULLION_DEG), (SIDE_FOOT_Y, 3.0 * MULLION_DEG)):  # a half-round bead down each corner
        out, along = _around(yaw, 1.0), _around(yaw + 90.0, 1.0)
        middle = out * (WALL_M * CORNER - 0.004)
        turns = np.radians(np.linspace(-90.0, 90.0, 7))
        line = [middle + 0.020 * (math.sin(t) * along - math.cos(t) * out) for t in turns]
        for a, b in zip(line, line[1:], strict=False):
            s.both([a + [0.0, foot, 0.0], b + [0.0, foot, 0.0], b + [0.0, WALL_TOP_Y, 0.0], a + [0.0, WALL_TOP_Y, 0.0]], gold)
    # The cove from the walls' tops in to the ceiling, a gold molding along its foot.
    ends = [(yaw, _around(yaw, WALL_M * CORNER, WALL_TOP_Y), _around(yaw, CEILING_IN_M * CORNER, CEILING_Y)) for yaw in (-MULLION_DEG, MULLION_DEG, 3.0 * MULLION_DEG)]
    ends.append((0.0, np.array([ends[2][1][0], WALL_TOP_Y, BACK_Z]), np.array([ends[2][2][0], CEILING_Y, BACK_Z])))
    for k, ((_, a, a_in), (_, b, b_in)) in enumerate(zip(ends, ends[1:], strict=False)):
        put = s.poly if k == 0 else s.both
        put([a, b, b_in, a_in], purple)
        foot = np.array([0.0, -0.03, 0.0])
        a1, b1 = 0.985 * a, 0.985 * b
        a2, b2 = a1 + 0.12 * (a_in - a), b1 + 0.12 * (b_in - b)
        put([a + foot, b + foot, b1, a1], gold)
        put([a1, b1, b2, a2], gold)
    roof = _wall(s, (0.0, CEILING_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    inner = [np.array([p[0], p[2]]) for _, _, p in ends[1:]]
    hole = np.array([[p[0], p[2]] for p in _inset(roof.outline(ROOF_WINDOW), roof.normal, -FRAME_M)])
    for flip in (1.0, -1.0):  # the ceiling round its window
        for places in (((0.0, -CEILING_IN_M), tuple(inner[0]), tuple(hole[1]), tuple(hole[0])), (tuple(inner[0]), tuple(inner[1]), tuple(hole[2]), tuple(hole[1])),
                       (tuple(inner[1]), tuple(inner[2]), tuple(hole[2])), (tuple(inner[2]), (0.0, BACK_Z), tuple(hole[3]), tuple(hole[2]))):
            roof.put([roof.at(flip * x, z) for x, z in places], dark)
    outline = roof.outline(ROOF_WINDOW)
    frame, bevel = style.material("cockpit_frame"), style.material("cockpit_bevel")
    _rings(roof, outline, ((FRAME_M + 0.002, 0.0, gold), (FRAME_M - 0.004, 0.012, gold), (FRAME_M - 0.016, 0.012, frame), (FRAME_M - 0.022, 0.034, frame),
                           (0.026, 0.034, bevel), (0.0, -0.012, bevel)))  # fmt: skip


def _lattice(panel: _Panel, x0: float, y0: float, x1: float, y1: float, across: int, style: Style, lift: float = 0.0) -> None:
    """A gold lattice of lit six-sided panes in a gold frame, ``across`` panes to a row, alternate rows shifted by half a pane."""
    gold, pane, dark = (style.material(f"cockpit_{c}") for c in ("gold", "pane", "dark"))
    corners = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    panel.box(x0, y0, x1, y1, dark, dark, lift, lift + 0.002, 0.0)
    _bezel(panel.put, panel.outline(corners) + lift * panel.normal, panel.normal, 0.012, 0.020, gold)
    pitch = (x1 - x0) / across
    r = pitch / math.sqrt(3.0)
    rows = max(int((y1 - y0 - 0.5 * r) / (1.5 * r)), 1)
    start = 0.5 * (y0 + y1) - 0.75 * r * (rows - 1)
    for row in range(rows):
        odd = row % 2
        for k in range(-odd, across):  # an odd row starts and ends with half a pane
            x, y = x0 + (k + 0.5 + 0.5 * odd) * pitch, start + 1.5 * r * row
            corners = [(x + 0.97 * r * math.sin(math.radians(60.0 * i)), y + 0.97 * r * math.cos(math.radians(60.0 * i))) for i in range(6)]
            if x < x0 + 1e-6:
                corners = [(x0, corners[0][1]), *corners[1:3], (x0, corners[3][1])]
            elif x > x1 - 1e-6:
                corners = [(x1, corners[0][1]), (x1, corners[3][1]), *corners[4:6]]
            foot = panel.outline(corners) + lift * panel.normal
            opening = _inset(foot, panel.normal, 0.13 * r)
            _rings(panel, opening, ((0.13 * r, 0.002, gold), (0.09 * r, 0.010, gold), (0.03 * r, 0.010, gold), (0.0, 0.004, gold)))
            panel.put(opening + 0.004 * panel.normal, pane)


def _keys(panel: _Panel, x0: float, y0: float, x1: float, y1: float, count: int, style: Style) -> None:
    """A gold-rimmed dark plate with a row of lit lilac keys and one of amber lamps."""
    gold, dark = style.material("cockpit_gold"), style.material("cockpit_dark")
    panel.bezel([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.006, 0.010, gold)
    panel.box(x0, y0, x1, y1, dark, dark, 0.001, 0.003, 0.0)
    step, high = (x1 - x0) / count, y1 - y0
    for k in range(count):
        x = x0 + (k + 0.5) * step
        panel.box(x - 0.36 * step, y0 + 0.14 * high, x + 0.36 * step, y0 + 0.52 * high, style.material("cockpit_lilac"), dark, 0.003, 0.012, 0.004)
        panel.dome(x, y0 + 0.77 * high, 0.20 * step, 0.12 * high, 0.003, 0.012, style.material("cockpit_amber"), dark)


def _dash(s: _Shell, style: Style) -> None:
    """The dash behind the screens: plum, a gold edge along its top, and beside each side screen a shoulder with a small lit lattice."""
    dark, purple, gold = style.material("cockpit_wall"), style.material("cockpit_purple"), style.material("cockpit_gold")
    wing = _wing_plane(SPEC)
    normal = unit(wing[1])

    def on(x: float, y: float) -> np.ndarray:
        return _on(SPEC, x, y, wing)

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], SPEC.floor_y, p[2]])

    top = [on(x, y) for x, y in ((185.0, -176.0), (700.0, -196.0), (735.0, -300.0), (815.0, -340.0))]
    s.both([top[0], top[1], top[2], foot(top[2]), foot(top[0])], dark)
    s.both([top[2], top[3], foot(top[3]), foot(top[2])], purple)
    down = unit(np.cross(normal, top[3] - top[2]))
    down = -0.016 * down if down[1] > 0.0 else 0.016 * down
    _raised(s.both, np.array([top[2], top[3], top[3] + down, top[2] + down]), normal, 0.0, 0.010, 0.004, gold, gold)
    plate = np.array([on(x, y) for x, y in ((750.0, -372.0), (803.0, -398.0), (803.0, -530.0), (750.0, -530.0))])
    _bezel(s.both, plate, normal, 0.006, 0.010, gold)
    _raised(s.both, plate, normal, 0.001, 0.003, 0.0, style.material("cockpit_dark"), dark)
    for k, y in enumerate((-412.0, -445.0, -478.0, -511.0)):
        lamp = np.array([on(776.0 + 14.0 * math.sin(math.radians(60.0 * i)), y + 14.0 * math.cos(math.radians(60.0 * i))) for i in range(6)])
        _raised(s.both, lamp, normal, 0.003, 0.009, 0.002, style.material("cockpit_amber" if k == 2 else "cockpit_lilac"), gold)


def _sides(s: _Shell, style: Style) -> None:
    """The side consoles under the windows: purple tops with a padded teal rest, gold trim, keys and lamps; the plum wall under them."""
    purple, dark, gold, teal = (style.material(f"cockpit_{c}") for c in ("purple", "wall", "gold", "teal"))
    out = [_around(yaw, WALL_M * CORNER, SIDE_FOOT_Y) for yaw in (MULLION_DEG, 3.0 * MULLION_DEG)]
    inn = [_around(yaw, CONSOLE_IN_M * CORNER, CONSOLE_Y) for yaw in (MULLION_DEG, 3.0 * MULLION_DEG)]
    out.append(np.array([out[1][0], SIDE_FOOT_Y, BACK_Z]))
    inn.append(np.array([inn[1][0], CONSOLE_Y, BACK_Z]))
    panels = []
    for k in range(2):
        a, b = inn[k], inn[k + 1]
        s.both([a, b, out[k + 1], out[k]], purple)
        s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
        along = unit(b - a)
        up = unit((out[k] - a) - along * float((out[k] - a) @ along))
        panel = _wall(s, a, along, up, True)
        panels.append((panel, float(np.linalg.norm(b - a)), float((out[k] - a) @ up)))
        panel.box(0.0, 0.0, panels[-1][1], 0.022, gold, gold, 0.0, 0.012, 0.005)  # a gold lip along the inner edge
    (ahead, long, deep), (beside, far, wide) = panels
    _keys(ahead, 0.55 * long, 0.05, 0.93 * long, 0.62 * deep, 5, style)
    _lattice(beside, 0.06, 0.24 * wide, 0.30, 0.92 * wide, 4, style)
    beside.box(0.35, 0.05, far - 0.03, 0.88 * wide, teal, teal, 0.0, 0.040, 0.030)  # the padded rest
    for x in (0.46, 0.57):  # its seams
        beside.box(x, 0.10, x + 0.006, 0.80 * wide, style.material("cockpit_gold"), gold, 0.038, 0.042, 0.001)
    wall_from = _around(3.0 * MULLION_DEG, WALL_M * CORNER)
    aft = _wall(s, (wall_from[0], 0.0, wall_from[2]), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), True)
    run = BACK_Z - wall_from[2]
    aft.put(aft.outline([(0.0, SIDE_FOOT_Y), (run, SIDE_FOOT_Y), (run, WALL_TOP_Y), (0.0, WALL_TOP_Y)]), purple)
    _lattice(aft, 0.12, -0.46, run - 0.10, 0.52, 5, style)
    s.poly([np.array([x, SPEC.floor_y, z]) for x, z in ((-1.2, -1.3), (1.2, -1.3), (1.2, 0.7), (-1.2, 0.7))], style.material("cockpit_dark"))


def _aft(s: _Shell, style: Style) -> None:
    """Behind the pilot: the bulkhead, a tall lit lattice either side of the seat, and the seat's teal back with its gold edge."""
    purple, gold, teal = (style.material(f"cockpit_{c}") for c in ("purple", "gold", "teal"))
    edge = float(_around(3.0 * MULLION_DEG, WALL_M * CORNER)[0])
    back = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    ceiling = CEILING_IN_M * CORNER * math.sin(math.radians(3.0 * MULLION_DEG))
    back.put(back.outline([(-edge, SPEC.floor_y), (edge, SPEC.floor_y), (edge, WALL_TOP_Y), (ceiling, CEILING_Y), (-ceiling, CEILING_Y), (-edge, WALL_TOP_Y)]), purple)
    half = _wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), True)
    _lattice(half, 0.42, -0.50, 0.92, 0.55, 5, style)
    half.box(0.345, SPEC.floor_y, 0.375, CEILING_Y, gold, gold, 0.0, 0.022, 0.008)
    # The seat: a pointed teal back in a gold rim, three pads on it.
    seat = _wall(s, (0.0, 0.0, BACK_Z - 0.16), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    outline = ((-0.23, -0.95), (0.23, -0.95), (0.27, -0.42), (0.17, -0.10), (0.0, -0.03), (-0.17, -0.10), (-0.27, -0.42))
    shape = seat.outline(outline)
    _rings(seat, shape, ((0.0, -0.16, gold), (0.0, 0.0, gold), (-0.018, 0.010, gold), (-0.030, 0.004, gold)))
    seat.put(_inset(shape, seat.normal, 0.030) + 0.004 * seat.normal, teal)
    for places in (((-0.12, -0.22), (0.12, -0.22), (0.10, -0.12), (0.0, -0.08), (-0.10, -0.12)), ((-0.20, -0.50), (0.20, -0.50), (0.17, -0.25), (-0.17, -0.25)),
                   ((-0.19, -0.86), (0.19, -0.86), (0.20, -0.53), (-0.20, -0.53))):
        seat.plate(places, teal, teal, 0.004, 0.030, 0.022)


def interior(eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``: hard edges, no shared vertices."""
    s = _Shell()
    _windows(s, style)
    _console(s, SPEC, style)
    _dash(s, style)
    _sides(s, style)
    _aft(s, style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior cut fine enough to carry the light baked on it, and that light, the lattices' panes shining lilac on what is near."""
    return shared.lit(mesh, eye, GLOWING, "pane", (0.80, 0.62, 1.0))


__all__ = ["SPEC", "interior", "lit", "screens"]

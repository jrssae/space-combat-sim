"""The bridge the Earth civilian ships of 60 m and more share, seen only from the pilot's eye: two big windows split by a thick mauve-brown mullion,
hazard bands on the frame's top and on the dash's edge, a gray console with rows of pastel keys and a vent block, a grid screen in an upper corner.

Each ship gives its two windows as the pilot sees them (``Windows``), which must fall on its own hull's glass. The rest is the same on every ship.
Drawn round the eye in cabin meters and shrunk by the ship's scale to fit under its glass (``ea_cockpit_kit.py``).
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, replace

import numpy as np

from ..core.geometry import Mesh, unit
from ..core.portable_math import hypot
from . import ea_cockpit_kit as kit
from .cockpit import CockpitSpec, _Shell
from .ea_cockpit_kit import Place, face, paint, rect, wall
from .narn_frazi_cockpit import _inset, _Panel

SPEC = CockpitSpec(floor_y=-1.0)
FRONT = 1.15  # the front wall, ahead of the eye
WIDE, FOOT_Y, HEAD_Y, BACK_Z = 1.72, -0.75, 0.86, 1.70  # the cabin: half its width, the front wall's hidden foot, the ceiling, the bulkhead
LEAN = 0.30  # the side walls lean in by this much from the sill to the ceiling
SILL_Y = -0.36
EDGE_M = 0.12  # how fine the baked light is
CABIN_LAMP = (0.60, 0.55, 0.56)  # the game's lamp over the pilot
LAMPS = (((0.0, 0.66, 0.05), (0.78, 0.72, 0.72), 0.75), ((0.15, -0.12, -0.62), (0.85, 0.36, 0.28), 0.50), ((-0.9, 0.35, -0.55), (0.34, 0.36, 0.50), 0.70),
         ((0.0, 0.55, 1.15), (0.58, 0.48, 0.45), 0.85), ((0.0, 0.1, -1.0), (0.22, 0.24, 0.34), 1.0))  # fmt: skip


@dataclass(frozen=True)
class Windows:
    """The openings as the pilot sees them: places are offsets from straight ahead per meter forward, y up. ``main`` runs from its lower port
    corner to starboard and round, five corners; ``second`` has four. ``mullion`` is the middle of the post between them at the front wall's
    foot and head. ``grid`` is the grid screen's rectangle. ``mirrored``: everything on the front wall swaps sides."""

    main: tuple[Place, ...]
    second: tuple[Place, ...]
    mullion: tuple[float, float]
    grid: tuple[float, float, float, float]
    mirrored: bool = False


def _flipped(mesh: Mesh) -> Mesh:
    """A mesh in the mirror."""
    return replace(mesh, vertices=mesh.vertices * [-1.0, 1.0, 1.0], faces=mesh.faces[:, ::-1])


# --- the front wall ------------------------------------------------------------------------------------------------------------------
def _grid_screen(on: _Panel, x0: float, y0: float, x1: float, y1: float) -> None:
    """A dark screen with a bowed grid and a tilted ring round a small cross."""
    dark, grid, pink = paint("dark"), paint("grid"), paint("pink")
    on.bezel(rect(x0, y0, x1, y1), 0.022, 0.030, paint("plum"))
    face(on, rect(x0, y0, x1, y1), dark, 0.002)
    w, h = x1 - x0, y1 - y0

    def bowed(u: float, v: float) -> Place:
        return x0 + w * (u + 0.10 * (0.5 - u) * (1.0 - (2.0 * v - 1.0) ** 2)), y0 + h * (v - 0.10 * (1.0 - (2.0 * u - 1.0) ** 2))

    steps, thin = np.linspace(0.06, 0.94, 7), 0.0016
    for k in np.linspace(0.08, 0.92, 9):
        for a, b in zip(steps, steps[1:], strict=False):
            p, q = bowed(k, a), bowed(k, b)
            face(on, ((p[0] - thin, p[1]), (p[0] + thin, p[1]), (q[0] + thin, q[1]), (q[0] - thin, q[1])), grid, 0.003)
    for k in np.linspace(0.16, 0.94, 6):
        for a, b in zip(steps, steps[1:], strict=False):
            p, q = bowed(a, k), bowed(b, k)
            face(on, ((p[0], p[1] - thin), (q[0], q[1] - thin), (q[0], q[1] + thin), (p[0], p[1] + thin)), grid, 0.003)
    turn = np.linspace(0.0, 2.0 * np.pi, 25)
    ring = [np.array([x0 + w * (0.56 + k * 0.13 * np.cos(turn) + 0.02 * np.sin(turn)), y0 + h * (0.44 + k * 0.15 * np.sin(turn))]).T for k in (1.0, 0.82)]
    for i in range(len(turn) - 1):
        face(on, (tuple(ring[0][i]), tuple(ring[0][i + 1]), tuple(ring[1][i + 1]), tuple(ring[1][i])), pink, 0.005)
    x, y = x0 + 0.56 * w, y0 + 0.44 * h
    face(on, rect(x - 0.016, y - 0.0015, x + 0.016, y + 0.0015), paint("white"), 0.005)
    face(on, rect(x - 0.0015, y - 0.016, x + 0.0015, y + 0.016), paint("white"), 0.005)


def _front(s: _Shell, windows: Windows) -> None:
    """The front wall: the two openings in thick stepped frames, the mullion between them, the hazard bands over them, the grid screen."""
    mauve, plum, dark, grey, trim, charcoal = (paint(c) for c in ("mauve", "plum", "dark", "grey", "trim", "charcoal"))
    front = wall(s, (0.0, 0.0, -FRONT), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    front.normal = np.array([0.0, 0.0, 1.0])
    main, second = (np.array(p) * FRONT for p in (windows.main, windows.second))
    foot, head = (x * FRONT for x in windows.mullion)
    left = -WIDE
    cells = (((left, FOOT_Y), (foot, FOOT_Y), (head, HEAD_Y), (float(main[3][0]), HEAD_Y), (left, HEAD_Y)),
             ((foot, FOOT_Y), (WIDE, FOOT_Y), (WIDE, HEAD_Y), (head, HEAD_Y)))  # fmt: skip
    steps = ((0.066, 0.0, plum), (0.054, 0.045, mauve), (0.020, 0.045, plum), (0.010, 0.012, dark), (0.0, -0.030, dark))
    for places, cell in zip((main, second), cells, strict=True):
        hole = front.outline([tuple(p) for p in places])
        kit.wall_round(front, front.outline(cell), _inset(hole, front.normal, -0.066), plum)
        kit.rings(front, hole, steps)
    # The mullion's ridge, slotted along its length.
    a, b = np.array([foot, FOOT_Y]), np.array([head, HEAD_Y])
    low, high = (a + (y - FOOT_Y) / (HEAD_Y - FOOT_Y) * (b - a) for y in (float(main[1][1]) - 0.05, float(main[2][1]) + 0.05))
    kit.beam(front, tuple(low), tuple(high), 0.070, 0.085, mauve, plum, 0.018)
    ridge, along = kit.lifted(front, 0.085), (high - low) / float(np.linalg.norm(high - low))
    across = np.array([along[1], -along[0]])
    for t in np.arange(0.12, float(np.linalg.norm(high - low)) - 0.08, 0.115):
        p = low + t * along
        face(ridge, [tuple(p + u * across + v * along) for u, v in ((-0.008, -0.016), (0.008, -0.016), (0.008, 0.016), (-0.008, 0.016))], dark, 0.001)
    # The pale sill line under both, and the hazard bands: lumps on the frame's top and along the sill.
    for places in (main, second):
        (x0, y0), (x1, y1) = places[0], places[1]
        kit.beam(front, (float(x0), float(y0) - 0.026), (float(x1), float(y1) - 0.026), 0.014, 0.052, trim, grey, 0.004)
    top = float(main[2][1])
    for x0, x1, count in ((float(main[3][0]) + 0.02, float(main[3][0]) + 0.36, 4), (float(main[2][0]) - 0.24, float(main[2][0]) - 0.10, 2)):
        front.box(x0 - 0.012, top + 0.050, x1 + 0.012, top + 0.180, plum, plum, 0.0, 0.050, 0.020)
        kit.hazard(kit.lifted(front, 0.050), x0, top + 0.062, x1, top + 0.168, count, 0.014)
    face(front, rect(left, top + 0.205, WIDE, top + 0.215), dark, 0.002)
    second_top = float(second[2][1])
    kit.hazard(kit.lifted(front, 0.045), float(second[3][0]) + 0.02, second_top + 0.016, float(second[3][0]) + 0.13, second_top + 0.062, 2, 0.010)
    x0, y0, x1, y1 = (v * FRONT for v in windows.grid)
    front.box(x0 - 0.05, y0 - 0.045, x1 + 0.05, y1 + 0.045, mauve, plum, 0.0, 0.050, 0.020)
    _grid_screen(kit.lifted(front, 0.050), x0, y0, x1, y1)
    if x1 < 0.0:  # a broad wall beside the main window: a bank of keys and a vent under the grid screen
        front.box(x0 - 0.03, -0.20, x1 + 0.03, y0 - 0.10, charcoal, dark, 0.0, 0.030, 0.012)
        on = kit.lifted(front, 0.030)
        kit.keys(on, x0, -0.02, x1, y0 - 0.13, 10, ("oopp-o-mmm", "mmmm-m-l-l", "ll-lll-oop", "pp-mm--mmo"))
        kit.vent(on, x0, -0.17, x1, -0.06, 4, grey)


# --- the dash --------------------------------------------------------------------------------------------------------------------------
def _dash(s: _Shell, bands_y: float) -> None:
    """The dash: a gray console round the three screens with pastel keys, a vent block and a pair of black pipes, and hazard bands on its
    upper edge, up to the windows' sill at ``bands_y``."""
    grey, slate, dark, trim, plum, mauve, charcoal = (paint(c) for c in ("grey", "slate", "dark", "trim", "plum", "mauve", "charcoal"))
    kit.console(s, SPEC, True, "slate")
    kit.radar_block(s, SPEC, True, mauve, 0.022, 0.10)
    board = kit.dash_panel(s, SPEC)
    places = ((150.0, -176.0), (700.0, -190.0), (1040.0, -196.0), (1040.0, -640.0), (150.0, -640.0))
    face(board, places, grey)
    middle = _Panel(s, [board.at(x, y) for x, y in ((-150.0, -640.0), (150.0, -640.0), (150.0, -176.0), (-150.0, -176.0))], False)
    face(middle, rect(0.0, 0.0, 1.0, 1.0), grey)
    edge = [board.at(x, y) for x, y in places[:3]]
    edge = [edge[0] * [0.0, 1.0, 1.0], *edge]
    back = [np.array([p[0], bands_y * FRONT - 0.045, -FRONT + 0.002]) for p in edge]
    for a, b, c, d in zip(edge, edge[1:], back[1:], back, strict=False):
        s.both([a, b, c, d], plum)
    for x0, x1, count in ((250.0, 362.0, 5), (520.0, 590.0, 3), (735.0, 900.0, 7)):  # clear of the screens' upper edge
        board.box(x0 - 4.0, -175.0, x1 + 4.0, -150.0, plum, plum, 0.0, 0.022, 0.006)
        kit.hazard(kit.lifted(board, 0.022), x0, -172.5, x1, -152.5, count, 0.010)
    # Outboard: keys in two colors a bank, and the pipes slanting past them.
    kit.keys(board, 742.0, -300.0, 872.0, -226.0, 5, ("ooppo", "mmmmm"), 0.004, 0.012)
    kit.keys(board, 742.0, -470.0, 798.0, -330.0, 2, ("ll", "ll", "l-", "ll", "-l"), 0.004, 0.012)
    kit.keys(board, 826.0, -470.0, 930.0, -424.0, 4, ("oppo", "mm-m"), 0.004, 0.012)
    board.box(822.0, -406.0, 934.0, -322.0, trim, grey, 0.0, 0.050, 0.010)
    kit.vent(kit.lifted(board, 0.050), 828.0, -400.0, 928.0, -328.0, 6, trim)
    for x in (892.0, 914.0):
        kit.beam(board, (x, -312.0), (x + 62.0, -214.0), 13.0, 0.022, charcoal, dark, 0.007)
    kit.keys(board, 224.0, -480.0, 245.0, -214.0, 1, ("m", "m", "o", "-", "l", "l", "p", "m", "-", "o"), 0.004, 0.008)
    kit.beam(board, (228.0, -508.0), (1040.0, -508.0), 9.0, 0.014, plum, dark, 0.004)
    foot = [board.at(x, -640.0) for x in (0.0, 1040.0)]
    s.both([foot[0], foot[1], foot[1] + [0.0, -0.4, 0.02], foot[0] + [0.0, -0.4, 0.02]], dark)


# --- beside and behind -------------------------------------------------------------------------------------------------------------------
def _sides(s: _Shell) -> None:
    """The leaning side walls with their panels, and under them a console along each side."""
    grey, slate, dark, plum, mauve, charcoal, trim, metal = (paint(c) for c in ("grey", "slate", "dark", "plum", "mauve", "charcoal", "trim", "metal"))
    lean = unit(np.array([-LEAN, HEAD_Y - SILL_Y, 0.0]))
    long = float(hypot(LEAN, HEAD_Y - SILL_Y))
    side = wall(s, (WIDE, SILL_Y, 0.0), (0.0, 0.0, 1.0), lean)
    side.normal = unit(np.array([-(HEAD_Y - SILL_Y), -LEAN, 0.0]))
    face(side, rect(-FRONT, 0.0, BACK_Z, long), plum)
    for z in (-0.86, 0.12, 1.10):  # the ribs
        kit.beam(side, (z, 0.0), (z, long), 0.10, 0.050, mauve, plum, 0.015)
        kit.bolts(side, [(z, y) for y in (0.12, 0.46, 0.80, 1.12)], 0.012, 0.050, metal)
    side.box(-0.78, 0.16, 0.02, 0.98, slate, dark, 0.0, 0.030, 0.012)
    on = kit.lifted(side, 0.030)
    kit.readout(on, -0.72, 0.56, -0.28, 0.92, 2)
    kit.keys(on, -0.72, 0.22, -0.28, 0.48, 6, ("oopp-o", "mmmm-m", "ll-lll"))
    kit.vent(on, -0.20, 0.22, -0.03, 0.92, 9, metal)
    side.box(0.22, 0.16, 1.02, 0.98, slate, dark, 0.0, 0.030, 0.012)
    kit.readout(on, 0.28, 0.56, 0.60, 0.92, 0)
    kit.readout(on, 0.66, 0.56, 0.96, 0.92, 1)
    kit.keys(on, 0.28, 0.22, 0.96, 0.48, 9, ("mm-mmoo-p", "l-llmmm-m", "pp-ooll-m"))
    kit.hazard(side, 1.20, 0.10, 1.60, 0.20, 7)
    kit.lamp(side, 1.26, 0.60, 1.54, 0.74, "red")
    inn = WIDE - 0.46
    top = wall(s, (inn, SILL_Y - 0.10, 0.0), (0.0, 0.0, 1.0), (0.46, 0.10, 0.0))
    top.normal = unit(np.array([-0.10, 0.46, 0.0]))
    face(top, rect(-FRONT, 0.0, BACK_Z, 1.0), grey)
    kit.hazard(top, -0.70, 0.0, 0.50, 0.09, 12, 0.014)
    kit.keys(top, -0.62, 0.24, -0.30, 0.52, 5, ("ooooo", "mmmmm"))
    kit.keys(top, -0.62, 0.62, -0.42, 0.88, 3, ("lll", "l-l"))
    kit.vent(top, -0.18, 0.26, 0.10, 0.84, 6, trim)
    kit.keys(top, 0.22, 0.24, 0.60, 0.80, 6, ("mm-mmo", "pp-oom", "llll-l"))
    top.box(0.76, 0.20, 1.40, 0.86, charcoal, dark, 0.0, 0.030, 0.014)
    down = wall(s, (inn, SILL_Y - 0.10, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    face(down, rect(-FRONT, 0.0, BACK_Z, 0.60), charcoal)
    for z in (-0.72, -0.12, 0.48, 1.08):
        down.box(z, 0.12, z + 0.52, 0.44, slate, dark, 0.0, 0.016, 0.008)
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    deck.normal = np.array([0.0, 1.0, 0.0])
    face(deck, rect(0.0, -FRONT, inn, BACK_Z), dark)
    for x0, x1 in ((0.04, 0.60), (0.64, 1.20)):
        for z in np.arange(-0.70, BACK_Z - 0.4, 0.46):
            deck.box(x0, float(z), x1, float(z) + 0.42, charcoal, dark, 0.0, 0.012, 0.006)


def _over_and_aft(s: _Shell) -> None:
    """The ceiling with its beams, pipes and lamps, the bulkhead with its door between two crew stations, and the seats."""
    grey, slate, dark, plum, mauve, metal, trim, charcoal = (paint(c) for c in ("grey", "slate", "dark", "plum", "mauve", "metal", "trim", "charcoal"))
    over = wall(s, (0.0, HEAD_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    crown = WIDE - LEAN
    face(over, rect(0.0, -FRONT, crown, BACK_Z), plum)
    for z in (-0.62, 0.12, 0.86):
        over.box(-0.02, z - 0.06, crown, z + 0.06, mauve, plum, 0.0, 0.055, 0.018)  # past the middle: no notch between the two halves
    for x in (0.60, 0.70, 1.22):
        kit.beam(over, (x, -FRONT), (x, BACK_Z), 0.055, 0.085, metal, dark, 0.015, 0.050)
    kit.lamp(over, 0.0, -0.36, 0.42, -0.14)
    kit.lamp(over, 0.0, 0.38, 0.42, 0.60)
    kit.keys(over, 0.80, -0.42, 1.12, -0.10, 5, ("mm-om", "l-lpp", "ooo-m"))
    kit.vent(over, 0.80, 0.28, 1.12, 0.70, 7, metal)
    back = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.normal = np.array([0.0, 0.0, -1.0])
    face(back, ((0.0, SPEC.floor_y), (WIDE, SPEC.floor_y), (WIDE, SILL_Y), (crown, HEAD_Y), (0.0, HEAD_Y)), plum)
    whole = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    whole.normal = back.normal
    door = [(-0.40, SPEC.floor_y), (0.40, SPEC.floor_y), (0.40, 0.38), (0.26, 0.54), (-0.26, 0.54), (-0.40, 0.38)]
    kit.rings(whole, whole.outline(door), ((0.12, 0.0, plum), (0.10, 0.06, mauve), (0.03, 0.06, grey), (0.0, 0.005, dark)))
    face(whole, door, slate, 0.005)
    whole.box(-0.30, -0.10, 0.30, 0.32, charcoal, dark, 0.005, 0.022, 0.012)
    kit.hazard(whole, -0.32, 0.64, 0.32, 0.74, 8)
    back.box(0.62, -0.34, 1.36, 0.60, slate, dark, 0.0, 0.050, 0.020)
    on = kit.lifted(back, 0.050)
    kit.readout(on, 0.70, 0.16, 1.02, 0.52, 1)
    kit.readout(on, 1.08, 0.16, 1.30, 0.52, 2)
    kit.keys(on, 0.70, -0.10, 1.30, 0.08, 9, ("oo-mm-pll", "mmm-oo-pm"))
    kit.vent(on, 0.70, -0.28, 1.30, -0.16, 4, trim)
    kit.lamp(back, 0.80, 0.68, 1.16, 0.78)
    kit.seat(s, (0.0, 0.0, 0.40), 0.54, False)
    kit.seat(s, (0.98, -0.06, 1.05), 0.48, True)
    kit.stick(s, 0.46, -0.30, SPEC.floor_y, 0.44, True)


# --- the whole ---------------------------------------------------------------------------------------------------------------------------
def interior(windows: Windows) -> Mesh:
    """The bridge round the eye, in cabin meters."""
    front, rest = _Shell(), _Shell()
    _front(front, windows)
    _dash(rest, min(windows.main[0][1], windows.main[1][1]))
    _sides(rest)
    _over_and_aft(rest)
    return kit.joined((_flipped(front.mesh()) if windows.mirrored else front.mesh(), rest.mesh()))


def lit(windows: Windows, eye: Sequence[float] | np.ndarray, scale: float) -> tuple[Mesh, np.ndarray]:
    """The bridge where it stands in the hull, with its baked light."""
    side = np.array([-1.0 if windows.mirrored else 1.0, 1.0, 1.0])
    lamps = [(np.array(at) * side, color, reach) for at, color, reach in LAMPS]
    return kit.lit(interior(windows), eye, scale, lamps, 0.03, False, EDGE_M)


def cabin(windows: Windows, eye: np.ndarray, scale: float) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge for the asset's builder: its mesh, its light and its screens."""
    return *lit(windows, eye, scale), kit.screens(SPEC, eye, scale, True)


__all__ = ["CABIN_LAMP", "SPEC", "Windows", "cabin", "interior", "lit"]

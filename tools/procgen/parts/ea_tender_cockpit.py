"""The construction tender's cockpit interior, seen only from the pilot's eye, after the Starfury's: rust and gray beams with cables and clamps,
an octagonal radar between two screens, low sills, a hazard band on the dash's edge. The pilot sits in the glazed nose with glass on every side.

The beams run along the edges of the nose's own hexagons, so each covers the bar seen from outside: the front ring round one open pane, the
six ribs back from it, and the ring beside the pilot. Drawn round the eye in cabin meters and shrunk by ``SCALE`` to fit under the glass.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from . import ea_cockpit_kit as kit
from . import ea_construction_tender as hull
from .cockpit import CockpitSpec, _Shell
from .ea_cockpit_kit import face, paint, rect, wall
from .narn_frazi_cockpit import _Panel

EYE = hull.EYE  # in the craft's authored frame (50 m long)
BUILT = 0.16  # the built craft's size against the authored one (8 m of 50 m)
SCALE = 0.36  # the built hull's meters in a cabin meter
UNDER, BASE = 0.97, 0.92  # the beams lie this much nearer the eye than the hull's bars, and the bulkhead than the nose's base
SPEC = CockpitSpec(floor_y=-0.95)
INN_X, SILL_Y, GLASS_Y = 0.64, -0.60, -0.50  # the side consoles: their inner edge, its height, and where their top meets the glass
CABIN_LAMP = (0.66, 0.62, 0.58)  # the game's lamp over the pilot
LAMPS = (((0.0, 0.66, -0.24), (0.95, 0.90, 0.82), 0.80), ((0.0, 0.3, -1.2), (0.46, 0.50, 0.58), 1.3), ((1.7, 0.6, -0.1), (0.40, 0.42, 0.48), 1.0),
         ((0.0, -0.75, 0.05), (0.12, 0.07, 0.03), 0.8))  # over the pilot, the sky ahead and at the sides, a warm glow from below


def rings() -> np.ndarray:
    """The nose's three hexagons round the eye, starboard corners only: per ring the top corner, the waist and the bottom corner."""
    shapes = [hull.canopy_front(), *(hull.hexagon(shape, z) for z, shape in hull.NOSE)]
    out = []
    for ring in shapes:
        out.append(ring[[1, 0, 5]])
    under = np.array([*([UNDER] * (len(out) - 1)), BASE])
    return (np.array(out) - np.array(EYE)) * BUILT / SCALE * under[:, None, None]


def _beam(s: _Shell, a: np.ndarray, b: np.ndarray, width: float, high: float, dressed: bool = True) -> None:
    """A beam from corner to corner, its face to the pilot: rust plates over a dark core, with a gray strip, a cable and clamps along it."""
    rust, rustdark, grey, dark, metal = (paint(c) for c in ("rust", "rustdark", "grey", "dark", "metal"))
    along, middle = unit(b - a), 0.5 * (a + b)
    out = unit(-(middle - along * float(middle @ along)))
    panel = wall(s, a, along, unit(np.cross(along, out)))
    panel.normal = out
    long, h = float(np.linalg.norm(b - a)), 0.5 * width
    panel.box(0.0, -h, long, h, rust, rustdark, -0.02, high, 0.014)
    if not dressed:
        return
    top = kit.lifted(panel, high)
    top.box(0.05, -0.30 * width, long - 0.05, 0.02 * width, grey, dark, 0.0, 0.008, 0.004)
    kit.beam(top, (0.04, 0.28 * width), (long - 0.04, 0.28 * width), 0.020, 0.020, dark, dark, 0.006)
    for x in np.arange(0.11, long - 0.06, 0.17):
        top.box(float(x) - 0.013, 0.12 * width, float(x) + 0.013, 0.46 * width, metal, dark, 0.0, 0.028, 0.004)
        kit.bolts(top, [(float(x) + 0.08, -0.14 * width)], 0.009, 0.008, grey)


def _frame(s: _Shell) -> None:
    """The beams on the hexagons' edges, and a bolted plate over every joint."""
    front, near, back = rings()
    middle = [ring[0] * [0.0, 1.0, 1.0] for ring in (front, near)]
    low = [ring[2] * [0.0, 1.0, 1.0] for ring in (front, near)]
    for ring, top, bottom, width in ((front, middle[0], low[0], 0.090), (near, middle[1], low[1], 0.115)):
        for a, b in ((top, ring[0]), (ring[0], ring[1]), (ring[1], ring[2]), (bottom, ring[2])):
            _beam(s, a, b, width, 0.035, a is not bottom)
    for k in range(3):
        _beam(s, front[k], near[k], 0.085, 0.040)
        _beam(s, near[k], back[k], 0.110, 0.045, k < 2)
    for a, b in ((back[0] * [0.0, 1.0, 1.0], back[0]), (back[0], back[1]), (back[1], back[2])):
        _beam(s, a, b, 0.120, 0.045, False)
    for ring, size in ((front, 0.066), (near, 0.090)):
        for corner in ring:
            out = unit(-corner)
            across = unit(np.cross([0.0, 1.0, 0.0], out))
            plate = wall(s, corner, across, np.cross(out, across))
            plate.normal = out
            turn = np.linspace(0.0, 2.0 * np.pi, 8, endpoint=False) + np.pi / 8.0
            plate.plate([(size * np.cos(t), size * np.sin(t)) for t in turn], paint("grey"), paint("dark"), -0.02, 0.055, 0.012)
            kit.bolts(plate, [(0.60 * size * np.cos(t), 0.60 * size * np.sin(t)) for t in turn[::2]], 0.010, 0.055, paint("metal"))


def _dash(s: _Shell) -> None:
    """The dash: metal behind the screens, the radar in its octagonal housing, key columns beside it, the hazard band under the screens."""
    grey, slate, dark, rust = (paint(c) for c in ("grey", "slate", "dark", "rust"))
    kit.console(s, SPEC, False, "metal")
    kit.radar_block(s, SPEC, False, rust, 0.024, 0.10)
    board = kit.dash_panel(s, SPEC)
    top = ((150.0, -176.0), (700.0, -190.0), (985.0, -210.0))
    face(board, (*top, (985.0, -640.0), (150.0, -640.0)), slate)
    middle = _Panel(s, [board.at(x, y) for x, y in ((-150.0, -640.0), (150.0, -640.0), (150.0, -176.0), (-150.0, -176.0))], False)
    face(middle, rect(0.0, 0.0, 1.0, 1.0), slate)
    edge = [board.at(x, y) for x, y in top]
    for a, b, deep_a, deep_b in zip(edge, edge[1:], (0.22, 0.07), (0.07, 0.01), strict=False):
        s.both([a, b, b + [0.0, 0.01, -deep_b], a + [0.0, 0.01, -deep_a]], dark)
    kit.beam(board, (238.0, -181.0), (985.0, -203.0), 12.0, 0.016, rust, dark, 0.004)
    kit.keys(board, 224.0, -480.0, 246.0, -212.0, 1, ("a", "g", "g", "-", "a", "r", "g", "g", "-", "a"), 0.004, 0.008)
    kit.hazard(board, 228.0, -540.0, 985.0, -512.0, 20)
    # Outboard, up to the beam: a gray plate with a bar readout and switches.
    board.box(728.0, -494.0, 864.0, -222.0, grey, dark, 0.0, 0.016, 0.006)
    on = kit.lifted(board, 0.016)
    kit.readout(on, 742.0, -350.0, 850.0, -240.0, 0)
    kit.keys(on, 742.0, -476.0, 832.0, -372.0, 3, ("ag-", "g-a", "-gg"), 0.004, 0.008)
    foot = [board.at(x, -640.0) for x in (0.0, 985.0)]
    s.both([foot[0], foot[1], foot[1] + [-0.12, -0.36, 0.05], foot[0] + [0.0, -0.36, 0.05]], dark)


def _glass_x(z: float, y: float) -> float:
    """How far out the lower side pane stands at ``z`` and height ``y``."""
    front, near, back = rings()
    a, b = (front, near) if z < near[0][2] else (near, back)
    t = (z - a[0][2]) / (b[0][2] - a[0][2])
    waist, foot = a[1] + t * (b[1] - a[1]), a[2] + t * (b[2] - a[2])
    return float(waist[0] + (waist[1] - y) / (waist[1] - foot[1]) * (foot[0] - waist[0]))


def _sills(s: _Shell) -> None:
    """Low consoles either side, out to the glass, the deck and the two sticks that work the arms."""
    grey, slate, dark, rust, charcoal, metal = (paint(c) for c in ("grey", "slate", "dark", "rust", "charcoal", "metal"))
    z0, z1 = -0.62, float(rings()[2][0][2])
    outer = [np.array([_glass_x(z, GLASS_Y), GLASS_Y, z]) for z in (z0, z1)]
    inner = [np.array([INN_X, SILL_Y, z]) for z in (z0, z1)]
    s.both([inner[0], outer[0], outer[1], inner[1]], slate)
    top = wall(s, inner[0] * [1.0, 1.0, 0.0], (0.0, 0.0, 1.0), (0.42, 0.42 * (GLASS_Y - SILL_Y) / (outer[0][0] - INN_X), 0.0))
    top.normal = np.array([0.0, 1.0, 0.0])
    kit.hazard(top, z0, 0.0, z1, 0.09, 14, 0.012)
    for a, b in ((-0.50, -0.14), (-0.06, 0.40)):
        top.box(a, 0.16, b, 0.98, grey, dark, 0.030, 0.050, 0.010)
    on = kit.lifted(top, 0.050)
    kit.keys(on, -0.46, 0.24, -0.18, 0.62, 5, ("gg-ag", "a-ggr", "ggg-a"))
    kit.readout(on, -0.46, 0.70, -0.18, 0.92, 1)
    for z in (0.02, 0.12, 0.22, 0.32):
        on.box(z - 0.030, 0.26, z + 0.030, 0.80, dark, dark, 0.0, 0.006, 0.002)
        on.box(z - 0.016, 0.40, z + 0.016, 0.52, rust, metal, 0.006, 0.075, 0.006)
    down = wall(s, (INN_X, SILL_Y, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    face(down, rect(z0, 0.0, z1, 0.36), charcoal)
    for z in (-0.52, -0.02):
        down.box(z, 0.07, z + 0.42, 0.28, slate, dark, 0.0, 0.014, 0.008)
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    deck.normal = np.array([0.0, 1.0, 0.0])
    face(deck, rect(0.0, -0.75, INN_X, z1), dark)
    for x0, x1 in ((0.02, 0.29), (0.33, 0.60)):
        for z in (-0.62, -0.24, 0.14):
            deck.box(x0, z, x1, z + 0.34, charcoal, dark, 0.0, 0.012, 0.006)
    kit.stick(s, 0.44, -0.30, SPEC.floor_y, 0.44, True)


def _aft(s: _Shell) -> None:
    """The bulkhead that fills the nose's base behind the seat: a hatch between two lockers, pipes over it, a hazard strip and a red lamp."""
    grey, slate, dark, metal, rust, rustdark, trim, charcoal = (
        paint(c) for c in ("grey", "slate", "dark", "metal", "rust", "rustdark", "trim", "charcoal"))
    base = rings()[2]
    z = float(base[0][2])
    back = wall(s, (0.0, 0.0, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.normal = np.array([0.0, 0.0, -1.0])
    face(back, ((0.0, base[2][1]), *((p[0], p[1]) for p in base[::-1]), (0.0, base[0][1])), charcoal)
    whole = wall(s, (0.0, 0.0, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    whole.normal = back.normal
    hatch = [(-0.44, -0.95), (0.44, -0.95), (0.44, 0.44), (0.26, 0.62), (-0.26, 0.62), (-0.44, 0.44)]
    kit.rings(whole, whole.outline(hatch), ((0.13, 0.0, rustdark), (0.11, 0.06, rust), (0.03, 0.06, grey), (0.0, 0.005, dark)))
    face(whole, hatch, slate, 0.005)
    whole.box(-0.34, 0.06, 0.34, 0.42, charcoal, dark, 0.005, 0.022, 0.012)
    kit.hazard(whole, -0.36, 0.74, 0.36, 0.83, 9)
    kit.lamp(whole, -0.10, 0.90, 0.10, 0.98, "red")
    back.box(0.68, -0.40, 1.52, 0.66, slate, dark, 0.0, 0.050, 0.020)
    on = kit.lifted(back, 0.050)
    kit.readout(on, 0.76, 0.30, 1.08, 0.58, 2)
    kit.keys(on, 1.16, 0.30, 1.44, 0.58, 5, ("ga-gg", "gg-ag", "-ggag"))
    kit.vent(on, 0.76, -0.32, 1.08, 0.18, 8, metal)
    kit.lamp(on, 1.16, 0.02, 1.44, 0.16)
    kit.bolts(on, [(x, y) for x in (0.72, 1.48) for y in (-0.36, 0.62)], 0.012, 0.0, trim)
    for k, x in enumerate((0.64, 0.74, 0.84)):  # pipes down to the lockers
        kit.beam(back, (x, 0.66), (x, 1.40), 0.055, 0.050, (metal, rust, metal)[k], dark, 0.016)
        back.box(x - 0.04, 1.0, x + 0.04, 1.05, trim, dark, 0.050, 0.062, 0.004)
    kit.seat(s, (0.0, 0.0, 0.36), 0.50)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    s = _Shell()
    for part in (_frame, _dash, _sills, _aft):
        part(s)
    return s.mesh()


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior where it stands in the hull, with its baked light."""
    return kit.lit(interior(), eye, SCALE, LAMPS)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens for the hardpoints."""
    return kit.screens(SPEC, eye, SCALE, False)


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin for the asset's builder: its mesh, its light and its screens."""
    return *lit(eye), screens(eye)


__all__ = ["BUILT", "CABIN_LAMP", "EYE", "SCALE", "SPEC", "cabin", "interior", "lit", "rings", "screens"]

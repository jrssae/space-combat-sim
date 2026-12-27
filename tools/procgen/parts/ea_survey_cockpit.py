"""The survey shuttle's cockpit interior, seen only from the pilot's eye: slate beams behind the brow's frame, the kit's dash with its radar and
two screens, side consoles for the survey gear, and a bulkhead with a hatch. Drawn round the eye in cabin meters."""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from . import ea_cockpit_kit as kit
from . import ea_survey_shuttle as hull
from .cockpit import CockpitSpec, _Shell
from .ea_cockpit_kit import face, paint, rect, wall

EYE = hull.EYE
SCALE = 2.0  # the hull's meters in a cabin meter: the brow is wide, so the cabin is drawn at half size
UNDER = 0.96  # the beams lie this much nearer the eye than the hull's glass
AFT_Z = 0.55  # the bulkhead behind the seat
SPEC = CockpitSpec(floor_y=-0.95)
CABIN_LAMP = (0.60, 0.66, 0.66)
LAMPS = (((0.0, 0.8, -0.2), (0.90, 0.92, 0.86), 0.9), ((0.0, 0.5, -1.6), (0.46, 0.52, 0.58), 1.3), ((1.8, 0.6, 0.0), (0.40, 0.44, 0.48), 1.0))


def brow() -> np.ndarray:
    """The brow's front and after rings round the eye, starboard corners only: the waist, then the roof's edge."""
    rings = np.array([hull.hexagon(shape, z)[:2] for z, shape in hull.RINGS if z in hull.GLASS])
    return (rings - np.array(EYE)) / SCALE * UNDER


def _beam(s: _Shell, a: np.ndarray, b: np.ndarray, width: float) -> None:
    """A beam from corner to corner, its face to the pilot, with a gray strip and bolts."""
    along, middle = unit(b - a), 0.5 * (a + b)
    out = unit(-(middle - along * float(middle @ along)))
    panel = wall(s, a, along, unit(np.cross(along, out)))
    panel.normal = out
    long, h = float(np.linalg.norm(b - a)), 0.5 * width
    panel.box(0.0, -h, long, h, paint("slate"), paint("dark"), -0.02, 0.04, 0.014)
    kit.lifted(panel, 0.04).box(0.05, -0.3 * h, long - 0.05, 0.3 * h, paint("grey"), paint("dark"), 0.0, 0.008, 0.004)
    kit.bolts(panel, [(float(x), 0.65 * h) for x in np.arange(0.15, long - 0.1, 0.4)], 0.01, 0.04, paint("metal"))


def _frame(s: _Shell) -> None:
    front, back = brow()
    middle = [ring[1] * [0.0, 1.0, 1.0] for ring in (front, back)]
    for ring, top in zip((front, back), middle, strict=True):
        _beam(s, top, ring[1], 0.10)
        _beam(s, ring[1], ring[0], 0.10)
    for k in range(2):
        _beam(s, front[k], back[k], 0.12)


def _dash(s: _Shell) -> None:
    kit.console(s, SPEC, False, "metal")
    kit.radar_block(s, SPEC, False, paint("slate"), 0.024, 0.10)
    board = kit.dash_panel(s, SPEC)
    face(board, ((0.0, -176.0), (700.0, -190.0), (985.0, -210.0), (985.0, -640.0), (0.0, -640.0)), paint("charcoal"))
    kit.keys(board, 224.0, -480.0, 246.0, -212.0, 1, ("c", "g", "c", "-", "a", "g", "c", "-", "g", "a"), 0.004, 0.008)
    kit.readout(board, 742.0, -350.0, 850.0, -240.0, 0)


def _sides(s: _Shell) -> None:
    """A console either side with the gear's readouts, and the deck."""
    slate, dark, charcoal = (paint(c) for c in ("slate", "dark", "charcoal"))
    top = wall(s, (0.66, -0.58, 0.0), (0.0, 0.0, 1.0), (1.0, 0.12, 0.0))
    top.normal = np.array([-0.119, 0.993, 0.0])
    face(top, rect(-0.9, 0.0, AFT_Z, 1.05), slate)
    kit.readout(top, -0.55, 0.12, -0.15, 0.42, 1)
    kit.readout(top, -0.05, 0.12, 0.35, 0.42, 2)
    kit.keys(top, -0.55, 0.50, 0.35, 0.72, 9, ("gc-ag-cgg", "c-gg-acg-"))
    down = wall(s, (0.66, -0.58, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    down.normal = np.array([-1.0, 0.0, 0.0])
    face(down, rect(-0.9, 0.0, AFT_Z, 0.37), charcoal)
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    deck.normal = np.array([0.0, 1.0, 0.0])
    face(deck, rect(0.0, -0.9, 0.66, AFT_Z), dark)
    kit.stick(s, 0.44, -0.30, SPEC.floor_y, 0.44, True)


def _aft(s: _Shell) -> None:
    waist, roof = brow()[1] * [1.0, 1.0, 0.0]
    back = wall(s, (0.0, 0.0, AFT_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.normal = np.array([0.0, 0.0, -1.0])
    face(back, ((0.0, SPEC.floor_y), (waist[0], SPEC.floor_y), (waist[0], waist[1]), (roof[0], roof[1]), (0.0, roof[1])), paint("charcoal"))
    back.box(0.0, -0.95, 0.46, 0.62, paint("slate"), paint("dark"), 0.0, 0.05, 0.02)
    back.box(0.85, -0.4, 1.7, 0.5, paint("grey"), paint("dark"), 0.0, 0.05, 0.02)
    kit.vent(kit.lifted(back, 0.05), 0.95, -0.3, 1.6, 0.1, 8, paint("metal"))
    kit.lamp(kit.lifted(back, 0.05), 0.95, 0.22, 1.6, 0.36)
    kit.seat(s, (0.0, 0.0, 0.40), 0.50)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    s = _Shell()
    for part in (_frame, _dash, _sides, _aft):
        part(s)
    return s.mesh()


def cabin(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin for the asset's builder: its mesh, its light and its screens."""
    return *kit.lit(interior(), eye, SCALE, LAMPS), kit.screens(SPEC, eye, SCALE, False)

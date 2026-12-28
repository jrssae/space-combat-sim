"""The Frazi's cockpit interior, seen only from the pilot's eye: the canopy's own frame from inside, the Starfury's screens and lamp row on a
black dash, and the show's Narn cabin round them (black frame, brown-red walls, ribbed red light strips, red lamp panels, small green and
white lamps, a red sign behind the seat).

The frame is the hull's: each face of the source model's canopy that is not glass, drawn a little nearer the eye, so the pilot looks out
through the very windows the ship shows outside. The screens stand where the Starfury's do on the picture (``parts/cockpit.py``), the
uniform layout of every cockpit; ``screens`` gives them for the hardpoints.

Every plate, bezel, key and lamp stands off its panel, and ``light`` bakes the cabin's light on them (``parts/cabin_light.py``).

Frame: the eye's position plus Godot axes (-Z forward), meters; one side is drawn and mirrored.
"""

from __future__ import annotations

import math
from collections.abc import Callable, Sequence

import numpy as np

from ..core.geometry import Material, Mesh, unit
from ..styles import Style
from . import cabin_light
from . import narn_frazi_source as source
from .cockpit import CockpitSpec, _console, _on, _Shell, _wing_plane, cockpit_screens

SPEC = CockpitSpec(floor_y=-1.25)
FRAME_SCALE = 0.985  # the frame's faces are drawn this share of their distance from the eye
FRAME_AFT_Z = 0.98  # the cockpit's shell is drawn back to here
EDGE_IN_M, EDGE_OUT_M = 0.004, 0.013  # the lit line along each window's edge, this far onto the frame
# The canopy's bar beside the front pane: the pane's edge and the side window's, from the top down.
BAR_INNER = ((0.115, 0.30, -0.22), (0.26, -0.10, -0.91), (0.47, -0.71, -1.96))
BAR_OUTER = ((0.24, 0.32, -0.05), (0.43, -0.17, -0.83), (0.67, -0.76, -1.82))
# The corners of the faces that fill that bar, on the starboard side: they are left out, so space shows between its edges.
BAR_FILL = ((0.05, 0.45, 0.10), (0.12, 0.34, -0.26), (0.26, -0.06, -0.92), (0.47, -0.67, -1.98), (0.50, -0.78, -2.13), (0.50, -0.85, -2.13),
            (0.15, 0.43, -0.03), (0.24, 0.35, -0.07), (0.43, -0.13, -0.84), (0.67, -0.73, -1.83))  # fmt: skip
BAR_CORNER_M = 0.015  # how near a face's corner is to one of those
RAIL_M = 0.024  # the solid rail along each window's edge, under its lit line
# The side console: its edge under the window and its inner edge, from ahead to behind the pilot; two flat panels.
SILL = ((0.64, -0.75, -1.55), (1.055, -0.475, -0.50), (1.055, -0.475, 0.45))
CONSOLE_FOOT = ((0.44, -0.9191, -1.45), (0.66, -0.80, -0.45), (0.66, -0.80, 0.45))
BULKHEAD_Z = 0.60
BEVEL_M = 0.004  # the slope round a raised plate
FINE_M = 0.16  # the longest edge a face keeps, for the baked light
# What glows of itself, by its material's name without the prefix, and how much of the light round it falls off toward its edges.
GLOWING = ("strip", "rib", "plate", "sign", "green", "white", "cyan", "alcove", "rim")


def _inset(points: np.ndarray, normal: np.ndarray, distance: float) -> np.ndarray:
    """A flat convex outline drawn in by ``distance`` (out where it is negative), its corners mitered."""
    middle, out = points.mean(axis=0), np.empty_like(points)
    ahead = np.roll(points, -1, axis=0) - points
    ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
    inward = np.cross(normal, ahead)
    inward *= np.sign(np.einsum("ij,ij->i", inward, middle - points))[:, None]
    for i in range(len(points)):
        a, b = inward[i - 1], inward[i]
        out[i] = points[i] + distance * (a + b) / max(1.0 + float(a @ b), 0.3)
    return out


def _raised(put: Callable, points: np.ndarray, normal: np.ndarray, low: float, high: float, bevel: float, top: Material, side: Material) -> None:
    """A plate on an outline: from ``low`` up its sloped sides to its face at ``high``."""
    foot, face = points + low * normal, _inset(points, normal, bevel) + high * normal
    put(face, top)
    for i in range(len(points)):
        j = (i + 1) % len(points)
        put([foot[i], foot[j], face[j], face[i]], side)


def _bezel(put: Callable, points: np.ndarray, normal: np.ndarray, width: float, high: float, material: Material) -> None:
    """A raised frame round an outline, its inner wall going down to the panel inside."""
    rings = [_inset(points, normal, -width - BEVEL_M), _inset(points, normal, -width) + high * normal, points + high * normal, points + 0.001 * normal]
    for low, up in zip(rings, rings[1:], strict=False):
        for i in range(len(points)):
            j = (i + 1) % len(points)
            put([low[i], low[j], up[j], up[i]], material)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens, as ``cockpit.cockpit_screens`` gives them."""
    return cockpit_screens(SPEC, eye)


class _Panel:
    """A four-sided surface facing the eye that takes flat pieces by their place on it: ``u`` along it, ``v`` across it, both 0 to 1."""

    def __init__(self, shell: _Shell, corners: Sequence[Sequence[float]], mirrored: bool = True) -> None:
        self.shell, self.mirrored = shell, mirrored
        self.a, self.b, self.c, self.d = (np.array(p, dtype=float) for p in corners)  # (0,0), (1,0), (1,1), (0,1)
        normal = unit(np.cross(self.c - self.a, self.d - self.b))
        self.normal = normal if float(normal @ -(self.a + self.c)) > 0.0 else -normal

    def at(self, u: float, v: float, lift: float = 0.0) -> np.ndarray:
        return (1 - u) * (1 - v) * self.a + u * (1 - v) * self.b + u * v * self.c + (1 - u) * v * self.d + lift * self.normal

    def put(self, points: Sequence[np.ndarray] | np.ndarray, material: Material) -> None:
        if self.mirrored:
            self.shell.both(points, material)
        else:
            self.shell.poly(points, material)

    def outline(self, places: Sequence[tuple[float, float]]) -> np.ndarray:
        return np.array([self.at(u, v) for u, v in places])

    def plate(self, places: Sequence[tuple[float, float]], top: Material, side: Material, low: float, high: float, bevel: float = BEVEL_M) -> None:
        _raised(self.put, self.outline(places), self.normal, low, high, bevel, top, side)

    def box(self, u0: float, v0: float, u1: float, v1: float, top: Material, side: Material, low: float, high: float, bevel: float = BEVEL_M) -> None:
        self.plate([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], top, side, low, high, bevel)

    def bezel(self, places: Sequence[tuple[float, float]], width: float, high: float, material: Material) -> None:
        _bezel(self.put, self.outline(places), self.normal, width, high, material)

    def dome(self, u: float, v: float, ru: float, rv: float, low: float, high: float, material: Material, collar: Material) -> None:
        """An oval lamp or key: a dark collar and a rounded cap."""
        turn = np.linspace(0.0, 2.0 * math.pi, 14, endpoint=False)
        ring = [np.array([self.at(u + k * ru * math.cos(a), v + k * rv * math.sin(a), low + h * (high - low)) for a in turn])
                for k, h in ((1.18, 0.0), (1.0, 0.25), (0.86, 0.75), (0.5, 1.0))]
        for k, (a, b) in enumerate(zip(ring, ring[1:], strict=False)):
            for i in range(len(turn)):
                j = (i + 1) % len(turn)
                self.put([a[i], a[j], b[j], b[i]], collar if k == 0 else material)
        self.put(ring[-1], material)


# --- the canopy from inside ----------------------------------------------------------------------------------------------------------
def _fills_a_bar(tri: np.ndarray) -> bool:
    """Whether a face of the canopy's shell, seen from the eye, lies between the edges of a bar beside the front pane."""
    corners = tri * [1.0 if tri[:, 0].sum() > 0.0 else -1.0, 1.0, 1.0]
    return bool((np.linalg.norm(corners[:, None] - np.array(BAR_FILL), axis=2).min(axis=1) < BAR_CORNER_M).all())


def _frame(s: _Shell, eye: np.ndarray, style: Style) -> None:
    """The canopy's and the cabin's shell from inside but for the filling of the bars beside the front pane, and along the windows' edges a
    rail with a thin lit line on it."""
    dark, edge = style.material("cockpit_dark"), style.material("cockpit_edge")
    pieces = {name: soup[..., :3] - eye for name, soup in source.drawn() if name in ("cockpit", "glass")}
    for tri in pieces["cockpit"]:
        if not _fills_a_bar(tri) and tri[:, 2].min() < FRAME_AFT_Z and np.linalg.norm(np.cross(tri[1] - tri[0], tri[2] - tri[0])) > 1e-6:
            s.poly(FRAME_SCALE * tri, dark)
    glass = pieces["glass"]
    uses: dict[tuple, list[tuple[np.ndarray, np.ndarray, np.ndarray]]] = {}
    for tri in glass:
        for k in range(3):
            a, b, c = tri[k], tri[(k + 1) % 3], tri[(k + 2) % 3]
            uses.setdefault(tuple(sorted((tuple(np.round(a, 3)), tuple(np.round(b, 3))))), []).append((a, b, c))
    for owners in uses.values():
        a, b, c = owners[0]
        along = b - a
        if len(owners) > 1 or float(np.linalg.norm(along)) < 0.03:
            continue
        out = unit(np.cross(np.cross(along, c - a), along))
        out = -out if float(out @ (c - a)) > 0.0 else out
        for scale, near, far, paint in ((0.975, 0.0, RAIL_M, dark), (0.97, EDGE_IN_M, EDGE_OUT_M, edge)):
            s.poly([scale * (p + d * out) for p, d in ((a, near), (b, near), (b, far), (a, far))], paint)


def _bars(s: _Shell, style: Style) -> None:
    """The green lattice of the bar either side of the front pane, with nothing behind it."""
    green = style.material("cockpit_lattice")

    def rail(points: Sequence[Sequence[float]], t: float) -> np.ndarray:
        at = min(int(t * 2.0), 1)
        return 0.965 * ((1.0 - (2.0 * t - at)) * np.array(points[at]) + (2.0 * t - at) * np.array(points[at + 1]))

    def spot(t: float, across: float) -> np.ndarray:
        return (1.0 - across) * rail(BAR_INNER, t) + across * rail(BAR_OUTER, t)

    normal = unit(np.cross(spot(0.9, 0.5) - spot(0.6, 0.5), spot(0.75, 0.9) - spot(0.75, 0.1)))
    normal = -normal if float(normal @ spot(0.75, 0.5)) > 0.0 else normal
    stops = np.linspace(-0.12, 0.97, 11)  # from the roof, past the bar's upper end, to the dash
    for k, (t0, t1) in enumerate(zip(stops[:-1], stops[1:], strict=True)):
        x0, x1 = (0.22, 0.78) if k % 2 == 0 else (0.78, 0.22)
        w = 0.016
        _raised(s.both, np.array([spot(t0 - w, x0), spot(t0 + w, x0), spot(t1 + w, x1), spot(t1 - w, x1)]), normal, 0.0, 0.007, 0.002, green, green)
    for x in (0.2, 0.8):
        for t0, t1 in zip(stops[:-1], stops[1:], strict=True):
            _raised(s.both, np.array([spot(t0, x - 0.03), spot(t0, x + 0.03), spot(t1, x + 0.03), spot(t1, x - 0.03)]), normal, 0.0, 0.010, 0.002, green, green)


# --- the dash and the sides ----------------------------------------------------------------------------------------------------------
def _ribbed(panel: _Panel, u0: float, u1: float, v0: float, v1: float, taper: float, style: Style) -> None:
    """A light strip sunk in a black bezel, from its narrow end at ``u0`` to its wide end at ``u1``: red, with paler ribs standing along it."""
    dark, red, pale = style.material("cockpit_dark"), style.material("cockpit_strip"), style.material("cockpit_rib")
    mid, long = 0.5 * (v0 + v1), u1 - u0

    def across(u: float, share: float) -> float:
        wide = 1.0 - taper * (u1 - u) / (u1 - u0)
        return mid + (share - 0.5) * (v1 - v0) * wide

    def run(a: float, b: float, share0: float, share1: float) -> list[tuple[float, float]]:
        return [(a, across(a, share0)), (b, across(b, share0)), (b, across(b, share1)), (a, across(a, share1))]

    panel.bezel(run(u0, u1, 0.0, 1.0), 0.013, 0.020, dark)
    panel.plate(run(u0, u1, 0.0, 1.0), red, red, 0.001, 0.003, 0.0)
    for k in range(4):
        middle = (k + 1) / 5.0
        panel.plate(run(u0 + 0.03 * long, u1 - 0.27 * long, middle - 0.045, middle + 0.045), pale, red, 0.003, 0.009, 0.003)
        panel.plate(run(u1 - 0.24 * long, u1 - 0.02 * long, middle - 0.07, middle + 0.07), dark, dark, 0.003, 0.014, 0.003)


def _lamp_bank(panel: _Panel, u0: float, v0: float, u1: float, v1: float, head: str, style: Style) -> None:
    """A small panel of the show's cabin: in a black bezel a red plate with a lit header and a row of oval lamps under it."""
    red, dark = style.material("cockpit_plate"), style.material("cockpit_dark")
    lamps = [style.material(f"cockpit_{c}") for c in ("green", "white", "white", "cyan", "strip")]
    w, h = u1 - u0, v1 - v0
    panel.bezel([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], 0.007, 0.012, dark)
    panel.box(u0, v0, u1, v1, red, red, 0.001, 0.003, 0.0)
    panel.box(u0 + 0.06 * w, v0 + 0.1 * h, u1 - 0.06 * w, v0 + 0.36 * h, style.material(head), dark, 0.003, 0.009)
    panel.box(u0 + 0.06 * w, v0 + 0.42 * h, u1 - 0.06 * w, v1 - 0.08 * h, dark, dark, 0.003, 0.006)
    for k, lamp in enumerate(lamps):
        panel.dome(u0 + w * (0.17 + 0.165 * k), v0 + 0.67 * h, 0.055 * w, 0.2 * h, 0.006, 0.014, lamp, dark)


def _keys(panel: _Panel, u0: float, v0: float, u1: float, v1: float, count: int, style: Style) -> None:
    """In a black bezel a red plate with a row of pale round keys and one of green three-cornered ones."""
    red, dark = style.material("cockpit_plate"), style.material("cockpit_dark")
    panel.bezel([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], 0.008, 0.012, dark)
    panel.box(u0, v0, u1, v1, red, red, 0.001, 0.003, 0.0)
    w, h = u1 - u0, v1 - v0
    step = w / (count + 0.4)
    for k in range(count):
        u = u0 + step * (k + 0.7)
        panel.plate([(u - 0.27 * step, v0 + 0.16 * h), (u + 0.27 * step, v0 + 0.16 * h), (u, v0 + 0.44 * h)], style.material("cockpit_green"), dark, 0.003, 0.012, 0.003)
        panel.dome(u, v0 + 0.7 * h, 0.22 * step, 0.13 * h, 0.003, 0.013, style.material("cockpit_white"), dark)


def _dash(s: _Shell, style: Style) -> None:
    """The dash behind the screens, and beside each side screen a shoulder with a red three-cornered lamp panel."""
    dark, wall = style.material("cockpit_dark"), style.material("cockpit_wall")
    wing = _wing_plane(SPEC)

    def on(x: float, y: float) -> np.ndarray:
        return _on(SPEC, x, y, wing)

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], SPEC.floor_y, p[2]])

    top = [on(x, y) for x, y in ((185.0, -176.0), (700.0, -196.0), (735.0, -300.0), (975.0, -430.0))]
    s.both([top[0], top[1], top[2], foot(top[2]), foot(top[0])], dark)
    s.both([top[2], top[3], foot(top[3]), foot(top[2])], wall)
    normal = unit(wing[1])
    plate, pale = style.material("cockpit_plate"), style.material("cockpit_white")
    _raised(s.both, np.array([on(x, y) for x, y in ((728.0, -330.0), (900.0, -424.0), (900.0, -535.0), (728.0, -535.0))]), normal, 0.0, 0.006, BEVEL_M, dark, dark)
    for corners, lamps in ((((742.0, -350.0), (742.0, -440.0), (818.0, -392.0)), ((752.0, -378.0), (762.0, -392.0), (752.0, -406.0))),
                           (((742.0, -458.0), (742.0, -525.0), (880.0, -525.0), (880.0, -436.0), (828.0, -404.0)),
                            tuple((766.0 + 24.0 * k, -500.0) for k in range(5)))):
        outline = np.array([on(x, y) for x, y in corners]) + 0.006 * normal
        _bezel(s.both, outline, normal, 0.004, 0.009, dark)
        _raised(s.both, outline, normal, 0.001, 0.002, 0.0, plate, plate)
        for k, (x, y) in enumerate(lamps):
            size = 1.0 if len(lamps) == 3 else 1.8
            lamp = np.array([on(x + size * dx, y + size * dy) for dx, dy in ((-3.0, 0.0), (0.0, 5.5), (3.0, 0.0), (0.0, -5.5))])
            _raised(s.both, lamp + 0.006 * normal, normal, 0.002, 0.007, 0.0015, style.material("cockpit_green") if len(lamps) == 5 and k in (0, 3) else pale, dark)


def _sides(s: _Shell, style: Style) -> None:
    """The side consoles under the windows, brown-red, with the ribbed light strips, the lamp banks and the key rows on them."""
    wall, dark = style.material("cockpit_wall"), style.material("cockpit_dark")
    panels = [_Panel(s, (CONSOLE_FOOT[k], CONSOLE_FOOT[k + 1], SILL[k + 1], SILL[k])) for k in range(2)]
    for k, panel in enumerate(panels):
        panel.put(panel.outline([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]), wall)
        a, b = (np.array(CONSOLE_FOOT[i]) for i in (k, k + 1))
        s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
        # A rolled lip along the console's inner edge, and stiffening ribs down the wall under it.
        down = np.array([0.0, SPEC.floor_y - 0.5 * (a[1] + b[1]), 0.0])
        lip = unit(np.cross(b - a, down))
        lip = -lip if float(lip @ (a + b)) > 0.0 else lip
        _raised(s.both, np.array([a, b, b + 0.06 * down, a + 0.06 * down]), lip, 0.0, 0.016, 0.008, wall, wall)
        for share in np.linspace(0.12, 0.88, 5):
            top = a + share * (b - a) + 0.10 * down
            along = 0.018 * unit(b - a)
            _raised(s.both, np.array([top - along, top + along, top + along + 0.8 * down, top - along + 0.8 * down]), lip, 0.0, 0.014, 0.006, dark, dark)
    ahead, beside = panels
    # Plates of the wall between the instruments, a groove round each.
    for panel, places in ((ahead, ((0.03, 0.04, 0.70, 0.46), (0.03, 0.52, 0.70, 0.96))),
                          (beside, ((0.525, 0.04, 0.575, 0.96),))):
        for u0, v0, u1, v1 in places:
            panel.box(u0, v0, u1, v1, wall, wall, 0.0, 0.007, 0.005)
    _ribbed(ahead, 0.765, 0.965, 0.5, 0.92, 0.35, style)  # clear of the dash, which covers the front of this console
    _keys(ahead, 0.765, 0.1, 0.95, 0.4, 3, style)
    beside.box(0.03, 0.08, 0.5, 0.92, dark, dark, 0.0, 0.004)
    _lamp_bank(beside, 0.055, 0.55, 0.255, 0.86, "cockpit_green", style)
    _lamp_bank(beside, 0.285, 0.55, 0.475, 0.86, "cockpit_white", style)
    _keys(beside, 0.055, 0.14, 0.475, 0.46, 7, style)
    _ribbed(beside, 0.61, 0.955, 0.17, 0.83, 0.4, style)
    s.poly([np.array([x, SPEC.floor_y, z]) for x, z in ((-1.1, -1.6), (1.1, -1.6), (1.1, 0.7), (-1.1, 0.7))], dark)


def _aft(s: _Shell, style: Style) -> None:
    """Behind the pilot: the bulkhead with the show's red sign, the pale green alcoves beside it and the seat's head."""
    dark, wall, sign = style.material("cockpit_dark"), style.material("cockpit_wall"), style.material("cockpit_sign")
    z = BULKHEAD_Z
    back = _Panel(s, ((1.15, SPEC.floor_y, z), (-1.15, SPEC.floor_y, z), (-1.15, 0.46, z), (1.15, 0.46, z)), mirrored=False)
    wide, high = 2.3, 0.46 - SPEC.floor_y

    def box(x0: float, y0: float, x1: float, y1: float, material: Material, low: float, rise: float, side: Material = dark) -> None:
        u0, u1 = sorted(((1.15 - x0) / wide, (1.15 - x1) / wide))
        back.box(u0, (y0 - SPEC.floor_y) / high, u1, (y1 - SPEC.floor_y) / high, material, side, low, rise)

    def frame(x0: float, y0: float, x1: float, y1: float, width: float, rise: float) -> None:
        u0, u1 = sorted(((1.15 - x0) / wide, (1.15 - x1) / wide))
        v0, v1 = (y0 - SPEC.floor_y) / high, (y1 - SPEC.floor_y) / high
        back.bezel([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], width, rise, dark)

    back.put(back.outline([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]), dark)
    frame(-0.36, 0.06, 0.36, 0.34, 0.02, 0.03)
    box(-0.36, 0.06, 0.36, 0.34, sign, 0.001, 0.004, sign)
    for x in (0.32, 0.26, 0.20):  # three black bars, then the angular marks, with a pale stroke through them
        box(x - 0.04, 0.18, x, 0.30, dark, 0.004, 0.016)
    box(-0.30, 0.215, 0.14, 0.24, style.material("cockpit_white"), 0.004, 0.008)
    for x0, y0, x1, y1 in ((0.02, 0.17, 0.055, 0.31), (-0.05, 0.17, 0.055, 0.195), (-0.09, 0.17, -0.055, 0.27), (-0.21, 0.245, -0.055, 0.27), (-0.21, 0.15, -0.175, 0.27),
                           (-0.30, 0.15, -0.175, 0.175)):  # fmt: skip
        box(x0, y0, x1, y1, dark, 0.004, 0.016)
    box(0.28, 0.08, 0.32, 0.15, style.material("cockpit_green"), 0.004, 0.012)
    for sign_x in (1.0, -1.0):
        x0, x1 = sorted((sign_x * 0.50, sign_x * 0.72))
        frame(x0, -0.45, x1, 0.05, 0.018, 0.045)
        box(x0, -0.45, x1, 0.05, style.material("cockpit_alcove"), 0.001, 0.003, dark)
        for y in (-0.32, -0.19, -0.06):
            box(x0 + 0.01, y, x1 - 0.01, y + 0.014, style.material("cockpit_white"), 0.003, 0.03)
        for x in (0.415, 0.80, 0.88, 0.96):  # ribs of the bulkhead
            box(sign_x * x - 0.02, -0.95, sign_x * x + 0.02, 0.38, wall if x > 0.5 else dark, 0.0, 0.03, dark)
    # The seat's head: a wide back with three slots, the top one lit.
    near = z - 0.18
    outline = ((-0.20, -0.75), (0.20, -0.75), (0.24, -0.35), (0.17, -0.12), (-0.17, -0.12), (-0.24, -0.35))
    s.poly([np.array([x, y, near]) for x, y in outline], wall)
    for (x0, y0), (x1, y1) in zip(outline, (*outline[1:], outline[0]), strict=True):
        s.builder.poly(np.array([[x0, y0, near], [x1, y1, near], [x1, y1, z], [x0, y0, z]]), dark, np.array([x0 + x1, 0.5 * (y0 + y1) + 0.4, 0.0]))
    for y, material in ((-0.20, "cockpit_white"), (-0.27, "cockpit_dark"), (-0.34, "cockpit_dark")):
        s.poly([np.array([x, yy, near - 0.004]) for x, yy in ((-0.07, y), (0.07, y), (0.07, y + 0.035), (-0.07, y + 0.035))], style.material(material))


def interior(eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``: hard edges, no shared vertices."""
    origin, s = np.asarray(eye, dtype=float), _Shell()
    _frame(s, origin, style)
    _bars(s, style)
    _console(s, SPEC, style)
    _dash(s, style)
    _sides(s, style)
    _aft(s, style)
    return s.mesh().translated(origin)


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray, glowing: Sequence[str] = GLOWING, lamps: str = "strip",
        lamp_color: Sequence[float] = (1.0, 0.55, 0.45), edge_m: float = FINE_M) -> tuple[Mesh, np.ndarray]:
    """The interior cut fine enough (``edge_m``) to carry the light baked on it, and that light, an RGB share per vertex: grooves and the feet of raised
    plates dark; the lamp over the pilot, the sky through the panes and, in ``lamp_color``, the surfaces named ``lamps`` on the rest; what glows
    of itself (``glowing``) a little dimmer toward its edges and its foot."""
    origin = np.asarray(eye, dtype=float)
    coarse = mesh.translated(-origin)
    cut = cabin_light.fine(coarse, edge_m)
    at, face, back = cabin_light.corners(cut)
    names = np.array([m.name.rpartition("_")[2] for m in mesh.materials])
    kind = np.empty(len(at), dtype=names.dtype)
    kind[back[cut.faces.reshape(-1)]] = np.repeat(names[cut.face_material], 3)
    tris = coarse.vertices[coarse.faces]
    # The cabin is a mirror image but for its sign, so the starboard half is lit and handed to port.
    half = np.where(at[:, :1] < 0.0, [-1.0, 1.0, 1.0], [1.0, 1.0, 1.0])
    _, first, twin = np.unique(np.round(np.hstack([at * half * 4e3, face * half * 50.0])), axis=0, return_index=True, return_inverse=True)
    open_to = cabin_light.open_share(at[first], face[first], tris)[twin.reshape(-1)]

    def facing(lamp: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        way = lamp - at
        far = np.linalg.norm(way, axis=1)
        return np.clip(np.einsum("ij,ij->i", way, face) / np.maximum(far, 1e-6), 0.0, 1.0), far

    lamp, lamp_far = facing(np.array([0.0, 0.45, 0.15]))
    window, window_far = facing(np.array([0.0, 0.25, -1.3]))
    share = open_to**1.6
    white = 0.05 + 0.85 * lamp / (1.0 + (lamp_far / 0.9) ** 2) + 0.35 * window / (1.0 + (window_far / 1.2) ** 2)
    out = (share * white)[:, None] * np.ones(3)
    strip = tris[names[coarse.face_material] == lamps]
    for middle, size in zip(strip.mean(axis=1), 0.5 * np.linalg.norm(np.cross(strip[:, 1] - strip[:, 0], strip[:, 2] - strip[:, 0]), axis=1), strict=True):
        if size > 1e-4:  # the strips' beds, not the slopes of their ribs
            spill, far = facing(middle)
            out += (share * (0.25 + 0.75 * spill) * 1.1 * size / (far**2 + 0.004))[:, None] * np.array(lamp_color)
    lit_itself = np.isin(kind, glowing)
    own = (0.30 + 0.70 * open_to**1.3) * (0.62 + 0.38 * facing(np.zeros(3))[0])  # a cap's far side, turned from the pilot, is dimmer
    out[lit_itself] = own[lit_itself, None]
    return cut.translated(origin), np.clip(np.round(out, 3), 0.0, 1.0)[back]


__all__ = ["SPEC", "interior", "lit", "screens"]

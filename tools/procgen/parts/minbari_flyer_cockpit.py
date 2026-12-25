"""The Flyer's cabin, seen only from the pilot's eye: the Nial's round window with its ring of glyphs, larger, in a cool slate-blue room of
slanted walls. Dark angular panels stand on the walls in steps with pale gray-blue tiles on them; black ribbed tubes run along the walls and
yellow bars beside them; a dark console either side holds keypads and an angled flame-orange screen; seats stand behind the pilot's.

After the show's cabin for shapes and colors; original geometry. The window's ring and its glyphs are the Nial's (``parts/nial_cockpit.py``).

Frame: the eye's position plus Godot axes (-Z forward), meters; the room is drawn on one side and mirrored.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh
from ..styles import Style
from ..styles.ea_civilian import lin
from ..styles.earthforce import EARTHFORCE
from ..styles.minbari_nial import SCREEN_TINT
from . import narn_frazi_cockpit as shared
from .cabin_kit import wall
from .cockpit import INDICATORS, _Shell
from .narn_frazi_cockpit import _Panel, _raised
from .nial_cockpit import NIAL_COCKPIT, _plate, _Ring, cockpit_screens, window_ring

SCALE = 2.2  # the ring's size against the Nial's: the same view, farther from the eye
LIGHT_EDGE_M = 0.28
FLOOR_Y, FORE_Z, AFT_Z = -1.25, -0.68, 2.35
# The room across, from the floor's edge up to the ceiling's: a low wall, an upright one, a long slant inward.
SECTION = ((1.42, FLOOR_Y), (1.74, -0.60), (1.74, 0.10), (0.92, 1.28))
CONSOLE = ((1.10, -0.74), (1.74, -0.36))  # the console's top across (x, y), from its inner edge up to the wall
CONSOLE_Z = (-0.62, 1.05)

PAINT = {
    "wall": (0.070, 0.125, 0.250), "panel": (0.125, 0.200, 0.360), "ring": (0.055, 0.085, 0.160), "lip": (0.230, 0.300, 0.420), "dark": (0.012, 0.016, 0.026),
    "step": (0.034, 0.046, 0.076), "tile": (0.300, 0.380, 0.500), "strut": (0.150, 0.210, 0.320), "tube": (0.010, 0.011, 0.014), "key": (0.420, 0.470, 0.540),
    "pad": (0.055, 0.060, 0.072), "seat": (0.045, 0.060, 0.110), "yellow": (0.800, 0.520, 0.070), "flame": (0.800, 0.130, 0.012), "core": (0.900, 0.420, 0.080),
    "amber": (0.560, 0.260, 0.050), "orange": (0.360, 0.110, 0.025), "light": (0.620, 0.780, 1.000),
}  # fmt: skip
GLOWING = ("yellow", "flame", "core", "amber", "orange", "light")


def style() -> Style:
    """The cabin's surfaces; the game lights them by their names."""
    paint = {f"cockpit_{part}": Material(f"mf_cockpit_{part}", color) for part, color in PAINT.items()}
    lamps = {f"cockpit_ind_{name}": EARTHFORCE.materials[f"cockpit_ind_{name}"] for name in INDICATORS}
    return Style(name="minbari_flyer_cabin", materials={**EARTHFORCE.materials, **paint, **lamps}, panel_size_m=1.0, panel_line_width_m=0.1)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The ring's three screens: the Nial's in its amber, moved out with the ring."""
    out = cockpit_screens(NIAL_COCKPIT, (0.0, 0.0, 0.0), lin(SCREEN_TINT))
    for entry in out.values():
        entry["center"] = (SCALE * np.array(entry["center"]) + np.asarray(eye, dtype=float)).tolist()
        entry["size"] = [SCALE * v for v in entry["size"]]
        entry["corner"] *= SCALE
        entry["texels_per_m"] /= SCALE
    return out


# --- round the window -----------------------------------------------------------------------------------------------------------
def _stairs(s: _Shell, ring: _Ring, side: int, start: float, stop: float, r0: float, r1: float, st: Style) -> None:
    """Dark angular panels in three steps on the wall beside the ring, pale tiles on the top one; angles up from the level, ``side`` 1 to starboard."""
    step, dark, tile = (st.material(f"cockpit_{c}") for c in ("step", "dark", "tile"))

    def turned(a: float, b: float) -> tuple[float, float]:
        return (a, b) if side > 0 else (180.0 - b, 180.0 - a)

    for k in range(3):
        a, b = turned(start + 3.4 * k, stop - 1.2 * k)
        _plate(s, ring, r0 + 26.0 * k, r1 - 10.0 * k, a, b, 0.009 * (k + 1), 5.0, step, dark)
    count = max(2, round((stop - start - 12.0) / 4.0))
    wide = (stop - start - 12.0) / count
    for i in range(count):
        for j in range(3):
            a, b = turned(start + 9.0 + wide * i, start + 9.0 + wide * (i + 0.80))
            reach = (r1 - r0 - 96.0) / 3.0
            _plate(s, ring, r0 + 64.0 + reach * j, r0 + 64.0 + reach * (j + 0.80), a, b, 0.032, 2.5, tile, dark)


def _tube(s: _Shell, points: Sequence[np.ndarray], radius: float, every: float, st: Style, mirrored: bool) -> None:
    """A black ribbed tube along a line of points: short barrels, a groove between them."""
    tube, dark = st.material("cockpit_tube"), st.material("cockpit_pad")
    put = s.both if mirrored else s.poly
    line = np.array(points)
    along = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    count = max(2, round(along[-1] / every))
    at = np.array([[np.interp(u, along, line[:, k]) for k in range(3)] for u in np.linspace(0.0, along[-1], count + 1)])
    way = np.gradient(at, axis=0)
    rings = []
    for n in range(count):
        for share, r in ((0.06, 0.72), (0.24, 1.0), (0.76, 1.0), (0.94, 0.72)):
            p = at[n] + share * (at[n + 1] - at[n])
            d = way[n] + share * (way[n + 1] - way[n])
            d = d / np.linalg.norm(d)
            side = np.cross(d, -p)
            side = side / np.linalg.norm(side)
            up = np.cross(side, d)
            # The half toward the pilot: the other half is never seen.
            rings.append([p + radius * r * (math.cos(w) * side + math.sin(w) * up * math.copysign(1.0, float(up @ -p))) for w in np.linspace(0.0, math.pi, 7)])
    for n, (a, b) in enumerate(zip(rings, rings[1:], strict=False)):
        for i in range(6):
            put([a[i], a[i + 1], b[i + 1], b[i]], dark if n % 4 == 3 else tube)


def _beside(s: _Shell, ring: _Ring, st: Style) -> None:
    """What stands on the wall round the ring: the stepped panels, the ribbed tubes over the window and the yellow bars at their ends."""
    panel, yellow, dark = (st.material(f"cockpit_{c}") for c in ("panel", "yellow", "dark"))
    for side in (1, -1):
        _stairs(s, ring, side, -13.0, 21.0, 728.0, 1040.0, st)
        for a, b in ((27.0, 46.0), (47.5, 64.0), (65.5, 89.2)):
            a, b = (a, b) if side > 0 else (180.0 - b, 180.0 - a)
            _plate(s, ring, 818.0, 1110.0, a, b, 0.012, 8.0, panel, dark)
        for k in range(4):
            a = 23.0 + 0.95 * k
            a, b = (a, a + 0.55) if side > 0 else (180.0 - a - 0.55, 180.0 - a)
            _plate(s, ring, 740.0, 800.0 + 22.0 * k, a, b, 0.010, 1.0, yellow, dark)
        for a, b in ((-60.0, -36.0), (-34.5, -15.0)):
            a, b = (a, b) if side > 0 else (180.0 - b, 180.0 - a)
            _plate(s, ring, 728.0, 1100.0, a, b, 0.012, 8.0, panel, dark)
    for radius in (748.0, 786.0):
        _tube(s, [ring.point(radius, a, 0.006) for a in np.linspace(29.0, 151.0, 62)], 0.0085, 0.0125, st, False)


def _bulkhead_fore(s: _Shell, ring: _Ring, st: Style) -> None:
    """From the ring's wall out to the room's walls."""
    paint = st.material("cockpit_wall")
    corners = [np.array([x, y]) for x, y in SECTION]
    corners += [c * [-1.0, 1.0] for c in reversed(corners)]
    rim = [SCALE * ring.point(NIAL_COCKPIT.wall[0], a) for a in range(0, 360, 4)]
    angle = sorted({round(math.atan2(p[1], p[0]), 9) for p in [*rim, *corners]})

    def edge(turn: float) -> np.ndarray:
        way = np.array([math.cos(turn), math.sin(turn)])
        reach = []
        for a, b in zip(corners, [*corners[1:], corners[0]], strict=True):
            m = np.array([way, a - b]).T
            if abs(np.linalg.det(m)) > 1e-9:
                t, u = np.linalg.solve(m, a)
                if t > 0.0 and -1e-9 <= u <= 1.0 + 1e-9:
                    reach.append(t)
        return np.array([*(min(reach) * way), FORE_Z])

    # Seen from the eye the ring's center stands a little over it, so its edge is read by the angle it has there.
    turns = np.array([math.atan2(p[1], p[0]) for p in rim])
    order = np.argsort(turns)
    around = np.array(rim)[order]

    def inner(turn: float) -> np.ndarray:
        return np.array([np.interp(turn, turns[order], around[:, k], period=2.0 * math.pi) for k in range(3)])

    for a, b in zip(angle, [*angle[1:], angle[0] + 2.0 * math.pi], strict=True):
        for k in range(4):  # in rows, so the light fades evenly across it
            fore, aft = ([inner(t) + (edge(t) - inner(t)) * (k + d) / 4.0 for t in (a, b)] for d in (0, 1))
            s.poly([fore[0], fore[1], aft[1]], paint)
            s.poly([fore[0], aft[1], aft[0]], paint)


# --- the room -------------------------------------------------------------------------------------------------------------------
def _blocks(panel: _Panel, u0: float, v0: float, u1: float, v1: float, columns: int, rows: int, st: Style, lean: float = 0.12) -> None:
    """Three dark panels standing one on another, each cut back at its fore end, with rows of pale tiles on the top one."""
    step, dark, tile = (st.material(f"cockpit_{c}") for c in ("step", "dark", "tile"))
    for k in range(3):
        a, b, c, d = u0 + 0.075 * k, u1 - 0.030 * k, v0 + 0.028 * k, v1 - 0.028 * k
        panel.plate([(a + lean, c), (b, c), (b, d), (a, d), (a, 0.5 * (c + d))], step, dark, 0.024 * k, 0.024 * (k + 1), 0.006)
    a, b, c, d = u0 + 0.21 + lean, u1 - 0.095, v0 + 0.090, v1 - 0.090
    du, dv = (b - a) / columns, (d - c) / rows
    for i in range(columns):
        for j in range(rows):
            panel.box(a + du * (i + 0.07), c + dv * (j + 0.09), a + du * (i + 0.93), c + dv * (j + 0.91), tile, dark, 0.072, 0.084, 0.005)


def _bars(panel: _Panel, u: float, v0: float, v1: float, count: int, st: Style) -> None:
    """A group of upright yellow bars in a dark bed, each a little longer than the last."""
    yellow, dark = st.material("cockpit_yellow"), st.material("cockpit_dark")
    panel.box(u - 0.03, v0 - 0.03, u + 0.060 * count + 0.01, v1 + 0.03, dark, dark, 0.0, 0.012, 0.005)
    for k in range(count):
        panel.box(u + 0.060 * k, v0, u + 0.060 * k + 0.026, v1 - 0.045 * (count - 1 - k), yellow, dark, 0.012, 0.022, 0.003)


def _keypad(panel: _Panel, u0: float, v0: float, u1: float, v1: float, columns: int, rows: int, st: Style) -> None:
    """A dark gray pad with pale raised keys, two of them amber."""
    pad, dark, key, amber = (st.material(f"cockpit_{c}") for c in ("pad", "dark", "key", "amber"))
    panel.box(u0, v0, u1, v1, pad, dark, 0.0, 0.014, 0.006)
    du, dv = (u1 - u0 - 0.03) / columns, (v1 - v0 - 0.03) / rows
    for i in range(columns):
        for j in range(rows):
            a, b = u0 + 0.015 + du * i, v0 + 0.015 + dv * j
            panel.box(a + 0.14 * du, b + 0.16 * dv, a + 0.86 * du, b + 0.84 * dv, amber if (i, j) in ((columns - 1, 0), (0, rows - 1)) else key, dark, 0.014, 0.026, 0.004)


def _flame(panel: _Panel, u: float, v: float, long: float, wide: float, st: Style) -> None:
    """The flame-shaped screen: a leaf drawn to a point and swept over, in a dark frame, a brighter heart and dark strokes in it."""
    flame, core, dark, lip = (st.material(f"cockpit_{c}") for c in ("flame", "core", "dark", "lip"))

    def leaf(size: float) -> list[tuple[float, float]]:
        t = np.linspace(0.0, 1.0, 15)
        half = 0.5 * np.sin(math.pi * t**0.72) ** 0.9 * (1.0 - 0.35 * t)
        sweep = 0.30 * t**2
        over = [(u + size * long * (a - 0.42), v + wide * (size * (h + c) - 0.06)) for a, h, c in zip(t, half, sweep, strict=True)]
        under = [(u + size * long * (a - 0.42), v + wide * (size * (c - h) - 0.06)) for a, h, c in zip(t[1:-1], half[1:-1], sweep[1:-1], strict=True)]
        return over + under[::-1]

    def fan(places: list[tuple[float, float]], material: Material, high: float) -> None:
        points = panel.outline(places) + high * panel.normal
        for a, b in zip(points, np.roll(points, -1, axis=0), strict=True):
            panel.put([points.mean(axis=0), a, b], material)

    for size, material, high in ((1.16, lip, 0.004), (1.10, dark, 0.008), (1.0, flame, 0.012), (0.58, core, 0.015)):
        fan(leaf(size), material, high)
    for k in range(4):
        a = u - 0.26 * long + 0.17 * long * k
        panel.plate([(a, v - 0.20 * wide), (a + 0.018, v - 0.20 * wide), (a + 0.050, v + 0.16 * wide), (a + 0.032, v + 0.16 * wide)], dark, dark, 0.016, 0.018, 0.0)


def _sides(s: _Shell, st: Style) -> None:
    """The walls beside the pilot: the console, the upright wall and the long slant with its stepped blocks, tube and bars."""
    paint, panel, dark, strut = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "dark", "strut"))
    long = AFT_Z - FORE_Z
    faces = []
    for (x0, y0), (x1, y1) in zip(SECTION, SECTION[1:], strict=False):
        face = wall(s, (x0, y0, FORE_Z), (0.0, 0.0, 1.0), (x1 - x0, y1 - y0, 0.0))
        tall = math.hypot(x1 - x0, y1 - y0)
        face.put(face.outline([(0.0, 0.0), (long, 0.0), (long, tall), (0.0, tall)]), paint)
        faces.append((face, tall))
    slant, tall = faces[2]
    _blocks(slant, 0.10, 0.16, 1.32, 0.94, 5, 3, st)
    _blocks(slant, 1.78, 0.16, 2.92, 0.94, 4, 3, st)
    _bars(slant, 1.44, 0.22, 0.86, 4, st)
    slant.box(0.06, tall - 0.34, long - 0.06, tall - 0.06, panel, dark, 0.0, 0.018, 0.008)
    for u in (0.62, 1.55, 2.40):
        slant.box(u, tall - 0.30, u + 0.05, tall - 0.10, strut, dark, 0.018, 0.034, 0.006)
    x, y = SECTION[2]
    for lift in (0.0, 0.085):
        _tube(s, [np.array([x - 0.035 - 0.10 * lift, y + lift, z]) for z in (FORE_Z, AFT_Z)], 0.036, 0.052, st, True)
    upright, high = faces[1]
    for u0, u1 in ((1.80, 2.36), (2.42, long - 0.06)):
        upright.box(u0, 0.06, u1, high - 0.10, panel, dark, 0.0, 0.020, 0.008)

    (x0, y0), (x1, y1) = CONSOLE
    z0, z1 = CONSOLE_Z
    top = wall(s, (x0, y0, z0), (0.0, 0.0, 1.0), (x1 - x0, y1 - y0, 0.0))
    deep, run = math.hypot(x1 - x0, y1 - y0), z1 - z0
    top.box(0.0, 0.0, run, deep, st.material("cockpit_step"), dark, -0.05, 0.0, 0.0)
    _keypad(top, 0.08, 0.08, 0.42, 0.40, 4, 5, st)
    _keypad(top, 1.22, 0.08, 1.58, 0.52, 4, 6, st)
    top.box(0.08, 0.46, 0.42, 0.66, panel, dark, 0.0, 0.012, 0.006)
    top.box(0.47, 0.06, 1.17, 0.68, dark, dark, 0.0, 0.010, 0.006)
    raised = _Panel(s, [p + 0.012 * top.normal for p in (top.a, top.b, top.c, top.d)], True)
    _flame(raised, 0.80, 0.36, 0.60, 0.42, st)
    front = wall(s, (x0, FLOOR_Y, z0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0))
    height = y0 - FLOOR_Y
    front.put(front.outline([(0.0, 0.0), (run, 0.0), (run, height), (0.0, height)]), paint)
    for k in range(3):
        front.box(0.06 + 0.53 * k, 0.08, 0.54 + 0.53 * k, height - 0.08, panel, dark, 0.0, 0.016, 0.008)
    s.both([np.array([x0, FLOOR_Y, z1]), np.array([x0, y0, z1]), np.array([x1, y1, z1]), np.array([x1, FLOOR_Y, z1])], paint)


def _ends(s: _Shell, st: Style) -> None:
    """The floor, the ceiling with its cool lights, and the aft wall: a pointed door between stepped panels."""
    paint, panel, dark, light, lip, amber = (st.material(f"cockpit_{c}") for c in ("wall", "panel", "dark", "light", "lip", "amber"))
    (xf, _), _, _, (xc, yc) = SECTION
    ground = wall(s, (0.0, FLOOR_Y, FORE_Z), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
    long = AFT_Z - FORE_Z
    ground.put(ground.outline([(0.0, 0.0), (long, 0.0), (long, xf), (0.0, xf)]), dark)
    for k in range(5):
        ground.box(0.03 + 0.60 * k, 0.02, 0.59 + 0.60 * k, 0.98, st.material("cockpit_ring"), dark, 0.0, 0.010, 0.005)
    over = wall(s, (0.0, yc, FORE_Z), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
    over.put(over.outline([(0.0, 0.0), (long, 0.0), (long, xc), (0.0, xc)]), paint)
    for u0, u1 in ((0.06, 1.42), (1.50, long - 0.06)):
        over.box(u0, 0.34, u1, xc - 0.04, panel, dark, 0.0, 0.018, 0.008)
        over.box(u0, 0.12, u1, 0.28, dark, dark, 0.0, 0.010, 0.0)
        parts = 3
        for k in range(parts):  # in short lengths, so the light they throw is even
            a, b = (u0 + 0.03 + (u1 - u0 - 0.06) * (k + d) / parts for d in (0.0, 0.96))
            over.put(over.outline([(a, 0.14), (b, 0.14), (b, 0.26), (a, 0.26)]) + 0.014 * over.normal, light)

    back = wall(s, (0.0, FLOOR_Y, AFT_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    outline = [(x, y - FLOOR_Y) for x, y in SECTION]
    back.put(back.outline([*outline, *((-x, y) for x, y in reversed(outline))]), paint)
    for grow, material, high in ((0.12, dark, 0.030), (0.075, lip, 0.045), (0.035, dark, 0.050), (0.0, panel, 0.060)):
        w = 0.44 + grow
        back.plate([(-w - 0.10, 0.0), (w + 0.10, 0.0), (w, 1.40), (0.0, 2.10 + 1.6 * grow), (-w, 1.40)], material, dark, 0.0, high, 0.006)
    half = wall(s, (0.0, FLOOR_Y, AFT_Z - 0.060), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    half.box(0.012, 0.10, 0.36, 0.88, st.material("cockpit_ring"), dark, 0.0, 0.010, 0.006)
    half.plate([(0.012, 0.98), (0.36, 0.98), (0.33, 1.36), (0.012, 1.72)], st.material("cockpit_ring"), dark, 0.0, 0.010, 0.006)
    half.box(0.05, 0.915, 0.30, 0.935, amber, dark, 0.0, 0.006, 0.0)
    side = wall(s, (0.0, FLOOR_Y, AFT_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    _blocks(side, 0.70, 0.86, 1.62, 1.42, 3, 3, st, 0.06)
    _bars(side, 0.80, 0.30, 0.70, 4, st)


def _seat(s: _Shell, at: Sequence[float], st: Style, mirrored: bool, tall: float) -> None:
    """A seat facing forward: an angular padded back in a pale frame, and its cushion."""
    seat, strut, dark = (st.material(f"cockpit_{c}") for c in ("seat", "strut", "dark"))
    put = s.both if mirrored else s.poly
    x, _, z = at
    up, ahead = np.array([0.0, 1.0, 0.0]), np.array([0.0, 0.0, -1.0])
    shape = [(-0.21, 0.40), (0.21, 0.40), (0.25, 0.70), (0.13, tall), (-0.13, tall), (-0.25, 0.70)]

    def back(shrink: float) -> np.ndarray:
        return np.array([[x + a * shrink, FLOOR_Y + 0.75 + (b - 0.75) * shrink, z + 0.10 * (b - 0.4)] for a, b in shape])

    _raised(put, back(1.0), ahead, -0.08, 0.0, 0.010, strut, dark)
    _raised(put, back(0.88), ahead, 0.0, 0.035, 0.025, seat, dark)
    cushion = np.array([[x + a, FLOOR_Y + 0.36, z + b] for a, b in ((-0.23, -0.48), (0.23, -0.48), (0.23, -0.02), (-0.23, -0.02))])
    _raised(put, cushion, up, 0.0, 0.08, 0.025, seat, strut)
    _raised(put, cushion * [1.0, 0.0, 1.0] + [0.0, FLOOR_Y, 0.0], up, 0.0, 0.36, 0.0, dark, dark)


def interior(eye: Sequence[float] | np.ndarray, st: Style) -> Mesh:
    """The interior mesh at ``eye``."""
    near = _Shell()
    ring = window_ring(near, NIAL_COCKPIT, st)
    _beside(near, ring, st)
    room = _Shell()
    _bulkhead_fore(room, ring, st)
    _sides(room, st)
    _ends(room, st)
    _seat(room, (0.0, 0.0, 0.40), st, False, 1.02)
    _seat(room, (0.50, 0.0, 1.75), st, True, 1.16)
    mesh = near.mesh()
    return Mesh.concatenate([mesh.transformed(SCALE * np.eye(3)), room.mesh()]).translated(np.asarray(eye, dtype=float))


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior with its light baked on it: low and cool, from the window and the ceiling's lights."""
    return shared.lit(mesh, eye, GLOWING, "light", (0.70, 0.84, 1.0), LIGHT_EDGE_M)


__all__ = ["GLOWING", "SCALE", "interior", "lit", "screens", "style"]

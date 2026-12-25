"""What the Centauri ships' cabins share, on top of the Sentri's (``parts/centauri_sentri_cockpit.py``): a row of six-sided windows in one
wall, a pilaster, a key desk, the dash's shoulders, a seat and the fan-shaped ornament lit from behind.

Frame: the eye's position plus Godot axes (-Z forward), meters.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import replace

import numpy as np

from ..core.geometry import Mesh, unit
from ..styles import Style
from ..styles.centauri_sentri import SENTRI
from . import narn_frazi_cockpit as shared
from .centauri_sentri_cockpit import GLOWING, _keys, _lattice, _rings, _wall
from .cockpit import CockpitSpec, _on, _Shell, _wing_plane
from .narn_frazi_cockpit import _bezel, _inset, _Panel, _raised

GOLD_LIP_M = 0.012


def cabin_materials() -> dict:
    """The cockpit's materials, the Sentri's own: the game lights them by their names."""
    return {role: m for role, m in SENTRI.materials.items() if role.startswith("cockpit_")}


def cleared(mesh: Mesh) -> Mesh:
    """A piece of the hull that reaches into the cabin or stands before its windows, its paints under names of the canopy's: the cockpit view
    leaves these out, and the pilot sees the cabin and the sky, not the hull from inside."""
    return replace(mesh, materials=tuple(m if "canopy" in m.name else replace(m, name=f"{m.name}_canopy") for m in mesh.materials))


def _rim_point(middle: np.ndarray, way: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """Where a line from inside a rectangle leaves it."""
    reach = [((hi if way[k] > 0.0 else lo)[k] - middle[k]) / way[k] for k in (0, 1) if abs(way[k]) > 1e-9]
    return middle + min(reach) * way


def window(panel: _Panel, outline: Sequence[tuple[float, float]], lo: Sequence[float], hi: Sequence[float], frame: float, style: Style,
           high: float = 0.040, wall: str = "purple") -> None:
    """The stretch of a wall from ``lo`` to ``hi`` with a window in it: the wall round the hole, a thick beveled frame and a gold line round that.
    ``outline``: the opening, a convex shape in meters on the wall; ``frame``: how wide its frame is."""
    paint, slate, bevel, gold = (style.material(f"cockpit_{c}") for c in (wall, "frame", "bevel", "gold"))
    points = panel.outline(outline)
    flat = np.asarray(outline, dtype=float)
    middle, lo, hi = flat.mean(axis=0), np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)
    axes = np.column_stack([panel.at(1.0, 0.0) - panel.at(0.0, 0.0), panel.at(0.0, 1.0) - panel.at(0.0, 0.0)])
    hole = np.linalg.lstsq(axes, (_inset(points, panel.normal, -frame) - panel.at(0.0, 0.0)).T, rcond=None)[0].T
    rim = [_rim_point(middle, p - middle, lo, hi) for p in hole]
    corners = [np.array(c) for c in ((lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1]))]
    turn = lambda p: math.atan2(*(p - middle)[::-1])  # noqa: E731
    for i in range(len(hole)):
        j = (i + 1) % len(hole)
        start, end = turn(rim[i]), turn(rim[j])
        way = 1.0 if math.sin(end - start) > 0.0 else -1.0
        span = way * (end - start) % math.tau
        between = sorted((way * (turn(c) - start) % math.tau, k) for k, c in enumerate(corners) if 1e-6 < way * (turn(c) - start) % math.tau < span - 1e-6)
        shape = [hole[i], rim[i], *(corners[k] for _, k in between), rim[j], hole[j]]
        panel.put(panel.outline([tuple(p) for p in shape]), paint)
    out, step = frame, 0.35 * frame
    _rings(panel, points, ((out + 0.002, 0.0, gold), (out - 0.004, 0.35 * high, gold), (out - 0.014, 0.35 * high, slate), (out - 0.020, high, slate),
                           (step, high, bevel), (0.0, -0.3 * high, bevel)))  # fmt: skip


def pilaster(s: _Shell, foot: Sequence[float], head: Sequence[float], out: Sequence[float], radius: float, rings: int, style: Style) -> None:
    """A half-round purple shaft on both sides of the cabin, from ``foot`` to ``head``, standing off its wall along ``out``, with gold rings."""
    a, b, normal = np.asarray(foot, dtype=float), np.asarray(head, dtype=float), unit(np.asarray(out, dtype=float))
    along = unit(b - a)
    side = unit(np.cross(along, normal))
    turns = np.linspace(-0.5 * math.pi, 0.5 * math.pi, 9)

    def band(p: np.ndarray, q: np.ndarray, r: float, material) -> None:
        line = [r * (math.sin(t) * side + math.cos(t) * normal) for t in turns]
        for k in range(len(line) - 1):
            s.both([p + line[k], p + line[k + 1], q + line[k + 1], q + line[k]], material)

    band(a, b, radius, style.material("cockpit_purple"))
    gold = style.material("cockpit_gold")
    for share in np.linspace(0.0, 1.0, rings):
        middle = a + (0.03 + 0.94 * share) * (b - a)
        half = 0.016 * along
        band(middle - half, middle + half, 1.16 * radius, gold)
        for edge in (middle - half, middle + half):
            face = [edge + 1.16 * radius * (math.sin(t) * side + math.cos(t) * normal) for t in turns]
            s.both(face, gold)


def key_desk(panel: _Panel, x0: float, y0: float, x1: float, y1: float, columns: int, rows: int, style: Style) -> None:
    """Rows of the lit keys and lamps of a Centauri console, one plate to a row."""
    step = (y1 - y0) / rows
    for k in range(rows):
        _keys(panel, x0, y0 + (k + 0.08) * step, x1, y0 + (k + 0.88) * step, columns, style)


def dash(s: _Shell, spec: CockpitSpec, style: Style, reach_px: float = 860.0) -> np.ndarray:
    """The dash behind the screens and a shoulder beside each side screen with a small lit lattice; gives the shoulder's outer top corner."""
    dark, purple, gold = (style.material(f"cockpit_{c}") for c in ("wall", "purple", "gold"))
    wing = _wing_plane(spec)
    normal = unit(wing[1])

    def on(x: float, y: float) -> np.ndarray:
        return _on(spec, x, y, wing)

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], spec.floor_y, p[2]])

    top = [on(x, y) for x, y in ((185.0, -176.0), (700.0, -196.0), (725.0, -236.0), (reach_px, -262.0))]
    s.both([top[0], top[1], top[2], foot(top[2]), foot(top[0])], dark)
    s.both([top[2], top[3], foot(top[3]), foot(top[2])], purple)
    for a, b in zip(top, top[1:], strict=False):  # a gold line along the top
        down = unit(np.cross(normal, b - a))
        down = -GOLD_LIP_M * down if down[1] > 0.0 else GOLD_LIP_M * down
        _raised(s.both, np.array([a, b, b + down, a + down]), normal, 0.0, 0.010, 0.004, gold, gold)
    x0, x1 = 742.0, reach_px - 14.0
    plate = np.array([on(x, y) for x, y in ((x0, -290.0), (x1, -308.0), (x1, -520.0), (x0, -520.0))])
    _bezel(s.both, plate, normal, 0.006, 0.010, gold)
    _raised(s.both, plate, normal, 0.001, 0.003, 0.0, style.material("cockpit_dark"), dark)
    middle = 0.5 * (x0 + x1)
    for k, y in enumerate(np.linspace(-335.0, -490.0, 5)):
        lamp = np.array([on(middle + 19.0 * math.sin(math.radians(60.0 * i)), y + 19.0 * math.cos(math.radians(60.0 * i))) for i in range(6)])
        _raised(s.both, lamp, normal, 0.003, 0.010, 0.002, style.material("cockpit_amber" if k % 2 else "cockpit_lilac"), gold)
    return top[3]


def sill(s: _Shell, corner: np.ndarray, foot: Sequence[float], wall_x: float, style: Style) -> None:
    """The ledge behind the dash, from its top (its shoulder's outer corner is ``corner``) to the foot (y, z) of the window wall."""
    near = [np.array([0.0, corner[1] + 0.03, corner[2] - 0.04]), np.array([0.2, corner[1] + 0.03, corner[2] - 0.04]), corner + np.array([0.0, -0.01, 0.0])]
    far = [np.array([x, *foot]) for x in (0.0, 0.2, wall_x)]
    for k in (0, 1):
        s.both([near[k], near[k + 1], far[k + 1], far[k]], style.material("cockpit_wall"))


SEAT = ((-0.23, -0.95), (0.23, -0.95), (0.27, -0.42), (0.17, -0.10), (0.0, -0.03), (-0.17, -0.10), (-0.27, -0.42))
PADS = (((-0.12, -0.22), (0.12, -0.22), (0.10, -0.12), (0.0, -0.08), (-0.10, -0.12)), ((-0.20, -0.50), (0.20, -0.50), (0.17, -0.25), (-0.17, -0.25)),
        ((-0.19, -0.86), (0.19, -0.86), (0.20, -0.53), (-0.20, -0.53)))  # fmt: skip


def seat(s: _Shell, x: float, y: float, z: float, style: Style, size: float = 1.0) -> None:
    """A seat's pointed teal back in a gold rim, three pads on it; one off the middle has a twin."""
    gold, teal = style.material("cockpit_gold"), style.material("cockpit_teal")
    back = _wall(s, (x, y, z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), x != 0.0)
    back.normal = np.array([0.0, 0.0, -1.0 if z > 0.0 else 1.0])
    shape = back.outline([(size * u, size * v) for u, v in SEAT])
    _rings(back, shape, ((0.0, -0.16, gold), (0.0, 0.0, gold), (-0.018, 0.010, gold), (-0.030, 0.004, gold)))
    back.put(_inset(shape, back.normal, 0.030) + 0.004 * back.normal, teal)
    for places in PADS:
        back.plate([(size * u, size * v) for u, v in places], teal, teal, 0.004, 0.030, 0.022)


def fan(panel: _Panel, x: float, y: float, radius: float, style: Style, ribs: int = 9) -> None:
    """A round ornament lit from behind: a violet pane under a fan of gold ribs with an eye at each rib's end, rings round it."""
    gold, glow, pane = (style.material(f"cockpit_{c}") for c in ("gold", "lilac", "pane"))

    def spot(r: float, deg: float) -> tuple[float, float]:
        return (x + r * math.sin(math.radians(deg)), y + r * math.cos(math.radians(deg)))

    circle = [spot(radius, d) for d in np.arange(0.0, 360.0, 15.0)]
    for r0, r1 in ((0.0, 0.35), (0.35, 0.7), (0.7, 1.0)):  # in rings, so the light on it runs evenly outward
        for d in np.arange(0.0, 360.0, 15.0):
            panel.put(panel.outline([spot(r0 * radius, d), spot(r1 * radius, d), spot(r1 * radius, d + 15.0), spot(r0 * radius, d + 15.0)][(1 if r0 == 0.0 else 0):]) + 0.004 * panel.normal, glow)
    rim = panel.outline(circle)
    _bezel(panel.put, rim, panel.normal, 0.05 * radius, 0.030, gold)
    for r, wide in ((0.30, 0.030), (0.62, 0.022)):
        ring = [(spot(r * radius, d), spot((r + wide) * radius, d)) for d in np.arange(0.0, 361.0, 15.0)]
        for (a, b), (c, d) in zip(ring, ring[1:], strict=False):
            panel.plate((a, c, d, b), gold, gold, 0.004, 0.018, 0.0)
    for deg in np.linspace(-140.0, 140.0, ribs):
        w = 0.020 * radius
        a, b = math.radians(deg), np.array([math.cos(math.radians(deg)), -math.sin(math.radians(deg))])
        way = np.array([math.sin(a), math.cos(a)])
        foot, head = np.array([x, y]) + 0.30 * radius * way, np.array([x, y]) + 0.80 * radius * way
        panel.plate([tuple(foot - w * b), tuple(foot + w * b), tuple(head + 0.5 * w * b), tuple(head - 0.5 * w * b)], gold, gold, 0.004, 0.022, 0.003)
        panel.dome(*spot(0.86 * radius, deg), 0.075 * radius, 0.075 * radius, 0.004, 0.024, pane, gold)
    panel.dome(x, y, 0.20 * radius, 0.20 * radius, 0.004, 0.050, style.material("cockpit_amber"), gold)


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray, edge_m: float = shared.FINE_M) -> tuple[Mesh, np.ndarray]:
    """The interior with the cabin's light baked on it, the lattices' panes shining lilac on what is near; ``edge_m`` is the longest edge a
    face keeps."""
    return shared.lit(mesh, eye, GLOWING, "pane", (0.80, 0.62, 1.0), edge_m)


__all__ = ["cabin_materials", "cleared", "dash", "fan", "key_desk", "lit", "pilaster", "seat", "sill", "window", "_lattice"]

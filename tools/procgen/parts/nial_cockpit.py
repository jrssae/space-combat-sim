"""The Nial's cockpit interior, seen only from the pilot's eye: one round window in a thick ring inlaid with amber glyphs, white light
segments round the ring's outer edge, and the three screens in glyph cartouches on the ring, the own ship at 8 o'clock, the radar at
6 and the target at 4. After the show's Nial cockpit, its reddish brown walls too; original geometry. The ring and the walls are built
of raised plates, and ``cockpit_shade`` bakes the light on them.

The cabin is real: all of it stands inside the hull's nose capsule, and the ring's opening lies on the nose dome, the one place where
the hull lets a pilot look out (``tests/test_minbari_nial.py`` checks both). As ``parts/cockpit.py`` does, the layout is authored as the
eye sees it, 1080p pixels from the screen's center (Y up) with a depth for each point, and the camera never leaves the eye.
Frame: the eye's position plus Godot axes (-Z forward)."""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh, unit
from ..core.portable_math import hypot
from ..styles import Style
from .cockpit import INDICATORS, _outline, _Shell

FOCAL_PX = 540.0 / math.tan(math.radians(37.5))  # the cockpit camera's 75 degree view at 1080p
SIDES = 96  # round the window


@dataclass(frozen=True)
class NialCockpitSpec:
    """Where the ring's edges fall on a 1080p screen, each with its depth in meters, and the screens."""

    center_px: tuple[float, float] = (0.0, 50.0)
    # The ring from the window outwards, (radius px, depth m): the window's edge at the glass, the lip, the glyph face, the step up to
    # the band with the light segments, and the wall behind it all.
    window: tuple[float, float] = (380.0, 0.64)
    lip: tuple[float, float] = (394.0, 0.60)
    face: tuple[float, float] = (640.0, 0.54)
    step: tuple[float, float] = (654.0, 0.50)
    band: tuple[float, float] = (704.0, 0.485)
    wall: tuple[float, float] = (1150.0, 0.36)
    # The cabin behind the wall's edge: its radius and how far aft of the eye it ends.
    cabin_r: float = 0.60
    aft: float = 0.55
    # The screens: center px, size px, depth, how far each leans towards the eye (0 flat to the view, 1 square to the eye's ray).
    side_px: tuple[float, float] = (592.0, -328.0)
    side_size_px: tuple[float, float] = (380.0, 276.0)
    side_depth: float = 0.42
    side_lean: float = 0.25
    scope_px: tuple[float, float] = (0.0, -392.0)
    scope_size_px: tuple[float, float] = (330.0, 250.0)
    scope_depth: float = 0.46
    scope_lean: float = 0.6
    side_corner: float = 0.05  # the corners' cut, a share of the screen's height
    scope_corner: float = 0.29


NIAL_COCKPIT = NialCockpitSpec()
# The texture sizes the instruments are laid out for (the Starfury's screens): what sets each screen's texels a meter.
SIDE_TEXELS_W, SCOPE_TEXELS_W = 504.0, 450.0
_BEZEL_PROUD = 0.010  # a cartouche's face over its screen
_SCREEN_BACK = 0.002  # a screen's backing behind it: in one plane they flicker
_LIFT = 0.0025  # a glyph's height over the ring's plates, and over the glyph under it
_BEAD_HIGH = 0.004  # a stud's face over its foot
_PLATE = 0.007  # how far the ring's plates stand off it
PLATE_PX = (418.0, 606.0)  # the ring's plates, from the window outwards
PLATE_EDGES_DEG = (-19.0, 7.0, 40.0, 71.5, 114.0, 149.5, 165.5, 192.0, 218.0, 244.0, 270.0, 296.0, 322.0, 341.0)  # the grooves, clear of every glyph cluster
WALL_PLATE = 0.012  # how far the wall's plates stand off it


def _at(x_px: float, y_px: float, depth: float) -> np.ndarray:
    return np.array([x_px * depth / FOCAL_PX, y_px * depth / FOCAL_PX, -depth])


def cockpit_screens(spec: NialCockpitSpec, eye: Sequence[float] | np.ndarray, tint: Sequence[float]) -> dict[str, dict]:
    """The screens as the hardpoints list them, in the eye's frame plus ``eye``: as ``cockpit.cockpit_screens``, with each screen's
    ``texels_per_m`` (they stand close to the eye) and the ``tint`` they are drawn in."""

    def entry(px: tuple[float, float], size_px: tuple[float, float], depth: float, lean: float, corner: float, texels: float) -> dict:
        center = _at(*px, depth)
        normal = unit((1.0 - lean) * np.array([0.0, 0.0, 1.0]) + lean * unit(-center))
        up = unit(np.array([0.0, 1.0, 0.0]) - normal * normal[1])
        size = np.array(size_px) * depth / FOCAL_PX
        return {"center": (center + np.asarray(eye, dtype=float)).tolist(), "size": size.tolist(), "normal": normal.tolist(), "up": up.tolist(),
                "corner": corner * float(size[1]), "texels_per_m": texels / float(size[0]), "tint": [float(c) for c in tint]}

    x, y = spec.side_px
    side = (spec.side_size_px, spec.side_depth, spec.side_lean, spec.side_corner, SIDE_TEXELS_W)
    return {
        "octagon": entry(spec.scope_px, spec.scope_size_px, spec.scope_depth, spec.scope_lean, spec.scope_corner, SCOPE_TEXELS_W),
        "left": entry((-x, y), *side),
        "right": entry((x, y), *side),
    }


# --- the ring ---------------------------------------------------------------------------------------------------------------
class _Ring:
    """The ring's surfaces round the window: a point by its radius (px), its angle (degrees anticlockwise from starboard as the pilot
    sees it) and how far it stands off the surface towards the eye."""

    def __init__(self, spec: NialCockpitSpec) -> None:
        self.spec = spec
        self.radii = [s[0] for s in (spec.window, spec.lip, spec.face, spec.step, spec.band, spec.wall)]
        self.depths = [s[1] for s in (spec.window, spec.lip, spec.face, spec.step, spec.band, spec.wall)]

    def px(self, radius: float, deg: float) -> tuple[float, float]:
        a = math.radians(deg)
        return self.spec.center_px[0] + radius * math.cos(a), self.spec.center_px[1] + radius * math.sin(a)

    def point(self, radius: float, deg: float, lift: float = 0.0) -> np.ndarray:
        return _at(*self.px(radius, deg), float(np.interp(radius, self.radii, self.depths)) - lift)

    def local(self, deg: float, radius: float, u: float, v: float, lift: float) -> np.ndarray:
        """A point of a glyph cluster at ``deg``: ``u`` px along the ring (clockwise) and ``v`` px outwards from ``radius``."""
        return self.point(radius + v, deg - math.degrees(u / radius), lift)


def _hoop(s: _Shell, ring: _Ring, a: tuple[float, float], b: tuple[float, float], material: Material, rows: int = 1) -> None:
    """A band round the window between two (radius, depth) edges, in ``rows`` so the baked light can fade across it."""
    edges = [tuple(np.array(a) + (np.array(b) - np.array(a)) * n / rows) for n in range(rows + 1)]
    for a_, b_ in zip(edges, edges[1:], strict=False):
        for k in range(SIDES):
            t0, t1 = 360.0 * k / SIDES, 360.0 * (k + 1) / SIDES
            s.poly([_at(*ring.px(a_[0], t0), a_[1]), _at(*ring.px(a_[0], t1), a_[1]), _at(*ring.px(b_[0], t1), b_[1]), _at(*ring.px(b_[0], t0), b_[1])], material)


def _plate(s: _Shell, ring: _Ring, r0: float, r1: float, t0: float, t1: float, high: float, bevel: float, face: Material, edge: Material) -> None:
    """A raised plate of the ring between two radii and two angles: its face at ``high`` in a grid, and ``bevel`` px of slope round it."""
    turn = math.degrees(bevel / (0.5 * (r0 + r1)))
    radii, angles = np.linspace(r0 + bevel, r1 - bevel, 6), np.linspace(t0 + turn, t1 - turn, max(2, round((t1 - t0) / 3.0)) + 1)
    for a, b in zip(radii, radii[1:], strict=False):
        for c, d in zip(angles, angles[1:], strict=False):
            s.poly([ring.point(a, c, high), ring.point(a, d, high), ring.point(b, d, high), ring.point(b, c, high)], face)
    foot = np.linspace(t0, t1, len(angles))
    for inner, outer in ((radii[0], r0), (radii[-1], r1)):
        for k in range(len(angles) - 1):
            s.poly([ring.point(inner, angles[k], high), ring.point(inner, angles[k + 1], high), ring.point(outer, foot[k + 1]), ring.point(outer, foot[k])], edge)
    down = np.linspace(r0, r1, len(radii))
    for inner, outer in ((angles[0], t0), (angles[-1], t1)):
        for k in range(len(radii) - 1):
            s.poly([ring.point(radii[k], inner, high), ring.point(radii[k + 1], inner, high), ring.point(down[k + 1], outer), ring.point(down[k], outer)], edge)


def _roll(s: _Shell, ring: _Ring, r0: float, r1: float, high: float, material: Material) -> None:
    """A rounded molding all round the window."""
    arc = [(0.5 * (r0 + r1) - 0.5 * (r1 - r0) * math.cos(w), high * math.sin(w)) for w in np.linspace(0.0, math.pi, 6)]
    for (a, up_a), (b, up_b) in zip(arc, arc[1:], strict=False):
        for k in range(SIDES):
            t0, t1 = 360.0 * k / SIDES, 360.0 * (k + 1) / SIDES
            s.poly([ring.point(a, t0, up_a), ring.point(a, t1, up_a), ring.point(b, t1, up_b), ring.point(b, t0, up_b)], material)


def _arc(s: _Shell, ring: _Ring, r0: float, r1: float, t0: float, t1: float, material: Material, lift: float, skew: float = 0.0) -> None:
    """A piece of the ring between two radii and two angles; ``skew`` turns its outer edge on by some degrees."""
    steps = max(1, round(abs(t1 - t0) / 5.0))
    for k in range(steps):
        a, b = t0 + (t1 - t0) * k / steps, t0 + (t1 - t0) * (k + 1) / steps
        s.poly([ring.point(r0, a, lift), ring.point(r0, b, lift), ring.point(r1, b + skew, lift), ring.point(r1, a + skew, lift)], material)


# --- the glyphs -------------------------------------------------------------------------------------------------------------
class _Glyphs:
    """One cluster of glyphs on the ring's face, in px round its middle; each stroke lies over the last."""

    def __init__(self, s: _Shell, ring: _Ring, style: Style, deg: float, radius: float) -> None:
        self.s, self.ring, self.deg, self.radius = s, ring, deg, radius
        self.amber, self.orange, self.dark = (style.material(f"cockpit_{n}") for n in ("amber", "orange", "dark"))

    def _p(self, u: float, v: float, level: float) -> np.ndarray:
        return self.ring.local(self.deg, self.radius, u, v, _PLATE + _LIFT * level)

    def oval(self, u: float, v: float, a: float, b: float, material: Material, level: float, turn_deg: float = 0.0, sides: int = 18) -> None:
        c, d = math.cos(math.radians(turn_deg)), math.sin(math.radians(turn_deg))
        t = [2.0 * math.pi * k / sides for k in range(sides)]
        self.s.poly([self._p(u + a * math.cos(w) * c - b * math.sin(w) * d, v + a * math.cos(w) * d + b * math.sin(w) * c, level) for w in t], material)

    def bead(self, u: float, v: float, r: float) -> None:
        """A stud: a sloping burnt-orange collar, an amber face and a dark middle on the bigger ones."""
        high = 1.0 + _BEAD_HIGH / _LIFT
        t = [2.0 * math.pi * k / 14 for k in range(15)]
        for a, b in zip(t, t[1:], strict=False):
            foot = [self._p(u + r * math.cos(w), v + r * math.sin(w), 0.4) for w in (a, b)]
            top = [self._p(u + 0.74 * r * math.cos(w), v + 0.74 * r * math.sin(w), high) for w in (b, a)]
            self.s.poly([*foot, *top], self.orange)
        self.oval(u, v, 0.74 * r, 0.74 * r, self.amber, high, sides=14)
        if r > 13.0:
            self.oval(u, v, 0.38 * r, 0.38 * r, self.orange, high + 0.6, sides=12)

    def loop(self, u: float, v: float, a: float, b: float, turn_deg: float = 0.0, wide: float = 5.0) -> None:
        self.oval(u, v, a, b, self.amber, 2, turn_deg, 26)
        self.oval(u, v, a - wide, b - wide, self.dark, 3, turn_deg, 26)

    def line(self, u0: float, v0: float, u1: float, v1: float, wide: float, material: Material | None = None) -> None:
        way = np.array([u1 - u0, v1 - v0])
        n = 0.5 * wide * np.array([-way[1], way[0]]) / max(float(hypot(*way)), 1e-9)
        self.s.poly([self._p(u0 + n[0], v0 + n[1], 1), self._p(u0 - n[0], v0 - n[1], 1), self._p(u1 - n[0], v1 - n[1], 1), self._p(u1 + n[0], v1 + n[1], 1)],
                    material or self.orange)

    def chain(self, points: Sequence[tuple[float, float, float]]) -> None:
        """Beads (u, v, radius) strung on a line."""
        for (u0, v0, _), (u1, v1, _) in zip(points, points[1:], strict=False):
            self.line(u0, v0, u1, v1, 4.0)
        for u, v, r in points:
            self.bead(u, v, r)


def _glyphs(s: _Shell, ring: _Ring, style: Style) -> None:
    """The clusters round the ring, as the show's cockpit spreads them: loops at the top, pods and two great studs to starboard, a rake
    and bead ladders to port."""
    top = _Glyphs(s, ring, style, 90.0, 452.0)
    for u in (-32.0, 32.0):
        top.loop(u, 0.0, 29.0, 12.0)
    top.chain([(-108.0, 4.0, 7.0), (-92.0, -8.0, 7.0), (-76.0, 4.0, 7.0)])
    top.chain([(76.0, 4.0, 7.0), (92.0, -8.0, 7.0), (108.0, 4.0, 7.0)])

    pods = _Glyphs(s, ring, style, 57.0, 480.0)
    for k, u in enumerate((-69.0, -23.0, 23.0, 69.0)):
        pods.oval(u, 0.0, 12.0, 47.0, pods.orange, 2, -8.0, 22)
        pods.oval(u, 4.0, 8.0, 37.0, pods.dark, 3, -8.0, 22)
        for j, v in enumerate((-20.0, 0.0, 20.0)):
            pods.oval(u + 0.14 * v, v + 6.0, 7.0, 6.0, pods.amber if (j + k) % 3 else pods.orange, 4, 0.0, 12)
        pods.bead(u - 7.0, -48.0, 9.0)

    studs = _Glyphs(s, ring, style, 24.0, 505.0)
    studs.chain([(-52.0, 42.0, 24.0), (-14.0, 10.0, 11.0), (12.0, -14.0, 11.0), (44.0, 28.0, 21.0)])
    studs.chain([(12.0, -14.0, 11.0), (36.0, -40.0, 9.0), (62.0, -50.0, 9.0), (88.0, -40.0, 12.0), (98.0, -8.0, 14.0)])
    studs.chain([(-52.0, 42.0, 24.0), (-62.0, -4.0, 9.0), (-58.0, -36.0, 9.0)])

    grid = _Glyphs(s, ring, style, -4.0, 512.0)
    for u, v in ((-46.0, 50.0), (-46.0, 6.0), (-46.0, -38.0), (0.0, 62.0), (0.0, 20.0), (0.0, -24.0), (44.0, 40.0), (44.0, -4.0), (44.0, -48.0)):
        grid.line(-46.0, 6.0, u, v, 3.0)
        grid.line(44.0, -4.0, u, v, 3.0)
        grid.bead(u, v, 12.0 if abs(v) < 30.0 else 9.0)

    rake = _Glyphs(s, ring, style, 136.0, 486.0)
    rake.line(-84.0, 26.0, 84.0, 26.0, 9.0, rake.amber)
    for u in (-70.0, -35.0, 0.0, 35.0, 70.0):
        rake.line(u, 26.0, u - 10.0, -30.0, 5.0)
        rake.bead(u - 11.0, -36.0, 10.0)
    rake.chain([(-50.0, 52.0, 8.0), (0.0, 58.0, 12.0), (50.0, 52.0, 8.0)])

    ladder = _Glyphs(s, ring, style, 178.0, 505.0)
    for u in (-60.0, -30.0, 0.0, 30.0, 60.0):
        ladder.chain([(u, v, 8.0 if (u + v) % 60.0 else 10.0) for v in (-54.0, -27.0, 0.0, 27.0, 54.0)][abs(int(u)) // 60:])

    wheel = _Glyphs(s, ring, style, 157.0, 520.0)
    wheel.loop(0.0, 8.0, 27.0, 36.0, 0.0, 6.0)
    wheel.bead(0.0, 8.0, 17.0)
    wheel.chain([(-22.0, -40.0, 8.0), (0.0, -50.0, 9.0), (22.0, -40.0, 8.0)])


# --- the cabin --------------------------------------------------------------------------------------------------------------
LIGHTS_DEG = ((-6.0, 7.0), (6.0, 7.0), (30.0, 9.0), (43.0, 6.0), (138.0, 7.0), (149.0, 9.0), (173.0, 7.0), (185.0, 7.0))  # the white segments: middle, width
LAMPS_DEG = {"assist": 227.0, "guns": 236.0, "lights": 304.0, "track": 313.0}  # either side of the radar, on the lip, clear of the radar's rim


def _surround(s: _Shell, screen: dict, style: Style) -> None:
    """A screen's cartouche: the backing, a rounded frame with an amber line set in it, studs at its ends, and its body back to the ring."""
    dark, lip, amber, orange, wall = (style.material(f"cockpit_{n}") for n in ("dark", "lip", "amber", "orange", "wall"))
    center, up, normal = (np.array(screen[k]) for k in ("center", "up", "normal"))
    right = np.cross(up, normal)
    hw, hh = 0.5 * np.array(screen["size"])
    s.poly([p - normal * _SCREEN_BACK for p in _outline(screen, 0.0)], dark)
    count = 48

    def edge(grow: float, k: int, inner: bool) -> tuple[float, float]:
        """Where the ray at step ``k`` meets the screen's own outline, or a rounded one ``grow`` outside it."""
        t = 2.0 * math.pi * (k + 0.5) / count
        c, d = math.cos(t), math.sin(t)
        w, h = hw + grow, hh + grow
        if inner:
            cut = screen["corner"]
            reach = min(w / max(abs(c), 1e-9), h / max(abs(d), 1e-9), (w + h - cut) / (abs(c) + abs(d)))
        else:
            power = 5.0  # between an ellipse and a box
            reach = (abs(c / w) ** power + abs(d / h) ** power) ** (-1.0 / power)
        return reach * c, reach * d

    def at(uv: tuple[float, float], high: float) -> np.ndarray:
        return center + uv[0] * right + uv[1] * up + normal * high

    for k in range(count):
        j = (k + 1) % count
        rows = [(at(edge(0.0, i, True), -_SCREEN_BACK), at(edge(0.001, i, True), _BEZEL_PROUD), at(edge(0.010, i, False), _BEZEL_PROUD),
                 at(edge(0.013, i, False), _BEZEL_PROUD), at(edge(0.020, i, False), _BEZEL_PROUD - 0.006), at(edge(0.021, i, False), -0.010),
                 at(edge(0.021, i, False), -0.05)) for i in (k, j)]
        for m, material in enumerate((dark, lip, amber, wall, wall, wall)):
            s.poly([rows[0][m], rows[1][m], rows[1][m + 1], rows[0][m + 1]], material)
    for sign in (-1.0, 1.0):
        for up_share in (-0.5, 0.0, 0.5):
            where = at((sign * (hw + 0.0155), up_share * hh), _BEZEL_PROUD + 0.002)
            r = 0.0045 if up_share else 0.007
            s.poly([where + r * (math.cos(t) * right + math.sin(t) * up) for t in np.linspace(0.0, 2.0 * math.pi, 14, endpoint=False)], orange)
            s.poly([where + 0.6 * r * (math.cos(t) * right + math.sin(t) * up) + normal * 0.001 for t in np.linspace(0.0, 2.0 * math.pi, 12, endpoint=False)], amber)


def _cabin(s: _Shell, spec: NialCockpitSpec, ring: _Ring, style: Style) -> None:
    """The wall behind the ring and the round cabin back past the pilot's head: ribs, a pair of struts and tiled modules, and a bulkhead."""
    wall, dark, tile, strut = (style.material(f"cockpit_{n}") for n in ("wall", "dark", "tile", "strut"))
    rim = [_at(*ring.px(spec.wall[0], 360.0 * k / SIDES), spec.wall[1]) for k in range(SIDES)]

    def back(k: int, z: float, r: float) -> np.ndarray:
        a = 2.0 * math.pi * k / SIDES
        return np.array([r * math.cos(a), r * math.sin(a), z])

    rows = [rim, *[[back(k, z, spec.cabin_r) for k in range(SIDES)] for z in (-0.20, 0.05, 0.30, spec.aft)]]
    for n, (a, b) in enumerate(zip(rows, rows[1:], strict=False)):
        for k in range(SIDES):
            j = (k + 1) % SIDES
            if n:  # in front of the first row stands the wall itself
                s.poly([a[k], a[j], b[j], b[k]], wall if (k // 8) % 2 else dark)
            else:
                for m in range(4):
                    p = [a[i] + (b[i] - a[i]) * h / 4.0 for i, h in ((k, m), (j, m), (j, m + 1), (k, m + 1))]
                    s.poly(p, wall)
    s.poly(rows[-1], dark)
    for k in range(0, SIDES, 8):  # ribs along the cabin, standing in from the wall
        for z0, z1 in ((-0.18, 0.02), (0.08, 0.28)):
            a, b = back(k, z0, spec.cabin_r - 0.012), back(k + 1, z0, spec.cabin_r - 0.012)
            s.poly([a, b, b + [0.0, 0.0, z1 - z0], a + [0.0, 0.0, z1 - z0]], strut)
    # The wall is clad in raised plates in two tiers with a molding between them, more of them where the screen shows it.
    for n, start in enumerate(range(0, 360, 15)):
        _plate(s, ring, 722.0, 836.0, start + 0.8, start + 14.2, WALL_PLATE, 8.0, wall, wall)
        if n % 2 == 0:
            _plate(s, ring, 878.0, 1120.0, start - 14.0, start + 14.0, WALL_PLATE, 12.0, wall, wall)
    _roll(s, ring, 846.0, 868.0, 0.010, style.material("cockpit_lip"))
    for sign in (1.0, -1.0):
        flip = np.array([sign, 1.0, 1.0])
        # Two blunt struts reaching in from the upper corners.
        for (x0, y0), (x1, y1), wide in (((1010.0, 470.0), (838.0, 402.0), 34.0), ((1010.0, 392.0), (872.0, 336.0), 20.0)):
            along = np.array([x1 - x0, y1 - y0]) / math.hypot(x1 - x0, y1 - y0)
            side = np.array([-along[1], along[0]])
            for lo, hi, high, material in ((-1.0, -0.35, 0.0, dark), (-0.35, 0.35, 0.012, strut), (0.35, 1.0, 0.0, wall)):
                quad = [np.array([x0, y0]) + lo * wide * side, np.array([x1, y1]) + lo * wide * side, np.array([x1, y1]) + hi * wide * side, np.array([x0, y0]) + hi * wide * side]
                s.poly([_at(float(p[0]), float(p[1]), 0.385 - high) * flip for p in quad], material)
        # Pale tiles on a dark block, low on the wall beside the screens.
        s.poly([_at(x, y, 0.392) * flip for x, y in ((838.0, -20.0), (948.0, -30.0), (948.0, -166.0), (838.0, -150.0))], dark)
        for i in range(3):
            for j in range(4):
                x, y = 850.0 + 33.0 * i, -36.0 - 30.0 * j - 3.0 * i
                s.poly([_at(a, b, 0.389) * flip for a, b in ((x, y), (x + 25.0, y - 2.5), (x + 25.0, y - 22.5), (x, y - 20.0))], tile)


def window_ring(s: _Shell, spec: NialCockpitSpec, style: Style) -> _Ring:
    """The window's ring with its plates, glyphs, lights, lamps and screens, and the plain wall round it; the eye is the origin."""
    ring = _Ring(spec)
    lip, face, dark, wall, light = (style.material(f"cockpit_{n}") for n in ("lip", "ring", "dark", "wall", "light"))
    for a, b, material in ((spec.window, spec.lip, lip), (spec.lip, spec.face, face), (spec.face, spec.step, lip), (spec.step, spec.band, dark),
                           (spec.band, spec.wall, wall)):
        _hoop(s, ring, a, b, material, max(1, round((b[0] - a[0]) / 40.0)))
    for t0, t1 in zip(PLATE_EDGES_DEG, (*PLATE_EDGES_DEG[1:], PLATE_EDGES_DEG[0] + 360.0), strict=True):
        _plate(s, ring, *PLATE_PX, t0 + 0.4, t1 - 0.4, _PLATE, 7.0, face, face)
    _roll(s, ring, 612.0, 632.0, 0.008, lip)
    _glyphs(s, ring, style)
    for middle, width in LIGHTS_DEG:
        _arc(s, ring, 660.0, 696.0, middle - 0.5 * width, middle + 0.5 * width, light, _LIFT, skew=1.5 if middle < 90.0 else -1.5)
    for name in INDICATORS:
        _arc(s, ring, 397.0, 409.0, LAMPS_DEG[name] - 3.0, LAMPS_DEG[name] + 3.0, style.material(f"cockpit_ind_{name}"), _LIFT)
    for screen in cockpit_screens(spec, np.zeros(3), (1.0, 1.0, 1.0)).values():
        _surround(s, screen, style)
    return ring


def cockpit_interior(spec: NialCockpitSpec, eye: Sequence[float] | np.ndarray, style: Style) -> Mesh:
    """The interior mesh at ``eye``: hard edges, every face towards the eye."""
    s = _Shell()
    _cabin(s, spec, window_ring(s, spec, style), style)
    return s.mesh().translated(np.asarray(eye, dtype=float))


# --- the baked light --------------------------------------------------------------------------------------------------------
SHADE_REACH_M = 0.09  # what stands nearer than this shades a face
_RAYS = 32


def _open_share(points: np.ndarray, normals: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """How open each point is, 0 to 1: the share of its cosine-weighted sky no triangle within ``SHADE_REACH_M`` covers, what is near
    covering more than what is far."""
    k = np.arange(_RAYS) + 0.5
    up, turn = np.sqrt(1.0 - k / _RAYS), k * math.pi * (3.0 - math.sqrt(5.0))
    sky = np.stack([np.sqrt(k / _RAYS) * np.cos(turn), np.sqrt(k / _RAYS) * np.sin(turn), up], axis=1)
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    middle = tris.mean(axis=1)
    size = np.linalg.norm(tris - middle[:, None], axis=2).max(axis=1)
    reach2 = (size + SHADE_REACH_M) ** 2
    out = np.empty(len(points))
    for i, (p, n) in enumerate(zip(points, normals, strict=True)):
        near = np.flatnonzero(((middle - p) ** 2).sum(axis=1) < reach2)
        near = near[((tris[near] - p) @ n).max(axis=1) > 6e-4]  # what lies wholly behind the face hides none of its sky
        if not len(near):
            out[i] = 1.0
            continue
        side = unit(np.cross(n, [0.0, 1.0, 0.0] if abs(n[1]) < 0.9 else [1.0, 0.0, 0.0]))
        rays = sky @ np.stack([side, np.cross(n, side), n])
        a, b, start = e1[near], e2[near], p + n * 5e-4 - tris[near, 0]
        q = np.cross(start, a)
        h = np.cross(rays[:, None], b[None])
        det = np.einsum("rtk,tk->rt", h, a)
        with np.errstate(divide="ignore", invalid="ignore"):
            u = np.einsum("rtk,tk->rt", h, start) / det
            v = (rays @ q.T) / det
            t = np.einsum("tk,tk->t", b, q)[None] / det
            hit = (np.abs(det) > 1e-12) & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0) & (t < SHADE_REACH_M)
        first = np.where(hit, t, SHADE_REACH_M).min(axis=1, initial=SHADE_REACH_M)
        out[i] = (first / SHADE_REACH_M).mean()
    return out


def cockpit_shade(spec: NialCockpitSpec, mesh: Mesh, eye: Sequence[float] | np.ndarray) -> np.ndarray:
    """The light baked on the interior, an RGB share per vertex: corners and grooves dark, faces turned to the window or to the lamp over
    the pilot light, the walls falling off away from the window, and pools of light by the white segments."""
    ring, points = _Ring(spec), mesh.vertices - np.asarray(eye, dtype=float)
    corners = points[mesh.faces]
    normals = np.zeros_like(points)
    facet = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    for k in range(3):
        np.add.at(normals, mesh.faces[:, k], facet)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    # A curved surface's facets meet in one shade: the same place, facing nearly the same way.
    _, group = np.unique(np.round(points * 4e3), axis=0, return_inverse=True)
    order = np.argsort(group.ravel(), kind="stable")
    smooth = normals.copy()
    for members in np.split(order, np.flatnonzero(np.diff(group.ravel()[order])) + 1):
        alike = (normals[members] @ normals[members].T > 0.94).astype(float)
        smooth[members] = alike @ normals[members]
    smooth /= np.maximum(np.linalg.norm(smooth, axis=1, keepdims=True), 1e-12)
    key = np.round(np.hstack([points * 4e3, smooth * 50.0]))
    _, index, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
    at, face = points[index], smooth[index]
    # The thin inlay lies open and throws no shadow: the ends of its lines lie under its studs.
    inlay = np.array([m.name.endswith(("_amber", "_orange")) for m in mesh.materials])[mesh.face_material]
    lies_open = np.isin(np.arange(len(points)), mesh.faces[inlay])[index]
    shade = np.ones(len(at))
    shade[~lies_open] = _open_share(at[~lies_open], face[~lies_open], corners[~inlay]) ** 1.6

    def facing(light: np.ndarray) -> np.ndarray:
        way = light - at
        return np.clip(np.einsum("ij,ij->i", way, face) / np.linalg.norm(way, axis=1), 0.0, 1.0)

    window = _at(*spec.center_px, spec.window[1])
    lamp = np.array([0.0, 0.30, 0.10])
    px = at[:, :2] / np.maximum(-at[:, 2:], 0.05) * FOCAL_PX - np.array(spec.center_px)
    fade = 1.0 / (1.0 + (np.maximum(np.linalg.norm(px, axis=1) - spec.window[0], 0.0) / 330.0) ** 2)
    light = shade[:, None] * (0.03 + 0.17 * fade + 0.36 * fade * facing(window) + 0.62 * (0.12 + 0.88 * fade) * facing(lamp) ** 1.5)[:, None] * np.ones(3)
    for middle, _ in LIGHTS_DEG:
        away = np.linalg.norm(at - ring.point(678.0, middle, 0.012), axis=1)
        light += (shade * 0.5 / (1.0 + (away / 0.030) ** 2) ** 1.5)[:, None] * np.array([1.0, 0.93, 0.86])
    return np.clip(np.round(light, 3), 0.0, 1.0)[back.ravel()]


__all__ = ["FOCAL_PX", "LAMPS_DEG", "LIGHTS_DEG", "NIAL_COCKPIT", "NialCockpitSpec", "cockpit_interior", "cockpit_screens", "cockpit_shade", "window_ring"]

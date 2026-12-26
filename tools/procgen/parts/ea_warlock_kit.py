"""Ship's fittings at a ship's size, for the Warlock: pipes, masts, trusses, tanks, hatches, louvers, dishes, clamps, windows and
plating, each a few faces with a texture chart of its own.

A :class:`Kit` collects shapes; :meth:`Kit.meshes` hands them out by section. A shape is placed by a :class:`Place`: a point on a wall,
the way ``along`` it and the way ``out`` of it. Everything is sunk a little into the wall it stands on, and the faces that would lie
in the wall are left out, so nothing flickers and nothing floats.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from typing import NamedTuple

import numpy as np

from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style

SINK_M = 0.3  # how deep a fitting's foot stands in its wall
Vec = Sequence[float]


def unit(v: Vec) -> np.ndarray:
    v = np.asarray(v, dtype=float)
    return v / max(float(np.sqrt((v * v).sum())), 1e-12)


class Place(NamedTuple):
    """A point on a wall with its axes: ``along`` the wall, ``out`` of it, and ``across`` (which completes a right-handed frame)."""

    at: np.ndarray
    along: np.ndarray
    out: np.ndarray
    across: np.ndarray

    def point(self, a: float, h: float, b: float) -> np.ndarray:
        """The point ``a`` along, ``h`` out and ``b`` across."""
        return self.at + a * self.along + h * self.out + b * self.across

    def moved(self, a: float, h: float = 0.0, b: float = 0.0) -> Place:
        return self._replace(at=self.point(a, h, b))


def place(at: Vec, out: Vec, along: Vec) -> Place:
    n = unit(out)
    u = np.asarray(along, dtype=float)
    u = unit(u - n * float(u @ n))
    return Place(np.asarray(at, dtype=float), u, n, np.cross(u, n))


class Shape(NamedTuple):
    """Faces with a normal at each corner, their texture coordinates in meters and their paint. A ``solid`` one stops shots: a collision
    hull covers it."""

    tris: np.ndarray
    normals: np.ndarray
    uv: np.ndarray
    role: str
    solid: bool = False


def _flat(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n = n / np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
    return np.repeat(n[:, None], 3, axis=1)


def _facing(s: Shape) -> Shape:
    """The shape with every face wound the way its normals look."""
    wrong = (_flat(s.tris)[:, 0] * s.normals.mean(axis=1)).sum(axis=1) < 0.0
    tris, normals, uv = s.tris.copy(), s.normals.copy(), s.uv.copy()
    tris[wrong], normals[wrong], uv[wrong] = tris[wrong][:, ::-1], normals[wrong][:, ::-1], uv[wrong][:, ::-1]
    return Shape(tris, normals, uv, s.role)


def _polygons(rings: Sequence[np.ndarray], role: str, gap_m: float = 0.4) -> Shape:
    """Flat convex polygons, each wound to face out, laid out side by side in one chart."""
    tris, uv, u0 = [], [], 0.0
    for ring in rings:
        ring = np.asarray(ring, dtype=float)
        e = unit(ring[1] - ring[0])
        n = unit(np.cross(ring[1] - ring[0], ring[2] - ring[1]))
        f = np.cross(n, e)
        q = np.stack([(ring - ring[0]) @ e, (ring - ring[0]) @ f], axis=1)
        q -= q.min(axis=0)
        if q[:, 0].max() > q[:, 1].max():
            q = q[:, ::-1]
        q[:, 0] += u0
        u0 = float(q[:, 0].max()) + gap_m
        for k in range(1, len(ring) - 1):
            tris.append(ring[[0, k, k + 1]])
            uv.append(q[[0, k, k + 1]])
    out = np.array(tris)
    return Shape(out, _flat(out), np.array(uv), role)


def _round(rings: Sequence[np.ndarray], normals: Sequence[np.ndarray], lengths: Sequence[float], girth: float, role: str, closed: bool = True) -> Shape:
    """Bands between rings of as many points, smooth round the axis: band ``k`` runs from ring ``2k`` to ring ``2k + 1``, each with its
    own normals, laid flat one over the other."""
    tris, nor, uv, v0 = [], [], [], 0.0
    for k in range(len(rings) // 2):
        a, b, na, nb = rings[2 * k], rings[2 * k + 1], normals[2 * k], normals[2 * k + 1]
        count, long = len(a), lengths[k]
        for i in range(count if closed else count - 1):
            j = (i + 1) % count
            u = (girth * i / count, girth * (i + 1) / count)
            for corners in (((a, na, i, 0), (b, nb, i, 1), (b, nb, j, 1)), ((a, na, i, 0), (b, nb, j, 1), (a, na, j, 0))):
                p = np.array([c[0][c[2]] for c in corners])
                d = np.cross(p[1] - p[0], p[2] - p[0])
                if float(d @ d) < 1e-10:
                    continue
                tris.append(p)
                nor.append([c[1][c[2]] for c in corners])
                uv.append([(u[0] if c[2] == i else u[1], v0 + long * c[3]) for c in corners])
        v0 += long + 0.3
    return Shape(np.array(tris), np.array(nor), np.array(uv), role)


# --- solids on a wall ----------------------------------------------------------------------------------------------------------------
def slab(p: Place, long: float, wide: float, high: float, role: str, bevel: float = 0.0, sink: float = SINK_M, foot: bool = False) -> Shape:
    """A box standing on a wall, its middle at the place; ``bevel`` cuts its top's edges. ``foot`` draws its underside too, for one that
    stands free or over an edge."""
    a, b, c = 0.5 * long, 0.5 * wide, min(bevel, 0.45 * wide, 0.45 * long, 0.9 * high)
    corners = ((a, b), (-a, b), (-a, -b), (a, -b))
    low = [p.point(x, -sink, y) for x, y in corners]
    side = [p.point(x, high - c, y) for x, y in corners]
    top = [p.point(x - np.sign(x) * c, high, y - np.sign(y) * c) for x, y in corners]
    rings = [[low[i], low[(i + 1) % 4], side[(i + 1) % 4], side[i]] for i in range(4)]
    if c > 0.0:
        rings += [[side[i], side[(i + 1) % 4], top[(i + 1) % 4], top[i]] for i in range(4)]
    return _outward(_polygons([*rings, top, *([low] if foot else [])], role), p.point(0.0, 0.5 * high - 0.5 * sink, 0.0))


def _outward(s: Shape, middle: np.ndarray) -> Shape:
    """A convex shape's faces turned to look away from its middle."""
    wrong = ((s.tris.mean(axis=1) - middle) * s.normals[:, 0]).sum(axis=1) < 0.0
    tris, normals, uv = s.tris.copy(), s.normals.copy(), s.uv.copy()
    tris[wrong], uv[wrong], normals[wrong] = tris[wrong][:, ::-1], uv[wrong][:, ::-1], -normals[wrong]
    return Shape(tris, normals, uv, s.role)


def beam(a: Vec, b: Vec, wide: float, high: float, role: str, up: Vec = (0.0, 1.0, 0.0)) -> Shape:
    """A square bar from one point to another, without its ends (they stand in what it joins)."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    way = unit(b - a)
    n = np.asarray(up, dtype=float)
    n = n - way * float(n @ way)
    if float(n @ n) < 1e-4:
        n = np.array([1.0, 0.0, 0.0]) - way * way[0]
    n = unit(n)
    side = np.cross(way, n)
    offs = [0.5 * (sx * wide * side + sy * high * n) for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
    return _outward(_polygons([[a + offs[i], a + offs[(i + 1) % 4], b + offs[(i + 1) % 4], b + offs[i]] for i in range(4)], role), 0.5 * (a + b))


def plate(ring: Sequence[Vec], out: Vec, thick: float, role: str, sink: float = SINK_M) -> Shape:
    """A flat convex plate of any outline on a wall: ``ring`` is its foot's outline."""
    n = unit(out)
    ring = np.asarray(ring, dtype=float)
    low, top, count = ring - sink * n, ring + thick * n, len(ring)
    faces = [[low[i], low[(i + 1) % count], top[(i + 1) % count], top[i]] for i in range(count)]
    return _outward(_polygons([*faces, list(top)], role), ring.mean(axis=0) + 0.4 * (thick - sink) * n)


def lathe(p: Place, profile: Sequence[tuple[float, float]], sides: int, role: str, turn: float = 0.5) -> Shape:
    """A round solid whose axis stands on the wall: ``profile`` is (height, radius) from its foot, outside first. A profile that turns
    back down inside itself draws a bore."""
    angles = 2.0 * np.pi * (np.arange(sides) + turn) / sides
    c, s = np.cos(angles)[:, None], np.sin(angles)[:, None]
    radial = c * p.along + s * p.across
    rings, normals, lengths, girth = [], [], [], 0.0
    for (h0, r0), (h1, r1) in zip(profile, profile[1:], strict=False):
        run = float(hypot(h1 - h0, r1 - r0))
        if run < 1e-6:
            continue
        n = radial * ((h1 - h0) / run) + p.out * ((r0 - r1) / run)
        rings += [p.at + radial * r0 + p.out * h0, p.at + radial * r1 + p.out * h1]
        normals += [n, n]
        lengths.append(run)
        girth = max(girth, 2.0 * np.pi * max(r0, r1))
    shape = _round(rings, normals, lengths, girth, role)
    return _facing(shape)


def pipe(points: Sequence[Vec], radius: float, role: str, sides: int = 6, ends: bool = False) -> Shape:
    """A round pipe through points, mitred at each; its ends stand in what they join, or are closed with ``ends``."""
    pts = np.asarray(points, dtype=float)
    ways = [unit(b - a) for a, b in zip(pts, pts[1:], strict=False)]
    ref = np.array([0.0, 1.0, 0.0]) if abs(ways[0][1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    e = unit(np.cross(ways[0], ref))
    f = np.cross(ways[0], e)
    turn = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    ring = pts[0] + radius * (np.cos(turn)[:, None] * e + np.sin(turn)[:, None] * f)
    rings, normals, lengths = [], [], []
    for k, way in enumerate(ways):
        miter = unit(way + ways[k + 1]) if k + 1 < len(ways) else way
        end = pts[k + 1]
        ahead = ring + way * (((end - ring) @ miter) / float(way @ miter))[:, None]
        middle = pts[k] + way * ((ring - pts[k]) @ way)[:, None]
        n = ring - middle
        n = n / np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
        rings += [ring, ahead]
        normals += [n, n]
        lengths.append(float(np.sqrt(((end - pts[k]) ** 2).sum())))
        ring = ahead
    if ends:
        for at, ring, way in ((pts[0], rings[0], -ways[0]), (pts[-1], rings[-1], ways[-1])):
            rings += [ring, np.repeat(at[None], sides, axis=0)]
            normals += [np.repeat(way[None], sides, axis=0)] * 2
            lengths.append(radius)
    s = _round(rings, normals, lengths, 2.0 * np.pi * radius, role)
    return _facing(s)


def panes(places: Sequence[Place], long: float, high: float, role: str, proud: float = 0.12) -> Shape:
    """Lit windows: one small pane at each place, all sharing one spot of the texture."""
    a, b = 0.5 * long, 0.5 * high
    tris, uv = [], []
    corners = ((-a, -b), (a, -b), (a, b), (-a, b))
    flat = np.array([(x + a, y + b) for x, y in corners])
    for p in places:
        ring = np.array([p.point(x, proud, y) for x, y in corners])
        if float(np.cross(ring[1] - ring[0], ring[2] - ring[0]) @ p.out) < 0.0:
            ring = ring[::-1]
        for k in ((0, 1, 2), (0, 2, 3)):
            tris.append(ring[list(k)])
            uv.append(flat[list(k)])
    out = np.array(tris)
    return Shape(out, _flat(out), np.array(uv), role)


# --- the fittings --------------------------------------------------------------------------------------------------------------------
class Kit:
    """The shapes put on the ship so far."""

    def __init__(self) -> None:
        self.shapes: list[tuple[Shape, str]] = []

    def add(self, *shapes: Shape, section: str = "", solid: bool = False) -> None:
        """Puts shapes on the ship; ``section`` names their damage section where their own middle would lie in another, and ``solid`` says that
        shots stop at them."""
        self.shapes += [(s._replace(solid=s.solid or solid), section) for s in shapes if len(s.tris)]

    def mirrored(self, build: Callable[[Kit], None]) -> None:
        """Runs a builder for the starboard side and puts the same on the port side, mirrored."""
        side = Kit()
        build(side)
        for s, section in side.shapes:
            self.shapes.append((s, section))
            flip = np.array([-1.0, 1.0, 1.0])
            self.shapes.append((s._replace(tris=(s.tris * flip)[:, ::-1], normals=(s.normals * flip)[:, ::-1], uv=s.uv[:, ::-1]), section))

    @property
    def triangles(self) -> int:
        return sum(len(s.tris) for s, _ in self.shapes)

    def meshes(self, style: Style, section_at: Callable[[np.ndarray], np.ndarray], solid: bool = False) -> dict[str, Mesh]:
        """The shapes shots pass through, or the ``solid`` ones, as one mesh a section, each shape a chart."""
        middles = np.array([s.tris.reshape(-1, 3).mean(axis=0) for s, _ in self.shapes])
        named = section_at(middles)
        by: dict[str, list[Shape]] = {}
        for (shape, section), own in zip(self.shapes, named, strict=True):
            if shape.solid == solid:
                by.setdefault(section or str(own), []).append(shape)
        return {section: _mesh(shapes, style) for section, shapes in by.items()}

    # A pipe with its clamps.
    def line(self, points: Sequence[Vec], radius: float, role: str = "steel", out: Vec | None = None, every: float = 0.0, sides: int = 6, ends: bool = False) -> None:
        """A pipe; with ``out`` (the way off the wall) and ``every`` it is held by clamps that far apart."""
        self.add(pipe(points, radius, role, sides, ends))
        if out is None or every <= 0.0:
            return
        for a, b in zip(points, points[1:], strict=False):
            a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
            long = float(np.sqrt(((b - a) ** 2).sum()))
            count = int(long // every)
            for k in range(count):
                at = a + (b - a) * ((k + 0.5) / count)
                self.add(slab(place(at - unit(out) * (radius + 0.5), out, b - a), 0.9, 2.0 * radius + 1.2, 2.0 * radius + 0.8, "fitting"))

    def mast(self, p: Place, high: float, radius: float = 0.45, role: str = "steel", lean: float = 0.0) -> np.ndarray:
        """An antenna: a foot, a thick lower tube and a thin whip; returns its tip."""
        foot, middle = p.point(0.0, 0.0, 0.0), p.point(lean * 0.45 * high, 0.45 * high, 0.0)
        tip = p.point(lean * high, high, 0.0)
        self.add(lathe(p, [(-SINK_M, 3.2 * radius), (0.7, 3.2 * radius), (1.1, 1.8 * radius), (1.1, 0.0)], 8, "fitting"),
                 pipe([foot, middle], radius, role, 6), pipe([middle, tip], 0.55 * radius, role, 4, ends=True))
        self.add(lathe(place(middle, middle - foot, p.along), [(-0.8, 0.0), (-0.8, 1.7 * radius), (0.8, 1.7 * radius), (0.8, 0.0)], 6, "fitting"))
        return tip

    def girder(self, a: Vec, b: Vec, up: Vec, wide: float, high: float, bay: float, member: float, role: str = "steel") -> None:
        """A lattice girder: four chords, posts and a diagonal a bay on each side."""
        a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        way = unit(b - a)
        n = np.asarray(up, dtype=float)
        n = unit(n - way * float(n @ way))
        side = np.cross(way, n)
        long = float(np.sqrt(((b - a) ** 2).sum()))
        bays = max(1, int(round(long / bay)))
        corner = [0.5 * (sx * wide * side + sy * high * n) for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
        for c in corner:
            self.add(beam(a + c, b + c, member, member, role, n))
        for k in range(bays + 1):
            at = a + way * (long * k / bays)
            for i in range(4):
                thin = 0.8 - 0.12 * (i % 2)  # neighbours meet at a corner, so no two share a plane
                self.add(beam(at + corner[i], at + corner[(i + 1) % 4], thin * member, thin * member, role, way))
        for k in range(bays):
            p, q = a + way * (long * k / bays), a + way * (long * (k + 1) / bays)
            for i in range(4):
                c, d = corner[i], corner[(i + 1) % 4]
                self.add(beam(p + (c if k % 2 else d), q + (d if k % 2 else c), (0.56 - 0.12 * (k % 2)) * member, (0.56 - 0.12 * (k % 2)) * member, role, way))

    def tank(self, p: Place, long: float, radius: float, role: str = "tank", straps: int = 2, sides: int = 12) -> None:
        """A pressure tank lying along the wall on its saddles, domed at both ends, with a red band, straps and a valve."""
        half = 0.5 * long - 0.55 * radius
        axis = Place(p.point(0.0, radius + 0.4, 0.0), p.out, p.along, np.cross(p.out, p.along))
        dome = [(half + 0.55 * radius * s, radius * c) for s, c in ((0.0, 1.0), (0.62, 0.785), (1.0, 0.0))]
        self.add(lathe(axis, [(-h, r) for h, r in dome[::-1]] + dome, sides, role))
        for k in range(straps):
            at = (k + 0.5) / straps * 2.0 * half - half
            self.add(lathe(axis.moved(0.0, at), [(-0.45, radius - 0.1), (-0.45, radius + 0.22), (0.45, radius + 0.22), (0.45, radius - 0.1)], sides, "fitting" if k else "trim_red"),
                     slab(p.moved(at), 1.3, 1.5 * radius, 0.55 * radius, "fitting"))
        self.add(lathe(p.moved(0.6 * half, 2.0 * radius + 0.2), [(0.0, 0.7), (0.9, 0.7), (0.9, 1.1), (1.3, 1.1), (1.3, 0.0)], 6, "fitting"))

    def hatch(self, p: Place, radius: float, role: str = "hull_panel", sides: int = 12) -> None:
        """A round hatch: a rim, a lid a little lower, its hinge, its wheel and a step."""
        self.add(lathe(p, [(-SINK_M, radius), (0.8, radius), (1.0, radius - 0.2), (1.0, radius - 0.75), (0.4, radius - 0.75)], sides, "fitting"),
                 lathe(p, [(0.45, radius - 0.7), (0.45, 0.42 * radius), (0.85, 0.36 * radius), (0.85, 0.0)], sides, role),
                 slab(p.moved(radius - 0.4), 1.5, 0.7 * radius, 1.4, "fitting"),
                 lathe(p.moved(0.0, 0.85), [(0.0, 0.5), (0.6, 0.5), (0.6, 0.0)], 6, "steel"))

    def box_hatch(self, p: Place, long: float, wide: float, role: str = "hull_panel") -> None:
        """A square access hatch: a frame, its lid and two latches."""
        t = 0.6
        for s in (-1.0, 1.0):
            self.add(slab(p.moved(0.0, 0.0, s * (0.5 * wide - 0.5 * t)), long, t, 0.7, "fitting"), slab(p.moved(s * (0.5 * long - 0.5 * t)), t, wide - 2.0 * t, 0.72, "fitting"),
                     slab(p.moved(s * 0.25 * long, 0.35, 0.5 * wide - 1.4), 0.9, 0.5, 0.35, "steel"))
        self.add(slab(p, long - 2.0 * t - 0.5, wide - 2.0 * t - 0.5, 0.35, role))

    def louver(self, p: Place, long: float, wide: float, pitch: float = 1.6, deep: float = 0.9, role: str = "steel") -> None:
        """A vent: a frame round leaning slats, dark behind. ``long`` runs along the wall, the slats across it."""
        t = 0.7
        self.add(slab(p, long, wide, 0.12, "bore_lip"))
        for s in (-1.0, 1.0):
            self.add(slab(p.moved(0.0, 0.0, s * (0.5 * wide - 0.5 * t)), long, t, deep + 0.2, "fitting"), slab(p.moved(s * (0.5 * long - 0.5 * t)), t, wide - 2.0 * t, deep + 0.22, "fitting"))
        count = max(2, int((long - 2.0 * t) / pitch))
        step = (long - 2.0 * t) / count
        b = 0.5 * wide - t + 0.05
        for k in range(count):
            at = -0.5 * long + t + (k + 0.5) * step
            low, high = at - 0.35 * step, at + 0.35 * step
            front = [p.point(low, 0.05, -b), p.point(high, deep, -b), p.point(high, deep, b), p.point(low, 0.05, b)]
            back = [q + 0.18 * p.along for q in front]
            faces = [front, back[::-1], [front[1], back[1], back[2], front[2]]]
            shape = _polygons(faces, role)
            tris, nor, uv = shape.tris.copy(), shape.normals.copy(), shape.uv.copy()
            for i in range(len(tris)):  # the slat's face looks back along the wall, its back ahead, its lip outward
                want = -p.along if i < 2 else p.along if i < 4 else p.out
                if float(nor[i, 0] @ want) < 0.0:
                    tris[i], nor[i], uv[i] = tris[i][::-1].copy(), -nor[i], uv[i][::-1].copy()
            self.add(Shape(tris, nor, uv, role))

    def dish(self, foot: Place, aim: Vec, radius: float, standoff: float, role: str = "hull_panel", sides: int = 24) -> None:
        """A big parabolic dish on a gimbal: a thin rim, ribs behind it, a tripod and its feed, on a lattice foot."""
        way = unit(aim)
        deep = 0.36 * radius
        hub = foot.at + foot.out * standoff
        face = place(hub + way * 2.2, way, foot.along if abs(float(way @ foot.along)) < 0.9 else foot.out)
        steps = (0.0, 0.3, 0.58, 0.8, 1.0)
        inside = [(deep * s * s + 0.45, radius * s) for s in steps]
        outside = [(deep * s * s, radius * s) for s in steps]
        self.add(_smooth_bowl(face, inside, sides, role, True), _smooth_bowl(face, outside, sides, "fitting", False),
                 lathe(face, [(deep - 0.05, radius), (deep - 0.05, radius + 0.25), (deep + 0.5, radius + 0.25), (deep + 0.5, radius - 0.02)], sides, "steel"))
        for k in range(8):  # the ribs behind the bowl
            t = 2.0 * np.pi * (k + 0.5) / 8
            r = np.cos(t) * face.along + np.sin(t) * face.across
            pts = [face.at + r * (radius * s) + way * (deep * s * s - 0.35) for s in (0.12, 0.5, 0.97)]
            self.add(beam(pts[0], pts[1], 0.5, 0.9, "steel", way), beam(pts[1], pts[2], 0.45, 0.7, "steel", way))
        self.add(lathe(face, [(-2.2, 1.9), (0.3, 1.9), (0.3, 0.0)], 10, "fitting"), lathe(face, [(0.4, 1.0), (1.8, 0.8), (1.8, 0.0)], 8, "fitting"))
        focus = face.at + way * (1.05 * radius)
        for k in range(3):
            t = 2.0 * np.pi * (k + 0.25) / 3
            r = np.cos(t) * face.along + np.sin(t) * face.across
            self.add(pipe([face.at + r * (0.74 * radius) + way * (deep * 0.55 + 0.3), focus], 0.22, "steel", 4))
        head = place(focus, way, face.along)
        self.add(lathe(head, [(-1.6, 0.0), (-1.6, 0.9), (-0.4, 1.3), (0.8, 1.3), (1.4, 0.5), (1.4, 0.0)], 8, "fitting"))
        # The gimbal's fork and the lattice foot under it.
        for s in (-1.0, 1.0):
            at = hub + face.across * (s * 2.6)
            self.add(beam(at - foot.out * 3.0, at + foot.out * 1.2, 1.1, 2.2, "fitting", face.along))
        self.add(pipe([hub - face.across * 3.4, hub + face.across * 3.4], 0.9, "steel", 8))
        self.add(lathe(foot.moved(0.0, standoff - 3.4), [(-0.6, 3.6), (0.6, 3.6), (0.6, 0.0)], 12, "fitting"))
        self.girder(foot.at - foot.out * 0.4, foot.at + foot.out * (standoff - 3.6), foot.along, 4.6, 4.6, 4.2, 0.55)

    def plating(self, p: Place, long: float, wide: float, seed: int, cover: float = 0.35, keep: Sequence[tuple[float, float, float, float]] = (), high: tuple[float, float] = (0.3, 0.7),
                size: tuple[float, float] = (5.0, 22.0), parts: float = 0.3, roles: Sequence[str] = ("hull_panel", "hull_panel", "fitting")) -> None:
        """Raised plates and small boxes over a wall, in the Omega's mix of sizes: plates of 5 to 22 m, and on about a third of the count small
        boxes and rails. ``keep`` lists what stays clear (a and b from, to, from the middle)."""
        rng = np.random.Generator(np.random.PCG64(seed))
        taken = [np.array(k, dtype=float) for k in keep]
        filled, tries, goal = 0.0, 0, cover * long * wide
        while filled < goal and tries < 900:
            tries += 1
            small = rng.random() < parts
            a = (size[0] + (size[1] - size[0]) * rng.random() ** 2) if not small else 1.6 + 4.5 * rng.random()
            b = a * (0.3 + 0.5 * rng.random())
            if rng.random() < 0.3:
                a, b = b, a
            a, b = round(min(a, 0.9 * long), 1), round(min(b, 0.8 * wide), 1)
            x, y = round((rng.random() - 0.5) * (long - a - 1.0), 1), round((rng.random() - 0.5) * (wide - b - 1.0), 1)
            box = np.array([x - 0.5 * a - 0.6, x + 0.5 * a + 0.6, y - 0.5 * b - 0.6, y + 0.5 * b + 0.6])
            if any(box[0] < t[1] and t[0] < box[1] and box[2] < t[3] and t[2] < box[3] for t in taken):
                continue
            taken.append(box)
            filled += a * b
            tall = round(high[0] + (high[1] - high[0]) * float(rng.random()), 2) if not small else round(0.6 + 1.4 * float(rng.random()), 2)
            self.add(slab(p.moved(x, 0.0, y), a, b, tall, str(roles[int(rng.integers(len(roles)))]) if not small else "fitting", bevel=0.25 if a * b > 60.0 else 0.0))

    def windows(self, p: Place, long: float, seed: int, pitch: float = 3.4, size: tuple[float, float] = (1.5, 0.8), rows: int = 1, row_m: float = 2.6, lit: float = 0.6, role: str = "pane") -> None:
        """Rows of small lit windows along a wall, some dark."""
        rng = np.random.Generator(np.random.PCG64(seed))
        count = int(long // pitch)
        spots = [p.moved((k - 0.5 * (count - 1)) * pitch, 0.0, (r - 0.5 * (rows - 1)) * row_m) for r in range(rows) for k in range(count)]
        lights = rng.random(len(spots)) < lit
        on, off = [s for s, x in zip(spots, lights, strict=True) if x], [s for s, x in zip(spots, lights, strict=True) if not x]
        if on:
            self.add(panes(on, *size, role))
        if off:
            self.add(panes(off, *size, "bore_lip"))


def _smooth_bowl(p: Place, profile: Sequence[tuple[float, float]], sides: int, role: str, inside: bool) -> Shape:
    """A bowl with smooth shading both ways: its inside (looking out along the axis) or its back."""
    angles = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    radial = np.cos(angles)[:, None] * p.along + np.sin(angles)[:, None] * p.across
    slopes = []
    for k in range(len(profile)):
        (h0, r0), (h1, r1) = profile[max(k - 1, 0)], profile[min(k + 1, len(profile) - 1)]
        n = np.array([-(h1 - h0), r1 - r0]) if k else np.array([0.0, 1.0])
        slopes.append(n / float(hypot(n[0], n[1])))
    rings, normals, lengths = [], [], []
    sign = 1.0 if inside else -1.0
    for k in range(len(profile) - 1):
        for i in (k, k + 1):
            h, r = profile[i]
            rings.append(p.at + radial * r + p.out * h)
            normals.append(sign * (radial * slopes[i][0] + p.out * slopes[i][1]))
        lengths.append(float(hypot(profile[k + 1][0] - profile[k][0], profile[k + 1][1] - profile[k][1])))
    s = _round(rings, normals, lengths, 2.0 * np.pi * profile[-1][1], role)
    return _facing(s)


def _mesh(shapes: Sequence[Shape], s: Style) -> Mesh:
    names = sorted({x.role for x in shapes})
    index = {r: k for k, r in enumerate(names)}
    tris = np.concatenate([x.tris for x in shapes])
    normals = np.concatenate([x.normals for x in shapes])
    role = np.concatenate([np.full(len(x.tris), index[x.role]) for x in shapes])
    chart = np.concatenate([np.full(len(x.tris), k, dtype=np.int64) for k, x in enumerate(shapes)])
    uv = np.concatenate([x.uv for x in shapes])
    corners = np.concatenate([tris.reshape(-1, 3), normals.reshape(-1, 3)], axis=1)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-3), np.round(corners[:, 3:] / 0.02), np.repeat(chart, 3)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    return Mesh(corners[first, :3], faces.reshape(-1, 3), role, tuple(s.material(r) for r in names), chart, uv, vertex_normal=corners[first, 3:])


__all__ = ["Kit", "Place", "Shape", "beam", "lathe", "panes", "pipe", "place", "plate", "slab", "unit"]

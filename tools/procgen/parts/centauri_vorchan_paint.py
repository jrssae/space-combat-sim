"""What the Centauri Vorchan wears over its base coat (docs/assets-capital/ships/centauri_vorchan.md): the plum planks, the gold trim
and the emblem. All of it is drawn here as distances on the hull; nothing is copied from a picture.

* **Planks** (:class:`Boards`): long narrow plates in staggered rows, each a shade of its own. On the wings the rows fan out from a
  point far ahead of them on the center line (the middle of their trailing edge's circle), so they follow the wing's curve; on the
  fins they lie level, on the beak they run back from its tip, elsewhere along the hull.
* **Trim**: a gold-bronze band along the fins' two curved edges, the slot in the beak's lip, a band over each hump's lip and a burst of
  gold tongues on each wing's root.
* **Emblem**: a dot over a comma with a broad hollow-topped shoulder, on both faces of the fins (its tail aft) and on the beak.
* **Light**: the strips in the pods' fronts and the walls behind the engines' louvers are panels lit by a lamp that gives back their
  paint (:func:`lights`), so a wire lattice and a hot middle are painted and blur with the distance as any paint does.

Frames: the Vorchan's own (304 m; x to starboard, y up, z aft). The covers fold port onto starboard, so a port twin wears its pair's.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.portable_math import hypot
from ..core.seams import Feature, Relief, SeamLayout, _keyed_hash, _smooth
from ..core.textures import Marking
from . import centauri_vorchan_source as source

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
CHUNK = 150_000  # points a polyline's distance is taken for at once


@dataclass(frozen=True)
class Planks:
    """How the planks are drawn: their length and width (m), the plank to plate shade change (``tone``, a share of the paint),
    the share painted in the second plum (``second``) and how much darker the darkest scattered planks are (``dark``)."""

    long_m: float = 26.0
    wide_m: float = 3.2
    tone: float = 0.12
    second: float = 0.3
    dark: float = 0.25
    dark_share: float = 0.12
    sheen: float = 0.06


FAN, LEVEL, AROUND, ALONG = "fan", "level", "around", "along"
LAID = {"wing_r": FAN, "wing_root": FAN, "fin_top": LEVEL, "fin_keel": LEVEL, "beak": AROUND, "hump_r": ALONG, "tail": ALONG, "pontoon_r": ALONG,
        "neck_blocks_r": ALONG}
SMALLER = {"beak": 0.62, "hump_r": 0.7, "tail": 0.7, "pontoon_r": 0.6, "neck_blocks_r": 0.5}  # the planks' size on the smaller parts
BEAK_AXIS_Y, BEAK_R = -3.0, 22.0  # the beak's planks run round this line, spaced as at this radius
NARROWEST = 0.5  # towards the beak's tip, planks narrowed to this share of their width join two by two
BLEND_M = 0.6  # a plank's shade fades out over this towards its edges, so no edge steps along the texels
SEAM_DARK = 0.5  # how dark a plank's seam is painted, of the style's own; above half the seams would also be rougher, with a hard edge
SEAM_WIDE = 1.9  # a seam's width, of the style's own: wide enough that one running across the texels does not break into dots
FAN_R = 150.0  # the wing's planks are ``wide_m`` wide this far from the fan's middle


def _board(p: np.ndarray, n: np.ndarray, laid: str, long_m: float, wide_m: float) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """The plank each point lies on (a key) and its distance to the plank's nearest edge, with the point's place along and across."""
    x = np.abs(p[:, 0])
    chart = np.zeros(len(p), dtype=np.int64)
    wide = np.full(len(p), wide_m)
    scale = np.ones(len(p))  # the meters a step across is here, over ``wide_m``
    if laid == FAN:
        cx, cz, _ = source.table()["arcs"]["wing_fan"]
        dx, dz = x - cx, p[:, 2] - cz
        radius = hypot(dx, dz)
        along, across = radius, np.arctan2(dx, dz) * FAN_R
        scale = radius / FAN_R
        chart = (n[:, 1] > 0.0).astype(np.int64)
    elif laid == LEVEL:
        along, across = p[:, 2], np.abs(p[:, 1])
        chart = (n[:, 0] > 0.0).astype(np.int64)
    elif laid == AROUND:
        turn = np.arctan2(x, p[:, 1] - BEAK_AXIS_Y)
        along, across = p[:, 2], turn * BEAK_R
        scale = np.maximum(hypot(x, p[:, 1] - BEAK_AXIS_Y) / BEAK_R, 0.06)
        joined = np.clip(np.ceil(np.log2(NARROWEST / scale)), 0.0, 4.0)
        wide = wide_m * 2.0**joined
        chart = joined.astype(np.int64)
    else:  # along the hull, across whichever way the face is widest
        flat = np.abs(n[:, 1]) > np.abs(n[:, 0])
        along, across = p[:, 2], np.where(flat, x, p[:, 1])
        chart = flat.astype(np.int64) + 2 * (p[:, 1] > 0.0)
    row = np.floor(across / wide).astype(np.int64)
    rowed = (row + 4096) * 16 + chart
    start = _keyed_hash(rowed, 71) * long_m  # every row starts at a place of its own
    cell = np.floor((along + start) / long_m).astype(np.int64)
    key = (rowed * 65536 + cell + 1024).astype(np.int64)
    # Each board splits in two at a place of its own, so their lengths differ.
    inside = along + start - cell * long_m
    at = (0.35 + 0.3 * _keyed_hash(key, 73)) * long_m
    first = inside < at
    edge_along = np.where(first, np.minimum(inside, at - inside), np.minimum(inside - at, long_m - inside))
    v = across - row * wide
    edge_across = np.minimum(v, wide - v) * scale
    return key * 2 + first, np.minimum(edge_along, edge_across), along, across


@dataclass(frozen=True)
class Boards(Feature):
    """Planks in staggered rows: a seam round each, its own shade and sheen, a few darker."""

    laid: str = ALONG
    planks: Planks = Planks()
    shades: bool = False  # the shades alone (level 3) or the seams alone (level 2)

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        key, edge, _, _ = _board(p, n, self.laid, self.planks.long_m, self.planks.wide_m)
        if self.shades:
            inside = np.clip(edge / BLEND_M, 0.0, 1.0)
            out.tint *= 1.0 + inside * self.planks.tone * (2.0 * _keyed_hash(key, 401) - 1.0)
            out.tint *= 1.0 - inside * self.planks.dark * (_keyed_hash(key, 503) < self.planks.dark_share)
            out.rough += self.planks.sheen * (2.0 * _keyed_hash(key, 607) - 1.0)
            return
        s = _smooth(1.0 - edge / (0.5 * line_m * self.width))
        out.height -= depth_m * self.depth * s
        out.line[:] = np.maximum(out.line, self.dark * s)


def _sized(key: str, planks: Planks) -> Planks:
    k = SMALLER.get(key, 1.0)
    return dataclasses.replace(planks, long_m=k * planks.long_m, wide_m=k * planks.wide_m)


def layout(key: str, planks: Planks) -> SeamLayout:
    """The planks a module is drawn with."""
    mine = _sized(key, planks)
    return SeamLayout.of([Boards(level=2, dark=SEAM_DARK, width=SEAM_WIDE, depth=0.6, laid=LAID[key], planks=mine), Boards(level=3, laid=LAID[key], planks=mine, shades=True, depth=0.0, dark=0.0)])


# --- covers: how much of a paint lies on each point, 0..1 ---------------------------------------------------------------------------
def second_plum(key: str, planks: Planks) -> Cover:
    """The planks painted in the second plum, some of them thinly."""
    mine = _sized(key, planks)

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        board, edge, _, _ = _board(p, n, LAID[key], mine.long_m, mine.wide_m)
        return np.where(_keyed_hash(board, 211) < mine.second, 0.35 + 0.65 * _keyed_hash(board, 223), 0.0) * np.clip(edge / BLEND_M, 0.0, 1.0)

    return cover


def _edge_distance(a: np.ndarray, b: np.ndarray, line: np.ndarray) -> np.ndarray:
    """The distance of the points (a, b) from a polyline."""
    out = np.empty(len(a))
    start, step = line[:-1], np.diff(line, axis=0)
    size = np.maximum((step**2).sum(axis=1), 1e-12)
    for k in range(0, len(a), CHUNK):
        q = np.column_stack([a[k : k + CHUNK], b[k : k + CHUNK]])
        best = np.full(len(q), np.inf)
        for s, d, l2 in zip(start, step, size, strict=True):
            t = np.clip(((q[:, 0] - s[0]) * d[0] + (q[:, 1] - s[1]) * d[1]) / l2, 0.0, 1.0)
            best = np.minimum(best, (q[:, 0] - s[0] - t * d[0]) ** 2 + (q[:, 1] - s[1] - t * d[1]) ** 2)
        out[k : k + CHUNK] = np.sqrt(best)
    return out


@functools.lru_cache(maxsize=4)
def _outline(name: str) -> np.ndarray:
    """One of the measured edges as a polyline: (height or reach, z)."""
    return np.asarray(source.table()["arcs"][name], dtype=float)


def _soft(inside_m: np.ndarray, soft_m: float = 0.4) -> np.ndarray:
    """1 where ``inside_m`` is above zero, over a soft edge."""
    return np.clip(0.5 + inside_m / (2.0 * soft_m), 0.0, 1.0)


TIP_HEIGHT_M = 123.5  # above this a fin's outlines follow its top edge alone, so both belong to the trailing one
TIP_M = 4.0  # a fin is gold throughout where less than this lies between its two bands


@functools.lru_cache(maxsize=1)
def _fin_edges() -> tuple[np.ndarray, np.ndarray]:
    """A fin's leading and trailing edges as (height, z), the trailing one carried along the top to the tip."""
    lead, trail = _outline("fin_lead"), _outline("fin_trail")
    top = lead[:, 0] > TIP_HEIGHT_M
    return lead[~top], np.concatenate([trail, lead[top][::-1], lead[~top][-1:]])


def fin_trim(lead_m: float, trail_m: float) -> Cover:
    """The band along a fin's leading and trailing edges, and all of its tip, where they meet."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        height, z = np.abs(p[:, 1]), p[:, 2]
        lead, trail = (_edge_distance(height, z, edge) for edge in _fin_edges())
        tip = lead_m + trail_m + TIP_M - lead - trail
        return np.maximum(np.maximum(_soft(lead_m - lead), _soft(trail_m - trail)), _soft(tip) * (height > 60.0))

    return cover


def _bow(a: tuple[float, float], b: tuple[float, float], c: tuple[float, float], d: tuple[float, float], steps: int = 12) -> np.ndarray:
    """A curve from ``a`` to ``d`` pulled towards ``b`` and ``c`` (a cubic Bezier), its last point left for the next curve."""
    t = np.linspace(0.0, 1.0, steps, endpoint=False)[:, None]
    a, b, c, d = (np.asarray(q, dtype=float) for q in (a, b, c, d))
    return (1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t**2 * c + t**3 * d


@functools.lru_cache(maxsize=1)
def _comma() -> np.ndarray:
    """The emblem's body as a closed outline, its height from -1 to 1: a broad shoulder with a hollow top, tapering to a point."""
    near, far, tail = (-0.36, 0.34), (0.56, 0.6), (-0.46, -1.0)
    ring = np.concatenate([_bow(near, (-0.1, 0.12), (0.3, 0.2), far), _bow(far, (0.74, -0.02), (0.3, -0.72), tail), _bow(tail, (0.08, -0.55), (0.1, -0.12), near)])
    return np.concatenate([ring, ring[:1]])


def _dot_and_comma(u: np.ndarray, v: np.ndarray, size: float) -> np.ndarray:
    """The emblem: a dot over a comma's broad shoulder; ``size`` is its height (m), ``u`` across towards the bulge and ``v`` up from its
    middle."""
    s = size / 2.0
    out = np.zeros(len(u))
    near = np.flatnonzero(np.maximum(np.abs(u), np.abs(v)) < 1.2 * s)
    if not len(near):
        return out
    a, b, line = u[near] / s, v[near] / s, _comma()
    inside = np.zeros(len(near), dtype=bool)
    for (x0, y0), (x1, y1) in zip(line[:-1], line[1:], strict=True):
        crosses = (y0 > b) != (y1 > b)
        inside ^= crosses & (a < x0 + (b - y0) * (x1 - x0) / (y1 - y0 if y1 != y0 else 1.0))
    body = _edge_distance(a, b, line) * np.where(inside, s, -s)
    dot = (DOT[2] - hypot(a - DOT[0], b - DOT[1])) * s
    out[near] = np.maximum(_soft(dot), _soft(body))
    return out


DOT = (-0.16, 0.74, 0.24)  # the dot's middle and radius, of half the emblem's height
FIN_EMBLEM_Y, FIN_EMBLEM_M = 76.0, 26.0  # its middle's height on a fin, halfway between the edges, and its size
BEAK_EMBLEM_Z, BEAK_EMBLEM_M = 13.5, 11.0


def fin_emblem(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    lead, trail = (_outline(edge) for edge in ("fin_lead", "fin_trail"))
    middle = 0.5 * (float(np.interp(FIN_EMBLEM_Y, lead[:, 0], lead[:, 1])) + float(np.interp(FIN_EMBLEM_Y, trail[:, 0], trail[:, 1])))
    return _dot_and_comma(middle - p[:, 2], np.abs(p[:, 1]) - FIN_EMBLEM_Y, FIN_EMBLEM_M)


def beak_emblem(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """On the beak's back over its tip, its dot aft and its bulge to starboard."""
    return _dot_and_comma(p[:, 0], p[:, 2] - BEAK_EMBLEM_Z, BEAK_EMBLEM_M) * (n[:, 1] > 0.15)


@functools.lru_cache(maxsize=1)
def _lip() -> np.ndarray:
    """The slot in the beak's lip by z: (z, lowest, highest, the reach it starts at), from the ribs that stand in it."""
    ribs = sorted((e["box"] for e in source.entries() if e["name"] == "lip_rib"), key=lambda b: b[2] + b[5])
    return np.array([(0.5 * (b[2] + b[5]), b[1], b[4], b[0]) for b in ribs])


def beak_lip(grow_m: float = 0.5) -> Cover:
    """The slot in the beak's lower lip and a rim round it."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        lip = _lip()
        z = p[:, 2]
        low, high = np.interp(z, lip[:, 0], lip[:, 1]), np.interp(z, lip[:, 0], lip[:, 2])
        inside = np.minimum(p[:, 1] - low, high - p[:, 1]) + grow_m
        ends = np.minimum(z - lip[0, 0], lip[-1, 0] - z) + 1.5
        return _soft(np.minimum(inside, ends)) * (np.abs(p[:, 0]) > np.interp(z, lip[:, 0], lip[:, 3]) - 4.0)

    return cover


def hump_band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A band over each hump behind its lip."""
    lip, middle = 203.8, (19.8, 15.0)
    outside = (np.abs(p[:, 0]) - middle[0]) * n[:, 0] * np.sign(p[:, 0]) + (p[:, 1] - middle[1]) * n[:, 1] > 0.0
    return _soft(np.minimum(p[:, 2] - lip - 3.2, lip + 7.4 - p[:, 2])) * outside


def root_burst(tongues: tuple[tuple[float, float, float], ...]) -> Cover:
    """Gold tongues on the wing's top from its root, behind the pods: each an angle from straight out towards the stern (degrees), a
    length and a width at the root (m), tapering to a point."""
    root = np.array([32.0, 214.0])

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        dx, dz = np.abs(p[:, 0]) - root[0], p[:, 2] - root[1]
        best = np.zeros(len(p))
        for angle, length, width in tongues:
            turn = np.radians(angle)
            along, across = dx * np.cos(turn) + dz * np.sin(turn), -dx * np.sin(turn) + dz * np.cos(turn)
            best = np.maximum(best, _soft(np.minimum(0.5 * width * (1.0 - along / length) - np.abs(across), along + 8.0)))
        return best * (n[:, 1] > 0.2)

    return cover


# --- the lit panels -----------------------------------------------------------------------------------------------------------------
LATTICE_M, WIRE_M = 1.68, 0.42  # the lattice before a pod's strip: its wires' spacing along the strip and their width
LAMP_AWAY_M, LAMP_REACH_M = 400.0, 40000.0  # a panel's lamp stands so far off that it lights all of the panel alike


def strip_lattice(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The slanted wires across a pod's strip."""
    x, y = np.abs(p[:, 0]), p[:, 1]
    away = [np.abs((q / LATTICE_M + 0.5) % 1.0 - 0.5) * LATTICE_M / np.sqrt(2.0) for q in (x + y, x - y)]
    return _soft(0.5 * WIRE_M - np.minimum(*away), 0.16)


def throat_glow(wide: float) -> Cover:
    """The glow on an engine's back wall: full in its middle, gone ``wide`` of the way to its edges and beyond."""
    (x0, y0), (x1, y1) = THROAT_M

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        u, v = (np.abs(p[:, 0]) - 0.5 * (x0 + x1)) / (0.5 * (x1 - x0)), (p[:, 1] - 0.5 * (y0 + y1)) / (0.5 * (y1 - y0))
        return np.exp(-((u / wide) ** 2) - (0.8 * v / wide) ** 2)

    return cover


THROAT_M = ((15.51, -4.04), (46.14, 4.03))  # an engine's back wall, its far corners


def lights(strip: float, throat: float, deep: tuple[float, float, float], hot: tuple[float, float, float], k: float = 1.0) -> tuple[tuple[str, Marking], ...]:
    """The lit panels' paint and lamps: how strongly a strip and an engine's wall glow, and the wall's paints round its middle and in it."""
    out = []
    for side in ("_r", "_l"):
        for name, way, strength in ((f"strip{side}", 1.0, strip), (f"throat{side}", -1.0, throat)):
            at = (0.0, 0.0, -way * k * LAMP_AWAY_M)
            lamp = Marking.flood(name, at, (0.0, 0.0, way), 80.0, 70.0, k * LAMP_REACH_M, (1.0, 1.0, 1.0), strength)
            out.append((name, lamp))
        out += [(f"strip{side}", Marking.paint(f"strip{side}", (0.05, 0.05, 0.055), _grown(strip_lattice, k), placed=True)),
                (f"throat{side}", Marking.paint(f"throat{side}", deep, _grown(throat_glow(0.85), k), placed=True)),
                (f"throat{side}", Marking.paint(f"throat{side}", hot, _grown(throat_glow(0.42), k), placed=True))]
    return tuple(out)


def _grown(cover: Cover, k: float) -> Cover:
    """A cover for the hull ``k`` times as big."""
    return cover if k == 1.0 else lambda p, n: cover(p / k, n)


@dataclass(frozen=True)
class Trim:
    """How much gold the hull wears: the fins' bands (m) and the wing root's tongues."""

    lead_m: float = 5.0
    trail_m: float = 3.4
    tongues: tuple[tuple[float, float, float], ...] = ((62.0, 70.0, 9.0), (30.0, 34.0, 8.0), (4.0, 26.0, 7.0), (-18.0, 18.0, 6.0))


def markings(planks: Planks, trim: Trim, plum: tuple[float, float, float], gold: tuple[float, float, float], emblem: tuple[float, float, float],
             k: float = 1.0) -> tuple[tuple[str, Marking], ...]:
    """Every paint laid over the base coat, by the module it belongs to; a starboard module's lies on its port twin too."""
    coats: list[tuple[str, tuple[float, float, float], Cover]] = [(key, plum, second_plum(key, planks)) for key in LAID]
    for fin in ("fin_top", "fin_keel"):
        coats += [(fin, gold, fin_trim(trim.lead_m, trim.trail_m)), (fin, emblem, fin_emblem)]
    coats += [("beak", gold, beak_lip()), ("beak", emblem, beak_emblem), ("hump_r", gold, hump_band)]
    coats += [(wing, gold, root_burst(trim.tongues)) for wing in ("wing_r", "wing_root")]
    out = []
    for key, color, cover in coats:
        for name in (key, f"{key[:-2]}_l") if key.endswith("_r") else (key,):
            out.append((name, Marking.paint(name, color, _grown(cover, k), placed=True)))
    return tuple(out)


__all__ = ["Boards", "Planks", "Trim", "layout", "lights", "markings"]

"""What a generator paints onto a hull in world space: bands, stencilled text, decals, window rows, floods and soot, and the
stroke font the text is drawn in. ``core/textures.py`` bakes them into the colour and glow maps."""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from typing import Any

import numpy as np

from . import hull_decals
from .geometry import unit
from ..styles import _hash01

Vec3 = tuple[float, float, float]


# --- the stroke font --------------------------------------------------------------------------
# Glyphs on a 4 wide by 6 tall grid, each a tuple of polylines; the digits and the letters the markings use.
_GLYPHS: dict[str, tuple[tuple[tuple[float, float], ...], ...]] = {
    "0": (((0, 0), (4, 0), (4, 6), (0, 6), (0, 0)), ((0, 0), (4, 6))),
    "1": (((1, 5), (2.5, 6), (2.5, 0)), ((1, 0), (4, 0))),
    "2": (((0, 5), (1, 6), (3, 6), (4, 5), (4, 3.5), (0, 0.6), (0, 0), (4, 0)),),
    "3": (((0, 6), (4, 6), (1.8, 3.4), (3, 3.4), (4, 2.5), (4, 1), (3, 0), (1, 0), (0, 1)),),
    "4": (((3, 0), (3, 6), (0, 2), (4, 2)),),
    "5": (((4, 6), (0, 6), (0, 3.4), (3, 3.4), (4, 2.4), (4, 1), (3, 0), (0, 0)),),
    "6": (((4, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.6), (3, 3.4), (0, 3.4)),),
    "7": (((0, 6), (4, 6), (1.5, 0)),),
    "8": (((1, 3.2), (0, 4.2), (0, 5), (1, 6), (3, 6), (4, 5), (4, 4.2), (3, 3.2), (1, 3.2), (0, 2.2), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.2), (3, 3.2)),),
    "9": (((0, 0), (3, 0), (4, 1), (4, 5), (3, 6), (1, 6), (0, 5), (0, 3.4), (1, 2.6), (4, 2.6)),),
    "A": (((0, 0), (2, 6), (4, 0)), ((0.8, 2.4), (3.2, 2.4))),
    "B": (((0, 0), (0, 6), (3, 6), (4, 5), (4, 4), (3, 3.2), (0, 3.2)), ((3, 3.2), (4, 2.2), (4, 1), (3, 0), (0, 0))),
    "C": (((4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1)),),
    "D": (((0, 0), (0, 6), (2.6, 6), (4, 4.6), (4, 1.4), (2.6, 0), (0, 0)),),
    "E": (((4, 6), (0, 6), (0, 0), (4, 0)), ((0, 3.2), (3, 3.2))),
    "F": (((4, 6), (0, 6), (0, 0)), ((0, 3.2), (3, 3.2))),
    "G": (((4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0), (3, 0), (4, 1), (4, 2.6), (2, 2.6)),),
    "H": (((0, 0), (0, 6)), ((4, 0), (4, 6)), ((0, 3.2), (4, 3.2))),
    "I": (((1, 6), (3, 6)), ((2, 6), (2, 0)), ((1, 0), (3, 0))),
    "J": (((1, 6), (4, 6)), ((3, 6), (3, 1), (2, 0), (1, 0), (0, 1)),),
    "K": (((0, 0), (0, 6)), ((4, 6), (0, 2.6)), ((1.4, 3.6), (4, 0))),
    "L": (((0, 6), (0, 0), (4, 0)),),
    "M": (((0, 0), (0, 6), (2, 2.8), (4, 6), (4, 0)),),
    "N": (((0, 0), (0, 6), (4, 0), (4, 6)),),
    "O": (((1, 0), (0, 1), (0, 5), (1, 6), (3, 6), (4, 5), (4, 1), (3, 0), (1, 0)),),
    "P": (((0, 0), (0, 6), (3, 6), (4, 5), (4, 3.8), (3, 2.8), (0, 2.8)),),
    "Q": (((1, 0), (0, 1), (0, 5), (1, 6), (3, 6), (4, 5), (4, 1), (3, 0), (1, 0)), ((2.4, 1.6), (4, 0))),
    "R": (((0, 0), (0, 6), (3, 6), (4, 5), (4, 3.8), (3, 2.8), (0, 2.8)), ((2, 2.8), (4, 0))),
    "S": (((4, 5), (3, 6), (1, 6), (0, 5), (0, 4), (1, 3.1), (3, 3.1), (4, 2.2), (4, 1), (3, 0), (1, 0), (0, 1)),),
    "T": (((0, 6), (4, 6)), ((2, 6), (2, 0))),
    "U": (((0, 6), (0, 1), (1, 0), (3, 0), (4, 1), (4, 6)),),
    "V": (((0, 6), (2, 0), (4, 6)),),
    "W": (((0, 6), (0.8, 0), (2, 3.6), (3.2, 0), (4, 6)),),
    "X": (((0, 0), (4, 6)), ((0, 6), (4, 0))),
    "Y": (((0, 6), (2, 3), (4, 6)), ((2, 3), (2, 0))),
    "Z": (((0, 6), (4, 6), (0, 0), (4, 0)),),
    "-": (((0.5, 3), (3.5, 3)),),
}
GLYPH_W, GLYPH_H, GLYPH_ADVANCE = 4.0, 6.0, 5.4


def glyph_strokes(ch: str) -> tuple[tuple[tuple[float, float], ...], ...]:
    """The polylines of one glyph on the 4 by 6 grid (empty for a space or an unknown character)."""
    return _GLYPHS.get(ch.upper(), ())


# --- markings ---------------------------------------------------------------------------------
CELL_STRIDE = 1 << 20  # a window cell's two counts packed into one key
FLOOD_GREY = 0.35  # the plating's albedo (linear) a flood's pool shows at its full colour


@dataclass(frozen=True)
class Marking:
    """One thing painted onto a part in world space: a band round an axis, stencilled text or a flat decal on a facing
    side, or soot trailing from a nozzle. ``part`` names the part whose texels it may touch (``""``: any)."""

    kind: str
    part: str
    colour: Vec3 = (0.0, 0.0, 0.0)
    params: dict[str, Any] = field(default_factory=dict)

    @staticmethod
    def band(part: str, centre: Sequence[float], axis: Sequence[float], at_m: float, width_m: float, colour: Vec3) -> Marking:
        """A ring of ``colour`` round ``axis`` through ``centre``, ``width_m`` wide, centred ``at_m`` along the axis."""
        return Marking("band", part, colour, {"centre": tuple(centre), "axis": tuple(unit(np.asarray(axis, dtype=float))),
                                                "at_m": float(at_m), "width_m": float(width_m)})

    @staticmethod
    def text(part: str, text: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float],
             height_m: float, colour: Vec3, stroke_m: float | None = None) -> Marking:
        """``text`` stencilled ``height_m`` tall, centred on ``centre``, read along ``right``, on the side facing ``facing``."""
        return Marking("text", part, colour, {"text": text, "centre": tuple(centre), "right": tuple(unit(np.asarray(right, dtype=float))),
                                                "up": tuple(unit(np.asarray(up, dtype=float))), "facing": tuple(unit(np.asarray(facing, dtype=float))),
                                                "height_m": float(height_m), "stroke_m": float(stroke_m) if stroke_m else 0.14 * float(height_m)})

    @staticmethod
    def rect(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float],
             size_m: Sequence[float], colour: Vec3) -> Marking:
        """A flat ``size_m`` (along ``right``, along ``up``) decal of ``colour`` on the side facing ``facing``."""
        return Marking("rect", part, colour, {"centre": tuple(centre), "right": tuple(unit(np.asarray(right, dtype=float))),
                                                "up": tuple(unit(np.asarray(up, dtype=float))), "facing": tuple(unit(np.asarray(facing, dtype=float))),
                                                "size_m": (float(size_m[0]), float(size_m[1]))})

    @staticmethod
    def windows(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float],
                size_m: Sequence[float], pitch_m: Sequence[float], window_m: Sequence[float], colour: Vec3, strength: float,
                lit: float = 0.75) -> Marking:
        """Rows of lit windows in a ``size_m`` region round ``centre`` on the side facing ``facing``: one window of
        ``window_m`` every ``pitch_m`` along ``right`` and ``up``, about ``lit`` of them glowing ``colour`` at ``strength``."""
        return Marking("windows", part, tuple(colour), {"mode": "plane", "centre": tuple(centre),
                                                        "right": tuple(unit(np.asarray(right, dtype=float))),
                                                        "up": tuple(unit(np.asarray(up, dtype=float))),
                                                        "facing": tuple(unit(np.asarray(facing, dtype=float))),
                                                        "size_m": (float(size_m[0]), float(size_m[1])),
                                                        "pitch_m": (float(pitch_m[0]), float(pitch_m[1])),
                                                        "window_m": (float(window_m[0]), float(window_m[1])),
                                                        "strength": float(strength), "lit": float(lit)})

    @staticmethod
    def glow(part: str, colour: Vec3, strength: float, cover: Callable[[np.ndarray, np.ndarray], np.ndarray]) -> Marking:
        """Light of any shape: ``cover(points, normals)`` says how bright each point is (0..1), so an engine's throat or a gun's bore can
        have a hot middle and fade outwards; ``cover`` stays in the frame it was authored in. It adds light alone and leaves the paint under it as it is."""
        return Marking("windows", part, tuple(colour), {"mode": "field", "cover": cover, "strength": float(strength), "origin": (0.0, 0.0, 0.0)})

    @staticmethod
    def refinish(part: str, field: Callable[[np.ndarray, np.ndarray, np.ndarray, np.ndarray], tuple[np.ndarray, np.ndarray]]) -> Marking:
        """How the part shines: ``field(points, normals, roughness, metal)`` gives both back, laid over the paint and the wear and never
        touching a color. It stays in the frame it was authored in."""
        return Marking("refinish", part, params={"field": field})

    @staticmethod
    def finish(part: str, rough: float, cover: Callable[[np.ndarray, np.ndarray], np.ndarray], metal: float = 0.0, placed: bool = False) -> Marking:
        """A change of finish alone: ``rough`` and ``metal`` added to the paint's roughness and metal by ``cover(points, normals)`` (0..1), ``placed``
        as ``paint`` has it. The color and the glow under it stay as they are."""
        return Marking("finish", part, params={"cover": cover, "rough": float(rough), "metal": float(metal), **({"origin": (0.0, 0.0, 0.0)} if placed else {})})

    @staticmethod
    def window_cells(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float], pitch_m: Sequence[float],
                     window_m: Sequence[float], colour: Vec3, strength: float, cells: Sequence[tuple[int, int]],
                     soft_m: float = 0.0) -> Marking:
        """Single lit windows on the side facing ``facing``: one in each of the ``cells`` (how many pitches along ``right`` and along
        ``up`` from ``centre``), so a hull can wear loose clusters with no dark windows between them. Their edges fade over ``soft_m``
        (a texel at least)."""
        size = 2.0 * max(1, *(abs(i) + 1 for i, _ in cells)) * float(pitch_m[0]), 2.0 * max(1, *(abs(j) + 1 for _, j in cells)) * float(pitch_m[1])
        rows = Marking.windows(part, centre, right, up, facing, size, pitch_m, window_m, colour, strength, 1.0)
        return Marking(rows.kind, rows.part, rows.colour, {**rows.params, "cells": tuple((int(i), int(j)) for i, j in cells), "soft_m": float(soft_m)})

    @staticmethod
    def window_rings(part: str, centre: Sequence[float], axis: Sequence[float], at_m: float, height_m: float, pitch_m: Sequence[float],
                     window_m: Sequence[float], colour: Vec3, strength: float, lit: float = 0.75) -> Marking:
        """Rows of lit windows all the way round ``axis`` through ``centre``, in a band ``height_m`` wide centred ``at_m``
        along it: one window of ``window_m`` every ``pitch_m`` (round the axis, along it), about ``lit`` of them glowing."""
        return Marking("windows", part, tuple(colour), {"mode": "ring", "centre": tuple(centre),
                                                        "axis": tuple(unit(np.asarray(axis, dtype=float))), "at_m": float(at_m),
                                                        "height_m": float(height_m),
                                                        "pitch_m": (float(pitch_m[0]), float(pitch_m[1])),
                                                        "window_m": (float(window_m[0]), float(window_m[1])),
                                                        "strength": float(strength), "lit": float(lit)})

    @staticmethod
    def emblem(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float], height_m: float,
               colour: Vec3, trim: Vec3, depth_m: float = 2.0) -> Marking:
        """The Earth Alliance emblem (``core/hull_decals.py``) ``height_m`` tall, its body ``colour`` and its border and bars ``trim``,
        on the side facing ``facing`` within ``depth_m`` of the face through ``centre``."""
        return Marking("emblem", part, tuple(colour), {"centre": tuple(centre), "right": tuple(unit(np.asarray(right, dtype=float))),
                                                       "up": tuple(unit(np.asarray(up, dtype=float))),
                                                       "facing": tuple(unit(np.asarray(facing, dtype=float))), "height_m": float(height_m),
                                                       "trim": tuple(trim), "depth_m": float(depth_m),
                                                       "reach_m": 0.5 * float(height_m) * hull_decals.DESIGN_W / hull_decals.DESIGN_H + depth_m})

    @staticmethod
    def flood(part: str, lamp: Sequence[float], direction: Sequence[float], outer_deg: float, inner_deg: float, range_m: float, colour: Vec3,
              strength: float) -> Marking:
        """A flood's pool of light (``core/hull_decals.flood_pool``) baked as glow: a lamp at ``lamp`` shining along ``direction``."""
        return Marking("flood", part, tuple(colour), {"centre": tuple(lamp), "direction": tuple(unit(np.asarray(direction, dtype=float))),
                                                      "outer_deg": float(outer_deg), "inner_deg": float(inner_deg), "range_m": float(range_m),
                                                      "strength": float(strength), "reach_m": float(range_m)})

    @staticmethod
    def paint(part: str, colour: Vec3, cover: Callable[[np.ndarray, np.ndarray], np.ndarray], placed: bool = False,
              livery: bool = False) -> Marking:
        """A base coat of ``colour`` wherever ``cover(points, normals)`` (0..1 per point, in the part's frame) says, laid before the
        seams and the wear so they show through it (the station's blue panel blocks, too irregular for bands and decals).
        ``placed`` keeps ``cover`` in the frame it was authored in when the part is moved (a capital's edge bands). ``livery`` coats
        are the ones a wing recolors, on a hull written with ``livery_stripe`` (``write_textured_mesh``)."""
        return Marking("paint", part, tuple(colour), {"cover": cover, **({"origin": (0.0, 0.0, 0.0)} if placed else {}),
                                                         **({"livery": True} if livery else {})})

    @staticmethod
    def picture(part: str, draw: Callable[[np.ndarray, np.ndarray], tuple[np.ndarray, np.ndarray, np.ndarray]],
                finer: Callable[[np.ndarray, np.ndarray], np.ndarray] | None = None) -> Marking:
        """A decal of many colors: ``draw(points, normals)`` gives each point's color (n, 3), how much of the plating it covers and how far it
        is a hollow (both 0..1): matte bare metal, the one finish that throws no light back from a dark color. It stays in the frame it was
        authored in when the part is moved. ``finer(points, normals)`` asks for texels as many to one of the hull's at each point."""
        return Marking("picture", part, params={"draw": draw, "origin": (0.0, 0.0, 0.0), **({"finer": finer} if finer is not None else {})})

    @staticmethod
    def soot(part: str, exit_point: Sequence[float], direction: Sequence[float], radius_m: float, length_m: float, strength: float = 1.0) -> Marking:
        """Soot behind a nozzle exit: a cone of darkening from ``exit_point`` along ``direction``."""
        return Marking("soot", part, (0.0, 0.0, 0.0), {"exit": tuple(exit_point), "direction": tuple(unit(np.asarray(direction, dtype=float))),
                                                         "radius_m": float(radius_m), "length_m": float(length_m), "strength": float(strength)})


def _stroke_distance(points: np.ndarray, strokes: Sequence[Sequence[tuple[float, float]]]) -> np.ndarray:
    """Distance from 2D ``points`` to the nearest stroke segment."""
    best = np.full(len(points), np.inf)
    for stroke in strokes:
        for (x0, y0), (x1, y1) in zip(stroke[:-1], stroke[1:], strict=True):
            a = np.array([x0, y0])
            ab = np.array([x1 - x0, y1 - y0])
            length2 = float(ab @ ab)
            if length2 < 1e-12:
                d = np.linalg.norm(points - a, axis=1)
            else:
                t = np.clip(((points - a) @ ab) / length2, 0.0, 1.0)
                d = np.linalg.norm(points - (a + t[:, None] * ab), axis=1)
            best = np.minimum(best, d)
    return best


def text_coverage(uv_m: np.ndarray, text: str, height_m: float, stroke_m: float) -> np.ndarray:
    """How much of each 2D point (metres, the text centred on the origin) the stencilled ``text`` covers, 0..1."""
    scale = height_m / GLYPH_H
    width = (len(text) * GLYPH_ADVANCE - (GLYPH_ADVANCE - GLYPH_W)) * scale
    best = np.full(len(uv_m), np.inf)
    for k, ch in enumerate(text):
        strokes = glyph_strokes(ch)
        if not strokes:
            continue
        origin = np.array([-0.5 * width + k * GLYPH_ADVANCE * scale, -0.5 * height_m])
        local = (uv_m - origin) / scale
        best = np.minimum(best, _stroke_distance(local, strokes) * scale)
    half = 0.5 * stroke_m
    return np.clip((half + 0.004 - best) / 0.008, 0.0, 1.0)


def _window_cover(q: dict[str, Any], p: np.ndarray, normals: np.ndarray, soft: float, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """Where a window-rows marking paints glass (``cover``, 0..1) and where that glass glows (``glow``, 0..1), per point."""
    if q["mode"] == "field":
        return np.zeros(len(p)), np.clip(np.asarray(q["cover"](p - np.asarray(q["origin"]), normals), dtype=float), 0.0, 1.0)
    soft = max(soft, q.get("soft_m", 0.0))
    d = p - np.asarray(q["centre"], dtype=float)
    if q["mode"] == "ring":
        axis = np.asarray(q["axis"], dtype=float)
        along = d @ axis
        radial = d - along[:, None] * axis
        radius = np.linalg.norm(radial, axis=1)
        e1 = unit(np.cross(axis, (1.0, 0.0, 0.0) if abs(axis[0]) < 0.9 else (0.0, 1.0, 0.0)))
        e2 = np.cross(axis, e1)
        a = np.arctan2(radial @ e2, radial @ e1) * radius
        b = along - q["at_m"]
        face = np.clip((np.einsum("ij,ij->i", normals, radial / np.maximum(radius, 1e-9)[:, None]) - 0.4) / 0.2, 0.0, 1.0)
        region = np.clip((0.5 * q["height_m"] - np.abs(b)) / soft + 0.5, 0.0, 1.0)
    else:
        a = d @ np.asarray(q["right"], dtype=float)
        b = d @ np.asarray(q["up"], dtype=float)
        face = np.clip((normals @ np.asarray(q["facing"], dtype=float) - 0.5) / 0.2, 0.0, 1.0)
        half = 0.5 * np.asarray(q["size_m"], dtype=float)
        region = np.clip((half[0] - np.abs(a)) / soft + 0.5, 0.0, 1.0) * np.clip((half[1] - np.abs(b)) / soft + 0.5, 0.0, 1.0)
    pitch = np.asarray(q["pitch_m"], dtype=float)
    window = np.asarray(q["window_m"], dtype=float)
    i, j = np.floor(a / pitch[0]), np.floor(b / pitch[1])
    fa, fb = a - (i + 0.5) * pitch[0], b - (j + 0.5) * pitch[1]
    inside = np.clip((0.5 * window[0] - np.abs(fa)) / soft + 0.5, 0.0, 1.0) * np.clip((0.5 * window[1] - np.abs(fb)) / soft + 0.5, 0.0, 1.0)
    cover = inside * face * region
    if "cells" in q:
        own = np.array([a * CELL_STRIDE + b for a, b in q["cells"]], dtype=np.int64)
        cover = cover * np.isin(i.astype(np.int64) * CELL_STRIDE + j.astype(np.int64), own)
    seeds = np.full(len(p), seed, dtype=np.int64)
    lit = _hash01(i.astype(np.int64), j.astype(np.int64), seeds + 71) < q["lit"]
    return cover, cover * lit

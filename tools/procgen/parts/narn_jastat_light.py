"""The red light in the Narn Jastat's machinery, and the dark between its parts.

The game draws no shadow that a capital casts on itself, so the lamps shine here, once, when the station is built: each stands low among the
pipes and tanks, its light falls off with the way and stops at the first thing it meets, and what arrives is baked into the hull's glow. So
the machinery throws its pattern over the wells' walls and the inner sides of the tubes, as in the show. How little sky a place sees is
painted dark as in the G'Quan's trenches (``parts/narn_gquan_shade.py``).

All in the frame of the blade ahead; the five blades share it.
"""

from __future__ import annotations

import functools
from typing import NamedTuple

import numpy as np

from . import narn_gquan_shade as sky
from . import narn_jastat_blade as blade
from . import narn_jastat_source as source


class Lamp(NamedTuple):
    """A lamp: where it stands, how strong it is, the way in which its light falls to a quarter, and its reach (m)."""

    at: tuple[float, float, float]
    strength: float
    half_m: float
    reach_m: float


# Over the box's root, between the rails beside the ridge, and between the tubes; the same under the blade.
_UPPER = tuple(Lamp((x, y, -out), *own) for (x, y, out), own in zip(blade.LAMPS_AT, ((0.85, 46.0, 210.0), (0.7, 30.0, 120.0), (0.7, 30.0, 120.0), (0.5, 30.0, 130.0)), strict=True))
LAMPS = (*_UPPER, *(lamp._replace(at=(lamp.at[0], -lamp.at[1], lamp.at[2])) for lamp in _UPPER))
MAP_PX = 512  # a side of the six pictures a lamp sees its shadows by
BIAS_M, SOFT_PX = 0.9, 1.5  # how far behind the first face a place may lie and still be lit, and how soft a shadow's edge is
WRAP = 0.12  # light that comes round to faces turned a little away, as from a lamp of some size
SIDES = tuple(np.array(v, dtype=float) for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)))
SKY_LO, SKY_HI = np.array([-132.0, -81.0, -999.0]), np.array([132.0, 81.0, -570.0])  # the box whose corners are painted dark
DARK = 0.80  # how dark the deepest corner is


@functools.lru_cache(maxsize=1)
def _faces() -> np.ndarray:
    """All that is drawn of the blade ahead but its lamps, as triangles."""
    return np.concatenate([source.blade(), *(shape.tris for name, kit in blade.kits().items() if name != "lamps" for shape, _ in kit.shapes if shape.role != "window")])


@functools.lru_cache(maxsize=16)
def _depths(lamp: int) -> tuple[tuple[object, np.ndarray], ...]:
    """What a lamp sees: a picture along each axis with how far off everything is."""
    from tools.refview import soft_render  # noqa: PLC0415

    at, tris = np.array(LAMPS[lamp].at), _faces()
    tris = tris[np.sqrt(((np.clip(at, tris.min(axis=1), tris.max(axis=1)) - at) ** 2).sum(axis=1)) < LAMPS[lamp].reach_m]
    out = []
    for way in SIDES:
        mine = _before(tris, at, way)
        cam = soft_render.Camera(at, at + way, np.array([0.0, 1.0, 0.0] if abs(way[1]) < 0.5 else [0.0, 0.0, 1.0]), fov_deg=90.0)
        out.append((cam, soft_render.draw(mine.reshape(-1, 3), np.arange(3 * len(mine)).reshape(-1, 3), cam, MAP_PX, MAP_PX, near=0.1).depth))
    return tuple(out)


def _before(tris: np.ndarray, at: np.ndarray, way: np.ndarray, near_m: float = 0.25) -> np.ndarray:
    """What of the faces lies before a picture's plane: those that cross it are cut there, as the picture takes only whole ones."""
    deep = (tris - at) @ way - near_m
    count = (deep > 0.0).sum(axis=1)
    out = [tris[count == 3]]
    for some in (1, 2):  # turned so that the odd corner comes first
        t, d = tris[count == some], deep[count == some]
        first = np.argmax(d > 0.0, axis=1) if some == 1 else np.argmin(d > 0.0, axis=1)
        rows, order = np.arange(len(t))[:, None], (first[:, None] + np.arange(3)) % 3
        t, d = t[rows, order], d[rows, order]
        on = [t[:, 0] + (t[:, k] - t[:, 0]) * (d[:, 0] / (d[:, 0] - d[:, k]))[:, None] for k in (1, 2)]
        out += [np.stack([t[:, 0], *on], axis=1)] if some == 1 else [np.stack([on[0], t[:, 1], t[:, 2]], axis=1), np.stack([on[0], t[:, 2], on[1]], axis=1)]
    return np.concatenate(out)


def _seen(lamp: int, p: np.ndarray, lean: np.ndarray) -> np.ndarray:
    """How much of a lamp each place sees, 0 to 1. ``lean`` is how steeply its face leans away from the lamp (a tangent): along such a face
    a pixel of the picture reaches deep."""
    off = p - np.array(LAMPS[lamp].at)
    side = np.argmax(np.stack([off @ way for way in SIDES], axis=1), axis=1)
    out = np.zeros(len(p))
    for k, (cam, depth) in enumerate(_depths(lamp)):
        mine = np.flatnonzero(side == k)
        if not len(mine):
            continue
        at = cam.project(p[mine], MAP_PX, MAP_PX)
        for dx in (-SOFT_PX, 0.0, SOFT_PX):
            for dy in (-SOFT_PX, 0.0, SOFT_PX):
                col = np.clip(np.floor(at[:, 0] + dx), 0, MAP_PX - 1).astype(int)
                row = np.clip(np.floor(at[:, 1] + dy), 0, MAP_PX - 1).astype(int)
                out[mine] += (at[:, 2] <= depth[row, col] + BIAS_M + at[:, 2] * (0.012 + SOFT_PX * 2.0 / MAP_PX * lean[mine])) / 9.0
    return out


def red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How much of the lamps' light arrives at each place of the blade ahead, 0 to 1."""
    out = np.zeros(len(p))
    for k, lamp in enumerate(LAMPS):
        off = np.array(lamp.at) - p
        d = np.sqrt((off * off).sum(axis=1))
        near = np.flatnonzero(d < lamp.reach_m)
        if not len(near):
            continue
        d = d[near]
        straight = (off[near] * n[near]).sum(axis=1) / np.maximum(d, 1e-6)
        facing = np.clip((straight + WRAP) / (1.0 + WRAP), 0.0, 1.0)
        lit = near[facing > 0.0]
        if not len(lit):
            continue
        x, c = d[facing > 0.0], np.clip(np.abs(straight[facing > 0.0]), 0.15, 1.0)
        edge = np.clip(1.0 - (x / lamp.reach_m) ** 4, 0.0, 1.0) ** 2
        out[lit] += lamp.strength * facing[facing > 0.0] * edge / (1.0 + 3.0 * (x / lamp.half_m) ** 2) * 2.2 * _seen(k, p[lit] + 0.8 * n[lit], np.sqrt(1.0 - c * c) / c)
    return out / (0.8 + out) * 1.7 * (out > 0.0)  # close by the lamps it runs into the limit softly


@functools.lru_cache(maxsize=1)
def _sky() -> sky.Grid:
    return sky.grid_of(_faces(), SKY_LO, SKY_HI)


def shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The painted dark in the machinery's corners, 0 to 1."""
    corner = np.clip((sky.openness(p, n, _sky()) - sky.OPEN[0]) / (sky.OPEN[1] - sky.OPEN[0]), 0.0, 1.0)
    inside = np.clip((np.minimum(p - SKY_LO, SKY_HI - p) / 12.0).min(axis=1), 0.0, 1.0)
    return DARK * (1.0 - corner * np.sqrt(corner)) * inside


__all__ = ["LAMPS", "Lamp", "red", "shade"]

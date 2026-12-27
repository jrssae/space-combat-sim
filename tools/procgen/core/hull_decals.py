"""Painted and lit hull decals (M10-T22): the Earth Alliance emblem, warning stickers (M10-T68) and the floods' pools of light. The pools are baked into a hull's
maps; the emblem is drawn by the game as a sharp decal from its own image (:func:`write_images`), lit as the pools light the hull.

The emblem is drawn here from scratch (Q64), close to the maintainer's reference (``references/ships/earth_alliance_emblem_reference.png``,
gitignored): a blue body of faceted pieces, each edged with a thick yellow border, and two yellow bars across its right half. Its pieces
are convex polygons in a 600 by 191 design box (x right, y down, as the reference is drawn); a piece drawn later lays its border over
the one before, which gives the yellow seams between them.

A flood's pool is the light a hull-mounted lamp throws on the plating round it: brightest on the cone's axis, fading to its rim and
with distance, and only on faces turned toward the lamp. It is baked as a soft glow so the pool costs the GPU nothing.
"""

from __future__ import annotations

from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np

from .image import write_png
from .portable_math import hypot

DESIGN_W, DESIGN_H = 600.0, 191.0
EMBLEM, EMBLEM_WIDE = "ea_emblem", "ea_emblem_wide"  # the emblem's keys among the decal images (:data:`IMAGES`), the second as the Hyperion wears it
EMBLEM_BLUE, EMBLEM_YELLOW = (8, 57, 148), (255, 206, 0)  # the reference's colours (sRGB)
IMAGE_PX = 2048  # a decal image's width; at the Hyperion's 42 m emblem, two centimetres a texel
BORDER = 13.0  # the yellow border's width, in design units
BAR_R = 6.5  # half the bars' thickness

_CAP = ((188.5, 39.0), (242.0, 6.0), (260.0, 2.5), (343.0, 2.0), (356.0, 6.0), (414.0, 41.0))
_LEFT_FOOT = ((109.0, 89.0), (225.0, 155.5), (172.0, 189.5), (51.0, 189.0), (-8.0, 153.0))
_RIGHT_FOOT = ((488.5, 88.5), (606.0, 154.0), (546.0, 189.5), (424.0, 189.0), (377.0, 157.0))
_BODY = ((85.5, 30.0), (511.5, 30.0), (561.5, 62.0), (360.0, 188.0), (248.0, 188.0), (37.0, 62.0))
# Drawing order: the cap and the feet first, the body over them. The corners were fitted to the reference by pixel agreement.
PIECES = ((_CAP,), (_LEFT_FOOT,), (_RIGHT_FOOT,), (_BODY,))
BARS = (((294.5, 94.5), (560.0, 94.5)), ((292.5, 139.0), (470.0, 139.0)))

WIDE_BLUE = (9, 11, 88)  # (sRGB)
# The Hyperion's print of it (03.jpg): a darker blue, no cap, a slanting E whose stem runs down between two feet as far apart as the body is wide, and a
# broad yellow edge round the whole of it and between the pieces.
WIDE_W, WIDE_H = 600.0, 336.0
WIDE_BORDER, WIDE_ROUND = 26.0, 7.0  # the yellow edge's width and the blue corners' radius, in design units
WIDE_PIECES = (((56.0, 34.0), (548.0, 37.0), (558.0, 54.0), (504.0, 98.0), (218.0, 100.0), (218.0, 131.0), (466.0, 131.0), (346.0, 203.0), (186.0, 205.0), (186.0, 230.0), (308.0, 230.0), (288.0, 292.0), (200.0, 298.0),
                (92.0, 160.0)),
               ((66.0, 178.0), (76.0, 178.0), (156.0, 278.0), (146.0, 286.0), (36.0, 286.0), (34.0, 246.0)),
               ((398.0, 206.0), (430.0, 206.0), (530.0, 258.0), (518.0, 300.0), (356.0, 304.0), (344.0, 284.0)))


def _inside_distance(x: np.ndarray, y: np.ndarray, poly: tuple[tuple[float, float], ...]) -> np.ndarray:
    """How far inside a convex polygon each point is (negative outside): the nearest edge's distance."""
    pts = np.asarray(poly)
    centre = pts.mean(axis=0)
    out = np.full(x.shape, np.inf)
    for a, b in zip(pts, np.roll(pts, -1, axis=0), strict=True):
        edge = b - a
        normal = np.array([edge[1], -edge[0]]) / hypot(*edge)
        if (centre - a) @ normal < 0.0:
            normal = -normal
        out = np.minimum(out, (x - a[0]) * normal[0] + (y - a[1]) * normal[1])
    return out


def _corner_distance(x: np.ndarray, y: np.ndarray, poly: tuple[tuple[float, float], ...]) -> np.ndarray:
    """How far inside any simple polygon each point is (negative outside), to its nearest edge or corner."""
    pts = np.asarray(poly)
    near, odd = np.full(x.shape, np.inf), np.zeros(x.shape, dtype=bool)
    for a, b in zip(pts, np.roll(pts, -1, axis=0), strict=True):
        edge = b - a
        t = np.clip(((x - a[0]) * edge[0] + (y - a[1]) * edge[1]) / (edge @ edge), 0.0, 1.0)
        near = np.minimum(near, hypot(x - a[0] - t * edge[0], y - a[1] - t * edge[1]))
        if edge[1] != 0.0:
            odd ^= ((a[1] > y) != (b[1] > y)) & (x < a[0] + edge[0] * (y - a[1]) / edge[1])
    return np.where(odd, near, -near)


def _wide_emblem(x: np.ndarray, y: np.ndarray, soft: float) -> tuple[np.ndarray, np.ndarray]:
    """The Hyperion's print: blue pieces with a little round to their corners, one yellow edge round them all."""
    inside = np.max([_corner_distance(x, y, poly) for poly in WIDE_PIECES], axis=0)
    body = np.clip((inside + WIDE_ROUND) / soft + 0.5, 0.0, 1.0)
    return body, np.clip((inside + WIDE_ROUND + WIDE_BORDER) / soft + 0.5, 0.0, 1.0) - body


def _bar_distance(x: np.ndarray, y: np.ndarray, a: tuple[float, float], b: tuple[float, float]) -> np.ndarray:
    """Distance from a horizontal segment, so a bar has round ends."""
    cx = np.clip(x, a[0], b[0])
    return hypot(x - cx, y - a[1])


def emblem(uv: np.ndarray, height_m: float, soft_m: float, wide: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """The emblem's blue body and yellow trim coverage (0..1 each, never overlapping) at ``uv`` (metres from its centre, u to the
    reader's right, v up), the emblem ``height_m`` tall; edges are ``soft_m`` wide. ``wide`` draws the Hyperion's print of it."""
    design_w, design_h = (WIDE_W, WIDE_H) if wide else (DESIGN_W, DESIGN_H)
    unit_m = height_m / design_h
    x = uv[:, 0] / unit_m + 0.5 * design_w
    y = 0.5 * design_h - uv[:, 1] / unit_m
    soft = max(soft_m / unit_m, 1e-3)
    if wide:
        return _wide_emblem(x, y, soft)
    body = np.zeros(len(uv))
    trim = np.zeros(len(uv))
    for piece in PIECES:
        inside = np.max([_inside_distance(x, y, poly) for poly in piece], axis=0)
        outline = np.clip(inside / soft + 0.5, 0.0, 1.0)
        fill = np.clip((inside - BORDER) / soft + 0.5, 0.0, 1.0)
        body = body * (1.0 - outline) + fill
        trim = trim * (1.0 - outline) + (outline - fill)
    bar = np.zeros(len(uv))  # the last piece's fill is the main body's
    for a, b in BARS:
        bar = np.maximum(bar, np.clip((BAR_R - _bar_distance(x, y, a, b)) / soft + 0.5, 0.0, 1.0))
    bar = np.minimum(bar, fill)  # the bars lie on the main body's blue and run into its border
    return body - bar, trim + bar


def emblem_image(width_px: int = IMAGE_PX, wide: bool = False) -> np.ndarray:
    """The emblem as an 8-bit sRGB RGBA image, ``width_px`` wide: its colours, and its coverage in alpha with edges smoothed over a
    texel. Clear texels carry the border's yellow, so the mip chain does not darken the edge."""
    design_h = WIDE_H if wide else DESIGN_H
    height_px = round(width_px * design_h / DESIGN_W)
    unit = DESIGN_W / width_px
    j, i = np.meshgrid(np.arange(width_px) + 0.5, np.arange(height_px) + 0.5)
    uv = np.stack([(j.ravel() - 0.5 * width_px) * unit, (0.5 * height_px - i.ravel()) * unit], axis=1)
    body, trim = emblem(uv, design_h, unit, wide)
    cover = body + trim
    blue, yellow = np.asarray(WIDE_BLUE if wide else EMBLEM_BLUE, dtype=float), np.asarray(EMBLEM_YELLOW, dtype=float)
    rgb = np.where(cover[:, None] > 1e-6, (body[:, None] * blue + trim[:, None] * yellow) / np.maximum(cover, 1e-6)[:, None], yellow)
    out = np.concatenate([rgb, 255.0 * cover[:, None]], axis=1).reshape(height_px, width_px, 4)
    return np.round(np.clip(out, 0.0, 255.0)).astype(np.uint8)


HAZARD = "hazard_stripes"  # a warning sticker's key (M10-T68: the Omega's, as the Agamemnon's style reference shows them)
HAZARD_YELLOW, HAZARD_BLACK = (232, 188, 24), (24, 22, 20)
HAZARD_PX, HAZARD_ASPECT, HAZARD_STRIPES = 512, 4.0, 8  # its width in texels, width over height, black and yellow stripe pairs along it


def hazard_image(width_px: int = HAZARD_PX) -> np.ndarray:
    """A warning sticker as an 8-bit sRGB RGBA image: black and yellow stripes at 45 degrees, ``HAZARD_STRIPES`` pairs along its
    width, a thin black edge, opaque."""
    height_px = round(width_px / HAZARD_ASPECT)
    j, i = np.meshgrid(np.arange(width_px) + 0.5, np.arange(height_px) + 0.5)
    pitch = width_px / HAZARD_STRIPES
    yellow = ((j + i) % pitch) < 0.5 * pitch
    edge = (i < 0.06 * height_px) | (i > 0.94 * height_px)
    rgb = np.where((yellow & ~edge)[..., None], np.asarray(HAZARD_YELLOW, dtype=float), np.asarray(HAZARD_BLACK, dtype=float))
    return np.concatenate([rgb, np.full(rgb.shape[:2] + (1,), 255.0)], axis=2).astype(np.uint8)


SEAL = "ea_seal"  # the president's seal: the emblem in a round field of rays (Earthforce One's face)
SEAL_PX = 1024
SEAL_FIELD, SEAL_RAY, SEAL_INK = (196, 208, 236), (40, 82, 176), (18, 32, 104)  # (sRGB)
SEAL_RAYS = 32


def seal_image(width_px: int = SEAL_PX) -> np.ndarray:
    """The seal as an 8-bit sRGB RGBA image: blue rays on a pale field round the emblem, a dark blue ring with yellow points, a yellow border."""
    j, i = np.meshgrid(np.arange(width_px) + 0.5, np.arange(width_px) + 0.5)
    x, y = (2.0 * j / width_px - 1.0).ravel(), (1.0 - 2.0 * i / width_px).ravel()
    soft = 2.0 / width_px
    r, turn = hypot(x, y), np.arctan2(x, y) / (2.0 * np.pi)
    disc = lambda edge: np.clip((edge - r) / soft + 0.5, 0.0, 1.0)  # noqa: E731
    swing = np.abs((turn * SEAL_RAYS) % 1.0 - 0.5) * 2.0  # 0 between two rays, 1 on one's middle
    across = 2.0 * np.pi * r / SEAL_RAYS * 0.5  # half a ray's room here
    ray = np.clip((swing - 0.42) * across / soft + 0.5, 0.0, 1.0) * (1.0 - disc(0.36)) * disc(0.76)
    point = np.clip((0.36 * across - np.abs(swing - 1.0) * across - np.maximum(0.0, np.abs(r - 0.835) - 0.02)) / soft + 0.5, 0.0, 1.0)
    rgb = np.broadcast_to(np.asarray(EMBLEM_YELLOW, dtype=float), (len(r), 3)).copy()

    def lay(color: tuple[int, int, int], cover: np.ndarray) -> None:
        rgb[:] = rgb * (1.0 - cover[:, None]) + np.asarray(color, dtype=float) * cover[:, None]

    lay(SEAL_INK, disc(0.93))
    lay(EMBLEM_YELLOW, point)
    lay(EMBLEM_YELLOW, disc(0.775))
    lay(SEAL_FIELD, disc(0.745))
    lay(SEAL_RAY, ray * disc(0.745))
    body, trim = emblem(np.stack([x, y], axis=1), 0.42, soft)
    lay(EMBLEM_BLUE, body)
    lay(EMBLEM_YELLOW, trim)
    return np.round(np.concatenate([rgb, 255.0 * disc(0.99)[:, None]], axis=1).reshape(width_px, width_px, 4)).astype(np.uint8)


IMAGES: dict[str, Callable[[], np.ndarray]] = {EMBLEM: emblem_image, EMBLEM_WIDE: lambda: emblem_image(wide=True), HAZARD: hazard_image, SEAL: seal_image}


def _to_linear(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def _to_srgb(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(np.maximum(c, 0.0), 1.0 / 2.4) - 0.055)


def glow_image(image: np.ndarray, width_m: float, height_m: float, glow: dict[str, Any], grey: float) -> np.ndarray:
    """The light a flood throws on a decal, as an 8-bit sRGB RGB image the decal's size: the pool (:func:`flood_pool`) on its face,
    taking the decal's own colour as the hull's baked pools take the paint's (bright where the paint is as light as ``grey``)."""
    h, w = image.shape[:2]
    j, i = np.meshgrid((np.arange(w) + 0.5) / w - 0.5, 0.5 - (np.arange(h) + 0.5) / h)
    p = np.stack([j.ravel() * width_m, i.ravel() * height_m, np.zeros(j.size)], axis=1)
    light = flood_light(p, _to_linear(image[..., :3].reshape(-1, 3) / 255.0), glow, grey)
    return np.round(255.0 * np.clip(_to_srgb(light), 0.0, 1.0)).reshape(h, w, 3).astype(np.uint8)


def flood_light(p: np.ndarray, paint: np.ndarray, glow: dict[str, Any], grey: float) -> np.ndarray:
    """What ``paint`` (linear) at the points ``p`` of a mark, in the mark's own frame, gives back of its lamp's light ``glow``, before the
    lamp's strength. The game works out the same for a name (``assets/shaders/mark_light.gdshaderinc``)."""
    direction = np.asarray(glow["direction"], dtype=float)
    pool = flood_pool(p, np.tile([0.0, 0.0, 1.0], (len(p), 1)), np.asarray(glow["lamp"], dtype=float), direction / np.linalg.norm(direction), glow["outer_deg"],
                      glow["inner_deg"], glow["range_m"])
    return pool[:, None] * np.asarray(glow["colour"], dtype=float) * np.clip(paint / grey, 0.0, 1.0)


def write_images(out_dir: Path, asset_id: str, marks: list[dict[str, Any]], sidecar: str, grey: float) -> list[Path]:
    """Writes each picture mark's image (once per picture) and, for a lit one, its light, with Godot's ``sidecar`` import beside
    each; points the marks at their files (``image``; ``glow`` becomes its file and its energy). Returns the files."""
    files: list[Path] = []
    drawn: dict[str, tuple[np.ndarray, str]] = {}

    def save(name: str, pixels: np.ndarray) -> str:
        png = write_png(out_dir / name, pixels)
        side = Path(str(png) + ".import")
        side.write_text(sidecar, encoding="utf-8", newline="\n")
        files.extend([png, side])
        return png.name

    for mark in marks:
        key = mark["image"]
        if key not in IMAGES:
            raise ValueError(f"mark {mark['name']!r}: no decal image {key!r}; there are {sorted(IMAGES)}")
        if key not in drawn:
            pixels = IMAGES[key]()
            drawn[key] = (pixels, save(f"{asset_id}_{key}.png", pixels))
        pixels, mark["image"] = drawn[key]
        if "glow" in mark:
            light = glow_image(pixels, mark["width_m"], mark["height_m"], mark["glow"], grey)
            mark["glow"] = {"file": save(f"{asset_id}_{mark['name']}_glow.png", light), "energy": float(mark["glow"]["strength"])}
    return files


def flood_pool(p: np.ndarray, n: np.ndarray, at: np.ndarray, direction: np.ndarray, outer_deg: float, inner_deg: float,
               range_m: float) -> np.ndarray:
    """A flood's light (0..1) on hull points ``p`` with normals ``n``: full inside the inner cone, gone at the outer one and at
    ``range_m``, and only on faces that look back at the lamp."""
    d = p - at
    dist = np.linalg.norm(d, axis=1)
    to_p = d / np.maximum(dist, 1e-6)[:, None]
    cos_a = to_p @ direction
    c_out, c_in = np.cos(np.radians(outer_deg)), np.cos(np.radians(inner_deg))
    cone = np.clip((cos_a - c_out) / max(c_in - c_out, 1e-6), 0.0, 1.0)
    reach = np.clip(1.0 - dist / range_m, 0.0, 1.0)
    facing = np.clip(-(n * to_p).sum(axis=1), 0.0, 1.0)
    return cone * cone * (3.0 - 2.0 * cone) * reach * reach * np.sqrt(facing)


__all__ = ["BARS", "BORDER", "DESIGN_H", "DESIGN_W", "EMBLEM", "EMBLEM_BLUE", "EMBLEM_WIDE", "EMBLEM_YELLOW", "SEAL", "IMAGES", "IMAGE_PX", "PIECES", "emblem",
           "emblem_image", "flood_light", "flood_pool", "glow_image", "seal_image", "write_images"]

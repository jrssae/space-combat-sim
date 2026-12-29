"""A hull's marks painted into a far level's atlas, so that its bright bow does not go dark where the level takes over.

The game draws a mark (the emblem, the name on its board) as quads of their own, which a far level hides with the full hull. Here the same
pictures are laid into the level's color map, which costs the game nothing. A name is its board alone, darkened by its letters' share: it
is a different one on every ship and a pixel or two high this far off. A single letter, and a mark that only one faction wears, are left out.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from . import hull_decals
from .color import srgb_to_linear
from .image import read_png
from .markings import FLOOD_GREY

NAME_LETTERS = 8  # a board's length is for a name this long
LETTER_SHARE = 0.2  # of the board that its letters cover
FACING_MIN = 0.8  # a face turned farther from the mark than this (the cosine) is another side of the hull
TAPS = 4  # samples along a texel's side
ROUGHNESS, METALLIC = 0.6, 0.2  # the paint of the game's marks (`HullMarkNode`)


DEPTH = (0.0012, 0.0012, 0.0014)  # what shows in a deep opening, linear


def opening(middle: Sequence[float], facing: Sequence[float], width_m: float, height_m: float) -> dict[str, Any]:
    """A mouth the level's skin closes, as a mark that paints it dark (one that faces along the ship: its height runs up)."""
    return {"position": middle, "normal": facing, "up": (0.0, 1.0, 0.0), "width_m": width_m, "height_m": height_m, "paint": DEPTH}


def paint(baked: Mapping[str, np.ndarray], points: np.ndarray, normals: np.ndarray, texel_m: float, depth_m: float,
          marks: Sequence[Mapping[str, Any]], atlas: Mapping[str, Any], out_dir: Path, energy: float = 1.0) -> dict[str, np.ndarray]:
    """``baked`` (the maps' values at ``points``, facing ``normals``, linear) with every mark of ``marks`` laid over the points no
    farther than ``depth_m`` from its plane. A mark hides the glow under it. A name's board takes its lamp's (``glow``) as the
    hull round it does, so no dark patch stands in the pool; ``energy`` is what the glow map is multiplied by. A picture's own is left out.
    ``atlas`` is the marks' letters (``mark_atlas``), ``out_dir`` the pictures' folder."""
    out = {key: np.array(values, copy=True) for key, values in baked.items()}
    steps = ((np.arange(TAPS) + 0.5) / TAPS - 0.5) * texel_m
    for mark in marks:
        picture, width, height = _picture(mark, atlas, out_dir)
        if picture is None or mark.get("only_faction"):
            continue
        n = np.asarray(mark["normal"], dtype=np.float64)
        up = np.asarray(mark["up"], dtype=np.float64)
        up = up - n * (up @ n)
        up /= np.linalg.norm(up)
        away = points - np.asarray(mark["position"], dtype=np.float64)
        u, v = away @ np.cross(up, n), away @ up
        on = np.flatnonzero((np.abs(away @ n) <= depth_m) & (normals @ n >= FACING_MIN)
                            & (np.abs(u) <= 0.5 * (width + texel_m)) & (np.abs(v) <= 0.5 * (height + texel_m)))
        total = np.zeros((len(on), 4))
        rows, columns = picture.shape[:2]
        for du in steps:
            for dv in steps:
                x, y = (u[on] + du) / width + 0.5, 0.5 - (v[on] + dv) / height
                inside = (x >= 0.0) & (x < 1.0) & (y >= 0.0) & (y < 1.0)
                total[inside] += picture[(y[inside] * rows).astype(np.int64), (x[inside] * columns).astype(np.int64)]
        total /= TAPS * TAPS
        cover = total[:, 3:]
        out["albedo"][on] = out["albedo"][on] * (1.0 - cover) + total[:, :3]
        out["emissive"][on] = out["emissive"][on] * (1.0 - cover)
        if "image" not in mark and "glow" in mark:
            across = np.stack([u[on], v[on], np.zeros(len(on))], axis=1)
            out["emissive"][on] += hull_decals.flood_light(across, total[:, :3], mark["glow"], FLOOD_GREY) * float(mark["glow"]["strength"]) / energy
        out["orm"][on, 1:3] = out["orm"][on, 1:3] * (1.0 - cover) + np.array([ROUGHNESS, METALLIC]) * cover
    return out


# A mark as linear color times cover, and cover, with its width and height in meters; no picture for one that is left out.
def _picture(mark: Mapping[str, Any], atlas: Mapping[str, Any], out_dir: Path) -> tuple[np.ndarray | None, float, float]:
    if "paint" in mark:
        return np.append(np.asarray(mark["paint"], dtype=np.float64), 1.0).reshape(1, 1, 4), float(mark["width_m"]), float(mark["height_m"])
    if "image" in mark:
        image = read_png(Path(out_dir) / str(mark["image"])).astype(np.float64) / 255.0
        cover = image[..., 3:4] if image.shape[2] == 4 else np.ones((*image.shape[:2], 1))
        return np.concatenate([srgb_to_linear(image[..., :3]) * cover, cover], axis=2), float(mark["width_m"]), float(mark["height_m"])
    board = mark.get("placard")
    if not isinstance(board, Mapping):
        return None, 0.0, 0.0
    letter_m = float(mark["height_m"])
    wide = NAME_LETTERS * float(np.mean(atlas["widths"])) + (NAME_LETTERS - 1) * float(atlas.get("tracking", 0.0))
    margin = 2.0 * float(board.get("margin", 0.35)) * letter_m
    light, dark = (srgb_to_linear(np.asarray(mark_color, dtype=np.float64)) for mark_color in (board["colour"], mark["colour"]))
    color = light * (1.0 - LETTER_SHARE) + dark * LETTER_SHARE
    return np.append(color, 1.0).reshape(1, 1, 4), wide * float(mark.get("stretch", 1.0)) * letter_m + margin, letter_m + margin


__all__ = ["opening", "paint"]

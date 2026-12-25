"""The reference station's texture maps (``parts/station_ref.py``): the model's own colour and specular maps, whole, side by side on
one atlas per piece.

* **Colour** is the model's, its charts untouched. The black between them is filled from their edges, so the smaller mip levels
  do not darken the seams.
* **Paint** (``Paint``, ``repaint``): a colour map can be repainted, its grey brighter and its blue paint moved to another hue, from
  the T24 references. Under the game's warm key star and white ambient, the model's own blue (pure blue, R = G) read lavender in
  the sun and blue in the shade; a violet blue reads as the references do in both.
* **ORM** comes from the specular maps (``orm_from_spec``): shinier paint is smoother and more metallic. The blue paint can be lacquered plate by
  plate (``Gloss``, kept in the red channel, as the model has no occlusion of its own).
* **Glow.** The model's lamps and windows are plain emitting materials without a texture. Each gets a swatch of its colour in a
  free corner of the atlas, on the colour map (dimmed) and on a small glow map that is black everywhere else.
* **Normal** is a flat tile: the model comes without normal maps.

Reading the JPEGs needs Pillow, imported only when maps are made.
"""

from __future__ import annotations

import colorsys
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from ..core.color import linear_to_srgb, srgb_to_linear
from ..core.fbx import FbxMesh

FLAT_NORMAL = (128, 128, 255)
FLAT_PX = 16
GLOW_SHRINK = 16  # the glow map is this many times smaller than the atlas: it holds nothing but swatches
SWATCH_PX = 128
SWATCH_REACH = 1.0 / 16.0  # a lamp's triangle spans this much of its swatch, so it never samples past it close up
LAMP_ALBEDO = 0.5  # a lamp's own paint, a share of its glow's colour
# Roughness and metal from a specular value s (0 to 1): g = min(s / SPEC_FULL, 1) blends between the two ends.
SPEC_FULL = 0.5
ROUGH_ENDS = (0.80, 0.40)
METAL_ENDS = (0.15, 0.50)
GLASS_ROUGH = 0.20  # the solar cells' cover, smooth and no metal
# The model's colour maps: the linear luminance of their median grey (68, 68, 70) and median blue (64, 64, 104), what a repaint
# scales from; and the blueness (blue less the larger of red and green, 0 to 1) over which a pixel goes from grey to blue paint.
GREY_Y = 0.058
BLUE_Y = 0.0569
BLUE_EDGES = (0.03, 0.09)
LUMA = np.array([0.2126, 0.7152, 0.0722])  # linear luminance (Rec. 709)


@dataclass(frozen=True)
class Gloss:
    """How blue paint shines, plate by plate: up to the specular value ``spec[0]`` (0 to 1) a plate is dull, from ``spec[1]`` lacquered,
    with the roughness ``rough`` names for each. Its lacquer is kept in the ORM map's red (255 none, 0 full), which the station's
    shader reads (``world_detail``'s ``lacquer``). Its metal, and so its colour away from a glint, stays."""

    spec: tuple[float, float]
    rough: tuple[float, float]


@dataclass(frozen=True)
class Paint:
    """A colour map's repaint: its grey ``gain`` times as bright (linear); its blue paint the colour of ``hue`` (degrees) at HSV
    saturation ``sat``, ``blue_share`` as bright as the new grey. Both keep the map's own light and dark. ``gloss`` is the blue
    paint's, if it shines otherwise than the grey."""

    gain: float
    hue: float
    sat: float
    blue_share: float
    gloss: Gloss | None = None


@dataclass(frozen=True)
class Source:
    """One material's maps on the atlas: the files, where their cell starts and their size, in full-size atlas pixels. ``frame``
    names a mask that is black where the surface is glass; ``paint`` repaints the colour map."""

    colour: str
    spec: str
    at: tuple[int, int]
    size: tuple[int, int]
    frame: str | None = None
    paint: Paint | None = None


@dataclass(frozen=True)
class Lamp:
    """An emitting material: its swatch's corner on the atlas and the glow's colour (sRGB)."""

    at: tuple[int, int]
    glow: tuple[int, int, int]


@dataclass(frozen=True)
class AtlasPlan:
    """A piece's atlas: its size and what each of the model's materials is drawn from."""

    size: tuple[int, int]
    sources: Mapping[str, Source]
    lamps: Mapping[str, Lamp]


def atlas_uvs(plan: AtlasPlan, mesh: FbxMesh) -> np.ndarray:
    """The object's corner UVs on the atlas, v down: the model's own inside its material's cell, a lamp's on its swatch."""
    out = np.zeros_like(mesh.uvs)
    w, h = plan.size
    for k, name in enumerate(mesh.materials):
        mine = mesh.material == k
        if name in plan.lamps:
            mid = np.array(plan.lamps[name].at) + 0.5 * SWATCH_PX
            spread = np.array([[-0.5, -0.5], [0.5, -0.5], [-0.5, 0.5]]) * SWATCH_PX * SWATCH_REACH
            out[mine] = (mid + spread) / [w, h]
        elif mine.any():
            cell = plan.sources[name]
            uv = np.clip(mesh.uvs[mine], 0.0, 1.0)
            out[mine] = (np.array(cell.at) + np.stack([uv[..., 0], 1.0 - uv[..., 1]], axis=-1) * cell.size) / [w, h]
    return out


def _ease(x: np.ndarray, ends: tuple[float, float]) -> np.ndarray:
    """0 below the first end, 1 above the second, eased between them."""
    t = np.clip((x - ends[0]) / (ends[1] - ends[0]), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def blueness(srgb: np.ndarray) -> np.ndarray:
    """How far each pixel (sRGB, 0 to 1) is blue paint, 0 to 1: by how much bluer than red or green it is."""
    return _ease(srgb[..., 2] - np.maximum(srgb[..., 0], srgb[..., 1]), BLUE_EDGES)


def orm_from_spec(spec: np.ndarray, frame: np.ndarray | None = None) -> np.ndarray:
    """The ORM map of an 8-bit specular map; ``frame`` (8 bits, black on glass) lays the cells' glass over it."""
    g = np.minimum(spec / 255.0 / SPEC_FULL, 1.0).astype(np.float32)
    rough = ROUGH_ENDS[0] + (ROUGH_ENDS[1] - ROUGH_ENDS[0]) * g
    metal = METAL_ENDS[0] + (METAL_ENDS[1] - METAL_ENDS[0]) * g
    if frame is not None:
        solid = frame.astype(np.float32) / 255.0
        rough, metal = GLASS_ROUGH + (rough - GLASS_ROUGH) * solid, metal * solid
    out = np.full((*spec.shape, 3), 255, dtype=np.uint8)
    out[..., 1] = np.rint(rough * 255.0)
    out[..., 2] = np.rint(metal * 255.0)
    return out


def lacquer(orm: np.ndarray, spec: np.ndarray, image: np.ndarray, gloss: Gloss) -> np.ndarray:
    """``orm`` with the blue paint of the colour map ``image`` shining as ``gloss`` says; the grey as it was."""
    out = orm.copy()
    for y in range(0, image.shape[0], 512):
        rows = slice(y, y + 512)
        blue = blueness(image[rows].astype(np.float32) / 255.0)
        shine = _ease(spec[rows].astype(np.float32) / 255.0, gloss.spec)
        rough = gloss.rough[0] + (gloss.rough[1] - gloss.rough[0]) * shine
        out[rows, :, 0] = np.rint((1.0 - blue * shine) * 255.0)
        out[rows, :, 1] = np.rint((1.0 - blue) * orm[rows, :, 1] + blue * rough * 255.0)
    return out


def blue_paint(paint: Paint) -> np.ndarray:
    """The linear colour ``paint`` gives the map's median blue."""
    rgb = srgb_to_linear(np.array(colorsys.hsv_to_rgb(paint.hue / 360.0, paint.sat, 1.0)))
    return rgb * (paint.blue_share * paint.gain * GREY_Y / float(rgb @ LUMA))


def repaint(image: np.ndarray, paint: Paint) -> np.ndarray:
    """``image`` (8-bit sRGB) repainted: each pixel's grey made brighter and its blue (by how much bluer than red or green it is)
    given ``paint``'s blue at its own brightness. In bands of rows, so a whole 6 000 px map stays small in memory."""
    out = np.empty_like(image)
    blue = blue_paint(paint)
    for y in range(0, image.shape[0], 512):
        s = image[y : y + 512].astype(np.float32) / 255.0
        w = blueness(s)[..., None]
        x = srgb_to_linear(s)
        mixed = (1.0 - w) * x * paint.gain + w * blue * ((x @ LUMA)[..., None] / BLUE_Y)
        out[y : y + 512] = np.rint(linear_to_srgb(mixed) * 255.0).astype(np.uint8)
    return out


def covered(uv01: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    """Which pixels of a map the triangles (corner UVs, v down) lie on, their outlines included."""
    from PIL import Image, ImageDraw  # noqa: PLC0415

    mask = Image.new("1", size)
    draw = ImageDraw.Draw(mask)
    for corners in (uv01 * size - 0.5).reshape(-1, 6).tolist():
        draw.polygon(corners, fill=1)
    return np.asarray(mask)


def fill_gutters(image: np.ndarray, mask: np.ndarray) -> np.ndarray:
    """``image`` (8 bits) with every pixel outside ``mask`` taken from the nearest scale at which the covered ones reach it."""
    h, w = mask.shape
    if not mask.any() or mask.all():
        return image
    if min(h, w) <= 1:
        out = image.copy()
        out[~mask] = np.rint(image[mask].mean(axis=0))
        return out
    padded = ((0, h % 2), (0, w % 2))
    weight = np.pad(mask, padded).astype(np.float32)
    values = np.pad(image, (*padded, (0, 0))).astype(np.float32) * weight[..., None]
    blocks = (weight.shape[0] // 2, 2, weight.shape[1] // 2, 2)
    count = weight.reshape(blocks).sum(axis=(1, 3))
    mean = values.reshape(*blocks, image.shape[2]).sum(axis=(1, 3)) / np.maximum(count, 1.0)[..., None]
    del values, weight
    coarse = fill_gutters(np.rint(mean).astype(np.uint8), count > 0.0)
    rows, columns = np.nonzero(~mask)
    out = image.copy()
    out[rows, columns] = coarse[rows // 2, columns // 2]
    return out


def _picture(path: Path, size: tuple[int, int], mode: str) -> np.ndarray:
    from PIL import Image  # noqa: PLC0415

    with Image.open(path) as image:
        image.draft(mode, size)  # a JPEG decodes straight to near a smaller size
        picture = image.convert(mode)
        return np.asarray(picture if picture.size == size else picture.resize(size, Image.Resampling.BOX))


def build_maps(plan: AtlasPlan, textures: Path, meshes: Sequence[FbxMesh], shrink: int = 1) -> dict[str, np.ndarray]:
    """The piece's albedo, ORM, glow and normal maps from the files in ``textures``, ``shrink`` times smaller than the plan (for
    tests)."""
    w, h = (n // shrink for n in plan.size)
    albedo = np.zeros((h, w, 3), dtype=np.uint8)
    orm = np.zeros((h, w, 3), dtype=np.uint8)
    empty = np.ones((h, w), dtype=bool)
    for mesh in meshes:
        for k, name in enumerate(mesh.materials):
            if name not in plan.sources:
                continue
            cell = plan.sources[name]
            (x, y), size = (n // shrink for n in cell.at), tuple(n // shrink for n in cell.size)
            uv = np.clip(mesh.uvs[mesh.material == k], 0.0, 1.0)
            mask = covered(np.stack([uv[..., 0], 1.0 - uv[..., 1]], axis=-1), size)
            frame = _picture(textures / cell.frame, size, "L") if cell.frame else None
            into = (slice(y, y + size[1]), slice(x, x + size[0]))
            colour = _picture(textures / cell.colour, size, "RGB")
            albedo[into] = fill_gutters(repaint(colour, cell.paint) if cell.paint else colour, mask)
            spec = _picture(textures / cell.spec, size, "L")
            finish = orm_from_spec(spec, frame)
            if cell.paint and cell.paint.gloss:
                finish = lacquer(finish, spec, colour, cell.paint.gloss)
            orm[into] = fill_gutters(finish, mask)
            empty[into] = False
    for image in (albedo, orm):  # the cells' surroundings, so no edge darkens toward black
        image[empty] = np.rint(image[~empty].mean(axis=0))
    glow_shrink = max(1, GLOW_SHRINK // shrink)
    glow = np.zeros((h // glow_shrink, w // glow_shrink, 3), dtype=np.uint8)
    for lamp in plan.lamps.values():
        for image, scale, colour in ((albedo, shrink, np.array(lamp.glow) * LAMP_ALBEDO), (orm, shrink, (255, 255 * ROUGH_ENDS[0], 0)),
                                     (glow, shrink * glow_shrink, lamp.glow)):
            x, y, side = lamp.at[0] // scale, lamp.at[1] // scale, SWATCH_PX // scale
            image[y : y + side, x : x + side] = np.rint(colour)
    normal = np.broadcast_to(np.array(FLAT_NORMAL, dtype=np.uint8), (FLAT_PX, FLAT_PX, 3)).copy()
    return {"albedo": albedo, "normal": normal, "orm": orm, "emissive": glow}


__all__ = ["AtlasPlan", "GLOW_SHRINK", "Gloss", "Lamp", "Paint", "Source", "atlas_uvs", "blue_paint", "blueness", "build_maps", "covered",
           "fill_gutters", "lacquer", "orm_from_spec", "repaint"]

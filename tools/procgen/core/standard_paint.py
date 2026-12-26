"""The paint of a standard piece: an interchangeable object several hulls carry (the Saturns' cargo box), the same wherever it hangs.

The piece is baked once, in its own frame, on charts of its own at one texel size, into the top rows of an atlas. Every hull that
carries it stamps those rows on its atlas and draws each copy on them (``TexturedPart.standard`` names the part of the piece), so
the copies on one hull, and those of two hulls on atlases of one size, match texel for texel; the hull's own charts pack below.
"""

from __future__ import annotations

import dataclasses
import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass

import numpy as np

from ..styles import Style
from .raster import dilate, fill_gutters, rasterize, sharp_edges
from .textured_mesh import GUTTER_PX, MAP_KEYS, PackedParts, TexturedPart, pack_parts, phase_of
from .textures import Atlas, bake_maps

ROW_STEP_PX = 16  # the rows end on a whole texel of the smaller sets and the first mipmaps


@dataclass(frozen=True)
class StandardPaint:
    """A standard piece on its rows of an atlas ``atlas_px`` wide: its parts packed there, and the maps of those rows by set
    (``""`` the full one)."""

    atlas_px: int
    rows: int
    parts: tuple[TexturedPart, ...]
    packed: PackedParts
    maps: Mapping[str, Mapping[str, np.ndarray]]
    mean_albedo: np.ndarray

    def face_uv01(self, name: str) -> np.ndarray:
        """The UVs of the piece's part ``name``, face by face."""
        for k, part in enumerate(self.parts):
            if part.name == name:
                return self.packed.face_uv01[self.packed.face_part == k]
        raise KeyError(f"the standard piece has no part {name!r}; it has {[p.name for p in self.parts]}")

    def stamp(self, maps: Mapping[str, np.ndarray], level: str = "") -> dict[str, np.ndarray]:
        """A hull's maps with the piece's rows on top."""
        out = dict(maps)
        for key in MAP_KEYS:
            out[key][: self.rows] = self.maps[level][key]
        return out


def standard_paint(parts: Sequence[TexturedPart], style: Style, atlas_px: int, texel_m: float, seed: int,
                   levels: Mapping[str, int]) -> StandardPaint:
    """Bakes the piece made of ``parts`` (its own frame) at ``texel_m`` a texel, once in full and once for each of ``levels`` (a
    set's name and its layout level). ``style`` is already scaled to that texel."""
    parts = tuple(parts)
    packed = pack_parts(parts, atlas_px, texel_m)
    if not math.isclose(packed.packed.texel_m, texel_m):
        raise ValueError(f"a {atlas_px} px atlas does not hold the standard piece at {texel_m} m a texel")
    mesh = packed.mesh
    last = max(int(np.ceil(packed.face_uv01[p.chart.faces][..., 1].max() * atlas_px)) for p in packed.packed.placements)
    rows = ROW_STEP_PX * math.ceil((last + 1 + GUTTER_PX) / ROW_STEP_PX)
    buffers = rasterize(atlas_px, packed.face_uv01, mesh.vertices[mesh.faces], mesh.vertex_normals()[mesh.faces], packed.face_part,
                        mesh.face_material, packed.face_chart, sharp_edges(mesh))
    dilate(buffers, GUTTER_PX)
    atlas = Atlas(buffers, mesh.materials, tuple(p.name for p in parts), tuple(phase_of(p.phase, style) for p in parts), (),
                  packed.packed.texel_m, mesh, (), None, tuple(p.seams for p in parts), False)
    maps: dict[str, dict[str, np.ndarray]] = {}
    mean = np.zeros(3)
    for name, level in {"": None, **levels}.items():
        seams = atlas.part_seams if level is None else tuple(s.up_to(level) for s in atlas.part_seams)
        baked = bake_maps(dataclasses.replace(atlas, part_seams=seams), style, seed, False, (), 1)
        for key in ("albedo", "orm"):
            baked[key] = fill_gutters(baked[key], buffers.filled)
        maps[name] = {key: baked[key][:rows].copy() for key in MAP_KEYS}
        if level is None:
            mean = np.asarray(baked["mean_albedo"], dtype=float)
    return StandardPaint(atlas_px, rows, parts, packed, maps, mean)


__all__ = ["ROW_STEP_PX", "StandardPaint", "standard_paint"]

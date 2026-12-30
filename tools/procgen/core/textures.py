"""The texture maps of a hull (M4-T30a): colour, normal, occlusion/roughness/metal and emissive, baked from the atlas buffers.

Every map is a function of what ``core/raster.py`` knows per texel (world position, normal, part, material, distance to a sharp
edge), so the paint never depends on how a chart was unwrapped. The colour is the part's plating (rows of panels of varied length
with staggered seams, sized per part, M4-T30b), then the generator's markings (bands, stencilled text from a stroke font, decals,
soot) and seeded weathering (worn edges, streaks trailing aft from the seams, smudges and grime). The normal map carries the seams'
grooves, the hatch bevels and the rivet rows as a height field at twice the atlas's resolution, plus, for a coarse render mesh, the
fine mesh's own shape; occlusion is a disk-to-point estimate against surface samples of the whole hull.

The pieces live beside this module: ``markings.py`` (what is painted), ``plating.py`` (the panels and the noise) and
``normal_map.py`` (the relief, the occlusion and the shared bake memo); every name they hold is importable from here as before.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any

import numpy as np

from . import hull_decals
from .color import linear_to_srgb, srgb_to_linear
from .geometry import Material, Mesh, unit
# The bake's own inputs, and the names importers still read from this module.
from .markings import FLOOD_GREY, GLYPH_ADVANCE, GLYPH_H, GLYPH_W, Marking, Vec3, _stroke_distance, _window_cover, glyph_strokes, text_coverage
from .normal_map import (NORMAL_SCALE, OCCLUSION_RADIUS_M, OCCLUSION_SAMPLE_M, OCCLUSION_STEP, SEAM_DEPTH, SEAM_TEXELS, TRANSFER_RADIUS_M,
                         _chart_normals, _kept, _normal_map, _occlusion, _shared, _to8, seam_size)
from .plating import (RIVET_HEIGHT_M, RIVET_OFFSET_M, RIVET_PITCH_M, RIVET_RADIUS_M, Plating, _lattice_cells, plating_for, plating_lattice,
                      value_noise, wear_scale)
from .raster import AtlasBuffers
from .seams import SeamLayout
from ..styles import Style, _hash01

GLASS_ALBEDO_LIFT = 1.0
HOLLOW_ROUGHNESS = 0.92  # a painted hollow's (``Marking.picture``)


# --- the bake's field helpers -----------------------------------------------------------------
def _face_planes(mesh: Mesh) -> np.ndarray:
    """Each triangle's plane, as an id: the triangles lying in one plane and facing alike (to a millimetre and a tenth of a degree)
    share one, whichever atlas charts they were cut into."""
    normals = mesh.face_normals()
    offsets = np.einsum("ij,ij->i", normals, mesh.vertices[mesh.faces[:, 0]])
    keys = np.column_stack([np.rint(normals * 600.0).astype(np.int64), np.rint(offsets * 1000.0).astype(np.int64)])
    return np.unique(keys, axis=0, return_inverse=True)[1].reshape(-1)


def _without_slivers(positions: np.ndarray, distance: np.ndarray, group: np.ndarray, fillable: np.ndarray, crease_m: float,
                     fill_m: float, link_m: float, margin_m: float, rows: int = 1 << 16) -> np.ndarray:
    """The distance to the band's edges with the grey the band leaves only a sliver of taken out (M10-T68, the maintainer
    2026-12-01: small details take the darker colour): a patch of grey on one flat face (``group``) that reaches nowhere
    ``fill_m`` past the band, a small fitting's face or a scrap between fittings, goes just under the band's width, ``margin_m``
    inside it, so it reads dark whole and its edge stays smooth; every other texel keeps its distance, so the band keeps its line.
    The patches are found in the hull's own space (texels ``link_m`` apart are neighbours), so a face cut between charts is one."""
    grey = fillable & (distance >= crease_m)
    kept = grey & (distance >= crease_m + fill_m)
    loose = np.flatnonzero(grey & ~kept)
    out = np.array(distance, copy=True)
    if not len(loose):
        return out
    nodes = np.flatnonzero(grey)
    cell = np.floor(positions / link_m).astype(np.int64) + (1 << 20)
    span = np.int64(1 << 21)

    def key(at: np.ndarray, off: np.ndarray) -> np.ndarray:
        c = cell[at] + off
        return ((group[at].astype(np.int64) * span + c[:, 0]) * span + c[:, 1]) * span + c[:, 2]

    nodes = nodes[np.argsort(key(nodes, np.zeros(3, dtype=np.int64)), kind="stable")]
    sorted_keys = key(nodes, np.zeros(3, dtype=np.int64))
    # Every loose texel's grey neighbours on its own face.
    pairs_from, pairs_to = [], []
    offsets = np.array([(a, b, c) for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1)], dtype=np.int64)
    for start in range(0, len(loose), rows):
        q = loose[start:start + rows]
        for off in offsets:
            k = key(q, off)
            lo = np.searchsorted(sorted_keys, k, "left")
            counts = np.searchsorted(sorted_keys, k, "right") - lo
            if not counts.any():
                continue
            which = np.repeat(q, counts)
            at = nodes[np.repeat(lo - np.cumsum(counts) + counts, counts) + np.arange(int(counts.sum()))]
            near = (np.linalg.norm(positions[at] - positions[which], axis=1) <= link_m) & (at != which)
            pairs_from.append(which[near])
            pairs_to.append(at[near])
    src = np.concatenate(pairs_from) if pairs_from else np.zeros(0, dtype=np.int64)
    dst = np.concatenate(pairs_to) if pairs_to else np.zeros(0, dtype=np.int64)
    # Grey joined to a patch that reaches far enough stays: spread from there, neighbour by neighbour.
    for _ in range(4096):
        reached = kept[dst] & ~kept[src]
        if not reached.any():
            break
        kept[src[reached]] = True
    gone = grey & ~kept
    out[gone] = np.minimum(distance[gone], crease_m - margin_m)
    return out


def _half(field: np.ndarray, filled: np.ndarray, passes: int = 2) -> np.ndarray:
    """A field at half the size: each texel the mean of the filled ones it covers, the empty ones round the charts taking their
    neighbours' (the gutters)."""
    h = field.shape[0] // 2
    w = filled.astype(float).reshape(h, 2, h, 2).sum(axis=(1, 3))
    total = (field * filled).reshape(h, 2, h, 2).sum(axis=(1, 3))
    return _gutters(np.where(w > 0, total / np.maximum(w, 1e-9), 1.0), w > 0, passes)


def _fill_outward(image: np.ndarray, filled: np.ndarray) -> None:
    """The empty texels take the mean of the filled ones near them, by ever coarser copies of the map, so a small mipmap reads the
    paint at a chart's edge and not the hull's mean color."""
    levels = [(image.astype(np.float32) * filled[..., None], filled.astype(np.float32))]
    while levels[-1][1].shape[0] > 1 and levels[-1][1].min() == 0.0:
        colour, weight = levels[-1]
        h = weight.shape[0] // 2
        colour, weight = colour.reshape(h, 2, h, 2, -1).sum(axis=(1, 3)), weight.reshape(h, 2, h, 2).sum(axis=(1, 3))
        have = np.maximum(weight, 1.0)
        levels.append((colour / have[..., None], (weight > 0.0).astype(np.float32)))
    below = levels[-1][0]
    for colour, weight in levels[-2::-1]:
        below = np.where(weight[..., None] > 0.0, colour, np.repeat(np.repeat(below, 2, axis=0), 2, axis=1))
    image[~filled] = _to8(below[~filled] / 255.0)


def _gutters(field: np.ndarray, filled: np.ndarray, passes: int = 4) -> np.ndarray:
    """A field whose empty texels round the charts (the gutters) take their filled neighbours' values, so filtering at a chart's
    edge reads the chart."""
    out = np.where(filled, field, 1.0)
    have = filled.copy()
    for _ in range(passes):
        for axis in (0, 1):
            for step in (1, -1):
                take = np.roll(have, step, axis) & ~have
                out = np.where(take, np.roll(out, step, axis), out)
                have = have | take
    return out


# --- the atlas and the maps -------------------------------------------------------------------
@dataclass
class Atlas:
    """What the maps are baked from: the packed buffers, the material table and each part's name, phase and markings."""

    buffers: AtlasBuffers
    materials: tuple[Material, ...]
    part_names: tuple[str, ...]
    part_phases: tuple[tuple[float, float, float], ...]
    markings: tuple[Marking, ...]
    texel_m: float
    hull_mesh: Mesh
    part_platings: tuple[Plating, ...] = ()
    fine_mesh: Mesh | None = None  # the full-detail mesh whose shape a coarse render mesh's normal map carries (render_triangles)
    part_seams: tuple[SeamLayout, ...] = ()  # each part's drawn surface layout (M5-T40); empty: none
    grid: bool = True  # the generic staggered plating; a hull with drawn layouts turns it off


def srgb_to_linear8(rgb8: np.ndarray) -> np.ndarray:
    return srgb_to_linear(np.asarray(rgb8, dtype=float) / 255.0)


def decode_normal(rgb8: np.ndarray) -> np.ndarray:
    """A normal map's texels back to unit vectors (tangent space, Godot's +Y up)."""
    n = np.asarray(rgb8, dtype=float) / 255.0 * 2.0 - 1.0
    return unit(n)


def _srgb8(values: np.ndarray, rows: int = 1 << 20) -> np.ndarray:
    """Linear colours as sRGB bytes, a block of rows at a time: the same bytes, without whole-atlas float temporaries."""
    values = np.asarray(values)
    out = np.empty(values.shape, dtype=np.uint8)
    for start in range(0, len(values), rows):
        out[start : start + rows] = _to8(linear_to_srgb(values[start : start + rows]))
    return out


def metal_finish(finish: dict[str, float], pos: np.ndarray, painted: np.ndarray, roughness: np.ndarray, metallic: np.ndarray,
                 dirt: np.ndarray, seed: int, memo: dict[Any, Any] | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Painted metal, not plastic (M7-T16; a style opts in with ``extra["metal_finish"]``): the paint's roughness steps from panel to
    panel (``panel_m`` cells, +-``panel_rough``) and drifts within them (+-``noise_rough``), so a highlight breaks up across the plating;
    dirt (0..1) is rougher (``dirt_rough``) and duller (``dirt_metal``) than the metal under it."""
    def steps() -> tuple[np.ndarray, np.ndarray]:
        cell = np.floor(pos / float(finish.get("panel_m", 1.0))).astype(np.int64)
        cells, inverse = _lattice_cells(cell)  # each panel hashed once
        hashed = _hash01(cells[:, 0], cells[:, 1], cells[:, 2], np.full(len(cells), seed + 911, dtype=np.int64))
        return (2.0 * (hashed if inverse is None else hashed[inverse]) - 1.0,
                2.0 * value_noise(pos, float(finish.get("noise_m", 0.35)), seed + 913) - 1.0)

    key = ("metal_finish", seed, float(finish.get("panel_m", 1.0)), float(finish.get("noise_m", 0.35)))
    step, drift = _kept(memo, key, steps) if memo is not None else steps()
    shift = float(finish.get("panel_rough", 0.0)) * step + float(finish.get("noise_rough", 0.0)) * drift
    roughness = roughness + np.where(painted, shift, 0.0) + float(finish.get("dirt_rough", 0.0)) * dirt
    metallic = metallic * (1.0 - float(finish.get("dirt_metal", 0.0)) * dirt)
    return roughness, metallic


def worn_seams(style: Style, atlas: Atlas) -> tuple[Style, Atlas]:
    """The style and the atlas with the seams as the style wears them (Q69): the grid's grooves, hatches and lines and the drawn
    layouts' grooves at its shares of their full depth and width. A style at full shares (the hulls pinned until T74) bakes as before."""
    depth, width = style.seam_depth, style.seam_width
    if depth == 1.0 and width == 1.0:
        return style, atlas
    worn = dataclasses.replace(style, panel_line_width_m=style.panel_line_width_m * width, groove_depth_m=style.groove_depth_m * depth,
                               hatch_depth_m=style.hatch_depth_m * depth, seam_depth=1.0, seam_width=1.0)
    return worn, dataclasses.replace(atlas, part_seams=tuple(layout.softened(depth, width) for layout in atlas.part_seams))


def bake_maps(atlas: Atlas, style: Style, seed: int, occlusion: bool = True, paintable: Sequence[str] = (),
              normal_scale: int = NORMAL_SCALE, stripe_mask: bool = False) -> dict[str, np.ndarray]:
    """The four maps as 8-bit RGB arrays: ``albedo`` (sRGB), ``normal`` (tangent space, +Y up, ``normal_scale`` times the atlas),
    ``orm`` and ``emissive`` (sRGB). With ``paintable`` material names the albedo is RGBA, its alpha where a livery may paint (M4-T30b):
    those materials, less the chipped edges and the markings. With ``stripe_mask`` the alpha is instead how much of a texel is the
    ``livery`` coats' paint, which a wing recolors."""
    style, atlas = worn_seams(style, atlas)
    b = atlas.buffers
    size = b.size
    filled = b.filled
    memo = _shared(b)
    idx, pos, nrm, mat, part = _kept(memo, ("texels",), lambda: (lambda i: (i, b.position[i], b.normal[i], b.material[i], b.part[i]))(
        np.nonzero(filled)))
    n = len(mat)
    table = atlas.materials
    albedo = np.array([m.albedo for m in table], dtype=float)[mat]
    paneled = np.array([m.paneled for m in table], dtype=bool)[mat]
    metallic = np.array([m.metallic for m in table], dtype=float)[mat]
    roughness = np.array([m.roughness_value for m in table], dtype=float)[mat]
    transmittance = np.array([m.transmittance for m in table], dtype=float)[mat]
    emissive = np.array([m.emissive for m in table], dtype=float)[mat]
    strength = np.array([m.emissive_strength for m in table], dtype=float)[mat]
    glass = transmittance > 0.0
    names = list(atlas.part_names)

    # Base coats painted by pattern (M7-T04), under the plating, the seams and the wear.
    striped = np.zeros(n if stripe_mask else 0)  # how much of each texel is a coat the livery recolors
    for marking in atlas.markings:
        if marking.kind != "paint":
            continue
        sel = (np.ones(n, dtype=bool) if not marking.part else part == names.index(marking.part)) & ~glass
        if sel.any():
            cover = _kept(memo, ("paint", id(marking)),
                          lambda m=marking, sel=sel: np.clip(np.asarray(m.params["cover"](pos[sel] - np.asarray(m.params.get("origin", (0.0, 0.0, 0.0))),
                                                                                       nrm[sel]), dtype=float), 0.0, 1.0))
            albedo[sel] = albedo[sel] * (1.0 - cover)[:, None] + np.asarray(marking.colour, dtype=float) * cover[:, None]
            if stripe_mask:
                striped[sel] = striped[sel] * (1.0 - cover) + (cover if marking.params.get("livery") else 0.0)

    # The paint: each part's plating (panel lines and tint) with the part's own phase.
    on_line = np.zeros(n, dtype=bool)
    lattice_aft = np.full(n, np.inf)
    lattice_cell = np.zeros((n, 3), dtype=np.int64)
    platings = atlas.part_platings or (tuple(plating_for(name, atlas.hull_mesh, style) for name in atlas.part_names) if atlas.grid else ())
    chart_normal = _kept(_shared(b), ("chart_normals",), lambda: _chart_normals(b))
    for p_index, phase in enumerate(atlas.part_phases if atlas.grid else ()):
        sel = part == p_index
        if not sel.any():
            continue
        lattice = plating_lattice(style, pos[sel], nrm[sel], platings[p_index], phase, chart_normal[b.chart[idx][sel]])
        painted = paneled[sel]
        factor = np.where(lattice["on_line"], style.panel_line_darkness, lattice["tint"])
        factor = np.where(lattice["hatch"], factor * 0.93, factor)
        albedo[sel] *= np.where(painted, factor, 1.0)[:, None]
        on_line[sel] = lattice["on_line"] & painted
        lattice_aft[sel] = np.where(painted, lattice["aft_m"], np.inf)
        lattice_cell[sel] = np.stack([lattice["cu"], lattice["cv"], lattice["drop"]], axis=1)

    # The drawn layouts (M5-T40): seam lines, and each plate's tone and sheen.
    plate_rough = np.zeros(n)
    # The layouts' relief, kept for the normal map: at the atlas's own size it is these same texels (M7-T24: evaluated once).
    seam_height = np.zeros((size, size)) if normal_scale == 1 and not atlas.grid else None
    for p_index, layout in enumerate(atlas.part_seams):
        sel = part == p_index
        if not layout or not sel.any():
            continue
        drawn = layout.evaluate(pos[sel], nrm[sel], *seam_size(atlas.texel_m))
        painted = paneled[sel]
        if seam_height is not None:
            seam_height[idx[0][sel], idx[1][sel]] = 0.0 + np.where(painted, drawn.height, 0.0)
        factor = drawn.tint * (1.0 - (1.0 - style.panel_line_darkness) * drawn.line)
        albedo[sel] *= np.where(painted, factor, 1.0)[:, None]
        on_line[sel] |= painted & (drawn.line > 0.5)
        plate_rough[sel] = np.where(painted, drawn.rough, 0.0)
        metallic[sel] += np.where(painted, drawn.metal, 0.0)

    # Weathering, seeded: worn sharp edges, streaks trailing aft from the seams, smudges and grime over the paint (Q37: no bare metal
    # unless the style asks for it).
    extra = dict(style.extra)
    bare_metal = float(extra.get("bare_metal", 1.0))
    seeds = np.full(n, seed, dtype=np.int64)
    k = wear_scale(style)
    soft = 0.01 * k  # a marking's edge, a texel or so wide
    noise_fine = _kept(memo, ("noise", 0.11 * k, seed + 1), lambda: value_noise(pos, 0.11 * k, seed + 1))
    noise_coarse = _kept(memo, ("noise", style.grime_scale_m, seed + 2), lambda: value_noise(pos, style.grime_scale_m, seed + 2))
    edge = np.clip(1.0 - b.edge_distance[idx] / style.edge_wear_width_m, 0.0, 1.0)
    plain = np.array([m.smooth for m in table], dtype=bool)[mat]  # smooth finishes (gun barrels) stay clean
    chips = np.clip((edge * (0.35 + noise_fine) - (1.0 - style.edge_wear)) * 3.0, 0.0, 1.0) * ~glass * ~plain
    # A weathering term a style sets to nothing is left out (the same maps: it would add or multiply by zero).
    if style.streaks:
        streak_seed = _hash01(lattice_cell[:, 0], lattice_cell[:, 1], lattice_cell[:, 2] + 17, seeds)
        streak_on = np.clip((streak_seed - 0.45) / 0.55, 0.0, 1.0)
        across = _hash01(lattice_cell[:, 0], lattice_cell[:, 1], np.floor(noise_fine * 7.0).astype(np.int64), seeds + 3)
        fade = np.exp(-np.where(np.isfinite(lattice_aft), lattice_aft, 1e3) / (float(extra.get("streak_length_m", 0.2)) * k))
        streak = style.streaks * streak_on * fade * (across > 0.45) * paneled
        del streak_seed, streak_on, across, fade
    else:
        streak = np.zeros(n)
    del seeds, lattice_cell, lattice_aft  # per-texel arrays only the streaks read
    if float(extra.get("smudge", 0.0)):
        smudge_scale = float(extra.get("smudge_scale_m", 0.45)) * k
        smudge_noise = _kept(memo, ("smudge", smudge_scale, seed + 5),
                             lambda: value_noise(pos * np.array([1.0, 1.0, 0.35]), smudge_scale, seed + 5))  # long fore and aft
        smudge = float(extra.get("smudge", 0.0)) * np.clip((smudge_noise - 0.55) / 0.25, 0.0, 1.0) ** 1.5 * paneled
    else:
        smudge = np.zeros(n)
    if float(extra.get("speckle", 0.0)):
        speckle_noise = _kept(memo, ("noise", 0.035 * k, seed + 6), lambda: value_noise(pos, 0.035 * k, seed + 6))
        speckle = float(extra.get("speckle", 0.0)) * (2.0 * speckle_noise - 1.0) * paneled
    else:
        speckle = np.zeros(n)
    grime = np.where(plain, 1.0, 1.0 + style.grime * (2.0 * noise_coarse - 1.0) + speckle)
    albedo *= (grime * (1.0 - streak) * (1.0 - smudge))[:, None]
    if bare_metal > 0.0:
        bare = np.array([0.42, 0.42, 0.44])
        worn = chips * bare_metal
        albedo = albedo * (1.0 - worn)[:, None] + bare * worn[:, None]
        roughness = roughness - 0.25 * worn
        metallic = metallic * (1.0 - worn) + 0.85 * worn
    else:
        albedo *= (1.0 - 0.3 * chips)[:, None]  # worn edges show dark primer, not metal
    paint_roughness = extra.get("paint_roughness")
    if paint_roughness is not None:
        matte = paneled & (metallic < 0.3) & ~glass
        roughness = np.where(matte, float(paint_roughness), roughness)
    roughness = roughness + 0.25 * on_line + 0.1 * smudge + plate_rough
    mottle = float(extra.get("mottle", 0.0))
    if mottle > 0.0:
        # Broad, soft tonal patches (M10-T68's v5): smooth at a metre a texel, where hard-edged plates would blur into blocks.
        scale = float(extra.get("mottle_m", 12.0))
        wander = value_noise(pos, scale, seed + 41) + 0.5 * value_noise(pos, scale / 3.0, seed + 43)
        albedo *= (1.0 + mottle * (wander / 1.5 * 2.0 - 1.0) * paneled * ~glass)[:, None]
    crease_m = float(extra.get("crease_band_m", 0.0))
    band_field = None
    if crease_m > 0.0:
        to_edge = b.edge_distance if b.band_distance is None else b.band_distance
        if extra.get("crease_band_in_shader"):
            # The band's distance field, for the hull shader to cut sharp at any range (M10-T68's v5): 0 on the edge, 1 at twice the
            # band's width or more, and away from the paint; a map of its own (``band``).
            distance = to_edge[idx]
            fill_m = float(extra.get("crease_band_fill_m", 0.0))
            if fill_m > 0.0 and b.face is not None:
                fill_names = set(extra.get("crease_band_fill_materials", ()))
                fillable = np.array([m.name in fill_names for m in table], dtype=bool)[mat] & paneled & ~glass
                plane = _face_planes(atlas.hull_mesh)[b.face[idx]]
                group = np.unique(np.column_stack([part, plane]), axis=0, return_inverse=True)[1].reshape(-1)  # a part's flat face
                distance = _without_slivers(pos, distance, group, fillable, crease_m, fill_m, 1.5 * atlas.texel_m, 0.4 * atlas.texel_m)
            band_field = np.where(paneled & ~glass, np.clip(distance / (2.0 * crease_m), 0.0, 1.0), 1.0)
        else:
            # A darker, rougher band of even width along every crease and rim of the plating (M10-T68's skin), so the corners read
            # from mid range; its edge is softened so it does not step.
            soft_edge = float(extra.get("crease_band_soft_texels", 1.0)) * atlas.texel_m
            band = np.clip((crease_m - to_edge[idx]) / soft_edge + 0.5, 0.0, 1.0) * paneled * ~glass
            albedo *= (1.0 - (1.0 - float(extra.get("crease_band_shade", 0.6))) * band)[:, None]
            roughness = roughness + float(extra.get("crease_band_rough", 0.1)) * band

    # The markings, in world space, on their parts; what they cover is kept from the livery's paint, except a ``ground`` marking:
    # a clean coat the livery paints over (the crew shuttle's band, M10-T97).
    marked = np.zeros(n)
    ground = np.zeros(n)
    window_glow = np.zeros((n, 3))
    window_strength = np.zeros(n)
    for marking in atlas.markings:
        if marking.kind in ("paint", "refinish"):
            continue
        sel = np.ones(n, dtype=bool) if not marking.part else part == names.index(marking.part)
        sel &= ~glass
        if "reach_m" in marking.params:  # a local decal: only the texels in its box, so a big atlas is not copied whole
            for axis in range(3):
                sel &= np.abs(pos[:, axis] - marking.params["centre"][axis]) <= marking.params["reach_m"]
        if not sel.any():
            continue
        p = pos[sel]
        colour = np.asarray(marking.colour, dtype=float)
        cover = np.zeros(int(sel.sum()))
        q = marking.params
        if marking.kind == "finish":
            at = p - np.asarray(q.get("origin", (0.0, 0.0, 0.0)))
            laid = np.clip(np.asarray(q["cover"](at, nrm[sel]), dtype=float), 0.0, 1.0) * paneled[sel]
            roughness[sel] += q["rough"] * laid
            metallic[sel] += q["metal"] * laid
            continue
        if marking.kind == "band":
            axis = np.asarray(q["axis"])
            along = (p - np.asarray(q["centre"])) @ axis
            cover = np.clip((0.5 * q["width_m"] - np.abs(along - q["at_m"])) / soft + 0.5, 0.0, 1.0)
        elif marking.kind == "picture":
            colour, cover, hollow, plain_skin = q["draw"](p - np.asarray(q["origin"]), nrm[sel])
            roughness[sel] += (HOLLOW_ROUGHNESS - roughness[sel]) * hollow
        elif marking.kind in ("text", "rect"):
            facing = np.asarray(q["facing"])
            face = np.clip((nrm[sel] @ facing - 0.3) / 0.2, 0.0, 1.0)
            d = p - np.asarray(q["centre"])
            uv = np.stack([d @ np.asarray(q["right"]), d @ np.asarray(q["up"])], axis=1)
            if marking.kind == "text":
                cover = text_coverage(uv, q["text"], q["height_m"], q["stroke_m"]) * face
            else:
                half = 0.5 * np.asarray(q["size_m"])
                inside = np.clip((half - np.abs(uv)) / soft + 0.5, 0.0, 1.0)
                cover = inside[:, 0] * inside[:, 1] * face
        elif marking.kind == "windows":
            cover, glow = _kept(memo, ("windows", id(marking), seed),
                                lambda q=q, p=p, sel=sel: _window_cover(q, p, nrm[sel], max(atlas.texel_m, soft), seed))
            rows = np.flatnonzero(sel)
            window_glow[rows] = np.maximum(window_glow[rows], glow[:, None] * colour)
            window_strength[rows] = np.where(glow > 0.0, q["strength"], window_strength[rows])
            colour = np.array([0.018, 0.02, 0.024])  # dark glass where a window is unlit, and round the glow where it is
            roughness[sel] = roughness[sel] * (1.0 - cover) + 0.15 * cover
        elif marking.kind == "emblem":
            facing = np.asarray(q["facing"])
            d = p - np.asarray(q["centre"])
            near = np.clip((nrm[sel] @ facing - 0.3) / 0.2, 0.0, 1.0) * (np.abs(d @ facing) < q["depth_m"])
            uv = np.stack([d @ np.asarray(q["right"]), d @ np.asarray(q["up"])], axis=1)
            body, trim = hull_decals.emblem(uv, q["height_m"], soft)
            body, trim = body * near, trim * near
            cover = body + trim
            colour = (body[:, None] * colour + trim[:, None] * np.asarray(q["trim"])) / np.maximum(cover, 1e-6)[:, None]
        elif marking.kind == "flood":
            glow = hull_decals.flood_pool(p, nrm[sel], np.asarray(q["centre"]), np.asarray(q["direction"]), q["outer_deg"], q["inner_deg"],
                                          q["range_m"])
            rows = np.flatnonzero(sel)
            # Lit paint, not a glow over it: the pool takes the colour of what it lands on, so an emblem in it keeps its blue.
            lit = np.clip(albedo[sel] / FLOOD_GREY, 0.0, 1.0)
            window_glow[rows] = np.maximum(window_glow[rows], glow[:, None] * colour * lit)
            window_strength[rows] = np.where(glow > 0.0, np.maximum(q["strength"], window_strength[rows]), window_strength[rows])
        elif marking.kind == "soot":
            direction = np.asarray(q["direction"])
            d = p - np.asarray(q["exit"])
            along = d @ direction
            radial = np.linalg.norm(d - along[:, None] * direction, axis=1)
            spread = q["radius_m"] * (1.0 + 1.5 * along / q["length_m"])
            cone = np.exp(-((radial / np.maximum(spread, 1e-6)) ** 2)) * np.exp(-np.maximum(along, 0.0) / q["length_m"])
            cover = np.where(along > -0.15, cone, 0.0) * q["strength"] * style.soot * (0.7 + 0.3 * noise_fine[sel])
            colour = np.array([0.012, 0.011, 0.01])
            roughness[sel] += 0.3 * cover
        albedo[sel] = albedo[sel] * (1.0 - cover)[:, None] + colour * cover[:, None]
        if marking.kind != "soot":
            metallic[sel] *= 1.0 - 0.6 * cover
            if marking.kind == "picture":
                metallic[sel] += (1.0 - metallic[sel]) * hollow
            kept = ground if q.get("ground") else marked
            kept[np.flatnonzero(sel)] = np.maximum(kept[np.flatnonzero(sel)], np.maximum(cover, plain_skin) if marking.kind == "picture" else cover)

    def glow_map() -> np.ndarray:  # the same in every texture set
        surface_strength = np.where(glass, surface_emissive_strength(table, True), surface_emissive_strength(table, False, atlas.markings))
        scale = np.where(surface_strength > 0.0, strength / np.maximum(surface_strength, 1e-9), 0.0)
        window_scale = np.where(surface_strength > 0.0, window_strength / np.maximum(surface_strength, 1e-9), 0.0)
        glow = np.clip(np.maximum(emissive * scale[:, None], window_glow * window_scale[:, None]), 0.0, 1.0)
        emissive_map8 = np.zeros((size, size, 3), dtype=np.uint8)  # an empty texel is 0 either way; only the filled ones are converted
        emissive_map8[idx] = _srgb8(glow)
        return emissive_map8

    emissive_map8 = _kept(memo, ("emissive", seed), glow_map)  # made now so its per-texel inputs can go
    del emissive, strength, window_glow, window_strength

    # Painted metal (M7-T16, the styles that ask for it): roughness per panel, dirt rough and dull.
    finish = extra.get("metal_finish")
    if finish:
        dirt = np.clip(streak + smudge + np.clip(1.0 - 2.0 * noise_coarse, 0.0, 1.0) * float(finish.get("grime_dirt", 0.5))
                       + float(finish.get("chip_dirt", 0.0)) * chips + float(finish.get("seam_dirt", 0.0)) * on_line, 0.0, 1.0)
        # M7-T17: chipped edges and seams count as dirt too, and a style may keep the dirt off its bare metal (the paint only).
        dirty = ((paneled & ~glass) if finish.get("dirt_on_paint_only") else ~glass) & ~plain
        roughness, metallic = metal_finish(finish, pos, paneled & ~glass, roughness, metallic, dirt * dirty, seed, memo)

    # A part finished anew, over everything that set its roughness and metal so far.
    for marking in atlas.markings:
        if marking.kind == "refinish":
            sel = (np.ones(n, dtype=bool) if not marking.part else part == names.index(marking.part)) & ~glass
            if sel.any():
                roughness[sel], metallic[sel] = marking.params["field"](pos[sel], nrm[sel], roughness[sel], metallic[sel])

    # The normal map: the plating's relief at twice the atlas's resolution, Godot's +Y up (Q34).
    normal8 = _normal_map(atlas, style, platings, normal_scale, seam_height)

    # Occlusion, roughness and metal; emissive scaled per surface so one map serves both.
    occ = _occlusion(atlas, seed) if occlusion else np.ones((size, size))
    # Each channel goes to bytes on its own, so no float copy of all three is held (the same bytes).
    orm8 = np.empty((size, size, 3), dtype=np.uint8)
    occ_channel = np.where(filled, occ, 1.0)
    del occ
    planar = dict(style.extra).get("planar_detail")
    if planar and not occlusion:
        # Texels whose detail tile is laid flat in their own facet (M7-T24, the station hull shader): the slanted facets of the named
        # parts, marked in the occlusion channel, which a hull baked without occlusion does not use.
        wanted = np.isin(part, [names.index(p) for p in planar["parts"] if p in names])
        slanted = np.abs(nrm).max(axis=1) < float(planar["max_axis"])
        occ_channel[idx[0][wanted & slanted], idx[1][wanted & slanted]] = 0.0
    orm_rough = np.full((size, size), 0.7)
    orm_rough[idx] = np.clip(roughness, 0.02, 1.0)
    orm8[..., 0] = _to8(occ_channel)
    del occ_channel
    orm8[..., 1] = _to8(orm_rough)
    del orm_rough
    orm_metal = np.zeros((size, size))
    orm_metal[idx] = np.clip(metallic, 0.0, 1.0)
    orm8[..., 2] = _to8(orm_metal)
    del orm_metal

    mean = albedo[~glass].mean(axis=0) if (~glass).any() else albedo.mean(axis=0)
    # Converted texel by texel, so only the filled texels and the one colour round them (the same bytes as the whole map's).
    albedo8 = np.empty((size, size, 3), dtype=np.uint8)
    albedo8[idx] = _srgb8(np.clip(albedo, 0.0, 1.0))
    albedo8[~filled] = _to8(linear_to_srgb(np.clip(mean, 0.0, 1.0)[None, :]))[0]
    if stripe_mask:
        mask = np.zeros((size, size))
        mask[idx] = striped * (1.0 - marked)
        albedo8 = np.concatenate([albedo8, _to8(mask)[..., None]], axis=-1)
    if style.extra.get("clean_edges"):
        _fill_outward(albedo8, filled)  # the mask with its paint, so no edge keeps the built color under a wing's
    if style.extra.get("clean_finish"):
        _fill_outward(orm8, filled)  # where the metal tells skin from paint, a small mipmap must not read the empty texels' none
    if paintable and not stripe_mask:
        may_paint = np.isin(np.array([m.name for m in table])[mat], list(paintable)) & ~glass
        paint = np.zeros((size, size))
        paint[idx] = np.maximum(np.where(may_paint, np.clip(1.0 - chips - marked, 0.0, 1.0), 0.0), ground * ~glass)
        albedo8 = np.concatenate([albedo8, _to8(paint)[..., None]], axis=-1)
    out = {
        "albedo": albedo8,
        "normal": normal8,
        "orm": orm8,
        "emissive": emissive_map8,
        "mean_albedo": mean,
    }
    if band_field is not None:
        # The band's field, a map of its own at the atlas's size (at half, its 1.9 m texels left lumps on small faces; a piece
        # with finer texels may take half, ``crease_band_map_shrink``), no band under a marking, as the baked band has none.
        full = np.ones((size, size))
        full[idx] = np.maximum(band_field, np.maximum(marked, ground))
        shrink = int(style.extra.get("crease_band_map_shrink", 1))
        if shrink not in (1, 2):
            raise ValueError(f"crease_band_map_shrink is 1 or 2, not {shrink}")
        out["band"] = _to8(_gutters(full, filled) if shrink == 1 else _half(full, filled))
    return out


def surface_emissive_strength(materials: Sequence[Material], glass: bool, markings: Sequence[Marking] = ()) -> float:
    """The emission energy of one surface: the strongest glow among its materials and, on the opaque surface, its window rows (the map
    holds each glow's share of it)."""
    strengths = [m.emissive_strength for m in materials if (m.transmittance > 0.0) == glass]
    if not glass:
        strengths += [float(m.params["strength"]) for m in markings if m.kind in ("windows", "flood")]
    return max(strengths) if strengths else 0.0


__all__ = ["Atlas", "Marking", "NORMAL_SCALE", "wear_scale", "Plating", "bake_maps", "decode_normal", "glyph_strokes", "plating_for", "plating_lattice",
           "srgb_to_linear8", "surface_emissive_strength", "text_coverage", "value_noise"]

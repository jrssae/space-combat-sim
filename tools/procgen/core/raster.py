"""Atlas-space buffers (M4-T30a): what every texel of a hull's texture atlas knows about the surface it covers.

Each triangle is rasterised in texture space with a little conservative padding, so even a sliver marks the texels it touches and a
triangle smaller than a texel still marks one. The buffers hold the world position, the smooth normal, the part, material and chart
ids and the distance to the nearest sharp mesh edge; every texture map is then a function of these buffers. A dilation afterwards
copies the buffers into the gutters so filtering and mipmaps read paint, not black.
"""

from __future__ import annotations

import math
from collections import defaultdict
from dataclasses import dataclass

import numpy as np

from .geometry import Mesh

PAD_PX = 0.6  # conservative padding, texels: a texel whose centre is this close to a triangle belongs to it
SHARP_ANGLE_DEG = 35.0


@dataclass
class AtlasBuffers:
    size: int
    mask: np.ndarray  # covered by a triangle
    filled: np.ndarray  # covered or dilated into
    position: np.ndarray
    normal: np.ndarray
    part: np.ndarray
    material: np.ndarray
    chart: np.ndarray
    edge_distance: np.ndarray
    overlaps: int = 0
    band_distance: np.ndarray | None = None  # to the nearest band edge, when a style's crease band asks for its own edges
    face: np.ndarray | None = None  # the triangle under each texel, when a style's crease band asks for its own edges

    @staticmethod
    def empty(size: int) -> AtlasBuffers:
        return AtlasBuffers(
            size,
            np.zeros((size, size), dtype=bool),
            np.zeros((size, size), dtype=bool),
            np.zeros((size, size, 3), dtype=np.float64),
            np.zeros((size, size, 3), dtype=np.float64),
            np.full((size, size), -1, dtype=np.int32),
            np.full((size, size), -1, dtype=np.int32),
            np.full((size, size), -1, dtype=np.int32),
            np.full((size, size), np.inf, dtype=np.float64),
        )


def sharp_edges(mesh: Mesh, angle_deg: float = SHARP_ANGLE_DEG, face_part: np.ndarray | None = None) -> np.ndarray:
    """``(faces, 3)``: whether the edge from corner k to k + 1 is a crease over ``angle_deg`` or an open rim (by vertex position);
    with ``face_part``, also where two parts meet (a crease band's joins between plates, however shallow)."""
    if mesh.face_count == 0:
        return np.zeros((0, 3), dtype=bool)
    rounded = np.round(mesh.vertices, 5)
    _, by_position = np.unique(rounded, axis=0, return_inverse=True)
    by_position = by_position.reshape(-1)
    f = by_position[mesh.faces]
    edges = np.stack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]], axis=1).reshape(-1, 2)
    edges.sort(axis=1)
    keys = edges[:, 0] * (int(by_position.max()) + 2) + edges[:, 1]
    unique, inverse, counts = np.unique(keys, return_inverse=True, return_counts=True)
    inverse = inverse.reshape(-1)
    normals = mesh.face_normals()
    face_of_slot = np.repeat(np.arange(mesh.face_count), 3)
    # The sum of the normals of the faces on an edge: two parallel faces give length 2, a crease less.
    summed = np.zeros((len(unique), 3))
    np.add.at(summed, inverse, normals[face_of_slot])
    cos_half = math.cos(math.radians(angle_deg) / 2.0)
    two_faces = counts == 2
    sharp_edge = ~two_faces | (np.linalg.norm(summed, axis=1) < 2.0 * cos_half)
    if face_part is not None:
        parts = np.asarray(face_part)[face_of_slot]
        lowest = np.full(len(unique), np.iinfo(np.int64).max)
        highest = np.full(len(unique), np.iinfo(np.int64).min)
        np.minimum.at(lowest, inverse, parts)
        np.maximum.at(highest, inverse, parts)
        sharp_edge |= lowest != highest
    return sharp_edge[inverse].reshape(-1, 3)


def _segment_distance(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    length2 = float(ab @ ab)
    if length2 < 1e-18:
        return np.linalg.norm(p - a, axis=1)
    t = np.clip(((p - a) @ ab) / length2, 0.0, 1.0)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def _segments_distance(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Distance from each of points ``p`` (n, 3) to the nearest of segments ``a``-``b`` (m, 3 each)."""
    best = np.full(len(p), np.inf)
    ab = b - a
    length2 = np.maximum(np.einsum("ij,ij->i", ab, ab), 1e-18)
    for s in range(0, len(a), 256):
        t = np.clip(np.einsum("nk,mk->nm", p, ab[s:s + 256]) - np.einsum("mk,mk->m", a[s:s + 256], ab[s:s + 256])[None, :], 0.0, None)
        t = np.minimum(t / length2[s:s + 256][None, :], 1.0)
        nearest = a[s:s + 256][None, :, :] + t[:, :, None] * ab[s:s + 256][None, :, :]
        best = np.minimum(best, np.linalg.norm(p[:, None, :] - nearest, axis=2).min(axis=1))
    return best


BAND_BEHIND_M = 0.15  # a band edge this far behind a face's plane lies under it (a fitting's buried end), not on it


def _band_segments(corners: np.ndarray, face_part: np.ndarray, band_sharp: np.ndarray) -> dict[int, tuple[np.ndarray, ...]]:
    """Each part's band edges as segments (starts, ends), their boxes and the normal of the face each belongs to, so a texel finds
    the nearest edge of its own part whichever of the part's triangles it lies in, and only the edges of faces turned its way
    (not the back face's edges through a thin plate)."""
    normals = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    out = {}
    for part in np.unique(face_part):
        faces = np.flatnonzero(face_part == part)
        rows, ks = np.nonzero(band_sharp[faces])
        if not len(rows):
            continue
        a = corners[faces[rows], ks]
        b = corners[faces[rows], (ks + 1) % 3]
        out[int(part)] = (a, b, np.minimum(a, b), np.maximum(a, b), normals[faces[rows]])
    return out


def _boxes_near(lo: np.ndarray, hi: np.ndarray, low: np.ndarray, high: np.ndarray) -> np.ndarray:
    """Which of the boxes ``lo``..``hi`` meet the box ``low``..``high``, in order; an axis at a time, as few pass the first (a hull is long)."""
    near = np.flatnonzero((hi[:, 2] >= low[2]) & (lo[:, 2] <= high[2]))
    for k in (1, 0):
        near = near[(hi[near, k] >= low[k]) & (lo[near, k] <= high[k])]
    return near


def flat_outlines(mesh: Mesh, min_width_m: float, normal_dot: float = 0.999) -> np.ndarray:
    """``(faces, 3)``: the outline of every flat region of the mesh at least ``min_width_m`` across (twice its area over its
    perimeter), a region being triangles that share an edge, face the same way and lie in one plane. A big plate's outline,
    wherever its bevel or neighbour meets it at a shallow angle; not a thin facet of a round part, nor a quad's diagonal."""
    if mesh.face_count == 0:
        return np.zeros((0, 3), dtype=bool)
    _, by_position = np.unique(np.round(mesh.vertices, 5), axis=0, return_inverse=True)
    f = by_position.reshape(-1)[mesh.faces]
    edges = np.stack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]], axis=1).reshape(-1, 2)
    edges.sort(axis=1)
    keys = edges[:, 0] * (int(f.max()) + 2) + edges[:, 1]
    _, inverse = np.unique(keys, return_inverse=True)
    inverse = inverse.reshape(-1)
    normals = mesh.face_normals()
    face_of_slot = np.repeat(np.arange(mesh.face_count), 3)
    parent = np.arange(mesh.face_count)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    order = np.argsort(inverse, kind="stable")
    sorted_keys = inverse[order]
    for k in range(len(order) - 1):
        if sorted_keys[k] != sorted_keys[k + 1]:
            continue
        a, b = face_of_slot[order[k]], face_of_slot[order[k + 1]]
        if normals[a] @ normals[b] >= normal_dot:  # sharing an edge and facing alike: one plane, a warped quad's halves too
            parent[find(int(a))] = find(int(b))
    region = np.array([find(i) for i in range(mesh.face_count)])
    slot_region = region[face_of_slot]
    # An outline slot: no other slot of its region shares the edge.
    pair_key = inverse.astype(np.int64) * (mesh.face_count + 1) + slot_region
    _, first, counts = np.unique(pair_key, return_index=True, return_counts=True)
    count_of = counts[np.unique(pair_key, return_inverse=True)[1]]
    outline = count_of == 1
    corners = mesh.vertices[mesh.faces]
    lengths = np.linalg.norm(corners[:, [1, 2, 0]] - corners, axis=2).reshape(-1)
    area = np.bincount(region, weights=mesh.face_areas(), minlength=mesh.face_count)
    perimeter = np.bincount(slot_region, weights=lengths * outline, minlength=mesh.face_count)
    wide = 2.0 * area >= min_width_m * np.maximum(perimeter, 1e-9)
    return (outline & wide[slot_region]).reshape(-1, 3)


def continued_in_plane(mesh: Mesh, candidates: np.ndarray, probe_m: float = 0.05, plane_m: float = 0.05, cell_m: float = 8.0) -> np.ndarray:
    """``(faces, 3)``: which of the ``candidates`` edges the surface carries on past, flat: a point just beyond the edge, in its
    face's plane, lies on another face of that plane facing the same way. Such an edge is no corner, whatever the triangles say
    (a cut that leaves a T-junction, two parts laid flush side by side)."""
    out = np.zeros_like(candidates, dtype=bool)
    rows, ks = np.nonzero(candidates)
    if not len(rows):
        return out
    corners = mesh.vertices[mesh.faces]
    normals = mesh.face_normals()
    offsets = np.einsum("ij,ij->i", normals, corners[:, 0])
    lo, hi = corners.min(1) - plane_m, corners.max(1) + plane_m
    grid: dict[tuple[int, int, int], list[int]] = defaultdict(list)
    for f in range(len(corners)):
        c0, c1 = np.floor(lo[f] / cell_m).astype(int), np.floor(hi[f] / cell_m).astype(int)
        for x in range(c0[0], c1[0] + 1):
            for y in range(c0[1], c1[1] + 1):
                for z in range(c0[2], c1[2] + 1):
                    grid[(x, y, z)].append(f)
    a = corners[rows, ks]
    b = corners[rows, (ks + 1) % 3]
    c = corners[rows, (ks + 2) % 3]
    n = normals[rows]
    away = np.cross(b - a, n)
    away /= np.maximum(np.linalg.norm(away, axis=1, keepdims=True), 1e-12)
    away *= np.where(np.einsum("ij,ij->i", c - a, away) > 0.0, -1.0, 1.0)[:, None]
    probes = 0.5 * (a + b) + probe_m * away
    for e, (f, p) in enumerate(zip(rows, probes, strict=True)):
        near = np.asarray(grid.get(tuple(np.floor(p / cell_m).astype(int)), ()), dtype=np.int64)
        near = near[(near != f) & np.all((lo[near] <= p) & (p <= hi[near]), axis=1)] if len(near) else near
        if not len(near):
            continue
        near = near[(normals[near] @ n[e] > 0.999) & (np.abs(offsets[near] - n[e] @ p) < plane_m)]
        for g in near:
            t = corners[g]
            v0, v1, v2 = t[1] - t[0], t[2] - t[0], p - t[0]
            d00, d01, d11, d20, d21 = v0 @ v0, v0 @ v1, v1 @ v1, v2 @ v0, v2 @ v1
            den = d00 * d11 - d01 * d01
            if abs(den) < 1e-12:
                continue
            v = (d11 * d20 - d01 * d21) / den
            w = (d00 * d21 - d01 * d20) / den
            if v >= -1e-6 and w >= -1e-6 and v + w <= 1.0 + 1e-6:
                out[f, ks[e]] = True
                break
    return out


def _nearest_in(at: np.ndarray, corners: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The weights of the point of a flat triangle nearest to each of the points ``at``, and how far away it is (0 inside)."""
    a, ab, ac = corners[0], corners[1] - corners[0], corners[2] - corners[0]
    area = ab[0] * ac[1] - ab[1] * ac[0]
    best = np.zeros((len(at), 3))
    away = np.full(len(at), np.inf)
    for k in range(3):
        p, way = corners[k], corners[(k + 1) % 3] - corners[k]
        t = np.clip(((at - p) @ way) / max(float(way @ way), 1e-18), 0.0, 1.0)
        off = at - p - t[:, None] * way
        far = np.sqrt((off * off).sum(axis=1))
        near = far < away
        away = np.where(near, far, away)
        weights = np.zeros((len(at), 3))
        weights[:, k], weights[:, (k + 1) % 3] = 1.0 - t, t
        best[near] = weights[near]
    if abs(area) > 1e-9:
        d = at - a
        v, w = (d[:, 0] * ac[1] - d[:, 1] * ac[0]) / area, (ab[0] * d[:, 1] - ab[1] * d[:, 0]) / area
        within = (v >= 0.0) & (w >= 0.0) & (v + w <= 1.0)
        best[within] = np.column_stack([1.0 - v - w, v, w])[within]
        away = np.where(within, 0.0, away)
    return best, away


def rasterize(
    size: int,
    uv01: np.ndarray,
    corners: np.ndarray,
    corner_normals: np.ndarray,
    face_part: np.ndarray,
    face_material: np.ndarray,
    face_chart: np.ndarray,
    sharp: np.ndarray,
    band_sharp: np.ndarray | None = None,
    band_reach_m: float = 4.0,
    nearest: bool = False,
) -> AtlasBuffers:
    """Rasterise every triangle into the buffers (``uv01`` ``(F, 3, 2)``, u right, v down, both 0..1); ``band_sharp`` (the edges a
    crease band follows) adds ``band_distance``: each texel's distance to the nearest of its part's band edges within
    ``band_reach_m`` (any of the part's triangles may hold that edge: a big face is split into triangles that touch none). With
    ``nearest`` a texel in a triangle's padding takes the triangle's nearest point, and only where no nearer triangle has it: slivers
    otherwise smear what they touch, which shows as dots along a painted edge."""
    outside = np.full((size, size), np.inf, dtype=np.float32) if nearest else None
    buffers = AtlasBuffers.empty(size)
    segments: dict = {}
    if band_sharp is not None:
        segments = _band_segments(np.asarray(corners, dtype=float), np.asarray(face_part), np.asarray(band_sharp, dtype=bool))
        buffers.band_distance = np.full((size, size), np.inf, dtype=np.float64)
        buffers.face = np.full((size, size), -1, dtype=np.int32)
    uv = np.asarray(uv01, dtype=float) * float(size)
    corners = np.asarray(corners, dtype=float)
    corner_normals = np.asarray(corner_normals, dtype=float)
    sharp = np.asarray(sharp, dtype=bool)
    face_normals = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    face_normals = face_normals / np.array([max(float(np.linalg.norm(n)), 1e-12) for n in face_normals]).reshape(-1, 1)
    overlaps = 0
    for t in range(len(uv)):
        p0, p1, p2 = uv[t]
        area = (p1[0] - p0[0]) * (p2[1] - p0[1]) - (p2[0] - p0[0]) * (p1[1] - p0[1])
        lo = np.floor(uv[t].min(axis=0) - PAD_PX).astype(int)
        hi = np.ceil(uv[t].max(axis=0) + PAD_PX).astype(int)
        lo = np.clip(lo, 0, size - 1)
        hi = np.clip(hi, 0, size - 1)
        xs = np.arange(lo[0], hi[0] + 1)
        ys = np.arange(lo[1], hi[1] + 1)
        shape = (len(ys), len(xs))
        w = np.full(shape + (3,), 1.0 / 3.0) if outside is None else None  # a nearest point brings its own weights
        if abs(area) < 1e-9:
            inside = np.zeros(shape, dtype=bool)
        else:
            sign = 1.0 if area > 0 else -1.0
            inside = np.ones(shape, dtype=bool)
            for k, (a, b) in enumerate(((p1, p2), (p2, p0), (p0, p1))):
                e = ((b[0] - a[0]) * (ys + 0.5 - a[1])[:, None] - (b[1] - a[1]) * (xs + 0.5 - a[0])[None, :]) * sign
                inside &= e / max(math.hypot(b[0] - a[0], b[1] - a[1]), 1e-9) >= -PAD_PX
                if w is not None:
                    w[..., k] = np.clip(e / abs(area), 0.0, 1.0)
            if w is not None:
                w /= np.maximum(w.sum(axis=-1, keepdims=True), 1e-12)
        if not inside.any():
            # Too small for any texel centre: the texel under its centroid is its own.
            c = np.clip(np.floor(uv[t].mean(axis=0)).astype(int), 0, size - 1)
            inside = np.zeros(shape, dtype=bool)
            iy, ix = c[1] - lo[1], c[0] - lo[0]
            if 0 <= iy < inside.shape[0] and 0 <= ix < inside.shape[1]:
                inside[iy, ix] = True
                if w is not None:
                    w[iy, ix] = 1.0 / 3.0
            else:
                continue
        rows, cols = np.nonzero(inside)
        py, px = ys[rows], xs[cols]
        if w is not None:
            bary = w[rows, cols]
        else:
            bary, away = _nearest_in(np.stack([px + 0.5, py + 0.5], axis=1), uv[t])
            own = away < outside[py, px]
            if not own.any():
                continue
            py, px, bary = py[own], px[own], bary[own]
            outside[py, px] = away[own]
        position = bary @ corners[t]
        normal = bary @ corner_normals[t]
        norm = np.linalg.norm(normal, axis=1, keepdims=True)
        normal = normal / np.where(norm == 0.0, 1.0, norm)
        previous = buffers.chart[py, px]
        overlaps += int(np.count_nonzero((previous >= 0) & (previous != face_chart[t])))
        buffers.mask[py, px] = True
        buffers.position[py, px] = position
        buffers.normal[py, px] = normal
        buffers.part[py, px] = face_part[t]
        buffers.material[py, px] = face_material[t]
        buffers.chart[py, px] = face_chart[t]
        if buffers.face is not None:
            buffers.face[py, px] = t
        distance = buffers.edge_distance[py, px]
        for k in range(3):
            if sharp[t, k]:
                distance = np.minimum(distance, _segment_distance(position, corners[t, k], corners[t, (k + 1) % 3]))
        buffers.edge_distance[py, px] = distance
        if int(face_part[t]) in segments:
            a, b, lo_s, hi_s, facing = segments[int(face_part[t])]
            near = _boxes_near(lo_s, hi_s, corners[t].min(0) - band_reach_m, corners[t].max(0) + band_reach_m)
            if len(near):
                own = face_normals[t]
                near = near[(facing @ own)[near] > 0.5]
            if len(near):
                # An edge behind the face is a piece buried under it, never seen from it: its band would show through as dark islands.
                near = near[(((a - corners[t, 0]) @ own)[near] > -BAND_BEHIND_M) | (((b - corners[t, 0]) @ own)[near] > -BAND_BEHIND_M)]
            if len(near):
                buffers.band_distance[py, px] = np.minimum(buffers.band_distance[py, px], _segments_distance(position, a[near], b[near]))
    buffers.filled = buffers.mask.copy()
    buffers.overlaps = overlaps
    return buffers


def dilate(buffers: AtlasBuffers, passes: int) -> None:
    """Copy every buffer into the empty texels next to filled ones, ``passes`` texels deep (the gutters)."""
    shifts = ((0, 1), (0, -1), (1, 0), (-1, 0))
    arrays = (buffers.position, buffers.normal, buffers.part, buffers.material, buffers.chart, buffers.edge_distance,
              *(() if buffers.band_distance is None else (buffers.band_distance,)), *(() if buffers.face is None else (buffers.face,)))
    for _ in range(passes):
        filled = buffers.filled.copy()
        for dy, dx in shifts:
            source = np.roll(filled, (dy, dx), axis=(0, 1))
            if dy == 1:
                source[0, :] = False
            elif dy == -1:
                source[-1, :] = False
            if dx == 1:
                source[:, 0] = False
            elif dx == -1:
                source[:, -1] = False
            take = source & ~buffers.filled
            if not take.any():
                continue
            # Each new texel takes its neighbour's values: indexed straight, not by rolling the whole atlas (the same values).
            ys, xs = np.nonzero(take)
            ys_from, xs_from = ys - dy, xs - dx
            for array in arrays:
                array[ys, xs] = array[ys_from, xs_from]
            buffers.filled |= take


def fill_gutters(image: np.ndarray, mask: np.ndarray) -> np.ndarray:
    """``image`` (8 bits) with every pixel outside ``mask`` taken from the nearest scale at which the covered ones reach it: a far
    hull's small mipmaps then mix a chart with colors like its own, not with the hull's mean (a dark bar would come out light)."""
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


__all__ = ["AtlasBuffers", "continued_in_plane", "dilate", "fill_gutters", "flat_outlines", "rasterize", "sharp_edges"]

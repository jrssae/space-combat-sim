"""The normal map and the occlusion of a hull's bake: the plating's relief and the fine mesh's shape as tangent-space normals,
and disk-to-point occlusion from surface samples; also the memo two bakes of one atlas share."""

from __future__ import annotations

import math
import weakref
from collections.abc import Callable, Sequence
from typing import TYPE_CHECKING, Any

import numpy as np

from .geometry import unit
from .plating import Plating, _surface_height, plating_lattice
from .raster import AtlasBuffers
from .sampling import sample_mesh
from ..styles import Style

if TYPE_CHECKING:
    from .textures import Atlas

OCCLUSION_STEP = 4  # texels between occlusion queries; the result is spread over the texels between
OCCLUSION_RADIUS_M = 0.7
OCCLUSION_SAMPLE_M = 0.12
NORMAL_SCALE = 2  # the normal map's resolution over the atlas's (the fine detail)
TRANSFER_RADIUS_M = 0.12  # how far the fine mesh's vertices reach a coarse texel
SEAM_TEXELS = 2.2  # a drawn seam's width in atlas texels: the thinnest line the mipmaps keep
SEAM_DEPTH = 0.3  # its depth as a share of its width


def seam_size(texel_m: float) -> tuple[float, float]:
    """A drawn seam's width and depth in metres on a hull texelled at ``texel_m``."""
    line = SEAM_TEXELS * float(texel_m)
    return line, SEAM_DEPTH * line


# --- what two bakes of one atlas share ---------------------------------------------------------
# A hull's texture sets are baked from the same atlas buffers and differ only in their drawn layouts, so the work that does
# not depend on the layouts (noise, paint covers, window rows, the metal finish's steps) is kept for the next bake of those buffers
# and dropped with them (the station bakes ten 4 096 px sets).
_SHARED: dict[int, dict[Any, Any]] = {}


def _shared(buffers: AtlasBuffers) -> dict[Any, Any]:
    key = id(buffers)
    if key not in _SHARED:
        _SHARED[key] = {}
        weakref.finalize(buffers, _SHARED.pop, key, None)
    return _SHARED[key]


def _kept(memo: dict[Any, Any], key: Any, make: Callable[[], Any]) -> Any:
    if key not in memo:
        memo[key] = make()
    return memo[key]


def _to8(values: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(np.asarray(values) * 255.0), 0, 255).astype(np.uint8)


def _texel_metric(filled: np.ndarray, pos: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Per texel: the world step along +u and +v (metres per texel), finite differences inside the filled region. Built in strips
    of rows (rows wrap round), so the temporaries stay small at 4 096 px."""
    n = len(pos)
    du, dv = np.empty_like(pos), np.empty_like(pos)
    step_u, step_v = np.empty(filled.shape), np.empty(filled.shape)

    def blend(here: np.ndarray, f: np.ndarray, p_fwd: np.ndarray, p_bwd: np.ndarray, f_fwd: np.ndarray, f_bwd: np.ndarray) -> np.ndarray:
        forward, backward = p_fwd - here, here - p_bwd
        has_forward, has_backward = f_fwd & f, f_bwd & f
        out = np.where(has_forward[..., None], forward, np.where(has_backward[..., None], backward, 0.0))
        both = has_forward & has_backward
        return np.where(both[..., None], 0.5 * (forward + backward), out)

    for r0 in range(0, n, 256):
        rr = np.arange(r0, min(r0 + 256, n))
        prev, nxt = (rr - 1) % n, (rr + 1) % n
        here, f = pos[rr], filled[rr]
        du[rr] = blend(here, f, np.roll(here, -1, axis=1), np.roll(here, 1, axis=1), np.roll(f, -1, axis=1), np.roll(f, 1, axis=1))
        dv[rr] = blend(here, f, pos[nxt], pos[prev], filled[nxt], filled[prev])
    step_u[:] = np.linalg.norm(du, axis=-1)
    step_v[:] = np.linalg.norm(dv, axis=-1)
    return du, dv, step_u, step_v


def _gradient_rows(height: np.ndarray, filled: np.ndarray, rr: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """d height / d texel along u (columns) and v (rows) for the rows ``rr``, one-sided at the region's border; rows wrap round."""
    n = len(height)
    prev, nxt = (rr - 1) % n, (rr + 1) % n
    h, f = height[rr], filled[rr]

    def blend(h_fwd: np.ndarray, h_bwd: np.ndarray, f_fwd: np.ndarray, f_bwd: np.ndarray) -> np.ndarray:
        forward, backward = h_fwd - h, h - h_bwd
        has_forward, has_backward = f_fwd & f, f_bwd & f
        out = np.where(has_forward, forward, np.where(has_backward, backward, 0.0))
        return np.where(has_forward & has_backward, 0.5 * (forward + backward), out)

    du = blend(np.roll(h, -1, axis=1), np.roll(h, 1, axis=1), np.roll(f, -1, axis=1), np.roll(f, 1, axis=1))
    dv = blend(height[nxt], height[prev], filled[nxt], filled[prev])
    return du, dv


def _occlusion(atlas: Atlas, seed: int) -> np.ndarray:
    """Disk-to-point occlusion from surface samples of the whole hull, at every ``OCCLUSION_STEP`` texels, spread between."""
    buffers = atlas.buffers
    size = buffers.size
    rng = np.random.default_rng([seed, 0x0CC1])
    samples = sample_mesh(atlas.hull_mesh, OCCLUSION_SAMPLE_M, rng)
    if len(samples) == 0:
        return np.ones((size, size))
    s_pos, s_nrm = samples.positions, samples.normals
    area = OCCLUSION_SAMPLE_M * OCCLUSION_SAMPLE_M
    cell = OCCLUSION_RADIUS_M
    s_cell = np.floor(s_pos / cell).astype(np.int64)
    span = s_cell.max(axis=0) - s_cell.min(axis=0) + 3
    base = s_cell.min(axis=0) - 1

    def key_of(cells: np.ndarray) -> np.ndarray:
        c = cells - base
        return (c[:, 0] * span[1] + c[:, 1]) * span[2] + c[:, 2]

    s_key = key_of(s_cell)
    order = np.argsort(s_key, kind="stable")
    s_key, s_pos, s_nrm = s_key[order], s_pos[order], s_nrm[order]
    coarse = np.ones((size // OCCLUSION_STEP, size // OCCLUSION_STEP))
    rows, cols = np.nonzero(buffers.filled[::OCCLUSION_STEP, ::OCCLUSION_STEP])
    q_pos = buffers.position[rows * OCCLUSION_STEP, cols * OCCLUSION_STEP]
    q_nrm = buffers.normal[rows * OCCLUSION_STEP, cols * OCCLUSION_STEP]
    total = np.zeros(len(q_pos))
    offsets = np.array([[dx, dy, dz] for dx in (-1, 0, 1) for dy in (-1, 0, 1) for dz in (-1, 0, 1)])
    chunk = 20000
    for start in range(0, len(q_pos), chunk):
        qp, qn = q_pos[start : start + chunk], q_nrm[start : start + chunk]
        q_cell = np.floor(qp / cell).astype(np.int64)
        acc = np.zeros(len(qp))
        for offset in offsets:
            keys = key_of(q_cell + offset)
            lo = np.searchsorted(s_key, keys, side="left")
            hi = np.searchsorted(s_key, keys, side="right")
            counts = hi - lo
            if not counts.any():
                continue
            q_index = np.repeat(np.arange(len(qp)), counts)
            s_index = np.concatenate([np.arange(a, b) for a, b in zip(lo, hi, strict=True) if b > a])
            d = s_pos[s_index] - qp[q_index]
            dist2 = np.einsum("ij,ij->i", d, d)
            near = (dist2 > 1e-4) & (dist2 < cell * cell)
            d, dist2, q_index, s_index = d[near], dist2[near], q_index[near], s_index[near]
            dist = np.sqrt(dist2)
            d_hat = d / dist[:, None]
            cos_r = np.clip(np.einsum("ij,ij->i", qn[q_index], d_hat), 0.0, 1.0)
            cos_e = np.clip(-np.einsum("ij,ij->i", s_nrm[s_index], d_hat), 0.0, 1.0)
            form = area * cos_r * cos_e / (math.pi * dist2 + area)
            np.add.at(acc, q_index, form)
        total[start : start + chunk] = acc
    coarse[rows, cols] = np.clip(1.0 - 1.6 * total, 0.0, 1.0)
    full = np.repeat(np.repeat(coarse, OCCLUSION_STEP, axis=0), OCCLUSION_STEP, axis=1)
    # Soften the blocks: a box blur that only averages over filled texels.
    weight = buffers.filled.astype(float)
    blurred = np.zeros_like(full)
    norm = np.zeros_like(full)
    for dy in range(-OCCLUSION_STEP // 2, OCCLUSION_STEP // 2 + 1):
        for dx in range(-OCCLUSION_STEP // 2, OCCLUSION_STEP // 2 + 1):
            blurred += np.roll(full * weight, (dy, dx), axis=(0, 1))
            norm += np.roll(weight, (dy, dx), axis=(0, 1))
    return np.where(norm > 0.0, blurred / np.maximum(norm, 1e-9), 1.0)


def _fine_normals(atlas: Atlas, du: np.ndarray, dv: np.ndarray, reach_m: float = 0.0) -> np.ndarray | None:
    """For a coarse render mesh: the fine mesh's smooth normal near each texel, in the texel's tangent frame (u right, -v up),
    so the normal map carries the shape the coarse mesh lost; None when the atlas has no fine mesh. ``reach_m`` is how far a fine
    vertex reaches, for a mesh whose vertices stand farther apart than a fighter's (0: ``TRANSFER_RADIUS_M``)."""
    fine = atlas.fine_mesh
    if fine is None or fine.vertex_count == 0:
        return None
    b = atlas.buffers
    size = b.size
    out = np.zeros((size, size, 3))
    out[..., 2] = 1.0
    rows, cols = np.nonzero(b.filled)
    q_pos, q_nrm = b.position[rows, cols], unit(b.normal[rows, cols])
    v_pos, v_nrm = fine.vertices, unit(fine.vertex_normals())
    cell = reach_m or TRANSFER_RADIUS_M
    # Over a far reach the nearest vertex must not win alone, or the map shows a patch round each: the weights fall off softly to zero.
    soft = (0.25 * cell) ** 2 if reach_m else 1e-4
    v_cell = np.floor(v_pos / cell).astype(np.int64)
    base = np.minimum(v_cell.min(axis=0), np.floor(q_pos.min(axis=0) / cell).astype(np.int64)) - 1
    span = np.maximum(v_cell.max(axis=0), np.floor(q_pos.max(axis=0) / cell).astype(np.int64)) - base + 2

    def key_of(cells: np.ndarray) -> np.ndarray:
        c = cells - base
        return (c[:, 0] * span[1] + c[:, 1]) * span[2] + c[:, 2]

    v_key = key_of(v_cell)
    order = np.argsort(v_key, kind="stable")
    v_key, v_pos, v_nrm = v_key[order], v_pos[order], v_nrm[order]
    offsets = np.array([[dx, dy, dz] for dx in (-1, 0, 1) for dy in (-1, 0, 1) for dz in (-1, 0, 1)])
    total = np.zeros((len(q_pos), 3))
    weight = np.zeros(len(q_pos))
    chunk = 40000
    for start in range(0, len(q_pos), chunk):
        qp, qn = q_pos[start : start + chunk], q_nrm[start : start + chunk]
        q_cell = np.floor(qp / cell).astype(np.int64)
        acc, acc_w = np.zeros((len(qp), 3)), np.zeros(len(qp))
        for offset in offsets:
            keys = key_of(q_cell + offset)
            lo = np.searchsorted(v_key, keys, side="left")
            hi = np.searchsorted(v_key, keys, side="right")
            counts = hi - lo
            if not counts.any():
                continue
            q_index = np.repeat(np.arange(len(qp)), counts)
            v_index = np.concatenate([np.arange(a, c) for a, c in zip(lo, hi, strict=True) if c > a])
            d2 = np.einsum("ij,ij->i", v_pos[v_index] - qp[q_index], v_pos[v_index] - qp[q_index])
            agree = np.einsum("ij,ij->i", v_nrm[v_index], qn[q_index])
            keep = (d2 < cell * cell) & (agree > 0.3)  # the same side of a thin plate
            w = 1.0 / (d2[keep] + soft)
            if reach_m:
                w *= (1.0 - d2[keep] / (cell * cell)) ** 2
            np.add.at(acc, q_index[keep], v_nrm[v_index[keep]] * w[:, None])
            np.add.at(acc_w, q_index[keep], w)
        total[start : start + chunk] = acc
        weight[start : start + chunk] = acc_w
    found = weight > 0.0
    f = np.where(found[:, None], unit(total), q_nrm)
    tangent = du[rows, cols]
    bitangent = -dv[rows, cols]
    tangent = unit(tangent - np.einsum("ij,ij->i", tangent, q_nrm)[:, None] * q_nrm)
    bitangent = unit(bitangent - np.einsum("ij,ij->i", bitangent, q_nrm)[:, None] * q_nrm)
    ts = np.stack([np.einsum("ij,ij->i", f, tangent), np.einsum("ij,ij->i", f, bitangent), np.einsum("ij,ij->i", f, q_nrm)], axis=1)
    ts[:, 2] = np.maximum(ts[:, 2], 0.05)
    out[rows, cols] = unit(ts)
    return out


def _chart_normals(buffers: AtlasBuffers) -> np.ndarray:
    """Each chart's mean normal, by chart id (the last row for texels of no chart): the plating's slope scale per chart."""
    charts = int(buffers.chart.max()) + 2 if buffers.filled.any() else 1
    ids = np.where(buffers.filled, buffers.chart, -1)
    total = np.zeros((charts, 3))
    np.add.at(total, ids[buffers.filled], buffers.normal[buffers.filled])
    out = unit(total)
    out[-1] = (0.0, 0.0, 1.0)
    return out


def _normal_map(atlas: Atlas, style: Style, platings: Sequence[Plating], scale: int = NORMAL_SCALE,
                seam_height: np.ndarray | None = None) -> np.ndarray:
    """The tangent-space normal map, as 8-bit texels, at ``scale`` times the atlas: the plating's relief (grooves, hatches, rivets) from a
    height field sampled at the finer texels, over the fine mesh's shape for a coarse render mesh. ``seam_height`` is that height
    field already evaluated (at the atlas's own size, without the generic plating)."""
    b = atlas.buffers
    size = b.size
    big = size * scale
    du, dv, step_u, step_v = _texel_metric(b.filled, b.position)
    paneled_table = np.array([m.paneled for m in atlas.materials], dtype=bool)
    chart_normal = _kept(_shared(b), ("chart_normals",), lambda: _chart_normals(b))
    # Where each fine texel falls in the atlas: its nearest atlas texel, and a bilinear position inside one chart.
    src = (np.arange(big) + 0.5) / scale - 0.5
    near = np.clip(np.rint(src).astype(np.int64), 0, size - 1)
    lo = np.clip(np.floor(src).astype(np.int64), 0, size - 1)
    hi = np.clip(lo + 1, 0, size - 1)
    t = np.clip(src - lo, 0.0, 1.0)
    height = np.zeros((big, big)) if seam_height is None else seam_height
    # At the atlas's own size the fine grid is the atlas's: its arrays as they are, not gathered copies.
    grid = (lambda a: a) if scale == 1 else (lambda a: a[np.ix_(near, near)])
    filled_big = grid(b.filled)
    grid_rows = (lambda a, rr: a[rr]) if scale == 1 else (lambda a, rr: a[np.ix_(near[rr], near)])
    strip = 256
    for r0 in range(0, big if seam_height is None else 0, strip):
        rr = np.arange(r0, min(r0 + strip, big))
        rn, rl, rh, rt = near[rr], lo[rr], hi[rr], t[rr]
        f_near = b.filled[np.ix_(rn, near)]
        if not f_near.any():
            continue
        chart = b.chart[np.ix_(rn, near)]
        if scale == 1:
            # At the atlas's own size each fine texel is an atlas texel: the bilinear weights are 1 on it and 0 elsewhere.
            position = b.position[rr]
        else:
            same = np.ones_like(f_near)
            corners = []
            for rows_, cols_ in ((rl, lo), (rl, hi), (rh, lo), (rh, hi)):
                same &= b.filled[np.ix_(rows_, cols_)] & (b.chart[np.ix_(rows_, cols_)] == chart)
                corners.append(b.position[np.ix_(rows_, cols_)])
            wr, wc = rt[:, None, None], t[None, :, None]
            bilinear = (corners[0] * (1 - wr) * (1 - wc) + corners[1] * (1 - wr) * wc + corners[2] * wr * (1 - wc) + corners[3] * wr * wc)
            position = np.where(same[..., None], bilinear, b.position[np.ix_(rn, near)])
        normal = b.normal[np.ix_(rn, near)]
        part = b.part[np.ix_(rn, near)]
        material = b.material[np.ix_(rn, near)]
        strip_h = np.zeros(f_near.shape)
        for p_index, phase in enumerate(atlas.part_phases if atlas.grid else ()):
            sel = f_near & (part == p_index)
            if not sel.any():
                continue
            lattice = plating_lattice(style, position[sel], normal[sel], platings[p_index], phase, chart_normal[chart[sel]])
            strip_h[sel] = np.where(paneled_table[material[sel]], _surface_height(style, lattice), 0.0)
        for p_index, layout in enumerate(atlas.part_seams):
            sel = f_near & (part == p_index)
            if not layout or not sel.any():
                continue
            drawn = layout.evaluate(position[sel], normal[sel], *seam_size(atlas.texel_m))
            strip_h[sel] += np.where(paneled_table[material[sel]], drawn.height, 0.0)
        height[rr] = strip_h
    fine = _fine_normals(atlas, du, dv, float(style.extra.get("fine_reach_m", 0.0)))
    del du, dv
    out = np.empty((big, big, 3), dtype=np.uint8)
    # In strips of rows, so the float intermediates (the gradients, the stacked and normalised vectors) stay small at 8 192 px.
    for r0 in range(0, big, strip):
        rr = np.arange(r0, min(r0 + strip, big))
        hu, hv = _gradient_rows(height, filled_big, rr)
        su = np.maximum(grid_rows(step_u, rr) / scale, 1e-6)
        sv = np.maximum(grid_rows(step_v, rr) / scale, 1e-6)
        relief = unit(np.stack([-hu / su, hv / sv, np.ones(hu.shape)], axis=-1))
        if fine is not None:
            shape = grid_rows(fine, rr)
            relief = unit(np.stack([relief[..., 0] + shape[..., 0], relief[..., 1] + shape[..., 1], relief[..., 2] * shape[..., 2]], axis=-1))
        relief[~filled_big[rr]] = (0.0, 0.0, 1.0)
        out[rr] = _to8(relief * 0.5 + 0.5)
    return out

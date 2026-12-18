"""A part's plating: rows of staggered panels with seams, hatches and rivets, the relief they leave, and the seeded value noise
the bake's weathering reads."""

from __future__ import annotations

import zlib
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from .geometry import Mesh
from ..styles import Style, _hash01
from .portable_math import hypot

RIVET_PITCH_M = 0.075
RIVET_RADIUS_M = 0.0075
RIVET_HEIGHT_M = 0.0018
RIVET_OFFSET_M = 0.022  # from the edge of a seam's line


# --- the plating -------------------------------------------------------------------------------
@dataclass(frozen=True)
class Plating:
    """How a part is plated: rows of panels ``width_m`` wide running along world axis ``row_axis``, each panel about
    ``length_m`` long (varied by ``jitter``), each row's seams moved on by ``stagger`` of a panel; ``seed`` varies the rest."""

    length_m: float
    width_m: float
    stagger: float
    jitter: float
    row_axis: int
    seed: int


def plating_for(part_name: str, mesh: Mesh, style: Style) -> Plating:
    """A part's plating: sized and staggered from its name (mirror images share it), its rows along its longest side."""
    base = part_name.split("_")[0] or "part"
    h = zlib.crc32(base.encode("utf-8"))
    r = [((h >> shift) & 0xFF) / 255.0 for shift in (0, 8, 16, 24)]
    size = style.panel_size_m
    extent = np.ptp(mesh.vertices, axis=0) if mesh.vertex_count else np.ones(3)
    return Plating(round(size * (2.2 + 1.6 * r[0]), 4), round(size * (0.8 + 0.6 * r[1]), 4), round(0.2 + 0.25 * r[2], 4), 0.6,
                   int(np.argmax(extent)), int(h & 0xFFFF))


def _partition(x: np.ndarray, jitter: float, *keys: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Cut a line into pieces about one unit long, each cut moved by up to ``jitter`` / 2 (hashed on ``keys``): per point, its
    piece and the piece's left and right cut."""
    k0 = np.floor(x).astype(np.int64)

    def cut(k: np.ndarray) -> np.ndarray:
        return k + jitter * (_hash01(k, *keys) - 0.5)

    c_prev, c0, c1, c2 = cut(k0 - 1), cut(k0), cut(k0 + 1), cut(k0 + 2)
    before, after = x < c0, x >= c1
    left = np.where(before, c_prev, np.where(after, c1, c0))
    right = np.where(before, c0, np.where(after, c2, c1))
    piece = np.where(before, k0 - 1, np.where(after, k0 + 1, k0))
    return piece, left, right


def plating_lattice(style: Style, positions: np.ndarray, normals: np.ndarray, plating: Plating,
                    phase: Sequence[float] = (0.0, 0.0, 0.0), slope_normals: np.ndarray | None = None) -> dict[str, np.ndarray]:
    """Where each point falls in its part's plating: its panel (``cu`` along the row, ``cv`` the row, ``drop`` the projection),
    its place in the panel (``fu``, ``fv`` in 0..1, ``edge_m`` the distance to the nearest seam's centre line), the seam's line
    and the panel's tint, the hatch some panels carry, the distance to the nearest rivet (``rivet_m``), the panel's length, its
    row and left seam (``seam_u``), and how far aft of the panel's front edge it is (``aft_m``, where a row or a panel runs along z).
    Projected along the axis nearest the normal like the old grid, but measured on the surface, so a slope keeps its panel size:
    ``slope_normals`` (the chart's mean normal, say) sets that scale, so it stays constant across a curved chart."""
    p = np.asarray(positions, dtype=float) + np.asarray(phase, dtype=float)
    n = np.abs(np.asarray(normals, dtype=float))
    count = len(p)
    index = np.arange(count)
    drop = np.argmax(n, axis=1)
    axes = np.array([[1, 2], [0, 2], [0, 1]])[drop]
    along_second = axes[:, 1] == plating.row_axis
    ua = np.where(along_second, axes[:, 1], axes[:, 0])
    va = np.where(along_second, axes[:, 0], axes[:, 1])
    ns = n if slope_normals is None else np.abs(np.asarray(slope_normals, dtype=float))
    nd = np.maximum(ns[index, drop], 1e-6)
    su = np.clip(np.sqrt(1.0 + (ns[index, ua] / nd) ** 2), 1.0, 1.6)
    sv = np.clip(np.sqrt(1.0 + (ns[index, va] / nd) ** 2), 1.0, 1.6)
    um = p[index, ua] * su
    vm = p[index, va] * sv
    seed = np.full(count, plating.seed, dtype=np.int64)
    rv = vm / plating.width_m
    row, bottom, top = _partition(rv, 0.5, drop + 29, seed)  # rows of varied height
    fv = (rv - bottom) / (top - bottom)
    offset = plating.stagger * row + 0.37 * _hash01(row, drop, seed)
    uu = um / plating.length_m + offset
    cell, left, right = _partition(uu, plating.jitter, row, drop + 11, seed)
    fu = (uu - left) / (right - left)
    panel_length = (right - left) * plating.length_m
    du = np.minimum(uu - left, right - uu) * plating.length_m
    dv = np.minimum(rv - bottom, top - rv) * plating.width_m
    edge_m = np.minimum(du, dv)
    line = style.panel_line_width_m
    on_line = edge_m < 0.5 * line
    tint = 1.0 + style.panel_tint_jitter * (2.0 * _hash01(cell, row, drop, seed) - 1.0)
    has_hatch = _hash01(cell + 977, row - 331, drop + 7, seed) < style.hatch_fraction
    hx = (np.abs(fu - 0.5) - 0.3) * panel_length
    hy = (np.abs(fv - 0.5) - 0.22) * (top - bottom) * plating.width_m
    outside = hypot(np.maximum(hx, 0.0), np.maximum(hy, 0.0)) + np.minimum(np.maximum(hx, hy), 0.0)
    hatch = has_hatch & (outside < 0.0)
    # Rivets in a row beside every seam: along the row seams at a pitch along u, along the panel ends at a pitch along v.
    k = wear_scale(style)
    pitch = RIVET_PITCH_M * k
    off = 0.5 * line + RIVET_OFFSET_M * k
    along_u = (np.mod(um / pitch, 1.0) - 0.5) * pitch
    along_v = (np.mod(vm / pitch, 1.0) - 0.5) * pitch
    rivet_m = np.minimum(hypot(dv - off, along_u), hypot(du - off, along_v))
    rivet_m = np.where(edge_m > 0.5 * line + RIVET_RADIUS_M * k, rivet_m, np.inf)  # none in a seam's groove, where two seams cross
    is_z_u, is_z_v = ua == 2, va == 2
    aft_m = np.where(is_z_u, (uu - left) * plating.length_m, np.where(is_z_v, (rv - bottom) * plating.width_m, np.inf))
    return {
        "drop": drop, "cu": cell, "cv": row, "row": row, "fu": fu, "fv": fv, "edge_m": edge_m, "on_line": on_line, "tint": tint,
        "hatch": hatch, "hatch_edge_m": np.where(has_hatch, np.abs(outside), np.inf), "rivet_m": rivet_m,
        "panel_length_m": panel_length, "seam_u": (left - offset) * plating.length_m, "aft_m": aft_m, "has_aft": is_z_u | is_z_v,
    }


def wear_scale(style: Style) -> float:
    """How much bigger than a fighter's the style's fine detail is: rivets, noise and edge softness are sized for a fighter
    texelled at a centimetre, so a capital or a station scales them up (``Style.extra["wear_scale"]``, 1 for fighters)."""
    return float(style.extra.get("wear_scale", 1.0))


def _surface_height(style: Style, lattice: dict[str, np.ndarray]) -> np.ndarray:
    """The plating's relief: the seams' grooves, the hatches' bevels and the rivets' domes (metres, 0 the plate)."""
    k = wear_scale(style)
    line = style.panel_line_width_m
    groove = 1.0 - np.clip((lattice["edge_m"] - 0.5 * line) / (0.5 * line) + 1.0, 0.0, 1.0)
    h = -style.groove_depth_m * groove * groove * (3.0 - 2.0 * groove)
    bevel = np.clip(lattice["hatch_edge_m"] / (0.03 * k), 0.0, 1.0)
    h -= np.where(lattice["hatch"], style.hatch_depth_m * bevel, 0.0)
    dome = np.clip(1.0 - (lattice["rivet_m"] / (RIVET_RADIUS_M * k)) ** 2, 0.0, 1.0)
    return h + RIVET_HEIGHT_M * k * float(style.extra.get("rivets", 1.0)) * np.sqrt(dome)


# --- noise ------------------------------------------------------------------------------------
def value_noise(points: np.ndarray, scale_m: float, seed: int) -> np.ndarray:
    """Smooth seeded noise in [0, 1) over world ``points``: trilinear between hashed lattice corners ``scale_m`` apart."""
    p = np.asarray(points, dtype=float) / scale_m + 0.37 * (seed % 1000)
    c = np.floor(p).astype(np.int64)
    f = p - c
    f = f * f * (3.0 - 2.0 * f)
    out = np.zeros(len(p))
    # Many points share a lattice cell: hash each cell's corners once and hand them out (the same values, far fewer hashes).
    cells, inverse = _lattice_cells(c)
    weights = [(1.0 - f[:, k], f[:, k]) for k in range(3)]  # each corner's weights along x, y and z, made once
    for dz in (0, 1):
        for dy in (0, 1):
            for dx in (0, 1):
                h = _hash01(cells[:, 0] + dx, cells[:, 1] + dy, cells[:, 2] + dz, np.full(len(cells), seed, dtype=np.int64))
                w = weights[0][dx] * weights[1][dy] * weights[2][dz]
                out += w * (h if inverse is None else h[inverse])
    return out


def _lattice_cells(c: np.ndarray) -> tuple[np.ndarray, np.ndarray | None]:
    """The distinct cells among the integer points ``c`` and each point's index among them; the points themselves (and no index)
    when they are few or their box is too big to number."""
    if len(c) < 4096:
        return c, None
    lo = c.min(axis=0)
    span = c.max(axis=0) - lo + 1
    if float(span[0]) * float(span[1]) * float(span[2]) >= 2.0 ** 62:
        return c, None
    key = ((c[:, 0] - lo[0]) * span[1] + (c[:, 1] - lo[1])) * span[2] + (c[:, 2] - lo[2])
    unique, inverse = np.unique(key, return_inverse=True)
    if len(unique) > 0.7 * len(c):
        return c, None
    z = unique % span[2]
    y = (unique // span[2]) % span[1]
    x = unique // (span[2] * span[1])
    return np.stack([x + lo[0], y + lo[1], z + lo[2]], axis=1), inverse.reshape(-1)

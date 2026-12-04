"""Measuring a hull's reference mesh into a spec and tables (M10-T99, lifted from M10-T68's Omega measure script).

What any capital, station or liner measure script needs (docs/howto-capital-ship.md, section 4): cutting the reference into
sections, reading each section's outline, splitting it into its connected parts, listing its pieces with their boxes and regions,
counting what the reference spends a region, and writing a table that keeps the reference's licence (Q118). The hull's own shells,
stations and rules stay in its own script (``tools/refview/omega_measure.py`` for the Omega).
"""
from __future__ import annotations

import json
from collections.abc import Callable
from pathlib import Path

import numpy as np

COMPONENT_MIN_M = 2.0  # a reference part this long or more goes in the component list (the detail checklist)


def slice_segments(tris: np.ndarray, z0: float) -> np.ndarray:
    """The section of a triangle soup at z0 as 2D segments (n, 2, 2)."""
    z = tris[:, :, 2] - z0
    tris = tris[(z.min(1) < 0) & (z.max(1) > 0)]
    z = tris[:, :, 2] - z0
    out = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        a, b, za, zb = tris[:, i], tris[:, j], z[:, i], z[:, j]
        cut = za * zb < 0
        u = np.where(cut, za / np.where(cut, za - zb, 1.0), 0.0)
        out.append((a[:, :2] + u[:, None] * (b[:, :2] - a[:, :2]), cut))
    pts = np.stack([p for p, _ in out], 1)
    cut = np.stack([c for _, c in out], 1)
    segs = [pts[k][cut[k]] for k in range(len(tris)) if cut[k].sum() == 2]
    return np.asarray(segs).reshape(-1, 2, 2)


def crossings_h(segs: np.ndarray, ys: np.ndarray) -> list[np.ndarray]:
    """The sorted x where each horizontal line y crosses the outline."""
    if not len(segs):
        return [np.zeros(0) for _ in ys]
    a, b = segs[:, 0], segs[:, 1]
    dy = b[:, 1] - a[:, 1]
    with np.errstate(divide="ignore", invalid="ignore"):
        u = (ys[:, None] - a[None, :, 1]) / dy[None]
    ok = (u >= 0) & (u < 1) & (np.abs(dy) > 1e-9)[None]
    x = a[None, :, 0] + u * (b[:, 0] - a[:, 0])[None]
    return [np.sort(x[k][ok[k]]) for k in range(len(ys))]


def crossings_r(segs: np.ndarray, c: tuple[float, float], ang: np.ndarray) -> list[np.ndarray]:
    """The sorted distances where each ray from c crosses the outline."""
    if not len(segs):
        return [np.zeros(0) for _ in ang]
    d = np.stack([np.cos(ang), np.sin(ang)], 1)
    a = segs[:, 0] - np.asarray(c)
    e = segs[:, 1] - segs[:, 0]
    den = d[:, None, 0] * e[None, :, 1] - d[:, None, 1] * e[None, :, 0]
    with np.errstate(divide="ignore", invalid="ignore"):
        t = (a[None, :, 0] * e[None, :, 1] - a[None, :, 1] * e[None, :, 0]) / den
        u = (a[None, :, 0] * d[:, None, 1] - a[None, :, 1] * d[:, None, 0]) / den
    ok = (np.abs(den) > 1e-12) & (u >= 0) & (u < 1) & (t > 0)
    return [np.sort(t[k][ok[k]]) for k in range(len(ang))]


def connected_parts(tris: np.ndarray) -> list[np.ndarray]:
    """A piece's connected parts (triangles sharing corners), largest first."""
    keys = np.unique(tris.reshape(-1, 3).round(3), axis=0, return_inverse=True)[1].reshape(-1, 3)
    parent = np.arange(keys.max() + 1)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in keys:
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[find(rc)] = ra
    root = np.array([find(k[0]) for k in keys])
    parts = [tris[root == r] for r in np.unique(root)]
    return sorted(parts, key=lambda t: -float(np.ptp(t.reshape(-1, 3), axis=0).prod() + np.ptp(t.reshape(-1, 3), axis=0).sum()))


def _r(v: np.ndarray) -> list[float]:
    return [round(float(x), 2) for x in v]


def component_boxes(tris: np.ndarray) -> list[list]:
    """Each connected part of a triangle soup as a box fitting (its extent)."""
    v, inv = np.unique(tris.reshape(-1, 3).round(3), axis=0, return_inverse=True)
    inv = inv.reshape(-1, 3)
    parent = np.arange(len(v))

    def root(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in inv:
        for x, y in ((a, b), (b, c)):
            ra, rb = root(x), root(y)
            if ra != rb:
                parent[ra] = rb
    roots = np.array([root(i) for i in range(len(v))])
    return [[*_r(v[roots == r].min(0)), *_r(v[roots == r].max(0)), 0] for r in np.unique(roots)]


def component_list(tris: np.ndarray, comp: np.ndarray, region_of: Callable[[np.ndarray, np.ndarray], str],
                   min_size_m: float = COMPONENT_MIN_M) -> list[dict]:
    """The spec's piece list: every reference piece (``comp`` labels each triangle with its piece) whose longest side is at least
    ``min_size_m``, with its box, size, centre, triangle count and region (``region_of(lo, hi)``). Each starts as ``MODEL``; the
    builder marks the ones it paints ``PAINT``, so every item is built or waived with a reason (the detail checklist)."""
    order = np.argsort(comp, kind="stable")
    ids, starts = np.unique(comp[order], return_index=True)
    ends = np.append(starts[1:], len(order))
    out = []
    for pid, a, b in zip(ids.tolist(), starts.tolist(), ends.tolist(), strict=True):
        pts = tris[order[a:b]].reshape(-1, 3)
        lo, hi = pts.min(0), pts.max(0)
        if float((hi - lo).max()) < min_size_m:
            continue
        out.append(dict(id=int(pid), region=region_of(lo, hi), lo=_r(lo), hi=_r(hi), size=_r(hi - lo), centre=_r(0.5 * (lo + hi)),
                        ref_tris=int(b - a), build="MODEL"))
    return out


def region_spend(comp: np.ndarray, pieces: list[dict]) -> dict[str, int]:
    """What the reference spends a region in triangles (its listed pieces'): the bar each region's own budget is set against."""
    counts = dict(zip(*np.unique(comp, return_counts=True), strict=True))
    spend: dict[str, int] = {}
    for p in pieces:
        spend[p["region"]] = spend.get(p["region"], 0) + int(counts.get(p["id"], 0))
    return spend


def region_by_z(bands: list[tuple[str, float, float]], default: str = "structure") -> Callable[[np.ndarray, np.ndarray], str]:
    """A ``region_of`` for :func:`component_list` from bands along the hull's length: (name, z from, z to), the box's middle
    deciding."""
    def region_of(lo: np.ndarray, hi: np.ndarray) -> str:
        z = 0.5 * (float(lo[2]) + float(hi[2]))
        return next((name for name, z0, z1 in bands if z0 <= z < z1), default)

    return region_of


def write_table(path: Path, table: dict, licence: str) -> Path:
    """A measured table on disk with its licence first (Q118: a table measured off a reference keeps the reference's licence, not
    the code's; its row goes in docs/third-party.md, "Reference-derived data")."""
    if not licence.strip():
        raise ValueError("a measured table needs its reference's licence")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({"_licence": licence, **{k: v for k, v in table.items() if k != "_licence"}}, indent=1) + "\n")
    return path

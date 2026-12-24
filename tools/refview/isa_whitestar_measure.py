#!/usr/bin/env python3
"""Scores the built White Star against the CC0 model it is drawn from (docs/howto-capital-ship.md, sections 5 to 8).

    python3 tools/refview/isa_whitestar_measure.py views|sections|depth|gates|holes|collision|far

The sliding door the model has is put back shut on the hull for all of them. The reference is the source model's own mesh in the ship's frame (x to starboard,
y up, z aft from the bow's tip, m); every check reads the built files in ``assets/generated``.
"""

from __future__ import annotations

import dataclasses
import json
import sys
from pathlib import Path

import numpy as np

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from tools.procgen.parts import isa_whitestar_source as source
from tools.refview import compare, hull_gates, hull_score, sections
from tools.refview.raster import rasterize

ROOT = Path(__file__).resolve().parents[2] / "assets/generated"
HULL = ROOT / "isa_whitestar"
CUTS = [sections.SectionPlane(f"z {z:g}", 2, float(z), (-66.0, 66.0, -26.0, 26.0)) for z in (10, 25, 40, 55, 70, 85, 100, 115, 130, 145, 160, 180, 200, 220, 245)]
CAMERAS = [(az, el) for el in (-55, -20, 10, 40) for az in range(0, 360, 45)] + [(0, 89), (0, -89)]


def reference() -> np.ndarray:
    """The model's faces, less the clear covers over its lamps, which are not drawn."""
    m = source.model()
    return m.tris[np.isin(m.shell, [k for k in np.unique(m.shell) if source.material_of(int(k)) != source.GLASS])]


def built() -> np.ndarray:
    """The hull with its hall, and the plates of its sliding door shut, in the ship's frame."""
    from tools.procgen.parts import isa_whitestar_hull as hull  # noqa: PLC0415

    manifest = json.loads((HULL / "manifest.json").read_text())
    offset = np.asarray(manifest["centroid_offset"], dtype=float)
    files = [HULL / manifest["mesh"]["file"]]
    if manifest["mesh"].get("interior_file"):
        files.append(HULL / manifest["mesh"]["interior_file"])
    return np.concatenate([*(compare.mesh_from_file(f, offset) for f in files), *(p.soup[..., :3] for p in hull.tail().plates)])


def normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def views() -> None:
    got = compare.compare_shapes(reference(), built(), source.LENGTH_M)
    print({k: (round(v.iou, 4), round(v.iou_unshifted, 4)) for k, v in got.views.items()}, "ratios", got.ratios)


def section_scores() -> None:
    a, b = reference(), built()
    solid = sections.score_all(a, b, CUTS, 0.15)
    outline = sections.score_all(a, b, [dataclasses.replace(c, outline=True) for c in CUTS], 0.15)
    print("cut: IoU, IoU of the outline")
    for s, o in zip(solid, outline, strict=True):
        print(s.plane.name, round(s.iou, 3), round(o.iou, 3))


def _near(d: np.ndarray) -> np.ndarray:
    """The nearest depth in each pixel's 3 by 3 neighborhood, so that an outline half a pixel off does not count as a hole."""
    p = np.pad(d, 1, constant_values=np.inf)
    return np.min([p[1 + i : p.shape[0] - 1 + i, 1 + j : p.shape[1] - 1 + j] for i in (-1, 0, 1) for j in (-1, 0, 1)], axis=0)


def depth() -> None:
    """From 34 sides: the share of the ship where the build lacks or stands past the model by more than 0.5 m."""
    a, b = reference(), built()
    middle, worst = [0.0, 0.0, 134.0], []
    for az, el in CAMERAS:
        cam = {"az": az, "el": el, "view_m": 290.0, "centre": middle}
        _, da = hull_score.render(rasterize, a, cam, 900)
        _, db = hull_score.render(rasterize, b, cam, 900)
        cover = np.isfinite(da) | np.isfinite(db)
        lack, extra = (_near(db) > da + 0.5) & cover, (_near(da) > db + 0.5) & cover
        lack, extra = 100.0 * lack.sum() / cover.sum(), 100.0 * extra.sum() / cover.sum()
        worst.append((round(lack + extra, 2), round(lack, 2), round(extra, 2), az, el))
    worst.sort(reverse=True)
    print("worst views (% lacking or past, lack, extra, az, el)", worst[:6], "mean", round(float(np.mean([w[0] for w in worst])), 2))


def holes() -> None:
    """With back faces culled as the game does: the share of the ship's outline open to the sky or met first from behind."""
    t = built()
    facing, rows = normals(t), []
    for az, el in CAMERAS:
        r, u, d = hull_score.camera(az, el)
        front = t[facing @ d < 0.0]
        px, half = 1100, 150.0
        flat = lambda q: rasterize(np.stack([((q - (0, 0, 134.0)) @ r + half) * px / 300.0, (half - (q - (0, 0, 134.0)) @ u) * px / 300.0, q @ d], 2), px, px)  # noqa: E731, B023
        za, ia = (np.asarray(v).reshape(px, px) for v in flat(t))
        zb, ib = (np.asarray(v).reshape(px, px) for v in flat(front))
        solid = ia >= 0
        gap = solid & ((ib < 0) | (np.where(ib >= 0, zb, 0.0) - np.where(solid, za, 0.0) > 0.4))
        inner = gap[1:-1, 1:-1] & gap[:-2, 1:-1] & gap[2:, 1:-1] & gap[1:-1, :-2] & gap[1:-1, 2:]
        ids = ia[1:-1, 1:-1][inner]
        rows.append((round(100.0 * inner.sum() / solid.sum(), 3), az, el, np.round(np.median(t[ids].reshape(-1, 3), axis=0), 1).tolist() if len(ids) else []))
    rows.sort(reverse=True, key=lambda v: v[0])
    print("back faces met first, % of the outline, worst:", rows[:6], "mean", round(float(np.mean([v[0] for v in rows])), 3))


def _winding(points: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """How many times the faces wind round each point: about 1 inside the ship, 0 outside."""
    out = np.zeros(len(points))
    for i, p in enumerate(points):
        a, b, c = (tris[:, k] - p for k in range(3))
        la, lb, lc = (np.linalg.norm(v, axis=1) for v in (a, b, c))
        top = np.einsum("ij,ij->i", a, np.cross(b, c))
        under = la * lb * lc + np.einsum("ij,ij->i", a, b) * lc + np.einsum("ij,ij->i", b, c) * la + np.einsum("ij,ij->i", c, a) * lb
        out[i] = abs(np.arctan2(top, under).sum() / (2.0 * np.pi))
    return out


def collision() -> None:
    """How far a collision shape stands off the drawn skin at most, worst first."""
    from tools.procgen.core import collision as col  # noqa: PLC0415

    manifest = json.loads((HULL / "manifest.json").read_text())
    offset = np.asarray(manifest["centroid_offset"], dtype=float)
    skin = built()
    cloud, found = col._thinned(col.surface_probes(skin, 1.0), 0.8), []
    for piece in manifest["collision"]["pieces"]:
        for shape in col.shapes_from_entry(piece):
            at = shape.surface_points(2.0) + offset
            near = cloud[((cloud > at.min(axis=0) - 12.0) & (cloud < at.max(axis=0) + 12.0)).all(axis=1)]
            off = np.concatenate([np.sqrt(((q[:, None] - near[None]) ** 2).sum(axis=2).min(axis=1)) for q in np.array_split(at.astype(np.float32), len(at) // 40 + 1)])
            far = np.flatnonzero(off > 3.0)
            far = far[np.argsort(-off[far])][:60]
            far = far[_winding(at[far], skin) < 0.5] if len(far) else far  # what lies inside the ship bothers nobody
            if len(far):
                found.append((round(float(off[far[0]]), 2), piece["name"], shape.name, np.round(at[far[0]], 1).tolist()))
    found.sort(reverse=True, key=lambda v: v[0])
    print(len(found), "shapes stand more than 3 m off the skin on the outside, worst first:", *found[:16], sep="\n  ")


def gates() -> None:
    from tools.procgen.parts import isa_whitestar_hull as hull  # noqa: PLC0415
    from tools.procgen.parts.centauri_primus_hull import mesh_of  # noqa: PLC0415
    from tools.procgen.styles.isa_whitestar import white_star  # noqa: PLC0415

    style = white_star().style
    parts = [(k, mesh_of(r.faces, r.roles, style)) for k, r in hull.regions().items()]
    which = sys.argv[2] if len(sys.argv) > 2 else "one"
    if which == "one":
        solid = [m.vertices[m.faces] for _, m in parts]
        for gap in (0.05, 0.5, 1.0):
            loose = hull_gates.one_hull(solid, gap)
            print("one hull, gap", gap, len(loose), [(round(float(d), 2), np.round(lo, 1).tolist(), np.round(hi, 1).tolist(), n) for d, lo, hi, n in loose[:8]])
    elif which == "flicker":
        hits = hull_gates.flicker_scan({"LOD0": parts})["LOD0"]
        print("flicker", len(hits), *hits[:14], sep="\n  ")
    else:
        found = hull_gates.bleed_scan(parts)
        print("bleed", len(found), *found[:14], sep="\n  ")


def bay() -> None:
    hard = json.loads((HULL / "hardpoints.json").read_text())
    spot = next(b for b in hard["bays"])
    manifest = json.loads((HULL / "manifest.json").read_text())
    zero = np.zeros(3)
    hull_t = compare.mesh_from_file(HULL / manifest["mesh"]["file"], zero)
    inner = compare.mesh_from_file(HULL / manifest["mesh"]["interior_file"], zero)
    print("in the hall's space", hull_gates.hall_strays(hull_t, spot), "leaks", len(hull_gates.hall_leaks(np.concatenate([hull_t, inner]), spot, 6.0)), "depth", hull_gates.hall_depth(np.concatenate([hull_t, inner]), spot))


if __name__ == "__main__":
    {"views": views, "sections": section_scores, "depth": depth, "holes": holes, "collision": collision, "gates": gates, "bay": bay}[sys.argv[1]]()

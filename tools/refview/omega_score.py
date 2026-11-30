"""Per-region self-score of an Omega build against the Agamemnon model (M10-T68 spec harness).

The project's copy of the spec's harness (``references/screenshots/M10-T68 Omega review/spec/omega_score.py``, the reference
copy). Run from the project root (the spec, the Agamemnon and the piece labels are under ``references/``, gitignored):

    systemd-run --user --scope -q -p MemoryMax=7G -p MemorySwapMax=0 \
      python3 -m tools.refview.omega_score --root reports/scratch/<name> --out "references/screenshots/M10-T68 Omega review/<round>/score"

Three metrics per region, all against `omega_spec.json`:
  * depth: per camera, the share of covered pixels where the build lacks (Agamemnon nearer by > 1.5 m) or stands extra
    (build nearer by > 1.5 m); a camera passes when lack + extra <= its threshold;
  * strict: the share of the region's MODEL pieces with >= 60 % of their vertices within 1 m of the build;
  * fill (Q105, made spatial in review 11): the share of the region's pieces the build makes in their real shape (listed in its
    tables) that the build makes where the model has them: each piece's built geometry (from its table, checked to be in the
    built mesh) against the model piece inside the piece's box, the IoU of the two surfaces' voxel shells (:func:`shell_iou`;
    0.5 to 1 m voxels, a one-voxel band, so open meshes count) at 0.6 or over, the voxels the rest of the model explains there
    left out, and the pieces the build paints out of the model. Each piece also scores its control, its
    solid box in its place, which must fail (a piece whose box passes is not worth shaping).
A region passes when every camera, the strict share and the fill share (80 %) pass. Exit code 0 when every region passes.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parents[2] / "references" / "screenshots" / "M10-T68 Omega review" / "spec"  # the spec's folder
AGAMEMNON = HERE.parents[2] / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy"  # references/Agamemnon_B5_FBX
TOL_M = 1.5


def camera(az: float, el: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    a, e = math.radians(az), math.radians(el)
    d = np.array([math.sin(a) * math.cos(e), -math.sin(e), math.cos(a) * math.cos(e)])
    r = np.cross([0.0, 1.0, 0.0], d)
    r /= np.linalg.norm(r)
    return r, np.cross(d, r), d


def render(rasterize, tris: np.ndarray, cam: dict, px: int = 700) -> tuple[np.ndarray, np.ndarray]:
    r, u, d = camera(cam["az"], cam["el"])
    half = cam["view_m"] / 2
    p = tris - np.asarray(cam["centre"], float)
    X, Y, Z = p @ r, p @ u, p @ d
    h = half * 1.05
    m = (X.min(1) < h) & (X.max(1) > -h) & (Y.min(1) < h) & (Y.max(1) > -h)
    X, Y, Z, t = X[m], Y[m], Z[m], tris[m]
    sc = px / (2 * half)
    dep, idx = rasterize(np.stack([(X + half) * sc, (half - Y) * sc, Z], 2), px, px)
    dep, idx = np.asarray(dep).ravel(), np.asarray(idx).ravel()
    n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    f = np.where((n @ d)[:, None] > 0, -n, n)
    L = np.array([0.4, 0.7, -0.6]) / np.linalg.norm([0.4, 0.7, -0.6])
    shade = 0.18 + 0.72 * np.clip(f @ L, 0, 1) + 0.10 * np.clip(-(f @ d), 0, 1)
    img = np.zeros(px * px)
    ok = idx >= 0
    img[ok] = shade[idx[ok]]
    return (np.clip(img, 0, 1) * 255).astype(np.uint8).reshape(px, px), dep.reshape(px, px)


def depth_score(da: np.ndarray, db: np.ndarray) -> tuple[float, float, np.ndarray, np.ndarray]:
    lack, extra = da + TOL_M < db, db + TOL_M < da
    cov = np.isfinite(da) | np.isfinite(db)
    return float(lack[cov].mean()), float(extra[cov].mean()), lack, extra


def surface_points(tris: np.ndarray, step: float = 0.5) -> np.ndarray:
    a = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    n = np.minimum(np.maximum(1, np.ceil(a / step**2)).astype(int), 20000)
    i = np.repeat(np.arange(len(tris)), n)
    rng = np.random.default_rng(1)
    r1, r2 = np.sqrt(rng.random(len(i))), rng.random(len(i))
    t = tris[i]
    p = (1 - r1)[:, None] * t[:, 0] + (r1 * (1 - r2))[:, None] * t[:, 1] + (r1 * r2)[:, None] * t[:, 2]
    return np.vstack([p, tris.reshape(-1, 3)])


class Grid:
    """Nearest-surface distance (up to one cell) by a hashed 2 m grid."""

    def __init__(self, pts: np.ndarray, cell: float = 2.0) -> None:
        self.c = cell
        k = self._key(np.floor(pts / cell).astype(np.int64))
        o = np.argsort(k)
        self.k, self.p = k[o], pts[o]
        self.uk, self.st = np.unique(self.k, return_index=True)
        self.en = np.append(self.st[1:], len(self.k))

    @staticmethod
    def _key(k: np.ndarray) -> np.ndarray:
        return (k[:, 0] + 5000) * 100000000 + (k[:, 1] + 5000) * 10000 + (k[:, 2] + 5000)

    def dist(self, q: np.ndarray) -> np.ndarray:
        out = np.full(len(q), np.inf)
        base = np.floor(q / self.c).astype(np.int64)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    kk = self._key(base + [dx, dy, dz])
                    pos = np.minimum(np.searchsorted(self.uk, kk), len(self.uk) - 1)
                    for i in np.flatnonzero(self.uk[pos] == kk):
                        pp = self.p[self.st[pos[i]]:self.en[pos[i]]]
                        out[i] = min(out[i], float(np.sqrt(((pp - q[i]) ** 2).sum(1)).min()))
        return out


def strict_share(ref: np.ndarray, comp: np.ndarray, ids: list[int], grid: Grid) -> float:
    """Share of the pieces with >= 60 % of (up to 60 sampled) vertices within 1 m of the build."""
    if not ids:
        return 1.0
    order = np.argsort(comp, kind="stable")
    cs = comp[order]
    q, owner = [], []
    for j, i in enumerate(ids):
        a, b = np.searchsorted(cs, i), np.searchsorted(cs, i, side="right")
        v = np.unique(ref[order[a:b]].reshape(-1, 3), axis=0)
        if len(v) > 60:
            v = v[np.random.default_rng(i).choice(len(v), 60, replace=False)]
        q.append(v)
        owner.append(np.full(len(v), j))
    q, owner = np.vstack(q), np.concatenate(owner)
    ok = np.bincount(owner, weights=grid.dist(q) <= 1.0, minlength=len(ids)) / np.bincount(owner, minlength=len(ids))
    return float((ok >= 0.6).mean())




def _near(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray, pad: float = 0.02) -> np.ndarray:
    """The triangles touching a box (``pad`` metres round it: a face on the box's side counts)."""
    return tris[np.all(tris.max(1) >= lo - pad, axis=1) & np.all(tris.min(1) <= hi + pad, axis=1)]


class TriIndex:
    """Triangles found by box: small ones hashed by their middle's 32 m cell, big ones always looked at."""

    CELL, BIG = 32.0, 32.0

    def __init__(self, tris: np.ndarray) -> None:
        self.tris = tris
        span = (tris.max(1) - tris.min(1)).max(1)
        self.big = np.flatnonzero(span > self.BIG)
        small = np.flatnonzero(span <= self.BIG)
        key = np.floor(tris[small].mean(1) / self.CELL).astype(np.int64)
        self.cells: dict[tuple, list] = {}
        for i, k in zip(small.tolist(), map(tuple, key.tolist()), strict=True):
            self.cells.setdefault(k, []).append(i)

    def near_ids(self, lo: np.ndarray, hi: np.ndarray, pad: float = 0.02) -> np.ndarray:
        """The indices of the triangles touching a box."""
        a, b = np.floor((lo - self.BIG) / self.CELL).astype(int), np.floor((hi + self.BIG) / self.CELL).astype(int)
        idx = [self.big]
        for x in range(a[0], b[0] + 1):
            for y in range(a[1], b[1] + 1):
                for z in range(a[2], b[2] + 1):
                    got = self.cells.get((x, y, z))
                    if got:
                        idx.append(np.asarray(got))
        i = np.concatenate(idx).astype(int)
        t = self.tris[i]
        return i[np.all(t.max(1) >= lo - pad, axis=1) & np.all(t.min(1) <= hi + pad, axis=1)]

    def near(self, lo: np.ndarray, hi: np.ndarray, pad: float = 0.02) -> np.ndarray:
        return self.tris[self.near_ids(lo, hi, pad)]


SHELL_IOU, SHELL_SHARE = 0.6, 0.80  # review 11: a shaped piece passes at this voxel-shell IoU; a region at this share of its pieces
VOXEL_MIN, VOXEL_MAX, VOXEL_CELLS = 0.5, 1.0, 48  # voxels of a piece's box: its longest span over VOXEL_CELLS, kept within these
SHELL_GROW, REST_GROW = 1, 1  # how many voxels a surface's shell is grown, the piece's and the build's; the rest of the model's


def voxel_size(lo: np.ndarray, hi: np.ndarray) -> float:
    """The voxel a piece's box is judged in: fine enough for its shape, coarse enough that a big piece stays quick."""
    return float(np.clip(float(np.max(np.asarray(hi) - np.asarray(lo))) / VOXEL_CELLS, VOXEL_MIN, VOXEL_MAX))


def _clip(poly: list, lo: np.ndarray, hi: np.ndarray) -> list:
    """A convex polygon cut to a box (Sutherland-Hodgman against its six faces)."""
    for k in range(3):
        for bound, keep in ((lo[k], lambda x, b: x >= b), (hi[k], lambda x, b: x <= b)):
            out = []
            for i, p in enumerate(poly):
                q = poly[i - 1]
                pin, qin = keep(p[k], bound), keep(q[k], bound)
                if pin != qin:
                    t = (bound - q[k]) / (p[k] - q[k])
                    out.append(q + t * (p - q))
                if pin:
                    out.append(p)
            poly = out
            if not poly:
                return []
    return poly


def shell_voxels(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray, voxel: float, grow: int = 1) -> np.ndarray:
    """The voxels of a box a surface passes through, grown by one voxel each way: a thin shell, so an open mesh (a panel, a frame,
    a piece with a face left off where it sits) counts as well as a closed one, and two surfaces within a voxel or so overlap."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    n = np.maximum(1, np.ceil((hi - lo) / voxel).astype(int))
    grid = np.zeros(tuple(n), bool)
    t = _near(tris, lo, hi)
    if not len(t):
        return grid
    step = voxel / 3.0
    pts = []
    big = np.any((t.min(1) < lo - voxel) | (t.max(1) > hi + voxel), axis=1)
    polys = [list(x) for x in t[~big]] + [c for x in t[big] if len(c := _clip(list(x), lo - voxel, hi + voxel)) >= 3]
    for poly in polys:
        for j in range(1, len(poly) - 1):  # fan the clipped polygon into triangles and sample each on a grid finer than the voxels
            q = [poly[0], poly[j], poly[j + 1]]
            edges = [np.linalg.norm(q[(e + 2) % 3] - q[(e + 1) % 3]) for e in range(3)]  # the edge opposite each corner
            o = int(np.argmax(edges))  # from the corner opposite the longest edge: a sliver's points go as its area, not its length squared
            a, b, c = q[o], q[(o + 1) % 3], q[(o + 2) % 3]
            mu, mw = int(np.ceil(np.linalg.norm(b - a) / step)) + 1, int(np.ceil(np.linalg.norm(c - a) / step)) + 1
            i, k = np.meshgrid(np.arange(mu + 1), np.arange(mw + 1), indexing="ij")
            keep = i / mu + k / mw <= 1.0 + 1e-9
            u, w = i[keep] / mu, k[keep] / mw
            pts.append(a + u[:, None] * (b - a) + w[:, None] * (c - a))
    if not pts:
        return grid
    p = np.concatenate(pts)
    idx = np.floor((p - lo) / voxel).astype(int)
    inside = np.all((idx >= 0) & (idx < n), axis=1)
    grid[tuple(idx[inside].T)] = True
    for _ in range(grow):  # grown a voxel along each axis in turn: a 3 x 3 x 3 neighbourhood a step
        for k in range(3):
            g = grid.copy()
            sl = [slice(None)] * 3
            sl[k] = slice(1, None)
            dst = [slice(None)] * 3
            dst[k] = slice(None, -1)
            g[tuple(dst)] |= grid[tuple(sl)]
            g[tuple(sl)] |= grid[tuple(dst)]
            grid = g
    return grid


def shell_iou(a: np.ndarray, b: np.ndarray, lo: np.ndarray, hi: np.ndarray, others: np.ndarray | None = None) -> float:
    """How well two surfaces agree inside a box: the IoU of their voxel shells (1.0 when neither has any surface there). With
    ``others`` (the rest of the model there: the hull the piece stands on, its neighbours), the voxels those explain are left out
    of both, so only the piece itself is judged."""
    v = voxel_size(lo, hi)
    lo, hi = np.asarray(lo, float) - v, np.asarray(hi, float) + v  # a voxel round the box: a face lying on the box's side counts
    sa, sb = shell_voxels(a, lo, hi, v, SHELL_GROW), shell_voxels(b, lo, hi, v, SHELL_GROW)
    if others is not None and len(others):
        rest = shell_voxels(others, lo, hi, v, REST_GROW)
        sa, sb = sa & ~rest, sb & ~rest
    union = int((sa | sb).sum())
    return float((sa & sb).sum() / union) if union else 1.0


def box_triangles(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """A closed box as triangles: the control a shaped piece must beat."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    v = np.array([[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], float)
    quads = ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5))
    return np.array([t for a, b, c, d in quads for t in ([v[a], v[b], v[c]], [v[a], v[c], v[d]])])


# Measured pieces the build leaves off because the show does (the maintainer's exemption, Q109): the plates behind the Earth Alliance
# emblem on each vertical shield panel, where the emblem is painted flush. Scored as painted: out of the model and the fill check.
SHOW_OVER_SPEC = (1823, 9095)


def _build_tables(root: Path) -> tuple[set[int], list[int], dict[int, dict]]:
    """The pieces the generator's tables build in their real shape (and their tables) and the ones they leave to paint."""
    shaped, painted, tables = set(), list(SHOW_OVER_SPEC), {}
    for f in sorted((root / "tools" / "procgen" / "parts" / "ea_omega_data").glob("*.json")):
        data = json.loads(f.read_text())
        for t in data["shells"]:
            if t["name"].startswith("piece_") and int(t["name"][6:]) not in SHOW_OVER_SPEC:
                shaped.add(int(t["name"][6:]))
                tables[int(t["name"][6:])] = t
        painted += data.get("painted", [])
    return shaped, painted, tables


# A shaped piece is in the build when this share of its surface lies this near the build's: 25 cm, since the z-fighting pass
# (``core/coplanar.separate_meshes``, Q109) moves a flush face off its neighbour by a few 3 cm steps (21 cm at most measured).
PRESENT_M, PRESENT_SHARE = 0.25, 0.95


def present(own: np.ndarray, build: TriIndex) -> float:
    """The share of a piece's own surface the built mesh has (within ``PRESENT_M``)."""
    from tools.procgen.core.floating import _point_triangle  # noqa: PLC0415

    pts = surface_points(own, 1.0)
    lo, hi = pts.min(0), pts.max(0)
    t = build.near(lo - PRESENT_M, hi + PRESENT_M, PRESENT_M)
    if not len(t):
        return 0.0
    best = np.full(len(pts), np.inf)
    for s in range(0, len(pts), 512):
        for u in range(0, len(t), 2048):
            best[s:s + 512] = np.minimum(best[s:s + 512], _point_triangle(pts[s:s + 512], t[u:u + 2048]).min(1))
    return float((best <= PRESENT_M).mean())


def fill_check(ref: TriIndex, build: TriIndex, pieces: list[dict], comp: np.ndarray, own: dict[int, np.ndarray]) -> tuple[float, list[dict]]:
    """The share of the shaped pieces the build makes where the model has them. Each piece's own built geometry (``own``, from its
    table; it must be in the built mesh, :func:`present`) against the model piece inside the piece's box: their voxel-shell IoU
    at ``SHELL_IOU`` or over, the voxels the rest of the model explains there (``comp``: the piece each model triangle belongs to)
    left out of both. Each row also scores the control, the piece's solid box in its place, which a piece worth shaping fails."""
    rows = []
    for p in pieces:
        lo, hi = np.asarray(p["lo"], float), np.asarray(p["hi"], float)
        ids = ref.near_ids(lo, hi)
        model = ref.tris[ids]
        mine = comp[ids] == p["id"]
        here = present(own[p["id"]], build)
        iou = shell_iou(model[mine], own[p["id"]], lo, hi, model[~mine]) if here >= PRESENT_SHARE else 0.0
        control = shell_iou(model[mine], box_triangles(lo, hi), lo, hi, model[~mine])
        rows.append(dict(id=p["id"], iou=round(iou, 3), present=round(here, 3), pass_=bool(iou >= SHELL_IOU), box_iou=round(control, 3),
                         box_fails=bool(control < SHELL_IOU)))
    return (float(np.mean([r["pass_"] for r in rows])) if rows else 1.0), rows


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=".", help="project root or scratch copy holding tools/refview and the asset")
    ap.add_argument("--asset", default="assets/generated/ea_omega")
    ap.add_argument("--spec", default=str(HERE / "omega_spec.json"))
    ap.add_argument("--out", default="", help="folder for per-camera images and score.json (optional)")
    ap.add_argument("--regions", default="", help="comma list to score only some regions")
    ap.add_argument("--reference-only", default="", help="score this .npy (triangles, ship frame) instead of the asset")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    sys.path.insert(0, str(root))
    from tools.refview import compare  # noqa: E402
    from tools.refview.raster import rasterize  # noqa: E402

    spec = json.loads(Path(args.spec).read_text())
    ref = np.load(AGAMEMNON)
    pieces = np.load(HERE / "agamemnon_pieces.npz")
    comp = pieces["comp"]
    build = np.load(args.reference_only) if args.reference_only else compare.load_asset_mesh(compare.resolve_asset(root / args.asset))
    out = Path(args.out) if args.out else None
    if out:
        out.mkdir(parents=True, exist_ok=True)
    grid = Grid(surface_points(build))
    model_ids = {p["id"]: p["region"] for p in spec["pieces"] if p["build"] == "MODEL" and p["region"] != "structure"}
    # The fill check (Q105, made spatial in review 11) scores the pieces the build makes in their real shape (``piece_<id>`` in
    # the generator's tables), each piece's own built geometry against the model's, with every piece the build leaves to paint
    # taken out of the model (the spec's PAINT pieces and the MODEL pieces the tables list as painted).
    shaped, painted, tables = _build_tables(root)
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: E402,PLC0415

    own = {i: loft.shell_triangles(t) for i, t in tables.items()}
    paint = np.array([p["id"] for p in spec["pieces"] if p["build"] == "PAINT"] + painted)
    kept = ~np.isin(comp, paint)
    ref_index, build_index, ref_comp = TriIndex(ref[kept]), TriIndex(build), comp[kept]
    big = [p for p in spec["pieces"] if p["id"] in shaped]
    want = [r for r in args.regions.split(",") if r] or list(spec["harness"]["regions"])
    report, all_pass = {}, True
    for region in want:
        cfg = spec["harness"]["regions"][region]
        cams = []
        for cam in cfg["cameras"]:
            a, da = render(rasterize, ref, cam)
            b, db = render(rasterize, build, cam)
            lack, extra, lm, em = depth_score(da, db)
            ok = lack + extra <= cam["pass_max"]
            cams.append(dict(name=cam["name"], lack=round(lack, 3), extra=round(extra, 3), total=round(lack + extra, 3), pass_max=cam["pass_max"], pass_=ok))
            if out:
                from PIL import Image
                diff = np.stack([a, a, a], 2) // 2
                diff[lm] = [220, 40, 40]
                diff[em] = [40, 90, 230]
                strip = np.concatenate([np.stack([a] * 3, 2), np.stack([b] * 3, 2), diff], 1).astype(np.uint8)
                Image.fromarray(strip).save(out / f"{region}__{cam['name']}.png")
        ids = [i for i, r in model_ids.items() if r in cfg["piece_regions"]]
        strict = strict_share(ref, comp, ids, grid)
        fill, fill_rows = fill_check(ref_index, build_index, [p for p in big if p["region"] in cfg["piece_regions"]], ref_comp, own)
        ok = all(c["pass_"] for c in cams) and strict >= cfg["strict_min"] and fill >= SHELL_SHARE
        all_pass &= ok
        report[region] = dict(pass_=ok, strict_model=round(strict, 3), strict_min=cfg["strict_min"], model_pieces=len(ids), cameras=cams,
                              fill=round(fill, 3), fill_min=SHELL_SHARE, fill_pieces=fill_rows)
        worst = max(cams, key=lambda c: c["total"] - c["pass_max"])
        print(f"{region:16s} {'PASS' if ok else 'FAIL'}  strict {strict:.2f} (min {cfg['strict_min']:.2f})  "
              f"fill {fill:.2f} (min {SHELL_SHARE:.2f})  box fails {np.mean([r['box_fails'] for r in fill_rows]) if fill_rows else 1.0:.2f}  worst camera {worst['name']} {worst['total']:.3f} (max {worst['pass_max']:.3f})")
    if out:
        (out / "score.json").write_text(json.dumps(report, indent=1))
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())

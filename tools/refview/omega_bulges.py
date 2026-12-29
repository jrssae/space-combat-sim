"""The Omega's fittings that stand off the Agamemnon as solid boxes, and their true shapes (M10's fill budget left them boxes).

A fitting drawn as its bounding box can cover a recess or bulge past the model. This looks at the built hull from fourteen sides,
takes every visible place farther than ``REACH_M`` from any surface of the model, and gives each to the box piece it lies on. The
worst are measured again in their own shape (:func:`omega_fittings.measure_piece`) and taken by area corrected per triangle until
the budget is spent. First a part that runs aslant, whose upright box stood off it as a step, gets a box turned along it, which
costs nothing, and a flat part drawn as a round bar gets its box. Last, ``--wrap-budget`` goes to tight skins (outlines carried through) for the broad boxes left, such as a bent pipe's. ``--write`` moves them from the region tables' ``pieces`` to their ``shells`` as ``trim_b<index>``.

    python -m tools.refview.omega_bulges --root . --budget 3900 [--write]

Reads the built ``ea_omega`` under ``--root`` and the Agamemnon in ``references/`` (never committed).
"""

from __future__ import annotations

import argparse
import json
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.core.glb import read_glb
from tools.procgen.parts import ea_omega, ea_omega_bow, ea_omega_command
from tools.procgen.parts import ea_omega_loft as loft
from tools.refview import omega_fittings, omega_measure, soft_render

REACH_M = 2  # a place farther than this from the other surface is off it
PIXEL_M = 1.2
MIN_AREA_M2 = 100  # a box standing off by less is left
MIN_GAIN, MIN_SCORE = 0.15, 0.54  # a shape is worth its triangles when it scores this much over its box, and at least this
TURNED_SHARE, TURNED_GAIN = 0.6, 0.05  # a turned box is taken when it holds under this share of the upright one and scores this much better
TURNED_MIN_M, THIN_M = (8.0, 1.5), 0.15  # only a part this long and this wide; a flat one is built this thick
WRAPPED_MIN_M2, WRAPPED_BOX_SCORE, WRAPPED_GAIN, WRAPPED_CORNERS = 150.0, 0.6, 0.1, (4, 5, 6, 8)  # a tight skin: broad sides, a poor box, a clear gain
WORKERS = 4
SQUARED_SCORE, SQUARED_GAIN = 0.65, 0.08  # a round bar becomes a box when the box scores this, and this much better
GUNS = ("gun_houses", "beam_pods")  # drawn by their own code
TWIN_M = 1.5  # how far a mirrored twin's ends may stand apart
MATCH_M = 3.0  # how far a table's box may stand from the model piece it was measured on (it was stretched to touch the hull)
LOW, SHAPE = np.array([-145.0, -320.0, -10.0]), (290, 640, 1740)  # the grid of 1 m cells round the ship
MIDDLE = np.array([0.0, 0.0, 857.0])
SIDES = [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, -1), (0, 0, 1)] + [(x, y, z) for x in (1, -1) for y in (0.7, -0.7) for z in (1, -1)]


def built_triangles(folder: Path) -> np.ndarray:
    """The near hull and drum as drawn, in the generator's frame."""
    offset = np.array(json.loads((folder / "manifest.json").read_text())["centroid_offset"])
    out = []
    for name, at in (("ea_omega", offset), ("ea_omega_drum", np.array([0.0, 0.0, 709.0]))):
        out += [p.positions[p.indices.reshape(-1, 3)] + at for p in read_glb(folder / f"{name}.glb").primitives]
    return np.concatenate(out).astype(float)


def near_grid(tris: np.ndarray) -> np.ndarray:
    """The cells within ``REACH_M`` of a surface (sampled about six times a square metre)."""
    area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    i = np.repeat(np.arange(len(tris)), np.maximum(1, np.ceil(6.0 * area)).astype(int))
    rng = np.random.default_rng(1)
    s, q = np.sqrt(rng.random(len(i)))[:, None], rng.random(len(i))[:, None]
    at = np.floor((1 - s) * tris[i, 0] + s * (1 - q) * tris[i, 1] + s * q * tris[i, 2] - LOW).astype(int)
    grid = np.zeros(SHAPE, dtype=bool)
    grid[tuple(at[np.all((at >= 0) & (at < SHAPE), axis=1)].T)] = True
    for axis in range(3):
        wide = np.moveaxis(grid.copy(), axis, 0)
        thin = np.moveaxis(grid, axis, 0)
        for d in range(1, REACH_M + 1):
            wide[d:] |= thin[:-d]
            wide[:-d] |= thin[d:]
        grid = np.moveaxis(wide, 0, axis)
    return grid


def places_off(tris: np.ndarray, grid: np.ndarray) -> np.ndarray:
    """The middles of the 1 m cells where a surface seen from outside lies off the grid's: about one a square metre."""
    found = []
    vertices, faces = tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3)
    for side in SIDES:
        d = np.array(side, dtype=float)
        d /= np.linalg.norm(d)
        level = abs(d[1]) < 0.9
        camera = soft_render.Camera(MIDDLE + 3000.0 * d, MIDDLE, np.array((0.0, 1.0, 0.0) if level else (1.0, 0.0, 0.0)), ortho_m=1300.0)
        size = int(1800.0 / PIXEL_M), int(camera.ortho_m / PIXEL_M)
        seen = soft_render.draw(vertices, faces, camera, *size)
        hit = seen.face >= 0
        at = (tris[seen.face[hit]] * seen.weights[hit][:, :, None]).sum(axis=1)
        cell = np.clip(np.floor(at - LOW).astype(int), 0, np.array(SHAPE) - 1)
        found.append(np.unique(np.floor(at[~grid[tuple(cell.T)]]).astype(int), axis=0))
    return np.unique(np.concatenate(found), axis=0) + 0.5


def boxes(tables: dict[str, dict]) -> list[tuple[str, int, bool, np.ndarray, np.ndarray]]:
    """Every box piece: its region, place in the table, whether it is round, and its corners."""
    return [(region, k, bool(p[6]), np.array(p[:3], dtype=float), np.array(p[3:6], dtype=float))
            for region, data in tables.items() for k, p in enumerate(data["pieces"])]


def area_off(pieces: list, off: np.ndarray) -> np.ndarray:
    """How many of the places lie on each box's faces; one on several goes to the smallest."""
    best, own = np.full(len(off), np.inf), np.full(len(off), -1)
    for k, (_, _, _, lo, hi) in enumerate(pieces):
        size = float(np.prod(np.maximum(hi - lo, 0.3)))
        on = np.all((off >= lo - 0.9) & (off <= hi + 0.9), axis=1) & np.any((np.abs(off - lo) < 1.0) | (np.abs(off - hi) < 1.0), axis=1) & (size < best)
        best[on], own[on] = size, k
    return np.bincount(own[own >= 0], minlength=len(pieces))


def model_pieces(model: np.ndarray) -> np.ndarray:
    """Which joined-up piece each of the model's triangles belongs to."""
    _, corner = np.unique(np.round(model.reshape(-1, 3), 3), axis=0, return_inverse=True)
    faces, label = corner.reshape(-1, 3), np.arange(int(corner.max()) + 1)
    while True:
        low, new = label[faces].min(axis=1), label.copy()
        for k in range(3):
            np.minimum.at(new, faces[:, k], low)
        new = new[new]
        if np.array_equal(new, label):
            return np.unique(label[faces[:, 0]], return_inverse=True)[1]
        label = new


def turned_box(tris: np.ndarray) -> tuple[float, np.ndarray]:
    """The smallest box round a piece, turned about its own or the ship's axes: its volume and its eight corners."""
    points = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    middle = points.mean(axis=0)
    own = np.linalg.svd(points - middle, full_matrices=False)[2]
    best = (np.inf, np.zeros((8, 3)))
    for axes in (own, np.eye(3)):
        for k in range(3):
            w, a = axes[k], axes[(k + 1) % 3]
            b = np.cross(w, a)
            for angle in np.radians(np.arange(0, 90, 3)):
                turn = np.array([np.cos(angle) * a + np.sin(angle) * b, np.cos(angle) * b - np.sin(angle) * a, w])
                at = (points - middle) @ turn.T
                pad = np.maximum(0.0, THIN_M - np.ptp(at, axis=0)) / 2.0
                lo, hi = at.min(axis=0) - pad, at.max(axis=0) + pad
                size = float(np.prod(hi - lo))
                if size < best[0] - 1e-9:
                    best = size, np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]) @ turn + middle
    return best


def turned(name: str, tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> dict | None:
    """A slanted part's table as a turned box; None when its upright box does as well."""
    size = np.sort(hi - lo)
    if size[2] < TURNED_MIN_M[0] or size[1] < TURNED_MIN_M[1]:
        return None
    volume, corners = turned_box(tris)
    if volume >= TURNED_SHARE * float(np.prod(np.maximum(size, 0.05))):
        return None
    omega_fittings.PLACE.clear()
    if omega_fittings._shape_score(tris, loft.hull_triangles(corners)) < omega_fittings._box_score(tris) + TURNED_GAIN:
        return None
    return {"name": name, "kind": "hulls", "mirror": [], "covered": False, "hulls": [corners.round(2).tolist()], "groups": []}


def left_out(region: str, lo: np.ndarray, hi: np.ndarray) -> bool:
    """A box the generator does not draw (in the launch bay's way, or a raised board behind a painted mark): it keeps its box."""
    return (region == "bow_face" and (ea_omega_bow._letter_board(lo, hi) or ea_omega_bow._carries_beacon(lo, hi) or not ea_omega.bay_clear(lo, hi))
            or region == "command_block" and ea_omega_command._emblem_backing(lo, hi))


def shaped(name: str, region: str, tris: np.ndarray, round_: bool) -> tuple[dict, float, int] | None:
    """A piece's table in its own shape, what it gains over its box and the triangles it adds; None when it is not worth them."""
    omega_fittings.PLACE.clear()
    box = omega_fittings._box_score(tris)
    found = []
    table = omega_fittings.measure_piece(0, tris, region, round_=round_)
    for t in (table, omega_fittings._part_hulls(0, tris, omega_fittings.ROUND_CORNERS) if round_ else None):
        if t is not None:
            drawn = loft.shell_triangles(t)
            found.append((omega_fittings._shape_score(tris, drawn), len(drawn), {**t, "name": name, "covered": False, "groups": []}))
    found = [f for f in found if f[0] >= MIN_SCORE and f[0] - box >= MIN_GAIN]
    if not found:
        return None
    score, count, table = max(found, key=lambda f: (f[0] - box) / f[1])
    return table, score - box, count - (32 if round_ else 12)


def outline(points: np.ndarray, corners: int) -> np.ndarray:
    """The convex outline of points in a plane, brought down to ``corners`` by giving up the corner that holds the least area."""
    points = np.array(sorted(set(map(tuple, points.round(3)))))
    ring: list[np.ndarray] = []
    for run in (points, points[::-1]):  # the lower chain, then the upper
        chain: list[np.ndarray] = []
        for p in run:
            while len(chain) > 1 and _turn(chain[-2], chain[-1], p) <= 1e-9:
                chain.pop()
            chain.append(p)
        ring += chain[:-1]
    while len(ring) > corners:
        area = [_turn(ring[k - 1], ring[k], ring[(k + 1) % len(ring)]) for k in range(len(ring))]
        ring.pop(int(np.argmin(area)))
    return np.array(ring)


def _turn(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> float:
    return float((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))


def wrapped(name: str, tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> tuple[dict, float, int] | None:
    """A bent or bevelled part's table as a tight skin, its outline from each side carried through to the other, with what it gains and
    adds; None when its box does as well. (A hull of a few of its corners alone twists: a plate loses most of its body.)"""
    size = np.sort(hi - lo)
    omega_fittings.PLACE.clear()
    if size[1] * size[2] < WRAPPED_MIN_M2 or (box := omega_fittings._box_score(tris)) > WRAPPED_BOX_SCORE:
        return None
    points = tris.reshape(-1, 3)
    found = []
    for k in range(3):
        across = [i for i in range(3) if i != k]
        for corners in WRAPPED_CORNERS:
            ring = outline(points[:, across], corners)
            if len(ring) < corners:
                continue
            hull = np.zeros((2 * corners, 3))
            hull[:, across] = np.concatenate([ring, ring])
            hull[:, k] = np.repeat([lo[k], hi[k]], corners)
            drawn = loft.hull_triangles(hull)
            score = omega_fittings._shape_score(tris, drawn)
            if score >= box + WRAPPED_GAIN:
                found.append((score, len(drawn), hull))
    if not found:
        return None
    score, count, hull = max(found, key=lambda f: f[0] / f[1] ** 0.3)
    return {"name": name, "kind": "hulls", "mirror": [], "covered": False, "hulls": [hull.round(2).tolist()], "groups": []}, score - box, count - 12


def follow_twins(tables: dict[str, dict], taken: dict[str, dict[int, dict]]) -> int:
    """A box left beside a mirrored twin (port and starboard, keel and deck) with a tight skin takes that skin mirrored, so that the hull
    stays alike on both sides; how many did. The twins score a hair apart and could fall on either side of a bar."""
    count = 0
    for region, data in tables.items():
        skins = [np.asarray(s["hulls"], dtype=float) for s in [*data["shells"], *taken.get(region, {}).values()]
                 if s["name"].startswith("trim_b") and s["kind"] == "hulls" and len(s["hulls"]) == 1]
        for at, piece in enumerate(data["pieces"]):
            lo, hi = np.asarray(piece[0:3], dtype=float), np.asarray(piece[3:6], dtype=float)
            if at in taken.get(region, {}) or int(piece[6]) or left_out(region, lo, hi):
                continue
            for flip in ((-1.0, 1.0, 1.0), (1.0, -1.0, 1.0)):
                twin = next((f for f in (skin[0] * flip for skin in skins)
                             if np.abs(f.min(axis=0) - lo).max() < TWIN_M and np.abs(f.max(axis=0) - hi).max() < TWIN_M), None)
                if twin is not None:
                    taken.setdefault(region, {})[at] = {"name": free_name(data, at), "kind": "hulls", "mirror": [], "covered": False,
                                                        "hulls": [twin.round(2).tolist()], "groups": []}
                    count += 1
                    break
    return count


def free_name(data: dict, at: int) -> str:
    """A name no piece of the region has yet for the box at ``at``."""
    return next(n for n in (f"trim_b{at + 1000 * again}" for again in range(99)) if all(t["name"] != n for t in data["shells"]))


def squared(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray, round_: int) -> bool:
    """Whether a part drawn as a round bar is a flat or square one, which a plain box fits clearly better."""
    omega_fittings.PLACE.clear()
    box = omega_fittings._box_score(tris)
    return box >= SQUARED_SCORE and box >= omega_fittings._shape_score(tris, loft.piece_triangles(lo, hi, round_)) + SQUARED_GAIN


def offered(job: tuple) -> tuple:
    """What one box could become: a turned box, else its own shape (when asked for) and a tight skin."""
    name, region, tris, round_, lo, hi, own, _ = job
    free = turned(name, tris, lo, hi)
    if free is not None:
        return free, None, None
    return (None, shaped(name, region, tris, round_) if own else None,
            None if round_ or region == "drum_arms" else wrapped(name, tris, lo, hi))


def write(tables: dict[str, dict], taken: dict[str, dict[int, dict]]) -> None:
    """The shapes in place of their boxes, those left standing off the hull moved onto it, in the region tables that change."""
    before = {region: json.dumps(data) for region, data in tables.items()}
    new = {region: {**json.loads(before[region]), "shells": [*json.loads(before[region])["shells"], *taken.get(region, {}).values()],
                    "pieces": [p for k, p in enumerate(data["pieces"]) if k not in taken.get(region, {})]} for region, data in tables.items()}
    moved, left = omega_measure.seat(new)
    print(f"{moved} loose groups seated on the hull; still loose: {len(left)}")
    for region, data in new.items():
        if json.dumps(data) != json.dumps(loft.region(region)):
            text = json.dumps(data, separators=(",", ":"), default=float)
            (loft.DATA / f"{region}.json").write_text(text.replace("],[", "],\n[") + "\n", encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=".")
    ap.add_argument("--budget", type=int, default=3900, help="triangles the shapes may add over their boxes; 0 skips the long look for them")
    ap.add_argument("--wrap-budget", type=int, default=600, help="triangles the tight skins may add over their boxes")
    ap.add_argument("--write", action="store_true")
    args = ap.parse_args(argv)
    root = Path(args.root)
    model = np.load(root / "references" / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy")
    tables = {f.stem: loft.region(f.stem) for f in sorted(loft.DATA.glob("*.json"))}
    pieces = boxes(tables)
    area = np.zeros(len(pieces))
    if args.budget > 0:
        off = places_off(built_triangles(root / "assets" / "generated" / "ea_omega"), near_grid(model))
        print(f"{len(off)} m2 of the visible hull stand over {REACH_M} m off the model")
        area = area_off(pieces, off)
    part = model_pieces(model)
    order = np.argsort(part, kind="stable")
    starts = np.searchsorted(part[order], np.arange(int(part.max()) + 2))
    spans = [(model[order[a:b]].reshape(-1, 3).min(0), model[order[a:b]].reshape(-1, 3).max(0)) for a, b in zip(starts[:-1], starts[1:], strict=True)]
    lows, highs = np.array([s[0] for s in spans]), np.array([s[1] for s in spans])
    jobs, square = [], 0
    for k, (region, at, round_, lo, hi) in enumerate(pieces):
        apart = np.abs(lows - lo).max(axis=1) + np.abs(highs - hi).max(axis=1)
        j = int(apart.argmin())
        if apart[j] <= MATCH_M and not left_out(region, lo, hi):
            tris = model[order[starts[j]:starts[j + 1]]]
            if round_ and region not in GUNS and squared(tris, lo, hi, int(tables[region]["pieces"][at][6])):
                tables[region]["pieces"][at][6], round_ = 0, False
                square += 1
            jobs.append((free_name(tables[region], at), region, tris, round_, lo, hi, area[k] >= MIN_AREA_M2, k))
    print(f"{square} round bars drawn as the boxes they are")
    offers, wraps, taken = [], [], {}
    with ProcessPoolExecutor(WORKERS) as pool:
        for (free, got, tight), (*_, lo, hi, _, k) in zip(pool.map(offered, jobs, chunksize=8), jobs, strict=True):
            region, at = pieces[k][:2]
            if free is not None:
                taken.setdefault(region, {})[at] = free
            if got is not None:
                offers.append((area[k] * got[1] / max(got[2], 1), int(area[k]), region, at, *got))
            if tight is not None:
                face = np.sort(hi - lo)
                wraps.append((face[1] * face[2] * tight[1] / max(tight[2], 1), region, at, *tight))
    print(f"{sum(map(len, taken.values()))} slanted parts turned")
    spent = 0
    for _, m2, region, at, table, gain, extra in sorted(offers, key=lambda o: -o[0]):
        fits = spent + extra <= args.budget
        print(f"{'taken' if fits else 'left '} {region} box {at}: {m2} m2, +{gain:.2f}, {extra} triangles")
        if fits:
            spent += extra
            taken.setdefault(region, {})[at] = table
    skin = 0
    for _, region, at, table, _, extra in sorted(wraps, key=lambda w: -w[0]):
        if at not in taken.get(region, {}) and skin + extra <= args.wrap_budget:
            skin += extra
            taken.setdefault(region, {})[at] = table
    print(f"tight skins: {skin} triangles")
    print(f"{sum(map(len, taken.values()))} pieces shaped, turned or wrapped for {spent + skin} triangles")
    print(f"{follow_twins(tables, taken)} more follow their mirrored twins")
    if args.write:
        write(tables, taken)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

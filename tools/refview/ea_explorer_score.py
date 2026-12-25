"""Fidelity scores of the Explorer's build against its source model, on the generic harness (``hull_score.py``, ``compare.py``, ``sections.py``,
``hull_controls.py``). The reference is the model as published at the built length, less what the build leaves out on purpose. The stretch of its
middle (:data:`MIDDLE_Z`) is cut out of both: the ship has the show's toothed wheel and thin vanes there, the model a closed drum and broad vanes.

Run from the project root, one part at a time or several at once:

    .venv/bin/python3 -m tools.refview.ea_explorer_score shapes sections regions[:<name>,...]

``shapes`` gives the three silhouettes and the sizes, ``sections`` the cuts through each part (0.90 or more passes), ``regions`` each region's
cameras and its pieces' fill. Exit code 0 when all asked for pass.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from tools.procgen.parts import ea_explorer_source as source
from tools.refview import compare, hull_controls, hull_score
from tools.refview.sections import SectionPlane, score_all

ROOT = Path(__file__).resolve().parents[2]
ASSET = ROOT / "assets" / "generated" / "ea_explorer"
MIDDLE_Z = (2460.0, 4130.0)
OUT: Path | None = None  # where each camera's pictures go, when set
NEAR_M = 60.0  # a region is scored with what stands this near it
SCALE = 0.25  # the regions are scored this big: the harness's steps and tolerances (1.5 m, 1 m) are a 1.7 km hull's, so here they are 6 m and 4 m
PIECE_M, PIECE_FACES = 60.0, 4000  # the pieces scored for fill: this long at least, with no more faces than this
NOT_FILLED = ("hull",)  # the bow's one shell, 1 200 m long: too big for the fill's point-by-point check, so its cameras and sections judge it
CAMERAS = (("quarter", 145.0, 28.0), ("under", 205.0, -30.0), ("astern", 25.0, 22.0))
CAMERA_MAX, STRICT_MIN = 0.05, 0.95
# Each region: the shells it holds, by name, and the z they lie in (the truss: ``NEAR_M`` off the middle, which is not the model's).
REGIONS: dict[str, tuple[tuple[str, ...], tuple[float, float]]] = {
    "hall": (("hull", "block", "belly_tank", "pipe", "hall_rib"), (0.0, 1700.0)), "dome": (("dome",), (0.0, 1700.0)), "bays": (("bay_tube", "bay_rib", "bay_band"), (0.0, 1700.0)),
    "tubes": (("tube", "tube_band"), (0.0, 1700.0)), "tanks": (("tank",), (0.0, 1700.0)), "panels": (("panel", "strut"), (0.0, 1700.0)),
    "truss_fore": (("main_tube", "longeron", "post", "brace", "node"), (1500.0, 2400.0)), "truss_aft": (("main_tube", "longeron", "post", "brace", "node"), (4190.0, 5400.0)),
    "engines": (("nozzle", "pod", "slat"), (5300.0, 6103.0)), "stern": (("stern", "spar", "fin"), (5000.0, 6103.0)),
}  # fmt: skip
# Between the hall's ribs: the model draws a rib without its outer face, and a cut through one would count the whole hall as solid.
PLANES = (
    SectionPlane("bow z 440", 2, 440.0, (-360.0, 360.0, -320.0, 320.0)), SectionPlane("bow z 600", 2, 600.0, (-360.0, 360.0, -320.0, 320.0)),
    SectionPlane("bow z 1000", 2, 1000.0, (-360.0, 360.0, -320.0, 320.0)), SectionPlane("bow z 1300", 2, 1300.0, (-360.0, 360.0, -320.0, 320.0)),
    SectionPlane("truss z 2000", 2, 2000.0, (-220.0, 220.0, -140.0, 140.0)), SectionPlane("truss z 4700", 2, 4700.0, (-220.0, 220.0, -140.0, 140.0)),
    SectionPlane("engines z 5650", 2, 5650.0, (-440.0, 440.0, -320.0, 320.0)), SectionPlane("nozzles z 5960", 2, 5960.0, (-440.0, 440.0, -320.0, 320.0)),
    SectionPlane("bays x -111", 0, -111.4, (0.0, 1700.0, -320.0, 320.0)), SectionPlane("engines x 118", 0, 118.0, (5200.0, 6103.0, -320.0, 320.0)),
)  # fmt: skip


def built() -> np.ndarray:
    """The asset's drawn triangles at rest in the authored frame, with the inside layer."""
    mesh, manifest = compare.load_asset_mesh(ASSET), compare.read_asset_manifest(ASSET)
    inner = manifest["mesh"].get("interior_file")
    return np.concatenate([mesh, compare.mesh_from_file(ASSET / inner, np.asarray(manifest["centroid_offset"], dtype=np.float64))]) if inner else mesh


def without_middle(tris: np.ndarray) -> np.ndarray:
    return np.concatenate([source.cut(tris, 2, MIDDLE_Z[0], False), source.cut(tris, 2, MIDDLE_Z[1], True)])


def shapes(ref: np.ndarray, got: np.ndarray) -> bool:
    ref, got = without_middle(ref), without_middle(got)
    found = compare.compare_shapes(ref, got, source.LENGTH_M)
    views = {name: view.iou for name, view in found.views.items()}
    wrong = compare.judge(views, found.ratios)
    print("silhouettes", {k: round(v, 4) for k, v in views.items()}, "sizes against the model", {k: round(v, 4) for k, v in found.ratios.items()}, wrong or "PASS")
    box = compare.compare_shapes(ref, hull_controls.solid_box(ref.min((0, 1)), ref.max((0, 1))), source.LENGTH_M)
    print("   control, a solid box:", {k: round(v.iou, 3) for k, v in box.views.items()})
    return not wrong


def sections(ref: np.ndarray, got: np.ndarray) -> bool:
    ok = True
    for score in score_all(ref, got, PLANES):
        ok &= score.passed
        print(f"section {score.plane.name:20s} {score.iou:.3f} {'PASS' if score.passed else 'FAIL'}")
    return ok


def _boxed(tris: np.ndarray, ids: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """What of a mesh lies in a box, its faces cut at the box's sides, and the shell each face belongs to."""
    t = np.concatenate([tris, np.repeat(ids[:, None, None], 3, axis=1).astype(float)], axis=2)
    for axis in range(3):
        for at, above in ((lo[axis], True), (hi[axis], False)):
            t = source.cut(t, axis, float(at), above)
    return t[..., :3], np.rint(t[:, 0, 3]).astype(np.int64)


def regions(ref: np.ndarray, comp: np.ndarray, got: np.ndarray, asked: list[str]) -> bool:
    """Each region's three close cameras, and how well each of its bigger shells fills the model's place."""
    counts, table, ok = np.bincount(comp), {e["id"]: e for e in source.entries()}, True
    own = {e["id"]: p[..., :3] for e, p in source.drawn() if isinstance(e["id"], int)}
    for name in asked:
        names, (z0, z1) = REGIONS[name]
        ids = [k for k, e in table.items() if e["name"] in names and e["box"][5] > z0 and e["box"][2] < z1]
        mine = ref[np.isin(comp, ids)]
        lo, hi = mine.min((0, 1)), mine.max((0, 1))
        lo[2], hi[2] = max(lo[2], z0), min(hi[2], z1)
        big = [k for k in ids if table[k]["name"] not in NOT_FILLED and np.ptp(np.reshape(table[k]["box"], (2, 3)), axis=0).max() >= PIECE_M and counts[k] <= PIECE_FACES]
        inside = [k for k in big if table[k]["box"][2] > lo[2] - NEAR_M and table[k]["box"][5] < hi[2] + NEAR_M]
        pieces = [{"id": k, "name": table[k]["name"], "region": name, "build": "MODEL", "lo": [SCALE * v for v in table[k]["box"][:3]], "hi": [SCALE * v for v in table[k]["box"][3:]], "ref_tris": int(counts[k])} for k in inside]
        cameras = [{"name": n, "az": az, "el": el, "centre": (0.5 * SCALE * (lo + hi)).tolist(), "view_m": float(1.05 * SCALE * (hi - lo).max()), "pass_max": CAMERA_MAX} for n, az, el in CAMERAS]
        spec = {"pieces": pieces, "harness": {"regions": {name: {"cameras": cameras, "piece_regions": [name], "strict_min": STRICT_MIN}}}}
        near, near_ids = _boxed(ref, comp, lo - NEAR_M, hi + NEAR_M)
        drawn = _boxed(got, np.zeros(len(got)), lo - NEAR_M, hi + NEAR_M)[0]
        ok &= hull_score.score_regions(spec, SCALE * near, near_ids, SCALE * drawn, set(inside), {k: SCALE * own[k] for k in inside}, np.array([], dtype=comp.dtype), [name], OUT)[0]
    return ok


def main(asked: list[str]) -> int:
    ref, comp = source.reference()
    kept = np.isin(comp, [e["id"] for e in source.entries()])
    ref, comp = ref[kept], comp[kept]
    got, ok = built(), True
    for what in asked:
        name, _, some = what.partition(":")
        ok &= regions(ref, comp, got, some.split(",") if some else list(REGIONS)) if name == "regions" else {"shapes": shapes, "sections": sections}[name](ref, got)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:] or ["shapes", "sections", "regions"]))

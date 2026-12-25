"""Fidelity scores of the Narn G'Quan's build against its source model, on the generic harness (``hull_score.py``, ``compare.py``,
``sections.py``, ``hull_controls.py``). The reference is the model as published at the built length, less what the build leaves out on purpose (the halls' doubled
linings, which make the open halls count as solid, and two loose triangles); what the hull adds (the red caps, the halls' fittings, the lamps' panes) counts against it.

Run from the project root, one part at a time or several at once:

    .venv/bin/python3 -m tools.refview.narn_gquan_score shapes sections rays controls regions[:<name>,...]

``shapes`` gives the three silhouettes and the sizes, ``sections`` the cuts through each part (0.90 or more passes), ``rays`` whether the sky shows
through a face seen from behind (``narn_gquan_rays.py``), ``regions`` each damage
section's cameras, strict share and fill, ``controls`` the shapes that must fail. Exit code 0 when all asked for pass.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from tools.procgen.parts import narn_gquan_source as source
from tools.refview import compare, hull_controls, hull_score, narn_gquan_rays
from tools.refview.sections import SectionPlane, score_all

ROOT = Path(__file__).resolve().parents[2]
ASSET = ROOT / "assets" / "generated" / "narn_gquan"
LENGTH_M = 1200.0
OUT: Path | None = None  # where each camera's pictures go, when set
PIECE_M = (8.0, 60000.0)  # the pieces scored for fill: this long at least, and of this area (m2) at most: the hull's own shell takes hours
PUSH_M = 6.0  # how far the one-hull control moves its part off: the shells pass through each other deeper than the usual 2 m
NEAR_M = 40.0  # a region is scored with what stands this near it
REGIONS = {"bow": ("bow",), "magazine": ("magazine",), "prow": ("prow_r", "prow_l"), "core": ("core",), "bridge": ("bridge",), "arm": ("arm_r", "arm_l"),
           "reactor": ("reactor",), "quarter": ("quarter_r", "quarter_l"), "engines": ("engine_top", "engine_r", "engine_l")}  # fmt: skip
CAMERAS = (("quarter", 145.0, 28.0), ("under", 205.0, -30.0), ("astern", 25.0, 22.0))
CAMERA_MAX, STRICT_MIN = 0.05, 0.95
BOX_LIKE = ("block", "cell", "clamp", "double", "lamp_slat", "sill", "stray", "box", "panel", "deck", "hall", "fin", "band", "post")
# Each cut: the part, its axis (0 x, 1 y, 2 z), where, and the window round the part in the plane.
PLANES = (
    SectionPlane("prongs z 200", 2, 200.0, (-150.0, 150.0, -60.0, 60.0)), SectionPlane("bow tubes and halls z 160", 2, 160.0, (-75.0, 75.0, -32.0, 32.0)),
    SectionPlane("halls z 240", 2, 240.0, (-75.0, 75.0, -32.0, 32.0)), SectionPlane("dome z 400", 2, 400.0, (-220.0, 220.0, -60.0, 60.0)),
    SectionPlane("core z 560", 2, 560.0, (-230.0, 230.0, -90.0, 90.0)), SectionPlane("arms z 600", 2, 600.0, (-380.0, 380.0, -90.0, 90.0)),
    SectionPlane("wingtip pod z 660", 2, 660.0, (320.0, 385.0, -30.0, 30.0)), SectionPlane("stern trench z 740", 2, 740.0, (-240.0, 240.0, -60.0, 60.0)),
    SectionPlane("pod barrels z 610", 2, 610.0, (330.0, 378.0, -30.0, 20.0)), SectionPlane("tails z 1150", 2, 1150.0, (-160.0, 160.0, -30.0, 30.0)),
    SectionPlane("engines z 900", 2, 900.0, (-110.0, 110.0, -75.0, 75.0)), SectionPlane("nozzles z 1030", 2, 1030.0, (-80.0, 80.0, -65.0, 65.0)),
    SectionPlane("middle line x 0", 0, 0.5, (0.0, 1200.0, -90.0, 90.0)), SectionPlane("bow tube x 52", 0, 52.6, (100.0, 420.0, -40.0, 40.0)),
    SectionPlane("arm x 200", 0, 200.0, (380.0, 900.0, -90.0, 90.0)), SectionPlane("wing x 280", 0, 280.0, (500.0, 1100.0, -40.0, 40.0)),
)  # fmt: skip


def built() -> np.ndarray:
    """The asset's drawn triangles in the authored frame, with the halls' own layer."""
    mesh, manifest = compare.load_asset_mesh(ASSET), compare.read_asset_manifest(ASSET)
    inner = manifest["mesh"].get("interior_file")
    return np.concatenate([mesh, compare.mesh_from_file(ASSET / inner, np.asarray(manifest["centroid_offset"], dtype=np.float64))]) if inner else mesh


def shapes(ref: np.ndarray, got: np.ndarray) -> bool:
    found = compare.compare_shapes(ref, got, LENGTH_M)
    views = {name: view.iou for name, view in found.views.items()}
    wrong = compare.judge(views, found.ratios)
    print("silhouettes", {k: round(v, 4) for k, v in views.items()}, "sizes against the model", {k: round(v, 4) for k, v in found.ratios.items()}, wrong or "PASS")
    box = compare.compare_shapes(ref, hull_controls.solid_box(ref.min((0, 1)), ref.max((0, 1))), LENGTH_M)
    print("   control, a solid box:", {k: round(v.iou, 3) for k, v in box.views.items()})
    return not wrong


def sections(ref: np.ndarray, got: np.ndarray) -> bool:
    ok = True
    for score in score_all(ref, got, PLANES):
        ok &= score.passed
        print(f"section {score.plane.name:28s} {score.iou:.3f} {'PASS' if score.passed else 'FAIL'}")
    return ok


def spec(ref: np.ndarray, comp: np.ndarray) -> dict:
    """The harness's spec: every shell as a piece of its damage section, and cameras that fill the frame with each section."""
    counts = np.bincount(comp)
    pieces = [{"id": e["id"], "name": e["name"], "region": e["section"], "build": "MODEL", "lo": e["box"][:3], "hi": e["box"][3:], "ref_tris": int(counts[e["id"]])} for e in source.entries()]
    regions = {}
    for name, parts in REGIONS.items():
        mine = ref[np.isin(comp, [p["id"] for p in pieces if p["region"] in parts])]
        lo, hi = mine.min((0, 1)), mine.max((0, 1))
        cameras = [{"name": n, "az": az, "el": el, "centre": (0.5 * (lo + hi)).tolist(), "view_m": float(1.05 * (hi - lo).max()), "pass_max": CAMERA_MAX} for n, az, el in CAMERAS]
        regions[name] = {"cameras": cameras, "piece_regions": list(parts), "strict_min": STRICT_MIN}
    return {"pieces": pieces, "harness": {"regions": regions}}


def own(ref: np.ndarray) -> dict[int, np.ndarray]:
    """Each bigger shell as the hull draws it (the hull's own shell, cut in five, put together again)."""
    out: dict[int, list[np.ndarray]] = {}
    for entry, soup in source.drawn():
        out.setdefault(entry["id"], []).append(soup[..., :3])
    whole = {k: np.concatenate(v) for k, v in out.items()}
    return {k: v for k, v in whole.items() if np.ptp(v.reshape(-1, 3), axis=0).max() >= PIECE_M[0] and 0.5 * np.linalg.norm(np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]), axis=1).sum() <= PIECE_M[1]}


def boxed(tris: np.ndarray, ids: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """What of a mesh lies in a box, its faces cut at the box's sides, and the piece each face belongs to."""
    t = np.concatenate([tris, np.repeat(ids[:, None, None], 3, axis=1).astype(float)], axis=2)
    for axis in range(3):
        for at, above in ((lo[axis], True), (hi[axis], False)):
            t = source.cut(t, axis, float(at), above)
    return t[..., :3], np.rint(t[:, 0, 3]).astype(np.int64)


def controls(ref: np.ndarray, comp: np.ndarray, asked: dict) -> bool:
    """For the largest shell of each kind, a box, a stack of boxes and a slab in its place; then a green panel moved off the ship."""
    ok, best = True, {}
    for p in asked["pieces"]:
        if p["ref_tris"] > best.get(p["name"], {"ref_tris": 0})["ref_tris"]:
            best[p["name"]] = p
    for name, p in sorted(best.items()):
        lo, hi = np.asarray(p["lo"]), np.asarray(p["hi"])
        near, mine = np.all(ref.max(1) >= lo - 0.02, axis=1) & np.all(ref.min(1) <= hi + 0.02, axis=1), comp == p["id"]
        scores = hull_controls.fill_controls(ref[mine], lo, hi, ref[near & ~mine])
        good, counted = all(s.ok for s in scores), name not in BOX_LIKE
        ok &= good or not counted
        print(f"{name}{'' if counted else ' (close to a box or a plate: shown, not counted)'}\n{hull_controls.report(scores)}")
    panel = next(p for p in asked["pieces"] if p["name"] == "panel")["id"]
    ship = [(e["id"], p[..., :3]) for e, p in source.drawn()]
    scores = hull_controls.floating_control(np.concatenate([p for k, p in ship if k != panel]), next(p for k, p in ship if k == panel), offset_m=PUSH_M)
    print("one hull, a green panel moved off\n" + hull_controls.report(scores))
    return ok and all(s.ok for s in scores)


def main(asked: list[str]) -> int:
    ref, comp = source.reference()
    kept = np.isin(comp, [e["id"] for e in source.entries()])
    ref, comp = ref[kept], comp[kept]
    ok = True
    for what in asked:
        name, _, some = what.partition(":")
        if name == "controls":
            ok &= controls(ref, comp, spec(ref, comp))
        elif name == "regions":
            mine = own(ref)
            asked_of, got = spec(ref, comp), built()
            for region in some.split(",") if some else REGIONS:
                box = ref[np.isin(comp, [p["id"] for p in asked_of["pieces"] if p["region"] in REGIONS[region]])]
                lo, hi = box.min((0, 1)) - NEAR_M, box.max((0, 1)) + NEAR_M
                near, ids = boxed(ref, comp, lo, hi)
                ok &= hull_score.score_regions(asked_of, near, ids, boxed(got, np.zeros(len(got)), lo, hi)[0], set(mine), mine, np.array([], dtype=comp.dtype), [region], OUT)[0]
        elif name == "rays":
            ok &= narn_gquan_rays.check(built())
        else:
            ok &= {"shapes": shapes, "sections": sections}[name](ref, built())
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:] or ["shapes", "sections", "rays", "controls", "regions"]))

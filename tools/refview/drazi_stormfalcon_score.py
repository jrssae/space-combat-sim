"""Fidelity scores of the Drazi Stormfalcon's build against its source model, on the generic harness (``hull_score.py``, ``compare.py``,
``sections.py``, ``hull_controls.py``). The reference is the model as published at the built length; the bay cut into the bow, which the model
does not have, counts against the build.

Run from the project root, one part at a time or several at once:

    .venv/bin/python3 -m tools.refview.drazi_stormfalcon_score shapes sections regions[:<name>,...]

``shapes`` gives the three silhouettes and the sizes, ``sections`` the cuts through each part (0.90 or more passes), ``regions`` each part's
cameras, strict share and fill. Exit code 0 when all asked for pass.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from tools.procgen.parts import drazi_stormfalcon_source as source
from tools.refview import compare, hull_controls, hull_score
from tools.refview.sections import SectionPlane, score_all

ASSET = Path(__file__).resolve().parents[2] / "assets" / "generated" / "drazi_stormfalcon"
LENGTH_M = 820.0
OUT: Path | None = None  # where each camera's pictures go, when set
PIECE_M = (8.0, 12000.0)  # the shells scored for fill: this long at least, and of this area (m2) at most; the cameras, the sections and the strict share hold the rest
REGIONS = {
    "bow": ("fore_hull", "blister", "blister_barrel"), "spine": ("spine_barrel", "spine_fin", "spine_plate", "spine_ring"),
    "waist": ("waist_frame", "waist_fitting", "well", "well_fitting", "conduit", "conduit_fitting"), "ball": ("keel_root", "keel", "ball", "ball_barrel", "ball_fitting"),
    "bulb": ("after_hull", "cage", "bulb_blister"), "wing": ("wing_inner", "wing_outer"), "gun_pod": ("gun_pod", "pod_barrel", "pod_ring", "pod_slat", "pod_fitting", "outlet"),
    "outer_pod": ("outer_pod", "outer_fin", "collar", "collar_disc"),
}  # fmt: skip
CAMERAS = (("quarter", 145.0, 28.0), ("under", 205.0, -30.0), ("astern", 25.0, 22.0))
CAMERA_MAX, STRICT_MIN = 0.05, 0.95
# Each cut: the part, its axis (0 x, 1 y, 2 z), where, and the window round the part in the plane.
PLANES = (
    SectionPlane("bow and its bay z 180", 2, 180.0, (-110.0, 110.0, -100.0, 110.0)), SectionPlane("body z 320", 2, 320.0, (-110.0, 110.0, -100.0, 110.0)),
    SectionPlane("ribbed band z 400", 2, 400.0, (-110.0, 110.0, -100.0, 110.0)), SectionPlane("waist and ball z 470", 2, 470.0, (-110.0, 110.0, -100.0, 110.0)),
    SectionPlane("well z 530", 2, 530.0, (-110.0, 110.0, -100.0, 110.0)), SectionPlane("caged bulb z 700", 2, 700.0, (-110.0, 110.0, -100.0, 110.0)),
    SectionPlane("spine barrel z 220", 2, 220.0, (-20.0, 20.0, 70.0, 110.0)), SectionPlane("gun pod z 480", 2, 480.0, (112.0, 145.0, 10.0, 70.0), outline=True),
    SectionPlane("outer pod z 700", 2, 700.0, (200.0, 360.0, -100.0, 110.0)), SectionPlane("middle line x 0", 0, 0.5, (0.0, 820.0, -100.0, 110.0)),
    SectionPlane("wing x 100", 0, 100.0, (380.0, 820.0, -60.0, 80.0)), SectionPlane("wing x 220", 0, 220.0, (380.0, 820.0, -60.0, 80.0)),
)  # fmt: skip


def built() -> np.ndarray:
    """The asset's drawn triangles in the authored frame, with the bay's own layer."""
    mesh, manifest = compare.load_asset_mesh(ASSET), compare.read_asset_manifest(ASSET)
    return np.concatenate([mesh, compare.mesh_from_file(ASSET / manifest["mesh"]["interior_file"], np.asarray(manifest["centroid_offset"], dtype=np.float64))])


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
    """The harness's spec: every shell of the table as a piece of its region, and cameras that fill the frame with each region."""
    counts, region_of = np.bincount(comp), {part: name for name, parts in REGIONS.items() for part in parts}
    pieces = [{"id": e["id"], "name": e["part"], "region": region_of[e["part"]], "build": "MODEL", "lo": e["box"][:3], "hi": e["box"][3:], "ref_tris": int(counts[e["id"]])}
              for e in source.table()["shells"]]  # fmt: skip
    regions = {}
    for name in REGIONS:
        mine = ref[np.isin(comp, [p["id"] for p in pieces if p["region"] == name])]
        lo, hi = mine.min((0, 1)), mine.max((0, 1))
        cameras = [{"name": n, "az": az, "el": el, "centre": (0.5 * (lo + hi)).tolist(), "view_m": float(1.05 * (hi - lo).max()), "pass_max": CAMERA_MAX} for n, az, el in CAMERAS]
        regions[name] = {"cameras": cameras, "piece_regions": [name], "strict_min": STRICT_MIN}
    return {"pieces": pieces, "harness": {"regions": regions}}


def own() -> dict[int, np.ndarray]:
    """Each bigger shell as the hull draws it."""
    area = lambda v: 0.5 * np.linalg.norm(np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]), axis=1).sum()  # noqa: E731
    return {e["id"]: s for e, s in source.flat_shells() if np.ptp(s.reshape(-1, 3), axis=0).max() >= PIECE_M[0] and area(s) <= PIECE_M[1]}


def main(asked: list[str]) -> int:
    ref, comp = source.reference()
    ok, got = True, built()
    for what in asked:
        name, _, some = what.partition(":")
        if name != "regions":
            ok &= {"shapes": shapes, "sections": sections}[name](ref, got)
            continue
        mine, whole = own(), spec(ref, comp)
        # Against the whole ship: a box round the region would open the shells, and their ends, closed inside the hull, would count as wrong.
        ok &= hull_score.score_regions(whole, ref, comp, got, set(mine), mine, np.array([], dtype=comp.dtype), some.split(",") if some else None, OUT)[0]
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:] or ["shapes", "sections", "regions"]))

"""Fidelity scores of a Drazi cruiser's build, the Sunhawk's or the Warbird's, against its source model, on the generic harness
(``hull_score.py``, ``compare.py``, ``sections.py``). The reference is the model as published, at the built length; for the sections its
shells' open ends are closed first (nothing thinned or moved), since a cut through an open shell cannot be filled.

Run from the project root, one part at a time or several at once:

    .venv/bin/python3 -m tools.refview.drazi_hawk_score drazi_warbird shapes sections regions[:<name>,...]

``shapes`` gives the three silhouettes and the sizes, ``sections`` the cuts through each part (0.90 or more passes), ``regions`` each part's
cameras, strict share and fill. Exit code 0 when all asked for pass.
"""

from __future__ import annotations

import importlib
import sys

import numpy as np

from tools.procgen.core import shell_close
from tools.procgen.core.context import REPO_ROOT
from tools.procgen.parts.drazi_hawk_hull import PLAN_M
from tools.procgen.parts.drazi_hawk_source import HawkSource
from tools.refview import compare, hull_controls, hull_score
from tools.refview.drazi_stormfalcon_score import CAMERA_MAX, CAMERAS, STRICT_MIN
from tools.refview.sections import SectionPlane, score_all

PIECE_M2 = 700.0  # a shell bigger than this is not scored for fill: the cameras, the sections and the strict share hold it
REGIONS = {"nose": ("nose",), "body": ("fuselage", "canopy"), "waist": ("racks", "waist_fins"), "stern": ("bulb", "claws"), "pods": ("pod_low", "pod_r"),
           "wing": ("wing_r",), "gun_pod": ("gun_pod_r",)}  # fmt: skip
# Each cut on a ship of 197 m: the part, its axis (0 x, 1 y, 2 z), where, and the window round the part in the plane.
PLANES = (
    ("nose z 24", 2, 24.0, (-15.0, 15.0, -6.0, 23.0)), ("canopy z 40", 2, 40.0, (-15.0, 15.0, -8.0, 24.0)), ("body z 60", 2, 60.0, (-15.0, 15.0, -8.0, 24.0)),
    ("racks z 70", 2, 70.0, (-15.0, 15.0, -8.0, 24.0)), ("waist bars z 108", 2, 108.0, (-15.0, 15.0, -8.0, 24.0)), ("after body z 130", 2, 130.0, (-16.0, 16.0, -8.0, 25.0)),
    ("stern z 150", 2, 150.0, (-15.0, 15.0, -7.0, 23.0)), ("stern z 180", 2, 180.0, (-15.0, 15.0, -7.0, 23.0)),
    ("side pod z 80", 2, 80.0, (25.0, 39.0, 11.0, 23.0)), ("low pod z 80", 2, 80.0, (-7.0, 7.0, -24.0, -12.0)), ("gun pod z 80", 2, 80.0, (42.0, 56.0, -3.0, 19.0)),
    ("middle line x 0", 0, 0.05, (0.0, 197.0, -24.0, 24.0)), ("wing x 20", 0, 20.0, (60.0, 150.0, 0.0, 22.0)),
)  # fmt: skip


def shapes(ref: np.ndarray, got: np.ndarray, length: float) -> bool:
    found = compare.compare_shapes(ref, got, length)
    views = {name: view.iou for name, view in found.views.items()}
    wrong = compare.judge(views, found.ratios)
    print("silhouettes", {k: round(v, 4) for k, v in views.items()}, "sizes against the model", {k: round(v, 4) for k, v in found.ratios.items()}, wrong or "PASS")
    box = compare.compare_shapes(ref, hull_controls.solid_box(ref.min((0, 1)), ref.max((0, 1))), length)
    print("   control, a solid box:", {k: round(v.iou, 3) for k, v in box.views.items()})
    return not wrong


def sections(ref: np.ndarray, got: np.ndarray, length: float) -> bool:
    unit = length / PLAN_M
    planes = tuple(SectionPlane(name, axis, at * unit, tuple(v * unit for v in window)) for name, axis, at, window in PLANES)
    scores = score_all(ref, got, planes)
    for score in scores:
        print(f"section {score.plane.name:20s} {score.iou:.3f} {'PASS' if score.passed else 'FAIL'}")
    return all(score.passed for score in scores)


def closed(ref: np.ndarray, comp: np.ndarray) -> np.ndarray:
    """The model with every shell of its own closed; a loose sliver stays as it is."""
    shells = [ref[comp == k] for k in np.unique(comp)]
    return np.concatenate([shell_close.closed(shell) if len(shell) > 2 else shell for shell in shells])


def spec(source: HawkSource, ref: np.ndarray, comp: np.ndarray) -> dict:
    """The harness's spec: every shell of the table as a piece of its region, and cameras that fill the frame with each region."""
    counts, region_of = np.bincount(comp), {part: name for name, parts in REGIONS.items() for part in parts}
    pieces = [{"id": e["id"], "name": e["part"], "region": region_of[e["part"]], "build": "MODEL", "lo": e["box"][:3], "hi": e["box"][3:], "ref_tris": int(counts[e["id"]])}
              for e in source.table()["shells"] if e["faces"] > 2]  # fmt: skip
    regions = {}
    for name in REGIONS:
        mine = ref[np.isin(comp, [p["id"] for p in pieces if p["region"] == name])]
        lo, hi = mine.min((0, 1)), mine.max((0, 1))
        cameras = [{"name": n, "az": az, "el": el, "centre": (0.5 * (lo + hi)).tolist(), "view_m": float(1.05 * (hi - lo).max()), "pass_max": CAMERA_MAX} for n, az, el in CAMERAS]
        regions[name] = {"cameras": cameras, "piece_regions": [name], "strict_min": STRICT_MIN}
    return {"pieces": pieces, "harness": {"regions": regions}}


def own(source: HawkSource, unit: float) -> dict[int, np.ndarray]:
    """Each shell as the hull draws it, but the biggest and those shorter than a meter or two."""
    drawn, out = {part: list(shells) for part, shells in source.shells().items()}, {}
    for entry in [e for e in source.table()["shells"] if e["faces"] > 2]:
        shell = drawn[entry["part"]].pop(0)[..., :3]
        area = 0.5 * np.linalg.norm(np.cross(shell[:, 1] - shell[:, 0], shell[:, 2] - shell[:, 0]), axis=1).sum()
        if np.ptp(shell.reshape(-1, 3), axis=0).max() >= 2.0 * unit and area <= PIECE_M2 * unit**2:
            out[entry["id"]] = shell
    return out


def main(asked: list[str]) -> int:
    asset = asked[0]
    source = importlib.import_module(f"tools.procgen.parts.{asset}_source").SOURCE
    ref, comp = source.reference()
    got, length = compare.load_asset_mesh(REPO_ROOT / "assets" / "generated" / asset), float(source.table()["length_m"])
    ok = True
    for what in asked[1:] or ["shapes", "sections", "regions"]:
        name, _, some = what.partition(":")
        if name == "regions":
            mine = own(source, length / PLAN_M)
            ok &= hull_score.score_regions(spec(source, ref, comp), ref, comp, got, set(mine), mine, np.array([], dtype=comp.dtype), some.split(",") if some else None)[0]
        else:
            ok &= shapes(ref, got, length) if name == "shapes" else sections(closed(ref, comp), got, length)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

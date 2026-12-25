"""Self-score of a Warlock build against its reference model, on the generic harness (docs/howto-capital-ship.md, section 7). The
build is the generated hull with every turret standing at rest on its seat; the reference is the source model at 1 992 m in the
ship's frame, turrets and all.

    .venv/bin/python -m tools.refview.ea_warlock_score --out <folder> [--root assets/generated]

What it reports, failures included (``score.json``, and a picture of every section and camera):

* the 90 % rule: top, side and front outline IoU, and length, width and height;
* sections: the hull cut across at every station where its shape changes, and along its middle plane;
* depth cameras, one or two a region: the share of pixels where the build lacks or stands extra by more than ``TOL_M``;
* gates: flicker between the drawn parts, the walls the render sections' cuts hang in the open, turrets off their seats or two on
  one, mounts on a painted mark, and light painted on the engines.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from tools.procgen.parts import ea_warlock_hull as hull
from tools.procgen.parts import ea_warlock_source as source
from tools.refview import compare, hull_gates, sections
from tools.refview.hull_score import depth_score, render

TOL_M = 1.5
_BODY, _WIDE = (-110.0, 110.0, -175.0, 175.0), (-290.0, 290.0, -175.0, 175.0)
PLANES = (
    sections.SectionPlane("cannons_z150", 2, 150.0, (-60.0, 60.0, -100.0, 60.0)),
    sections.SectionPlane("bow_z400", 2, 400.0, (-150.0, 150.0, -110.0, 110.0)),
    sections.SectionPlane("bridge_z520", 2, 520.0, _BODY),
    sections.SectionPlane("fore_z700", 2, 700.0, _BODY),
    sections.SectionPlane("fore_z850", 2, 850.0, _BODY),
    sections.SectionPlane("pods_z1040", 2, 1040.0, _WIDE),
    sections.SectionPlane("core_z1150", 2, 1150.0, _BODY),
    sections.SectionPlane("fins_z1330", 2, 1330.0, (-190.0, 190.0, -175.0, 175.0)),
    sections.SectionPlane("neck_z1540", 2, 1540.0, (-90.0, 90.0, -80.0, 90.0)),
    sections.SectionPlane("block_z1740", 2, 1740.0, (-140.0, 140.0, -135.0, 145.0)),
    sections.SectionPlane("bells_z1900", 2, 1900.0, (-100.0, 100.0, -120.0, 130.0)),
    sections.SectionPlane("middle_x0", 0, 0.5, (0.0, 1992.0, -180.0, 180.0)),
)
CAMERAS = (
    dict(name="bow", az=205.0, el=15.0, centre=(0.0, -10.0, 300.0), view_m=560.0),
    dict(name="roof", az=0.0, el=90.0, centre=(0.0, 0.0, 850.0), view_m=760.0),
    dict(name="flank", az=90.0, el=5.0, centre=(0.0, -10.0, 780.0), view_m=560.0),
    dict(name="pod", az=215.0, el=10.0, centre=(185.0, -65.0, 1030.0), view_m=260.0),
    dict(name="belly", az=0.0, el=-90.0, centre=(0.0, 0.0, 900.0), view_m=760.0),
    dict(name="fins", az=140.0, el=35.0, centre=(0.0, 30.0, 1330.0), view_m=520.0),
    dict(name="neck", az=90.0, el=20.0, centre=(0.0, 20.0, 1540.0), view_m=300.0),
    dict(name="engines", az=20.0, el=15.0, centre=(0.0, 5.0, 1830.0), view_m=420.0),
    dict(name="bells", az=0.0, el=0.0, centre=(0.0, 5.0, 1900.0), view_m=300.0),
)


def built(folder: Path) -> np.ndarray:
    """The generated hull with a turret of its kind and hand at rest on every seat."""
    from tools.procgen.parts import ea_warlock_guns as guns  # noqa: PLC0415
    from tools.procgen.styles.ea_warlock import turret_style  # noqa: PLC0415

    turrets = [mesh.vertices[mesh.faces] for _, mesh in guns.at_rest(turret_style())]
    return np.concatenate([compare.load_asset_mesh(folder), *turrets])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--root", type=Path, default=Path("assets/generated"))
    args = parser.parse_args()
    from PIL import Image  # noqa: PLC0415

    from tools.procgen.assets import ea_warlock as asset  # noqa: PLC0415
    from tools.refview.raster import rasterize  # noqa: PLC0415

    args.out.mkdir(parents=True, exist_ok=True)
    folder = args.root / asset.ASSET_ID
    ref, build = source.reference(), built(folder)
    report: dict = {"asset": asset.ASSET_ID, "triangles": {"reference": len(ref), "build": len(build)}}

    shape = compare.compare_shapes(ref, build, hull.LENGTH_M)
    report["outline_iou"] = {name: round(view.iou, 4) for name, view in shape.views.items()}
    report["size_ratio"] = {name: round(r, 4) for name, r in shape.ratios.items()}
    print("outline", report["outline_iou"], "ratio", report["size_ratio"], flush=True)
    for name in shape.views:
        compare.write_overlay(args.out / f"outline_{name}.png", shape.views, name, f"ea_warlock {name}", ("model", "build"))

    rows = []
    for plane in PLANES:
        score = sections.section_score(ref, build, plane, 0.5)
        rows.append({"name": plane.name, "iou": round(score.iou, 3), "pass": bool(score.passed)})
        Image.fromarray(sections.overlay(score, 2)).save(args.out / f"section_{plane.name}.png")
        print(f"section {plane.name:14s} {score.iou:.3f} {'pass' if score.passed else 'FAIL'}", flush=True)
    report["sections"] = rows

    cams = []
    for cam in CAMERAS:
        a, da = render(rasterize, ref, cam)
        b, db = render(rasterize, build, cam)
        lack, extra, lm, em = depth_score(da, db, TOL_M)
        diff = np.stack([a, a, a], 2) // 2
        diff[lm] = [220, 40, 40]
        diff[em] = [40, 90, 230]
        Image.fromarray(np.concatenate([np.stack([a] * 3, 2), np.stack([b] * 3, 2), diff], 1).astype(np.uint8)).save(args.out / f"camera_{cam['name']}.png")
        cams.append({"name": cam["name"], "lack": round(lack, 3), "extra": round(extra, 3)})
        print(f"camera {cam['name']:11s} lack {lack:.3f} extra {extra:.3f}", flush=True)
    report["cameras"] = cams

    parts = [(m.name, m.part.mesh) for m in asset.modules()]
    hits = hull_gates.flicker_scan({"LOD0": parts})
    report["flicker"] = {level: len(found) for level, found in hits.items()}
    print("flicker:", report["flicker"], flush=True)
    whole = hull.surface().soup[..., :3]
    report["open_walls_m2"] = {str(z): round(area, 1) for z, area in hull_gates.open_walls(whole, asset.HULL_SLICE_Z).items()}
    print("walls in the open at the cuts (m2):", report["open_walls_m2"], flush=True)
    points = json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))
    report["mounts_off_seats"] = hull_gates.mounts_off_seats(points, ("turret", "interceptor"))
    report["doubled_seats"] = [list(pair) for pair in hull_gates.doubled_seats(points)]
    report["mounts_on_marks"] = [list(pair) for pair in hull_gates.mounts_on_marks(points)]
    report["painted_engine_light"] = hull_gates.painted_engine_light(folder, points)
    print("seats:", report["mounts_off_seats"], report["doubled_seats"], "on marks:", report["mounts_on_marks"], "engine light:", report["painted_engine_light"], flush=True)
    (args.out / "score.json").write_text(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

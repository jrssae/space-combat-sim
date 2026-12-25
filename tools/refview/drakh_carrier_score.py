"""Self-score of a Drakh carrier build against its reference model, on the generic harness (docs/howto-capital-ship.md,
section 7). The build is the generated asset, the reference the source model at 7 000 m in the ship's frame.

    .venv/bin/python -m tools.refview.drakh_carrier_score --out <folder> [--root assets/generated] [--asset drakh_carrier]

What it reports, failures included (``score.json``, and a picture of every section and camera):

* the 90 % rule: top, side and front outline IoU, and length, width and height;
* sections: the ship cut across at twelve stations from the horns to the hooks, and along its middle line and through an
  arm. The model's hull is flat facets and the build rounds them, as decided (Q264), so each section also says how much of
  the model's material the build keeps (``kept``) and how much it adds (``added``): rounding takes corners off and fills
  inside ones;
* depth cameras, a region each (the close-up comparison): the model, the build, and where the build lacks (red) or stands
  extra (blue) by more than ``TOL_M``. The belly's recesses and the beam's mouth are the build's own and show as lack there;
* one hull, bleed-through and flicker on the drawn parts.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from tools.refview import compare, drakh_carrier_measure, hull_gates, sections
from tools.refview.hull_score import depth_score, render

LENGTH_M = 7000.0
TOL_M = 25.0  # the rounding moves a facet's corner by more than this, its middle by less
PIXEL_M = 2.0
WIDE = (-1150.0, 1150.0, -580.0, 580.0)
STATIONS = (150.0, 400.0, 700.0, 1100.0, 1500.0, 1900.0, 2600.0, 3200.0, 3800.0, 4600.0, 5400.0, 6000.0, 6500.0, 6850.0)
PLANES = (
    *(sections.SectionPlane(f"z{int(z):04d}", 2, z, WIDE) for z in STATIONS),
    sections.SectionPlane("middle_line", 0, 0.0, (-60.0, 7060.0, -580.0, 580.0)),
    sections.SectionPlane("arm_x900", 0, 900.0, (3800.0, 7060.0, -580.0, 200.0)),
    sections.SectionPlane("deck_y100", 1, 100.0, (-1150.0, 1150.0, -60.0, 7060.0)),
)
CAMERAS = (
    dict(name="top", az=0.0, el=90.0, centre=(0.0, 0.0, 3500.0), view_m=7200.0),
    dict(name="under", az=0.0, el=-90.0, centre=(0.0, 0.0, 3500.0), view_m=7200.0),
    dict(name="side", az=90.0, el=0.0, centre=(0.0, 0.0, 3500.0), view_m=7200.0),
    dict(name="head", az=25.0, el=35.0, centre=(0.0, 150.0, 1000.0), view_m=2300.0),
    dict(name="snout", az=10.0, el=10.0, centre=(0.0, 150.0, 700.0), view_m=700.0),
    dict(name="fang", az=70.0, el=-15.0, centre=(0.0, -250.0, 1450.0), view_m=1700.0),
    dict(name="bow_pod", az=60.0, el=25.0, centre=(512.0, 440.0, 1850.0), view_m=700.0),
    dict(name="ribs", az=30.0, el=55.0, centre=(0.0, 250.0, 3160.0), view_m=1500.0),
    dict(name="belly", az=160.0, el=-55.0, centre=(0.0, -120.0, 3200.0), view_m=2900.0),
    dict(name="stern_pods", az=150.0, el=30.0, centre=(0.0, 250.0, 5950.0), view_m=1300.0),
    dict(name="arm", az=110.0, el=20.0, centre=(950.0, -250.0, 5600.0), view_m=3000.0),
    dict(name="hook", az=160.0, el=15.0, centre=(900.0, -420.0, 6650.0), view_m=1000.0),
)


def with_pods(root: Path, asset: str, hull: np.ndarray) -> np.ndarray:
    """The hull's triangles with every gun pod at rest on its mount: the pods are models of their own, which the mounts name."""
    from tools.procgen.parts import capital as cp  # noqa: PLC0415

    offset = np.asarray(compare.read_asset_manifest(root / asset)["centroid_offset"], dtype=float)
    out, models = [hull], {}
    for mount in json.loads((root / asset / "hardpoints.json").read_text(encoding="utf-8")).get("weapons", []):
        if "rig" not in mount:
            continue
        if mount["rig"] not in models:
            models[mount["rig"]] = compare.load_asset_mesh(root / mount["rig"])
        basis = cp.mount_basis(mount["rig_up"], mount["forward"])
        out.append(models[mount["rig"]] @ basis.T + (np.asarray(mount["position"], dtype=float) + offset))
    return np.concatenate(out)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--asset", default="drakh_carrier")
    parser.add_argument("--root", type=Path, default=Path("assets/generated"))
    parser.add_argument("--gates", action="store_true", help="the one-hull, bleed-through and flicker scans too (they draw the hull again)")
    args = parser.parse_args()
    from PIL import Image  # noqa: PLC0415
    from tools.refview.raster import rasterize  # noqa: PLC0415

    args.out.mkdir(parents=True, exist_ok=True)
    ref = drakh_carrier_measure.load()
    build = with_pods(args.root, args.asset, compare.load_asset_mesh(args.root / args.asset))
    report: dict = {"asset": args.asset, "triangles": len(build)}

    shape = compare.compare_shapes(ref, build, LENGTH_M)
    report["outline_iou"] = {name: round(view.iou, 4) for name, view in shape.views.items()}
    report["size_ratio"] = {name: round(r, 4) for name, r in shape.ratios.items()}
    report["box_m"] = [round(float(v), 1) for v in np.ptp(build.reshape(-1, 3), axis=0)]
    print("outline", report["outline_iou"], "ratio", report["size_ratio"], "box", report["box_m"], flush=True)

    rows = []
    for plane in PLANES:
        score = sections.section_score(ref, build, plane, PIXEL_M)
        model = max(int(score.reference.sum()), 1)
        rows.append({"name": plane.name, "iou": round(score.iou, 3), "pass": bool(score.passed),
                     "kept": round(float((score.reference & score.model).sum()) / model, 3),
                     "added": round(float((~score.reference & score.model).sum()) / model, 3)})
        Image.fromarray(sections.overlay(score, 1)).save(args.out / f"section_{plane.name}.png")
        print(f"section {plane.name:12s} {score.iou:.3f} {'pass' if score.passed else 'FAIL'}  kept {rows[-1]['kept']:.3f}, added {rows[-1]['added']:.3f}", flush=True)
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

    if args.gates:
        from tools.procgen.assets import drakh_carrier as asset  # noqa: PLC0415
        from tools.procgen.parts import capital as cp  # noqa: PLC0415

        from tools.procgen.parts import drakh_carrier_guns as guns  # noqa: PLC0415
        from tools.procgen.styles import drakh_carrier as look  # noqa: PLC0415

        parts = [(m.name, m.part.mesh) for m in cp.with_twins(asset.modules())] + guns.at_rest(look.pod_style())
        loose = hull_gates.one_hull([m.vertices[m.faces] for _, m in parts])
        report["one_hull"] = [{"gap_m": round(float(d), 3), "triangles": int(n)} for d, _, _, n in loose]
        print("one hull:", "one piece" if not loose else report["one_hull"], flush=True)
        body = [m.vertices[m.faces] for name, m in parts if name in ("bow", "belly", "stern", "arm_r", "arm_l")]
        found = hull_gates.bleed_scan(parts, [("body", np.concatenate(body))])
        report["bleed"] = [str(f) for f in found]
        print("bleed:", len(found), [str(f)[:160] for f in found[:6]], flush=True)
        hits = hull_gates.flicker_scan({"LOD0": parts})
        report["flicker"] = {level: len(found) for level, found in hits.items()}
        print("flicker:", report["flicker"], flush=True)
    (args.out / "score.json").write_text(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

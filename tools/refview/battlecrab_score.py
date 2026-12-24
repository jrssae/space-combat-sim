"""Self-score of a Shadow battlecrab build against its reference model, on the generic harness (docs/howto-capital-ship.md,
section 7). The build is the generated asset, the reference the source model at 1 000 m in the ship's frame.

    .venv/bin/python -m tools.refview.battlecrab_score --out <folder> [--asset shadow_battlecrab] [--controls]

What it reports, failures included (``score.json``, and a picture of every section and camera):

* the 90 % rule: top, side and front outline IoU, and length, span and height;
* sections: every limb cut half way along and again just short of its tip, and the body cut five ways. The model's limbs are
  eight-sided and end flat, and its body is two shells with a slit between them; the build's limbs are round with rounded
  tips and its body is one, as decided (Q223), so the tip and body sections are expected to differ and say by how much.
  A body section also says how much of the model's material the build holds (``kept``): the slits the build fills count
  against the IoU but not against this, so a real loss of body would still show;
* depth cameras: the share of pixels where the build lacks or stands extra by more than ``TOL_M``;
* one hull, bleed-through and flicker on the drawn parts;
* with ``--controls``: the reference against itself (must pass) and a solid box, a stack of boxes and a slab in the body's
  and a limb's place (must fail), and a limb moved off the hull (must be found floating).
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from tools.procgen.parts import shadow_battlecrab_limbs as limbs
from tools.refview import battlecrab_measure, compare, hull_controls, hull_gates, sections
from tools.refview.hull_score import depth_score, render, shell_iou

SPAN_M = 1000.0
TOL_M = 1.5
BODY_LO, BODY_HI = np.array([-175.0, 5.0, 255.0]), np.array([175.0, 115.0, 425.0])
BODY_PLANES = (
    sections.SectionPlane("body_z300", 2, 300.0, (-175.0, 175.0, 5.0, 115.0)),
    sections.SectionPlane("body_z320", 2, 320.0, (-175.0, 175.0, 5.0, 115.0)),
    sections.SectionPlane("body_z345", 2, 345.0, (-175.0, 175.0, 5.0, 115.0)),
    sections.SectionPlane("body_x0", 0, 0.0, (270.0, 370.0, 5.0, 115.0)),
    sections.SectionPlane("body_x60", 0, 60.0, (255.0, 425.0, 5.0, 115.0)),
)
CAMERAS = (
    dict(name="top", az=0.0, el=90.0, centre=(0.0, 0.0, 213.0), view_m=1010.0),
    dict(name="under", az=0.0, el=-90.0, centre=(0.0, 0.0, 213.0), view_m=1010.0),
    dict(name="front", az=0.0, el=0.0, centre=(0.0, 0.0, 213.0), view_m=1010.0),
    dict(name="side", az=90.0, el=0.0, centre=(0.0, 0.0, 213.0), view_m=460.0),
    dict(name="body_top", az=20.0, el=50.0, centre=(0.0, 60.0, 330.0), view_m=380.0),
    dict(name="body_under", az=160.0, el=-50.0, centre=(0.0, 40.0, 330.0), view_m=380.0),
)


def limb_planes() -> list[sections.SectionPlane]:
    """Two cuts a limb, across the axis it runs along most: half way along it, and two tip sizes short of its tip."""
    out = []
    for limb in limbs.limbs():
        for what, arc in (("mid", 0.5 * (limb.hand + limb.length)), ("tip", limb.length - 2.0 * float(limb.wide[-1]))):
            path, wide, _ = limb.path(np.array([arc - 1.0, arc, arc + 1.0]))
            at, way = path.points[1], path.tangent[1]
            axis = int(np.argmax(np.abs(way)))
            u, v = sections.PLANE_AXES[axis]
            half = max(3.0 * float(wide[1]) / abs(float(way[axis])), 6.0)
            out.append(sections.SectionPlane(f"{limb.name}_{what}", axis, float(at[axis]), (at[u] - half, at[u] + half, at[v] - half, at[v] + half)))
    return out


def built(folder: Path) -> np.ndarray:
    return compare.load_asset_mesh(folder)


def inside(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    mid = tris.mean(axis=1)
    return tris[np.all((mid >= lo) & (mid <= hi), axis=1)]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--asset", default="shadow_battlecrab")
    parser.add_argument("--root", type=Path, default=Path("assets/generated"))
    parser.add_argument("--controls", action="store_true")
    args = parser.parse_args()
    from PIL import Image  # noqa: PLC0415
    from tools.refview.raster import rasterize  # noqa: PLC0415

    args.out.mkdir(parents=True, exist_ok=True)
    ref, _ = battlecrab_measure.load()
    build = built(args.root / args.asset)
    span = float(np.ptp(build[:, :, 0]))
    build = build * (SPAN_M / round(span / 500.0) / 500.0)  # a bigger hull is scored at the standard size
    report: dict = {"asset": args.asset}

    if args.controls:
        rows = {}
        lo5, hi5 = None, None
        for name, lo, hi in (("body", BODY_LO, BODY_HI),):
            piece = inside(ref, lo, hi)
            rows[name] = [vars(s) for s in hull_controls.fill_controls(piece, lo, hi)]
            rows[name].append({"name": "build", "score": round(shell_iou(piece, inside(build, lo, hi), lo, hi), 3)})
            print(name, hull_controls.report(hull_controls.fill_controls(piece, lo, hi)), "build", rows[name][-1]["score"], flush=True)
        arm = limbs.limbs()[4]
        points = arm.at(np.linspace(arm.hand + 30.0, arm.length, 40))[0]
        lo5, hi5 = points.min(axis=0) - 20.0, points.max(axis=0) + 20.0
        piece = inside(ref, lo5, hi5)
        rows["limb_05"] = [vars(s) for s in hull_controls.fill_controls(piece, lo5, hi5)]
        rows["limb_05"].append({"name": "build", "score": round(shell_iou(piece, inside(build, lo5, hi5), lo5, hi5), 3)})
        print("limb_05", hull_controls.report(hull_controls.fill_controls(piece, lo5, hi5)), "build", rows["limb_05"][-1]["score"], flush=True)
        group = inside(build, lo5, hi5)
        rest = build[~np.isin(np.arange(len(build)), np.nonzero(np.all((build.mean(axis=1) >= lo5) & (build.mean(axis=1) <= hi5), axis=1))[0])]
        # The arm leaves the body along its own length, so it is moved further than a fitting would be.
        floats = hull_controls.floating_control(rest, group, offset_m=5.0)
        rows["floating"] = [vars(s) for s in floats]
        print("floating", hull_controls.report(floats), flush=True)
        (args.out / "controls.json").write_text(json.dumps(rows, indent=1, default=str))
        return 0

    shape = compare.compare_shapes(ref, build, SPAN_M)
    report["outline_iou"] = {name: round(view.iou, 4) for name, view in shape.views.items()}
    report["size_ratio"] = {name: round(r, 4) for name, r in shape.ratios.items()}
    print("outline", report["outline_iou"], "ratio", report["size_ratio"], flush=True)

    rows = []
    for plane in (*BODY_PLANES, *limb_planes()):
        score = sections.section_score(ref, build, plane, 0.25 if plane.name.startswith("limb") else 0.5)
        rows.append({"name": plane.name, "iou": round(score.iou, 3), "pass": bool(score.passed)})
        if plane.name.startswith("body"):
            # The share of the model's section the build holds, and what the build adds, as a share of the model's.
            rows[-1]["kept"] = round(float((score.reference & score.model).sum()) / max(int(score.reference.sum()), 1), 3)
            rows[-1]["added"] = round(float((~score.reference & score.model).sum()) / max(int(score.reference.sum()), 1), 3)
            rows[-1]["kept_pass"] = bool(rows[-1]["kept"] >= sections.PASS_IOU)
        Image.fromarray(sections.overlay(score, 4 if plane.name.startswith("limb") else 2)).save(args.out / f"section_{plane.name}.png")
        kept = f"  kept {rows[-1]['kept']:.3f} {'pass' if rows[-1]['kept_pass'] else 'FAIL'}, added {rows[-1]['added']:.3f}" if "kept" in rows[-1] else ""
        print(f"section {plane.name:14s} {score.iou:.3f} {'pass' if score.passed else 'FAIL'}{kept}", flush=True)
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

    from tools.procgen.assets import shadow_battlecrab as asset  # noqa: PLC0415
    from tools.procgen.parts import capital as cp  # noqa: PLC0415

    modules = cp.with_twins(asset.modules())
    parts = [(m.name, m.part.mesh) for m in modules]
    loose = hull_gates.one_hull([m.vertices[m.faces] for _, m in parts])
    report["one_hull"] = [{"gap_m": round(float(d), 3), "triangles": int(n)} for d, _, _, n in loose]
    print("one hull:", "one piece" if not loose else report["one_hull"], flush=True)
    body = [m.vertices[m.faces] for name, m in parts if not name.startswith("limb")]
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

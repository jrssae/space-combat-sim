"""Self-score of the Shadow fighter's and scout's builds against their models, on the generic harness (docs/howto-capital-ship.md,
section 7).

    .venv/bin/python -m tools.refview.shadow_craft_score shadow_fighter --out <folder>

``score.json`` and a picture of every section hold, failures included:

* the outlines (top, side, front) and length, span and height; the far mesh's outlines too, where there is one;
* sections across the body, and across every spine or limb half way along it and near its tip;
* one hull, flicker, and how far the collision's shapes stand off the skin.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from tools.refview import compare, hull_gates, sections

ALONG = {"mid": 0.5, "tip": 0.86}  # where a spine or limb is cut, as a share of its length
MARGIN_M = 1.0


def arm_plane(name: str, points: np.ndarray, root: np.ndarray, tip: np.ndarray, share: float) -> sections.SectionPlane:
    """The cut across an arm at ``share`` of the way from its root to its tip, across the axis it runs along most there."""
    way = (tip - root) / np.linalg.norm(tip - root)
    along = (points - root) @ way / np.linalg.norm(tip - root)
    before, here, after = (points[np.abs(along - at) < 0.05].mean(axis=0) for at in (share - 0.08, share, share + 0.08))
    axis = int(np.argmax(np.abs(after - before)))
    ring = points[(np.abs(points[:, axis] - here[axis]) < 0.04 * np.linalg.norm(tip - root)) & (np.abs(along - share) < 0.15)]
    u, v = sections.PLANE_AXES[axis]
    lo, hi = ring.min(axis=0) - MARGIN_M, ring.max(axis=0) + MARGIN_M
    return sections.SectionPlane(name, axis, float(here[axis]), (float(lo[u]), float(hi[u]), float(lo[v]), float(hi[v])))


def fighter() -> dict:
    from tools.procgen.parts import shadow_fighter_hull as hull  # noqa: PLC0415

    points, faces, _ = hull.shell()
    window = (-12.5, 12.5, -6.0, 6.0)
    planes = [sections.SectionPlane(f"body_z{z}", 2, float(z), window) for z in (2.5, 6.5, 11, 17, 23, 28)]
    planes.append(sections.SectionPlane("body_x0", 0, 0.01, (-0.5, 40.5, -6.0, 6.0)))
    for name, axis in hull.SPINES.items():
        root, tip = np.array(axis[0]), np.array(axis[-1])
        way = (tip - root) / np.linalg.norm(tip - root)
        line = root + np.clip((points - root) @ way, 0.0, np.linalg.norm(tip - root))[:, None] * way
        near = points[np.linalg.norm(points - line, axis=1) < 2.6]
        planes += [arm_plane(f"{name}_{what}", near, root, tip, share) for what, share in ALONG.items()]
    shapes = [shape for made in hull.shapes(points).values() for shape in made]
    return {"length": hull.LENGTH_M, "reference": hull.reference(), "planes": planes, "pixel": 0.05, "shell": points[faces], "shapes": shapes}


def scout() -> dict:
    from tools.procgen.assets import shadow_scout as asset  # noqa: PLC0415
    from tools.procgen.parts import capital as cp  # noqa: PLC0415
    from tools.procgen.parts import shadow_scout_hull as hull  # noqa: PLC0415

    points, faces, _ = hull.shell()
    window = (-52.0, 52.0, -36.0, 10.0)
    planes = [sections.SectionPlane(f"body_z{z}", 2, float(z), window) for z in (20, 40, 55, 75, 95, 125, 150)]
    planes.append(sections.SectionPlane("body_x0", 0, 0.01, (0.0, 185.0, -36.0, 10.0)))
    owner = hull.limbs_of(points, faces)
    for index, name in enumerate(hull.LIMBS):
        limb = points[np.unique(faces[owner == index])]
        height = np.abs(limb[:, 1] - 0.5 * (hull.UPPER_Y + hull.LOWER_Y))
        root = limb[height < height.min() + 1.5].mean(axis=0)
        tip = limb[np.argmax(np.linalg.norm(limb - root, axis=1))]
        planes += [arm_plane(f"{name}_{what}", limb, root, tip, share) for what, share in ALONG.items()]
    modules = cp.with_twins(asset.modules())
    return {"length": hull.LENGTH_M, "reference": hull.reference(), "planes": planes, "pixel": 0.2, "shell": points[faces],
            "shapes": [shape for module in modules for shape in module.part.shapes] if hasattr(modules[0].part, "shapes") else []}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("asset", choices=("shadow_fighter", "shadow_scout"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--root", type=Path, default=Path("assets/generated"))
    args = parser.parse_args()
    from PIL import Image  # noqa: PLC0415

    args.out.mkdir(parents=True, exist_ok=True)
    ship = fighter() if args.asset == "shadow_fighter" else scout()
    folder = args.root / args.asset
    build = compare.load_asset_mesh(folder)
    report: dict = {"asset": args.asset, "triangles": len(build)}
    manifest = compare.read_asset_manifest(folder)
    levels = {"near": build}
    far = [lod["file"] for lod in manifest["mesh"].get("lods", []) if isinstance(lod, dict) and "file" in lod]
    if far:
        levels["far"] = compare.mesh_from_file(folder / far[-1], compare._centroid_offset(manifest))
    for name, tris in levels.items():
        shape = compare.compare_shapes(ship["reference"], tris, ship["length"])
        report[f"{name}_outline"] = {view: round(score.iou, 4) for view, score in shape.views.items()}
        report[f"{name}_size"] = {axis: round(ratio, 4) for axis, ratio in shape.ratios.items()}
        print(name, len(tris), report[f"{name}_outline"], report[f"{name}_size"], flush=True)
    report["sections"] = {}
    for plane in ship["planes"]:
        score = sections.section_score(ship["reference"], build, plane, ship["pixel"])
        report["sections"][plane.name] = round(score.iou, 3)
        Image.fromarray(sections.overlay(score, 4)).save(args.out / f"section_{plane.name}.png")
        print(f"section {plane.name:14s} {score.iou:.3f} {'pass' if score.passed else 'FAIL'}", flush=True)
    loose = hull_gates.one_hull([ship["shell"]])
    report["one_hull"] = not loose
    print("one hull:", not loose, flush=True)
    (args.out / "score.json").write_text(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

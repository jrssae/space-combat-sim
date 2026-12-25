"""Score the built Nial against its source model: size, silhouettes, cross-sections, and faces that would flicker.

The built side is the drawn mesh itself (``minbari_nial.glb``); the model is read afresh from the file. The sections are cut across
the ship at the parts' own stations, then along it in the lone fin's plane and across the lone fin's paddle.

    .venv/bin/python3 -I tools/refview/minbari_nial_score.py [--asset DIR] [--out DIR]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.procgen.core.coplanar import flicker_hits  # noqa: E402
from tools.procgen.core.geometry import Material, Mesh  # noqa: E402
from tools.procgen.parts import minbari_nial_source as source  # noqa: E402
from tools.refview.compare import compare_shapes, load_asset_mesh, write_overlay  # noqa: E402
from tools.refview.sections import SectionPlane, overlay, score_all  # noqa: E402

BAR, SIZE_TOLERANCE = 0.90, 0.02
PIXEL_M = 0.01
GREY = Material("model", (0.5, 0.5, 0.5))
WHOLE = (-3.9, 3.9, -3.4, 4.0)
PLANES = (
    *(SectionPlane(f"{name} z {z}", 2, z, WHOLE) for name, z in (
        ("bow, petals and pods", 1.0), ("rail mouths", 1.8), ("paddles", 3.0), ("webs and tubes", 4.5), ("webs aft", 6.5), ("tubes swept in", 8.5),
        ("spindles", 10.8), ("prongs", 12.0), ("tail", 14.5))),
    SectionPlane("along the lone fin x 0", 0, 0.0, (-0.2, 16.2, -3.4, 4.0)),
    SectionPlane("beside the axis x 0.28", 0, 0.28, (-0.2, 16.2, -3.4, 4.0)),
    SectionPlane("lone paddle y 3.3", 1, 3.3, (-2.0, 2.0, -0.2, 6.2)),
    SectionPlane("lone web y 2.0", 1, 2.0, (-2.0, 2.0, -0.2, 16.2)),
)  # fmt: skip


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--asset", type=Path, default=ROOT / "assets" / "generated" / "minbari_nial")
    ap.add_argument("--out", type=Path, default=ROOT / "reports" / "refs" / "minbari_nial")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    model, built = source.reference()[0], load_asset_mesh(args.asset)
    shapes = compare_shapes(model, built, source.LENGTH_M)
    result: dict = {
        "size_m": {k: [round(shapes.model_dims[k], 3), round(shapes.asset_dims[k], 3)] for k in shapes.model_dims},
        "silhouettes": {k: round(v.iou, 4) for k, v in shapes.views.items()},
    }
    for view in shapes.views:
        write_overlay(args.out / f"silhouette_{view}.png", shapes.views, view, f"minbari_nial {view}")
    sections = score_all(model, built, PLANES, PIXEL_M)
    for k, s in enumerate(sections):
        Image.fromarray(overlay(s, 1)).save(args.out / f"section_{k:02d}.png")
    result["sections"] = {s.plane.name: round(s.iou, 4) for s in sections}
    parts = [(str(k), Mesh(t.reshape(-1, 3), np.arange(3 * len(t)).reshape(-1, 3), np.zeros(len(t), dtype=int), (GREY,))) for k, t in enumerate(source.split(built))]
    result["shells"] = len(parts)
    result["flicker"] = [[h.a, h.b, h.area, list(h.centre)] if hasattr(h, "centre") else str(h) for h in flicker_hits(parts, min_area_m2=0.01)]
    (args.out / "scores.json").write_text(json.dumps(result, indent=1) + "\n")
    print(json.dumps(result, indent=1))
    ok = all(abs(b / a - 1.0) <= SIZE_TOLERANCE for a, b in result["size_m"].values())
    ok = ok and min([*result["silhouettes"].values(), *result["sections"].values()]) >= BAR
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

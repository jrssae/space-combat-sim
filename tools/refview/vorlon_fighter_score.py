"""Score the built Vorlon fighter against its source model: size, silhouettes, cross-sections, and faces that would flicker.

The built side is the drawn mesh itself (``vorlon_fighter.glb``); the model is read afresh from the file. The sections are cut across
the ship at the parts' own stations, then along it on its middle planes and along a petal's.
The arms and the tendrils are open at their roots in the file, and a filled cut leaks out of an open shell, so the sections are cut from
the model with its holes closed and no other change (``sections``); the file's own faces are scored beside them (``sections_raw``).

    .venv/bin/python3 -I tools/refview/vorlon_fighter_score.py [--asset DIR] [--out DIR]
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
from tools.procgen.parts import vorlon_fighter_source as source  # noqa: E402
from tools.procgen.parts.minbari_nial_source import split  # noqa: E402
from tools.refview.compare import compare_shapes, load_asset_mesh, write_overlay  # noqa: E402
from tools.refview.sections import SectionPlane, overlay, score_all  # noqa: E402

BAR, SIZE_TOLERANCE = 0.90, 0.02
PIXEL_M = 0.02
GRAY = Material("model", (0.5, 0.5, 0.5))
NEAR, WHOLE = (-6.0, 6.0, -6.0, 6.0), (-13.5, 13.5, -13.5, 13.5)
PLANES = (
    *(SectionPlane(f"{name} z {z}", 2, z, window) for name, z, window in (
        ("tendrils", 4.0, NEAR), ("tendrils aft", 9.0, NEAR), ("body's mouth", 11.5, NEAR), ("lobes' bows", 16.0, NEAR), ("lobes", 20.0, NEAR),
        ("petals' tips", 24.0, WHOLE), ("petals", 27.0, WHOLE), ("petals aft", 30.0, WHOLE), ("arms", 32.5, WHOLE), ("petals' roots", 34.0, WHOLE), ("stern", 35.2, NEAR))),
    SectionPlane("along the middle x 0", 0, 0.0, (-0.2, 36.2, -6.0, 6.0)),
    SectionPlane("beside it x 0.8", 0, 0.8, (-0.2, 36.2, -6.0, 6.0)),
    SectionPlane("along a petal x 7", 0, 7.0, (20.0, 36.2, -13.5, 13.5)),
    SectionPlane("across the petals y 9", 1, 9.0, (-13.5, 13.5, 20.0, 36.2)),
)  # fmt: skip


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--asset", type=Path, default=ROOT / "assets" / "generated" / "vorlon_fighter")
    ap.add_argument("--out", type=Path, default=ROOT / "reports" / "refs" / "vorlon_fighter")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    model, built = source.reference()[0], load_asset_mesh(args.asset)
    shapes = compare_shapes(model, built, source.LENGTH_M)
    result: dict = {
        "size_m": {k: [round(shapes.model_dims[k], 3), round(shapes.asset_dims[k], 3)] for k in shapes.model_dims},
        "silhouettes": {k: round(v.iou, 4) for k, v in shapes.views.items()},
    }
    for view in shapes.views:
        write_overlay(args.out / f"silhouette_{view}.png", shapes.views, view, f"vorlon_fighter {view}")
    sections = score_all(np.concatenate(list(source.repaired().values())), built, PLANES, PIXEL_M)
    for k, s in enumerate(sections):
        Image.fromarray(overlay(s, 1)).save(args.out / f"section_{k:02d}.png")
    result["sections"] = {s.plane.name: round(s.iou, 4) for s in sections}
    result["sections_raw"] = {s.plane.name: round(s.iou, 4) for s in score_all(model, built, PLANES, PIXEL_M)}
    parts = [(str(k), Mesh(t.reshape(-1, 3), np.arange(3 * len(t)).reshape(-1, 3), np.zeros(len(t), dtype=int), (GRAY,))) for k, t in enumerate(split(built))]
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

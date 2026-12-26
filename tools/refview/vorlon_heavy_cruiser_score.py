"""Score the built Vorlon heavy cruiser against its source model: size, silhouettes and cross-sections.

The built side is the drawn mesh itself without the hall behind the side lobes' skin, which the model does not have; the model is read afresh
from its file. For the sections the holes in its teeth and struts are closed, as the build closes them: a section filled through an open block floods the
space between the claws.

    .venv/bin/python3 -I tools/refview/vorlon_heavy_cruiser_score.py [--asset DIR] [--out DIR]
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

from tools.procgen.core.glb import read_glb  # noqa: E402
from tools.procgen.core.manifest import read_manifest  # noqa: E402
from tools.procgen.parts import vorlon_heavy_cruiser_hull as hull  # noqa: E402
from tools.procgen.parts import vorlon_heavy_cruiser_source as source  # noqa: E402
from tools.procgen.parts.vorlon_fighter_source import closed  # noqa: E402
from tools.refview.compare import compare_shapes, write_overlay  # noqa: E402
from tools.refview.refview import shells  # noqa: E402
from tools.refview.sections import SectionPlane, overlay, score_all  # noqa: E402

BAR, SIZE_TOLERANCE = 0.90, 0.02
PIXEL_M = 0.5
ACROSS = (-240.0, 240.0, -190.0, 190.0)
PLANES = (
    *(SectionPlane(f"{name} z {z}", 2, z, ACROSS) for name, z in (
        ("claws", 150.0), ("claws, wide", 420.0), ("inner lobes", 690.0), ("arms", 800.0), ("claws' roots", 900.0), ("band and side lobes", 1010.0),
        ("side lobes' ends", 1110.0), ("bulb and pods", 1200.0), ("bulb", 1300.0), ("pylon's end", 1390.0), ("scoops", 1480.0))),
    SectionPlane("along the middle x 0", 0, 0.1, (560.0, 1540.0, -190.0, 190.0)),
    SectionPlane("along the side lobe y 0", 1, 0.1, (0.0, 1540.0, -240.0, 240.0)),
)  # fmt: skip


def built(folder: Path) -> np.ndarray:
    """The asset's hull as drawn, in the model's frame, without its halls and their covers."""
    manifest = read_manifest(folder)
    mesh = [p.positions.astype(float)[np.asarray(p.indices, dtype=np.int64).reshape(-1, 3)] for p in read_glb(folder / manifest["mesh"]["file"]).primitives]
    tris = np.concatenate(mesh) + np.asarray(manifest["centroid_offset"], dtype=float)
    middle = np.abs(tris.mean(axis=1) * [1.0, 0.0, 0.0]) + tris.mean(axis=1) * [0.0, 1.0, 1.0]  # to port as to starboard
    cover = hull.hall_cover()[..., :3].mean(axis=1)
    near = np.flatnonzero(np.all((middle > cover.min(axis=0) - 1.0) & (middle < cover.max(axis=0) + 1.0), axis=1))
    indoors = hull.in_hall(middle)
    indoors[near] |= np.linalg.norm(middle[near, None] - cover[None], axis=2).min(axis=1) < 0.05
    return tris[~indoors]


def filled(model: np.ndarray) -> np.ndarray:
    """The model with the holes in its plain blocks, the teeth and the struts, closed."""
    label = np.unique(shells(model), return_inverse=True)[1].reshape(-1)
    parts = [model[label == k] for k in range(int(label.max()) + 1)]
    return np.concatenate([closed(p) if len(p) <= max(source.TEETH.values()) else p for p in parts])


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--asset", type=Path, default=ROOT / "assets" / "generated" / "vorlon_heavy_cruiser")
    ap.add_argument("--out", type=Path, default=ROOT / "reports" / "refs" / "vorlon_heavy_cruiser")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    model, mine = source.reference(), built(args.asset)
    shapes = compare_shapes(model, mine, source.LENGTH_M)
    result: dict = {"size_m": {k: [round(shapes.model_dims[k], 2), round(shapes.asset_dims[k], 2)] for k in shapes.model_dims},
                    "silhouettes": {view: round(v.iou, 4) for view, v in shapes.views.items()}, "sections": {}}  # fmt: skip
    for view in shapes.views:
        write_overlay(args.out / f"silhouette_{view}.png", shapes.views, view, f"vorlon_heavy_cruiser {view}")
    for k, s in enumerate(score_all(filled(model), mine, PLANES, PIXEL_M)):
        Image.fromarray(overlay(s, 1)).save(args.out / f"section_{k:02d}.png")
        result["sections"][s.plane.name] = round(s.iou, 4)
    (args.out / "scores.json").write_text(json.dumps(result, indent=1) + "\n")
    print(json.dumps(result, indent=1))
    ok = all(abs(b / a - 1.0) <= SIZE_TOLERANCE for a, b in result["size_m"].values()) and min(result["silhouettes"].values()) >= BAR
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

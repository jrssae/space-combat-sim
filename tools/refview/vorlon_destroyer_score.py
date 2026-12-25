"""Score the built Vorlon transport against its source model: size, silhouettes and cross-sections, with its petals open and closed.

The built side is the drawn mesh itself, every piece of it, its petals turned and drawn in as the game turns them; the model is read
afresh from its files. Our open petals are wider at their free ends than the model's on purpose, so the open ship is scored twice: beside
the model with its petals widened by the same rule (the bar), and beside the bare model (told, not judged).

    .venv/bin/python3 -I tools/refview/vorlon_destroyer_score.py [--asset DIR] [--out DIR]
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
from tools.procgen.parts import vorlon_destroyer_source as source  # noqa: E402
from tools.procgen.parts.minbari_nial_source import split  # noqa: E402
from tools.refview.compare import compare_shapes, write_overlay  # noqa: E402
from tools.refview.sections import SectionPlane, overlay, score_all  # noqa: E402

BAR, SIZE_TOLERANCE = 0.90, 0.02
PIXEL_M = 0.05
NEAR, WHOLE = (-9.0, 9.0, -9.0, 9.0), (-34.0, 34.0, -34.0, 34.0)
BODY_PLANES = (
    *(SectionPlane(f"{name} z {z}", 2, z, NEAR) for name, z in (
        ("prongs", 8.0), ("prongs, core and pointed lobes", 20.0), ("main lobes' bows", 36.0), ("main lobes", 46.0), ("reliefs", 58.0), ("tube lobes", 70.0),
        ("head", 84.0), ("stern", 95.5))),
    SectionPlane("along the middle x 0", 0, 0.02, (-1.0, 101.0, -9.0, 9.0)),
    SectionPlane("beside it x 2.5", 0, 2.5, (-1.0, 101.0, -9.0, 9.0)),
)  # fmt: skip
PETAL_PLANES = {
    True: (
        *(SectionPlane(f"open petals z {z}", 2, z, WHOLE) for z in (64.0, 70.0, 80.0, 90.0)),
        SectionPlane("along the open petals x 0", 0, 0.02, (55.0, 101.0, -34.0, 34.0)),
    ),
    False: (
        *(SectionPlane(f"closed petals z {z}", 2, z, (-14.0, 14.0, -14.0, 14.0)) for z in (60.0, 70.0, 80.0, 90.0)),
        SectionPlane("along the closed petals x 0", 0, 0.02, (50.0, 101.0, -14.0, 14.0)),
    ),
}


def _tris(folder: Path, mesh: dict) -> np.ndarray:
    return np.concatenate([p.positions.astype(float)[np.asarray(p.indices, dtype=np.int64).reshape(-1, 3)] for p in read_glb(folder / mesh["file"]).primitives])


def built(folder: Path, is_open: bool) -> tuple[np.ndarray, np.ndarray]:
    """The asset's hull and its four petals in one pose, as drawn, in the model's frame."""
    manifest = read_manifest(folder)
    offset = np.asarray(manifest["centroid_offset"], dtype=float)
    petals = []
    for piece in manifest["pieces"].values():
        if "swing" not in piece:
            continue
        axis, turn = np.asarray(piece["axis"], dtype=float), np.radians(0.0 if is_open else piece["swing"]["closed_deg"])
        width = 1.0 if is_open else float(piece["swing"]["closed_width"])
        p = _tris(folder, piece["mesh"])
        p = p + np.multiply.outer(p @ axis, axis) * (width - 1.0)
        p = p * np.cos(turn) + np.cross(axis, p) * np.sin(turn) + np.multiply.outer(p @ axis, axis) * (1.0 - np.cos(turn))
        petals.append(p + np.asarray(piece["pivot"], dtype=float) + offset)
    return _tris(folder, manifest["mesh"]) + offset, np.concatenate(petals)


def leaves(petals: np.ndarray) -> np.ndarray:
    """Petals without their struts: a strut is open where it goes into the hull, and a filled cut leaks out of an open shell."""
    shells = sorted(split(petals), key=lambda t: -float(np.prod(np.ptp(t.reshape(-1, 3), axis=0) + 1.0)))
    return np.concatenate(shells[:4])


def around(tris: np.ndarray) -> np.ndarray:
    return np.concatenate([source.turned(tris, 90.0 * k) for k in range(4)])


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--asset", type=Path, default=ROOT / "assets" / "generated" / "vorlon_destroyer")
    ap.add_argument("--out", type=Path, default=ROOT / "reports" / "refs" / "vorlon_destroyer")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    raw_open, shut = around(source.file_petal(True)), around(source.file_petal(False))
    result: dict = {"size_m": {}, "silhouettes": {}, "sections": {}, "told": {}}
    ours = {True: built(args.asset, True), False: built(args.asset, False)}
    cases = (("open", True, around(source.widened(source.file_petal(True)))), ("closed", False, shut), ("open, the bare model", True, raw_open))
    for name, is_open, petals in cases:
        model = np.concatenate([source.body(), petals])
        shapes = compare_shapes(model, np.concatenate(ours[is_open]), source.LENGTH_M)
        views = {f"{name}, {view}": round(v.iou, 4) for view, v in shapes.views.items()}
        size = {f"{name}, {k}": [round(shapes.model_dims[k], 2), round(shapes.asset_dims[k], 2)] for k in shapes.model_dims}
        for view in shapes.views:
            write_overlay(args.out / f"silhouette_{name.replace(', ', '_').replace(' ', '_')}_{view}.png", shapes.views, view, f"vorlon_destroyer {name} {view}")
        if "bare" in name:
            result["told"].update({**views, **size})
        else:
            result["silhouettes"].update(views)
            result["size_m"].update(size)
    k = 0
    parts = [(source.body(), ours[True][0], BODY_PLANES)]
    parts += [(leaves(model), leaves(ours[is_open][1]), PETAL_PLANES[is_open]) for model, is_open in ((cases[0][2], True), (shut, False))]
    for model, mine, planes in parts:
        for s in score_all(model, mine, planes, PIXEL_M):
            Image.fromarray(overlay(s, 1)).save(args.out / f"section_{k:02d}.png")
            result["sections"][s.plane.name] = round(s.iou, 4)
            k += 1
    (args.out / "scores.json").write_text(json.dumps(result, indent=1) + "\n")
    print(json.dumps(result, indent=1))
    ok = all(abs(b / a - 1.0) <= SIZE_TOLERANCE for a, b in result["size_m"].values()) and min(result["silhouettes"].values()) >= BAR
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

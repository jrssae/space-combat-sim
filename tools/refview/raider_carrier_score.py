"""Per-region self-score of a strike carrier build against its reference model (M10-T122, on the generic harness).

The metrics live in ``tools/refview/hull_score.py``; this file holds only what is the carrier's: where its spec, reference and
piece labels are (``references/``, gitignored, written by ``raider_carrier_measure.py``) and which measured shell builds each
piece. The reference is the model at the built length with the docking bay's one change in it (the measure script says which).
Run from the project root:

    systemd-run --user --scope -q -p MemoryMax=7G -p MemorySwapMax=0 \
      .venv/bin/python3 -m tools.refview.raider_carrier_score --root reports/scratch/<name> \
      --out "references/screenshots/M10-T122 strike carrier/<round>/score"

A region passes when every camera, the strict share and the fill share pass. Exit code 0 when every region passes.
``--reference-only <file.npy>`` scores those triangles instead of the asset (the reference itself must pass). ``--controls``
runs the negative controls instead: for the largest piece of each name, the reference piece (which must pass) and a solid box,
a stack of boxes and a slab in its place (which must fail by the margin; the names in ``BOX_LIKE`` are shown and not counted),
then a cradle's pad moved off the built hull, which the one-hull check must find floating.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

from tools.refview import hull_controls
from tools.refview.hull_score import score_regions

HERE = Path(__file__).resolve().parents[2] / "references" / "screenshots" / "M10-T122 strike carrier" / "spec"  # the spec's folder
# Names whose pieces are close to a box (a pad, a plate, a beam): a box stands for one as well, so the controls leave them out.
BOX_LIKE = ("pad", "back_wall", "drum_cap", "slat_sill", "fin", "bar", "beam", "mount", "mouth_frame", "slab", "spike", "petal", "housing", "")


def own_geometry(spec: dict) -> dict[int, np.ndarray]:
    """Each listed piece's own built geometry, from the measured shell that builds it: the shell itself, or its port twin mirrored."""
    from tools.procgen.parts import raider_carrier_hull as hull  # noqa: PLC0415
    from tools.procgen.parts import raider_carrier_shells as rcs  # noqa: PLC0415

    entries = {e["id"]: e for e in rcs.entries()}
    out = {}
    for p in spec["pieces"]:
        entry = entries.get(p["table"])
        if entry is None:
            continue
        tris = hull.shell_triangles(entry)
        if p["table"] != p["id"]:
            tris = rcs.mirrored(tris)
        out[p["id"]] = tris
    return out


def controls(spec: dict, ref: np.ndarray, comp: np.ndarray) -> bool:
    """The negative controls: every name's largest reference piece, then a cradle's pad moved off the hull the tables build."""
    from tools.procgen.parts import raider_carrier_hull as hull  # noqa: PLC0415
    from tools.procgen.parts import raider_carrier_shells as rcs  # noqa: PLC0415

    ok = True
    best: dict[str, dict] = {}
    for p in spec["pieces"]:
        if p["name"] and p["ref_tris"] > best.get(p["name"], {"ref_tris": 0})["ref_tris"]:
            best[p["name"]] = p
    for name, p in sorted(best.items()):
        lo, hi = np.asarray(p["lo"], float), np.asarray(p["hi"], float)
        near = np.all(ref.max(1) >= lo - 0.02, axis=1) & np.all(ref.min(1) <= hi + 0.02, axis=1)
        mine = comp == p["id"]
        scores = hull_controls.fill_controls(ref[mine], lo, hi, ref[near & ~mine])
        counted = name not in BOX_LIKE
        ok &= all(s.ok for s in scores) or not counted
        print(f"{name} (piece {p['id']}, {p['ref_tris']} triangles){'' if counted else ': close to a box, judged by eye, not counted'}\n"
              f"{hull_controls.report(scores)}")
    built = {e["id"]: hull.shell_triangles(e) for e in rcs.entries()}
    pad = next(e for e in rcs.entries() if e["name"] == "pad" and e["side"] == "r")
    rest = [t for e in rcs.entries() for t in ((built[e["id"]],) if e["id"] != pad["id"] else ()) + ((rcs.mirrored(built[e["id"]]),) if e["side"] == "r" else ())]
    scores = hull_controls.floating_control(np.concatenate(rest), built[pad["id"]])
    ok &= all(s.ok for s in scores)
    print(f"one hull: a cradle's pad (shell {pad['id']})\n{hull_controls.report(scores)}")
    return ok


def built_mesh(compare, folder: Path) -> np.ndarray:  # noqa: ANN001
    """The asset's mesh with its interior layer (the bay's hall, drawn apart for its light, is part of the shape)."""
    mesh = compare.load_asset_mesh(folder)
    manifest = compare.read_asset_manifest(folder)
    inner = manifest.get("mesh", {}).get("interior_file")
    if not inner:
        return mesh
    return np.concatenate([mesh, compare.mesh_from_file(folder / inner, np.asarray(manifest["centroid_offset"], dtype=np.float64))])


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=".", help="project root or scratch copy holding the asset")
    ap.add_argument("--asset", default="assets/generated/raider_strike_carrier_stl")
    ap.add_argument("--spec", default=str(HERE / "carrier_spec.json"))
    ap.add_argument("--out", default="", help="folder for per-camera images and score.json (optional)")
    ap.add_argument("--regions", default="", help="comma list to score only some regions")
    ap.add_argument("--reference-only", default="", help="score this .npy (triangles, ship frame) instead of the asset")
    ap.add_argument("--controls", action="store_true", help="run the negative controls instead of scoring a build")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    sys.path.insert(0, str(root))
    from tools.refview import compare  # noqa: E402,PLC0415

    spec = json.loads(Path(args.spec).read_text())
    ref = np.load(HERE / "carrier_ship_frame.npy")
    comp = np.load(HERE / "carrier_pieces.npz")["comp"]
    if args.controls:
        return 0 if controls(spec, ref, comp) else 1
    build = np.load(args.reference_only) if args.reference_only else built_mesh(compare, compare.resolve_asset(root / args.asset))
    out = Path(args.out) if args.out else None
    if out:
        out.mkdir(parents=True, exist_ok=True)
    own = own_geometry(spec)
    want = [r for r in args.regions.split(",") if r] or None
    all_pass, report = score_regions(spec, ref, comp, build, set(own), own, np.array([], dtype=comp.dtype), want, out)
    if out:
        (out / "score.json").write_text(json.dumps(report, indent=1))
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())

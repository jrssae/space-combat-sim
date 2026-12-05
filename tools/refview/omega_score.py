"""Per-region self-score of an Omega build against the Agamemnon model (M10-T68 spec harness, on M10-T99's generic one).

The metrics live in ``tools/refview/hull_score.py``; this file holds only what is the Omega's: where its spec, reference and
piece labels are (``references/``, gitignored), which pieces its tables build in their real shape, and the show-over-spec
exemptions. Run from the project root:

    systemd-run --user --scope -q -p MemoryMax=7G -p MemorySwapMax=0 \
      python3 -m tools.refview.omega_score --root reports/scratch/<name> --out "references/screenshots/M10-T68 Omega review/<round>/score"

A region passes when every camera, the strict share and the fill share pass. Exit code 0 when every region passes.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

from tools.refview.hull_score import (  # noqa: F401 - the metrics' old home: the Omega's tools and tests still import them from here
    PRESENT_M,
    PRESENT_SHARE,
    SHELL_IOU,
    SHELL_SHARE,
    TOL_M,
    Grid,
    TriIndex,
    box_triangles,
    camera,
    depth_score,
    fill_check,
    present,
    render,
    score_regions,
    shell_iou,
    shell_voxels,
    strict_share,
    surface_points,
    voxel_size,
)

HERE = Path(__file__).resolve().parents[2] / "references" / "screenshots" / "M10-T68 Omega review" / "spec"  # the spec's folder
AGAMEMNON = HERE.parents[2] / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy"  # references/Agamemnon_B5_FBX


# Measured pieces the build leaves off because the show does (the maintainer's exemption, Q109): the plates behind the Earth Alliance
# emblem on each vertical shield panel, where the emblem is painted flush. Scored as painted: out of the model and the fill check.
SHOW_OVER_SPEC = (1823, 9095)


def _build_tables(root: Path) -> tuple[set[int], list[int], dict[int, dict]]:
    """The pieces the generator's tables build in their real shape (and their tables) and the ones they leave to paint."""
    shaped, painted, tables = set(), list(SHOW_OVER_SPEC), {}
    for f in sorted((root / "tools" / "procgen" / "parts" / "ea_omega_data").glob("*.json")):
        data = json.loads(f.read_text())
        for t in data["shells"]:
            if t["name"].startswith("piece_") and int(t["name"][6:]) not in SHOW_OVER_SPEC:
                shaped.add(int(t["name"][6:]))
                tables[int(t["name"][6:])] = t
        painted += data.get("painted", [])
    return shaped, painted, tables


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=".", help="project root or scratch copy holding tools/refview and the asset")
    ap.add_argument("--asset", default="assets/generated/ea_omega")
    ap.add_argument("--spec", default=str(HERE / "omega_spec.json"))
    ap.add_argument("--out", default="", help="folder for per-camera images and score.json (optional)")
    ap.add_argument("--regions", default="", help="comma list to score only some regions")
    ap.add_argument("--reference-only", default="", help="score this .npy (triangles, ship frame) instead of the asset")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    sys.path.insert(0, str(root))
    from tools.refview import compare  # noqa: E402,PLC0415

    spec = json.loads(Path(args.spec).read_text())
    ref = np.load(AGAMEMNON)
    comp = np.load(HERE / "agamemnon_pieces.npz")["comp"]
    build = np.load(args.reference_only) if args.reference_only else compare.load_asset_mesh(compare.resolve_asset(root / args.asset))
    out = Path(args.out) if args.out else None
    if out:
        out.mkdir(parents=True, exist_ok=True)
    # The fill check (Q105, made spatial in review 11) scores the pieces the build makes in their real shape (``piece_<id>`` in
    # the generator's tables), each piece's own built geometry against the model's, with every piece the build leaves to paint
    # taken out of the model (the spec's PAINT pieces and the MODEL pieces the tables list as painted).
    shaped, painted, tables = _build_tables(root)
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: E402,PLC0415

    own = {i: loft.shell_triangles(t) for i, t in tables.items()}
    paint = np.array([p["id"] for p in spec["pieces"] if p["build"] == "PAINT"] + painted)
    want = [r for r in args.regions.split(",") if r] or None
    all_pass, report = score_regions(spec, ref, comp, build, shaped, own, paint, want, out)
    if out:
        (out / "score.json").write_text(json.dumps(report, indent=1))
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())

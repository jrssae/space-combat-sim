"""Measures the Drakh carrier's reference model into its spec (docs/howto-capital-ship.md, section 4): every shell with its
kind and box, and what the generator builds its fittings from: the six gun pods with their necks and barrels, the mast and
the five ribs on the back.

The model ("Badhaircut55", CC BY-NC-SA, ``assets/source/drakh_carrier``) is 42 closed shells: one hull of 800 faces whose
facets are 300 to 1 000 m long, and its fittings. The generator rounds the hull, horns and fang from the model itself
(``parts/drakh_carrier_body.py``) and builds the rest from this table.

Writes ``tools/procgen/parts/drakh_carrier_data/shells.json`` at 7 000 m, in the ship's frame (x starboard, y up from the
middle of the model's box, z aft from the horns' tips). The bow is the end with the horns and the snout.

    python3 -m tools.refview.drakh_carrier_measure [--stl PATH]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

from . import hull_measure, refview

ROOT = Path(__file__).resolve().parents[2]
STL = ROOT / "assets" / "source" / "drakh_carrier" / "Drakh_carrier_7km.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "drakh_carrier_data" / "shells.json"
LICENCE = "CC BY-NC-SA: measured from 'Drakh carrier' by Badhaircut55, https://www.thingiverse.com/thing:4322810 (docs/third-party.md)"
LENGTH_M = 7000.0
AXES = ("-x", "+z", "+y")  # the file's right, up and aft
FRAME = "x starboard, y up from the middle of the model's box, z aft from the horns' tips; meters at 7 000 m"
BARREL_FACES = 6
POD_FACES = 112
END_SHARE = 0.12  # of a neck's run: the points this near an end are that end's section
STATIONS = 7  # slices along a neck, each with its own outline


def load(path: Path = STL) -> np.ndarray:
    """The model's triangles in the ship's frame at 7 000 m."""
    raw, _ = refview.read_stl(path)
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*AXES), LENGTH_M)
    return tris


def kind_of(lo: np.ndarray, hi: np.ndarray, faces: int, largest: bool) -> str:
    """What a shell is, by where it stands and how big it is."""
    size, mid = hi - lo, 0.5 * (lo + hi)
    if largest:
        return "hull"
    if lo[2] < 1.0:
        return "horn"
    if hi[2] < 600.0:
        return "horn_root"
    if lo[1] < -400.0:
        return "fang"
    if size[2] > 800.0:
        return "rib"
    if abs(mid[0]) < 60.0:
        return ("mast_cap" if size[0] > 60.0 else "mast_stem") if lo[1] > 380.0 else "buried"
    if faces == BARREL_FACES:
        return "barrel"
    if faces == POD_FACES:
        return "pod"
    return "arm" if size[1] < 40.0 else "neck"


def _r(values: np.ndarray) -> list[float]:
    return [round(float(v), 2) for v in values]


def _end(points: np.ndarray, axis: int, top: bool) -> dict[str, list[float]]:
    """A neck's section at one end of its run along ``axis``: its middle and half sizes."""
    run = points[:, axis]
    span = float(np.ptp(run))
    near = points[run >= run.max() - END_SHARE * span] if top else points[run <= run.min() + END_SHARE * span]
    lo, hi = near.min(axis=0), near.max(axis=0)
    return {"middle": _r(0.5 * (lo + hi)), "half": _r(0.5 * (hi - lo))}


def _spread(tris: np.ndarray, steps: int = 10) -> np.ndarray:
    """Points all over some triangles, not only at their corners."""
    w = np.array([(i, j, steps - i - j) for i in range(steps + 1) for j in range(steps + 1 - i)], dtype=float) / steps
    return np.einsum("wk,tkc->twc", w, tris).reshape(-1, 3)


def _stations(points: np.ndarray, axis: int, count: int = STATIONS) -> list[dict[str, list[float]]]:
    """A neck's outline along its run: the middle and half sizes of each of ``count`` slices, from its foot to its head."""
    run = points[:, axis]
    edges = np.linspace(run.min(), run.max(), count + 1)
    out = []
    for lo_run, hi_run in zip(edges[:-1], edges[1:], strict=True):
        part = points[(run >= lo_run) & (run <= hi_run)]
        lo, hi = part.min(axis=0), part.max(axis=0)
        middle, half = 0.5 * (lo + hi), 0.5 * (hi - lo)
        middle[axis], half[axis] = 0.5 * (lo_run + hi_run), 0.0
        out.append({"middle": _r(middle), "half": _r(half)})
    return out


def _barrel(points: np.ndarray, pod_middle: np.ndarray) -> dict[str, list[float] | float]:
    """A barrel as its root, its muzzle (the tip farther from the pod's middle) and how thick it is at its thickest."""
    middle = points.mean(axis=0)
    way = np.linalg.svd(points - middle, full_matrices=False)[2][0]
    along = (points - middle) @ way
    tips = middle + np.outer([along.min(), along.max()], way)
    far = int(np.argmax(np.linalg.norm(tips - pod_middle, axis=1)))
    across = points - middle - np.outer(along, way)
    return {"root": _r(tips[1 - far]), "muzzle": _r(tips[far]), "thick": round(2.0 * float(np.linalg.norm(across, axis=1).max()), 2)}


def measure(tris: np.ndarray) -> dict:
    """The table: every shell, then the starboard pods, the mast and the ribs. Port mirrors x."""
    labels = refview.shells(tris)
    ids = list(np.unique(labels))
    areas = [refview.surface_area(tris[labels == i]) for i in ids]
    shells = []
    for number, i in enumerate(ids):
        points = tris[labels == i].reshape(-1, 3)
        lo, hi = points.min(axis=0), points.max(axis=0)
        kind = kind_of(lo, hi, int((labels == i).sum()), areas[number] == max(areas))
        shells.append({"id": number, "kind": kind, "triangles": int((labels == i).sum()), "min": _r(lo), "max": _r(hi)})
    points_of = {s["id"]: tris[labels == ids[s["id"]]].reshape(-1, 3) for s in shells}
    mid = lambda s: 0.5 * (np.array(s["min"]) + np.array(s["max"]))  # noqa: E731
    starboard = [s for s in shells if mid(s)[0] > 60.0]
    pods = []
    for pod in sorted((s for s in starboard if s["kind"] == "pod"), key=lambda s: (s["min"][2] > 3000.0, -s["max"][1])):
        at = mid(pod)
        near = lambda s, at=at: float(np.linalg.norm(mid(s) - at))  # noqa: E731
        stand = min((s for s in starboard if s["kind"] in ("neck", "arm")), key=near)
        webs = [s for s in starboard if s["kind"] == "neck" and s is not stand and near(s) < 300.0 and stand["kind"] == "neck"]
        axis = 0 if stand["kind"] == "arm" else 1
        ends = [_end(points_of[stand["id"]], axis, top) for top in (False, True)]
        drawn = np.concatenate([tris[labels == ids[w["id"]]] for w in (stand, *webs)])
        stations = _stations(_spread(drawn), axis)
        barrels = sorted((_barrel(points_of[s["id"]], at) for s in starboard if s["kind"] == "barrel" and near(s) < 300.0),
                         key=lambda b: -float(np.linalg.norm(np.subtract(b["muzzle"], b["root"]))))
        size = np.array(pod["max"]) - np.array(pod["min"])
        astern = at[2] > 3000.0
        name = "bow" if not astern else "stern_upper" if stand["kind"] == "neck" else "stern_lower"
        pods.append({"name": name, "middle": _r(at), "length": round(float(size[2]), 2), "thick": round(float(min(size[0], size[1])), 2),
                     "faces": "astern" if astern else "ahead", "stand": stand["kind"], "foot": ends[0], "head": ends[1], "stations": stations,
                     "webs": [{"min": w["min"], "max": w["max"]} for w in webs], "barrels": barrels})
    caps = [s for s in shells if s["kind"] == "mast_cap"]
    stems = [s for s in shells if s["kind"] == "mast_stem"]
    mast = {"cap": {"min": caps[0]["min"], "max": caps[0]["max"]},
            "stem": {"min": _r(np.min([s["min"] for s in stems], axis=0)), "max": _r(np.max([s["max"] for s in stems], axis=0))}}
    ribs = [{"min": s["min"], "max": s["max"]} for s in shells if s["kind"] == "rib" and mid(s)[0] > -60.0]
    box = tris.reshape(-1, 3)
    return {"length_m": LENGTH_M, "frame": FRAME, "axes": list(AXES), "box": {"min": _r(box.min(axis=0)), "max": _r(box.max(axis=0))},
            "triangles": len(tris), "shells": shells, "pods": pods, "mast": mast, "ribs": sorted(ribs, key=lambda r: r["min"][0])}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--stl", type=Path, default=STL)
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args(argv)
    if not args.stl.is_file():
        print(f"the model is not here: {args.stl}", file=sys.stderr)
        return 2
    table = measure(load(args.stl))
    hull_measure.write_table(args.out, table, LICENCE)
    kinds = sorted({s["kind"] for s in table["shells"]})
    print(f"{len(table['shells'])} shells ({', '.join(f'{k} {sum(s['kind'] == k for s in table['shells'])}' for k in kinds)}), "
          f"{len(table['pods'])} starboard pods, {len(table['ribs'])} ribs from the middle out -> {args.out.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Measure the Panama-class transport's parts off its reference STL into the generator's table (``parts/ea_panama_data.json``;
M10-T97).

The reference (``references/EA Panama class.STL``, gitignored, on the maintainer's machine) is built of 96 separate shells: the
hold, a hollow sleeve with its two end walls set into it; the fore body running forward out of the sleeve with the starboard tube's
nose; the bow spine on the port side with its rods, beams and nose fins; the box on the fore body's roof; the lower port tube; the
port band, panels and plate; the slabs and hatches on the roof and the keel aft; the core, the two engines with their rails, the
tanks, drums and the disc tank at the stern; the aerials. Each is measured as the crew shuttle's are (``ea_shuttle_measure.py``,
whose readers this uses): a stack of slabs across the axis that needs the fewest. Nothing of the mesh is copied.

The hull is lopsided, so nothing is mirrored: every shell is measured where it sits (side ``a``). A few shells are flat plates
with no thickness (the sleeve's two end walls, three small crossed vanes): each is measured as its outline, given ``PLATE_M`` of
thickness on the side the eye cannot reach.

    .venv/bin/python3 -I tools/refview/ea_panama_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import ea_shuttle_measure as em  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.ea_atmo_shuttle_measure import _clean, _square  # noqa: E402

STL = ROOT / "references" / "EA Panama class.STL"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_panama_data.json"
LICENCE = em.LICENCE  # the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data")
MAPPING = ("-x", "+z", "+y")
LENGTH_M = 121.6
MIN_PIECE_M = 0.3  # the smallest shell measured
FLAT_M = 1e-3  # a shell thinner than this is a plate
PLATE_M = 0.1  # the thickness a plate is given
# A plate's thickness goes this way along its axis (-1, +1; 0 either side): the sleeve's walls into the hold, out of sight.
PLATE_WAY = {"front_wall": 1.0, "stern_wall": -1.0}
# Plates thinner than PLATE_M: the crossed vanes pass through a 0.17 m brace, and at full thickness their faces z-fight its sides.
PLATE_THIN_M = {"vane": 0.06}
# The shells the generator asks for by name: box centre (x, y, z). A name may stand for several shells (a row of panels).
NAMED: dict[str, tuple[tuple[float, float, float], ...]] = {
    "hold": ((-0.41, -0.12, 66.66),),
    "fore_body": ((-2.73, -0.12, 51.34),),
    "front_wall": ((-0.41, -0.12, 37.22),),
    "stern_wall": ((-0.41, -0.12, 101.11),),
    "spine": ((-10.08, -0.18, 14.33),),
    "tube_nose": ((5.44, -0.12, 13.53),),
    "tube_collar": ((10.23, -0.12, 33.64),),
    "lower_tube": ((-11.74, -6.93, 47.05),),
    "fore_box": ((-11.69, 6.00, 33.19),),
    "vane": ((-9.23, 5.34, 28.22),),
    "port_band": ((-14.16, -0.12, 62.15),),
    "port_plate": ((-13.99, -0.12, 96.71),),
    "port_panel": ((-12.16, -0.12, 79.23), (-12.16, -0.12, 43.61), (-12.16, -0.12, 54.30), (-12.16, -0.12, 64.94)),
    "roof_slab": ((-1.14, 4.85, 97.02),),
    "keel_slab": ((-1.14, -5.08, 97.02),),
    "roof_hatch": ((8.51, 2.87, 100.37),),
    "keel_hatch": ((8.51, -3.11, 100.37),),
    "core": ((-0.05, -0.12, 102.24),),
    "engine_l": ((-7.84, -0.12, 109.63),),
    "engine_r": ((7.68, -0.12, 109.63),),
    "tank_up": ((-0.76, 4.52, 109.92),),
    "tank_down": ((-0.76, -4.76, 109.92),),
    "tank_strut": ((-0.59, 4.19, 109.90), (-0.59, -4.43, 109.90)),
    "disc_tank": ((-12.87, -0.16, 109.92),),
    "disc_arm": ((-12.44, -0.12, 107.72),),
    "drum_up": ((-8.66, 4.78, 107.50),),
    "drum_down": ((-8.62, -5.02, 107.50),),
    "drum_post": ((-8.64, 2.75, 104.71), (-8.64, -2.99, 104.71)),
}
NAMED_TOL_M = 0.15
RAIL = (0.33, 0.33, 19.12)  # an engine's rails: their box
RAIL_END = (0.49, 0.94, 1.69)  # the block at a rail's aft end (either way up)
STRIP_Z = 55.79  # the six long strips in the fore body's top and bottom, hidden in the sleeve


def name_of(centre: np.ndarray, size: np.ndarray) -> str:
    """A shell's name in the table, from its box: named outright, an engine's rail or its end block, or a hidden strip."""
    for name, centres in NAMED.items():
        if any(np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M) for c in centres):
            return name
    if np.allclose(size, RAIL, atol=0.02):
        return "rail"
    if centre[2] > 119.0 and np.allclose(sorted(size), sorted(RAIL_END), atol=0.03):
        return "rail_end"
    if abs(centre[2] - STRIP_Z) < 0.05 and size[2] > 50.0:
        return "strip"
    return ""


def plate(name: str, tris: np.ndarray) -> dict:
    """A flat plate's entry: one slab across its thin axis, its outline (the rim of its faces) ``PLATE_M`` thick."""
    pts = tris.reshape(-1, 3)
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    axis = int(np.argmin(hi - lo))
    u, v = em.PLANE_AXES[axis]
    rims = em.open_rims(tris)
    assert len(rims) == 1, f"a plate has one rim: {name}"
    ring = np.array([corner for corner, _ in rims[0]])[:, [u, v]]
    if em._area(ring) < 0.0:  # the solid on the outline's left
        ring = ring[::-1]
    t = float(lo[axis])
    way, thick = PLATE_WAY.get(name, 0.0), PLATE_THIN_M.get(name, PLATE_M)
    t0, t1 = (t, t + thick) if way > 0 else (t - thick, t) if way < 0 else (t - 0.5 * thick, t + 0.5 * thick)
    outline = np.concatenate([ring, ring], axis=1)
    box = lo.copy(), hi.copy()
    box[0][axis], box[1][axis] = t0, t1
    return {"name": name, "side": "a", "axis": axis, "box": [round(float(a), 3) for a in (*box[0], *box[1])],
            "slabs": [[round(t0, 4), round(t1, 4), [np.round(outline, 4).tolist()]]]}


def measure(name: str, tris: np.ndarray) -> dict:
    """One shell's table entry, from its triangles in the ship's frame: in its own frame where that takes far fewer planes."""
    frame = _square(em.own_frame(tris))
    axis, slabs, score = em.measured(tris @ frame.T)
    lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    if score < em.LIKENESS:
        centre, size = 0.5 * (lo + hi), hi - lo
        print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.3f}'}: {name or 'shell'} at ({centre[0]:+.2f}, {centre[1]:+.2f}, "
              f"{centre[2]:.2f}), {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
    entry = {"name": name, "side": "a", "axis": axis, "box": [round(float(a), 3) for a in (*lo, *hi)]}
    if not np.allclose(frame, np.eye(3)):
        entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
    return {**entry, "slabs": _clean(slabs)}


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}
    shells, skipped = [], 0
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        size = hi - lo
        if float(size.max()) < MIN_PIECE_M:
            skipped += 1
            continue
        name = name_of(0.5 * (lo + hi), size)
        tris = ref[labels == i]
        shells.append(plate(name, tris) if float(size.min()) < FLAT_M else measure(name, tris))
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    print(f"{len(shells)} shells ({slabs} slabs, {corners} corners), {skipped} under {MIN_PIECE_M} m left out -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

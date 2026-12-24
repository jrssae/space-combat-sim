"""Measure the Hyperion's reference model into the generator's table (``tools/procgen/parts/ea_hyperion_data/stations.json``).

The model (``references/EA Hyperion Class Heavy Cruiser.stl``, not in the repository) is a print miniature: it gives the shape and the
proportions. The ship is 1 188 m from the rods' tips to the bells' mouths, but the model's rods and bells are longer than the show's, so
the table is written in the *ship's* frame, where the body (the bow's face to the engine block's aft face) fills what the show's shorter
rods and bells leave (:data:`RODS_M`, :data:`BELLS_M`, read off the show's pictures with a camera fitted on the model). The model leans to
one side by about 4 m; every half width here is the mean of its two sides.

Frame: x to starboard from the hull's axis, y up from the middle of the model's box, z aft from the rods' tips, m.

    .venv/bin/python3 tools/refview/ea_hyperion_measure.py
"""

from __future__ import annotations

import functools
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.refview import refview  # noqa: E402
from tools.refview.hull_measure import write_table  # noqa: E402
from tools.refview.sections import cut_segments  # noqa: E402

STL = ROOT / "references" / "EA Hyperion Class Heavy Cruiser.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_hyperion_data" / "stations.json"
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): measured from a third-party reference model by "
    "Mike1701 (https://www.thingiverse.com/thing:917326), not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("+x", "+z", "-y")  # the file's axes for starboard, up and aft
LENGTH_M = 1188.0
AXIS_X = -4.0  # the hull's axis in the model's box, at that length
MODEL_BOW_Z, MODEL_STERN_Z = 109.0, 1101.0  # where the model's bow face and its engine block's aft face stand, at that length
# How far the show's rods stand ahead of the bow and its bells behind the block, in the model's meters: the longest rod of "Pasted image (4)" and
# 04.jpg, and the bells beside the block's lit rim in "Pasted image (6)".
RODS_M, BELLS_M = 82.0, 41.0
BODY_SCALE = LENGTH_M / (RODS_M + MODEL_STERN_Z - MODEL_BOW_Z + BELLS_M)
BOW_Z = RODS_M * BODY_SCALE


@functools.lru_cache(maxsize=1)
def ship() -> np.ndarray:
    """The model's triangles in the ship's frame."""
    tris, _ = refview.read_stl(STL)
    tris, _ = refview.to_ship_frame(tris, refview.file_rotation(*MAPPING), LENGTH_M)
    out = np.asarray(tris, dtype=float).copy()
    out[..., 0] = (out[..., 0] - AXIS_X) * BODY_SCALE
    out[..., 1] *= BODY_SCALE
    out[..., 2] = BOW_Z + (out[..., 2] - MODEL_BOW_Z) * BODY_SCALE
    return out


def _span(axis: int, at: float, along: int, level: float) -> tuple[float, float] | None:
    """The section at ``at`` across ``axis``: where the line at ``level`` of the plane's other direction crosses its outermost edges
    (``along`` 0 crosses it along the plane's first direction, 1 along its second)."""
    segments = cut_segments(ship(), axis, at)
    a, b = segments[:, 0], segments[:, 1]
    other = 1 - along
    lo, hi = np.minimum(a[:, other], b[:, other]), np.maximum(a[:, other], b[:, other])
    hit = (lo <= level) & (hi > level)
    if not hit.any():
        return None
    a, b = a[hit], b[hit]
    t = (level - a[:, other]) / (b[:, other] - a[:, other])
    crossing = a[:, along] + t * (b[:, along] - a[:, along])
    return float(crossing.min()), float(crossing.max())


def _half(span: tuple[float, float] | None) -> float:
    assert span is not None
    return round(0.5 * (span[1] - span[0]), 1)


def table() -> dict:
    """Everything the generator reads off the model."""
    def width(z: float, y: float) -> float:
        return _half(_span(2, z, 0, y))

    def height(z: float, x: float) -> list[float]:
        span = _span(2, z, 1, x)
        assert span is not None
        return [round(v, 1) for v in span]
    fore = [[z, width(z, 12.0), height(z, 41.0)[0], height(z, 41.0)[1]] for z in (88.0, 104.0, 150.0, 197.0, 230.0, 250.0, 277.0, 315.0, 365.0, 415.0, 450.0, 510.0)]
    deck = [[z, width(z, 42.0), height(z, 0.0)[1]] for z in (190.0, 205.0, 240.0, 277.0, 315.0, 415.0, 440.0)]
    keel = [[z, height(z, 0.0)[0]] for z in (210.0, 230.0, 260.0, 310.0, 350.0, 390.0, 415.0)]
    tower = [[y, width(550.0, y)] for y in (-124.0, -96.0, -64.0, 0.0, 34.0, 64.0, 96.0, 123.0)]
    front = []
    for y in (-124.0, -106.5, -80.0, -64.0, 74.6, 85.2, 106.5, 122.5):
        span = _span(0, 22.0, 0, y)
        assert span is not None
        front.append([y, round(span[0], 1)])
    wing = [[z, width(z, -26.0)] for z in (426.0, 428.0, 432.0, 437.0, 442.0, 450.0, 460.0, 475.0, 490.0, 510.0)]
    module = [round(v, 1) for v in (width(845.0, 10.0), *height(845.0, 50.0))]
    block = [round(v, 1) for v in (width(1105.0, 10.0), *height(1105.0, 110.0))]
    return {
        "_comment": ("The model's own sizes in the ship's frame, m. fore: z, half width, floor, roof; deck: z, half width at y 42, top; "
                     "keel: z, bottom; tower_width: y, half width; tower_front: y, z; wing: z, half width; module and block: half width, floor, roof"),
        "fore": fore, "deck": deck, "keel": keel, "tower_width": tower, "tower_front": front, "wing": wing, "module": module, "block": block,
    }


def main() -> int:
    print(write_table(OUT, table(), LICENCE))
    return 0


if __name__ == "__main__":
    sys.exit(main())

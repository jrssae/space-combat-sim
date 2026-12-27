"""``ea_earthforce_one``: Earthforce One, the ship of the Earth Alliance's president, 410 m long.

A saucer with fifteen blocks of windows round its rim, a smaller disc behind it, four engine columns with four great wings, and a forward body on a
boom (``parts/ea_earthforce_one.py``, ``styles/ea_earthforce_one.py``), in the television ship's proportions; its machinery is its source model's own
(under Git LFS; docs/assets-capital/ships/ea_earthforce_one.md). Unarmed, and without a jump drive: it travels by the gates. Nothing turns, and its
red lights burn steadily.
"""

from __future__ import annotations

import dataclasses

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import ea_earthforce_one as hull
from ..parts import ea_earthforce_one_marks as marks
from ..parts.ea_earthforce_one_source import LENGTH_M, missing, z_of
from ..styles.ea_earthforce_one import ea_earthforce_one

ASSET_ID = "ea_earthforce_one"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 4096
REACTOR_BLAST_J = 2.0e14
SECTIONS = (
    cap.Section("saucer", "reactor", 0.28, REACTOR_BLAST_J),
    cap.Section("back_disc", "structure", 0.1),
    cap.Section("forward_body", "bridge", 0.1),
    *(cap.Section(f"column_{q}", "engine", 0.09) for q in hull.QUARTERS),
    *(cap.Section(f"wing_{q}", "structure", 0.04) for q in hull.QUARTERS),
)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, backs=True),)


def modules() -> list[cp.Module]:
    """Every part in its section, as it is authored: the upright wings differ from side to side."""
    s = ea_earthforce_one().style
    out = [m.in_section(section).on_side(cp.LONE) for section, parts in hull.modules(s).items() for m in parts]
    out += [m.in_section(section).on_side(cp.LONE) for section, m in marks.lights(s)]
    return [dataclasses.replace(m, hardpoints=(*m.hardpoints, marks.seal())) if m.name == "saucer" else m for m in out]


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, ship_class=SHIP_CLASS, modules=tuple(modules()), sections=SECTIONS, style=ea_earthforce_one(),
        bridge=cap.Pose((0.0, 24.0, z_of(-235.0))), pieces=PIECES, collision=col.Budget(max_shapes=64), markings=marks.markings(),
        notes=("unarmed; no jump engine (it travels by the gates)",),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship into ``ctx.out_dir``."""
    if reason := missing():
        raise FileNotFoundError(reason)
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "ATLAS_PX", "GENERATOR_VERSION", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]

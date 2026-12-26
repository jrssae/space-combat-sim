"""``raider_strike_carrier``: the raiders' strike carrier drawn from its source model, 293 m, on the capital framework
(``core/capital.py``; docs/assets-capital.md, "Raider strike carrier"). A cruiser by its budget class.

The structure is ``parts/raider_carrier_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA 4.0, under Git LFS
in ``assets/source/raider_strike_carrier``; M10-T148), with its collision, docking bay and hardpoints laid out from the shells
measured off it (``parts/raider_carrier_data``); this file stands the engine and the lights on it and names the damage sections.
The built asset keeps the model's license (docs/third-party.md, "Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the bow spikes' tips): the drum with the docking bay's mouth in its
face, the two rings round it, eighteen cradle arms on the drum and the rings, the spine, the centre section with a box hull on
each side, the four tanks and the engine behind it. No weapons: its fighters are its weapons, eighteen of them on the cradles'
pads (``cradles`` in its hardpoints). The docking bay in the drum takes one visiting craft at a time, up to a Brezebel transport
(``bays``).

Sections: the drum (the docking bay), the bridge (the gallery on the bay's back wall and the sensor housing over the mouth), the
two rings, the spine, the reactor (the centre section), a box hull each side (the crew's), the fuel tanks and the engine. A
cradle belongs to the section its pad stands on.

Options: ``look`` (``styles/raider_capital.LOOKS``), and ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses

from ..core import capital as cap
from ..core import collision as col
from ..core import far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import raider_carrier_hull as hull
from ..parts import raider_carrier_shells as rcs
from ..parts import raider_carrier_source as source
from ..styles.raider_capital import DEFAULT_LOOK, carrier_style

ASSET_ID = "raider_strike_carrier"
GENERATOR_VERSION = 4  # 4: the bay's door, the hall's lamp and its corner glow; 3: the source model at 293 m; 2: the 112 m hull built from parts
SHIP_CLASS = "cruiser"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096

# Blast energies (docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0).
BLAST_J = {"fuel": 5.0e6 * 250.0, "reactor": 5.0e6 * 600.0}
SECTIONS = (
    cap.Section("drum", "hangar", 0.16),
    cap.Section("bridge", "bridge", 0.04),
    cap.Section("ring_mid", "structure", 0.08),
    cap.Section("ring_outer", "structure", 0.10),
    cap.Section("spine", "structure", 0.05),
    cap.Section("reactor", "reactor", 0.14, BLAST_J["reactor"]),
    cap.Section("box_r", "habitat", 0.14),  # and its port twin, box_l
    cap.Section("fuel", "fuel", 0.06, BLAST_J["fuel"]),
    cap.Section("engine", "engine", 0.09),
)
BUDGET = col.Budget(max_shapes=64, max_hull_points=32)
# The carrier's own jump point opens this far ahead of the bow.
JUMP_AHEAD_M = 650.0

UP, DOWN, RIGHT, LEFT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0)
RUNNING_RED = (1.0, 0.22, 0.05)
THROAT = cp.throat(6.4, 6.4, 0.5, 15.0)  # the bell inside its lip: its mouth, its floor and depth
LAMP_M, LAMP_RANGE_M, BEACON_RANGE_M = 1.2, 150.0, 200.0


def _shell(name: str) -> dict:
    return next(e for e in rcs.entries() if e["name"] == name)


def engine_point() -> cp.Hardpoint:
    """The one engine: its exhaust leaves the bell's mouth along the ship's axis."""
    lo, hi = rcs.box_of(_shell("engine"))
    return cp.Hardpoint("main", cp.ENGINE, (0.0, 0.0, float(hi[2])), (0.0, 0.0, -1.0), UP, {"share": 1.0, "radius_m": round(0.5 * float(hi[0] - lo[0]), 3), "throat": THROAT})


def light_modules() -> list[cp.Module]:
    """The running lights: red to port and green to starboard on the box hulls' flanks, white on the sensor housing, the
    raiders' red-orange beacons under the drum's rim and over the stern."""
    lamp = fittings.lamp
    box_lo, box_hi = rcs.box_of(_shell("box"))
    flank_z = float(box_lo[2]) + 13.0
    house_lo, house_hi = rcs.box_of(_shell("housing"))
    slab_lo, slab_hi = rcs.box_of(_shell("slab"))
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), LAMP_RANGE_M, LAMP_M).mounted((float(box_hi[0]), 0.0, flank_z), RIGHT).in_section("box_r").on_side(cp.LONE),
        lamp("light_port", "port", (1.0, 0.05, 0.03), LAMP_RANGE_M, LAMP_M).mounted((-float(box_hi[0]), 0.0, flank_z), LEFT).in_section("box_l").on_side(cp.LONE),
        lamp("light_top", "top", (1.0, 1.0, 1.0), LAMP_RANGE_M, LAMP_M).mounted((0.0, float(house_hi[1]), 0.5 * float(house_lo[2] + house_hi[2])), UP).in_section("bridge").on_side(cp.LONE),
        lamp("light_stern", "beacon", RUNNING_RED, BEACON_RANGE_M, LAMP_M).mounted((0.0, float(slab_hi[1]), float(slab_hi[2]) - 5.0), UP).in_section("reactor").on_side(cp.LONE),
    ]  # fmt: skip


def modules(look: str = DEFAULT_LOOK) -> list[cp.Module]:
    """Every module in its place and section (centre modules and the starboard one of each pair), bow to stern."""
    s = carrier_style(look).style
    out = []
    for m in hull.modules(s):
        if m.name == "engine":
            m = dataclasses.replace(m, hardpoints=(*m.hardpoints, engine_point()))
        out.append(m)
    return [*out, *light_modules()]


def spec(look: str = DEFAULT_LOOK) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(look)),
        sections=SECTIONS,
        style=carrier_style(look),
        bridge=cap.Pose(hull.gallery_view()),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, backs=True),),
        far_care=far_mesh.FarCare(backs=True),
        jump_point=cap.JumpPoint(ahead_m=JUMP_AHEAD_M),
        collision=BUDGET,
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the strike carrier into ``ctx.out_dir``."""
    return cap.build(spec(str(ctx.option("look", DEFAULT_LOOK))), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]

"""``centauri_vorchan`` (304 m) and ``centauri_vorchan_ii`` (608 m): the Centauri's Vorchan-class warship and its bigger sister, one
layout at two sizes, on the capital framework (``core/capital.py``; docs/assets-capital/ships/centauri_vorchan.md). Both are cruisers by
their budget class.

The structure is ``parts/centauri_vorchan_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA 4.0, under Git LFS in
``assets/source/centauri_vorchan``), its sections, collision, guns and engines laid out from the shells measured off it; this
file adds the running lights, names the damage sections and picks the size. The built assets keep the model's license
(docs/third-party.md, "Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the beak's tip, at 304 m): the beak, the neck, the core with a twin-barrel
accelerator turret on its top and its keel and a pontoon each side, a side pod each side with a lit strip in its front, the curved
wing with three light guns in each half, two humps on its top, a tall fin above and below, two slots in the trailing edge, which
hold the engines, and the blunt tail between them, which drops the mines.

Sections: the beak (the bridge), the neck, the reactor (the core), the pontoons, the pods, the wings, the stern (the engines, the
humps and the tail) and the two fins.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_mesh
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import centauri_vorchan_hull as hull
from ..parts import centauri_vorchan_paint as paint
from ..parts import centauri_vorchan_source as source
from ..styles.centauri_vorchan import ENGINE_STRENGTH, PAINT, PLANKS, STRIP_STRENGTH, THROAT_DEEP, THROAT_HOT, lit, vorchan_style

ASSET_ID, ASSET_ID_II = "centauri_vorchan", "centauri_vorchan_ii"
SCALE = {ASSET_ID: 1.0, ASSET_ID_II: 2.0}  # the Vorchan II is exactly twice the Vorchan
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096

REACTOR_BLAST_J = 5.0e6 * 600.0  # docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0
SECTIONS = (
    cap.Section("beak", "bridge", 0.10),
    cap.Section("neck", "structure", 0.06),
    cap.Section("reactor", "reactor", 0.14, REACTOR_BLAST_J),
    cap.Section("pontoon_r", "habitat", 0.06),  # and its port twin, pontoon_l
    cap.Section("pod_r", "structure", 0.06),
    cap.Section("wing_r", "structure", 0.15),
    cap.Section("engine", "engine", 0.10),
    cap.Section("fin_top", "structure", 0.03),
    cap.Section("fin_keel", "structure", 0.03),
)
# The Vorchan II opens its own jump points, this far ahead of the beak.
JUMP_POINT = cap.JumpPoint(ahead_m=700.0)
BUDGET = col.Budget(max_shapes=64, max_hull_points=32)
BRIDGE = (0.0, 14.5, 46.0)  # over the beak's deck, at 304 m

UP, AHEAD, AFT = (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
BEACON = (1.0, 0.22, 0.05)
LAMP_M, LAMP_RANGE_M = 1.0, 150.0


def light_modules(k: float) -> list[cp.Module]:
    """The running lights: red to port and green to starboard on the wings' tips, white on the beak's hood, a beacon on the tail."""
    _, hood = source.table_box("beak_hood")
    _, tail = source.table_box("tail")
    reach, at = source.table()["arcs"]["wing_lead"][-3]

    def lamp(name: str, role: str, color: tuple[float, float, float], where: tuple[float, float, float], way: tuple[float, float, float], section: str) -> cp.Module:
        module = fittings.lamp(name, role, color, k * LAMP_RANGE_M, k * LAMP_M)
        forward = AHEAD if way == UP else UP
        return module.mounted(tuple(k * c for c in where), way, forward).in_section(section).on_side(cp.LONE)

    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), (reach, 0.0, at), AHEAD, "wing_r"),
        lamp("light_port", "port", (1.0, 0.05, 0.03), (-reach, 0.0, at), AHEAD, "wing_l"),
        lamp("light_top", "top", (1.0, 1.0, 1.0), (0.0, float(hood[1]), 55.0), UP, "beak"),
        lamp("light_stern", "beacon", BEACON, (0.0, 0.0, float(tail[2])), AFT, "engine"),
    ]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The hull's modules at 304 m: both ships are these, so they are drawn once."""
    return tuple(hull.modules(vorchan_style().style, PLANKS))


def modules(asset_id: str = ASSET_ID) -> list[cp.Module]:
    """Every module in its place and section (center modules and the starboard one of each pair)."""
    k = SCALE[asset_id]
    return [*(hull.scaled(m, k) for m in _drawn()), *light_modules(k)]


def spec(asset_id: str = ASSET_ID) -> cap.CapitalSpec:
    k = SCALE[asset_id]
    style = vorchan_style()
    paints = paint.markings(PLANKS, paint.Trim(), capture_albedo(PAINT["plum"]), style.style.material("trim").albedo, capture_albedo(PAINT["emblem"]), k)
    return cap.CapitalSpec(
        asset_id=asset_id,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(asset_id)),
        sections=SECTIONS,
        style=style,
        bridge=cap.Pose(tuple(k * c for c in BRIDGE)),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, backs=True),),
        far_care=far_mesh.FarCare(backs=True),
        collision=BUDGET,
        cover_tolerance_m=k * 1.5,
        cover_reach_m=k * 7.0,
        markings=(*paints, *paint.lights(STRIP_STRENGTH, ENGINE_STRENGTH, lit(THROAT_DEEP), lit(THROAT_HOT), k)),
        jump_point=JUMP_POINT if asset_id == ASSET_ID_II else None,
    )


def missing() -> str:
    """Why the assets cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Vorchan into ``ctx.out_dir``."""
    return cap.build(spec(ASSET_ID), ctx)


def build_ii(ctx: BuildContext) -> AssetOutputs:
    """Generate the Vorchan II into ``ctx.out_dir``."""
    return cap.build(spec(ASSET_ID_II), ctx)


__all__ = ["ASSET_ID", "ASSET_ID_II", "GENERATOR_VERSION", "LENGTH_M", "SCALE", "SECTIONS", "SHIP_CLASS", "build", "build_ii", "missing", "modules", "spec"]

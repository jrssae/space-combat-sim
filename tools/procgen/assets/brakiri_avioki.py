"""``brakiri_avioki`` (1 000 m): the Brakiri Avioki-class cruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/brakiri_avioki.md). A capital by its budget class.

The structure is ``parts/brakiri_avioki_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA 4.0, under Git LFS in
``assets/source/brakiri_avioki``), its long facets rounded, with its sections, collision, guns and engines laid out on the
lines measured off it; this file adds the running lights and names the damage sections. The built asset keeps the model's license
(docs/third-party.md, "Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the bow): a blunt upright bow, joined to a ring hull by a thick spine, which
runs on through the ring to a tail cone, by two rails above and by two struts below that sweep out to the pods; a fin up and a longer one
down from the ring; a wing out to a pod each side. Each pod holds two heavy pulse lasers, fixed ahead, two light ones and a main engine.

Sections: the bow, the spine, the reactor (the spine's after end and its cone), the ring, the upper fin (the bridge stands in its leading
edge), the lower fin, and a rail, a strut, a wing and a pod (the engines and the guns) each side.

No options of its own (``spacing``, ``atlas_px``, ``detail_px``: ``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.textured_mesh import import_sidecar
from ..parts import brakiri_avioki_hull as hull
from ..parts import brakiri_avioki_paint as paint
from ..parts import brakiri_avioki_source as source
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..styles.brakiri_avioki import COURSES, PANES, avioki_style, bore_dark, coats, lights

ASSET_ID = "brakiri_avioki"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
FINE_MAPS = ("albedo", "emissive")  # the maps imported with the better compression, twice the size

REACTOR_BLAST_J = 5.0e6 * 1200.0  # docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "structure", 0.16),
    cap.Section("spine", "habitat", 0.08),
    cap.Section("reactor", "reactor", 0.14, REACTOR_BLAST_J),
    cap.Section("ring", "structure", 0.14),
    cap.Section("fin_top", "bridge", 0.08),
    cap.Section("fin_keel", "structure", 0.08),
    cap.Section("rail_r", "structure", 0.02),  # and its port twin, rail_l
    cap.Section("strut_r", "structure", 0.04),
    cap.Section("wing_r", "structure", 0.04),
    cap.Section("pod_r", "engine", 0.06),
)
# Its own jump point: the mouth clears the fins, whose tips stand 653 m from the middle, and opens this far ahead of the bow.
JUMP_POINT = cap.JumpPoint(ahead_m=1500.0, mouth_radius_m=800.0)
BUDGET = col.Budget(max_shapes=64, max_hull_points=32)
BRIDGE = (0.0, 345.0, 690.0)  # just ahead of the upper fin's leading edge

BEACON = (1.0, 0.22, 0.05)
LAMP_M, LAMP_RANGE_M = 2.4, 350.0
UP, DOWN, AFT, RIGHT, LEFT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0)


def light_modules() -> list[cp.Module]:
    """The running lights: green to starboard and red to port on the pods' flanks, white on the upper fin's tip, a beacon on the lower."""
    parts = hull.regions()
    reach = float(parts["pod_r"][..., 0].max())
    tip, foot = float(parts["fin_top"][..., 1].max()), float(parts["fin_keel"][..., 1].min())

    def lamp(name: str, role: str, colour: tuple[float, float, float], where: tuple[float, float, float], way: tuple[float, float, float], section: str) -> cp.Module:
        module = fittings.lamp(name, role, colour, LAMP_RANGE_M, LAMP_M)
        return module.mounted(where, way, AFT if way in (UP, DOWN) else UP).in_section(section).on_side(cp.LONE)

    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), (reach - 0.2, -55.0, 770.0), RIGHT, "pod_r"),
        lamp("light_port", "port", (1.0, 0.05, 0.03), (0.2 - reach, -55.0, 770.0), LEFT, "pod_l"),
        lamp("light_top", "top", (1.0, 1.0, 1.0), (0.0, tip - 0.4, 771.0), UP, "fin_top"),
        lamp("light_keel", "beacon", BEACON, (0.0, foot + 0.4, 803.0), DOWN, "fin_keel"),
    ]  # fmt: skip


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return (*hull.modules(avioki_style().style, COURSES), *light_modules())


def modules() -> list[cp.Module]:
    """Every module in its place and section (center modules and the starboard one of each pair)."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=avioki_style(),
        bridge=cap.Pose(BRIDGE),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),),
        jump_point=JUMP_POINT,
        collision=BUDGET,
        cover_tolerance_m=8.0,
        cover_reach_m=36.0,
        markings=(*paint.markings(COURSES, PANES, coats(), hull.engine_throat), *hull.shades(bore_dark()), *hull.glows(*lights())),
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Avioki into ``ctx.out_dir``. Its paint and its lights import with the better compression: the usual one turns the
    grey-greens pink and green block by block and frays the bands' edges up close."""
    out = cap.build(spec(), ctx)
    for path in out.files:
        for key in FINE_MAPS:
            if path.name in (f"{ASSET_ID}_{key}.png.import", f"{ASSET_ID}_{key}_low.png.import"):
                path.write_text(import_sidecar(key, high_quality=True), encoding="utf-8", newline="\n")
    return out


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]

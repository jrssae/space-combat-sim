"""``shadow_battlecrab`` (1 000 m across), ``shadow_battlecrab_1500`` and ``shadow_battlecrab_2000``: the Shadows' battlecrab at
its three sizes, one shape on the capital framework (``core/capital.py``; docs/assets-capital/ships/shadow_battlecrab.md).

The shape is ``parts/shadow_battlecrab_hull.py``: one smooth body and 20 round limbs, measured from the source model ("VGer",
CC BY-SA, under Git LFS in ``assets/source/shadow_battlecrab``). The size named is the span across the limbs; bow to stern
is 0.427 of it. The skin is ``styles/shadow_battlecrab.py``: black plates in a matte gray net, the same size in meters on all
three hulls, so the bigger ships show more of them.

What the ship is, as decided (Q223):

* two beam mouths, ``beam_a`` on the body's front and ``beam_b`` in the middle of the underside, each free to swing almost
  half a turn each way as far as the hull itself is not in the beam's way (the game sweeps that);
* ``collapse_ball``, where the jump point weapon's ball forms, just off the crown's front edge;
* ``fighter_<n>_<side>``: the six places on the underside the fighters pass out through and are taken back in; no bay, no
  door, no hatch;
* no engine, no plume, no light of its own, no jump point: it leaves by fading (the skin's ``phase``);
* it never breaks into hulks: the sections are for damage only, and the ``core`` takes the whole ship with it.

Options: ``cell_m`` (the body's grid, 1.5 m) and ``body_triangles``; and ``core/capital.build``'s (``spacing``, ``atlas_px``,
``detail_px``).
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import shadow_battlecrab_body as source
from ..parts import shadow_battlecrab_hull as hull
from ..styles import shadow_battlecrab as look

ASSET_ID, ASSET_ID_1500, ASSET_ID_2000 = "shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000"
SCALE = {ASSET_ID: 1.0, ASSET_ID_1500: 1.5, ASSET_ID_2000: 2.0}
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
SPAN_M = hull.SPAN_M
ATLAS_PX = 2048  # the atlas holds one black and the bake's shading: the pattern is the shader's

# The blast that takes the whole ship: a placeholder of the right order until the game side sets the hull's points.
CORE_BLAST_J = 5.0e6 * 4000.0
NOTES = ("sections[].blast_energy_j: a placeholder until the ship's hull points are set",
         "surfaces[].shadow_skin: lengths in the authored frame; the material adds the piece's origin (skin_origin)")
SECTIONS = (
    cap.Section("crown", "bridge", 0.20),
    cap.Section("core", "reactor", 0.28, CORE_BLAST_J),
    cap.Section("spines_r", "structure", 0.06),  # and its port twin, spines_l; so every "_r" below
    cap.Section("arm_r", "structure", 0.05),
    cap.Section("claws_r", "structure", 0.05),
    cap.Section("legs_r", "structure", 0.10),
)
# The limbs stand far apart: joined hulls may not bridge the open space between them.
BUDGET = col.Budget(max_shapes=120, max_hull_points=32, max_excess_m=6.0)
# Above and behind, in spans: the framework's place goes by the length, and this hull is more than twice as wide as it is long.
CHASE_ANCHOR_SPANS = (0.0, 0.5, 1.1)
BRIDGE = (0.0, 106.0, 300.0)  # over the crown, at 1 000 m


@functools.lru_cache(maxsize=4)
def _drawn(cell_m: float, body_triangles: int) -> tuple[cp.Module, ...]:
    """The hull's modules at 1 000 m: all three ships are these, so they are drawn once."""
    paint = look.style().style
    return tuple(hull.modules(paint.material("hull"), paint.material("hull_dark"), cell_m, body_triangles))


def modules(asset_id: str = ASSET_ID, cell_m: float = hull.CELL_M, body_triangles: int = hull.BODY_TRIANGLES) -> list[cp.Module]:
    """Every module in its place and section (center modules and the starboard one of each pair)."""
    return [hull.scaled(m, SCALE[asset_id]) for m in _drawn(cell_m, body_triangles)]


def skin(asset_id: str = ASSET_ID) -> look.ShadowSkin:
    """The skin's numbers on this hull: the veins light up round the place the ball forms."""
    ball = next(h for m in _drawn(hull.CELL_M, hull.BODY_TRIANGLES) for h in m.hardpoints if h.name == "collapse_ball")
    at = tuple(round(float(c), 3) for c in ball.position)
    return dataclasses.replace(look.SKIN, glow_origin=at).grown(SCALE[asset_id])


def spec(asset_id: str = ASSET_ID, cell_m: float = hull.CELL_M, body_triangles: int = hull.BODY_TRIANGLES) -> cap.CapitalSpec:
    k = SCALE[asset_id]
    return cap.CapitalSpec(
        asset_id=asset_id,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=tuple(modules(asset_id, cell_m, body_triangles)),
        sections=SECTIONS,
        style=look.style(skin(asset_id)),
        bridge=cap.Pose(tuple(k * c for c in BRIDGE)),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),),
        collision=BUDGET,
        cover_tolerance_m=k * 3.0,
        cover_reach_m=k * 8.0,
        notes=NOTES,
    )


def missing() -> str:
    """Why the assets cannot be built here, or an empty string."""
    return source.missing()


def _build(asset_id: str, ctx: BuildContext) -> AssetOutputs:
    out = cap.build(spec(asset_id, float(ctx.option("cell_m", hull.CELL_M)), int(ctx.option("body_triangles", hull.BODY_TRIANGLES))), ctx)
    path = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(path.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = [round(SCALE[asset_id] * SPAN_M * share, 3) for share in CHASE_ANCHOR_SPANS]
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    return out


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the 1 000 m battlecrab into ``ctx.out_dir``."""
    return _build(ASSET_ID, ctx)


def build_1500(ctx: BuildContext) -> AssetOutputs:
    """Generate the 1 500 m battlecrab into ``ctx.out_dir``."""
    return _build(ASSET_ID_1500, ctx)


def build_2000(ctx: BuildContext) -> AssetOutputs:
    """Generate the 2 000 m battlecrab into ``ctx.out_dir``."""
    return _build(ASSET_ID_2000, ctx)


__all__ = ["ASSET_ID", "ASSET_ID_1500", "ASSET_ID_2000", "GENERATOR_VERSION", "SCALE", "SECTIONS", "SHIP_CLASS", "SPAN_M", "build", "build_1500",
           "build_2000", "missing", "modules", "skin", "spec"]

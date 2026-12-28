"""``ea_asteroid_base`` (185 m wide): the Earth Alliance's asteroid base in its military form, on the capital framework
(``core/capital.py``; docs/assets-capital/ships/ea_asteroid_base.md). The mining colony on the same rock is ``ea_asteroid_colony.py``.

A rock with three towers, five fighter bays a Starfury can fly through from end to end, and a shuttle bay aft. The rock and the towers are
a print model's (``parts/ea_asteroid_base_source.py``); the bays, doors and hinges are built to its measures
(``parts/ea_asteroid_base_works.py``). It is moored: it has no engines.

``ea_asteroid_base_turret`` is the gun on its towers, the Omega's turret made smaller (``parts/ea_asteroid_base_guns.py``).

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.far_levels import FarLevel
from ..parts import capital_gun_rigs as rigs
from ..parts import ea_asteroid_base as base
from ..parts import ea_asteroid_base_guns as guns
from ..parts import ea_asteroid_base_paint as paint
from ..parts import ea_asteroid_base_source as source
from ..styles.ea_asteroid_base import MILITARY, ROCK_TILE, ea_asteroid_base

ASSET_ID = "ea_asteroid_base"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
COLLISION = col.Budget(max_shapes=100, max_excess_m=6.5)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 9.0
COVER_SPACING_M = 3.0  # the rock's skin is a hundred thousand samples at the build's own spacing, and its shapes many
FAR_LEVELS = (FarLevel(cells=192, triangles=5000),)  # its grid is counted along the ship's length, and this one is the shortest way through it
BRIDGE = (10.0, 71.2, -39.5)  # at the front windows of the top tower


def spec_of(form: str, asset_id: str, version: int, notes: tuple[str, ...]) -> cap.CapitalSpec:
    """Either form as the framework builds it."""
    military = form == MILITARY
    style = ea_asteroid_base(form)
    modules, pieces = base.modules(military), base.pieces(military)
    rock = [p.name for p in pieces if p.name != cap.HULL_PIECE]
    return cap.CapitalSpec(
        asset_id=asset_id,
        generator_version=version,
        ship_class=SHIP_CLASS,
        modules=modules,
        sections=base.sections(military),
        style=style,
        bridge=cap.Pose(BRIDGE),
        pieces=pieces,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        markings=paint.markings(form, [m.name for m in modules], 1.0 / style.skin.tile.mean()),
        fine_meshes={name: (base.fine(), base.FINE_REACH_M) for name in rock},
        piece_tiles={name: ROCK_TILE for name in rock},
        piece_surface={name: {"coat": {"share": 0.0, "roughness": 1.0}} for name in rock},
        far_care=base.far_care(),
        far_levels=FAR_LEVELS,
        mass_off_axis=True,
        origin=(0.0, 0.0),
        notes=("a station: moored, without engines", *notes),
    )


def spec() -> cap.CapitalSpec:
    return spec_of(MILITARY, ASSET_ID, GENERATOR_VERSION, ("its five fighter bays are open at both ends", "the turrets are the model their mounts' `rig` names; the hull holds only the seats they stand on"))


def missing() -> str:
    """Why the source model cannot be read here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the base into ``ctx.out_dir``."""
    return build_spec(spec(), ctx)


def build_spec(made: cap.CapitalSpec, ctx: BuildContext) -> AssetOutputs:
    return cap.build(made, dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))


def build_rig(form: str, ctx: BuildContext) -> AssetOutputs:
    """A form's turret, a model of its own."""
    military, look = form == MILITARY, ea_asteroid_base(form)
    return rigs.write_rig(ctx, guns.rig(military, look.style), look.style, look.surface["coat"], guns.rig_shapes(military), backs=not military)  # the freighters' turret has no underside


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the base's turret into ``ctx.out_dir``."""
    return build_rig(MILITARY, ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "SHIP_CLASS", "build", "build_rig", "build_spec", "build_turret", "missing", "spec", "spec_of"]

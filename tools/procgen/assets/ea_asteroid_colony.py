"""``ea_asteroid_colony`` (185 m wide): the mining colony on the rock of the Earth asteroid base (``ea_asteroid_base.py``), in the mining
transport's paint. Its fighter bays were never dug and it has no tower ahead; the shuttle bay is the same.

The rock's maps and stone tile are the military base's own files, so the game holds them once however many of either stand in a scene: this
build makes the rock alike, then names the base's files and drops its own copies.

Options: as the base's.
"""

from __future__ import annotations

from ..core import capital as cap
from ..core.context import AssetOutputs, BuildContext
from ..core.shared_maps import use_maps_of
from ..parts import ea_asteroid_base as rock
from ..styles.ea_asteroid_base import COLONY, ROCK_TILE
from . import ea_asteroid_base as base

ASSET_ID = "ea_asteroid_colony"
GENERATOR_VERSION = 1
SHIP_CLASS = base.SHIP_CLASS
SHARED = (rock.ROCK, ROCK_TILE.name)  # what the files it shares are named for


def spec() -> cap.CapitalSpec:
    return base.spec_of(COLONY, ASSET_ID, GENERATOR_VERSION, ("its fighter bays are shut by the rock itself", "the rock's maps are ea_asteroid_base's"))


missing = base.missing


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the colony into ``ctx.out_dir``."""
    return use_maps_of(base.build_spec(spec(), ctx), base.ASSET_ID, SHARED)


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the colony's turret, the freighters' own, into ``ctx.out_dir``."""
    return base.build_rig(COLONY, ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "SHIP_CLASS", "build", "build_turret", "missing", "spec"]

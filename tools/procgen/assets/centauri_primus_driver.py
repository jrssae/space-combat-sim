"""``centauri_primus_driver`` (1 670 m): the Centauri Primus with a mass driver under its bow (docs/assets-capital/ships/centauri_primus_driver.md).

The hull is ``centauri_primus``'s own, faces, paint, lights and frame, with the driver of the same source model added
(``parts/centauri_primus_driver.py``) as a piece and a damage section of its own that can be shot off. Its drums fill the places of the two
small turrets under the forward arms, so this ship has six turrets of the Primus's eight.

``hardpoints.json`` has one key more, ``mass_driver``: the lamps on both drums in the order they run, the cradle and the way out.

Options: as ``centauri_primus``.
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

import numpy as np

from ..core import capital as cap
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import centauri_primus_driver as driver
from ..parts import centauri_primus_guns as guns
from ..styles.centauri_primus_driver import centauri_primus_driver, marks
from . import centauri_primus as primus

ASSET_ID = "centauri_primus_driver"
GENERATOR_VERSION = 1
SHIP_CLASS = primus.SHIP_CLASS
DRIVER_ATLAS_PX = 1024
# The Primus's body frame, so what is written about its hull (its dock, its guns, the camera) holds for this ship too: (y, z).
ORIGIN = (0.0744, 840.3591)
PRIMUS_POINTS, DRIVER_POINTS = 42000.0, 3000.0  # the hull's points stay what they are; the driver brings its own
NO_ROOM_FOR = tuple(guns.mount_name(guns.SMALL, -1, side) for side in "rl")


def sections() -> tuple[cap.Section, ...]:
    whole = PRIMUS_POINTS + DRIVER_POINTS
    kept = tuple(dataclasses.replace(s, hull_share=s.hull_share * PRIMUS_POINTS / whole) for s in primus.SECTIONS)
    return (*kept, cap.Section(driver.SECTION, "structure", DRIVER_POINTS / whole, piece=driver.PIECE))


PIECES = (*primus.PIECES, cap.PieceSpec(driver.PIECE, DRIVER_ATLAS_PX, pivot=(0.0, driver.DRUM_Y, driver.CRADLE[2]), fixed=True, backs=True))


def _without_the_covered(m: cp.Module) -> cp.Module:
    """A module of the Primus without the turrets, and their seats, whose places the drums take."""
    left = tuple(h for h in m.hardpoints if h.name.removeprefix("seat_") not in NO_ROOM_FOR)
    return m if len(left) == len(m.hardpoints) else dataclasses.replace(m, hardpoints=left)


@functools.lru_cache(maxsize=1)
def modules() -> tuple[cp.Module, ...]:
    """The Primus's modules and the driver's."""
    return (*map(_without_the_covered, primus.modules()), *driver.modules(centauri_primus_driver().style))


def spec() -> cap.CapitalSpec:
    base = primus.spec()
    return dataclasses.replace(
        base,
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        modules=modules(),
        sections=sections(),
        style=centauri_primus_driver(),
        pieces=PIECES,
        origin=ORIGIN,
        markings=(*base.markings, *driver.markings(*marks())),
        notes=(*base.notes, "the mass driver is a piece that does not move; its rock is one of the game's asteroids"),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return primus.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship into ``ctx.out_dir``."""
    out = primus.finish(cap.build(spec(), ctx), ctx, ASSET_ID)
    path = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    points = json.loads(path.read_text(encoding="utf-8"))
    points["mass_driver"] = driver.geometry(np.array(out.manifest["centroid_offset"]))
    path.write_text(json.dumps(points, indent=2) + "\n", encoding="utf-8", newline="\n")
    return out


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "ORIGIN", "PIECES", "SHIP_CLASS", "build", "missing", "modules", "sections", "spec"]

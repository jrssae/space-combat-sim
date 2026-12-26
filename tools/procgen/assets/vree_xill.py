"""``vree_xill`` (500 m): the Vree Xill-class cruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/vree_xill.md). A capital by its budget class: two of its
pieces are as wide as the ship, and each has an atlas of its own.

The structure is ``parts/vree_xill_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/vree_xill``) closed, rounded and cut into sections, with its collision, its battery and its drive. This file names the
damage sections and the turning pieces and adds the running lights. The built asset keeps the model's license (docs/third-party.md,
"Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the bow): a saucer. A fixed dome, belly plate and rim; between them the
**drive** ring, whose lanes are the gravity drive's light, turns one way, and under the belly the **hub** with the battery turns the
other. Its fifteen cannons all point straight down, so it fights with its belly to the enemy and hits nothing level with it or above.

Sections: the bridge (the dome's top), the reactor (the rest of the fixed middle), the rim's four quarters, the drive ring's top and
belly halves (an engine each) and the battery.

No options of its own (``spacing``, ``atlas_px``, ``detail_px``: ``core/capital.build``).
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import vree_xill_hull as hull
from ..parts import vree_xill_marks as marks
from ..parts import vree_xill_source as source
from ..styles.vree_xill import xill_style

ASSET_ID = "vree_xill"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = source.LENGTH_M
ATLAS_PX, DRIVE_ATLAS_PX, HUB_ATLAS_PX = 4096, 4096, 1024

UPRIGHT = (0.0, 1.0, 0.0)
# Turning speeds (rad/s) about the upright, a positive one clockwise as seen from below. Placeholders until they are judged in the game.
DRIVE_SPIN, HUB_SPIN = -0.12, 0.35
PIECES = (
    cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),
    cap.PieceSpec(hull.DRIVE_PIECE, DRIVE_ATLAS_PX, (0.0, 0.0, source.MIDDLE_Z), UPRIGHT, DRIVE_SPIN),
    cap.PieceSpec(hull.HUB_PIECE, HUB_ATLAS_PX, (0.0, -60.0, source.MIDDLE_Z), UPRIGHT, HUB_SPIN),
)

REACTOR_BLAST_J = 5.0e6 * 6000.0  # docs/assets-capital.md, "Sections, mounts and blasts": 5e6 J a point of D0
SECTIONS = (
    cap.Section("bridge", "bridge", 0.10),
    cap.Section("reactor", "reactor", 0.16, REACTOR_BLAST_J),
    cap.Section("rim_fore_r", "structure", 0.13),  # and its port twin, as every section named _r
    cap.Section("rim_aft_r", "structure", 0.13),
    cap.Section("drive_top", "engine", 0.06, piece=hull.DRIVE_PIECE),
    cap.Section("drive_belly", "engine", 0.06, piece=hull.DRIVE_PIECE),
    cap.Section("battery", "structure", 0.10, piece=hull.HUB_PIECE),
)
BUDGET = col.Budget(max_shapes=16, max_hull_points=32)
BRIDGE = (0.0, 78.0, 250.0)  # over the dome's dish

BEACON = (1.0, 0.22, 0.05)
LAMP_M, LAMP_RANGE_M = 1.6, 250.0
UP, AHEAD, AFT = (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)


def _outermost(turn_deg: float) -> tuple[float, float, float]:
    """The rim's farthest corner within two degrees of a bearing from the bow."""
    p = hull.bodies()["rim"][0][..., :3].reshape(-1, 3)
    near = np.abs((hull.bearing(p) - turn_deg + 180.0) % 360.0 - 180.0) < 2.0
    best = p[near][np.argmax(source.reach(p[near]))]
    return tuple(round(float(c), 3) for c in best)


def light_modules() -> list[cp.Module]:
    """The running lights every hull has: green and red on the rim's flanks, white on the dome, a beacon astern."""

    def lamp(name: str, role: str, color: tuple[float, float, float], where: tuple[float, float, float], way: tuple[float, float, float], section: str) -> cp.Module:
        module = fittings.lamp(name, role, color, LAMP_RANGE_M, LAMP_M)
        return module.mounted(where, way, AHEAD if way == UP else UP).in_section(section).on_side(cp.LONE)

    top = max(float(faces[..., 1].max()) for faces, _ in (hull.bodies()["top_dish"], hull.bodies()["core"]))
    return [
        lamp("light_starboard", "starboard", (0.05, 1.0, 0.1), _outermost(90.0), (1.0, 0.0, 0.0), "rim_aft_r"),
        lamp("light_port", "port", (1.0, 0.05, 0.03), _outermost(-90.0), (-1.0, 0.0, 0.0), "rim_aft_l"),
        lamp("light_top", "top", (1.0, 1.0, 1.0), (0.0, top - 0.2, source.MIDDLE_Z), UP, "bridge"),
        lamp("light_stern", "beacon", BEACON, _outermost(180.0), AFT, "rim_aft_r"),
    ]  # fmt: skip


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return (*hull.modules(xill_style().style), *light_modules())


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=xill_style(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=BUDGET,
        cover_tolerance_m=8.0,
        cover_reach_m=36.0,
        markings=marks.markings(),
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Xill into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]

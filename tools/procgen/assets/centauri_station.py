"""``centauri_station``: a civilian station on the capital framework (``core/capital.py``; docs/assets-capital/ships/centauri_station.md).
Unarmed, and it stays where it is put.

The structure is ``parts/centauri_station_hull.py``: the source model's own shells ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/centauri_station``), repaired and thinned, with windows, rails and small machinery added. The paint is this project's own scheme. The
built asset keeps the model's license (docs/third-party.md, "Reference-derived data").

Sections: the upper masts (the bridge), the upper and the lower plates with their machinery, each a fore and an aft half, the lit belt,
the reactor in the middle and the lower masts. The long tubes are antennas.

No options of its own (``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px``: ``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels, far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import centauri_station_hull as hull
from ..parts import centauri_station_source as source
from ..styles.centauri_station import station_style

ASSET_ID = "centauri_station"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 4096
REACTOR_BLAST_J = 5.0e6 * 3000.0  # docs/assets-capital.md, "Sections, mounts and blasts"
SECTIONS = (
    cap.Section("bridge", "bridge", 0.06),
    cap.Section("upper_fore", "structure", 0.15),
    cap.Section("upper_aft", "structure", 0.15),
    cap.Section("belt", "habitat", 0.20),
    cap.Section("reactor", "reactor", 0.08, REACTOR_BLAST_J),
    cap.Section("lower_fore", "structure", 0.15),
    cap.Section("lower_aft", "structure", 0.15),
    cap.Section("lower_masts", "structure", 0.06),
)
COLLISION = col.Budget(max_shapes=32, max_hull_points=32)
COVER_TOLERANCE_M, COVER_REACH_M, COVER_SPACING_M = 8.0, 36.0, 6.0
# The station is 1.63 times as tall as it is long, and a far grid counts its cells along the length: this many put the usual 384 on its height.
FAR_CELLS = 236
RED, GREEN = (1.0, 0.05, 0.03), (0.05, 1.0, 0.1)
LAMP_M, LAMP_RANGE_M, TIP_RADIUS_M = 1.6, 250.0, 1.8
BRIDGE_ABOVE_M = 4.0  # the view from its bridge: this far over the upper masts' foot


def _tips() -> list[tuple[np.ndarray, float]]:
    """The far end of every rod mast, and which way it points along y."""
    out = []
    for name, tris in hull.shells():
        if name == "mast":
            p = tris.reshape(-1, 3)
            way = 1.0 if p[:, 1].mean() > 0.0 else -1.0
            end = p[np.abs(p[:, 1] - (p[:, 1] * way).max() * way) < 0.5]
            out.append((end.mean(axis=0), way))
    return out


def light_modules() -> list[cp.Module]:
    """The running lamps on the belt's sides."""
    belt = np.concatenate([t for n, t in hull.shells() if n == "belt"]).reshape(-1, 3)

    def lamp(name: str, role: str, color: tuple[float, float, float], out: tuple[float, float, float]) -> cp.Module:
        way = np.array(out)
        at = belt[np.argmax(belt @ way)]
        return fittings.lamp(name, role, color, LAMP_RANGE_M, LAMP_M).mounted(at, out, (0.0, 1.0, 0.0)).in_section("belt").on_side(cp.LONE)

    return [
        lamp("light_starboard", "starboard", GREEN, (1.0, 0.0, 0.0)), lamp("light_port", "port", RED, (-1.0, 0.0, 0.0)), lamp("light_stern", "beacon", RED, (0.0, 0.0, 1.0)),
    ]  # fmt: skip


def tip_points(way: float) -> tuple[cp.Hardpoint, ...]:
    """A small red light past the tip of each mast that points this way."""
    tips = [at for at, w in _tips() if w == way]
    return tuple(fittings.tip_light(f"mast_{'up' if way > 0.0 else 'down'}_{k}", at, (0.0, way, 0.0), RED, TIP_RADIUS_M) for k, at in enumerate(tips))


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    masts = {"bridge_mast": 1.0, "lower_masts_mast": -1.0}
    own = [dataclasses.replace(m, hardpoints=tip_points(masts[m.name])) if m.name in masts else m for m in hull.modules(station_style().style)]
    return (*own, *light_modules())


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    top = max(float(t[..., 1].max()) for n, t in hull.shells() if n == "plate")
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=station_style(),
        bridge=cap.Pose((0.0, top + BRIDGE_ABOVE_M, 0.0)),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),),
        collision=COLLISION,
        far_care=far_mesh.FarCare(backs=True),
        far_levels=(far_level(),),
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        origin=(0.0, source.MIDDLE_Z),
        notes=("unarmed; it has no engines and stays where it is put", "the paint, windows, rails and small machinery are this project's own, not the source model's"),
    )


def far_level() -> far_levels.FarLevel:
    """The far mesh, with the masts as they are: the thinning would wear them down by a third."""
    masts = [t.reshape(-1, 3) for n, t in hull.shells() if n == "mast"]
    return far_levels.FarLevel(cells=FAR_CELLS, kept=tuple((tuple(p.min(axis=0) - 0.1), tuple(p.max(axis=0) + 0.1)) for p in masts))


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the station into ``ctx.out_dir``."""
    return cap.build(spec(), dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]

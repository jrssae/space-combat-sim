"""``ea_aegis`` (400 m over its heat exchangers): the Earth Alliance's Aegis defense platform, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/ea_aegis.md), and the two parts that turn on it, ``ea_aegis_turret`` and ``ea_aegis_pod``.

It is automated: no crew, no escape pods. It holds a post in space (``src/capital/capital_post.gd``) with small thrusters and turns its whole
hull to aim the big gun.

Sections: the gun, the collar (its command center), the body with the reactor, the two pods' mounts (magazines), the waist with the tanks,
the foot with the booms, and the three heat exchangers, which cool the reactor (``src/capital/capital_overheat.gd``).

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import capital_gun_rigs as rigs
from ..parts import ea_aegis_guns as guns
from ..parts import ea_aegis_hull as hull
from ..parts.ea_aegis_solids import SPAN_M, UNIT_M, place, polar, way
from ..styles.centauri import _lin
from ..styles.ea_aegis import BLUE_LIGHT, COAT, ea_aegis, gun_style, markings

ASSET_ID, TURRET_ID, POD_ID = "ea_aegis", guns.TURRET_ID, guns.POD_ID
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 2048
BLAST_J = 5.0e6 * 400.0  # the reactor's; the tanks and each pod's magazine have a share of it
SECTIONS = (
    cap.Section("gun", "structure", 0.16),
    cap.Section("collar", "bridge", 0.12),
    cap.Section("body", "reactor", 0.22, BLAST_J),
    cap.Section("pod_port", "magazine", 0.07, 0.35 * BLAST_J),
    cap.Section("pod_starboard", "magazine", 0.07, 0.35 * BLAST_J),
    cap.Section("waist", "fuel", 0.08, 0.35 * BLAST_J),
    cap.Section("foot", "structure", 0.10),
    *(cap.Section(f"exchanger_{k}", "structure", 0.06) for k in (1, 2, 3)),
)
BRIDGE = tuple(float(v) for v in place(polar(15.5, 60.0, 58.0)))  # over the shoulder beside the big gun, looking ahead
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, high_quality_color=True),)
COLLISION = col.Budget(max_shapes=28, max_excess_m=3.0)
COVER_TOLERANCE_M, COVER_REACH_M = 3.0, 12.0
FAR_LEVELS = (far_levels.FarLevel(lengths=12.0, triangles=4000, cells=200), far_levels.FarLevel(lengths=40.0, triangles=1000, cells=110, suffix="far2"))
WHITE, BLUE = _lin(0xF2F0FF), _lin(BLUE_LIGHT)


def _jets(foot: bool) -> list[cp.Hardpoint]:
    """The small thrusters: four on the foot that burn aft, or the four on the waist that burn round it."""
    out = []
    size = round(hull.JET_R * UNIT_M, 3)
    params = {"radius_m": size, "throat": cp.throat(round(0.9 * size, 3), round(0.9 * size, 3), 0.8, round(0.5 * size, 3))}
    at = lambda p: tuple(float(v) for v in place(p))  # noqa: E731
    for k, bearing in enumerate(hull.JET_BEARINGS):
        if foot:
            out.append(cp.Hardpoint(f"jet_foot_{k + 1}", cp.JET, at(polar(hull.JET_FOOT[0], bearing, hull.JET_FOOT[1])), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), params))
            continue
        burns = hull.jet_side(k)
        mouth = polar(hull.JET_WAIST[0], bearing, hull.JET_WAIST[1]) + hull.JET_ASIDE * burns
        out.append(cp.Hardpoint(f"jet_waist_{k + 1}", cp.JET, at(mouth), (float(burns[0]), -float(burns[1]), 0.0), (0.0, 0.0, -1.0), params))
    return out


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module carries."""
    if key == "gun":
        return [guns.cannon_point()]
    if key == "collar":
        return guns.turret_points()
    if key == "stud_port":
        return guns.pod_points("port")
    if key == "stud_starboard":
        return guns.pod_points("starboard")
    if key in ("foot", "waist_marks"):
        return _jets(key == "foot")
    if key == "rods":
        ends = ((90.0, (0.0, 1.0, 0.0)), (270.0, (0.0, -1.0, 0.0)))
        return [fittings.tip_light(f"rod_{k + 1}", place(polar(hull.ROD_END, bearing, hull.STUD_Z)), out, WHITE, 1.6, 0.4, blink=True) for k, (bearing, out) in enumerate(ends)]
    if key == "body_marks":
        out = []
        for k, (r, bearing, z) in enumerate(hull.BLUE_LAMPS):
            d = way(bearing)
            out.append(fittings.tip_light(f"blue_lamp_{k + 1}", place(polar(r + 0.9, bearing, z)), (-float(d[0]), float(d[1]), 0.0), BLUE, 7.0 if k == 0 else 5.5, 0.6))
        return out
    return []


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(ea_aegis().style, _points))


def modules() -> list[cp.Module]:
    """Every module in its section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=ea_aegis(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("automated: no crew and no escape pods", "the plasma turrets and the missile pods are the models their mounts' `rig` names; the hull holds only their seats",
               "outlines after Badhaircut55's Aegis kit, CC BY-NC-SA (docs/third-party.md)"),
        markings=markings(),
        far_levels=FAR_LEVELS,
        origin=(0.0, 0.0),
    )  # fmt: skip


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the platform into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate a plasma turret into ``ctx.out_dir``."""
    style = gun_style()
    return rigs.write_rig(ctx, guns.turret_rig(style), style, COAT, guns.turret_shapes())


def build_pod(ctx: BuildContext) -> AssetOutputs:
    """Generate a missile pod into ``ctx.out_dir``."""
    style = gun_style()
    return rigs.write_rig(ctx, guns.pod_rig(style), style, COAT, guns.pod_shapes())


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "PIECES", "POD_ID", "SECTIONS", "SHIP_CLASS", "SPAN_M", "TURRET_ID", "build", "build_pod", "build_turret", "modules", "spec"]

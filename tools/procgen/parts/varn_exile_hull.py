"""The exile ship's hull as capital modules: its source model's own faces (``parts/varn_exile_source.py``) in damage sections, with the
collision, the guns, and the drives laid out on the measured shells.

Authored frame: x to starboard, y up, z aft from the bow; meters. The ship is a cage of long hulls and tanks round an open middle. Each of
its four corners has an inner hull with a hood of light guns and an outer hull with a twin plasma gun, each ending in a drive; a bridge
joins the two upper corners, another the two lower ones.

It comes apart into three ships (:data:`PIECES`): the upper half, the lower starboard corner, and the lower port corner with the lower
bridge. No module and no section lies in two of them, and every shell is closed, so each piece is whole by itself.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from . import varn_exile_charts as charts_of_shell
from . import varn_exile_paint as paint
from . import varn_exile_source as source
from .brakiri_avioki_hull import _hull, _mesh

LENGTH_M = 950.0
PLASMA, LIGHT = "exile_plasma", "exile_light_gun"
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
MODULES = ("upper_bridge", "upper_core", "upper_hull_r", "upper_gun_r", "lower_bridge", "lower_hull_r", "lower_gun_r")  # each its own section
CORNERS = ("upper", "lower")
# The sections of each of the three ships it comes apart into: A, B and C.
PIECES: dict[str, tuple[str, ...]] = {
    "upper": ("upper_bridge", "upper_core", "upper_hull_r", "upper_hull_l", "upper_gun_r", "upper_gun_l"),
    "corner": ("lower_hull_r", "lower_gun_r"),
    "bridge": ("lower_hull_l", "lower_gun_l", "lower_bridge"),
}
SWING_DEG = 60.0  # a hood's light guns swing this far each way: they stand ahead of everything else on the ship
DRIVE_SHARE = 0.125  # eight alike
LEAST_M2 = 1e-3  # a smaller face is a seam of the model's
# The shells with a collision hull of their own: the big ones, and the guns, which stand out ahead of the rest.
SOLID_KINDS, SOLID_M = ("hull", "tank", "small_tank", "bridge_head", "hood", "light_barrel", "barrel"), 55.0
RAIL_M = 100.0  # and any strut or rail at least this long
# Small shells that share one hull: the drive hangs far behind the rest, and the plasma gun's housing round its barrels.
WHOLE = {"drive": ("drive_ball", "drive_cage", "drive_rod"), "gun_housing": ("gun_housing",)}


def _part_of(module: str, kind: str = "") -> list[tuple[dict, np.ndarray]]:
    return [(e, soup) for e, soup in source.shells() if e["module"] == module and kind in ("", e["kind"])]


def _box(soup: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    points = soup[..., :3].reshape(-1, 3)
    return points.min(axis=0), points.max(axis=0)


def _shapes(module: str) -> list[col.Shape]:
    """A convex hull round each of the module's big shells; the struts between them are inside those or too small to feel."""
    out = []
    for e, soup in _part_of(module):
        lo, hi = _box(soup)
        size = float((hi - lo).max())
        if size > (SOLID_M if e["kind"] in SOLID_KINDS else RAIL_M) and e["kind"] != "windows":
            out.append(_hull(f"{module}_{e['id']}", soup))
    for name, kinds in WHOLE.items():
        own = [soup for e, soup in _part_of(module) if e["kind"] in kinds]
        if own:
            out.append(_hull(f"{module}_{name}", np.concatenate(own)))
    return out


# --- the hardpoints ---------------------------------------------------------------------------------------------------------------------
def _r(values: Sequence[float]) -> tuple[float, ...]:
    return tuple(round(float(v), 3) for v in values)


def _barrels(module: str, kind: str) -> tuple[np.ndarray, np.ndarray]:
    """The boxes of the module's barrels of one kind, lowest first."""
    boxes = sorted((_box(soup) for _, soup in _part_of(module, kind)), key=lambda b: (b[0][1], b[0][0]))
    return np.array([b[0] for b in boxes]), np.array([b[1] for b in boxes])


def plasma_points(module: str) -> list[cp.Hardpoint]:
    """A corner's twin gun, locked ahead: one shot between its two barrels, as in the show. The four corners' shots meet at a point on the
    bow's line: level, they would pass over and under anything less than 750 m tall."""
    lo, hi = _barrels(module, "barrel")
    at = _r((0.5 * (lo[:, 0].min() + hi[:, 0].max()), 0.5 * (lo[:, 1].min() + hi[:, 1].max()), hi[:, 2].max()))
    name = module.removesuffix("_gun_r")
    params = {"weapon": PLASMA, "traverse_deg": 0.0, "elevation_deg": [0.0, 0.0], "barrel_m": round(float(at[2] - lo[:, 2].min()), 3), "barrels": 1}
    return [cp.Hardpoint(f"plasma_{name}_seat_r", cp.SEAT, at, AHEAD, UP, {}), crossing.locked_ahead(cp.Hardpoint(f"plasma_{name}_r", cp.TURRET, at, AHEAD, UP, params), at_point=True)]


def light_points(module: str) -> list[cp.Hardpoint]:
    """A hood's light guns: the two rods on its flanks, one battery."""
    lo, hi = _barrels(module, "light_barrel")
    out = []
    for k, side in enumerate(("in", "out")):
        at = _r((0.5 * (lo[k, 0] + hi[k, 0]), 0.5 * (lo[k, 1] + hi[k, 1]), hi[k, 2]))
        name = f"light_{module.removesuffix('_hull_r')}_{side}"
        params = {"weapon": LIGHT, "traverse_deg": SWING_DEG, "elevation_deg": [-SWING_DEG, SWING_DEG], "barrel_m": round(float(hi[k, 2] - lo[k, 2]), 3), "barrels": 1}
        out += [cp.Hardpoint(f"{name}_seat_r", cp.SEAT, at, AHEAD, UP, {}), cp.Hardpoint(f"{name}_r", cp.TURRET, at, AHEAD, UP, params)]
    return out


def engine_point(module: str) -> cp.Hardpoint:
    """The drive at the after end of the module's long hull."""
    ((_, ball),) = _part_of(module, "drive_ball")
    lo, hi = _box(ball)
    middle = 0.5 * (lo + hi)
    return cp.Hardpoint(f"drive_{module}", cp.ENGINE, _r((middle[0], middle[1], hi[2])), AHEAD, UP, {"share": DRIVE_SHARE, "radius_m": round(0.5 * float(hi[0] - lo[0]), 3)})


def _points(module: str) -> list[cp.Hardpoint]:
    if module.endswith("_gun_r"):
        return [*plasma_points(module), engine_point(module)]
    return [*light_points(module), engine_point(module)] if module.endswith("_hull_r") else []


@functools.lru_cache(maxsize=8)
def soup_of(module: str) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """A module's faces as drawn, each one's material, and its place on the atlas (its chart and its corners there). A bridge stands on
    the middle line: both its halves are drawn."""
    soups, roles, charts, uvs, count = [], [], [], [], 0
    for e, whole in _part_of(module):
        if e["kind"] == "windows":
            continue  # the model's wide window bars: the rows are painted
        at = whole[..., :3]
        cross = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
        soup = whole[0.5 * np.sqrt((cross * cross).sum(axis=1)) > LEAST_M2]
        chart, uv = charts_of_shell.charted(soup[..., :3])
        for own, face_uv in [(soup, uv)] if module.endswith("_r") else [(soup, uv), (source.mirrored(soup), uv[:, ::-1] * (-1.0, 1.0))]:
            soups.append(own)
            roles.append(paint.role(e, own))
            charts.append(chart + count)
            uvs.append(face_uv)
            count += int(chart.max()) + 1
    return np.concatenate(soups), np.concatenate(roles), np.concatenate(charts), np.concatenate(uvs)


def _drawn(module: str, s: Style) -> Mesh:
    soup, role, chart, uv = soup_of(module)
    mesh = _mesh(soup, role, s)
    if len(mesh.faces) != len(soup):
        raise ValueError(f"{module}: {len(soup) - len(mesh.faces)} faces without an area")
    return dataclasses.replace(mesh, face_uv=uv, face_chart=chart)


@functools.lru_cache(maxsize=1)
def collision() -> dict[str, tuple[col.Shape, ...]]:
    out = {}
    for module in MODULES:
        shapes = _shapes(module)
        if not module.endswith("_r"):
            shapes += [_hull(f"{s.name}_port", np.asarray(s.points).reshape(-1, 1, 3) * (-1.0, 1.0, 1.0)) for s in shapes]
        out[module] = tuple(shapes)
    return out


def modules(s: Style) -> list[cp.Module]:
    """Every module in its section of the same name; the framework makes the port twins."""
    out = []
    for name in MODULES:
        mesh = _drawn(name, s)
        part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
        out.append(cp.Module(part, collision()[name], tuple(_points(name)), None, cp.RIGHT if name.endswith("_r") else cp.LONE, 1.0, name, cp.SKIN_HULL, True))
    return out


__all__ = ["CORNERS", "LENGTH_M", "LIGHT", "MODULES", "PIECES", "PLASMA", "SWING_DEG", "collision", "engine_point", "light_points", "modules", "plasma_points", "soup_of"]

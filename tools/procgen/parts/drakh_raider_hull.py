"""The Drakh raider's hull as capital modules: its source model's own faces (``parts/drakh_raider_source.py``) with the damage sections,
the collision, the bow gun and the marks laid out on the measured table (``parts/drakh_raider_data``;
docs/assets-capital/ships/drakh_raider.md).

Authored frame: x to starboard, y up, z aft from the nose; meters. The ship's own axis lies at y -5, and the blades, the ridges, the scoops
and the knobs stand five times round it. The body is one shell, cut at its waist and shaded across the cut. There is no engine, nozzle,
bay, window or running light: the ship is its own drive, and its teal lights (``parts/drakh_raider_paint.py``) are what the drive shows.
"""

from __future__ import annotations

import functools
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..styles import Style
from . import Part
from . import capital as cp
from . import drakh_raider_paint as paint
from . import drakh_raider_source as source
from .brakiri_avioki_hull import _hull, _mesh

LENGTH_M = 200.0
WAIST_M = 92.0  # where the body is cut into its neck and its after part
GUN = "drakh_raider_beam"  # one teal beam with bright pulses that travel along it
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
# The part of each name: which places round the ship's axis it is drawn at. The port ones are the starboard ones' twins.
PLACES = {"top": 0, "low_r": 3, "high_r": 4}
SECTION_OF = {"dome": "nose", "hood": "nose", "knob": "nose", "neck": "neck", "scoop": "neck", "body": "core", "ridge": "core", "stern": "stern"}
ROLE_OF = {"dome": "canopy_glass", "hood": "stripe", "knob": "canopy_frame", "neck": "hull_panel", "body": "hull_panel", "scoop": "hull_dark", "slat": "barrel", "ridge": "hazard",
           "stern": "hazard_dark", "blade": "hull"}
# The collision: a part's faces cut at these planes (z), a convex hull round what lies in each cell. The scoops and the ridges lie so
# close to the body that they share its cells.
CUTS: dict[str, tuple[float, ...]] = {"hood": (22.0,), "neck": (58.0, 76.0), "body": (112.0, 135.0), "stern": (186.6,)}
BLADE_CUTS = (92.0, 107.0, 122.0, 136.0, 148.0)  # the forward tine
ROOT_FROM_Z, ROOT_CUTS = 147.0, (24.0, 37.5)  # and the root behind it, cut at these heights off the axis


def _sliced(soup: np.ndarray, places: Sequence[float], axis: int = 2) -> list[np.ndarray]:
    out = []
    for at in places:
        out.append(source.clipped(soup, axis, at, False))
        soup = source.clipped(soup, axis, at, True)
    return [*out, soup]


@functools.lru_cache(maxsize=1)
def _blade_cells() -> tuple[np.ndarray, ...]:
    """The top blade's cells: its tine in lengths and its root in heights, so the gap between the tine and the body stays open."""
    whole = source.drawn("blade")
    tine, root = source.clipped(whole, 2, ROOT_FROM_Z, False), source.clipped(whole, 2, ROOT_FROM_Z, True)
    return (*_sliced(tine, BLADE_CUTS[:-1]), *_sliced(root, [source.AXIS_Y_M + r for r in ROOT_CUTS], axis=1))


def _shapes(kind: str, name: str, soup: np.ndarray, turn: int) -> list[col.Shape]:
    cells = [source.turned(c, turn) for c in _blade_cells()] if kind == "blade" else _sliced(soup, CUTS.get(kind, ()))
    return [_hull(f"{name}_{k}", c) for k, c in enumerate(cells) if len(c) > 3]


def _module(kind: str, name: str, soup: np.ndarray, s: Style, turn: int = 0, points: Sequence[cp.Hardpoint] = (), roles: np.ndarray | None = None) -> cp.Module:
    roles = np.full(len(soup), ROLE_OF[kind], dtype=object) if roles is None else roles
    lit = paint.driven(kind, soup[..., :3].mean(axis=1))
    mesh = _mesh(soup, np.where(lit, "drive_dome" if kind == "dome" else "drive", roles), s)
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    section = name if kind == "blade" else SECTION_OF[kind]
    return cp.Module(part, tuple(_shapes(kind, name, soup, turn)), tuple(points), None, cp.RIGHT if name.endswith("_r") else cp.LONE, 1.0, section, cp.SKIN_NONE)


def nose_points() -> list[cp.Hardpoint]:
    """The one gun, whose beam leaves the dome's tip straight ahead: its seat is the dome the model shows."""
    at = (0.0, float(source.table()["points"]["nose"][1]), -0.05)
    beam = cp.Hardpoint("nose_beam", cp.BEAM, at, AHEAD, UP, {"aperture_m": 1.0, "weapon": GUN})
    return [cp.Hardpoint("nose_seat", cp.SEAT, at, AHEAD, UP, {}), crossing.locked_ahead(beam)]


def modules(s: Style) -> list[cp.Module]:
    """Every module in its section: the middle ones, the top one of each five and the starboard ones, whose twins the framework makes."""
    whole = source.drawn("body")
    neck, body = source.clipped(whole, 2, WAIST_M, False), source.clipped(whole, 2, WAIST_M, True)
    out = [_module("dome", "dome", source.drawn("dome"), s, points=nose_points()), _module("hood", "hood", source.drawn("hood"), s),
           _module("neck", "neck", neck, s), _module("body", "body", body, s), _module("stern", "stern", source.drawn("stern"), s)]
    for place, turn in PLACES.items():
        scoop, slat = source.drawn("scoop", turn), source.drawn("slat", turn)
        roles = np.array([ROLE_OF["scoop"]] * len(scoop) + [ROLE_OF["slat"]] * len(slat), dtype=object)
        out += [_module("knob", f"knob_{place}", source.drawn("knob", turn), s, turn),
                _module("scoop", f"scoop_{place}", np.concatenate([scoop, slat]), s, turn, roles=roles),
                _module("ridge", f"ridge_{place}", source.drawn("ridge", turn), s, turn)]
        points = [cp.Hardpoint("carrier_grip", cp.SEAT, tuple(source.table()["points"]["grip"]), UP, AHEAD, {"role": "grip"})] if place == "top" else []
        out.append(_module("blade", f"blade_{place}", source.drawn("blade", turn), s, turn, points))
    return out


__all__ = ["GUN", "LENGTH_M", "PLACES", "modules", "nose_points"]

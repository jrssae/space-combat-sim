"""The hull of the two Drazi cruisers, the Sunhawk and the Warbird, as capital modules: a source model's own faces
(``parts/drazi_hawk_source.py``) in damage sections, with the collision, the guns' and racks' seats, the drive and the maneuvering jets laid
out on the measured table. What differs between the two is in a :class:`Hawk`: the model, the parts of the stern, the paint by face.

Authored frame: x to starboard, y up, z aft from the nose; meters. Places are written for a ship of 197 m and scaled to the length.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from .brakiri_avioki_hull import _hull, _mesh, _sliced
from .drazi_hawk_source import HawkSource

PLAN_M = 197.0
BEAM, PLASMA, MISSILE = "drazi_particle_beam", "drazi_plasma_medium", "drazi_missile"
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
CLEAR_M = 0.05  # a muzzle stands this far ahead of its barrel's rim
# The fuselage is one shell, cut into the nose, the waist with the racks and the after body.
WAIST_Z, AFTER_Z = 62.0, 95.0
# Each part's module: its section. A name that ends in _r has a port twin.
SECTION_OF = {"nose": "nose", "canopy": "bridge", "racks": "waist", "waist_fins": "after", "claws": "stern", "bulb": "stern", "pod_low": "pod_low",
              "pod_r": "pod_r", "wing_r": "wing_r", "gun_pod_r": "gun_pod_r"}  # fmt: skip
# The collision: a shell's faces cut at these planes (axis, places), a convex hull round what lies in each cell, by part and by the shell's
# faces in the model. A shell not named is one hull.
Cuts = dict[tuple[str, int], tuple[tuple[int, tuple[float, ...]], ...]]
CUTS: Cuts = {
    ("wing_r", 786): ((0, (12.0, 20.0)), (2, (90.0, 116.0))),
    ("gun_pod_r", 494): ((0, (58.0,)),),
    ("pod_low", 818): ((2, (95.0, 115.0)),),
}
FUSELAGE_CUTS = {"nose": (12.0, 30.0), "waist": (72.0,), "after": (113.0, 128.0)}
LEAST_SHELL_M = 4.0  # a shell shorter than this carries no collision of its own


def plain_role(part: str, soup: np.ndarray) -> np.ndarray:
    """The unpainted ship: the bulb is the drive's, the rest hull."""
    return np.full(len(soup), "drive" if part == "bulb" else "hull", dtype=object)


@dataclasses.dataclass(frozen=True, eq=False)
class Hawk:
    """One of the two ships."""

    source: HawkSource
    cuts: Cuts
    role: Callable[[str, np.ndarray], np.ndarray] = plain_role  # each face's paint, by the part it is of and where it lies
    panes: Callable[[str, np.ndarray], np.ndarray] | None = None  # which faces of the bulb are its windows, drawn as a module of their own
    skin: str = cp.SKIN_NONE
    charts: Callable[[Mesh], Mesh] = lambda mesh: mesh  # how a module's mesh is unwrapped

    @property
    def length_m(self) -> float:
        return float(self.source.table()["length_m"])

    @property
    def unit(self) -> float:
        return self.length_m / PLAN_M


def _module(hawk: Hawk, name: str, section: str, soups: Sequence[np.ndarray], shapes: Sequence[col.Shape], s: Style, points: Sequence[cp.Hardpoint] = (),
            role: str = "") -> cp.Module:  # fmt: skip
    soup = np.concatenate(soups)
    mesh = hawk.charts(_mesh(soup, np.full(len(soup), role, dtype=object) if role else np.concatenate([hawk.role(name, own) for own in soups]), s))
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, tuple(shapes), tuple(points), None, cp.RIGHT if name.endswith("_r") else cp.LONE, 1.0, section, hawk.skin, bool(shapes))


def _cells(hawk: Hawk, part: str, faces: int, soup: np.ndarray) -> list[np.ndarray]:
    cells = [soup]
    for axis, places in hawk.cuts.get((part, faces), ()):
        cells = [c for cell in cells for c in _sliced(cell, axis, [p * hawk.unit for p in places])]
    return [c for c in cells if len(c) > 3]


def _shapes(hawk: Hawk, part: str) -> list[col.Shape]:
    counts = [e["faces"] for e in hawk.source.table()["shells"] if e["part"] == part and e["faces"] > 2]
    out = []
    for k, (faces, soup) in enumerate(zip(counts, hawk.source.shells()[part], strict=True)):
        if float(np.ptp(soup[..., :3].reshape(-1, 3), axis=0).max()) >= LEAST_SHELL_M * hawk.unit:
            out += [_hull(f"{part}_{k}_{n}", c) for n, c in enumerate(_cells(hawk, part, faces, soup))]
    return out


# --- the hardpoints -----------------------------------------------------------------------------------------------------------------
def _muzzle(barrel: dict) -> tuple[float, float, float]:
    x, y, z = barrel["muzzle"]
    return x, y, z - CLEAR_M


def _barrels(hawk: Hawk, housing: str) -> list[dict]:
    return [b for b in hawk.source.table()["barrels"] if b["housing"] == housing]


def _seat(name: str, at: Sequence[float], way: Sequence[float] = AHEAD, up: Sequence[float] = UP) -> cp.Hardpoint:
    return cp.Hardpoint(name, cp.SEAT, at, way, up, {})


def beam_points(hawk: Hawk) -> list[cp.Hardpoint]:
    """The three fuselage barrels, one weapon: its mount at the low one, on the middle line, and the tips of the other two."""
    port, low, starboard = (_muzzle(b) for b in _barrels(hawk, "fuselage"))
    mount = cp.Hardpoint("main_beam", cp.BEAM, (0.0, *low[1:]), AHEAD, UP, {"aperture_m": 1.1 * hawk.unit, "weapon": BEAM, "more_tips": [starboard, port]})
    return [crossing.locked_ahead(mount), _seat("beam_seat_low", low), _seat("beam_seat_starboard", starboard), _seat("beam_seat_port", port)]


def plasma_points(hawk: Hawk) -> list[cp.Hardpoint]:
    """The starboard gun pod's two barrels, each a gun locked ahead."""
    out = []
    for name, barrel in zip(("low", "high"), [b for b in _barrels(hawk, "gun_pod") if b["muzzle"][0] > 0.0], strict=True):
        x, y, z = _muzzle(barrel)
        length = round(barrel["back_z"] - z, 3)
        params = {"weapon": PLASMA, "traverse_deg": 0.0, "elevation_deg": [0.0, 0.0], "barrel_m": length, "barrels": 1}
        out += [crossing.locked_ahead(cp.Hardpoint(f"plasma_{name}_r", cp.TURRET, (x, y, barrel["back_z"]), AHEAD, UP, params)),
                _seat(f"plasma_seat_{name}_r", (x, y, barrel["back_z"]))]
    return out


def rack_points(hawk: Hawk) -> list[cp.Hardpoint]:
    """The twelve racks round the waist, each a launcher whose rounds leave straight out from the ship's axis."""
    out = []
    for k, rack in enumerate(hawk.source.table()["racks"]):
        x, y = rack["out"]
        way = (x, y, 0.0)
        out += [cp.Hardpoint(f"rack_{k + 1}", cp.MISSILE, rack["at"], way, AHEAD, {"weapon": MISSILE, "cells": [1, 1], "cell_m": round(2.0 * hawk.unit, 3)}),
                _seat(f"rack_seat_{k + 1}", rack["at"], way, AHEAD)]
    return out


def jet_points(hawk: Hawk, side: str) -> list[cp.Hardpoint]:
    """The two nozzles of the starboard pod (``r``) or of the one under the hull (``low``)."""
    near = (lambda x: x > 14.0 * hawk.unit) if side == "r" else (lambda x: abs(x) < 14.0 * hawk.unit)
    out = []
    for k, jet in enumerate([j for j in hawk.source.table()["jets"] if near(j["mouth"][0])]):
        r = jet["radius"]
        params = {"radius_m": r, "throat": cp.throat(round(0.9 * r, 3), round(0.9 * r, 3), 0.8, round(0.5 * r, 3))}
        out.append(cp.Hardpoint(f"jet_{side}_{k + 1}" if side != "r" else f"jet_r_{k + 1}", cp.JET, jet["mouth"], AHEAD, UP, params))
    return out


def drive_point(hawk: Hawk) -> cp.Hardpoint:
    """The gravity drive in the stern bulb: the whole push, at its after end."""
    low, high = np.array(hawk.source.table()["bulb"]).reshape(2, 3)
    middle = 0.5 * (low + high)
    return cp.Hardpoint("drive", cp.ENGINE, (0.0, round(float(middle[1]), 3), round(float(high[2]), 3)), AHEAD, UP, {"share": 1.0, "radius_m": round(0.25 * float(high[0] - low[0]), 3)})


@functools.lru_cache(maxsize=2)
def _fuselage(hawk: Hawk) -> dict[str, np.ndarray]:
    whole = hawk.source.shells()["fuselage"][0]
    nose, waist, after = _sliced(whole, 2, (WAIST_Z * hawk.unit, AFTER_Z * hawk.unit))
    return {"nose": nose, "waist": waist, "after": after}


def modules(hawk: Hawk, s: Style) -> list[cp.Module]:
    """Every module in its section; the framework makes the port twins."""
    points = {"nose": beam_points(hawk), "racks": rack_points(hawk), "gun_pod_r": plasma_points(hawk), "pod_r": jet_points(hawk, "r"), "pod_low": jet_points(hawk, "low"), "bulb": [drive_point(hawk)]}
    out = []
    for section, soup in _fuselage(hawk).items():
        cells = _sliced(soup, 2, [p * hawk.unit for p in FUSELAGE_CUTS[section]])
        out.append(_module(hawk, f"fuselage_{section}", section, [soup], [_hull(f"fuselage_{section}_{k}", c) for k, c in enumerate(cells)], s))
    shells = hawk.source.shells()
    for part, section in SECTION_OF.items():
        if part not in shells:
            continue
        soups = shells[part]
        if part == "bulb" and hawk.panes is not None:
            lit = [hawk.panes(part, soup) for soup in soups]
            out.append(_module(hawk, "windows", section, [soup[own] for soup, own in zip(soups, lit, strict=True)], (), s, role="drive"))
            soups = [soup[~own] for soup, own in zip(soups, lit, strict=True)]
        out.append(_module(hawk, part, section, soups, _shapes(hawk, part), s, points.get(part, ())))
    return out


__all__ = ["AHEAD", "BEAM", "CUTS", "MISSILE", "PLAN_M", "PLASMA", "SECTION_OF", "UP", "Hawk", "modules", "plain_role"]

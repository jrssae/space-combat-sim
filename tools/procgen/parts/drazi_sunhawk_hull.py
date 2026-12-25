"""The Drazi Sunhawk's hull as capital modules: its source model's own faces (``parts/drazi_sunhawk_source.py``) in damage sections, with
the collision, the guns' and racks' seats, the drive and the maneuvering jets laid out on the measured table
(``parts/drazi_sunhawk_data``; docs/assets-capital/ships/drazi_sunhawk.md).

Authored frame: x to starboard, y up, z aft from the nose; meters. Places are written for a ship of 197 m and scaled with ``LENGTH_M``.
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
from . import drazi_sunhawk_source as source
from .brakiri_avioki_hull import _hull, _mesh, _sliced

LENGTH_M = float(source.table()["length_m"])
UNIT = LENGTH_M / 197.0
BEAM, PLASMA, MISSILE = "drazi_particle_beam", "drazi_plasma_medium", "drazi_missile"
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
CLEAR_M = 0.05  # a muzzle stands this far ahead of its barrel's rim
# The fuselage is one shell, cut into the nose, the waist with the racks and the after body.
WAIST_Z, AFTER_Z = 62.0 * UNIT, 95.0 * UNIT
# Each part's module: its section and whether it has a port twin.
SECTION_OF = {"nose": "nose", "canopy": "bridge", "racks": "waist", "waist_fins": "after", "claws": "stern", "bulb": "stern", "pod_low": "pod_low",
              "pod_r": "pod_r", "wing_r": "wing_r", "gun_pod_r": "gun_pod_r"}  # fmt: skip
# The collision: a shell's faces cut at these planes (axis, places), a convex hull round what lies in each cell, by part and by the shell's
# faces in the model. A shell not named is one hull; the small ones of a part that lie on a bigger one share its hull (``LOOSE``).
CUTS: dict[tuple[str, int], tuple[tuple[int, tuple[float, ...]], ...]] = {
    ("bulb", 4702): ((2, (165.0,)),),
    ("wing_r", 786): ((0, (12.0, 20.0)), (2, (90.0, 116.0))),
    ("gun_pod_r", 494): ((0, (58.0,)),),
    ("pod_low", 818): ((2, (95.0, 115.0)),),
}
CLAW_CUTS = (2, (143.0, 152.0, 164.0, 178.0))
FUSELAGE_CUTS = {"nose": (12.0, 30.0), "waist": (72.0,), "after": (113.0, 128.0)}
LEAST_SHELL_M = 4.0  # a shell shorter than this carries no collision of its own


def _role(part: str) -> str:
    return "drive" if part == "bulb" else "hull"


def _module(name: str, section: str, soups: Sequence[np.ndarray], shapes: Sequence[col.Shape], s: Style, role: str = "hull",
            points: Sequence[cp.Hardpoint] = ()) -> cp.Module:
    soup = np.concatenate(soups)
    mesh = _mesh(soup, np.full(len(soup), role, dtype=object), s)
    part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, tuple(shapes), tuple(points), None, cp.RIGHT if name.endswith("_r") else cp.LONE, 1.0, section, cp.SKIN_NONE)


def _cells(part: str, faces: int, soup: np.ndarray) -> list[np.ndarray]:
    cells = [soup]
    for axis, places in ((CLAW_CUTS,) if part == "claws" else CUTS.get((part, faces), ())):
        cells = [c for cell in cells for c in _sliced(cell, axis, [p * UNIT for p in places])]
    return [c for c in cells if len(c) > 3]


def _shapes(part: str, name: str) -> list[col.Shape]:
    counts = [e["faces"] for e in source.table()["shells"] if e["part"] == part and e["faces"] > 2]
    out = []
    for k, (faces, soup) in enumerate(zip(counts, source.shells()[part], strict=True)):
        if float(np.ptp(soup[..., :3].reshape(-1, 3), axis=0).max()) >= LEAST_SHELL_M * UNIT:
            out += [_hull(f"{name}_{k}_{n}", c) for n, c in enumerate(_cells(part, faces, soup))]
    return out


# --- the hardpoints -----------------------------------------------------------------------------------------------------------------
def _muzzle(barrel: dict) -> tuple[float, float, float]:
    x, y, z = barrel["muzzle"]
    return x, y, z - CLEAR_M


def _barrels(housing: str) -> list[dict]:
    return [b for b in source.table()["barrels"] if b["housing"] == housing]


def _seat(name: str, at: Sequence[float], way: Sequence[float] = AHEAD, up: Sequence[float] = UP) -> cp.Hardpoint:
    return cp.Hardpoint(name, cp.SEAT, at, way, up, {})


def beam_points() -> list[cp.Hardpoint]:
    """The three fuselage barrels, one weapon: its mount at the low one, on the middle line, and the tips of the other two."""
    port, low, starboard = (_muzzle(b) for b in _barrels("fuselage"))
    mount = cp.Hardpoint("main_beam", cp.BEAM, (0.0, *low[1:]), AHEAD, UP, {"aperture_m": 1.1 * UNIT, "weapon": BEAM, "more_tips": [starboard, port]})
    return [crossing.locked_ahead(mount), _seat("beam_seat_low", low), _seat("beam_seat_starboard", starboard), _seat("beam_seat_port", port)]


def plasma_points() -> list[cp.Hardpoint]:
    """The starboard gun pod's two barrels, each a gun locked ahead."""
    out = []
    for name, barrel in zip(("low", "high"), [b for b in _barrels("gun_pod") if b["muzzle"][0] > 0.0], strict=True):
        x, y, z = _muzzle(barrel)
        length = round(barrel["back_z"] - z, 3)
        params = {"weapon": PLASMA, "traverse_deg": 0.0, "elevation_deg": [0.0, 0.0], "barrel_m": length, "barrels": 1}
        out += [crossing.locked_ahead(cp.Hardpoint(f"plasma_{name}_r", cp.TURRET, (x, y, barrel["back_z"]), AHEAD, UP, params)),
                _seat(f"plasma_seat_{name}_r", (x, y, barrel["back_z"]))]
    return out


def rack_points() -> list[cp.Hardpoint]:
    """The twelve racks round the waist, each a launcher whose rounds leave straight out from the ship's axis."""
    out = []
    for k, rack in enumerate(source.table()["racks"]):
        x, y = rack["out"]
        way = (x, y, 0.0)
        out += [cp.Hardpoint(f"rack_{k + 1}", cp.MISSILE, rack["at"], way, AHEAD, {"weapon": MISSILE, "cells": [1, 1], "cell_m": round(2.0 * UNIT, 3)}),
                _seat(f"rack_seat_{k + 1}", rack["at"], way, AHEAD)]
    return out


def jet_points(side: str) -> list[cp.Hardpoint]:
    """The two nozzles of the starboard pod (``r``) or of the one under the hull (``low``)."""
    near = (lambda x: x > 14.0 * UNIT) if side == "r" else (lambda x: abs(x) < 14.0 * UNIT)
    out = []
    for k, jet in enumerate([j for j in source.table()["jets"] if near(j["mouth"][0])]):
        r = jet["radius"]
        params = {"radius_m": r, "throat": cp.throat(round(0.9 * r, 3), round(0.9 * r, 3), 0.8, round(0.5 * r, 3))}
        out.append(cp.Hardpoint(f"jet_{side}_{k + 1}" if side != "r" else f"jet_r_{k + 1}", cp.JET, jet["mouth"], AHEAD, UP, params))
    return out


def drive_point() -> cp.Hardpoint:
    """The gravity drive in the stern bulb: the whole push, at its after end."""
    low, high = np.array(source.table()["bulb"]).reshape(2, 3)
    middle = 0.5 * (low + high)
    return cp.Hardpoint("drive", cp.ENGINE, (0.0, round(float(middle[1]), 3), round(float(high[2]), 3)), AHEAD, UP, {"share": 1.0, "radius_m": round(0.25 * float(high[0] - low[0]), 3)})


@functools.lru_cache(maxsize=1)
def _fuselage() -> dict[str, np.ndarray]:
    whole = source.shells()["fuselage"][0]
    nose, waist, after = _sliced(whole, 2, (WAIST_Z, AFTER_Z))
    return {"nose": nose, "waist": waist, "after": after}


def modules(s: Style) -> list[cp.Module]:
    """Every module in its section; the framework makes the port twins."""
    points = {"nose": beam_points(), "racks": rack_points(), "gun_pod_r": plasma_points(), "pod_r": jet_points("r"), "pod_low": jet_points("low"), "bulb": [drive_point()]}
    out = []
    for section, soup in _fuselage().items():
        cells = _sliced(soup, 2, [p * UNIT for p in FUSELAGE_CUTS[section]])
        out.append(_module(f"fuselage_{section}", section, [soup], [_hull(f"fuselage_{section}_{k}", c) for k, c in enumerate(cells)], s))
    for part, section in SECTION_OF.items():
        out.append(_module(part, section, source.shells()[part], _shapes(part, part), s, _role(part), points.get(part, ())))
    return out


__all__ = ["BEAM", "LENGTH_M", "MISSILE", "PLASMA", "UNIT", "modules"]

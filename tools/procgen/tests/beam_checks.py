"""Every beam a capital hull fires starts on the hull as drawn: on a lens, a bulb or a dish, never in the space beside it. A hull is checked
by its modules, unbuilt."""

from __future__ import annotations

import unittest
from collections.abc import Iterator, Sequence

import numpy as np

from tools.procgen.core.floating import point_distance
from tools.procgen.parts import capital as cp

OFF_M = 1.0  # how far a muzzle may stand off the nearest face
# Hulls whose lenses are a known way off, and no farther than this; a hull that is put right leaves the table. The battlecrab's front beam
# starts off its skin on purpose: its mouth lies in a notch, and from the skin the body would block most of its swing. The Victory's start
# in the middle of open barrels, whose rims stand round them, and so does the Warlock's upper cannon's. The Vorlon transport's starts in the
# open, midway between its prongs' tips, and so does the heavy cruiser's, between its claws'. The Warlock's boom cannon starts inside its funnel, just clear of the slanted bottom a shot from on
# it would touch. The Aegis's starts in the middle of its open barrel. The Jastat's lenses lie on the domes of its turrets, which are not
# the hull's own faces.
JASTAT_LENSES = tuple(f"laser_{blade}_{level}" for blade in ("ahead", "port", "starboard", "port_aft", "starboard_aft") for level in ("over", "under"))
KNOWN_M = {"ea_aegis": {"cannon": 7.2}, "narn_jastat": dict.fromkeys(JASTAT_LENSES, 20.5), "ea_hyperion": {"particle_r": 2.1, "particle_l": 2.1}, "ea_omega": {"beam_fore_r": 2.2, "beam_fore_l": 2.2},
           "shadow_battlecrab": {"beam_a": 15.5}, "vorlon_destroyer": {"main_beam": 2.6}, "vorlon_heavy_cruiser": {"main_beam": 150.5}, "ea_warlock": {"cannon_boom": 1.8, "cannon_upper": 2.2},
           "isa_victory": {**{f"beam_{place}_{side}": 2.8 for place in ("slit", "low") for side in "rl"}, "big_gun": 2.6,
                           **{f"beam_stern_{place}_{side}": 1.7 for place in ("high", "low") for side in "rl"}}}


def muzzles(points: Sequence[cp.Hardpoint]) -> Iterator[tuple[str, np.ndarray]]:
    """Each tip a beam is drawn from: a mount's own, its twin's, and those of more barrels. A beam on a turret, or one that rides turning guns, starts
    at their barrel, not on the hull."""
    for h in points:
        if h.kind == cp.BEAM and "turret" not in h.params and "rides" not in h.params:
            yield h.name, h.position
            if "twin" in h.params:
                yield f"{h.name} twin", np.asarray(h.params["twin"], dtype=float)
            for k, tip in enumerate(h.params.get("more_tips", ())):
                yield f"{h.name} tip {k + 2}", np.asarray(tip, dtype=float)


def off_the_hull(modules: Sequence[cp.Module]) -> dict[str, float]:
    """How far each beam muzzle of a hull (every module, port twins too) stands from the nearest face it draws (m)."""
    at = dict(muzzles([h for m in modules for h in m.hardpoints]))
    if not at:
        return {}
    faces = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in modules if len(m.part.mesh.faces)])
    return {name: point_distance(p, faces) for name, p in at.items()}


def check(test: unittest.TestCase, asset_id: str, modules: Sequence[cp.Module]) -> int:
    """Holds a hull to it; how many muzzles it has."""
    known, off = KNOWN_M.get(asset_id, {}), off_the_hull(modules)
    for name, distance in off.items():
        with test.subTest(hull=asset_id, muzzle=name):
            test.assertLessEqual(distance, known.get(name, OFF_M), "a beam starts beside the ship")
            test.assertFalse(name in known and distance <= OFF_M, "on the hull now: take it off the table")
    return len(off)

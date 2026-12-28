"""The Centauri blockade platform's guns: a ring that turns all the way round its cap, with an arm on either side and a pod at each arm's end
that tilts up and down. A pod holds one pulse cannon above and one below its axle, so the four fire side by side as one mount.

It is a model of its own (``capital_gun_rigs.py``), and both pods tilt as one about the line through their axles. Its frame: x to its right,
y up, z aft along its barrels, its origin the middle of the ring.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import grid_turret_kit as kit
from .centauri_platform_solids import RING_M, Solids
from .centauri_primus_hull import mesh_of

WEAPON, MOUNT, RIG_ID, RIG_VERSION = "centauri_platform_pulse", "ring_guns", "centauri_blockade_platform_ring", 1
OUT, HALF = 1.52, 0.36  # from the ring's middle to a pod's axle, and from the axle to a cannon, in ring radii
AXLE_UP = 0.02  # the axles' height over the ring's middle
MUZZLE, BORE = 0.22, 0.040  # how far a muzzle lies ahead of the axle, and its half width
TILT_DEG = (-60.0, 60.0)
MEET_M = 150.0  # the four bolts meet at the target, but no nearer than this
PIN = (0.0, AXLE_UP * RING_M, 0.0)
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it


@functools.lru_cache(maxsize=1)
def ring() -> Solids:
    """What only turns: the pale ring and an arm to either side. The guns look ahead (+x of the solids' frame), the arms lie to port and
    starboard."""
    s = Solids()
    s.hoop([(0.960, -0.030), (1.020, -0.030), (1.032, -0.014), (1.032, 0.022), (1.010, 0.036), (0.950, 0.050)], "rim", 72)
    for side in (1.0, -1.0):
        s.box((0.0, side * 1.02, 0.0), (0.12, 0.09, 0.065), "arm")
        s.box((0.0, side * 1.06, 0.055), (0.05, 0.05, 0.03), "steel")
        s.loft([[(x, side * 1.05, z) for x, z in ((0.075, -0.05), (0.075, 0.06), (-0.075, 0.06), (-0.075, -0.05))],
                [(x, side * 1.46, z) for x, z in ((0.05, -0.03), (0.05, 0.065), (-0.05, 0.065), (-0.05, -0.03))]], "arm")  # fmt: skip
        s.rod((0.0, side * 1.40, AXLE_UP), (0.0, side * 1.50, AXLE_UP), 0.060, "steel", 14)
    return s


def _pod(s: Solids, side: float) -> None:
    """One pod about its axle: the upright bar, its two cannons, and the pale sensor tube inboard."""
    out = side * OUT
    s.rod((0.0, out - 0.10 * side, 0.0), (0.0, out + 0.10 * side, 0.0), 0.085, "steel", 14)
    inboard = side * (OUT - 0.165)
    s.rod((-0.06, inboard, 0.0), (0.13, inboard, 0.0), 0.045, "frame", 14)
    s.rod((0.10, inboard, 0.0), (0.134, inboard, 0.0), 0.032, "bore", 12)
    s.rod((0.0, inboard, 0.0), (0.0, out, 0.0), 0.030, "arm", 8)
    s.loft([[(x, out + y, z) for x, y in ((-back, -wide), (-back, wide), (front, wide), (front, -wide))]
            for z, back, front, wide in ((-HALF, 0.075, 0.045, 0.055), (0.0, 0.09, 0.06, 0.07), (HALF, 0.075, 0.045, 0.055))], "arm")  # fmt: skip
    for z in (-0.24, -0.14, 0.14, 0.24):
        s.box((0.055, out, z), (0.02, 0.045, 0.022), "steel")
    for up in (1.0, -1.0):
        z = up * HALF
        barrel = [(0.055, -0.17), (0.085, -0.10), (0.090, 0.02), (0.080, 0.05), (0.080, 0.14), (0.092, 0.155), (0.092, 0.20), (0.070, MUZZLE)]
        s.lathe(barrel, "barrel", 18, (0.0, out, z), (1.0, 0.0, 0.0))
        s.rod((MUZZLE - 0.03, out, z), (MUZZLE + 0.002, out, z), BORE, "bore", 12)
        s.box((-0.03, out, z + 0.09 * up), (0.09, 0.03, 0.03), "steel")
        s.rod((-0.10, out, z + 0.07 * up), (-0.06, out, z + 0.19 * up), 0.012, "spike", 6, 0.004)


@functools.lru_cache(maxsize=1)
def pods() -> Solids:
    """What tilts too, about the axles (the origin here): both pods."""
    s = Solids()
    for side in (1.0, -1.0):
        _pod(s, side)
    return s


def muzzles() -> tuple[tuple[float, float, float], ...]:
    """The four muzzles in the tilting frame, meters."""
    return tuple((x * OUT * RING_M, y * HALF * RING_M, -MUZZLE * RING_M) for x in (-1.0, 1.0) for y in (1.0, -1.0))


def rig(style: Style) -> kit.Rig:
    """The guns' model: the ring turns, the pods tilt too."""
    drawn = [mesh_of(np.concatenate(s.soup), np.concatenate(s.roles), style) for s in (ring(), pods())]
    turns = kit.Node(kit.YAW, (("ring", drawn[0]),))
    tilts = kit.Node(kit.PITCH, (("pods", drawn[1].transformed(np.eye(3), PIN)),), kit.YAW, PIN)
    return kit.Rig(RIG_ID, RIG_VERSION, (turns, tilts), PIN, muzzles(), volley=4, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=BORE * RING_M, atlas_px=1024, panel_m=4.0,
                   extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The guns' collision by piece: each cannon and each pod's bar about the axles, and the two arms."""
    a = 2.0 * np.pi * np.arange(10) / 10
    tilting, turning = [], []
    for k, (x, y, z) in enumerate(muzzles()):
        r = 0.090 * RING_M
        tilting.append(col.hull(f"cannon_{k}", np.array([(x + r * np.cos(q), y + r * np.sin(q), w) for q in a for w in (z + MUZZLE_CLEAR_M, 0.17 * RING_M)])))
    for name, sign in (("left", -1.0), ("right", 1.0)):
        x = sign * OUT * RING_M
        half = np.array([0.075, HALF, 0.085]) * RING_M
        tilting.append(col.box(f"bar_{name}", (x, 0.0, 0.0), tuple(2.0 * half)))
        turning.append(col.box(f"arm_{name}", (sign * 1.22 * RING_M, 0.0, 0.0), (0.48 * RING_M, 0.11 * RING_M, 0.15 * RING_M)))
    return {rigs.TILTING: tuple(tilting), rigs.TURNING: tuple(turning)}


def points() -> list[cp.Hardpoint]:
    """The one mount, with its seat in the ring's middle."""
    at, ahead, up = (0.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
    arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(TILT_DEG)}
    params = {"weapon": WEAPON, "barrels": 4, "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": RIG_ID, "rig_up": list(up), "arc": arc, "barrel_m": round(MUZZLE * RING_M, 3), "meet_m": MEET_M}
    return [cp.Hardpoint(MOUNT, cp.TURRET, at, ahead, up, params), cp.Hardpoint(f"seat_{MOUNT}", cp.SEAT, at, ahead, up)]


__all__ = ["HALF", "MOUNT", "MUZZLE", "OUT", "PIN", "RIG_ID", "TILT_DEG", "WEAPON", "muzzles", "pods", "points", "rig", "ring", "shapes"]

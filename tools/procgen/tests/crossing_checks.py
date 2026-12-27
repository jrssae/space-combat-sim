"""What a hull with crossing guns is held to: its built mounts opt in, share one nearest crossing, and no shot turned as far as
that crossing touches the drawn hull, checked with rays of its own beside the build's sweep (``core/crossing.py``). A shot turned
a little past a mount's own limit must touch, or the rays would prove nothing."""

from __future__ import annotations

import math
import unittest
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from tools.procgen.core import crossing
from tools.procgen.core.capital import HULL_PIECE
from tools.procgen.core.glb import read_glb

TURNS, ROUND, PAST_RAD = 24, 8, math.radians(1.0)
LIP_M = 0.01  # the muzzle's own rim lies in its plane, but for the rounding of the files
ROTOR_DEG = range(0, 360, 15)


def _triangles(path: Path) -> np.ndarray:
    return np.concatenate([p.positions[p.indices.reshape(-1, 3)] for p in read_glb(path).primitives]).astype(float)


def _drawn(folder: Path, manifest: Mapping[str, Any], hp: Mapping[str, Any]) -> tuple[np.ndarray, list[tuple[np.ndarray, list[float], list[float]]]]:
    """The hull as built and its rotating pieces (at rest, their pivots and axes), in the body frame."""
    pieces = manifest["pieces"]
    rotors = [(_triangles(folder / pieces[r["piece"]]["mesh"]["file"]) + np.array(r["pivot"]), r["pivot"], r["axis"]) for r in hp["rotors"]]
    return _triangles(folder / pieces[HULL_PIECE]["mesh"]["file"]), rotors


def touches(muzzle: np.ndarray, turn: float, radius: float, spread: float, triangles: np.ndarray, clear: float = crossing.MUZZLE_CLEAR_M) -> bool:
    """Whether a shot turned ``turn`` (rad) toward the middle plane meets a triangle: its middle line and lines round its edge."""
    inward = -1.0 if muzzle[0] > 0.0 else 1.0
    ahead = np.array([inward * math.sin(turn), 0.0, -math.cos(turn)])
    side, up = np.array([math.cos(turn), 0.0, inward * math.sin(turn)]), np.array([0.0, 1.0, 0.0])
    a, e1, e2 = triangles[:, 0], triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0]
    for k in range(ROUND + 1):
        out = np.zeros(3) if k == ROUND else side * math.cos(math.tau * k / ROUND) + up * math.sin(math.tau * k / ROUND)
        way, start = ahead + math.tan(spread) * out, muzzle + radius * out
        p = np.cross(way, e2)
        det = (e1 * p).sum(1)
        inv = np.divide(1.0, det, out=np.zeros_like(det), where=np.abs(det) > 1e-12)
        s = start - a
        u, q = (s * p).sum(1) * inv, np.cross(s, e1)
        v, t = (q @ way) * inv, (e2 * q).sum(1) * inv
        if bool(((np.abs(det) > 1e-12) & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > clear)).any()):
            return True
    return False


def check(test: unittest.TestCase, folder: Path, manifest: Mapping[str, Any], hp: Mapping[str, Any], names: Sequence[str], limited: Sequence[str]) -> None:
    """``names`` are the mounts that must cross; ``limited`` those the hull itself keeps from crossing nearer."""
    mounts = [w for w in hp["weapons"] if w.get(crossing.OPT_IN)]
    test.assertEqual(sorted(w["name"] for w in mounts), sorted(names))
    test.assertEqual(crossing.not_crossing(hp["asset_id"], hp["weapons"]), [])
    nearest = {w[crossing.NEAREST] for w in mounts}
    test.assertEqual(len(nearest), 1, "both sides cross together")
    ship = nearest.pop()
    test.assertGreaterEqual(ship, -manifest["aabb_min"][2] - 1.0, "never behind the bow")
    hull, rotors = _drawn(folder, manifest, hp)
    outlines = [(crossing.spun(tris, pivot, axis), pivot) for tris, pivot, axis in rotors]
    turned = [hull] + [_turned(tris, pivot, math.radians(d)) for tris, pivot, _ in rotors for d in ROTOR_DEG]
    for w in mounts:
        (radius, spread), clear = crossing.shot_width(w["weapon"]), crossing.clear_m(w)
        for m in crossing.muzzles(w):
            around = turned
            if w.get(crossing.AT_POINT):
                around = [crossing.leveled(m, tris)[1] for tris in turned]
                m = crossing.leveled(m, hull)[0]
            widest = math.atan2(abs(m[0]), ship + m[2])
            for tris in around:
                reach = radius + math.tan(spread) * (ship + m[2])  # how wide the shots are at the crossing
                near = tris[(tris[..., 1].min(1) < m[1] + reach) & (tris[..., 1].max(1) > m[1] - reach) & (tris[..., 2].min(1) < m[2] - LIP_M)]
                hit = [turn for turn in np.linspace(0.0, widest, TURNS) if touches(m, float(turn), radius, spread, near, clear)]
                test.assertEqual(hit, [], f"{w['name']}: its shot touches its own hull")
        if w["name"] in limited:
            limits = [(crossing.widest_turn(m, radius, spread, hull, outlines, clear), m) for m in crossing.muzzles(w)]
            turn, m = min(limits, key=lambda x: x[0])
            test.assertLess(turn, 0.5 * math.pi, f"{w['name']}: the hull limits it")
            test.assertTrue(any(touches(m, turn + PAST_RAD * f, radius, spread, tris, clear) for f in (0.1, 0.5, 1.0) for tris in turned),
                            f"{w['name']}: a nearer crossing runs into the hull")


def _turned(triangles: np.ndarray, pivot: Sequence[float], angle: float) -> np.ndarray:
    rel, c, s = triangles - np.asarray(pivot, dtype=float), math.cos(angle), math.sin(angle)
    return np.stack([c * rel[..., 0] - s * rel[..., 1], s * rel[..., 0] + c * rel[..., 1], rel[..., 2]], axis=-1) + np.asarray(pivot, dtype=float)

"""The Shadow battlecrab's 20 limbs, from their measured center lines (``assets/shadow_battlecrab.py`` builds the hull).

``shadow_battlecrab_data/limbs.json`` (written by ``tools/refview/battlecrab_measure.py`` off the source model, CC BY-SA,
docs/third-party.md) holds each starboard limb as stations from its tip inward: the section's middle, its two half sizes and
the way its wider one lies. Port mirrors starboard. The model's limbs are tubes of 8 to 12 flat sides cut square at the tip;
the show's are round and end in a rounded point (docs/milestones/m10/decisions.md, the battlecrab's row), so here:

* a limb's skin is swept round along its center line with the measured sizes (``core/sweep.tube``), and its last stretch
  closes as half a long ellipsoid, inside the model's own length: neither cut flat nor a needle;
* a limb is handed over to the body a little outboard of where the model's tubes run together: the body's field
  (``shadow_battlecrab_body``) drops the model's limb beyond the handover, and takes a **collar**, the limb's own exact
  section as a field, round it. The limb's skin starts inside the collar, a little thinner, and grows to its full size; from
  there the collar sinks slowly into the limb, so the two skins cross at a flat angle and no end of the collar shows as a
  ring. The collar's normals are those of a section that goes on (``section``), so the shine runs across the crossing.

Frame: the ship's at 1 000 m across (x starboard, y up, z aft from the foremost tip).
"""

from __future__ import annotations

import functools
import json
import math
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from ..core import sdf
from ..core.geometry import Material, Mesh, unit
from ..core.sweep import Path as Sweep
from ..core.sweep import section_ring, tube
from . import capital as cp
from . import organic as po

DATA = Path(__file__).with_name("shadow_battlecrab_data") / "limbs.json"
SIDES = 16  # round at the closest view; under the angle the framework would shade flat
CAP = 2.0  # the rounded tip's length, in the limb's half size there
CAP_RINGS = (0.0, 0.3, 0.55, 0.75, 0.9, 0.97)
BURIED = 0.75  # the limb's size inside its collar
SINKS = (0.7, 0.92)  # past the limb's full size the collar sinks into it: over how many half sizes, and to what share of its own
SHADES = 3.0  # how many half sizes past the handover the section is known where the body's normals are taken
CLEAR = 1.35  # the model's limb is dropped from the body this many of its half sizes round the center line, and 2 m
CHART_M = 80.0
SAG_M = 3.0  # how far a collision hull may stand off a bent limb


@dataclass(frozen=True)
class Limb:
    """A starboard limb, shoulder to tip: the measured stations' middles, half sizes (the wider, the thinner) and the way
    the wider lies, with how far along each is."""

    number: int
    what: str
    points: np.ndarray
    wide: np.ndarray
    thin: np.ndarray
    lie: np.ndarray
    arc: np.ndarray

    @property
    def name(self) -> str:
        return f"limb_{self.number:02d}"

    @property
    def length(self) -> float:
        return float(self.arc[-1])

    @property
    def hand(self) -> float:
        """How far from the shoulder the limb is handed over to the body: room for the collar inboard of it."""
        return CLEAR * float(self.wide[0]) + 6.0

    def at(self, arcs: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        """The limb at ``arcs`` from its shoulder: middles, the two half sizes and the wider one's way."""
        arcs = np.asarray(arcs, dtype=float)
        pick = lambda values: np.stack([np.interp(arcs, self.arc, values[:, k]) for k in range(3)], axis=1)  # noqa: E731
        return pick(self.points), np.interp(arcs, self.arc, self.wide), np.interp(arcs, self.arc, self.thin), pick(self.lie)

    def path(self, arcs: np.ndarray) -> tuple[Sweep, np.ndarray, np.ndarray]:
        """The limb's path through ``arcs`` with its frames (the side along the wider half size), and the half sizes."""
        arcs = np.asarray(arcs, dtype=float)
        points, wide, thin, lie = self.at(arcs)
        ahead, behind = self.at(np.minimum(arcs + 0.5, self.length))[0], self.at(np.maximum(arcs - 0.5, 0.0))[0]
        tangent = unit(ahead - behind)
        side = unit(lie - np.einsum("ij,ij->i", lie, tangent)[:, None] * tangent)
        return Sweep(points, tangent, side, np.cross(tangent, side)), wide, thin


def _smooth(values: np.ndarray, weights: np.ndarray, reach: int) -> np.ndarray:
    """A weighted running mean over ``reach`` stations either side."""
    out = np.zeros_like(values, dtype=float)
    total = np.zeros(len(values))
    for k in range(-reach, reach + 1):
        lo, hi = max(0, -k), min(len(values), len(values) - k)
        w = weights[lo + k:hi + k]
        out[lo:hi] += (w[:, None] if values.ndim == 2 else w) * values[lo + k:hi + k]
        total[lo:hi] += w
    return out / (total[:, None] if values.ndim == 2 else total)


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


@functools.lru_cache(maxsize=1)
def limbs() -> tuple[Limb, ...]:
    """The ten starboard limbs. The measured half sizes are evened over 12 m; the wider one's way over 36 m, trusting a
    station by how far from round it is (a round section has no way of its own)."""
    out = []
    for entry in table()["limbs"]:
        stations = entry["stations"][::-1]  # shoulder first
        points = np.array([s["at"] for s in stations], dtype=float)
        # The last station is the middle of the model's end face, which may be cut askew: the limb ends as far out as it
        # does, but straight on its own line, not with a kink towards that face.
        way = unit(points[-2] - points[-4])
        points[-1] = points[-2] + way * max(float((points[-1] - points[-2]) @ way), 0.5)
        half = np.array([s["half"] for s in stations], dtype=float)
        lie = np.array([s["wide"] for s in stations], dtype=float)
        for k in range(1, len(lie)):  # an axis has no sign: each follows its neighbour's
            if lie[k] @ lie[k - 1] < 0.0:
                lie[k] = -lie[k]
        even = np.ones(len(points))
        arc = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))])
        out.append(Limb(int(entry["limb"]), entry["what"], points, _smooth(half[:, 0], even, 1), _smooth(half[:, 1], even, 1),
                        unit(_smooth(lie, half[:, 0] - half[:, 1] + 0.05, 4)), arc))
    return tuple(out)


def cleared(limb: Limb) -> tuple[np.ndarray, np.ndarray]:
    """Where the body drops the model's own limb: balls along the center line from the handover to the tip, ``(n, 3)``
    middles and their radii."""
    arcs = np.arange(limb.hand, limb.length + 2.0, 2.0)
    points, wide, _, _ = limb.at(np.minimum(arcs, limb.length))
    return points, CLEAR * wide + 2.0


def _hand_wide(limb: Limb) -> float:
    return float(limb.at(np.array([limb.hand]))[1][0])


def section(limb: Limb, past: float = SHADES) -> sdf.Field:
    """The limb's exact section as a field, from well inboard of the handover (where the body's own limb still stands) to
    ``past`` half sizes outboard of it."""
    path, w, h = limb.path(np.arange(1.0, min(limb.hand + past * _hand_wide(limb), limb.length) + 1e-6, 2.0))
    return sdf.swept(path, w, h)


def collar(limb: Limb) -> sdf.Field:
    """The section the body is given: whole to where the limb's skin has its full size, then sinking into the limb, so that
    it ends out of sight."""
    wide = _hand_wide(limb)
    over, share = SINKS
    full = limb.hand + wide
    arcs = np.concatenate([np.arange(1.0, full, 2.0), full + over * wide * np.linspace(0.0, 1.0, 6)])
    path, w, h = limb.path(arcs)
    sunk = 1.0 - (1.0 - share) * np.clip((arcs - full) / (over * wide), 0.0, 1.0) ** 2
    return sdf.swept(path, w * sunk, h * sunk)


def skin_arcs(limb: Limb) -> np.ndarray:
    """Where the limb's skin has its rings: close in the collar, where it grows to its full size; then by the limb's size
    (thick limbs bend the eye less per metre); close again on the rounded tip."""
    wide = float(limb.at(np.array([limb.hand]))[1][0])
    full = limb.hand + wide
    arcs = [limb.hand + 0.4 * wide, limb.hand + 0.5 * wide, limb.hand + 0.75 * wide, full]
    tip = float(limb.wide[-1])
    cap_from = limb.length - CAP * tip
    while True:
        step = float(np.clip(1.5 * limb.at(np.array([arcs[-1]]))[1][0], 4.0, 12.0))
        if arcs[-1] + 1.5 * step >= cap_from:
            break
        arcs.append(arcs[-1] + step)
    return np.array([*arcs, *(cap_from + CAP * tip * np.array(CAP_RINGS)), limb.length])


def sized(limb: Limb, arcs: np.ndarray, buried: float = BURIED) -> np.ndarray:
    """The share of its measured size the skin has at ``arcs``: thinner inside the collar, then full, then the tip rounded
    off as half an ellipsoid ``CAP`` half sizes long that ends where the model's limb does."""
    wide = float(limb.at(np.array([limb.hand]))[1][0])
    grow = np.clip((arcs - (limb.hand + 0.5 * wide)) / (0.5 * wide), 0.0, 1.0)
    tip = float(limb.wide[-1])
    along = np.clip((arcs - (limb.length - CAP * tip)) / (CAP * tip), 0.0, 1.0)
    return (buried + (1.0 - buried) * grow) * np.sqrt(np.maximum(1.0 - along * along, 0.0))


def skin(limb: Limb, material: Material, sides: int = SIDES) -> Mesh:
    """The limb's skin, round, with its own normals (the swept surface's, not its facets'), so it shades as a round limb at
    any distance and its tip as a dome."""
    arcs = skin_arcs(limb)
    path, wide, thin = limb.path(arcs)
    share = sized(limb, arcs)
    w, h = wide * share, thin * share
    mesh = tube(path, w, h, material, sides, chart_m=CHART_M)
    rings = len(arcs) - 1  # the last station is the tip's point
    outline = section_ring(sides)
    wr, hr = np.maximum(w[:rings], 1e-6), np.maximum(h[:rings], 1e-6)
    across = unit((outline[None, :, 0:1] / wr[:, None, None]) * path.side[:rings, None, :] + (outline[None, :, 1:2] / hr[:, None, None]) * path.up[:rings, None, :])
    # The skin leans back where the limb thins. The lean is the limb's own, not that of the thinner start buried in the
    # collar: the first ring in the open must shade as the collar it leaves does.
    open_w, open_h = wide * sized(limb, arcs, buried=1.0), thin * sized(limb, arcs, buried=1.0)
    reach = np.linalg.norm(outline[None, :, 0:1] * open_w[:, None, None] * path.side[:, None, :] + outline[None, :, 1:2] * open_h[:, None, None] * path.up[:, None, :], axis=2)
    slope = np.gradient(reach, path.arc, axis=0)[:rings]
    normals = unit(across - slope[:, :, None] * path.tangent[:rings, None, :])
    return Mesh(mesh.vertices, mesh.faces, mesh.face_material, mesh.materials, mesh.face_chart, mesh.face_uv,
                np.concatenate([normals.reshape(-1, 3), [-path.tangent[0]], [path.tangent[-1]]]))


def hull_pieces(limb: Limb) -> int:
    """How many convex hulls follow the limb within ``SAG_M``: one for a straight spine, more the more it bends."""
    points = limb.at(np.linspace(limb.hand, limb.length, 60))[0]
    for pieces in range(1, 12):
        bounds = np.linspace(0, len(points) - 1, pieces + 1).round().astype(int)
        worst = 0.0
        for a, b in zip(bounds[:-1], bounds[1:], strict=True):
            chord = unit(points[b] - points[a])
            off = points[a:b + 1] - points[a]
            worst = max(worst, float(np.linalg.norm(off - (off @ chord)[:, None] * chord, axis=1).max()))
        if worst <= SAG_M:
            return pieces
    return 12


def module(limb: Limb, material: Material, sides: int = SIDES) -> cp.Module:
    """The starboard limb as a module: its skin and its collision, hulls along it from the handover to the tip."""
    wide = float(limb.at(np.array([limb.hand]))[1][0])
    pieces = hull_pieces(limb)
    arcs = np.linspace(limb.hand + 0.5 * wide, limb.length - 0.5 * float(limb.wide[-1]), max(6 * pieces, 8) + 1)
    path, w, h = limb.path(arcs)
    return cp.module(limb.name, skin(limb, material, sides), po.limb_shapes(limb.name, path, w, h, pieces), skin=cp.SKIN_FITTING).on_side(cp.RIGHT)


def tip(limb: Limb) -> np.ndarray:
    return limb.points[-1]


def reach_deg(limb: Limb, origin: np.ndarray) -> float:
    """The angle a limb's tip stands off straight ahead as seen from ``origin`` (a beam mouth), degrees."""
    way = unit(limb.points[-1] - np.asarray(origin, dtype=float))
    return math.degrees(math.acos(float(np.clip(-way[2], -1.0, 1.0))))


__all__ = ["CAP", "SIDES", "Limb", "cleared", "collar", "hull_pieces", "limbs", "module", "reach_deg", "section", "sized", "skin", "skin_arcs", "table", "tip"]

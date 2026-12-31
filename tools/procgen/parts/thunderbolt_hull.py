"""The Thunderbolt's hull (``assets/ea_thunderbolt.py``): the source model's own faces (``thunderbolt_source``) sorted into the ship's
parts, each with its materials, anchors and collision.

Authored frame, meters: x to starboard, y up, z aft from the foremost point. The arms are built on the starboard side; the body's parts
hold both sides. What is added to the model:

* the wings are cut from the decks at ``WING_CUT_X`` and both cuts closed, so a broken-off arm is whole;
* a dark cabin stands ``CABIN_BEHIND_M`` behind every pane;
* each engine unit's shaft runs on into its pod, and pylons carry the missile racks, which hang free in the model;
* a plain disc covers the raised emblem on the rear bulkhead;
* each small nozzle's shallow outlet, a dish with a bar across it, holds a small round bell in the form of the main ones (``small_bells``);
* the sensor pod under the chin, which the model leaves out, on the port side only as the ship has it.

An engine unit (engine, prongs and fin) is one part of its own, clear of its pod, so it can turn about its shaft: anchors ``shaft``
(where it leaves the pod, along the thrust) and ``main`` (the bell's mouth).
"""

from __future__ import annotations

import functools
from dataclasses import dataclass, replace

import numpy as np

from ..core.curved_refine import skinned
from ..core.geometry import Material, Mesh, basis_from_z, box, lathe, unit
from ..core.portable_math import hypot
from ..styles import Style
from . import Anchor, Collision, Part
from . import thunderbolt_source as source
from .minbari_sharlin_charts import charted

AFT = np.array([0.0, 0.0, 1.0])
FORE = -AFT
CREASE_DEG = 30.0  # softer bends than this shade smoothly: the barrels and bells, never the plates
MIDDLE_LEAN = 0.26  # a normal on the middle line leaning less than this is straightened: the two halves are one smooth face there

WING_CUT_X = 1.36
POD_X = 4.42  # outboard of this a wing's plate is the pod's flank
FIN_X = 4.36  # inboard of this an engine unit is its fin
DECK_X = 0.60  # the lower plate is the fuselage's inboard of this, cut straight so a livery's edge is
DECK_LOWER_Z = 6.3
HOUSING_TOP = 0.38  # the root guns' housings hang under the upper deck, below this
CABIN_BEHIND_M = 0.05
CHART_SCALE = 100.0  # the unwrapper's lengths are a 1 500 m hull's

# The guns, in the order they fire when they take turns; the first five keep the names the game knew. Starboard ones as (mouth, bore radius).
NOSE_GUN = ((0.0, -1.158, 0.0), 0.12)
SIDE_GUNS = {
    "{side}": ((0.582, -1.398, 0.145), 0.075),
    "root_{side}": ((0.951, 0.160, 6.318), 0.075),
    "chin_{side}": ((0.342, -1.632, 0.450), 0.070),
    "root_inner_{side}": ((0.615, 0.110, 6.625), 0.070),
}
MUZZLES = ("nose", "left", "right", "root_left", "root_right", "chin_left", "chin_right", "root_inner_left", "root_inner_right")
CANNON_R, NACELLE_R = 0.30, 0.40
CHIN_NACELLE, ROOT_NACELLE = (0.42, -1.52), (0.76, 0.13)  # their axes (x, y)
CHIN_NACELLE_AFT, ROOT_NACELLE_AFT = 3.02, 8.75
CHIN_METAL_Z, ROOT_METAL_Z = 0.98, 7.24  # ahead of this the gun is bare metal

# The panes: a point on each and its normal; every face lying in that plane inside the window's reach is glass.
PANES = (
    ((0.06, 0.41, 2.83), (0.0, 0.96, -0.28), 1.90, 3.60),
    ((0.06, 0.67, 4.23), (0.0, 1.0, -0.02), 3.60, 4.85),
    ((0.10, 0.69, 5.64), (0.0, 1.0, -0.03), 5.20, 6.10),
    ((0.16, 0.32, 3.04), (0.99, 0.13, -0.07), 1.90, 3.62),
    ((0.26, 0.42, 4.28), (0.99, 0.15, -0.03), 3.65, 4.92),
    ((0.26, 0.53, 5.45), (0.98, 0.17, -0.03), 5.12, 5.78),
)  # fmt: skip
CANOPY_Y, CANOPY_Z = 0.14, (1.36, 6.90)
EYE = (0.0, 0.45, 3.20)

# The pods and engines, starboard, upper and lower: mouths, bore radii, and the shaft an engine unit turns about.
RETRO = {"u": (5.034, 1.624, 6.880), "l": (5.056, -2.252, 6.890)}
RETRO_R = 0.255
MAIN = {"u": (5.034, 1.791, 13.900), "l": (5.107, -2.034, 13.900)}
MAIN_R = 0.27
COLLAR_R, COLLAR_Z = 0.62, (12.30, 12.87)  # the painted drum of an engine unit just behind its pod
SHAFT = {"u": (5.034, 1.785, 12.122), "l": (5.107, -2.040, 12.122)}
POD_MIDDLE = {"u": (5.034, 1.700, 9.400), "l": (5.050, -2.150, 9.400)}
# The small nozzles, three about each pod's middle: the middles of their eight-sided outlets and the ways they blow. They slide, roll and
# turn the ship, and are the only places its small plumes leave from.
RCS = {
    "u": {"rcs_px": ((5.710, 1.795, 8.959), (1.0, 0.0, 0.0)), "rcs_py": ((5.034, 2.473, 8.958), (0.0, 1.0, 0.0)),
          "rcs_ny": ((5.034, 0.937, 8.979), (0.0, -1.0, 0.0))},
    "l": {"rcs_px": ((5.710, -2.080, 8.959), (1.0, 0.0, 0.0)), "rcs_py": ((5.035, -1.402, 8.958), (0.0, 1.0, 0.0)),
          "rcs_ny": ((5.035, -2.935, 8.979), (0.0, -1.0, 0.0))},
}  # fmt: skip
RCS_LIP_M, RCS_EXIT_R = 0.05, 0.095  # how far a small bell's lip stands out of its outlet, and the bell's radius there
OUTLET_R = 0.155  # the outlet's rim: the model's shallow dish and the bar across it lie inside
# A small nozzle in the main one's form, (out of the outlet, radius, role to the next point): a dark collar seated on the rim, a tube with a
# thin lip, and a cone running in to a small black floor.
SMALL_BELL = ((-0.04, 0.156, "nozzle"), (0.014, 0.150, "nozzle"), (0.014, 0.126, "nozzle"), (-0.03, 0.124, "bore"), (-0.03, 0.116, "nozzle"),
              (0.050, 0.110, "nozzle"), (0.050, 0.095, "nozzle"), (0.0, 0.076, "bore"), (-0.08, 0.036, "bore"), (-0.08, 0.0, ""))  # fmt: skip
SMALL_BELL_SIDES = 20
# What the model leaves loose and the ship needs: each engine unit's shaft runs on to the floor of its pod's rear well (radius, z), and two
# pylons carry each missile rack under the lower plate (their middles' z; x, width, length, and the heights they reach from and to).
SHAFT_R, SHAFT_Z = 0.12, (11.62, 12.24)
PYLONS_Z = (8.42, 9.35)
PYLON_X, PYLON_SIZE, PYLON_Y = 1.07, (0.12, 0.34), (-1.36, -0.985)
EMBLEM = ((0.0, -0.160), 0.225, 9.952)  # the disc over the rear bulkhead's emblem: its middle, radius and face's z
# The "EA" on both flanks: its middle (y, z), its height, and its letters as convex pieces (across, up), a letter's height 1.
LETTERS_AT, LETTERS_H, LETTERS_OUT_M = (-0.62, 5.55), 0.32, 0.004
LETTERS_W = 1.66
LETTERS = (
    ((0.0, 0.0), (0.19, 0.0), (0.19, 1.0), (0.0, 1.0)), ((0.19, 0.0), (0.66, 0.0), (0.66, 0.17), (0.19, 0.17)),
    ((0.19, 0.415), (0.58, 0.415), (0.58, 0.585), (0.19, 0.585)), ((0.19, 0.83), (0.66, 0.83), (0.66, 1.0), (0.19, 1.0)),
    ((0.86, 0.0), (1.05, 0.0), (1.36, 1.0), (1.16, 1.0)), ((1.47, 0.0), (1.66, 0.0), (1.36, 1.0), (1.26, 0.677)),
    ((1.118, 0.22), (1.402, 0.22), (1.353, 0.38), (1.168, 0.38)),
)  # fmt: skip
SENSOR = ((-0.10, -1.70), 0.135, (0.75, 1.35))  # the sensor pod: its axis (x, y), radius and reach along z

# Where the three missiles under a lower wing hang, starboard: one under each of the rack's rails and one under its body. Their middles, in
# the order they are fired, outer first; the port ones mirror them.
MISSILES = ((1.30, -1.76, 8.70), (1.07, -1.83, 8.70), (0.84, -1.76, 8.70))

# 54 t in all, an eighth more than the Starfury.
MASSES = {"fuselage": 12_600.0, "canopy": 840.0, "chin": 2_100.0, "gun_mount": 1_260.0, "fittings": 1_000.0, "sensor": 80.0, "trunk": 5_600.0,
          "deck_upper": 1_260.0, "deck_lower": 1_260.0, "wing": 1_260.0, "pod": 4_480.0, "tail": 1_260.0}


@dataclass(frozen=True)
class Faces:
    """Triangles with their corners' normals."""

    tris: np.ndarray  # (n, 3, 3)
    normals: np.ndarray  # (n, 3, 3)

    def __len__(self) -> int:
        return len(self.tris)

    def pick(self, mask: np.ndarray) -> Faces:
        return Faces(self.tris[mask], self.normals[mask])

    @functools.cached_property
    def middle(self) -> np.ndarray:
        return self.tris.mean(axis=1)

    @functools.cached_property
    def facing(self) -> np.ndarray:
        return unit(np.cross(self.tris[:, 1] - self.tris[:, 0], self.tris[:, 2] - self.tris[:, 0]))

    def mirrored(self) -> Faces:
        flip = np.array([-1.0, 1.0, 1.0])
        return Faces(self.tris[:, ::-1] * flip, self.normals[:, ::-1] * flip)

    def mesh(self, materials: list[Material], which: np.ndarray) -> Mesh:
        """One mesh, corners alike in place and normal shared."""
        rows = np.concatenate([self.tris, self.normals], axis=2).reshape(-1, 6)
        _, first, back = np.unique(np.round(rows, 5), axis=0, return_index=True, return_inverse=True)
        return Mesh(rows[first, :3], back.reshape(-1, 3), which, tuple(materials), vertex_normal=rows[first, 3:])


def ear_clip(poly: np.ndarray) -> list[tuple[int, int, int]]:
    """A simple counter-clockwise polygon's triangles (indices), by ear clipping; collinear and repeated corners are skipped."""
    idx = [i for i in range(len(poly)) if np.linalg.norm(poly[i] - poly[i - 1]) > 1e-9]
    out = []

    def cross(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> float:
        return float((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))

    guard = 0
    while len(idx) > 3 and guard < 10_000:
        guard += 1
        n = len(idx)
        clipped = False
        for k in range(n):
            i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % n]
            a, b, c = poly[i0], poly[i1], poly[i2]
            turn = cross(a, b, c)
            if abs(turn) < 1e-9:  # a straight corner: drop it
                idx.pop(k)
                clipped = True
                break
            if turn < 0.0:
                continue
            others = [poly[j] for j in idx if j not in (i0, i1, i2)]
            if any(cross(a, b, p) > 1e-9 and cross(b, c, p) > 1e-9 and cross(c, a, p) > 1e-9 for p in others):
                continue
            out.append((i0, i1, i2))
            idx.pop(k)
            clipped = True
            break
        if not clipped:
            break
    if len(idx) == 3 and abs(cross(poly[idx[0]], poly[idx[1]], poly[idx[2]])) > 1e-9:
        out.append((idx[0], idx[1], idx[2]))
    return out


def _join(pieces: list[Faces]) -> Faces:
    return Faces(np.concatenate([p.tris for p in pieces]), np.concatenate([p.normals for p in pieces]))


def _flat(tris: np.ndarray) -> Faces:
    n = unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    return Faces(tris, np.repeat(n[:, None], 3, axis=1))


def cut(faces: Faces, at: float, axis: int = 0) -> tuple[Faces, Faces]:
    """The faces below and above ``at`` along an axis, those across it cut there."""
    sides: list[list[np.ndarray]] = [[], []]
    rows = np.concatenate([faces.tris, faces.normals], axis=2)
    across = (rows[..., axis].min(axis=1) < at - 1e-9) & (rows[..., axis].max(axis=1) > at + 1e-9)
    for tri in rows[across]:
        for side, sign in enumerate((-1.0, 1.0)):
            ring = []
            for a, b in zip(tri, np.roll(tri, -1, axis=0)):
                da, db = sign * (a[axis] - at), sign * (b[axis] - at)
                if da >= 0.0:
                    ring.append(a)
                if da * db < 0.0:
                    p = a + (b - a) * (da / (da - db))
                    p[axis] = at
                    ring.append(p)
            sides[side] += [np.array([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]
    whole = rows[~across]
    below = whole[..., axis].mean(axis=1) < at
    out = [np.concatenate([part, np.array(new).reshape(-1, 3, 6)]) for part, new in ((whole[below], sides[0]), (whole[~below], sides[1]))]
    return tuple(Faces(o[..., :3], np.stack([unit(o[:, k, 3:]) for k in range(3)], axis=1)) for o in out)  # type: ignore[return-value]


def _cap(inner: Faces, at: float) -> np.ndarray:
    """The faces closing ``inner``'s cut at ``x = at``, facing outboard: every ring of its edges in that plane, filled."""
    ends = [(tri[k], tri[(k + 1) % 3]) for tri in inner.tris for k in range(3) if abs(tri[k][0] - at) < 1e-9 and abs(tri[(k + 1) % 3][0] - at) < 1e-9]
    ends = [(np.round(b[1:], 4), np.round(a[1:], 4)) for a, b in ends if np.linalg.norm(a - b) > 1e-4]
    after: dict[tuple[float, float], list[tuple[float, float]]] = {}
    for a, b in ends:
        after.setdefault(tuple(a), []).append(tuple(b))
    out = []
    while after:
        start = next(iter(after))
        ring = [start]
        while ring[-1] in after:
            onward = after[ring[-1]]
            step = onward.pop()
            if not onward:
                del after[ring[-1]]
            if step == start:
                break
            ring.append(step)
        p = np.array(ring)
        area = 0.5 * float(np.sum(p[:, 0] * np.roll(p[:, 1], -1) - np.roll(p[:, 0], -1) * p[:, 1]))
        if len(p) < 3 or area < 1e-4:
            continue
        out += [[(at, *p[i]) for i in tri] for tri in ear_clip(p)]
    return np.array(out, dtype=float).reshape(-1, 3, 3)


def _within(faces: Faces, axis: tuple[float, float], radius: float, z0: float, z1: float) -> np.ndarray:
    """Which faces lie wholly inside a cylinder along z."""
    off = hypot(faces.tris[..., 0] - axis[0], faces.tris[..., 1] - axis[1])
    return (off < radius).all(axis=1) & (faces.tris[..., 2] > z0 - 1e-6).all(axis=1) & (faces.tris[..., 2] < z1 + 1e-6).all(axis=1)


def _bore(faces: Faces, mouth: tuple[float, float, float], radius: float, deep: float, way: float = 1.0) -> np.ndarray:
    """Which faces are a barrel's or a bell's inside: within its radius, no further than ``deep`` in from its mouth, and facing its
    axis or its opening. ``way`` is +1 where the mouth faces forward."""
    lo, hi = sorted((mouth[2] - 0.02 * way, mouth[2] + deep * way))
    inside = _within(faces, mouth[:2], radius, lo, hi)
    out = faces.middle[:, :2] - np.array(mouth[:2])
    return inside & (((faces.facing[:, :2] * out).sum(axis=1) < 1e-3) | (faces.facing[:, 2] * way < -0.6))


@functools.lru_cache(maxsize=1)
def _sorted() -> dict[str, Faces]:
    """The model's starboard faces by the part they belong to."""
    tris, shell = source.starboard()
    skin = skinned(tris, CREASE_DEG, by_area=True)
    corners, normals = skin.corners()
    if len(corners) != len(tris):
        raise ValueError("the skin has lost faces")
    on_middle = (np.abs(corners[..., 0]) < 1e-9) & (np.abs(normals[..., 0]) < MIDDLE_LEAN)
    normals = normals.copy()
    normals[on_middle, 0] = 0.0
    everything = Faces(corners, np.stack([unit(normals[:, k]) for k in range(3)], axis=1))

    kinds = {int(k): shell == k for k in np.unique(shell)}
    reach = {k: (everything.tris[m].min(axis=(0, 1)), everything.tris[m].max(axis=(0, 1))) for k, m in kinds.items()}
    out: dict[str, list[Faces]] = {}
    body = []
    for k, m in kinds.items():
        (x0, _, z0), (_, y1, z1) = reach[k]
        level = "u" if y1 > 0.5 else "l"
        if z0 > 12.0:
            out.setdefault(f"tail_{level}", []).append(everything.pick(m))
        elif x0 > 4.0:
            out.setdefault(f"pod_{level}", []).append(everything.pick(m))
        elif x0 > 0.5 and z1 < 11.0:
            out.setdefault("fittings", []).append(everything.pick(m))
        else:
            body.append(everything.pick(m))
    if len(body) != 2:
        raise ValueError(f"the model's body is {len(body)} pieces, not 2")

    for piece in body:
        inner, outer = cut(piece, WING_CUT_X)
        cap = _cap(inner, WING_CUT_X)
        pod = outer.middle[:, 0] > POD_X
        up = outer.middle[:, 1] > -0.2
        for level, high in (("u", up), ("l", ~up)):
            out.setdefault(f"pod_{level}", []).append(outer.pick(pod & high))
            out.setdefault(f"wing_{level}", []).append(outer.pick(~pod & high))
        if len(cap):
            high = cap.mean(axis=1)[:, 1] > 0.0
            for level, mask in (("u", high), ("l", ~high)):
                out[f"wing_{level}"].append(_flat(cap[mask][:, ::-1]))
            for name, mask in (("deck_upper", high), ("deck_lower", ~high)):
                out.setdefault(name, []).append(_flat(cap[mask]))
        root = (inner.middle[:, 1] < -0.55) & (inner.tris[..., 2].max(axis=1) > DECK_LOWER_Z)
        for faces in (inner.pick(~root), *cut(inner.pick(root), DECK_X)):
            for name, some in _body(faces).items():
                out.setdefault(name, []).append(some)
    return {name: _join(pieces) for name, pieces in out.items()}


def _body(f: Faces) -> dict[str, Faces]:
    """The body's faces inboard of the wings' cut, by part."""
    x, y, z = f.middle.T
    (ex, ey), er, _ = EMBLEM
    emblem = (f.tris[..., 2] > 9.5).all(axis=1) & (z < 10.5) & (hypot(f.tris[..., 0] - ex, f.tris[..., 1] - ey) < er).all(axis=1)
    left = ~emblem
    out = {}

    def take(name: str, mask: np.ndarray) -> None:
        nonlocal left
        out[name] = f.pick(left & mask)
        left = left & ~mask

    take("gun_mount", _within(f, NOSE_GUN[0][:2], CANNON_R, -1.0, 1.02) | _within(f, CHIN_NACELLE, NACELLE_R, -1.0, CHIN_NACELLE_AFT))
    # The nacelle's own faces look away from its axis; the flank and the housing round it look at it, and theirs are large.
    out_x, out_y = x - ROOT_NACELLE[0], y - ROOT_NACELLE[1]
    size = np.linalg.norm(np.cross(f.tris[:, 1] - f.tris[:, 0], f.tris[:, 2] - f.tris[:, 0]), axis=1)
    around = (f.facing[:, 0] * out_x + f.facing[:, 1] * out_y < -0.2 * hypot(out_x, out_y)) & ((size > 0.006) | (z > ROOT_METAL_Z))
    take("fittings", _within(f, ROOT_NACELLE, NACELLE_R, 6.0, ROOT_NACELLE_AFT) & (x > 0.42) & ~around)
    take("canopy", (y > CANOPY_Y) & (z > CANOPY_Z[0]) & (z < CANOPY_Z[1]) & (x < 0.40) & ((z < 5.2) | (y > 0.26)))
    take("trunk", ((z > 9.0) & (x < 0.62) & (y > 1.02)) | ((z > 9.45) & (x < 0.42) & (y > -0.75) & (y < 0.42)))
    housing = (x > 0.42) & (y < 0.75) & (z > 7.1) & (np.abs(f.facing[:, 1]) < 0.75) & (f.facing[:, 2] > -0.3)
    take("deck_upper", ~housing & (z > 5.2) & (y > np.where(z < 7.1, 0.24, HOUSING_TOP)))
    take("deck_lower", (x > DECK_X) & (y < -0.55) & (z > DECK_LOWER_Z))
    take("chin", (y < -0.62) & (z < 3.95))
    take("fuselage", np.ones(len(f), dtype=bool))
    return out


def _in_pane(f: Faces) -> np.ndarray:
    glass = np.zeros(len(f), dtype=bool)
    for at, normal, z0, z1 in PANES:
        n = unit(np.array(normal))
        z = f.middle[:, 2]
        flat = (np.abs((f.tris - np.array(at)) @ n) < 0.022).all(axis=1) & (f.facing @ n > 0.985)
        glass |= flat & (z > z0) & (z < z1)
    return glass


def _painted(f: Faces, style: Style, roles: list[tuple[str, np.ndarray]], base: str = "hull") -> Mesh:
    """The faces as a mesh, ``base`` everywhere but where the later of ``roles`` say otherwise."""
    names = [base] + [name for name, _ in roles]
    which = np.zeros(len(f), dtype=np.int64)
    for i, (_, mask) in enumerate(roles):
        which[mask] = i + 1
    return f.mesh([style.material(n) for n in names], which)


def _both(f: Faces) -> Faces:
    return _join([f, f.mirrored()])


def _clipped(points: Faces, axis: int, lo: float, hi: float) -> np.ndarray:
    """The corners of the faces cut to ``lo..hi`` along an axis: a box round them leaves no step of the shape out."""
    from tools.refview import compare  # noqa: PLC0415

    cut = compare.clip_slab(points.tris, axis, lo, hi)
    if not len(cut):
        raise ValueError(f"nothing between {lo} and {hi}")
    return cut.reshape(-1, 3)


def _box(name: str, points: np.ndarray) -> Collision:
    lo, hi = points.min(axis=0), points.max(axis=0)
    return Collision("box", 0.5 * (lo + hi), size=np.maximum(hi - lo, 0.02), name=name)


def _middle_box(name: str, points: np.ndarray) -> Collision:
    """A box over both sides, from the starboard side's points."""
    return _box(name, np.concatenate([points, points * np.array([-1.0, 1.0, 1.0])]))


def _slab_box(name: str, faces: Faces, axis: int, lo: float, hi: float) -> Collision:
    """The snuggest box round a plate between ``lo`` and ``hi``: its thickness along the way most of the plate faces, turned in
    its own plane to the smallest area."""
    points = _clipped(faces, axis, lo, hi)
    doubled = np.cross(faces.tris[:, 1] - faces.tris[:, 0], faces.tris[:, 2] - faces.tris[:, 0])
    near = (faces.middle[:, axis] > lo - 0.3) & (faces.middle[:, axis] < hi + 0.3)
    up = doubled[near]
    up = unit(np.sum(up * np.sign(up[:, 1:2]), axis=0))
    e1 = unit(np.cross(up, AFT))
    e2 = np.cross(e1, up)
    best = None
    for turn in np.radians(np.arange(0.0, 90.0, 3.0)):
        a = np.cos(turn) * e1 + np.sin(turn) * e2
        basis = np.column_stack([a, up, np.cross(a, up)])
        local = points @ basis
        l, h = local.min(axis=0), local.max(axis=0)
        area = (h[0] - l[0]) * (h[2] - l[2])
        if best is None or area < best[0] - 1e-9:
            best = (area, basis, l, h)
    _, basis, l, h = best
    return Collision("box", basis @ (0.5 * (l + h)), basis=basis, size=h - l, name=name)


_CHARTS: dict[str, tuple[np.ndarray, np.ndarray]] = {}  # by part: the model never changes within a run, and the unwrap is slow


def unwrapped(part: Part) -> Part:
    """The part with charts of its own: the model's many small faces, joined by place, share them."""
    mesh = part.mesh
    if part.name not in _CHARTS or len(_CHARTS[part.name][0]) != mesh.face_count:
        big = charted(replace(mesh, vertices=mesh.vertices * CHART_SCALE, face_chart=None, face_uv=None, vertex_normal=None))
        _CHARTS[part.name] = (big.face_chart, big.face_uv / CHART_SCALE)
    chart, uv = _CHARTS[part.name]
    return replace(part, mesh=replace(mesh, face_chart=chart, face_uv=uv))


def _sides(shapes: list[Collision]) -> list[Collision]:
    """Starboard shapes and their port twins, named ``_r`` and ``_l``."""
    flip = np.diag([-1.0, 1.0, 1.0])
    return [replace(c.transformed(turn), name=f"{c.name}_{side}") for c in shapes for side, turn in (("r", np.eye(3)), ("l", flip))]


def _wall(style: Style, role: str, outline: list[tuple[float, float]], z: float, back: float) -> Mesh:
    """A flat plate facing aft at ``z``, its rim reaching forward to ``back``."""
    p = np.array(outline)
    front = np.array([[(*p[0], z), (*p[k], z), (*p[k + 1], z)] for k in range(1, len(p) - 1)])
    rim = []
    for a, b in zip(p, np.roll(p, -1, axis=0)):
        rim += [[(*a, z), (*a, back), (*b, back)], [(*a, z), (*b, back), (*b, z)]]
    f = _flat(np.concatenate([front, np.array(rim)]))
    return f.mesh([style.material(role)], np.zeros(len(f), dtype=np.int64))


def sensor(style: Style) -> Part:
    """The sensor pod: a small capsule on a foot under the chin, off the middle line."""
    (x, y), r, (z0, z1) = SENSOR
    rings, around = 6, 18
    turn = np.linspace(0.0, 2.0 * np.pi, around, endpoint=False)
    rows = []
    for end, z in ((-1.0, z0 + r), (1.0, z1 - r)):
        steps = np.linspace(0.5 * np.pi, 0.0, rings) if end < 0.0 else np.linspace(0.0, 0.5 * np.pi, rings)
        rows += [(z + end * r * np.sin(s), r * np.cos(s)) for s in steps]
    ring = [np.column_stack([x + q * np.cos(turn), y + q * np.sin(turn), np.full(around, z)]) for z, q in rows]
    tris = []
    for a, b in zip(ring, ring[1:]):
        for k in range(around):
            j = (k + 1) % around
            tris += [(a[k], b[k], b[j]), (a[k], b[j], a[j])]
    soup = np.array(tris)
    soup = soup[np.linalg.norm(np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0]), axis=1) > 1e-9]
    axis = np.stack([np.full(soup.shape[:2], x), np.full(soup.shape[:2], y), np.clip(soup[..., 2], z0 + r, z1 - r)], axis=2)
    out = soup - axis
    f = Faces(soup, out / np.linalg.norm(out, axis=2, keepdims=True))
    if float((f.facing * f.normals[:, 0]).sum(axis=1).mean()) < 0.0:
        f = Faces(f.tris[:, ::-1], f.normals[:, ::-1])
    ball = f.mesh([style.material("hull_panel"), style.material("bore")], (f.middle[:, 2] < z0 + 0.05).astype(np.int64))
    return unwrapped(Part("sensor", ball, mass_kg=MASSES["sensor"]))


def _lettering(flanks: Faces, style: Style) -> Part:
    """"EA" as thin faces lying on both flanks, so it stays sharp up close where the maps would blur it: the flank's own faces cut to
    each piece of a letter."""
    y, z = LETTERS_AT
    out = []
    for side in (1.0, -1.0):
        on = flanks.pick((flanks.facing[:, 0] * side > 0.7) & (np.abs(flanks.tris[..., 0]) > 0.3).all(axis=1))
        across, up = (on.tris[..., 2] - z) * -side / LETTERS_H + 0.5 * LETTERS_W, (on.tris[..., 1] - y) / LETTERS_H + 0.5
        near = (across.max(axis=1) > 0.0) & (across.min(axis=1) < LETTERS_W) & (up.max(axis=1) > 0.0) & (up.min(axis=1) < 1.0)
        on = on.pick(near)
        rows = np.concatenate([on.tris + LETTERS_OUT_M * on.facing[:, None], on.normals, across[near][..., None], up[near][..., None]], axis=2)
        for tri in rows:
            for piece in LETTERS:
                ring = list(tri)
                for a, b in zip(piece, piece[1:] + piece[:1]):
                    depth = [(b[0] - a[0]) * (p[7] - a[1]) - (b[1] - a[1]) * (p[6] - a[0]) for p in ring]
                    kept = []
                    for p, q, dp, dq in zip(ring, ring[1:] + ring[:1], depth, depth[1:] + depth[:1]):
                        if dp >= 0.0:
                            kept.append(p)
                        if dp * dq < 0.0:
                            kept.append(p + (q - p) * (dp / (dp - dq)))
                    ring = kept
                out += [np.array([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]
    soup = np.array(out)
    soup = soup[np.linalg.norm(np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3]), axis=1) > 1e-7]
    f = Faces(soup[..., :3], np.stack([unit(soup[:, k, 3:6]) for k in range(3)], axis=1))
    return Part("lettering", f.mesh([style.material("stencil")], np.zeros(len(f), dtype=np.int64)))


def pylons(style: Style) -> Part:
    """The pylons the missile racks hang on, both sides."""
    (width, length), (low, high) = PYLON_SIZE, PYLON_Y
    boxes = [box((width, high - low, length), style.material("bare_trim"), center=(sign * PYLON_X, 0.5 * (low + high), z))
             for sign in (1.0, -1.0) for z in PYLONS_Z]
    return unwrapped(Part("pylons", Mesh.concatenate(boxes)))


def shaft(level: str, style: Style) -> Part:
    """The stretch of a starboard engine unit's shaft that stands in its pod's rear well."""
    x, y, _ = SHAFT[level]
    ends = [(SHAFT_Z[0], 0.0), (SHAFT_Z[0], SHAFT_R), (SHAFT_Z[1], SHAFT_R), (SHAFT_Z[1], 0.0)]
    return unwrapped(Part(f"shaft_{level}r", lathe(ends, 12, [style.material("bare")] * 3, creases={1, 2}).translated([x, y, 0.0]), group="arm"))


def body_parts(style: Style) -> list[Part]:
    """The parts on the middle line, both sides in each."""
    s = _sorted()
    whole = {name: _both(s[name]) for name in ("fuselage", "canopy", "chin", "gun_mount", "fittings", "trunk", "deck_upper", "deck_lower")}

    glass = np.tile(_in_pane(s["canopy"]), 2)
    canopy = _painted(whole["canopy"], style, [("canopy_glass", glass)])
    panes = whole["canopy"].pick(glass)
    behind = Faces(panes.tris - CABIN_BEHIND_M * panes.facing[:, None], panes.normals)
    canopy = Mesh.concatenate([canopy, behind.mesh([style.material("canopy_cabin")], np.zeros(len(behind), dtype=np.int64))])

    guns = whole["gun_mount"]
    bores = _bore(guns, *NOSE_GUN, 0.45)
    metal = guns.middle[:, 2] < CHIN_METAL_Z
    muzzles = {"muzzle_nose": Anchor(NOSE_GUN[0], FORE)}
    for key, (mouth, r) in SIDE_GUNS.items():
        for side, sign in (("right", 1.0), ("left", -1.0)):
            at = (sign * mouth[0], mouth[1], mouth[2])
            muzzles[f"muzzle_{key.format(side=side)}"] = Anchor(at, FORE)
            bores = bores | _bore(guns, at, r, 0.45)
    gun_mount = _painted(guns, style, [("barrel", metal), ("bore", bores)])

    fit = whole["fittings"]
    rack = fit.middle[:, 1] < -0.8
    metal = ~rack & (fit.middle[:, 2] < ROOT_METAL_Z)
    bores = np.zeros(len(fit), dtype=bool)
    for key in ("root_{side}", "root_inner_{side}"):
        mouth, r = SIDE_GUNS[key]
        for sign in (1.0, -1.0):
            bores |= _bore(fit, (sign * mouth[0], mouth[1], mouth[2]), r, 0.45)
    fittings = _painted(fit, style, [("bare_trim", rack), ("barrel", metal), ("bore", bores)])

    trunk = whole["trunk"]
    bulkhead = (trunk.middle[:, 2] > 9.4) & (trunk.middle[:, 1] < 0.24)
    (ex, ey), er, ez = EMBLEM
    turn = np.linspace(0.0, 2.0 * np.pi, 28, endpoint=False)
    disc = _wall(style, "hull_panel", [(ex + (er + 0.01) * np.cos(a), ey + (er + 0.01) * np.sin(a)) for a in turn], ez, ez - 0.16)
    trunk_mesh = Mesh.concatenate([_painted(trunk, style, [("hull_dark", bulkhead)]), disc])

    plain = {name: _painted(whole[name], style, []) for name in ("fuselage", "chin", "deck_upper", "deck_lower")}
    boxes = _body_collision()
    parts = [
        Part("fuselage", plain["fuselage"], collision=boxes["fuselage"]),
        Part("canopy", canopy, {"eye": Anchor(EYE, FORE)}, boxes["canopy"]),
        Part("chin", plain["chin"], collision=boxes["chin"]),
        Part("gun_mount", gun_mount, {k: v for k, v in muzzles.items() if "root" not in k}, boxes["gun_mount"]),
        Part("fittings", fittings, {k: v for k, v in muzzles.items() if "root" in k}, boxes["fittings"]),
        Part("trunk", trunk_mesh, collision=boxes["trunk"]),
        Part("deck_upper", plain["deck_upper"], collision=boxes["deck_upper"]),
        Part("deck_lower", plain["deck_lower"], collision=boxes["deck_lower"]),
    ]
    for p in parts:
        p.mass_kg = MASSES[p.name]
    parts.append(_lettering(whole["fuselage"], style))
    return [unwrapped(p) for p in parts]


def small_bells(level: str, style: Style) -> Part:
    """The small round bells in the outlets of a starboard pod."""
    paints = [style.material(role) for _, _, role in SMALL_BELL[:-1]]
    bell = lathe([(out, r) for out, r, _ in SMALL_BELL], SMALL_BELL_SIDES, paints)
    placed = [bell.transformed(basis_from_z(way), at) for at, way in RCS[level].values()]
    skins = [skinned(m.vertices[m.faces], CREASE_DEG, by_area=True).corners() for m in placed]
    faces = _join([Faces(tris, np.stack([unit(normals[:, k]) for k in range(3)], axis=1)) for tris, normals in skins])
    return unwrapped(Part(f"bells_{level}r", faces.mesh(list(bell.materials), np.tile(bell.face_material, len(placed))), group="arm"))


def without_dishes(pod: Part) -> Part:
    """A pod without what its small bells stand in for: in each outlet, the shallow dish and the bar across it."""
    corners = pod.mesh.vertices[pod.mesh.faces]
    inside = np.zeros(pod.mesh.face_count, dtype=bool)
    for lip in (anchor for name, anchor in pod.anchors.items() if name.startswith("rcs_")):
        off = corners - lip.position
        out = off @ lip.direction + RCS_LIP_M
        across = np.linalg.norm(off - (off @ lip.direction)[..., None] * lip.direction, axis=2)
        inside |= (across < OUTLET_R).all(axis=1) & (out > -0.10).all(axis=1) & (out < 0.03).all(axis=1)
    return replace(pod, mesh=pod.mesh.face_subset(~inside))


def arm_parts(level: str, style: Style) -> list[Part]:
    """A starboard corner, ``u`` upper or ``l`` lower: its wing, pod and engine unit."""
    s = _sorted()
    boxes = _arm_collision(level)
    wing = _painted(s[f"wing_{level}"], style, [])
    f = s[f"pod_{level}"]
    pod = _painted(f, style, [("nozzle", _bore(f, RETRO[level], RETRO_R + 0.02, 0.9)), ("bore", _bore(f, RETRO[level], 0.6 * RETRO_R, 0.9) & (f.middle[:, 2] > RETRO[level][2] + 0.1))])
    t = s[f"tail_{level}"]
    fin = t.middle[:, 0] < FIN_X
    inside = _bore(t, MAIN[level], MAIN_R + 0.02, 1.4, -1.0)
    bell = _within(t, MAIN[level][:2], 0.62, 12.0, 15.0)
    deep = inside & (t.middle[:, 2] < MAIN[level][2] - 0.25)
    out_from = t.middle[:, :2] - np.array(MAIN[level][:2])
    round_it = (t.facing[:, :2] * out_from).sum(axis=1) > 0.5 * hypot(*out_from.T)
    collar = _within(t, MAIN[level][:2], COLLAR_R, *COLLAR_Z) & round_it
    tail = _painted(t, style, [("bare", ~fin), ("nozzle", bell & ~fin), ("nozzle", inside), ("bore", deep), ("hull", collar)])
    root = np.array([WING_CUT_X, *s[f"wing_{level}"].tris[np.abs(s[f"wing_{level}"].tris[..., 0] - WING_CUT_X) < 1e-6].mean(axis=0)[1:]])
    parts = [
        Part(f"wing_{level}r", wing, {"root": Anchor(root)}, boxes["wing"], MASSES["wing"], "arm"),
        Part(f"pod_{level}r", pod, {"center": Anchor(POD_MIDDLE[level]), "retro": Anchor(RETRO[level], FORE),
                                    **{k: Anchor(np.array(at) + RCS_LIP_M * np.array(way), way) for k, (at, way) in RCS[level].items()}}, boxes["pod"], MASSES["pod"], "arm"),
        Part(f"tail_{level}r", tail, {"main": Anchor(MAIN[level], AFT), "shaft": Anchor(SHAFT[level], AFT)}, boxes["tail"], MASSES["tail"], "arm"),
    ]  # fmt: skip
    return [unwrapped(p) for p in parts]


def _body_collision() -> dict[str, list[Collision]]:
    s = _sorted()
    hull = _join([s["fuselage"], s["trunk"], s["chin"]])
    hull = hull.pick((hull.tris[..., 0] < 0.62).all(axis=1))  # the housings and the plate's roots are the fittings' and the decks'
    cuts = (0.3, 2.0, 4.4, 7.4, 10.9)
    rack = s["fittings"].pick(s["fittings"].middle[:, 1] < -0.8)
    gun = _join([s["fittings"].pick(s["fittings"].middle[:, 1] > -0.8), s["fuselage"].pick((s["fuselage"].middle[:, 0] > 0.62) & (s["fuselage"].middle[:, 1] > -0.4))])
    nose = s["gun_mount"]
    side = nose.middle[:, 0] > 0.27
    return {
        "fuselage": [_middle_box(f"band_{i}", _clipped(hull, 2, a, b)) for i, (a, b) in enumerate(zip(cuts, cuts[1:]))],
        "canopy": [_middle_box(f"glass_{i}", _clipped(s["canopy"], 2, a, b)) for i, (a, b) in enumerate(((1.4, 3.4), (3.4, 6.9)))],
        "chin": [_middle_box("", _clipped(s["chin"], 2, 0.2, 4.2))],
        "gun_mount": [_middle_box("nose", nose.pick(~side).tris.reshape(-1, 3)), *_sides([_box("side", nose.pick(side).tris.reshape(-1, 3))])],
        "fittings": _sides([_box("root", gun.tris.reshape(-1, 3)), _box("rack", rack.tris.reshape(-1, 3))]),
        "trunk": [_middle_box("block", _clipped(_near_block(s["deck_upper"]), 2, 9.6, 11.6))],
        "deck_upper": [_middle_box("front", _clipped(s["deck_upper"], 2, 5.4, 7.0)), _middle_box("rear", _clipped(s["deck_upper"], 2, 7.0, 11.0))],
        "deck_lower": _sides([_slab_box("panel", s["deck_lower"], 0, DECK_X, WING_CUT_X)]),
    }


def _near_block(deck: Faces) -> Faces:
    """The deck's rear middle, where its block stands over the tail."""
    return deck.pick((deck.tris[..., 0] < 0.65).all(axis=1) & (deck.middle[:, 2] > 9.4))


def _arm_collision(level: str) -> dict[str, list[Collision]]:
    s = _sorted()
    wing, pod, tail = s[f"wing_{level}"], s[f"pod_{level}"], s[f"tail_{level}"]
    steps = (WING_CUT_X, 2.3, 3.1, 4.5)
    fin = tail.middle[:, 0] < FIN_X
    blade = tail.pick((tail.tris[..., 0] < FIN_X + 0.5).all(axis=1) & (np.abs(tail.middle[:, 1]) > 2.0) & fin)  # without the prongs' roots
    return {
        "wing": [_slab_box(f"panel_{i}", wing, 0, a, b) for i, (a, b) in enumerate(zip(steps, steps[1:]))],
        "pod": [_box("nose", _clipped(pod, 2, 6.6, 8.14)), _box("", _clipped(pod, 2, 8.14, 11.85))],
        "tail": [_box("engine", tail.pick(~fin).tris.reshape(-1, 3)), _slab_box("fin", blade, 0, 1.6, 4.0)],
    }


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return source.missing()

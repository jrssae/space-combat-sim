"""The Drakh carrier's hull: one rounded body, its six gun pods on their necks, and the mast
(``assets/drakh_carrier.py`` builds the ship; docs/assets-capital/ships/drakh_carrier.md).

* the body (``drakh_carrier_body``): the source model's hull, horns, fang and ribs as one smooth skin, with what the model
  lacks cut into it: **forty shallow recesses** in the belly, one for each raider (Q264: they hang in them and drop clear
  to launch), and the **beam's mouth**, a dish in the snout;
* the necks and side arms the six gun pods stand on. The pods turn, so they are models of their own
  (``drakh_carrier_guns``); each neck ends in a round seat inside its pod;
* the hardpoints: the snout's beam, a mount and its seat at every pod, a cradle in every recess, the drive's two places on
  the arms' inner faces, which glow teal (``drakh_carrier_paint``).

All in the ship's frame at 7 000 m (x starboard, y up, z aft from the horns' tips). The bow is the end with the horns.
"""

from __future__ import annotations

import dataclasses
import functools

import numpy as np

from ..core import collision as col
from ..core import organic, sdf
from ..core.mesh import Material, Mesh
from ..core.portable_math import hypot
from . import capital as cp
from . import drakh_carrier_body as body
from . import drakh_carrier_guns as guns

LENGTH_M = body.LENGTH_M
MESH_CELL_M = 8.0  # the grid the body's skin is cut on
BODY_TRIANGLES = 116_000
BODY_TOLERANCE_M = 45.0  # how far the body's collision may stand off its skin
BODY_PIECES = 14  # hulls a section, at most, for each of the body's lobes in it
# The body's lobes that get collision hulls of their own, as boxes (lowest corner, highest corner): the starboard horn with
# its root, and the fang. One hull over the head and a horn, or the head and the fang, would close the space between them.
HORN_BOX = ((250.0, -60.0, -60.0), (620.0, 260.0, 560.0))
FANG_BOX = ((-230.0, -700.0, 780.0), (230.0, -60.0, 2150.0))
NORMAL_REACH_M = 10.0
AHEAD, ASTERN, UP, DOWN = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0)

# The damage sections, cut square to the ship: the head, the belly the raiders hang under, and astern of the shoulders the
# middle hull and an arm each side.
BELLY_FROM_Z, STERN_FROM_Z, ARM_FROM_X = 2380.0, 4350.0, 470.0

# The raiders' recesses: five rows along the belly's flat, eight deep (Q264, Q318: forty). A raider is 200 m long, 102 m
# wide and 97 m high, and hangs with its top blade in the recess: each recess leaves it 14 m of room fore and aft and 11 m a
# side, and is 34 m deep.
RECESS_X = (-380.0, -190.0, 0.0, 190.0, 380.0)
RECESS_Z0, RECESS_PITCH_Z, RECESS_ROWS = 2245.0, 270.0, 8
RECESS_HALF = (62.0, 114.0)  # half its width and half its length
RECESS_CORNER_M = 40.0
RECESS_DEPTH_M = 24.0
RECESS_SLOPE_M = 34.0  # its walls fall this far in from its edge: a dimple, no pit
RECESS_BELOW_Y = 110.0  # the belly lies below this, the back above it
CRAFT = "drakh_raider"
CRAFT_SIZE_M = (102.0, 97.0, 200.0)
HANG_M = 55.0  # a hanging raider's middle line lies this far below the belly's skin
HANG_TILT_DEG = 8.0  # its nose down
APPROACH_M = 260.0  # a returning raider is handed to its recess this far below it

# The beam's mouth: a dish in the snout's blunt end.
MOUTH_RAY = ((0.0, 192.0, 380.0), (0.0, 0.0, 1.0))  # onto the snout's foremost place from ahead
MOUTH_RADII = (82.0, 42.0, 50.0)
MOUTH_DEEP_M = 24.0
MOUTH_BLEND_M = 10.0
BEAM_APERTURE_M = 60.0
BEAM_SWING_DEG = 30.0
BEAM_WEAPON = "drakh_beam"

# The necks.
NECK_CELL_M = 2.5
NECK_TRIANGLES, MAST_TRIANGLES = 900, 1200
NECK_ROOT_M = 45.0  # a neck starts at the last of its stations this deep in the hull
NECK_ROOT_STEPS_M = (15.0, 30.0, 45.0)  # how far below its lowest station its root may lie
NECK_ROOT_SHARE = 0.35  # the root's length along the ship, as a share of the lowest station's
NECK_FOOT_UNDER_M = 6.0  # how far under the skin the root's edge must lie
NECK_IN_POD_M = 12.0  # how far a neck's end stands inside its pod's skin
NECK_THIN_SHARE, NECK_THIN_MIN_M = 0.6, 6.0  # a neck's half thickness: this share of its slimmest slice (which leans), and no less than this
SEAT_SHARE = 0.2  # a neck is this share of the pod's thickness long, each way, where it enters the pod


# --- the body ---------------------------------------------------------------------------------------------------------------------
def recesses() -> list[tuple[float, float]]:
    """Every recess's middle (x, z), row by row from the bow, port to starboard."""
    return [(x, RECESS_Z0 + RECESS_PITCH_Z * row) for row in range(RECESS_ROWS) for x in RECESS_X]


def recess_distance(p: np.ndarray) -> np.ndarray:
    """How far a place is, seen from below, from the nearest recess's edge: negative inside one."""
    col_at = np.clip(np.round((p[:, 0] - RECESS_X[0]) / (RECESS_X[1] - RECESS_X[0])), 0, len(RECESS_X) - 1)
    row_at = np.clip(np.round((p[:, 2] - RECESS_Z0) / RECESS_PITCH_Z), 0, RECESS_ROWS - 1)
    dx = np.abs(p[:, 0] - (RECESS_X[0] + col_at * (RECESS_X[1] - RECESS_X[0]))) - (RECESS_HALF[0] - RECESS_CORNER_M)
    dz = np.abs(p[:, 2] - (RECESS_Z0 + row_at * RECESS_PITCH_Z)) - (RECESS_HALF[1] - RECESS_CORNER_M)
    return hypot(np.maximum(dx, 0.0), np.maximum(dz, 0.0)) + np.minimum(np.maximum(dx, dz), 0.0) - RECESS_CORNER_M


def recess_depth(p: np.ndarray) -> np.ndarray:
    """How far the belly's skin is sunk at a place: nothing outside a recess, the whole depth on its floor."""
    t = np.clip(-recess_distance(p) / RECESS_SLOPE_M, 0.0, 1.0)
    below = np.clip((RECESS_BELOW_Y - p[:, 1]) / RECESS_SLOPE_M, 0.0, 1.0)
    return RECESS_DEPTH_M * t * t * (3.0 - 2.0 * t) * below


def _recessed(whole: sdf.Field) -> sdf.Field:
    """The body with the recesses sunk into its belly: shallow dimples with sloping walls."""
    def fn(p: np.ndarray) -> np.ndarray:
        return whole(p) + recess_depth(p)

    return sdf.Field(fn, whole.lo, whole.hi, lipschitz=max(whole.lipschitz, 1.6) + RECESS_DEPTH_M * 1.5 / RECESS_SLOPE_M, slack=whole.slack)


def on_skin(field: sdf.Field, ray: tuple[tuple[float, float, float], tuple[float, float, float]], step_m: float = 1.0, reach_m: float = 900.0) -> np.ndarray:
    """Where a ray from outside first meets the body's skin."""
    start, way = (np.asarray(v, dtype=float) for v in ray)
    along = np.arange(0.0, reach_m, step_m)
    values = field(start + along[:, None] * way)
    inside = np.nonzero(values < 0.0)[0]
    if len(inside) == 0 or inside[0] == 0:
        raise ValueError(f"the ray from {start} does not meet the body from outside")
    k = int(inside[0])
    return start + (along[k - 1] + step_m * values[k - 1] / (values[k - 1] - values[k])) * way


@functools.lru_cache(maxsize=1)
def mouth() -> tuple[np.ndarray, np.ndarray]:
    """The beam's mouth: the middle of the dish that cuts it, and the middle of its floor, where the beam starts."""
    tip = on_skin(body.body(), MOUTH_RAY)
    return tip + np.array([0.0, 0.0, MOUTH_DEEP_M - MOUTH_RADII[2]]), tip + np.array([0.0, 0.0, MOUTH_DEEP_M])


@functools.lru_cache(maxsize=1)
def body_field() -> sdf.Field:
    """The body as drawn: rounded, with its recesses and its mouth."""
    dish = sdf.ellipsoid(MOUTH_RADII, tuple(mouth()[0]))
    return sdf.smooth_subtract(_recessed(body.body()), dish, MOUTH_BLEND_M)


def _regions() -> dict[str, sdf.Field]:
    wide = 4.0 * LENGTH_M
    slab = lambda z0, z1, x0=-wide, x1=wide: sdf.box((x1 - x0, wide, z1 - z0), (0.5 * (x0 + x1), 0.0, 0.5 * (z0 + z1)))  # noqa: E731
    return {"bow": slab(-wide, BELLY_FROM_Z), "belly": slab(BELLY_FROM_Z, STERN_FROM_Z), "stern": slab(STERN_FROM_Z, wide, -ARM_FROM_X, ARM_FROM_X),
            "arm_r": slab(STERN_FROM_Z, wide, ARM_FROM_X, wide), "arm_l": slab(STERN_FROM_Z, wide, -wide, -ARM_FROM_X)}


def cradle_points() -> list[cp.Hardpoint]:
    """A cradle in every recess, where the hanging raider's middle is: its nose to the bow, and it leaves straight down."""
    field = body.body()
    out = []
    for k, (x, z) in enumerate(recesses()):
        skin = on_skin(field, ((x, -LENGTH_M / 10.0, z), UP))
        row, column = divmod(k, len(RECESS_X))
        out.append(cp.Hardpoint(f"cradle_{row + 1}_{column + 1}", cp.CRADLE, skin + np.array([0.0, -HANG_M, 0.0]), AHEAD, DOWN,
                                {"craft": CRAFT, "approach_m": APPROACH_M, "hangs": True, "tilt_deg": HANG_TILT_DEG,
                                 "recess_m": [2.0 * RECESS_HALF[0], RECESS_DEPTH_M, 2.0 * RECESS_HALF[1]]}))
    return out


def drive_place(side: float = 1.0) -> np.ndarray:
    """The middle of an arm's inner face, where the drive's push comes from."""
    field = body.body()
    z = 5400.0
    y = float(np.mean([on_skin(field, ((side * 900.0, 600.0, z), DOWN))[1], on_skin(field, ((side * 900.0, -600.0, z), UP))[1]]))
    return on_skin(field, ((side * 560.0, y, z), (side, 0.0, 0.0)))


def body_points() -> dict[str, list[cp.Hardpoint]]:
    """The body's hardpoints by section."""
    beam = cp.Hardpoint("beam_snout", cp.BEAM, tuple(mouth()[1]), AHEAD, UP, {"weapon": BEAM_WEAPON, "arc_deg": BEAM_SWING_DEG, "aperture_m": BEAM_APERTURE_M})
    drive = lambda side, name: cp.Hardpoint(name, cp.ENGINE, tuple(drive_place(side)), AHEAD, UP, {"share": 0.5, "radius_m": 60.0})  # noqa: E731
    pods = guns.points()
    return {"bow": [beam, *pods["bow"]], "belly": cradle_points(), "stern": pods["stern"], "arm_r": [drive(1.0, "drive_arm_r")], "arm_l": [drive(-1.0, "drive_arm_l")]}


def _lobes() -> list[sdf.Field]:
    """Whose collision each place of the body's skin is: a horn's or the fang's inside their boxes, the rest of the body's
    everywhere else."""
    whole = body.body()
    box = lambda lo, hi: sdf.box(tuple(np.subtract(hi, lo)), tuple(0.5 * np.add(lo, hi)))  # noqa: E731
    port = tuple(tuple(v * np.array([-1.0, 1.0, 1.0])) for v in HORN_BOX)
    rest = sdf.Field(lambda p: np.zeros(len(p)), whole.lo, whole.hi)
    return [rest, box(*HORN_BOX), box((port[1][0], port[0][1], port[0][2]), (port[0][0], port[1][1], port[1][2])), box(*FANG_BOX)]


def body_modules(skin: Material) -> list[cp.Module]:
    """The body, a module a damage section."""
    field = body_field()
    out = organic.sectioned(field, _regions(), MESH_CELL_M, BODY_TRIANGLES, skin, BODY_TOLERANCE_M, max_pieces=BODY_PIECES, skin=cp.SKIN_HULL,
                            hardpoints=body_points(), parts=_lobes())
    # The arms are one skin with the body, each kept as it was meshed (a mirrored twin would not meet the stern's edge).
    return [dataclasses.replace(m, side=cp.LONE) if m.name.startswith("arm_") else m for m in out]


# --- the necks --------------------------------------------------------------------------------------------------------------------
def _meshed(field: sdf.Field, triangles: int, material: Material) -> Mesh:
    return sdf.mesh(field, NECK_CELL_M, material, triangles)


def blade(a0: np.ndarray, a1: np.ndarray, b0: np.ndarray, b1: np.ndarray, radius: float) -> sdf.Field:
    """A flat blade with round edges: everything within ``radius`` of the flat four-cornered sheet a0, a1, b1, b0."""
    corners = np.array([a0, a1, b1, b0], dtype=float)
    e1 = (corners[1] - corners[0]) / np.linalg.norm(corners[1] - corners[0])
    n = np.cross(e1, corners[3] - corners[0])
    n /= np.linalg.norm(n)
    e2 = np.cross(n, e1)
    flat = np.stack([(corners - corners[0]) @ e1, (corners - corners[0]) @ e2], axis=1)
    first, second = flat[1] - flat[0], flat[2] - flat[1]
    turn = np.sign(first[0] * second[1] - first[1] * second[0])

    def fn(p: np.ndarray) -> np.ndarray:
        q = p - corners[0]
        uv = np.stack([q @ e1, q @ e2], axis=1)
        near, inside = np.full(len(p), np.inf), np.ones(len(p), dtype=bool)
        for k in range(4):
            a, d = flat[k], flat[(k + 1) % 4] - flat[k]
            t = np.clip(((uv - a) @ d) / (d @ d), 0.0, 1.0)
            near = np.minimum(near, np.linalg.norm(uv - a - t[:, None] * d, axis=1))
            inside &= turn * (d[0] * (uv[:, 1] - a[1]) - d[1] * (uv[:, 0] - a[0])) >= 0.0
        return hypot(np.where(inside, 0.0, near), q @ n) - radius

    return sdf.Field(fn, corners.min(axis=0) - radius, corners.max(axis=0) + radius)


def neck_field(pod: dict) -> sdf.Field:
    """What a pod stands on: a blade from inside the hull to inside the pod, round at its edges, with the model's outline from its
    wide foot to its slim waist. Under the pod it narrows to a short seat, so the pod turns round it (the model's widens again
    there, under a pod that stands still)."""
    stations = pod["stations"]
    run, thin_axis = (1, 0) if pod["stand"] == "neck" else (0, 1)
    thin = max(NECK_THIN_SHARE * min(s["half"][thin_axis] for s in stations), NECK_THIN_MIN_M)
    middles = [np.asarray(s["middle"], dtype=float) for s in stations]
    # Near the pod it is no longer than its seat plus its distance from the pod's skin, so the pod's ends swing clear over it.
    seat = max(SEAT_SHARE * pod["thick"], thin + 1.0)
    off = [max(abs(pod["middle"][run] - s["middle"][run]) - 0.5 * pod["thick"], 0.0) for s in stations]
    halves = [np.array([0.0, 0.0, max(min(s["half"][2], seat + gap) - thin, 1.0)]) for s, gap in zip(stations, off, strict=True)]
    # Its ends go a little way into the hull and into the pod, on the pod's turning axis, and no farther: a neck hidden for most
    # of its length is drawn for nothing.
    whole = body_field()
    deep = np.flatnonzero(whole.fn(np.array(middles)) < -NECK_ROOT_M)
    first = int(deep[-1]) if len(deep) else 0
    middles, halves = middles[first:], halves[first:]
    if not len(deep):
        # Below its lowest station it runs on to a narrower root, as far as puts the root's whole edge under the skin.
        down = (middles[0] - middles[1]) / np.linalg.norm(middles[1] - middles[0])
        root = NECK_ROOT_SHARE * halves[0]
        edge = np.linspace(-1.0, 1.0, 9)[:, None] * root
        for further in NECK_ROOT_STEPS_M:
            if float(whole.fn(middles[0] + further * down + edge).max()) < -(thin + NECK_FOOT_UNDER_M):
                break
        middles, halves = [middles[0] + further * down, *middles], [root, *halves]
    top = np.asarray(pod["middle"], dtype=float)
    top[run] -= np.sign(top[run] - middles[-1][run]) * max(0.5 * pod["thick"] - NECK_IN_POD_M, 0.0)
    middles[-1] = top
    parts = [blade(middles[k] - halves[k], middles[k] + halves[k], middles[k + 1] - halves[k + 1], middles[k + 1] + halves[k + 1], thin)
             for k in range(len(middles) - 1)]
    return sdf.smooth_union(*parts, blend=0.5 * thin)


def neck_module(pod: dict, dark: Material) -> cp.Module:
    """A starboard pod's neck or side arm, in its section."""
    name = pod["name"]
    neck = neck_field(pod)
    foot, head = np.asarray(pod["foot"]["middle"]), np.asarray(pod["head"]["middle"])
    stand = cp.module(f"neck_{name}_r", _meshed(neck, NECK_TRIANGLES, dark),
                      [col.capsule_between(f"neck_{name}_r", tuple(foot), tuple(head), max(pod["foot"]["half"][2], 12.0) * 0.6)], solid=sdf.solid(neck), skin=cp.SKIN_NONE)
    return stand.in_section(guns.SECTION_OF[name]).on_side(cp.RIGHT)


def mast_module(skin: Material) -> cp.Module:
    """The mast on the back, behind the snout: a low cap on a short fin."""
    cap, stem = body.table()["mast"]["cap"], body.table()["mast"]["stem"]
    box = lambda b: (0.5 * (np.asarray(b["min"]) + np.asarray(b["max"])), 0.5 * (np.asarray(b["max"]) - np.asarray(b["min"])))  # noqa: E731
    (cap_at, cap_half), (stem_at, stem_half) = box(cap), box(stem)
    field = sdf.smooth_union(sdf.ellipsoid(tuple(cap_half), tuple(cap_at)),
                             sdf.ellipsoid((stem_half[0], stem_half[1] + 40.0, stem_half[2]), tuple(stem_at - (0.0, 20.0, 0.0))), blend=8.0)
    shape = col.box("mast", tuple(0.5 * (cap_at + stem_at)), tuple(2.0 * np.maximum(cap_half, stem_half) + (0.0, abs(cap_at[1] - stem_at[1]), 0.0)))
    return cp.module("mast", _meshed(field, MAST_TRIANGLES, skin), [shape], solid=sdf.solid(field), skin=cp.SKIN_NONE).in_section("bow")


def modules(skin: Material, dark: Material) -> list[cp.Module]:
    """Every module in its section: the body's five, the mast, and the starboard neck of each pair of pods."""
    return [*body_modules(skin), mast_module(dark), *(neck_module(pod, dark) for pod in body.table()["pods"])]


__all__ = ["BEAM_SWING_DEG", "BODY_TRIANGLES", "CRAFT", "CRAFT_SIZE_M", "HANG_M", "HANG_TILT_DEG", "LENGTH_M", "RECESS_DEPTH_M", "RECESS_HALF",
           "RECESS_ROWS", "RECESS_X", "body_field", "body_modules", "cradle_points", "drive_place", "modules", "mouth", "neck_field", "neck_module", "on_skin",
           "recess_depth", "recess_distance", "recesses"]

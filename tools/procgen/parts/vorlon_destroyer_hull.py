"""The Vorlon transport's hull as capital modules: its source model's own shells (``parts/vorlon_destroyer_source.py``) sorted into damage
sections, each in its paint with its collision and hardpoints (docs/assets-capital/ships/vorlon_destroyer.md).

Frame: x to starboard, y up, z aft from the prongs' tips, meters. Round the axis:

* four **prongs** lead, at the top, the bottom and the sides; from their tips four green beams meet between them, and the main beam goes
  on from there;
* the **fore** body, four pointed lobes round a core whose cone looks ahead;
* the **waist**, four long lobes back to the head, and four tubes on the diagonals whose mouths look ahead;
* the **head**, and at its end the **stern** with its ring of sixteen slots, the gravity drive's light;
* four **petals** hinged at the stern, each a piece of its own, built open.
"""

from __future__ import annotations

import functools
import math

import numpy as np

from ..core import collision as col
from ..core.portable_math import hypot
from ..core.textures import Marking
from ..styles import Style
from ..styles import vorlon_destroyer as look
from . import Part
from . import capital as cp
from . import vorlon_destroyer_source as source
from .brakiri_avioki_hull import _mesh
from .centauri_vorchan_hull import clipped
from .vorlon_fighter_source import skin

AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
PETALS = {"petal_starboard": 0, "petal_top": 1, "petal_port": 2, "petal_bottom": 3}  # quarter turns from starboard
MOVE_S = 6.0  # a petal's way from one pose to the other
STERN_Z = 88.0  # the head is cut here into the reactor's part and the engine's
MEETING_POINT = (0.0, 0.0, 0.0)  # where the four green beams meet: midway between the prongs' tips
TIP_IN_M = 0.1  # a beam starts this far inside its prong's tip
WEAPON = "ancient_lance_small"
SWING_DEG = 180.0  # the main beam goes any way its own hull leaves free; the game looks for the hull along each line
DRIVE_Z, DRIVE_R = 98.2, 4.0
DRIVE_FROM_Z = 97.0  # the drive's light starts here
DARK_FROM_Z = 94.0  # the faces wholly aft of this are near black in both colorings: the far mesh draws them with the drive, which has no red
SLOTS, SLOT_RADII_M, SLOT_HALF_DEG = 16, (2.85, 3.95), 7.2  # the ring's slots, how far out they reach, and half a slot
SLOT_Z = (97.5, 98.85)
SPILL_M, SPILL = 0.9, 0.22  # the slots' light on the skin round them: how far it reaches, and its share of theirs
TUBE_AT, TUBE_R, TUBE_END_Z = 4.11, 1.4, 59.0  # a tube's axis off the ship's both ways, its bore, and its floor
TUBE_LIGHT_M = 0.42
MOUTH_R, MOUTH_END_Z = 2.5, 76.3  # the middle mouth's bore and its floor
RUNGS_M = 0.62  # the striping inside a prong: one rung this often along it
HULL_POINTS = 24
PETAL_CUTS_M = (0.0, 7.0, 14.0, 21.0, 28.0, 36.0, 45.0)  # a petal's collision, cut along it from the hinge


def _soup(tris: np.ndarray) -> np.ndarray:
    return skin(tris)


def _roles(tris: np.ndarray, role: str) -> np.ndarray:
    return np.full(len(tris), role, dtype=object)


def _normals(tris: np.ndarray) -> np.ndarray:
    return np.cross(tris[:, 1, :3] - tris[:, 0, :3], tris[:, 2, :3] - tris[:, 0, :3])


def _bore(tris: np.ndarray, x: float, y: float, radius: float, end: float) -> np.ndarray:
    """Which faces line a bore along the ship round (x, y): inside its radius and facing its middle or its mouth."""
    c = tris[..., :3].mean(axis=1) - np.array([x, y, 0.0])
    n = _normals(tris)
    inward = (n[:, :2] * c[:, :2]).sum(axis=1) <= 0.0
    return (tris[..., 2].max(axis=1) < end) & (hypot(c[:, 0], c[:, 1]) < radius) & inward


def _run_hulls(name: str, tris: np.ndarray, cuts: tuple[float, ...], axis: int = 2) -> list[col.Shape]:
    """A convex hull round the faces' share between each two cuts along ``axis``."""
    out = []
    for k, (lo, hi) in enumerate(zip(cuts, cuts[1:], strict=False)):
        share = clipped(clipped(tris, axis, lo, True), axis, hi, False)
        if len(share):
            out.append(col.hull(f"{name}_{k}", np.unique(np.round(share.reshape(-1, 3), 3), axis=0), HULL_POINTS, strict=False))
    return out


# --- the petals ------------------------------------------------------------------------------------------------------------------------
def quarter(points: np.ndarray, turns: int) -> np.ndarray:
    return source.turned(points, 90.0 * turns)


def hinge(name: str) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    """Where a petal hinges, and the axis it turns about, right-handed, to close."""
    k = PETALS[name]
    at = quarter(np.array([source.HINGE_OUT_M, 0.0, source.HINGE_Z]), k)
    axis = quarter(np.array([0.0, 1.0, 0.0]), k)
    return tuple(float(c) for c in at), tuple(float(c) for c in axis)


@functools.lru_cache(maxsize=1)
def _petal() -> tuple[np.ndarray, np.ndarray, tuple[np.ndarray, ...]]:
    """The starboard petal as drawn: its faces, their paint, and the points of its collision hulls."""
    leaf, strut = source.petal()
    out = np.array([math.cos(math.radians(source.CLOSED_DEG + 0.5)), 0.0, math.sin(math.radians(source.CLOSED_DEG + 0.5))])
    outer = _normals(leaf) @ out > 0.0
    role = np.where(outer, "petal", "petal_inside").astype(object)
    points = leaf.reshape(-1, 3)
    along = hypot(points[:, 0] - source.HINGE_OUT_M, points[:, 2] - source.HINGE_Z)
    groups = []
    for lo, hi in zip(PETAL_CUTS_M, PETAL_CUTS_M[1:], strict=False):
        band = points[(along >= lo - 1.2) & (along <= hi + 1.2)]
        # In three across: the leaf is dished, and its free end is notched between two horns.
        edges = np.linspace(-1.0, 1.0, 4) * float(np.abs(band[:, 1]).max())
        for a, b in zip(edges, edges[1:], strict=False):
            groups.append(band[(band[:, 1] >= a - 0.6) & (band[:, 1] <= b + 0.6)])
    s = strut.reshape(-1, 3)
    groups += [s[s[:, 0] < 17.0], s[s[:, 0] >= 14.0]]
    return np.concatenate([leaf, strut]), np.concatenate([role, _roles(strut, "petal")]), tuple(g for g in groups if len(g) > 8)


def petal(name: str, style: Style) -> cp.Module:
    tris, role, groups = _petal()
    k = PETALS[name]
    shapes = [col.hull(f"{name}_{j}", _solid_points(quarter(g, k)), HULL_POINTS, strict=False) for j, g in enumerate(groups)]
    made = cp.module(name, _mesh(_soup(quarter(tris, k)), role, style), shapes, skin=cp.SKIN_NONE)
    return made.in_section(name).on_side(cp.LONE)


def _solid_points(points: np.ndarray) -> np.ndarray:
    points = np.unique(np.round(points, 3), axis=0)
    middle = points.mean(axis=0)
    thin = np.linalg.svd(points - middle, full_matrices=False)[2][-1]
    return points if float(np.ptp((points - middle) @ thin)) > 0.1 else np.concatenate([points + 0.05 * thin, points - 0.05 * thin])


# --- the hull --------------------------------------------------------------------------------------------------------------------------
def tips() -> dict[str, tuple[float, float, float]]:
    """Where each prong's beam starts, by the prong's quarter."""
    prong = source.shells()["prong"].reshape(-1, 3)
    fore = prong[prong[:, 2] < TIP_IN_M]
    at = np.array([0.5 * float(fore[:, 0].min() + fore[:, 0].max()), 0.0, TIP_IN_M])
    return {where: tuple(float(c) for c in quarter(at, k)) for where, k in source.QUARTERS.items()}


def _emitter(where: str) -> cp.Hardpoint:
    at = tips()[where]
    return cp.Hardpoint(f"emitter_{where}", cp.EMITTER, at, tuple(np.asarray(MEETING_POINT) - np.asarray(at)), AHEAD)


def _round_axis(names: tuple[str, ...], where: str) -> list[np.ndarray]:
    """The shells of these kinds on one quarter."""
    out = []
    for name in names:
        tris = quarter(source.shells()[name], source.QUARTERS[where])
        out.append(tris)
        if name == "relief_strip":  # a pair of them, one each side of the quarter's middle
            other = source.shells()[name] * np.array([1.0, -1.0, 1.0])
            out.append(quarter(other[:, ::-1], source.QUARTERS[where]))
    return out


WAIST = ("main_lobe", "relief", "relief_strip", "relief_boss", "relief_fin")


def modules(style: Style) -> tuple[cp.Module, ...]:
    """Every module in its section: the middle ones, the starboard ones (the framework mirrors them) and the four petals."""
    shells = source.shells()
    out: list[cp.Module] = []

    def add(name: str, section: str, tris: np.ndarray, role: np.ndarray, shapes: list[col.Shape], side: str = cp.CENTRE, points: tuple = (),
            soup: np.ndarray | None = None) -> None:
        made = cp.module(name, _mesh(_soup(tris) if soup is None else soup, role, style), shapes, points, skin=cp.SKIN_NONE)
        out.append(made.in_section(section).on_side(side))

    sides = (("top", "top", cp.CENTRE), ("bottom", "bottom", cp.CENTRE), ("r", "r", cp.RIGHT))
    for where, end, side in sides:
        prong = quarter(shells["prong"], source.QUARTERS[where])
        add(f"prong_{end}", f"prong_{end}", prong, _roles(prong, "prong"), _run_hulls(f"prong_{end}", prong, (0.0, 4.0, 8.0, 12.0, 17.0, 26.0)), side, (_emitter(where),))
    main = cp.Hardpoint("main_beam", cp.BEAM, MEETING_POINT, AHEAD, UP, {"weapon": WEAPON, "arc_deg": SWING_DEG, "aperture_m": 0.0})
    core = shells["core"]
    add("core", "fore", core, _roles(core, "skin"), _run_hulls("core", core, (20.8, 25.0, 32.3)), points=(main,))
    for where, end, side in sides:
        lobe = np.concatenate(_round_axis(("pointed_lobe", "fin"), where))
        own = quarter(shells["pointed_lobe"], source.QUARTERS[where])
        across = 0 if where != "r" else 1
        halves = [h for low, high in ((-9.0, 0.0), (0.0, 9.0)) for h in (clipped(clipped(own, across, low, True), across, high, False),)]
        shapes = [s for j, h in enumerate(halves) for s in _run_hulls(f"pointed_{end}_{j}", h, (14.3, 20.0, 33.0))]
        add(f"pointed_lobe_{end}", "fore", lobe, _roles(lobe, "skin"), shapes, side)
        waist = np.concatenate(_round_axis(WAIST, where))
        own = quarter(shells["main_lobe"], source.QUARTERS[where])
        add(f"main_lobe_{end}", "waist", waist, _roles(waist, "skin"), _run_hulls(f"main_lobe_{end}", own, (30.0, 46.0, 50.0, 58.0, 67.2)), side)
    for end, turns, y in (("upper_r", 0, 1.0), ("lower_r", 3, -1.0)):
        tube = quarter(shells["tube_lobe"], turns)
        role = np.where(_bore(tube, TUBE_AT, y * TUBE_AT, TUBE_R, TUBE_END_Z + 0.1), "mouth", "skin").astype(object)
        add(f"tube_{end}", "waist", tube, role, _run_hulls(f"tube_{end}", tube, (52.4, 60.0, 67.0, 73.8)), cp.RIGHT)
    head, whole = shells["head"], _soup(shells["head"])
    role = np.where(_bore(head, 0.0, 0.0, MOUTH_R, MOUTH_END_Z), "mouth", "skin")
    role = np.where(head[..., 2].min(axis=1) > DARK_FROM_Z, "drive", role).astype(object)
    for name, above, cuts in (("head", False, (43.3, 52.0, 62.0, 70.0, 79.0, STERN_Z)), ("stern", True, (STERN_Z, 94.0, 97.6, 100.1))):
        parts = [(r, clipped(whole[role == r], 2, STERN_Z, above)) for r in ("skin", "mouth", "drive")]
        soup = np.concatenate([p for _, p in parts])
        paint = np.concatenate([_roles(p, r) for r, p in parts])
        points: tuple = ()
        if name == "stern":
            # A part of their own, for the drive's light falls on the stern alone: on their skin it could not follow the thrust.
            brackets = np.concatenate([quarter(shells["bracket"], k) for k in range(4)] + [_eighth(quarter(shells["bracket"], k)) for k in range(4)])
            made = _mesh(_soup(brackets), _roles(brackets, "skin"), style)
            part = Part("brackets", made, {}, [], round(made.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
            out.append(cp.Module(part, (), section=name, skin=cp.SKIN_NONE, covered=False))
            points = (cp.Hardpoint("drive", cp.ENGINE, (0.0, 0.0, DRIVE_Z), AHEAD, UP, {"share": 1.0, "radius_m": DRIVE_R}),)
        add(name, name, soup[..., :3], paint, _run_hulls(name, clipped(head, 2, STERN_Z, above), cuts), points=points, soup=soup)
    return (*out, *(petal(name, style) for name in PETALS))


def _eighth(tris: np.ndarray) -> np.ndarray:
    """The points turned an eighth of the way round the axis."""
    c = math.sqrt(0.5)
    x, y, z = np.moveaxis(tris, -1, 0)
    return np.stack([c * (x - y), c * (x + y), z], axis=-1)


# --- the lights ------------------------------------------------------------------------------------------------------------------------
def drive_glow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The drive's light at a place on the stern, 0 to 1: full in the slots, a soft spill on the skin round them that looks aft (none on
    the stern's sides, or the far mesh's long faces there would count as the drive's)."""
    p = np.asarray(points, dtype=float)
    aft = np.clip(np.asarray(normals, dtype=float)[:, 2] / 0.3, 0.0, 1.0)
    radius = hypot(p[:, 0], p[:, 1])
    step = 2.0 * math.pi / SLOTS
    turn = np.arctan2(p[:, 1], p[:, 0])
    side = (np.abs(turn - step * np.round(turn / step)) - math.radians(SLOT_HALF_DEG)) * radius
    off = hypot(np.maximum(side, 0.0), np.maximum(np.maximum(SLOT_RADII_M[0] - radius, radius - SLOT_RADII_M[1]), 0.0))
    near = np.clip(1.0 - off / SPILL_M, 0.0, 1.0)
    return np.where(p[:, 2] < DRIVE_FROM_Z, 0.0, np.where(off < 0.02, 1.0, SPILL * near * near * aft))


def tube_glow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The small light at the bottom of a tube."""
    del normals
    p = np.asarray(points, dtype=float)
    off = hypot(np.abs(p[:, 0]) - TUBE_AT, np.abs(p[:, 1]) - TUBE_AT)
    return np.where((p[:, 2] > TUBE_END_Z - 2.5) & (p[:, 2] < TUBE_END_Z + 0.2), np.exp(-((off / TUBE_LIGHT_M) ** 2)), 0.0)


def prong_glow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The striping on a prong's inner side: rungs along the faces that look at the ship's axis, fading toward the root."""
    p, n = np.asarray(points, dtype=float), np.asarray(normals, dtype=float)
    radius = np.maximum(hypot(p[:, 0], p[:, 1]), 1e-6)
    inward = -(p[:, 0] * n[:, 0] + p[:, 1] * n[:, 1]) / radius
    rung = 0.5 + 0.5 * np.cos(2.0 * math.pi * p[:, 2] / RUNGS_M)
    return np.clip((inward - 0.68) / 0.18, 0.0, 1.0) * np.clip((rung - 0.3) / 0.25, 0.12, 1.0) * np.clip((24.0 - p[:, 2]) / 8.0, 0.0, 1.0)


def petal_glow(name: str):  # noqa: ANN201
    """The light of a petal's underside: even over the leaf's inner face, a little stronger toward its rim's veins."""
    k = PETALS[name]
    angle = math.radians(source.CLOSED_DEG + 0.5)
    out = quarter(np.array([math.cos(angle), 0.0, math.sin(angle)]), k)

    def cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        del points
        return np.clip(-(np.asarray(normals, dtype=float) @ out) / 0.3, 0.0, 1.0)

    return cover


def markings() -> tuple[tuple[str, Marking], ...]:
    """Every light of the ship's own, by the module that carries it."""
    out = [("stern", Marking.glow("stern", *look.DRIVE_GLOW, drive_glow))]
    out += [(key, Marking.glow(key, *look.TUBE_GLOW, tube_glow)) for key in ("tube_upper_r", "tube_upper_l", "tube_lower_r", "tube_lower_l")]
    out += [(key, Marking.glow(key, *look.PRONG_GLOW, prong_glow)) for key in ("prong_top", "prong_bottom", "prong_r", "prong_l")]
    out += [(key, Marking.glow(key, *look.PETAL_GLOW, petal_glow(key))) for key in PETALS]
    return tuple(out)


__all__ = ["MEETING_POINT", "MOVE_S", "PETALS", "STERN_Z", "WEAPON", "drive_glow", "hinge", "markings", "modules", "petal", "petal_glow", "prong_glow", "quarter", "tips", "tube_glow"]

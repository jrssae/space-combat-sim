"""The Vorlon heavy cruiser's hull as capital modules: its source model's own shells (``parts/vorlon_heavy_cruiser_source.py``) sorted into
damage sections, each in its paint with its collision and hardpoints (docs/assets-capital/ships/vorlon_heavy_cruiser.md).

Frame: x to starboard, y up, z aft from the claws' tips, meters; x and y are zero on the axis the claws stand round. From the bow:

* four **claws**, two a side, that never move; from their tips four green beams meet in the middle between them, and the main beam goes on
  from there. Teeth line their inner faces;
* the **fore** body between them, with its lobes and tendrils;
* the **waist**: the claws' roots with the gray band, the arms, and the lobes above and below;
* a **side lobe** each side, whose skin opens for the fighters: the hall behind it is a closed pocket, and at rest nothing of it shows;
* the **bulb**, and at its end the **stern** with four deep scoops, the gravity drive's light;
* the **crest**, the small body on top. It never leaves the ship.
"""

from __future__ import annotations

import functools
import math

import numpy as np

from ..core import collision as col
from ..core import stl_clean
from ..core.curved_refine import Skin, denser, skinned
from ..core.portable_math import hypot
from ..styles import Style
from ..styles import vorlon_heavy_cruiser as look
from . import Part
from . import capital as cp
from . import vorlon_heavy_cruiser_source as source
from .brakiri_avioki_hull import _mesh
from .centauri_vorchan_hull import clipped
from .vorlon_ship import AHEAD, UP, emitter, main_beam, normals, roles, run_hulls

MEETING_POINT = (0.0, 0.0, 0.0)  # where the four green beams meet: midway between the claws' tips
TIP_IN_M = 1.0  # a beam starts this far inside its claw's tip
WEAPON = "ancient_lance"
ROOT_Z = 860.0  # a claw is cut here into the part that breaks off and its root, which the hull is built on
STERN_Z = 1405.0  # the bulb is cut here into the reactor's part and the engine's
SCOOP_AT, SCOOP_FLOOR_Z, SCOOP_R = (38.5, 29.0), 1423.0, 24.0
ROOT_BLUE_Z = (840.0, 985.0)  # the roots' inner faces are blue skin from here to here
# The opening in a side lobe: where it forms, how wide, and how far round it the skin gives way.
OPENING_Y, OPENING_Z, OPENING_R, OPENING_REACH_M = 0.0, 1010.0, 10.5, 24.0
OPENING_X = 173.0
HALL_RIM_M, HALL_END_M, HALL_END_X = (20.0, 38.0), (17.0, 32.0), 115.0  # half its height and length at the skin and at its inner end
MOUTH_X = 163.0  # the bay's mouth as the framework reads it, short of the skin, so that no face of the skin counts as the hall's
BAY_DEPTH_M = MOUTH_X - HALL_END_X
BERTH_X = 138.0  # where the middle of a waiting fighter lies
FIGHTER, FIGHTERS_A_SIDE = "vorlon_fighter", 3
POD_NOSE_Z, POD_NOSE_IN_M = (1098.0, 1150.0), 2.9  # a side pod's nose is drawn in by this much, less and less from the first place to the second
CLAW_CUTS = (0.0, 45.0, 110.0, 190.0, 280.0, 380.0, 480.0, 580.0, 670.0, 760.0, ROOT_Z)
ROOT_CUTS = (ROOT_Z, 905.0, 945.0, 985.0, 1085.0, 1135.0, 1195.0, 1280.0, 1380.0, 1481.0)
ROOT_CUT_X = 122.0  # the roots' hulls are cut across here too: a fighter passes between the upper and the lower one


def _drawn_in(tris: np.ndarray) -> np.ndarray:
    """A side pod with its nose drawn in toward the ship: in the model it lies in its lobe's skin for thirty meters, and shows there as teeth."""
    skin = denser(skinned(tris[..., :3], source.CREASE_DEG), lambda p: (p[:, 2] > POD_NOSE_Z[0] - 15.0) & (p[:, 2] < POD_NOSE_Z[1] + 5.0), 6.0)
    out = np.concatenate(Skin(skin.points, skin.normals, skin.faces).corners(), axis=2)
    aft = np.clip((out[..., 2] - POD_NOSE_Z[0]) / (POD_NOSE_Z[1] - POD_NOSE_Z[0]), 0.0, 1.0)
    out[..., 0] -= POD_NOSE_IN_M * (1.0 - aft)
    return out


def _patch(name: str) -> np.ndarray:
    """A side lobe with corners close enough round its opening for the skin to give way smoothly."""
    tris = source.shells()[name]
    skin = skinned(tris[..., :3], source.CREASE_DEG)

    def within(radius: float):  # noqa: ANN202
        return lambda p: (hypot(p[:, 1] - OPENING_Y, p[:, 2] - OPENING_Z) < radius) & (p[:, 0] > 0.0)

    for radius, edge in ((OPENING_REACH_M + 26.0, 9.0), (OPENING_REACH_M + 10.0, 4.5), (OPENING_REACH_M + 2.0, 2.4), (9.0, 1.2), (5.0, 0.7)):
        skin = denser(skin, within(radius), edge)
    return np.concatenate(Skin(skin.points, skin.normals, skin.faces).corners(), axis=2)


@functools.lru_cache(maxsize=1)
def drawn() -> dict[str, np.ndarray]:
    """Every big shell as drawn, the side lobe ready to open and the pod beside it drawn in."""
    return {**source.shells(), "lobe_side": _patch("lobe_side"), "side_pod": _drawn_in(source.shells()["side_pod"])}


def smooth_groups(soup: np.ndarray) -> np.ndarray:
    """A label a face: faces that shade smoothly into each other have the same one, so a hollow behind a sharp rim has its own."""
    corners = soup.reshape(-1, 6)
    keys = np.round(corners / 1e-3).astype(np.int64)
    _, faces = np.unique(keys, axis=0, return_inverse=True)
    faces = faces.reshape(-1, 3)
    return np.unique(stl_clean.shell_labels(faces, int(faces.max()) + 1), return_inverse=True)[1].reshape(-1)


def _hollows(soup: np.ndarray, reach: tuple[float, float], from_z: float = -math.inf) -> np.ndarray:
    """Which faces belong to a group no wider and higher than ``reach``, all of it aft of ``from_z``: the scoops, bores and cups."""
    label = smooth_groups(soup)
    out = np.zeros(len(soup), dtype=bool)
    for k in range(int(label.max()) + 1):
        p = soup[label == k][..., :3].reshape(-1, 3)
        size = np.ptp(p, axis=0)
        out[label == k] = size[0] < reach[0] and size[1] < reach[1] and float(p[:, 2].min()) > from_z
    return out


def claw_roles(soup: np.ndarray) -> np.ndarray:
    """A claw's paint: skin outside; inside, gray plates under the teeth and blue skin at the root."""
    label, n = smooth_groups(soup), normals(soup)
    size = np.linalg.norm(n, axis=1)
    inner = np.zeros(len(soup), dtype=bool)
    for k in range(int(label.max()) + 1):
        mine = label == k
        inner[mine] = float(n[mine, 0].sum()) < -0.5 * float(size[mine].sum())
    z = soup[..., 2].mean(axis=1)
    return np.where(~inner | (z > ROOT_BLUE_Z[1]), "claw", np.where(z > ROOT_BLUE_Z[0], "root", "lining")).astype(object)


def tips() -> dict[str, tuple[float, float, float]]:
    """Where the starboard claws' beams start."""
    out = {}
    for where in ("upper", "lower"):
        p = source.shells()[f"claw_{where}"][..., :3].reshape(-1, 3)
        fore = p[p[:, 2] < 6.0]
        tip = p[int(p[:, 2].argmin())]
        out[where] = (float(tip[0] + (fore[:, 0].mean() - tip[0]) * 0.3), float(tip[1]), TIP_IN_M)
    return out


# --- the hall behind the opening -------------------------------------------------------------------------------------------------------
def _skin_x(y: np.ndarray, z: np.ndarray) -> np.ndarray:
    """How far to starboard the side lobe's inner skin lies at each place: on the face that looks to port there."""
    tris = source.shells()["lobe_side"][..., :3]
    tris = tris[normals(tris)[:, 0] < 0.0]
    a, u, v = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    area = u[:, 1] * v[:, 2] - u[:, 2] * v[:, 1]
    out = np.empty(len(y))
    for k, (py, pz) in enumerate(zip(y, z, strict=True)):
        ry, rz = py - a[:, 1], pz - a[:, 2]
        s, t = (ry * v[:, 2] - rz * v[:, 1]) / area, (u[:, 1] * rz - u[:, 2] * ry) / area
        on = int(np.minimum(np.minimum(s, t), 1.0 - s - t).argmax())  # the face the place lies in, or the nearest to it
        out[k] = a[on, 0] + s[on] * u[on, 0] + t[on] * v[on, 0]
    return out


HALL_RINGS, HALL_CORNERS, HALL_COVER_M = 9, 40, 0.8  # how finely the pocket is drawn, and how far outside it its cover lies
_HALL_S = np.arange(HALL_RINGS + 1) / HALL_RINGS


def _hall_half(axis: int) -> np.ndarray:
    """Half the pocket's height (0) or length (1) at each ring: wide behind the skin, drawn in toward the end and rounded off there."""
    close = np.sqrt(np.clip(1.0 - np.clip((_HALL_S - 0.72) / 0.28, 0.0, None) ** 2, 0.0, None))
    return (HALL_RIM_M[axis] + (HALL_END_M[axis] - HALL_RIM_M[axis]) * _HALL_S) * close


@functools.lru_cache(maxsize=1)
def _hall_rim() -> np.ndarray:
    """How far to starboard the pocket begins, corner by corner round it, and the first again: just inside the lobe's inner skin."""
    turn = 2.0 * math.pi * np.arange(HALL_CORNERS) / HALL_CORNERS
    rim = _skin_x(OPENING_Y + HALL_RIM_M[0] * np.sin(turn), OPENING_Z + HALL_RIM_M[1] * np.cos(turn)) - 0.05
    return np.append(rim, rim[0])


def _pocket(grown_m: float, outward: bool) -> np.ndarray:
    """The faces of the pocket from the lobe's inner skin to its round end by the inner body, all of it ``grown_m`` larger (and begun as
    much inside the lobe), looking in or out."""
    turn, rim = 2.0 * math.pi * np.arange(HALL_CORNERS) / HALL_CORNERS, _hall_rim()[:-1]
    rings = []
    for s, high, long in zip(_HALL_S, _hall_half(0), _hall_half(1), strict=True):
        grown = grown_m if s < 1.0 else 0.0
        rings.append(np.column_stack([rim + (HALL_END_X - rim) * s + grown_m * (1.0 - 2.0 * s), OPENING_Y + (high + grown) * np.sin(turn), OPENING_Z + (long + grown) * np.cos(turn)]))
    tris = []
    for a, b in zip(rings, rings[1:], strict=False):
        for i in range(HALL_CORNERS):
            j = (i + 1) % HALL_CORNERS
            tris += [[a[i], b[i], b[j]], [a[i], b[j], a[j]]]
    tris = np.array(tris)
    tris = tris[np.linalg.norm(normals(tris), axis=1) > 1e-6]
    middle = np.array([140.0, OPENING_Y, OPENING_Z])
    if (float((normals(tris) * (tris.mean(axis=1) - middle)).sum()) > 0.0) != outward:
        tris = tris[:, ::-1]
    return np.concatenate(skinned(tris, 60.0).corners(), axis=2)


@functools.lru_cache(maxsize=1)
def hall() -> np.ndarray:
    """The hall's faces with their corners' normals, looking inward."""
    return _pocket(0.0, False)


@functools.lru_cache(maxsize=1)
def hall_cover() -> np.ndarray:
    """The skin round the hall, looking outward: between the lobe and the inner body the hall would show from behind."""
    return _pocket(HALL_COVER_M, True)


def in_hall(points: np.ndarray) -> np.ndarray:
    """Which places lie in a hall, on its walls or in the room they close off, short of the lobes' skin; its cover lies outside."""
    p = np.asarray(points, dtype=float)
    x, up, aft = np.abs(p[:, 0]), p[:, 1] - OPENING_Y, p[:, 2] - OPENING_Z
    turn = np.mod(np.arctan2(up / HALL_RIM_M[0], aft / HALL_RIM_M[1]), 2.0 * math.pi)
    rim = np.interp(turn, 2.0 * math.pi * np.arange(HALL_CORNERS + 1) / HALL_CORNERS, _hall_rim())
    s = np.clip((x - rim) / (HALL_END_X - rim), 0.0, 1.0)
    margin = 0.3
    high, long = np.interp(s, _HALL_S, _hall_half(0)) + margin, np.interp(s, _HALL_S, _hall_half(1)) + margin
    return ((up / high) ** 2 + (aft / long) ** 2 < 1.0) & (x > HALL_END_X - margin) & (x < MOUTH_X)


def bay() -> tuple[cp.Hardpoint, ...]:
    """The starboard bay with its door, the opening in the skin, and the light in its hall."""
    out, mouth = (1.0, 0.0, 0.0), 2.0 * OPENING_R
    at = (MOUTH_X, OPENING_Y - mouth / 6.0, OPENING_Z)
    params = {"exit": at, "mouth_m": [mouth, mouth], "depth_m": BAY_DEPTH_M, "craft": FIGHTER, "capacity": FIGHTERS_A_SIDE, "berth_across_m": [0.0], "berth_run_m": [MOUTH_X - BERTH_X],
              "berth_height_m": [0.0], "berth_craft": [FIGHTER]}
    door = {"kind": "skin", "size_m": [mouth, mouth, 0.0], "roll_s": 3.0}
    light = {"role": "bay", "colour": [round(float(c), 4) for c in look.HALL_GLOW[0]], "range_m": 26.0, "energy": 0.6}
    return (cp.Hardpoint("bay_r", cp.BAY, at, out, UP, params), cp.Hardpoint("bay_r_door", cp.DOOR, (OPENING_X, OPENING_Y, OPENING_Z), out, UP, door),
            cp.Hardpoint("bay_r_light", cp.LIGHT, (158.0, OPENING_Y, OPENING_Z), out, UP, light))


# --- the modules -----------------------------------------------------------------------------------------------------------------------
def _split_hulls(name: str, tris: np.ndarray, cuts: tuple[float, ...], axis: int, at: float) -> list[col.Shape]:
    """``run_hulls`` for each side of a cut across, so that a hollow side stays hollow."""
    out = []
    for j, above in enumerate((False, True)):
        half = clipped(tris, axis, at, above)
        if len(half):
            out += run_hulls(f"{name}_{'ab'[j]}", half, cuts)
    return out


def modules(style: Style) -> tuple[cp.Module, ...]:
    """Every module in its section: the middle ones and the starboard ones, which the framework mirrors."""
    shells, teeth = drawn(), source.teeth()
    out: list[cp.Module] = []

    def add(name: str, section: str, soup: np.ndarray, role: np.ndarray, shapes: list[col.Shape], side: str = cp.CENTRE, points: tuple = (), covered: bool = True) -> None:
        mesh = _mesh(soup, role, style)
        if covered:
            made = cp.module(name, mesh, shapes, points, skin=cp.SKIN_NONE)
        else:  # shots pass through it
            made = cp.Module(Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), (), points, skin=cp.SKIN_NONE, covered=False)
        out.append(made.in_section(section).on_side(side))

    for where, sign in (("upper", 1.0), ("lower", -1.0)):
        claw = shells[f"claw_{where}"]
        paint = claw_roles(claw)
        kinds = {"leaf": "leaf", "knob": "knob", "frame": "lining", "root_block": "leaf"}
        mine = {k: t[(sign * t[..., 1]).mean(axis=1) > 0.0] for k, t in teeth.items()}
        for name, section, aft, cuts in ((f"claw_{where}_r", f"claw_{where}_r", False, CLAW_CUTS), (f"root_{where}_r", "waist", True, ROOT_CUTS)):
            parts = [(r, clipped(claw[paint == r], 2, ROOT_Z, aft)) for r in ("claw", "root", "lining") if (paint == r).any()]
            rows = [(kinds[k], t[(t[..., 2].mean(axis=1) > ROOT_Z - 5.0) == aft]) for k, t in mine.items()]
            parts += rows
            parts = [(r, p) for r, p in parts if len(p)]
            soup = np.concatenate([p for _, p in parts])
            if aft:
                shapes = _split_hulls(name, clipped(claw, 2, ROOT_Z, aft)[..., :3], cuts, 0, ROOT_CUT_X)
                shapes += run_hulls(f"{name}_teeth", np.concatenate([t for _, t in rows])[..., :3], (ROOT_Z - 10.0, ROOT_Z + 30.0, ROOT_Z + 100.0))
            else:
                shapes = run_hulls(name, soup[..., :3], cuts)
            points = () if aft else (emitter(f"{where}_r", tips()[where], MEETING_POINT),)
            add(name, section, soup, np.concatenate([roles(p, r) for r, p in parts]), shapes, cp.RIGHT, points)
        arm = shells[f"arm_{where}"]
        add(f"arm_{where}_r", "waist", arm, roles(arm, "skin"), run_hulls(f"arm_{where}_r", arm[..., :3], (0.0, 60.0, 120.0, 185.0), 0), cp.RIGHT)
        strut = shells[f"strut_{where}"]
        add(f"strut_{where}_r", "waist", strut, roles(strut, "skin"), run_hulls(f"strut_{where}_r", strut[..., :3], (850.0, 960.0)), cp.RIGHT)
        lobe, end = shells["lobe_top" if sign > 0 else "lobe_bottom"], "top" if sign > 0 else "bottom"
        add(f"lobe_{end}", "waist", lobe, roles(lobe, "skin"), _split_hulls(f"lobe_{end}", lobe[..., :3], (662.0, 760.0, 860.0, 980.0, 1100.0, 1190.0, 1243.0), 0, 0.0))
        pod = shells[f"pod_{where}"]
        role = np.where(_hollows(pod, (24.0, 24.0)), "mouth", "skin").astype(object)
        add(f"pod_{where}_r", "bulb", pod, role, run_hulls(f"pod_{where}_r", pod[..., :3], (1174.0, 1230.0, 1290.0, 1340.0)), cp.RIGHT)

    body = shells["body"]
    add("body", "fore", body, np.where(_hollows(body, (50.0, 30.0)), "mouth", "skin").astype(object), run_hulls("body", body[..., :3], (584.0, 660.0, 760.0, 860.0, 1000.0, 1196.0)),
        points=(main_beam(MEETING_POINT, WEAPON),))
    for name in ("inner_lobe_out_upper", "inner_lobe_out_lower", "inner_lobe_in_upper", "inner_lobe_in_lower"):
        add(f"{name}_r", "fore", shells[name], roles(shells[name], "skin"), run_hulls(f"{name}_r", shells[name][..., :3], (610.0, 690.0, 760.0)), cp.RIGHT)
    add("tendrils_r", "fore", shells["tendrils"], roles(shells["tendrils"], "skin"), [], cp.RIGHT, covered=False)

    side = shells["lobe_side"]
    whole = side[..., :3]
    shapes = run_hulls("lobe_side_r_fore", whole, (756.0, 840.0, 920.0, OPENING_Z - 14.0)) + run_hulls("lobe_side_r_aft", whole, (OPENING_Z + 14.0, 1090.0, 1148.0))
    beside = clipped(clipped(whole, 2, OPENING_Z - 14.0, True), 2, OPENING_Z + 14.0, False)
    shapes += run_hulls("lobe_side_r_mouth_a", beside, (-40.0, -12.5), 1) + run_hulls("lobe_side_r_mouth_b", beside, (12.5, 40.0), 1)
    add("lobe_side_r", "side_r", side, roles(side, "skin"), shapes, cp.RIGHT, bay())
    add("hall_r", "side_r", hall(), roles(hall(), "hall"), [], cp.RIGHT, covered=False)
    add("hall_cover_r", "side_r", hall_cover(), roles(hall_cover(), "skin"), [], cp.RIGHT, covered=False)
    pod = shells["side_pod"]
    add("side_pod_r", "side_r", pod, roles(pod, "skin"), run_hulls("side_pod_r", pod[..., :3], (1051.0, 1130.0, 1210.0, 1287.0)), cp.RIGHT)

    bulb = shells["bulb"]
    paint = np.where(_hollows(bulb, (75.0, 60.0), 1415.0), "drive", "skin").astype(object)
    drives = tuple(cp.Hardpoint(f"drive_{where}_r", cp.ENGINE, (SCOOP_AT[0], sign * SCOOP_AT[1], SCOOP_FLOOR_Z + 2.0), AHEAD, UP, {"share": 0.25, "radius_m": SCOOP_R})
                   for where, sign in (("upper", 1.0), ("lower", -1.0)))
    for name, aft, cuts in (("bulb", False, (1106.0, 1160.0, 1230.0, 1310.0, STERN_Z)), ("stern", True, (STERN_Z, 1450.0, 1490.0, 1530.0))):
        parts = [(r, clipped(bulb[paint == r], 2, STERN_Z, aft)) for r in ("skin", "drive")]
        parts = [(r, p) for r, p in parts if len(p)]
        soup = np.concatenate([p for _, p in parts])
        points = tuple(q for d in drives for q in (d, d.transformed(np.diag([-1.0, 1.0, 1.0])).renamed(d.name.replace("_r", "_l")))) if aft else ()
        add(name, name, soup, np.concatenate([roles(p, r) for r, p in parts]), run_hulls(name, soup[..., :3], cuts), points=points)

    pylon = shells["pylon"]
    add("pylon", "crest", pylon, roles(pylon, "skin"), run_hulls("pylon", pylon[..., :3], (1125.0, 1200.0, 1280.0, 1360.0, 1423.0)))
    top = np.concatenate([shells[k] for k in ("crest_upper", "crest_lower", "crest_collar")])
    add("crest", "crest", top, roles(top, "skin"), run_hulls("crest", top[..., :3], (1048.0, 1110.0, 1200.0, 1282.0)))
    add("crest_tendril_r", "crest", shells["crest_tendril"], roles(shells["crest_tendril"], "skin"), [], cp.RIGHT, covered=False)
    return tuple(out)


__all__ = ["BAY_DEPTH_M", "BERTH_X", "FIGHTER", "FIGHTERS_A_SIDE", "HALL_END_X", "MEETING_POINT", "MOUTH_X", "OPENING_R", "OPENING_REACH_M", "OPENING_X", "OPENING_Y", "OPENING_Z", "ROOT_Z", "SCOOP_AT",
           "SCOOP_FLOOR_Z", "STERN_Z", "WEAPON", "claw_roles", "drawn", "hall", "hall_cover", "in_hall", "modules", "smooth_groups", "tips"]

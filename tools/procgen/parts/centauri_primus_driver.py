"""The Centauri Primus's mass driver: what its source model carries under the bow (``parts/centauri_primus_data/shells.json``'s ``driver``
shells), as one damage section on a piece of its own, so the hull above it is the plain ship's.

Two things follow the show instead of the model: the drums are 90 m across, hung 10 m lower so they clear the hull's lower turret pads, and
the cradle's rear plates are twice as long. The model's rock is left out: the game puts one of its asteroids in the cradle.

Each drum's face carries eight lamp boxes, which light up one after another before a shot. ``geometry`` says where they are, where the rock
lies and the way it leaves.

Frame and numbers as ``parts/centauri_primus_hull.py``'s.
"""

from __future__ import annotations

import functools
from collections.abc import Callable

import numpy as np

from ..core import collision as col
from ..core import coplanar, stl_clean
from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import centauri_primus_hull as hull
from . import centauri_primus_source as source

SECTION, PIECE = "driver", "driver"
ROCK = 384
DRUMS, BOXES, HUB, HUB_PIN, FIN = (160,), (183, 184, 185, 186, 187, 188, 189, 190), (143,), (147,), (217,)
# What each port shell is painted and drawn with; a starboard one wears its twin's. Those across the middle stand for themselves.
ROLES = {
    "driver_drum": DRUMS, "driver_box": BOXES, "driver_tan": (307, 308, 309, 310), "driver_pale": (280, 315), "driver_pink": (201, 203, 207), "driver_red": FIN,
    "driver_rail": (199, 213, 218, *range(230, 236), 240, *range(245, 252)),
}
GROUPS = {
    "driver_drum": (*DRUMS, *BOXES), "driver_neck": (201, 203, 207), "driver_hanger": (143, 147, 161, 162, 163, 164, 165, 166, 167, 168, 171, 172),
    "driver_strut": (148, 149, 169, 170), "driver_rail": (213, *range(230, 236), 240, *range(245, 252)), "driver_cradle": (307, 308, 309, 310, 316, 317), "driver_rods": (199, 218, 294, 295, 311, 312),
}  # what is left goes with the housing
SIDED = ("driver_drum", "driver_neck", "driver_hanger", "driver_strut", "driver_rail")

AXIS_Y, AXIS_Z = -82.88, 673.85  # the model's drums' axis
DRUM_R, MODEL_DRUM_R, DOWN_M = 45.0, 33.86, 10.0
GROW = DRUM_R / MODEL_DRUM_R
DRUM_Y = AXIS_Y - DOWN_M
# A drum's outline, starboard: how far to the side and how far off its axis, from the middle of its inner face to the middle of its outer.
DRUM_LINE = ((68.85, 0.0), (68.85, DRUM_R), (108.72, DRUM_R), (108.72, 26.5 * GROW), (113.84, 24.5 * GROW), (123.48, 15.7 * GROW), (123.48, 11.0 * GROW), (120.5, 11.0 * GROW), (120.5, 0.0))
DRUM_SIDES = 64
PLATE_FORE_Z, PLATE_GROW = 508.4, 2.0  # the rear cradle plates grow aft from their fore edge
FIN_AFT_M = 9.0  # the plates behind the drums reach out as far from the bigger drum as from the model's
BOX_R, BOX_FACE_X = 28.1 * GROW, 113.84
LAMPS = 8
LAMP_FIRST_DEG = 22.0  # a drum's first lamp, from the bow upward; the rest follow evenly
LAMP_OFF_M = 0.6  # how far a lamp's light stands off its box
CRADLE = (0.0, -82.5, 592.0)  # the rock's middle at rest
ROCK_HALF_M = (41.0, 34.0, 39.0)  # half the room it fills between the plates and the housing's mouth
RAILS_FORE_Z = 272.0
MOUTH_FLOOR_Z = 684.6  # the bottom of the hollow in the housing's fore end
SMOOTH = ("driver_tan", "driver_rail", "rod")
RODS = (294, 295, 311, 312, 316, 317, 147, 297, 302)


@functools.lru_cache(maxsize=1)
def _shells() -> dict[int, tuple[np.ndarray, int]]:
    """Every shell of the driver but the rock, as the model has it, and the port shell it wears the paint of (itself for one across the middle)."""
    tris, labels = source.reference()
    entries = [e for e in source.table()["shells"] if e["name"] == "driver" and e["id"] != ROCK]
    boxes = np.array([e["box"] for e in entries])
    out = {}
    for k, e in enumerate(entries):
        like = e["id"]
        if boxes[k, 0] + boxes[k, 3] > 20.0:
            twin = boxes[k][[3, 1, 2, 0, 4, 5]] * [-1.0, 1.0, 1.0, -1.0, 1.0, 1.0]
            off = np.abs(boxes - twin).max(axis=1)
            if off.min() > 0.1:
                raise ValueError(f"shell {e['id']} has no twin to port")
            like = entries[int(off.argmin())]["id"]
        out[e["id"]] = (stl_clean.cleaned(tris[labels == e["id"]]), like)
    return out


def _lathe(side: float) -> np.ndarray:
    """A drum turned from :data:`DRUM_LINE`, (n, 3, 3)."""
    turn = 2.0 * np.pi * np.arange(DRUM_SIDES + 1) / DRUM_SIDES
    line = np.array(DRUM_LINE)
    ring = np.stack([np.broadcast_to(side * line[:, None, 0], (len(line), len(turn))), DRUM_Y + line[:, None, 1] * np.sin(turn), AXIS_Z - line[:, None, 1] * np.cos(turn)], axis=2)
    a, b, c, d = ring[:-1, :-1], ring[1:, :-1], ring[1:, 1:], ring[:-1, 1:]
    faces = np.concatenate([np.stack([a, b, c], axis=2).reshape(-1, 3, 3), np.stack([a, c, d], axis=2).reshape(-1, 3, 3)])
    n = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    faces = faces[np.sqrt((n * n).sum(axis=1)) > 1e-6]
    volume = float(np.einsum("ij,ij->", faces[:, 0] - faces[0, 0], np.cross(faces[:, 1] - faces[0, 0], faces[:, 2] - faces[0, 0])))
    return faces if volume > 0.0 else faces[:, ::-1]


def _placed(like: int, tris: np.ndarray) -> np.ndarray:
    """A shell as the show has it: the drums and what sits on them bigger and lower, the rear cradle plates longer."""
    p = tris.copy()
    if like in DRUMS:
        return _lathe(float(np.sign(p[..., 0].mean())))
    if like in BOXES:
        p[..., 1] = DRUM_Y + GROW * (p[..., 1] - AXIS_Y)
        p[..., 2] = AXIS_Z + GROW * (p[..., 2] - AXIS_Z)
    elif like in HUB_PIN:
        p[..., 1] -= DOWN_M
    elif like in HUB:
        p[..., 1] -= DOWN_M * (p[..., 1] < -60.0)  # its foot follows the drum, its head stays between the hangers
    elif like in (308, 310):
        p[..., 2] = PLATE_FORE_Z + PLATE_GROW * (p[..., 2] - PLATE_FORE_Z)
    elif like in FIN:
        p[..., 2] += FIN_AFT_M * (p[..., 2] > 710.0)
    return p


def role_of(like: int) -> str:
    return next((role for role, ids in ROLES.items() if like in ids), "driver_dark")


def key_of(like: int, x: float) -> str:
    name = next((g for g, ids in GROUPS.items() if like in ids), "driver_housing")
    return f"{name}_{'r' if x > 0.0 else 'l'}" if name in SIDED else name


@functools.lru_cache(maxsize=1)
def parts() -> dict[str, list[tuple[int, np.ndarray]]]:
    """Every module's shells as drawn, (n, 3, 6): each corner's place and its normal; no two shells' faces lie in one plane to flicker."""
    shells = _shells()
    pieces = coplanar.separate_pieces([_placed(like, tris) for tris, like in shells.values()])
    out: dict[str, list[tuple[int, np.ndarray]]] = {}
    for (_, like), p in zip(shells.values(), pieces, strict=True):
        round_part = like in RODS or like in DRUMS or role_of(like) in SMOOTH
        skin = source.skin_of("prong_rod" if round_part else "", p)
        out.setdefault(key_of(like, float(p[..., 0].mean())), []).append((like, skin))
    return out


def _roles(like: int, soup: np.ndarray) -> np.ndarray:
    role = np.full(len(soup), role_of(like), dtype=object)
    if like in DRUMS:
        n = np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
        r, _ = _polar(soup[..., :3].mean(axis=1))
        role[(np.abs(n[:, 0]) > 0.4 * np.sqrt((n * n).sum(axis=1))) | (r < 0.9 * DRUM_R)] = "driver_dark"
    return role


# --- collision ---------------------------------------------------------------------------------------------------------------------
def _cut(points: np.ndarray, axis: int, edges: tuple[float, ...]) -> list[np.ndarray]:
    """Triangles cut into slabs along an axis, each slab's corners."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    return [q.reshape(-1, 3) for a, b in zip(edges, edges[1:], strict=False) if len(q := clip_slab(points, axis, a, b))]


def _mouth(box: np.ndarray) -> list[np.ndarray]:
    """The housing's box in convex pieces: solid behind the hollow the rock rests in, and a wall on each side of the hollow."""
    solid = _cut(box, 2, (MOUTH_FLOOR_Z, 800.0))[0]
    rim = box.reshape(-1, 3)
    rim = np.concatenate([rim[rim[:, 2] < MOUTH_FLOOR_Z + 0.1], *_cut(box, 2, (MOUTH_FLOOR_Z - 0.1, MOUTH_FLOOR_Z))])
    return [solid, rim[rim[:, 0] > 65.2], rim[rim[:, 0] < -65.2], rim[rim[:, 1] > -57.5], rim[rim[:, 1] < -105.3]]


def _hulls(key: str) -> list[np.ndarray]:
    """The corners each of a module's collision hulls goes round; none for the thin rods, which shots pass."""
    own = {}
    for like, soup in parts()[key]:
        own.setdefault(like, []).append(soup[..., :3])
    all_of = lambda *ids: np.concatenate([s for i in ids for s in own[i]])  # noqa: E731
    name = key[:-2] if key[-2:] in ("_r", "_l") else key
    if name == "driver_drum":
        drum = all_of(*DRUMS)
        x = np.abs(drum[..., 0]).reshape(-1)
        flat = drum.reshape(-1, 3)
        return [flat[x < 108.8], np.concatenate([flat[x > 108.6][hypot(*(flat[x > 108.6][:, 1:] - (DRUM_Y, AXIS_Z)).T) < 40.0], all_of(*BOXES).reshape(-1, 3)])]
    if name == "driver_neck":
        return [all_of(i).reshape(-1, 3) for i in (201, 203, 207)]
    if name == "driver_hanger":
        return [all_of(*ids).reshape(-1, 3) for ids in ((171, 161, 163, 164, 165), (172, 162, 166, 167, 168), (143, 147))]
    if name == "driver_strut":
        return [all_of(i).reshape(-1, 3) for i in (148, 149, 169, 170)]
    if name == "driver_rail":
        return [all_of(213, 240, 251, 245, 246, 247, 248, 249, 250).reshape(-1, 3)]
    if name == "driver_rods":
        return []
    if name == "driver_cradle":
        cuts = (-60.0, -28.0, 0.0, 28.0, 60.0)
        return [q for i in (307, 308, 309, 310) for q in _cut(all_of(i), 0, cuts)] + [s.reshape(-1, 3) for i in (316, 317) for s in own[i]]
    return [*_mouth(all_of(280)), *(all_of(*ids).reshape(-1, 3) for ids in ((315,), (314, 322))), *(s.reshape(-1, 3) for i in (217, 297, 302) for s in own[i]),
            *(np.concatenate([s for i in rows for s in own[i]]).reshape(-1, 3) for rows in ((298, 299), (300, 301), (303, 304), (305, 306)))]


def modules(s: Style) -> list[cp.Module]:
    """The driver's modules, all in its one section."""
    out = []
    for key, shells in parts().items():
        soup, roles = np.concatenate([p for _, p in shells]), np.concatenate([_roles(like, p) for like, p in shells])
        out.append(hull.module_of(key, SECTION, soup, roles, s, (), cp.SKIN_FITTING, _hulls(key)))
    return out


# --- the paint ---------------------------------------------------------------------------------------------------------------------
def _hash(*keys: np.ndarray) -> np.ndarray:
    from .centauri_primus_marks import _hash as even  # noqa: PLC0415

    return even(*keys)


def _polar(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far points lie off the drums' axis, and their bearing round it, turns from the bow upward."""
    up, aft = p[:, 1] - DRUM_Y, p[:, 2] - AXIS_Z
    return hypot(up, aft), np.mod(np.arctan2(up, -aft) / (2.0 * np.pi), 1.0)


PLANK_M, PLANKS = 4.4, 26  # a drum's planks: how wide, and how many go round


def drum_planks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The planks round a drum, each a little darker than the next, and the line between two."""
    r, turn = _polar(p)
    across = np.abs(p[:, 0]) / PLANK_M
    row = np.floor(across)
    along = turn * PLANKS + 0.5 * np.mod(row, 2.0)
    line = np.minimum(across - row, row + 1.0 - across) * PLANK_M < 0.3
    shade = 0.45 * _hash(row, np.floor(along), np.full(len(p), 5))
    return np.where((np.abs(n[:, 0]) < 0.4) & (r > 0.95 * DRUM_R), np.maximum(shade, 0.55 * line), 0.0)


def between_boxes(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red plates on a drum's face, one between each two lamp boxes."""
    r, turn = _polar(p)
    off = np.abs(np.mod(turn - LAMP_FIRST_DEG / 360.0 + 0.5 / LAMPS, 1.0 / LAMPS) - 0.5 / LAMPS) * 360.0  # degrees from the nearest box
    return ((r > 17.0 * GROW) & (r < 25.3 * GROW) & (off > 13.0) & (np.abs(n[:, 0]) > 0.4)).astype(float)


def _box_at(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far points lie from the nearest lamp box's middle, toward the axis and round it, m."""
    r, turn = _polar(p)
    step = np.mod(turn - LAMP_FIRST_DEG / 360.0 + 0.5 / LAMPS, 1.0 / LAMPS) - 0.5 / LAMPS
    angle = 2.0 * np.pi * step
    return r * np.cos(angle) - BOX_R, r * np.sin(angle)


def lens(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dull glass of a lamp in the middle of its box's outer face."""
    a, b = _box_at(p)
    return np.clip(4.4 - hypot(a, b), 0.0, 1.0) * ((np.abs(n[:, 0]) > 0.7) & (np.abs(p[:, 0]) > BOX_FACE_X - 1.0))


def tan_planks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Darker boards along the cradle's plates."""
    row = np.floor(p[:, 0] / 5.2)
    return 0.42 * _hash(row, np.floor(p[:, 2] / 21.0 + 0.5 * np.mod(row, 2.0)), np.full(len(p), 7)) + 0.2 * (_hash(np.floor(p[:, 0] / 1.7), np.full(len(p), 2), np.full(len(p), 8)) > 0.7)


HATCH_AT, HATCH_R = (0.0, 541.0), 17.0


def tan_hatch(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The round hatch's dark rim on the lower rear plate."""
    r = hypot(p[:, 0] - HATCH_AT[0], p[:, 2] - HATCH_AT[1])
    return np.clip(1.6 - np.abs(r - HATCH_R), 0.0, 1.0) * ((p[:, 1] < -100.0) & (p[:, 2] > 505.0) & (n[:, 1] < 0.0))


def housing_gaps(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Dark gaps and grilles between the housing's pale plates."""
    a, b = (p[:, 0] + 200.0) / 14.0, (p[:, 2]) / 22.0
    row, cell = np.floor(a), np.floor(b)
    seam = np.minimum(np.minimum(a - row, row + 1.0 - a) * 14.0, np.minimum(b - cell, cell + 1.0 - b) * 22.0) < 0.5
    pick = _hash(row, cell, np.full(len(p), 9))
    grille = (pick > 0.80) & (np.mod(p[:, 2] / 3.2, 1.0) < 0.6)
    return np.maximum(np.maximum(0.7 * seam, 0.95 * grille), 0.30 * pick)


def neck_planks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    row = np.floor(p[:, 1] / 7.0)
    return 0.45 * _hash(row, np.floor(p[:, 2] / 26.0 + 0.3 * row), np.full(len(p), 11)) + 0.3 * (np.mod(p[:, 1] / 7.0, 1.0) < 0.07)


def _only(ids: tuple[int, ...], cover: Callable[[np.ndarray, np.ndarray], np.ndarray]) -> Callable[[np.ndarray, np.ndarray], np.ndarray]:
    """The cover kept to the boxes round some of the driver's middle shells."""
    boxes = [(s[..., :3].min(axis=(0, 1)) - 0.3, s[..., :3].max(axis=(0, 1)) + 0.3) for shells in parts().values() for like, s in shells if like in ids]

    def kept(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        inside = np.zeros(len(p), dtype=bool)
        for lo, hi in boxes:
            inside |= ((p >= lo) & (p <= hi)).all(axis=1)
        return cover(p, n) * inside

    return kept


def markings(shade: Vec3, red: Vec3, glass: Vec3) -> tuple[tuple[str, Marking], ...]:
    """What the driver's maps bake over its paint: ``shade`` between and on its plates, the ``red`` plates of the drums' faces, the lamps' glass."""
    out = []
    for side in ("r", "l"):
        drum, neck = f"driver_drum_{side}", f"driver_neck_{side}"
        out += [(drum, Marking.paint(drum, color, cover, placed=True)) for color, cover in ((shade, drum_planks), (red, between_boxes), (glass, lens))]
        out.append((neck, Marking.paint(neck, shade, neck_planks, placed=True)))
    out += [("driver_cradle", Marking.paint("driver_cradle", shade, _only(ROLES["driver_tan"], cover), placed=True)) for cover in (tan_planks, tan_hatch)]
    out.append(("driver_housing", Marking.paint("driver_housing", shade, _only(ROLES["driver_pale"], housing_gaps), placed=True)))
    return tuple(out)


# --- what the game reads -----------------------------------------------------------------------------------------------------------
def geometry(offset: np.ndarray) -> dict[str, object]:
    """The driver as the game drives it, in the body frame: both drums' lamps in the order they run, the cradle, and the rails' fore end.
    The drums are mirror images, and their first lamps light together."""
    place = lambda p: [round(float(v), 4) for v in np.asarray(p, dtype=float) - offset]  # noqa: E731
    lamps = []
    for drum, side in (("r", 1.0), ("l", -1.0)):
        for k in range(LAMPS):
            turn = np.radians(LAMP_FIRST_DEG - 360.0 / LAMPS * k)  # from the bow down, under and over, as the show's run
            at = (side * (BOX_FACE_X + LAMP_OFF_M), DRUM_Y + BOX_R * float(np.sin(turn)), AXIS_Z - BOX_R * float(np.cos(turn)))
            lamps.append({"name": f"lamp_{drum}_{k}", "drum": drum, "place": k, "position": place(at), "out": [side, 0.0, 0.0]})
    drums = [place((side * (BOX_FACE_X + 12.0), DRUM_Y, AXIS_Z)) for side in (1.0, -1.0)]
    return {"section": SECTION, "piece": PIECE, "lamps": lamps, "drums": drums, "cradle": place(CRADLE), "forward": [0.0, 0.0, -1.0], "rock_half_m": list(ROCK_HALF_M),
            "rails_fore": place((0.0, CRADLE[1], RAILS_FORE_Z))}  # fmt: skip


__all__ = ["CRADLE", "DRUM_R", "DRUM_Y", "LAMPS", "PIECE", "ROCK_HALF_M", "SECTION", "geometry", "markings", "modules", "parts"]

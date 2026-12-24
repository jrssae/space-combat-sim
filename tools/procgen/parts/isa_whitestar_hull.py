"""The White Star's hull as capital modules: its source model's faces (``parts/isa_whitestar_source.py``) with the bay cut into the tail
(``parts/isa_whitestar_bay.py``), sorted into damage sections, with collision hulls round each piece of the skin.

Frame: x to starboard, y up, z aft from the bow's tip; meters.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from typing import NamedTuple

import numpy as np

from ..styles import Style
from . import Part
from . import capital as cp
from . import isa_whitestar_bay as bay
from . import isa_whitestar_guns as guns
from . import isa_whitestar_source as source
from .capital_bays import Hall, hall_of, inside_halls
from .centauri_primus_hull import _hull, mesh_of

# Each module's section.
SECTION = {"bow": "bow", "jaw": "bow", "mouth": "bow", "canopy": "bridge", "spine": "core", "belly": "reactor", "tail": "bay", "hall": "bay", "wing_upper": "wing", "wing_lower": "wing", "pod": "pod",
           "fin": "fin", "gun_neutron": "bow", "gun_fusion": "pod", "drive": "reactor", "works": "bay", "door": "bay", "door_works": "bay", "door_inside": "bay"}  # fmt: skip
SIDED = ("wing_upper", "wing_lower", "pod", "fin", "gun_neutron", "gun_fusion")
SIDED_SECTIONS = ("wing", "pod", "fin")
MACHINES = ("mouth", "drive", "works", "door_works", "gun_neutron", "gun_fusion")
UNPAINTED = ("hall", "plain", "door_inside")  # the parts that take no coat of paint
PAINTED_AS = {"door": "tail"}  # the shut door wears the very coats of the skin round it
BLACK_CASING = 714  # the long plain box in the mouth: its flat end would catch the sun just behind the lip
PLAIN = ("wing_light", "nozzle_throat", "window", "lens", "bore")  # and what is taken out of the others for that: lights and black wells
WING_X, POD_X, BOW_Z, CORE_Z = 18.0, 50.0, 72.0, 134.0


class Engine(NamedTuple):
    """One nozzle: the middle of its mouth, the size of its plume, its share of the thrust, and its bell: the mouth's half width, the floor's
    share of that and how deep it lies. The bell is dark; the game draws the light in it."""

    name: str
    at: tuple[float, float, float]
    radius_m: float
    share: float
    half_m: float
    floor: float
    depth_m: float


ENGINES = (Engine("engine_r", (59.0, -10.36, 151.05), 2.2, 0.4, 1.98, 0.79, 3.4), Engine("engine_l", (-59.0, -10.36, 151.05), 2.2, 0.4, 1.98, 0.79, 3.4),
           Engine("engine_c", (0.0, -14.72, 138.6), 1.5, 0.2, 1.36, 0.66, 2.0))  # fmt: skip
SKIN_BEND = 0.08  # how fast the skin round the hall falls away, a meter
PANE_GAP_M = 0.3
DOCK_AT, DOCK_R = (0.0, -19.95, 116.0), 1.3  # the docking port, on the belly's middle line: the middle of its collar's face


class Region(NamedTuple):
    """One module's faces: its section, its part, its faces and what each is made of."""

    section: str
    part: str
    faces: np.ndarray
    roles: np.ndarray


def _key(part: str, side: float) -> str:
    return part + ("_r" if side > 0.0 else "_l") if part in SIDED else part


def _skin_part(shell: int, c: np.ndarray) -> np.ndarray:
    """The part each face of a shell of the skin belongs to, by where it lies."""
    x, y, z = np.abs(c[:, 0]), c[:, 1], c[:, 2]
    out = np.full(len(c), "spine", dtype=object)
    if shell in (7,):
        out[:] = "canopy"
    elif shell in (8, 22, 12, 19):
        out[:] = "fin"
    elif shell == 9:
        out[:] = "jaw"
    elif shell in (10, 15, 16):
        out[:] = "tail"
    elif shell == 5:
        out = np.where(x > WING_X, "wing_lower", np.where(z < CORE_Z, "belly", "tail")).astype(object)
    else:
        out = np.where(z < BOW_Z, "bow", np.where(x > WING_X, "wing_upper", "spine")).astype(object)
    out[(x > POD_X) & (z > 88.0) & (y < 0.0)] = "pod"
    return out


def _machine_part(c: np.ndarray) -> str:
    x, y, z = abs(float(c[0])), float(c[1]), float(c[2])
    if x > POD_X:
        return "pod"
    if z < 90.0 and y > -9.0:
        return "mouth"
    if y < -10.0 and z > 120.0:
        return "drive"
    return "belly" if z < CORE_Z else "tail"


ROLE = {source.GLASS: "lens", source.WINDOW: "window", source.LAMP: "wing_light", source.ENGINE: "nozzle_throat", "Mech_Metal": "hull_dark", "WS_Organic_Hull": "hull"}
SIDE_LAMPS = (3026, 3063)  # the canopy's two small lamps, slivers behind a pane: the pane is what is lit


@functools.lru_cache(maxsize=1)
def tail() -> bay.Cut:
    """The skin and the machinery with the bay cut in, and the door's plates."""
    soups = source.soups()
    skin = {k: v for k, v in soups.items() if k < source.FIRST[source.FITTINGS]}
    return bay.cut(skin, {k: v for k, v in soups.items() if k not in skin and k < source.FIRST[source.LIGHTS]})


def lamp_rows() -> list[np.ndarray]:
    """The wing lamps, each row of the model's panes drawn together into one strip without gaps."""
    panes = {k: s[..., :3].copy() for k, s in source.soups().items() if k >= source.FIRST[source.LIGHTS] and source.material_of(k) == source.LAMP and k not in SIDE_LAMPS}
    joined: dict[int, set[int]] = {k: {k} for k in panes}
    shared: dict[tuple[int, int], list[np.ndarray]] = {}
    keys = sorted(panes)
    for i, a in enumerate(keys):
        for b in keys[i + 1 :]:
            pa, pb = panes[a], panes[b]
            if (pa.min(axis=(0, 1)) > pb.max(axis=(0, 1)) + PANE_GAP_M).any() or (pb.min(axis=(0, 1)) > pa.max(axis=(0, 1)) + PANE_GAP_M).any():
                continue
            ca, cb = np.unique(pa.reshape(-1, 3), axis=0), np.unique(pb.reshape(-1, 3), axis=0)
            far = np.linalg.norm(ca[:, None] - cb[None], axis=2)
            near, back = far.argmin(axis=1), far.argmin(axis=0)
            pairs = [(ca[m], cb[near[m]]) for m in range(len(ca)) if far[m, near[m]] < PANE_GAP_M and back[near[m]] == m]
            if len(pairs) < 2:
                continue
            for va, vb in pairs:
                middle = 0.5 * (va + vb)
                for key, old in ((a, va), (b, vb)):
                    panes[key][(panes[key] == old).all(axis=2)] = middle
                    shared.setdefault((key, a + b - key), []).append(middle)
            group = joined[a] | joined[b]
            for k in group:
                joined[k] = group
    out = []
    for group in {tuple(sorted(g)) for g in joined.values()}:
        if 12.0 < abs(float(panes[group[0]][..., 0].mean())) < POD_X:  # the upper wing's long row, drawn anew
            continue
        rows = []
        for k in group:
            wall = np.zeros(len(panes[k]), dtype=bool)
            for (one, _), corners in shared.items():
                if one == k:  # a face with every corner on one neighbor is the wall between the two
                    wall |= (np.linalg.norm(panes[k][:, :, None] - np.array(corners), axis=3).min(axis=2) < 1e-3).all(axis=1)
            rows.append(panes[k][~wall])
        out.append(source.skin(np.concatenate(rows), LAMP_CREASE_DEG))
    row = bay._both(_swept(wing_row()))
    return [*out, *np.split(row, 2)]


def _stations(panes: list[np.ndarray]) -> np.ndarray:
    """The sections of a long row of panes, from its inner end out: at each joint of two panes the mean of both panes' ends, five points
    from the strip's upper edge to its lower."""
    ends = []
    for pane in sorted(panes, key=lambda p: abs(p[..., 0].mean())):
        points = np.unique(np.round(pane.reshape(-1, 3), 4), axis=0)
        way = np.linalg.svd(points - points.mean(axis=0))[2][0]
        order = points[np.argsort(points @ (way * np.sign(way[0] * points[:, 0].mean())))]
        ends.append([part[np.argsort(-part[:, 1])] for part in (order[:SECTION_POINTS], order[-SECTION_POINTS:])])
    return np.array([ends[0][0], *(0.5 * (a[1] + b[0]) for a, b in zip(ends[:-1], ends[1:], strict=True)), ends[-1][1]])


@functools.lru_cache(maxsize=1)
def wing_row() -> np.ndarray:
    """The sections of the light along the upper wing's trailing edge, starboard."""
    s = source.soups()
    row = [k for k in s if k >= source.FIRST[source.LIGHTS] and source.material_of(k) == source.LAMP and k not in SIDE_LAMPS and 12.0 < s[k][..., 0].mean() < POD_X]
    return _stations([s[k][..., :3] for k in row])


def wing_lips() -> np.ndarray:
    """The bed the upper wing's light lies in, both sides: the model's is open there, so the dark inside of the wing showed round the light."""
    lines = wing_row()
    a, b = lines[0] - lines[1], lines[-1] - lines[-2]
    lines = np.concatenate([[lines[0] + LIP_M * a / np.linalg.norm(a, axis=1)[:, None]], lines, [lines[-1] + LIP_M * b / np.linalg.norm(b, axis=1)[:, None]]])
    out = []
    for edge, inner in ((0, 1), (SECTION_POINTS - 1, SECTION_POINTS - 2)):
        way = lines[:, edge] - lines[:, inner]
        band = np.stack([lines[:, edge] + LIP_M * way / np.linalg.norm(way, axis=1)[:, None], lines[:, edge]], axis=1)
        out.append(_swept(band if edge == 0 else band[:, ::-1]))
    for k in (0, -2):
        out.append(_swept(lines[k : k + 2] if k == 0 else lines[-2:]))
    lips = np.concatenate(out)
    lips[..., :3] -= LIP_SUNK_M * lips[..., 3:]
    return bay._both(lips)


def light_lines() -> tuple[np.ndarray, ...]:
    """The middle lines of the lights along the wing opening's two rims, starboard."""
    strip = opening_strip()[..., :3]
    strip = strip[strip[..., 0].mean(axis=1) > 0.0].reshape(-1, 3)
    order = strip[np.argsort(strip[:, 0])]
    return wing_row()[:, SECTION_POINTS // 2], np.array([part.mean(axis=0) for part in np.array_split(order, 30)])


def _swept(lines: np.ndarray) -> np.ndarray:
    """The strip through sections in a row along the starboard wing, facing into the wing's opening."""
    a, b = lines[:-1], lines[1:]
    q00, q01, q10, q11 = a[:, :-1], a[:, 1:], b[:, :-1], b[:, 1:]
    tris = np.concatenate([np.stack([q00, q10, q11], axis=2).reshape(-1, 3, 3), np.stack([q00, q11, q01], axis=2).reshape(-1, 3, 3)])
    soup = source.skin(tris, LAMP_CREASE_DEG)
    into_the_opening = soup[:, 0, 3].mean() - soup[:, 0, 5].mean()  # to starboard and ahead
    return soup if into_the_opening > 0.0 else source.skin(tris[:, ::-1], LAMP_CREASE_DEG)


def side_lamps() -> np.ndarray:
    """The canopy's two small lamps: the model's own panes, which look ahead out of their notches."""
    m = source.model()
    panes = []
    for k in SIDE_LAMPS:
        at = m.tris[m.shell == k].mean(axis=(0, 1))
        near = (m.material == source.GLASS) & (np.linalg.norm(m.tris.mean(axis=1) - at, axis=1) < 0.8)
        panes.append(m.tris[near])
    return bay.turned_to(np.concatenate(panes), 2, -1.0)


def collar() -> np.ndarray:
    """The docking port: a low ring round a shut hatch, standing out of the belly."""
    x, y, z = DOCK_AT
    profile = ((0.0, 0.12), (0.72, 0.12), (0.8, 0.0), (1.0, 0.0), (1.12, 0.5))  # from the hatch's middle out: share of the radius, how far up into the skin
    turn = np.linspace(0.0, 2.0 * np.pi, 15)
    rings = np.array([[(x + r * DOCK_R * np.cos(a), y + up, z + r * DOCK_R * np.sin(a)) for a in turn] for r, up in profile])
    a, b = rings[:-1], rings[1:]
    tris = np.concatenate([np.stack([a[:, :-1], b[:, :-1], b[:, 1:]], axis=2).reshape(-1, 3, 3), np.stack([a[:, :-1], b[:, 1:], a[:, 1:]], axis=2).reshape(-1, 3, 3)])
    soup = source.skin(tris, 30.0)
    return bay._whole(soup if soup[:, 0, 4].mean() < 0.0 else source.skin(tris[:, ::-1], 30.0))


LAMP_CREASE_DEG = 50.0
SECTION_POINTS = 5
LIP_M, LIP_SUNK_M = 0.7, 0.04


def opening_strip() -> np.ndarray:
    """The light along the lower wing's trailing edge, the front rim of the wing opening, both sides: the model has none, the show has."""
    shell = source.soups()[5][..., :3]
    xs = np.linspace(*STRIP_X, 27)
    rows = []
    for x in xs:
        s = shell[..., 0] - x
        cut = shell[(s.min(axis=1) < 0.0) & (s.max(axis=1) > 0.0)]
        d = cut[..., 0] - x
        ends = []
        for a, b in ((0, 1), (1, 2), (2, 0)):
            on = d[:, a] * d[:, b] < 0.0
            t = (d[on, a] / (d[on, a] - d[on, b]))[:, None]
            ends.append((cut[on, a] + t * (cut[on, b] - cut[on, a]))[:, 1:])
        yz = np.concatenate(ends)
        yz = yz[(yz[:, 0] < -9.0) & (yz[:, 1] > 100.0) & (yz[:, 1] < 150.0)]
        rim = yz[yz[:, 1].argmax()]
        rows.append((x, rim[0], rim[1]))
    line = np.array(rows)
    for k in (1, 2):
        line[1:-1, k] = 0.25 * line[:-2, k] + 0.5 * line[1:-1, k] + 0.25 * line[2:, k]
    way = np.gradient(line, axis=0)
    out_ = np.column_stack([-way[:, 2], np.zeros(len(way)), way[:, 0]])
    out_ /= np.linalg.norm(out_, axis=1)[:, None]
    taper = np.clip(np.minimum(np.arange(len(xs)), np.arange(len(xs))[::-1]) / 2.0, 0.25, 1.0)[:, None]
    up = np.array([0.0, 0.34, 0.0]) * taper
    # Four edges: from the skin above, out over the rim, to the skin below.
    rings = [line + up - 0.25 * out_, line + 0.55 * up + 0.12 * out_, line - 0.55 * up + 0.12 * out_, line - up - 0.25 * out_]
    tris = []
    for a, b in zip(rings[:-1], rings[1:], strict=True):
        tris += [np.stack([a[:-1], b[:-1], b[1:]], axis=1), np.stack([a[:-1], b[1:], a[1:]], axis=1)]
    soup = bay.flat(np.concatenate(tris))
    inward = (soup[:, 0, 3:] * np.tile(out_[:-1], (6, 1))).sum(axis=1) < 0.0
    soup[inward] = bay.flat(soup[inward][:, ::-1, :3])
    return bay._both(soup)


STRIP_X = (11.5, 47.0)


def _clear_of_the_hall(soup: np.ndarray) -> np.ndarray:
    """The skin with no face's middle inside the hall's box: what lies in that box is drawn without the sun, and a skin face there is a black
    hole. Such a face is drawn longer, under its neighbors, until its middle lies outside."""
    hall = halls_of_bay()
    out = soup.copy()
    for k in np.flatnonzero(inside_halls(hall, soup[..., :3].mean(axis=1))):
        best = None
        for corner in range(3):
            tri = soup[k, :, :3]
            way = tri[corner] - 0.5 * (tri[corner - 1] + tri[corner - 2])
            for more in np.arange(0.1, 6.0, 0.1):
                far = tri[corner] + more * way
                # The skin bends away: the farther out, the deeper.
                far = far - SKIN_BEND * float(np.sum((more * way) ** 2)) * soup[k, corner, 3:]
                if not inside_halls(hall, (tri.sum(axis=0) - tri[corner] + far) / 3.0)[0]:
                    if best is None or more * np.linalg.norm(way) < best[0]:
                        best = (more * float(np.linalg.norm(way)), corner, far)
                    break
        if best is not None:
            out[k, best[1], :3] = best[2]
    return out


@functools.lru_cache(maxsize=1)
def halls_of_bay() -> list[Hall]:
    """The bay's hall as the build knows it."""
    return [hall_of(p) for p in points("hall") if p.kind == cp.BAY]


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, Region]:
    """Every module's faces."""
    found: dict[str, list[tuple[np.ndarray, np.ndarray]]] = {}

    def add(key: str, soup: np.ndarray, role: str) -> None:
        if len(soup):
            found.setdefault(key, []).append((soup, np.full(len(soup), role, dtype=object)))

    def add_light(soup: np.ndarray, role: str) -> None:
        c = soup[..., :3].mean(axis=(0, 1))
        part = "pod" if abs(c[0]) > POD_X else "wing_upper" if abs(c[0]) > 12.0 else "jaw" if c[2] < 20.0 else "belly" if c[2] < 90.0 else "drive"
        add(_key(part, float(c[0])), soup, role)

    cut = tail()
    for shell, soup in cut.shells.items():
        if not len(soup):
            continue
        c = soup[..., :3].mean(axis=1)
        if shell < source.FIRST[source.FITTINGS]:
            parts = _skin_part(shell, c)
            soup = _clear_of_the_hall(soup)
            for part in dict.fromkeys(parts):
                for side in (1.0, -1.0) if part in SIDED else (0.0,):
                    here = (parts == part) & ((np.sign(c[:, 0]) == side) if side else True)
                    add(_key(part, side), soup[here], "hull")
            continue
        middle = 0.5 * (soup[..., :3].min(axis=(0, 1)) + soup[..., :3].max(axis=(0, 1)))
        part = _machine_part(middle)
        role = "bore" if shell == BLACK_CASING else ROLE[source.material_of(shell)]
        if role == "hull_dark":  # bare metal takes none of the skin's coats
            part = {"belly": "drive", "tail": "works", "pod": "gun_fusion"}.get(part, part)
            role = "barrel" if part == "gun_fusion" else role
        add(_key(part, float(middle[0])), soup, role)
    for shell, soup in source.soups().items():
        if shell >= source.FIRST[source.LIGHTS] and source.material_of(shell) != source.LAMP:
            add_light(soup, ROLE[source.material_of(shell)])
    add("canopy", side_lamps(), "window")
    lips = wing_lips()
    for side in (1.0, -1.0):
        mine = lips[np.sign(lips[..., 0].mean(axis=1)) == side]
        parts = _skin_part(0, mine[..., :3].mean(axis=1))
        for part in ("spine", "wing_upper"):
            add(_key(part, side), mine[parts == part], "hull")
    for soup in lamp_rows():
        add_light(soup, "wing_light")
    strip = opening_strip()
    for side in (1.0, -1.0):
        add(_key("wing_lower", side), strip[np.sign(strip[..., 0].mean(axis=1)) == side], "wing_light")
    for name, b in guns.BARRELS.items():
        outside, bore = guns.barrel(b)
        for tris, role, crease in ((outside, "barrel", 40.0), (bore, "bore", 40.0)):
            soup = source.skin(tris, crease)
            twin = soup[:, ::-1].copy()
            twin[..., [0, 3]] *= -1.0
            part = "gun_neutron" if name.startswith("neutron") else "gun_fusion"
            add(_key(part, 1.0), soup, role)
            add(_key(part, -1.0), twin, role)
    add("drive", collar(), "hull_dark")
    add("canopy", bay.skirt(source.soups()[7]), "skirt")
    add("door", cut.shut, "door_skin")
    add("door_works", cut.shut_works, "door_works")
    add("door_inside", bay.door_inside(), "door_inside")
    for role, soup in bay.hall():
        add("hall", soup, role)
    out = {}
    for key, pieces in found.items():
        part, side = (key[:-2], key[-2:]) if key.endswith(("_r", "_l")) else (key, "")
        section = SECTION[part]
        section = section + side if section in SIDED_SECTIONS else section
        faces, roles = np.concatenate([p for p, _ in pieces]), np.concatenate([r for _, r in pieces])
        plain = np.isin(roles, PLAIN) & (part not in UNPAINTED)
        out[key] = Region(section, part, faces[~plain], roles[~plain])
        if plain.any():
            out[f"plain_{key}"] = Region(section, "plain", faces[plain], roles[plain])
    return out


# --- hardpoints -----------------------------------------------------------------------------------------------------------------------
CRAFT = "minbari_nial"
DOOR_S = 4.0  # how long the door's plates take to slide open or shut


def points(key: str) -> list[cp.Hardpoint]:
    """The guns, engines, lights and bay a module carries."""
    out = guns.points_on(key)
    for e in ENGINES:
        if {"engine_r": "pod_r", "engine_l": "pod_l", "engine_c": "drive"}[e.name] == key:
            out.append(cp.Hardpoint(e.name, cp.ENGINE, e.at, (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": e.share, "radius_m": e.radius_m, "throat": cp.throat(e.half_m, e.half_m, e.floor, e.depth_m)}))
    if key == "drive":
        out.append(cp.Hardpoint("belly_port", cp.DOCK, DOCK_AT, (0.0, -1.0, 0.0), (0.0, 0.0, -1.0), {"radius_m": DOCK_R}))
    if key == "hall":
        w, h = 2.0 * bay.HALL_X, bay.ROOF_Y - bay.FLOOR_Y
        params = {"exit": (0.0, 0.5 * (bay.ROOF_Y + bay.FLOOR_Y) - h / 6.0, bay.MOUTH_Z), "mouth_m": [w, h], "depth_m": bay.MOUTH_Z - bay.BACK_Z, "craft": CRAFT, "capacity": 2}
        out.append(cp.Hardpoint("bay", cp.BAY, (0.0, 0.5 * (bay.ROOF_Y + bay.FLOOR_Y) - h / 6.0, 0.5 * (bay.MOUTH_Z + bay.BACK_Z)), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), params))
        plates = {"size_m": [w, h, bay.THICK_M], "roll_s": DOOR_S}
        out.append(cp.Hardpoint("bay_door", cp.DOOR, (0.0, 0.5 * (bay.ROOF_Y + bay.FLOOR_Y), bay.MOUTH_Z), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), plates))
        out.append(cp.Hardpoint("bay_light", cp.LIGHT, (0.0, 5.5, 160.0), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), {"role": "bay", "colour": [0.62, 0.35, 1.0], "range_m": 26.0}))
    return out


# --- collision ------------------------------------------------------------------------------------------------------------------------
def _slabs(tris: np.ndarray, axis: int, planes: Sequence[float]) -> list[np.ndarray]:
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    edges = [-1.0e4, *planes, 1.0e4]
    return [cut for a, b in zip(edges[:-1], edges[1:], strict=True) if len(cut := clip_slab(tris, axis, a, b))]


def _split_at(tris: np.ndarray, axis: int, at: float) -> tuple[np.ndarray, np.ndarray]:
    """The faces past a plane, and those before it."""
    before, past = _slabs(tris, axis, (at,))
    return past, before


def _cells(tris: np.ndarray, cuts: Sequence[Sequence[float]], least: float = 0.8) -> list[np.ndarray]:
    parts = [tris]
    for axis, planes in enumerate(cuts):
        parts = [cut for p in parts for cut in _slabs(p, axis, planes)]
    return [p.reshape(-1, 3) for p in parts if np.sort(np.ptp(p.reshape(-1, 3), axis=0))[1] > least]


def _steps(lo: float, hi: float, about: float) -> list[float]:
    n = max(1, round((hi - lo) / about))
    return [lo + (hi - lo) * k / n for k in range(1, n)]


def hulls_of(region: Region) -> list[np.ndarray]:
    """The points each collision hull of a module goes round: the skin cut into short pieces, so that none bridges an opening."""
    skin = region.faces[region.roles == "hull"][..., :3]
    part = region.part
    if part in ("bow", "jaw"):
        return _cells(skin, ((), (), _steps(0.0, BOW_Z, 14.0)))
    if part == "spine":
        # Aft of the bay the tail forks, and under it the keels stand apart: no hull may reach across.
        fork, rest = _split_at(skin, 2, 190.0)
        high, low = _split_at(rest, 1, -5.5)
        return [*_cells(high, ((-9.0, 9.0), (), _steps(72.0, 190.0, 13.0))), *_cells(low, ((-9.0, 0.0, 9.0), (-11.0,), _steps(72.0, 190.0, 13.0))), *_cells(fork, ((-9.0, 0.0, 9.0), (), _steps(190.0, 228.0, 13.0)))]
    if part == "belly":
        return _cells(skin, ((-7.0, 7.0), (-9.0,), _steps(57.0, CORE_Z, 13.0)))
    if part == "tail":
        out = []
        for cell in _cells(skin, ((-12.0, -5.55, 5.55, 12.0), (-2.95, 4.6), [*_steps(CORE_Z, bay.MOUTH_Z, 10.0), bay.MOUTH_Z, 186.0, 198.0])):
            m = 0.5 * (cell.min(axis=0) + cell.max(axis=0))
            if not (abs(m[0]) < 5.5 and -2.9 < m[1] < 7.4 and m[2] > bay.BACK_Z):
                out.append(cell)
        wall = [(x, y, bay.BACK_Z - d) for x in (-5.0, 5.0) for y in (bay.FLOOR_Y, bay.ROOF_Y) for d in (0.0, 2.0)]
        return [*out, np.array(wall)]
    if part == "canopy":
        return _cells(skin, ((-20.0, -12.0, -5.0, 5.0, 12.0, 20.0), (10.0,), _steps(74.0, 180.0, 13.0)))
    if part in ("wing_upper", "wing_lower"):
        side = 1.0 if skin[..., 0].mean() > 0.0 else -1.0
        planes = sorted(side * v for v in (21.0, 24.5, 31.0, 38.0, 45.0))
        z = _steps(float(skin[..., 2].min()), float(skin[..., 2].max()), 14.0)
        return _cells(skin, (planes, (), z))
    if part == "pod":
        return _cells(skin, ((), (-10.4,), _steps(100.0, 192.0, 18.0)))
    if part == "fin":
        return _cells(skin, ((), _steps(-24.0, 24.0, 9.0), _steps(166.0, 268.0, 17.0)))
    if part.startswith("gun"):
        return [p for p in _cells(region.faces[..., :3], ((-58.8, -9.3, 9.3, 58.8), (-11.4, 13.0), ()))]
    return []


@functools.lru_cache(maxsize=1)
def _ways() -> np.ndarray:
    k = np.arange(200) + 0.5
    y, turn = 1.0 - 2.0 * k / len(k), np.pi * (1.0 + np.sqrt(5.0)) * k
    return np.column_stack([np.sqrt(1.0 - y * y) * np.cos(turn), y, np.sqrt(1.0 - y * y) * np.sin(turn)])


def _outermost(p: np.ndarray) -> np.ndarray:
    """The points a hull round all of them can touch, near enough."""
    size = np.maximum(np.ptp(p, axis=0), 0.5)
    return p[np.unique(((p / size) @ _ways().T).argmax(axis=0))]


def modules(s: Style, extra: Callable[[str], Sequence[cp.Hardpoint]] = lambda _key: ()) -> list[cp.Module]:
    """Every module in its place and section."""
    out = []
    for key, region in regions().items():
        mesh = mesh_of(region.faces, region.roles, s)
        shapes = tuple(h for k, p in enumerate(hulls_of(region)) if (h := _hull(f"{key}_{k}", _outermost(p))) is not None)
        skin = cp.SKIN_NONE if region.part in UNPAINTED else cp.SKIN_FITTING if region.part in MACHINES else cp.SKIN_HULL
        out.append(cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, (*points(key), *extra(key)), None, cp.LONE, 1.0, region.section, skin, bool(shapes)))
    return out


__all__ = ["CRAFT", "DOOR_S", "ENGINES", "MACHINES", "PAINTED_AS", "UNPAINTED", "Region", "hulls_of", "lamp_rows", "modules", "opening_strip", "points", "regions", "side_lamps", "tail"]

"""The Brakiri Falkosi's parts and paint (``assets/brakiri_falkosi.py`` puts them together).

The shape is the source model's own faces (``parts/brakiri_falkosi_source.py``), cut into the pieces the ship breaks up into: the nose with
the cabin and the fore booms, the stern body, the two upper wings and the lower one. The model's own dome, guns and back plates stand in
it. Added: small jets, since the model has none: a braking jet in a housing on each boom's collar, side jets on the collars and on
the bulges under the wing roots.

The paint is the Avioki's family as fields over the hull, points and normals in the authored frame (x to starboard, y up, z aft, m).
"""

from __future__ import annotations

import functools
import math
from collections.abc import Callable

import numpy as np

from ..core import stl_clean
from ..core.curved_refine import refined, turned
from ..core.geometry import Material, Mesh, lathe
from ..core.portable_math import hypot
from ..styles import Style
from . import Anchor, Collision, Part
from . import brakiri_falkosi_source as source
from .brakiri_avioki_hull import _mesh
from .brakiri_avioki_paint import MARK, MARK_HALF
from .frazi import retro_port

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]

NOSE_Z, WING_X, FIN_Y = 7.0, 1.9, -0.1  # the planes the hull is cut on: through the booms, at the wing roots, under the body
EYE = (0.0, 2.2, 2.4)
GUN = (0.724, 1.561, 0.153)  # the middle of a barrel's mouth
DOME = (0.0, 1.83, 14.98)  # the dome's point
FLOOR_Z = 13.41
SLIVER_M2 = 0.005
ROLE_OF_REGION = {"": "hull", "ledge": "hull", "pane": "canopy_glass", "slot": "hull_dark"}
RETRO_R, JET_R = 0.085, 0.055
RETRO_AT = (1.27, 2.33, 7.98)
HOUSING = (0.115, 0.72)  # a braking jet's housing: its radius and length
# The side jets on the starboard side: name, a place over the hull the jet stands under, and the way it blows.
_JETS = (
    ("fore_u", (0.79, 2.75, 8.35), (0.0, 1.0, 0.0)), ("fore_d", (0.79, 1.90, 8.35), (0.0, -1.0, 0.0)), ("fore_x", (1.26, 2.12, 8.35), (1.0, 0.0, 0.0)),
    ("aft_u", (1.05, 3.4, 11.3), (0.0, 1.0, 0.0)), ("aft_d", (1.0, 0.8, 11.6), (0.0, -1.0, 0.0)), ("aft_x", (1.49, 1.3, 11.3), (1.0, 0.0, 0.0)),
)  # fmt: skip


@functools.lru_cache(maxsize=1)
def jets() -> tuple[tuple[str, tuple[float, float, float], tuple[float, float, float]], ...]:
    """The side jets, each set on the hull's skin: name, place and the way it blows."""
    tris = source.half()
    out = []
    for name, over, way in _JETS:
        axis = int(np.argmax(np.abs(way)))
        sign, (u, v) = way[axis], [k for k in range(3) if k != axis]
        a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
        det = e1[:, u] * e2[:, v] - e1[:, v] * e2[:, u]
        ok = np.abs(det) > 1e-9
        du, dv = over[u] - a[ok][:, u], over[v] - a[ok][:, v]
        s, t = (du * e2[ok][:, v] - dv * e2[ok][:, u]) / det[ok], (dv * e1[ok][:, u] - du * e1[ok][:, v]) / det[ok]
        on = (s >= -1e-6) & (t >= -1e-6) & (s + t <= 1.0 + 1e-6)
        height = a[ok][on][:, axis] + s[on] * e1[ok][on][:, axis] + t[on] * e2[ok][on][:, axis]
        place = list(over)
        place[axis] = float(height[np.argmin(np.abs(height - over[axis]))]) + 0.02 * sign
        out.append((name, tuple(place), way))
    return tuple(out)


# --- geometry -----------------------------------------------------------------------------------------------------------------------
def _cut(soup: np.ndarray, names: np.ndarray, axis: int, at: float, above: bool) -> tuple[np.ndarray, np.ndarray]:
    """The faces on one side of a plane, each with its region."""
    pieces = [(name, source.clipped(soup[names == name], axis, at, above)) for name in sorted(set(names)) if (names == name).any()]
    return np.concatenate([p for _, p in pieces]), np.concatenate([np.full(len(p), name, dtype=object) for name, p in pieces])


@functools.lru_cache(maxsize=1)
def pieces() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The hull's starboard half cut into its pieces: the faces of each and their regions."""
    whole = source.hull()
    nose, aft = _cut(*whole, 2, NOSE_Z, False), _cut(*whole, 2, NOSE_Z, True)
    wing, body = _cut(*aft, 0, WING_X, True), _cut(*aft, 0, WING_X, False)
    fin, body = _cut(*body, 1, FIN_Y, False), _cut(*body, 1, FIN_Y, True)
    return {"nose": nose, "wing": wing, "fin": fin, "body": body}


def _both(soup: np.ndarray) -> np.ndarray:
    return np.concatenate([soup, source.mirrored(soup)])


def _hard(tris: np.ndarray, crease_deg: float = 38.0) -> np.ndarray:
    """A small shell as drawn: its own faces, smooth across edges softer than the crease."""
    return np.concatenate(refined(tris, 1.0, 180.0, 0, crease_deg=crease_deg).corners(), axis=2)


def _capped(tris: np.ndarray, z: float) -> np.ndarray:
    """A round shell open at ``z``, closed there by a flat end facing aft."""
    rim = tris.reshape(-1, 3)
    rim = np.unique(np.round(rim[np.abs(rim[:, 2] - z) < 2e-3], 5), axis=0)
    middle = rim.mean(axis=0)
    rim = rim[np.argsort(np.arctan2(rim[:, 1] - middle[1], rim[:, 0] - middle[0]))]
    ends = [np.stack([middle, a, b]) for a, b in zip(rim, np.roll(rim, -1, axis=0), strict=True)]
    return np.concatenate([tris, np.stack(ends)])


def _part(name: str, soup: np.ndarray, role: str | np.ndarray, style: Style, shapes: list[Collision] | None = None) -> Part:
    """One part; the faces its light (``GLOWS``) falls on take the drive's twin of their coat."""
    roles = np.full(len(soup), role, dtype=object) if isinstance(role, str) else role.copy()
    if name in GLOWS:
        spots = np.array([(i, j, 6 - i - j) for i in range(7) for j in range(7 - i)]) / 6.0  # all over a face, as the bake sees it
        points = np.einsum("sk,fkc->fsc", spots, soup[..., :3])
        normals = np.repeat(source.face_normals(soup[..., :3])[:, None], points.shape[1], axis=1)
        lit = GLOWS[name](points.reshape(-1, 3), normals.reshape(-1, 3)).reshape(len(soup), -1).max(axis=1) > 0.0
        corners = np.round(soup[..., :3] * 1e4).astype(np.int64)
        ids = np.unique(corners.reshape(-1, 3), axis=0, return_inverse=True)[1].reshape(-1, 3)
        sides = soup[:, 1:, :3] - soup[:, :1, :3]
        small = np.linalg.norm(np.cross(sides[:, 0], sides[:, 1]), axis=1) < 2.0 * SLIVER_M2
        lit |= small & np.isin(ids, ids[lit]).any(axis=1)  # a sliver beside them lies within the light's soft edge
        roles[lit] = np.array([f"drive_{r}" for r in roles[lit]], dtype=object)
    return Part(name, _mesh(soup, roles, style), {}, shapes or [])


def _box(name: str, soup: np.ndarray) -> Collision:
    p = soup[..., :3].reshape(-1, 3)
    lo, hi = p.min(axis=0), p.max(axis=0)
    return Collision("box", 0.5 * (lo + hi), size=np.maximum(hi - lo, 0.1), name=name)


def _slices(soup: np.ndarray, axis: int, cuts: tuple[float, ...], name: str) -> list[Collision]:
    """Boxes round the faces between each two cuts, so the row of them follows a leaning part."""
    out = []
    for k, (lo, hi) in enumerate(zip(cuts, cuts[1:], strict=False)):
        own = source.clipped(source.clipped(soup, axis, lo, True), axis, hi, False)
        if len(own):
            out.append(_box(f"{name}{k}", own))
    return out


def _nose_shapes(nose: np.ndarray) -> list[Collision]:
    """The cabin in three boxes and the fore booms in one each."""
    whole = _both(nose)
    out = _slices(whole, 2, (0.0, 1.2, 2.6, 4.6), "cabin")
    aft = source.clipped(nose, 2, 4.6, True)
    upper, lower = source.clipped(aft, 1, 1.75, True), source.clipped(aft, 1, 1.75, False)
    return [*out, _box("boom_r", upper), _box("boom_l", source.mirrored(upper)), _box("boom_low", _both(lower))]


def _body_shapes(body: np.ndarray) -> list[Collision]:
    fore, aft = source.clipped(body, 2, 10.3, False), source.clipped(body, 2, 10.3, True)
    upper, lower = source.clipped(fore, 1, 1.75, True), source.clipped(fore, 1, 1.75, False)
    return [_box("boom_r", upper), _box("boom_l", source.mirrored(upper)), _box("boom_low", _both(lower)),
            *_slices(_both(aft), 1, (-0.1, 1.0, 2.6, 3.8), "body")]


def _along(part: Part, way: tuple[float, float, float], at: tuple[float, float, float]) -> Part:
    """A part that blows ahead (-z) turned to blow ``way`` and moved to ``at``."""
    z = -np.asarray(way, dtype=float)
    x = np.array([1.0, 0.0, 0.0]) if abs(z[0]) < 0.9 else np.array([0.0, 1.0, 0.0])
    y = np.cross(z, x)
    return part.transformed(np.column_stack([np.cross(y, z), y, z]), at)


def _jets(style: Style) -> Part:
    """The starboard jets: the braking jet with its housing on the collar, and the small side jets."""
    x, y, z = RETRO_AT
    r, length = HOUSING
    outline = [(0.02, 0.0), (0.02, 0.92 * r), (0.05, r), (0.55 * length, r), (0.8 * length, 0.75 * r), (0.96 * length, 0.3 * r), (length, 0.0)]
    housing = lathe(outline, 20, [style.material("hull_dark")] * (len(outline) - 1), creases={1}).translated((x, y, z))
    meshes = [housing, retro_port(RETRO_R, style).translated((x, y, z - 0.03)).mesh]
    meshes += [_along(retro_port(JET_R, style), way, at).mesh for _, at, way in jets()]
    whole = Mesh.concatenate(meshes)
    role_of = {style.material(role).name: role for role in ("hull_dark", "nozzle", "nozzle_throat")}
    names = np.array([role_of[m.name] for m in whole.materials], dtype=object)[whole.face_material]
    order = [(role, whole.vertices[whole.faces[names == role]]) for role in sorted(set(names))]
    soup = np.concatenate([_hard(tris) for _, tris in order])
    roles = np.concatenate([np.full(len(tris), role, dtype=object) for role, tris in order])
    return Part("jets", _mesh(soup, roles, style), {"retro": Anchor((x, y, z - 0.03), (0.0, 0.0, -1.0))})


def _gun(style: Style) -> Part:
    """The starboard gun: its bored barrel, the ring and the breech, and the plates above and below."""
    axis = GUN[:2]
    barrel, ring, breech = (turned(source.shell(name), axis, 16.0, 2) for name in ("barrel", "ring", "breech"))
    soups = [("barrel", _hard(_capped(barrel, 0.728))), ("steel", _hard(ring)), ("barrel", _hard(_capped(breech, 1.147))), ("hull_dark", _hard(source.shell("plate")))]
    roles = np.concatenate([np.full(len(s), role, dtype=object) for role, s in soups])
    floor = np.concatenate([s for _, s in soups])[..., :3]
    roles[(np.abs(floor[..., 2] - 0.387).max(axis=1) < 0.02)] = "bore"
    return _part("gun", np.concatenate([s for _, s in soups]), roles, style)


def _under_roof(tris: np.ndarray) -> np.ndarray:
    """Which of the body's faces are the floor under the opening's roof. As a part of its own it unwraps by itself: in one chart with
    the body it would land on the roof over it and lend it its dark paint."""
    middle, normal = tris[..., :3].mean(axis=1), source.face_normals(tris[..., :3])
    return (middle[:, 2] > 10.9) & (middle[:, 2] < 11.62) & (np.abs(middle[:, 0]) < 0.72) & (middle[:, 1] < 3.1) & (middle[:, 1] > 2.6) & (normal[:, 1] > 0.6)


def middle_parts(style: Style) -> list[Part]:
    """The parts on the center plane."""
    cut = pieces()
    nose, regions = cut["nose"]
    shell = _both(nose[regions != "pane"])
    pane = _both(nose[regions == "pane"])
    body, places = cut["body"]
    roles = np.array([ROLE_OF_REGION[r] for r in places], dtype=object)
    plates = _hard(np.concatenate([source.shell("stern_floor"), source.shell("opening_back")]))
    fin = _both(cut["fin"][0])
    whole = np.concatenate([_both(body), plates])
    paints = np.concatenate([roles, roles, np.full(len(plates), "hull_dark", dtype=object)])
    floor = _under_roof(whole)
    out = [
        _part("nose", shell, "hull", style, _nose_shapes(nose)),
        _part("canopy", pane, "canopy_glass", style),
        _part("body", whole[~floor], paints[~floor], style, _body_shapes(body)),
        _part("floor", whole[floor], paints[floor], style),
        _part("fin", fin, "hull", style, _slices(fin, 1, (-4.4, -3.0, -1.5, -0.1), "fin")),
        _part("dome", source.dome(), "steel", style),
    ]
    out[0] = Part("nose", out[0].mesh, {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}, out[0].collision)
    out[-1] = Part("dome", out[-1].mesh, {"main": Anchor(DOME, (0.0, 0.0, 1.0))}, [_box("dome", source.dome())])
    return out


def side_parts(style: Style) -> list[Part]:
    """The starboard parts; their port twins are mirrored from them."""
    wing = pieces()["wing"][0]
    gun = _gun(style)
    return [_part("wing", wing, "hull", style, _slices(wing, 0, (1.9, 2.9, 3.9, 5.0, 6.05), "span")),
            Part("gun", gun.mesh, {"muzzle": Anchor(GUN, (0.0, 0.0, -1.0))}), _jets(style)]


# --- paint --------------------------------------------------------------------------------------------------------------------------
SOFT_M = 0.012
WING_BANDS = ((4.62, 5.72),)  # along the wing, by the distance from the center plane
WING_STRIPE = ((4.28, 4.42),)
FIN_BANDS = ((-4.02, -3.34), (-3.12, -2.98))
BADGE_AT, BADGE_R = (11.42, 5.17), 0.40  # z, and the distance out along x
GROOVE_Y = (1.455, 1.665)  # the groove round the nose that the guns lie in
COLLARS = ((7.93, 8.80), (5.24, 5.78))


def _soft(inside_m: np.ndarray, soft_m: float = SOFT_M) -> np.ndarray:
    return np.clip(0.5 + inside_m / (2.0 * soft_m), 0.0, 1.0)


def _between(v: np.ndarray, lo: float, hi: float, soft_m: float = SOFT_M) -> np.ndarray:
    return _soft(np.minimum(v - lo, hi - v), soft_m)


def wing_bands(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The yellow on an upper wing: a wide band near the tip and a thin stripe inboard of it."""
    return np.max([_between(np.abs(p[:, 0]), lo, hi) for lo, hi in WING_BANDS + WING_STRIPE], axis=0)


def fin_bands(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The yellow on the lower wing."""
    return np.max([_between(p[:, 1], lo, hi) for lo, hi in FIN_BANDS], axis=0)


def badge(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Our own drawing of the Brakiri mark, the Avioki's: a dark disc with a square loop left out of it, on both faces of
    both wings, the same way round for whoever looks at it."""
    seen = np.sign(p[:, 0]) * np.sign(n[:, 1])
    at = np.column_stack([-seen * (BADGE_AT[0] - p[:, 2]) / BADGE_R, (np.abs(p[:, 0]) - BADGE_AT[1]) / (0.93 * BADGE_R)])
    away = np.full(len(at), np.inf)
    for start, end in zip(MARK[:-1], MARK[1:], strict=True):
        a, way = np.asarray(start), np.asarray(end) - np.asarray(start)
        t = np.clip(((at - a) @ way) / (way @ way), 0.0, 1.0)
        off = at - a - t[:, None] * way
        away = np.minimum(away, hypot(off[:, 0], off[:, 1]))
    return _soft(BADGE_R * (1.0 - hypot(at[:, 0], at[:, 1]))) * (1.0 - _soft(BADGE_R * (MARK_HALF - away))) * (np.abs(n[:, 1]) > 0.5)


def groove(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark groove round the nose and back along the cheeks, where the guns lie."""
    wide = np.interp(p[:, 2], (0.0, 3.2, 4.3), (1.0, 1.0, 1.9))
    middle, half = 0.5 * sum(GROOVE_Y), 0.5 * (GROOVE_Y[1] - GROOVE_Y[0])
    middle = middle + np.interp(p[:, 2], (3.2, 4.3), (0.0, 0.10))
    return _soft(half * wide - np.abs(p[:, 1] - middle), 0.02) * _soft(4.32 - p[:, 2], 0.03)


def second(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The second, darker olive: the chin under the groove, the undersides of the booms and bulges, and the wings' trailing edges."""
    chin = _soft(GROOVE_Y[0] - p[:, 1], 0.03) * _soft(5.2 - p[:, 2], 0.05)
    hump = _between(np.abs(p[:, 0]), 0.0, 0.42, 0.03) * _soft(p[:, 2] - 11.9, 0.05) * _soft(p[:, 1] - 2.7, 0.05)
    return np.maximum(0.75 * chin, 0.8 * hump)


def collars(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Dark metal on the booms' collars."""
    upper = _between(p[:, 2], *COLLARS[0]) * (p[:, 1] > 1.75)
    lower = _between(p[:, 2], *COLLARS[1]) * (p[:, 1] < 1.75)
    return np.maximum(upper, lower)


def collar_rings(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A thin yellow ring round each upper collar's aft end."""
    return _between(p[:, 2], 8.60, 8.68, 0.008) * (p[:, 1] > 1.75)


def _within(p: np.ndarray, n: np.ndarray, middle: tuple[float, float]) -> np.ndarray:
    """How squarely a wall faces the line along z through ``middle``: 1 on the inside of a hole round it."""
    dx, dy = middle[0] - p[:, 0], middle[1] - p[:, 1]
    r = np.maximum(hypot(dx, dy), 1e-6)
    return np.clip((n[:, 0] * dx + n[:, 1] * dy) / r / 0.4, 0.0, 1.0)


def throats(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark insides of the stern's opening round the dome and of the one over the booms."""
    stern = _soft(p[:, 2] - 13.25) * np.maximum(_within(p, n, (0.0, 1.78)), np.clip((n[:, 2] - 0.8) / 0.1, 0.0, 1.0) * (p[:, 2] < 13.5)) * (np.abs(p[:, 0]) < 0.86)
    fore = _between(p[:, 2], 11.05, 11.95) * _within(p, n, (0.0, 3.2)) * (np.abs(p[:, 0]) < 0.72) * (p[:, 1] > 2.85) * (p[:, 1] < 3.6)
    return np.maximum(stern * (1.0 - 0.35 * smooth(p[:, 2], 13.9, 14.6)), fore)


def smooth(x: np.ndarray, low: float, high: float) -> np.ndarray:
    t = np.clip((x - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def drive_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The drive's soft light at rest: on the floor round the dome's foot, fading out over the opening's walls."""
    r = hypot(p[:, 0] - DOME[0], p[:, 1] - DOME[1])
    floor = (np.abs(p[:, 2] - FLOOR_Z) < 0.02) * (n[:, 2] > 0.95) * (np.abs(p[:, 0]) < 0.86) * (0.35 + 0.65 * smooth(r, 0.95, 0.42))
    walls = 0.6 * smooth(p[:, 2], 14.35, 13.35) * _within(p, n, (DOME[0], DOME[1])) * (np.abs(p[:, 0]) < 0.86) * (p[:, 2] > 13.3)
    return np.maximum(floor, walls)


def dome_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The light the floor throws on the dome's foot."""
    return 0.5 * smooth(p[:, 2], 14.2, 13.45)


# Each part's coats in the order they are laid: a paint role and its cover; then the lights.
COATS: dict[str, tuple[tuple[str, Cover], ...]] = {
    "nose": (("second", second), ("steel", collars), ("dark", groove)),
    "body": (("second", second), ("steel", collars), ("yellow", collar_rings), ("dark", throats)),
    "floor": (("dark", throats),),
    "wing": (("yellow", wing_bands), ("emblem", badge)),
    "fin": (("yellow", fin_bands),),
}
GLOWS: dict[str, Cover] = {"body": drive_glow, "dome": dome_glow}


__all__ = ["COATS", "DOME", "EYE", "GLOWS", "GUN", "RETRO_AT", "Cover", "jets", "middle_parts", "pieces", "side_parts"]

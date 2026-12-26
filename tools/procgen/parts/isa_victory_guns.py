"""The Victory's guns (docs/assets-capital/ships/isa_victory.md, "Guns"), each on a place its source model shows:

* four green beams locked ahead, in the forward pod's side slits (G2, G3) and under its middle barrel (G4, G5);
* four beams of the same weapon looking straight back, from the ringed ports in the stern plate (R1 to R4);
* the big gun: a beam locked ahead from the forward pod's middle barrel (G1), and three arcs from the wing-tip pods' noses that meet ahead
  of the bow on its line. The arcs' places are seats; the game draws them (`src/capital/main_gun.gd`);
* 15 turrets on the ten blisters and five wing domes that look outward. Each is the model maker's own gun on its folding arm: a thick middle
  barrel, a beam, between two thin ones, which are interceptors. It lies folded on the hull and rises to fight.

The turret is a model of its own (:func:`rig`), one for all 15. Its frame: x to its right, y off the hull, z behind it, the origin on the
hull's skin under the middle of its foot. The foot turns; from it the short links go back to a knee, the long ones from there up and
forward to the pin the gun tilts on.
"""

from __future__ import annotations

import functools
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core import crossing, open_skin, shell_close, stl_clean
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from ..core.geometry import Mesh, rotation_x
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import grid_turret_kit as kit
from . import isa_victory_source as source
from .centauri_primus_marks import _hit

Vec3 = tuple[float, float, float]
AHEAD, ASTERN, UP = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)
BEAM_WEAPON, TURRET_WEAPON, TURRET_BEAM, BIG_GUN = "isa_fusion_beam", "isa_interceptor", "isa_turret_beam", "isa_main_gun"


# --- the fixed beams --------------------------------------------------------------------------------------------------------------------
class Beam(NamedTuple):
    """One fixed beam: its name, the module it stands on, its muzzle's middle, the way it looks and its bore, m."""

    name: str
    module: str
    at: Vec3
    ahead: bool
    bore_m: float


_BEAMS = (
    Beam("beam_slit_r", "bow", (51.4, -257.8, 230.6), True, 10.0),
    Beam("beam_low_r", "bow", (17.5, -280.7, 254.6), True, 10.0),
    Beam("beam_stern_high_r", "stern", (34.5, -191.5, 2597.9), False, 6.0),
    Beam("beam_stern_low_r", "stern", (38.7, -206.0, 2597.9), False, 6.0),
)
BEAMS = tuple(b for beam in _BEAMS for b in (beam, beam._replace(name=cp.left_name(beam.name), at=(-beam.at[0], *beam.at[1:]))))
# The rear beams swing this far to every side; the pairs rest a little apart, so that neither swings into the hull round it.
REAR_ARC_DEG, REAR_PITCH_DEG = 10.0, {"beam_stern_high": -4.0, "beam_stern_low": 2.0}
# The big gun: where its arcs leave the pods' noses, where they meet, and the barrel whose line the shot runs on.
BIG_GUN_NOSES = {"pod_top": (0.0, 672.0, 1693.0), "pod_r": (724.0, -613.0, 1563.0), "pod_l": (-724.0, -613.0, 1563.0)}
BIG_GUN_BARREL, BIG_GUN_MEET = (0.0, -251.0, 72.0), (0.0, -251.0, -150.0)


def _beam_points(b: Beam) -> list[cp.Hardpoint]:
    pitch = np.radians(REAR_PITCH_DEG.get(b.name[:-2], 0.0))
    rise, run = round(float(np.sin(pitch)), 6), round(float(np.cos(pitch)), 6)
    way, up = (AHEAD, UP) if b.ahead else ((0.0, rise, run), (0.0, run, -rise))
    point = cp.Hardpoint(b.name, cp.BEAM, b.at, way, up, {"weapon": BEAM_WEAPON, "aperture_m": b.bore_m, "arc_deg": 0.0 if b.ahead else REAR_ARC_DEG,
                                                             "turns": "ahead" if b.ahead else "astern"})  # fmt: skip
    return [crossing.locked_ahead(point) if b.ahead else point, cp.Hardpoint(f"seat_{b.name}", cp.SEAT, b.at, way, up)]


# --- the turret -------------------------------------------------------------------------------------------------------------------------
RIG, RIG_VERSION = "isa_victory_turret", 1
SCALE = 0.40  # of the files' size: the largest at which the foot beds on all fifteen places
FILES = {"gun": "ISA_Victory_High_poly_gun.stl", "plate": "ISA_Victory_High_poly_gun_mount.stl", "long": "ISA_Victory_High_poly_gun_mount_pt2.stl",
         "short": "ISA_Victory_High_poly_gun_mount_pt3.stl", "foot": "ISA_Victory_High_poly_gun_mount_pt4.stl"}  # fmt: skip
KEEP = {"gun": 4600, "plate": 420, "long": 620, "short": 520, "foot": 420}  # the triangles each comes down to, about
# In the files' units: the foot's axle over its rim, the gun's pin over the plate's face, the links from pin to pin and half their files'
# lengths, the middle height of a link's bosses, and the middle and height of the flat under the gun's saddle.
FOOT_H, PLATE_H, LONG, SHORT, HALF = 7.42, 5.59, 52.40, 44.40, {"long": 26.2, "short": 22.2}
BOSS_H, SADDLE_Z, SADDLE_H = 4.03, 48.33, 5.59
RAISED_DEG = 60.0  # the long links' slope when up
KNEE_DEG = float(np.degrees(np.arccos(LONG * np.cos(np.radians(RAISED_DEG)) / SHORT)))  # the short links' slope then
MUZZLES = ((0.0, 16.07, -64.26), (15.05, 8.84, -47.5), (-15.05, 8.84, -47.5))  # the beam's, then the interceptors'
TILT_DEG = (-10.0, 70.0)
DEPLOY_S = 2.5
SHORT_LINK, LONG_LINK, PIN = "short_link", "long_link", "pin"
SKIRT_M = (3.05, 1.7)  # the foot's rim goes on into the hull: its radius and how deep
BORES = ((0.0, 16.07, 4.2), (15.05, 8.84, 1.9), (-15.05, 8.84, 1.9))  # each barrel's middle and the radius of its open end


def _joints() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The foot's axle, the knee and the gun's pin with the gun up, m."""
    a, b = np.radians(RAISED_DEG), np.radians(KNEE_DEG)
    foot = np.array([0.0, FOOT_H, 0.0])
    knee = foot + SHORT * np.array([0.0, np.sin(b), np.cos(b)])
    return SCALE * foot, SCALE * knee, SCALE * (knee + LONG * np.array([0.0, np.sin(a), -np.cos(a)]))


def _turned_out(points: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """A shell's faces looking out of it: the files hold several shells wound inside out."""
    faces = shell_close.turned_alike(points, faces)
    t = points[faces] - points.mean(axis=0)
    return faces[:, ::-1] if np.einsum("ij,ij->", t[:, 0], np.cross(t[:, 1], t[:, 2])) < 0.0 else faces


@functools.lru_cache(maxsize=1)
def _parts() -> dict[str, np.ndarray]:
    """Each file's thinned shells with normals, (n, 3, 6), stood in the turret's frame with the gun up and level, m."""
    from tools.refview import refview  # noqa: PLC0415

    foot, knee, pin = _joints()

    def link(t: np.ndarray, half: float, a: np.ndarray, b: np.ndarray) -> np.ndarray:
        way = (b - a) / np.linalg.norm(b - a)
        over = np.array([0.0, way[2], -way[1]]) * (1.0 if way[2] >= 0.0 else -1.0)
        return a + SCALE * ((half - t[..., 1:2]) * way + (t[..., 2:3] - BOSS_H) * over + t[..., :1] * np.array([1.0, 0.0, 0.0]))

    out = {}
    for name, file in FILES.items():
        t = np.asarray(refview.read_stl(source.FOLDER / file)[0], dtype=float)
        t = source.tidy(t)
        up = np.stack([t[..., 0], t[..., 2], -t[..., 1]], axis=-1)
        if name == "gun":
            t = SCALE * (up - [0.0, SADDLE_H - PLATE_H, SADDLE_Z]) + pin
        elif name == "plate":
            t = SCALE * np.stack([-up[..., 0], PLATE_H - up[..., 1], up[..., 2]], axis=-1) + pin
        elif name == "foot":
            t = SCALE * up
        else:
            t = link(t, HALF[name], *((knee, pin) if name == "long" else (knee, foot)))
        if np.einsum("ij,ij->", t[:, 0], np.cross(t[:, 1], t[:, 2])) < 0.0:
            t = t[:, ::-1]
        _, faces = stl_clean.welded(t, 1e-4)
        label = np.unique(stl_clean.shell_labels(faces, int(faces.max()) + 1), return_inverse=True)[1]
        thin = []
        for k in range(int(label.max()) + 1):
            shell = t[label == k]
            v, f = stl_clean.welded(shell, 1e-4)
            f = _turned_out(v, f)
            want = max(16, round(KEEP[name] * len(shell) / len(t)))
            v, f = decimate(v, f, want) if len(f) > want else (v, f)
            thin.append(np.concatenate(skinned(v[f], 38.0, by_area=True).corners(), axis=2))
        out[name] = np.concatenate(thin)
        back = open_skin.seen_behind(out[name][..., :3])
        if name == "foot":  # its open side is shut by the skirt under it, all but the rim that stands out past the skirt
            back &= hypot(out[name][..., 0], out[name][..., 2]).max(axis=1) > SKIRT_M[0]
        out[name] = np.concatenate([out[name], out[name][back][:, ::-1] * np.array([1.0, 1.0, 1.0, -1.0, -1.0, -1.0])])
    return out


def _roles(name: str, soup: np.ndarray) -> np.ndarray:
    """The gun's barrels are a lighter metal than its saddle and arm, and dark inside."""
    out = np.full(len(soup), {"gun": "gun", "foot": "steel"}.get(name, "panel"), dtype=object)
    if name == "gun":
        pin = _joints()[2]
        c, n = (soup[..., :3].mean(axis=1) - pin) / SCALE, soup[..., 3:].mean(axis=1)
        for x, y, radius in BORES:
            off = np.column_stack([c[:, 0] - x, c[:, 1] - y])
            front = MUZZLES[0 if x == 0.0 else 1][2]
            inside = (hypot(off[:, 0], off[:, 1]) < radius) & (c[:, 2] < front + 30.0) & (((off * n[:, :2]).sum(axis=1) < 0.0) | (n[:, 2] < -0.9))
            out[inside & (c[:, 2] > front + 0.6)] = "bore"
    return out


def _mesh(name: str, s: Style) -> Mesh:
    from .centauri_primus_hull import mesh_of  # noqa: PLC0415

    soup = _parts()[name]
    return mesh_of(soup, _roles(name, soup), s)


def rig(s: Style) -> kit.Rig:
    """The turret's model: the foot turns, the links and the pin rise with the deployment while the gun stays level, the gun tilts."""
    foot, knee, pin = _joints()
    at = lambda p: (float(p[0]), float(p[1]), float(p[2]))  # noqa: E731
    across, span = (1.0, 0.0, 0.0), (0.0, 1.0)
    radius, deep = SKIRT_M
    skirt = kit.turned([(0.0, 0.0), (0.0, radius), (deep + 0.2, radius), (deep + 0.2, 0.0)], s.material("steel"), (0.0, -deep, 0.0), 20, rotation_x(-0.5 * np.pi))
    axle = kit.cyl((-9.0 * SCALE, pin[1], pin[2]), (9.0 * SCALE, pin[1], pin[2]), 2.6 * SCALE, s.material("steel"), 10)
    nodes = (
        kit.Node(kit.YAW, (("foot", _mesh("foot", s)), ("skirt", skirt))),
        kit.Node(SHORT_LINK, (("short_links", _mesh("short", s)),), kit.YAW, at(foot), kit.hinge(across, KNEE_DEG, 0.0, span)),
        kit.Node(LONG_LINK, (("long_links", _mesh("long", s)),), SHORT_LINK, at(knee), kit.hinge(across, -(RAISED_DEG + KNEE_DEG), 0.0, span)),
        kit.Node(PIN, (("pin", axle),), LONG_LINK, at(pin), kit.hinge(across, RAISED_DEG, 0.0, span)),
        kit.Node(kit.PITCH, (("gun", _mesh("gun", s)), ("plate", _mesh("plate", s))), PIN, at(pin)),
    )
    muzzles = tuple(at(SCALE * (np.array(m) + [0.0, PLATE_H - SADDLE_H, 0.0])) for m in MUZZLES)
    return kit.Rig(RIG, RIG_VERSION, nodes, at(pin), muzzles, volley=1, deploy_s=DEPLOY_S, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=SCALE * BORES[0][2], atlas_px=2048, panel_m=4.0,
                   extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1], "beam_barrels": [0], "interceptor_barrels": [1, 2]})  # fmt: skip


def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The turret's collision by piece, with the gun up: the gun in its pin's frame, and the foot with its arm."""
    pin = _joints()[2]
    p = _parts()
    gun = p["gun"][..., :3].reshape(-1, 3) - pin
    x, z = gun[:, 0] / SCALE, gun[:, 2] / SCALE
    cuts = {"barrel_mid": (np.abs(x) < 8.0) & (z < -12.0), "barrel_r": (x > 9.0) & (z < -12.0), "barrel_l": (x < -9.0) & (z < -12.0), "saddle": z > -14.0}
    tilts = tuple(col.hull(name, gun[mine], 32, strict=False) for name, mine in cuts.items())
    turns = tuple(col.hull(name, p[name][..., :3].reshape(-1, 3), 32, strict=False) for name in ("foot", "short", "long"))
    return {rigs.TILTING: tilts, rigs.TURNING: turns}


# --- the turrets' places ------------------------------------------------------------------------------------------------------------------
class Mount(NamedTuple):
    """One turret's place: its module, a point near its middle on the skin, the way off the skin there, where its barrels rest (degrees
    round from dead ahead, outboard) and how far the foot moves over the skin."""

    name: str
    module: str
    near: Vec3
    out: Vec3
    rest_deg: float = 0.0


# A dome's turret looks dead ahead with its axis, which leans a little so that "ahead" has a meaning in the plane it turns in.
LEAN = 0.045
_MOUNTS = (
    Mount("turret_bow_r", "bow", (77.6, -227.9, 285.0), (1.0, 0.16, 0.0)),
    Mount("turret_neck_fore_r", "neck", (50.7, -267.1, 800.0), (1.0, 0.17, 0.0)),
    Mount("turret_neck_aft_r", "neck", (38.0, -239.4, 1115.0), (0.78, 0.63, 0.0)),
    Mount("turret_body_r", "upper_body", (54.5, -79.0, 2700.0), (0.89, 0.45, 0.087)),
    Mount("turret_ventral_r", "bay", (56.6, -447.9, 2600.0), (1.0, -0.15, 0.0)),
    Mount("turret_wing_low", "wing_top", (0.0, 105.0, 2037.0), (0.0, LEAN, -1.0), 90.0),
    Mount("turret_wing_mid", "wing_top", (0.0, 294.0, 2075.0), (0.0, LEAN, -1.0), 90.0),
    Mount("turret_wing_high", "wing_top", (0.0, 422.0, 2091.0), (0.0, LEAN, -1.0), 90.0),
    Mount("turret_wing_r", "wing_r", (503.0, -506.0, 1965.0), (-0.515 * LEAN, -0.857 * LEAN, -1.0)),
)
SEEK_M, SINK_M = 14.0, 0.25  # the skin is looked for this far each way, and the foot's rim lies so deep in it


@functools.lru_cache(maxsize=1)
def mounts() -> tuple[Mount, ...]:
    """All fifteen, each stood on the skin as drawn."""
    skin = np.concatenate([soup[..., :3] for shells in source.drawn()[0].values() for soup in shells])
    out = []
    for m in _MOUNTS:
        way = np.array(m.out) / np.linalg.norm(m.out)
        start = np.array(m.near) + SEEK_M * way
        near = skin[(np.abs(skin - np.array(m.near)).min(axis=1) < 4.0 * SEEK_M).all(axis=1)]
        far = float(_hit(near, start[None], -way[None])[0])
        if not far < 2.0 * SEEK_M:
            raise ValueError(f"{m.name}: no skin under it")
        at = start - (far + SINK_M) * way
        m = m._replace(near=(float(at[0]), float(at[1]), float(at[2])), out=(float(way[0]), float(way[1]), float(way[2])))
        out.append(m)
        if m.name.endswith("_r"):
            out.append(m._replace(name=cp.left_name(m.name), module=cp.left_name(m.module), near=(-m.near[0], *m.near[1:]), out=(-m.out[0], *m.out[1:])))
    return tuple(out)


def _mount_points(m: Mount) -> list[cp.Hardpoint]:
    ahead = np.array(AHEAD) - np.dot(AHEAD, m.out) * np.array(m.out)
    ahead /= np.linalg.norm(ahead)
    arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": m.rest_deg, "tilt_deg": list(TILT_DEG)}
    pin = _joints()[2]
    params = {"weapon": TURRET_WEAPON, "barrels": 2, "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": RIG, "rig_up": [round(v, 6) for v in m.out], "arc": arc, "folds": True,
              "barrel_m": round(float(-pin[2] - SCALE * MUZZLES[1][2]), 3)}  # fmt: skip
    way = (float(ahead[0]), float(ahead[1]), float(ahead[2]))
    # Its beam's place is the turret's: the game holds it at the barrel, wherever the turret points.
    beam = {"weapon": TURRET_BEAM, "turret": m.name, "arc_deg": 90.0 - TILT_DEG[0]}
    return [cp.Hardpoint(m.name, cp.INTERCEPTOR, m.near, way, m.out, params), cp.Hardpoint(f"beam_{m.name}", cp.BEAM, m.near, m.out, way, beam),
            cp.Hardpoint(f"seat_{m.name}", cp.SEAT, m.near, way, m.out)]


def points_on(module: str) -> list[cp.Hardpoint]:
    """The guns and gun seats a module carries."""
    out = [p for b in BEAMS if b.module == module for p in _beam_points(b)]
    out += [p for m in mounts() if m.module == module for p in _mount_points(m)]
    if module in BIG_GUN_NOSES:
        way = [round(to - at, 3) for to, at in zip(BIG_GUN_MEET, BIG_GUN_NOSES[module], strict=True)]
        out.append(cp.Hardpoint(f"big_gun_{module}", cp.SEAT, BIG_GUN_NOSES[module], AHEAD, UP, {"role": "big_gun_arc", "meet": way}))
    if module == "bow":
        out.append(crossing.locked_ahead(cp.Hardpoint("big_gun", cp.BEAM, BIG_GUN_BARREL, AHEAD, UP, {"weapon": BIG_GUN, "aperture_m": 12.0, "arc_deg": 0.0})))
        out.append(cp.Hardpoint("seat_big_gun", cp.SEAT, BIG_GUN_BARREL, AHEAD, UP))
    return out


__all__ = ["BEAMS", "BIG_GUN_MEET", "BIG_GUN_NOSES", "RIG", "RIG_VERSION", "TILT_DEG", "Beam", "Mount", "mounts", "points_on", "rig", "shapes"]

"""The Centauri Primus's eight twin turrets, as its source model draws them (``tools/refview/centauri_primus_guns.py`` finds their seats,
axes and barrels and sweeps their arcs): four big ones over and under the shoulders and four small ones over and under the forward arms.
The lower small ones, which the model leaves off its pads, copy the upper.

Each turns all the way round on its pad; its two barrels tilt together on the cross tube between them. Both kinds are models of their
own (:func:`rig`), one for all four turrets of the kind; the hull carries a hardpoint at each seat. The two thin tubes under the barrels
turn with the housing, do not tilt and never fire: they are the turret's sights.

A turret's own frame: x to its right, y away from the hull, z aft, its origin on its turning axis at the height of the cross tube.
"""

from __future__ import annotations

import functools
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import centauri_primus_source as source
from . import grid_turret_kit as kit

SMOOTH = ("pin tube and both barrels", "thin tube", "ring")
BIG, SMALL = "big", "small"
AHEAD = (0.0, 0.0, -1.0)


class Kind(NamedTuple):
    """One kind of turret: its model's asset, its weapon, how far below and above level it tilts (degrees), the damage section it stands
    on and the turret of the model it is drawn from."""

    rig: str
    weapon: str
    tilt: tuple[float, float]
    section: str
    number: int


KINDS = {
    BIG: Kind("centauri_primus_big_turret", "centauri_ion_cannon", (-6.0, 24.0), "core", 1),
    SMALL: Kind("centauri_primus_small_turret", "centauri_light_particle", (-7.0, 38.0), "bridge", 5),
}
RIG_VERSION = 1
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it


@functools.lru_cache(maxsize=1)
def measured() -> dict[str, object]:
    """The model's own turret of each kind (``refview.centauri_primus_guns.Turret``)."""
    from tools.refview import centauri_primus_guns as found  # noqa: PLC0415

    return {kind: found.turrets()[k.number - 1] for kind, k in KINDS.items()}


def _own(kind: str) -> tuple[object, np.ndarray]:
    """The turret of a kind and its frame's origin on the ship."""
    t = measured()[kind]
    return t, np.array([t.pivot[0], t.pin[1], t.pivot[2]])


def _roles(role: str, soup: np.ndarray, t: object) -> np.ndarray:
    """The paint role of each face of a turret's part (its own frame): the barrels' and the sights' insides are bores."""
    out = np.full(len(soup), {"housing": "hull_dark", "roof block": "hull_dark", "ring": "hull_dark"}.get(role, "gun"), dtype=object)
    if role == "pin tube and both barrels":
        x, y, n = soup[:, :, 0].mean(axis=1), soup[:, :, 1].mean(axis=1), soup[:, :, 3:].mean(axis=1)
        dx = x - np.where(x > 0.0, t.offsets[1], t.offsets[0])
        inward = (dx * n[:, 0] + y * n[:, 1]) < 0.0
        out[inward & (hypot(dx, y) < 0.5 * t.bore + 0.12) & (soup[:, :, 2].mean(axis=1) < -t.pin[0] - 0.5 * t.length)] = "bore"
    return out


@functools.lru_cache(maxsize=2)
def _soups(kind: str) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """What turns only (``yaw``) and what tilts too (``pitch``) of a kind, in the turret's frame, with each face's paint role."""
    t, origin = _own(kind)
    out: dict[str, list[tuple[np.ndarray, np.ndarray]]] = {kit.YAW: [], kit.PITCH: []}
    for shell, role in sorted(t.roles.items()):
        soup = source.skin_of("prong_rod" if role in SMOOTH else "", t.tris[t.shells == shell]).copy()
        soup[..., :3] -= origin
        on_barrel = role == "pin tube and both barrels" or (role == "barrel fin" and abs(float(soup[..., 1].mean())) < 1.0)
        out[kit.PITCH if on_barrel else kit.YAW].append((soup, _roles(role, soup, t)))
    return {k: (np.concatenate([p for p, _ in v]), np.concatenate([r for _, r in v])) for k, v in out.items()}


def reach(kind: str) -> float:
    """From the turning axis to the muzzles, m."""
    t, _ = _own(kind)
    return float(t.pin[0] + t.length)


def rig(kind: str, s: Style) -> kit.Rig:
    """A kind's model: the housing on its ring with the sights turns, the cross tube with both barrels tilts too."""
    from .centauri_primus_hull import mesh_of  # noqa: PLC0415

    t, _ = _own(kind)
    pin = (0.0, 0.0, -float(t.pin[0]))
    nodes = (kit.Node(kit.YAW, (("housing", mesh_of(*_soups(kind)[kit.YAW], s)),)), kit.Node(kit.PITCH, (("barrels", mesh_of(*_soups(kind)[kit.PITCH], s)),), kit.YAW, pin))
    muzzles = tuple((float(x), 0.0, -float(t.length)) for x in t.offsets)
    k = KINDS[kind]
    return kit.Rig(k.rig, RIG_VERSION, nodes, pin, muzzles, volley=2, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=0.5 * float(t.bore), atlas_px=1024,
                   panel_m=4.0, extra={"min_elevation_deg": k.tilt[0], "max_elevation_deg": k.tilt[1]})  # fmt: skip


def _tube(name: str, x: float, y: float, z: tuple[float, float], radius: float, sides: int = 12) -> col.Shape:
    turn = 2.0 * np.pi * np.arange(sides) / sides
    return col.hull(name, np.array([(x + radius * np.cos(a), y + radius * np.sin(a), w) for a in turn for w in z]))


def shapes(kind: str) -> dict[str, tuple[col.Shape, ...]]:
    """A kind's collision by piece: the barrels and their cross tube about the pin, and the housing, its ring and the sights."""
    t, origin = _own(kind)
    p = t.profile
    thick, root = float(p[0, 1]), float(p[p[:, 1] > 0.75 * p[0, 1]][-1, 0])
    tilts = []
    for k, x in enumerate(t.offsets):
        tilts.append(_tube(f"barrel_{k}", float(x), 0.0, (MUZZLE_CLEAR_M - float(t.length), -root), 0.5 * float(t.muzzle) + 0.1))
        tilts.append(_tube(f"root_{k}", float(x), 0.0, (-root - 4.0, 0.0), thick))
    pitch = _soups(kind)[kit.PITCH][0][..., :3]
    tube = float(np.abs(pitch[pitch[..., 2] > -float(t.pin[0]) - 1.0][:, 1]).max())
    half = float(np.abs(pitch[..., 0]).max())
    turn = 2.0 * np.pi * np.arange(12) / 12
    tilts.append(col.hull("cross_tube", np.array([(x, tube * np.cos(a), tube * np.sin(a)) for a in turn for x in (-half, half)])))
    turns = []
    for k, (shell, role) in enumerate(sorted(t.roles.items())):
        points = t.tris[t.shells == shell].reshape(-1, 3) - origin
        if role in ("housing", "roof block", "ring", "thin tube"):
            turns.append(col.hull(f"{role.replace(' ', '_')}_{k}", points, 32, strict=False))
    return {rigs.TILTING: tuple(tilts), rigs.TURNING: tuple(turns)}


def mount_name(kind: str, up: int, side: str) -> str:
    return f"turret_{kind}_{'top' if up > 0 else 'low'}_{side}"


def points_on(key: str) -> list[cp.Hardpoint]:
    """The turrets' hardpoints that a module of the hull carries, each with the seat it stands on: the big ones on the body's small parts,
    the small ones on the forward arms'."""
    out = []
    for kind, k in KINDS.items():
        if key != f"fittings_{k.section}":
            continue
        t, (x, y, z) = _own(kind)
        arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(k.tilt)}
        for up in (1, -1):
            for side, sign in (("r", 1.0), ("l", -1.0)):
                name, at, way = mount_name(kind, up, side), (sign * x, up * y, z), (0.0, float(up), 0.0)
                params = {"weapon": k.weapon, "barrels": 2, "traverse_deg": 180.0, "elevation_deg": list(k.tilt), "rig": k.rig, "rig_up": list(way), "arc": dict(arc),
                          "barrel_m": round(reach(kind), 3)}  # fmt: skip
                out += [cp.Hardpoint(name, cp.TURRET, at, AHEAD, way, params), cp.Hardpoint(f"seat_{name}", cp.SEAT, at, AHEAD, way)]
    return out


def at_rest(s: Style) -> list[tuple[str, Mesh]]:
    """Every turret as it stands at rest on the ship, for pictures and scores."""
    out = []
    for kind in KINDS:
        whole = Mesh.concatenate([m for n in rig(kind, s).nodes for _, m in n.meshes])
        for h in points_on(f"fittings_{KINDS[kind].section}"):
            if h.kind == cp.TURRET and h.params["rig"] == KINDS[kind].rig:
                out.append((h.name, whole.transformed(cp.mount_basis(h.up, h.forward), h.position)))
    return out


__all__ = ["BIG", "KINDS", "RIG_VERSION", "SMALL", "Kind", "at_rest", "mount_name", "points_on", "reach", "rig", "shapes"]

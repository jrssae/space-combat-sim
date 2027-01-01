"""The Drakh carrier's six gun pods, each a pair of barrels that turns on its neck and fires one beam from both (Q264): the measured pods and barrels
(``drakh_carrier_data/shells.json``) as three models of their own, one for the pods of a kind on both sides. The hull carries the
necks they stand on and a mount at each pod's middle (docs/architecture/capital-ships/turning-guns.md).

A pod turns as a whole about the axis its neck comes in along: straight up for the bow and the upper stern pods, which stand on a
neck, and outboard for the lower stern pods, which sit on the end of a side arm. Its two barrels tilt together on a pin in its
nose. The barrels are drawn in the pod's middle plane and along its length, so that one model serves both sides and the guns aim
along their barrels: the source model has the upper stern pods' on the outboard flank, 19 m off the middle and turned 10 degrees
outboard.

A pod's own frame: x to its right, y along its turning axis away from the neck, z aft, its origin at the pod's middle.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core import collision as col
from ..core import primitives, sdf
from ..core.mesh import Material, Mesh, basis_from_z
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import drakh_carrier_body as body
from . import grid_turret_kit as kit

AHEAD, ASTERN = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
WEAPON = "drakh_pod_beam"
TURN_DPS, LIFT_DPS = 25.0, 20.0  # fast enough to follow a fighter
RIGS = {"bow": "drakh_carrier_pod_bow", "stern_upper": "drakh_carrier_pod_stern_upper", "stern_lower": "drakh_carrier_pod_stern_lower"}
RIG_VERSION = 1
SECTION_OF = {"bow": "bow", "stern_upper": "stern", "stern_lower": "stern"}
# The turning axis by what the pod stands on, for a starboard pod.
AXES = {"neck": (0.0, 1.0, 0.0), "arm": (1.0, 0.0, 0.0)}
# How far each pod turns, in degrees from dead ahead round to the side away from the ship, and how far its barrels tilt from the
# plane it turns in. The bow pods turn all the way round. The upper stern pods stop 30 degrees short of pointing at each other,
# which keeps each pair of barrels on its own side of the middle line. The lower stern pods turn in the upright plane beside the
# arm, from 30 degrees above astern down round to 30 degrees below ahead, under the upper pods' guns.
ARCS = {
    "bow": {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [0.0, 60.0]},
    "stern_upper": {"side": "outboard", "from_deg": -60.0, "to_deg": 240.0, "rest_deg": 180.0, "tilt_deg": [0.0, 60.0]},
    "stern_lower": {"side": "outboard", "from_deg": 150.0, "to_deg": 330.0, "rest_deg": 180.0, "tilt_deg": [-5.0, 60.0]},
}
POD_CELL_M = 2.5
POD_TRIANGLES = 1600
POD_NOSE = 0.78  # a pod's radius at its muzzle end, as a share of the one at its other end
BARREL_SIDES = 14
BARREL_TIP = 0.42  # a barrel's radius at its muzzle, as a share of its root's
BARREL_SUNK = 2.0  # a barrel starts this many of its thicknesses inside the pod
BORE_SHARE, BORE_DEEP = 0.55, 3.0  # the bore's radius as a share of the muzzle's, and its depth in muzzle radii
MUZZLE_CLEAR_M = 2.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it
ATLAS_PX = 1024
PANEL_M = 16.0


def pods() -> dict[str, dict]:
    """The measured starboard pods by name."""
    return {pod["name"]: pod for pod in body.table()["pods"]}


def way_of(pod: dict) -> np.ndarray:
    """Where a pod's guns point at rest."""
    return np.array(AHEAD if pod["faces"] == "ahead" else ASTERN)


def frame_of(pod: dict, side: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """A pod's middle on the ship and its frame's axes as columns (right, turning axis, aft), on starboard or port."""
    up = np.array(AXES[pod["stand"]]) * (side if pod["stand"] == "arm" else 1.0)
    return np.asarray(pod["middle"]) * (side, 1.0, 1.0), cp.mount_basis(up, way_of(pod))


@functools.lru_cache(maxsize=3)
def _barrels(name: str) -> tuple[tuple[float, float, float, float], ...]:
    """Each barrel in the pod's frame: its height off the middle plane, where its root and its muzzle lie along the pod, its thickness."""
    pod = pods()[name]
    middle, basis = frame_of(pod)
    out = []
    for b in pod["barrels"]:
        root = (np.asarray(b["root"]) - middle) @ basis
        length = float(np.linalg.norm(np.asarray(b["muzzle"]) - np.asarray(b["root"])))
        out.append((float(root[1]), float(root[2]), float(root[2]) - length, float(b["thick"])))
    return tuple(out)


def pin_of(name: str) -> tuple[float, float, float]:
    """The pin the barrels tilt on, in the pod's frame: between their roots, inside the pod's nose."""
    barrels = _barrels(name)
    return (0.0, float(np.mean([b[0] for b in barrels])), float(np.mean([b[1] for b in barrels])))


def reach(name: str) -> float:
    """From the turning axis to the muzzles, m."""
    return float(np.mean([-b[2] for b in _barrels(name)]))


def pod_field(name: str) -> sdf.Field:
    """A pod in its own frame: round, a little slimmer at the end its guns leave."""
    pod = pods()[name]
    half, r = 0.5 * pod["length"], 0.5 * pod["thick"]
    return sdf.round_cone((0.0, 0.0, half - r), (0.0, 0.0, -(half - POD_NOSE * r)), r, POD_NOSE * r)


def barrel_mesh(barrel: tuple[float, float, float, float], tube: Material, bore: Material) -> Mesh:
    """A barrel in the pod's frame: a tapering tube with an open bore, its root inside the pod."""
    y, z_root, z_muzzle, thick = barrel
    root = np.array([0.0, y, z_root + BARREL_SUNK * thick])
    length = float(root[2] - z_muzzle)
    r0 = 0.5 * thick
    r1 = BARREL_TIP * r0
    rb = BORE_SHARE * r1
    profile = [(-length + BORE_DEEP * r1, 0.0), (-length + BORE_DEEP * r1, rb), (-length, rb), (-length, r1), (-0.5 * length, 0.5 * (r0 + r1) + 0.08 * r0), (0.0, r0), (0.0, 0.0)]
    drawn = primitives.lathe(profile, BARREL_SIDES, [bore, bore, tube, tube, tube, tube], creases=(2, 3))
    return drawn.transformed(basis_from_z((0.0, 0.0, 1.0)), tuple(root))


def rig(name: str, s: Style) -> kit.Rig:
    """A kind's model: the pod turns, its two barrels tilt on the pin as well."""
    pod = sdf.mesh(pod_field(name), POD_CELL_M, s.material("hull"), POD_TRIANGLES)
    barrels = Mesh.concatenate([barrel_mesh(b, s.material("barrel"), s.material("bore")) for b in _barrels(name)])
    pin = pin_of(name)
    nodes = (kit.Node(kit.YAW, (("pod", pod),)), kit.Node(kit.PITCH, (("barrels", barrels),), kit.YAW, pin))
    muzzles = tuple((0.0, y - pin[1], z_muzzle - pin[2]) for y, _, z_muzzle, _ in _barrels(name))
    arc = ARCS[name]
    thick = _barrels(name)[0][3]
    return kit.Rig(RIGS[name], RIG_VERSION, nodes, pin, muzzles, volley=2, deploy_s=0.0, traverse_deg=0.5 * (arc["to_deg"] - arc["from_deg"]), arc_deg=360.0,
                   muzzle_radius_m=0.5 * BARREL_TIP * thick, atlas_px=ATLAS_PX, panel_m=PANEL_M,
                   extra={"min_elevation_deg": arc["tilt_deg"][0], "max_elevation_deg": arc["tilt_deg"][1]})  # fmt: skip


def _tube(name: str, y: float, z: tuple[float, float], radius: float, sides: int = 10) -> col.Shape:
    turn = 2.0 * np.pi * np.arange(sides) / sides
    return col.hull(name, np.array([(radius * np.cos(a), y + radius * np.sin(a), w) for a in turn for w in z]))


def shapes(name: str) -> dict[str, tuple[col.Shape, ...]]:
    """A kind's collision by piece: the barrels about the pin, and the pod about its middle."""
    pod = pods()[name]
    half, r = 0.5 * pod["length"], 0.5 * pod["thick"]
    pin = pin_of(name)
    tilts = tuple(_tube(f"barrel_{k}", y - pin[1], (z_muzzle + MUZZLE_CLEAR_M - pin[2], z_root - pin[2]), 0.35 * thick)
                  for k, (y, z_root, z_muzzle, thick) in enumerate(_barrels(name)))
    return {rigs.TILTING: tilts, rigs.TURNING: (col.capsule_between("pod", (0.0, 0.0, half - r), (0.0, 0.0, -(half - r)), r),)}


def mount_name(name: str, side: float) -> str:
    """The pod that turns; its beam is ``beam_name``."""
    return f"pod_{name}_{'r' if side > 0.0 else 'l'}"


def beam_name(name: str, side: float) -> str:
    return mount_name(name, side).replace("pod_", "beam_", 1)


def points() -> dict[str, list[cp.Hardpoint]]:
    """The six pods, the beams that ride on them and their seats by damage section. A pod stands at its middle, where it sits on its
    neck; its beam starts midway between its muzzles at rest."""
    out: dict[str, list[cp.Hardpoint]] = {}
    for name, pod in pods().items():
        arc = ARCS[name]
        for side in (1.0, -1.0):
            at, basis = frame_of(pod, side)
            up, mount = tuple(float(v) for v in basis[:, 1]), mount_name(name, side)
            params = {"rig": RIGS[name], "rig_up": list(up), "arc": {**arc, "tilt_deg": list(arc["tilt_deg"])}, "turn_dps": TURN_DPS, "lift_dps": LIFT_DPS}
            middle = np.mean([(0.0, b[0], b[2]) for b in _barrels(name)], axis=0)
            beam = {"weapon": WEAPON, "arc_deg": 180.0, "rides": mount, "past_own_hull": True}
            way = tuple(float(v) for v in way_of(pod))
            out.setdefault(SECTION_OF[name], []).extend([cp.Hardpoint(mount, cp.GUN_HOUSE, tuple(at), way, up, params),
                                                           cp.Hardpoint(beam_name(name, side), cp.BEAM, tuple(at + basis @ middle), way, up, beam), cp.Hardpoint(f"seat_{mount}", cp.SEAT, tuple(at), way, up)])
    return out


def at_rest(s: Style) -> list[tuple[str, Mesh]]:
    """Every pod as it stands at rest on the ship, for pictures and scores."""
    out = []
    for name, pod in pods().items():
        whole = Mesh.concatenate([m for n in rig(name, s).nodes for _, m in n.meshes])
        for side in (1.0, -1.0):
            at, basis = frame_of(pod, side)
            out.append((mount_name(name, side), whole.transformed(basis, tuple(at))))
    return out


def out_of(pod: dict, side: float = 1.0) -> np.ndarray:
    """The side away from the ship that a pod's bearings are counted toward: outboard for a pod on a neck, up for one on a side arm."""
    return np.array([side, 0.0, 0.0]) if pod["stand"] == "neck" else np.array([0.0, 1.0, 0.0])


def posed(name: str, bearing_deg: float, tilt_deg: float, side: float = 1.0) -> np.ndarray:
    """Points on a pod's skin and along its barrels in the ship's frame, the pod turned to ``bearing_deg`` (from dead ahead round
    toward the side away from the ship, as its arc counts) and its barrels tilted ``tilt_deg``."""
    pod = pods()[name]
    at, basis = frame_of(pod, side)
    half, r = 0.5 * pod["length"], 0.5 * pod["thick"]
    ring = 2.0 * np.pi * np.arange(12) / 12
    skin = np.array([(rr * np.cos(a), rr * np.sin(a), z) for z in np.linspace(-half, half, 21)
                     for rr in [r * np.sqrt(max(1.0 - (abs(z) / half) ** 4, 0.02))] for a in ring])  # fmt: skip
    pin = np.array(pin_of(name))
    guns = np.array([(0.5 * thick * np.cos(a), y + 0.5 * thick * np.sin(a), z) for y, z_root, z_muzzle, thick in _barrels(name)
                     for z in np.linspace(z_root, z_muzzle, 16) for a in ring[::3]])  # fmt: skip
    b = np.radians(bearing_deg)
    way = (np.cos(b) * np.array(AHEAD) + np.sin(b) * out_of(pod, side)) @ basis
    t, e = np.arctan2(-way[0], -way[2]), np.radians(tilt_deg)
    tilt = np.array([[1.0, 0.0, 0.0], [0.0, np.cos(e), -np.sin(e)], [0.0, np.sin(e), np.cos(e)]])  # the muzzles, at -z, rise toward +y
    turn = np.array([[np.cos(t), 0.0, np.sin(t)], [0.0, 1.0, 0.0], [-np.sin(t), 0.0, np.cos(t)]])
    return (np.concatenate([skin, (guns - pin) @ tilt.T + pin]) @ turn.T) @ basis.T + at


def clearance(name: str, obstacle: sdf.Field, bearing_deg: float, tilt_deg: float, side: float = 1.0) -> float:
    """How far a pod at a pose stays from ``obstacle`` (a field in the ship's frame), m."""
    return float(obstacle.fn(posed(name, bearing_deg, tilt_deg, side)).min())


__all__ = ["ARCS", "LIFT_DPS", "RIGS", "RIG_VERSION", "SECTION_OF", "TURN_DPS", "WEAPON", "at_rest", "beam_name", "clearance", "frame_of", "mount_name", "out_of", "pin_of", "pod_field", "pods", "points", "posed",
           "reach", "rig", "shapes"]

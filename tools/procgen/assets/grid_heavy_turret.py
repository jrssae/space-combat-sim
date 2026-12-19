"""``grid_heavy_turret``: the defense grid's heavy capital turret, an original model after written notes on the show's
big gun: a single-emitter energy cannon stowed pointing straight up under a pair of sliding blast doors, which an elevator lifts
clear of the deck before the cannon swings down to its firing angle.

The cannon is a chunky dark body, boxy at the trunnions, with a long oval barrel and one large stadium-shaped muzzle (a thick
bevelled rim round a deep gunmetal bore, dark until the gun charges), stacked cooling ribs along its underside, conduits
running forward along its flanks and a cylindrical pod on each side. It lifts between two heavy side arms with round bearing
caps, on a yoke that turns on a pivot hidden under it. Built from primitives, never traced.

Frame and rig: ``parts/grid_turret_kit.py``. The bay opens toward +Y; the hull's skin is y = 0 and the bay lies below it, a
trench along X. Nodes: ``housing`` (the shaft and the deck round it, with the doors' rails and two warning stripes along the
trench), ``door_left`` and ``door_right`` (which slide apart along X), ``carriage`` (the elevator), ``yaw`` (the yoke and side
arms) and ``pitch`` (the cannon).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, box, rotation_y
from ..core.markings import Marking
from ..core.mesh import Material
from ..parts import grid_turret_kit as kit
from ..parts.grid_turret_kit import CARRIAGE, PITCH, YAW, Node, Rig
from ..styles import Style
from ..styles.earth_alliance_station import lin
from .grid_heavy_cannon import annulus, band, chamfered, racetrack, tube

ASSET_ID = "grid_heavy_turret"
GENERATOR_VERSION = 2
# The bore's own metal: dark gunmetal, a shade darker at its back plate.
GUNMETAL = Material("grid_gunmetal", lin(0x3C4046), metallic=0.85, roughness=0.36)
GUNMETAL_DEEP = Material("grid_gunmetal_deep", lin(0x24272B), metallic=0.85, roughness=0.42)


@dataclass(frozen=True)
class HeavySpec:
    """Sizes in metres, in the mount's frame (the pitch frame for the cannon: z along the barrel, negative ahead)."""

    muzzle_w: float = 9.0  # the stadium muzzle's outside
    muzzle_h: float = 4.0
    bore_w: float = 7.0
    bore_h: float = 2.3
    bore_depth_m: float = 10.0  # through the housing and well down the barrel
    bore_rings: tuple[float, ...] = (2.8, 5.6, 8.4)  # the stepped rings down the bore, back from the mouth
    muzzle_z: float = -15.0
    housing_m: float = 3.4  # the muzzle housing's length
    body_front_z: float = -3.2
    body_back_z: float = 4.6
    rear_z: float = 6.0
    body_w: float = 8.0
    body_h: float = 5.0
    arm_x: float = 5.4  # each side arm's middle
    trunnion_up: float = 7.0  # above the yoke's foot
    yoke_y: float = 0.5  # the yoke's foot once raised
    bay_x: float = 14.6  # the opening, along the trench and across it
    bay_z: float = 9.0
    door_x: float = 9.0  # each door's length along the trench
    wall_m: float = 1.0
    oval_points: int = 40
    deploy_s: float = 2.6

    @property
    def rise_m(self) -> float:
        """How far the elevator rises: stowed, the upright muzzle sits just under the doors."""
        return self.yoke_y + self.trunnion_up - self.muzzle_z + 0.9

    @property
    def bay_depth(self) -> float:
        return self.rise_m - self.yoke_y + 2.4

    @property
    def door_travel(self) -> float:
        return 0.5 * self.bay_x + 0.3

    @property
    def deck_x(self) -> float:
        """The deck's length along the trench: room for both doors slid fully apart."""
        return 2.0 * (self.door_x + self.door_travel) + 1.0

    def muzzle(self) -> tuple[float, float, float]:
        return (0.0, 0.0, self.muzzle_z)


DEFAULT_SPEC = HeavySpec()


def housing(spec: HeavySpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The shaft, and round its mouth the deck the doors slide over: a raised rail along each long edge, and beyond the rails
    two parallel warning stripes along the trench."""
    hull, plate, dark, steel = (style.material(k) for k in ("drum_grey", "spine", "bay_dark", "vane_frame"))
    bx, bz, depth = spec.bay_x, spec.bay_z, spec.bay_depth
    shell = kit.open_box((bx, depth, bz), spec.wall_m, hull, dark, 1, 1.0, (0.0, -0.5 * depth, 0.0))
    dx, dz = spec.deck_x, bz + 7.0
    deck = []
    side_x = 0.5 * (dx - bx) - spec.wall_m
    for sign in (-1.0, 1.0):
        deck.append(box((side_x, 0.6, dz), plate, center=(sign * (0.5 * bx + spec.wall_m + 0.5 * side_x), -0.3, 0.0)))
        deck.append(box((bx + 2.0 * spec.wall_m, 0.6, 0.5 * (dz - bz) - spec.wall_m), plate,
                        center=(0.0, -0.3, sign * (0.5 * bz + spec.wall_m + 0.25 * (dz - bz) - 0.5 * spec.wall_m))))
    rails = [box((dx, 0.5, 0.5), steel, center=(0.0, 0.25, sign * (0.5 * bz + 0.75))) for sign in (-1.0, 1.0)]
    up, right, ahead = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, -1.0)
    marks: list[Marking] = []
    for sign in (-1.0, 1.0):
        marks += kit.hazard_stripes("bay_deck", (0.0, 0.0, sign * (0.5 * bz + 2.5)), right, ahead, up, (dx, 1.0), 0.7)
    return [("bay", shell), ("bay_deck", kit.join(deck)), ("bay_rails", kit.join(rails))], marks


def door(spec: HeavySpec, style: Style, sign: float) -> list[tuple[str, Mesh]]:
    """One blast door, shut, on the ``sign`` side of the trench's middle: a ribbed slab with a raised middle panel and its
    fittings, slatted vents along both long edges and its outer end, and latch teeth on the edge that meets the other door."""
    hull, plate, steel, dark, mach = (style.material(k) for k in ("drum_grey", "spine", "vane_frame", "recess", "machinery"))
    lx, lz = spec.door_x, spec.bay_z + 1.0
    cx = sign * 0.5 * lx
    name = "door_left" if sign < 0.0 else "door_right"
    slab = box((lx, 0.6, lz), plate, center=(cx, 0.8, 0.0))
    panel = box((0.5 * lx, 0.35, 0.42 * lz), hull, center=(cx - sign * 0.3, 1.25, 0.0))
    fittings = [box((0.36 * lx, 0.16, 0.5), mach, center=(cx - sign * 0.3, 1.5, z)) for z in (-1.1, -0.2, 0.9)]
    fittings += [box((0.9, 0.2, 0.3), dark, center=(cx - sign * (0.3 + 0.1 * k), 1.52, -0.65 + 0.7 * k)) for k in range(3)]
    vents = [kit.slats((0.62 * lx, 0.35, 0.22 * lz), 14, 0, steel, (cx - sign * 0.3, 1.2, z), gap=0.45) for z in (-0.36 * lz, 0.36 * lz)]
    vents.append(kit.slats((0.16 * lx, 0.35, 0.5 * lz), 7, 2, steel, (cx + sign * 0.38 * lx, 1.2, 0.0), gap=0.45))
    teeth = []
    lay_flat = np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0]])  # a plate drawn in (x, z) laid on the deck
    for z in np.linspace(-0.36 * lz, 0.36 * lz, 4):  # each door's teeth sit between the other's
        tooth = kit.wedge([(0.0, -0.55), (0.0, 0.55), (-sign * 0.8, 0.0)], 0.5, steel, lay_flat)
        teeth.append(tooth.translated((0.0, 0.85, float(z) + sign * 0.62)))
    return [(name, kit.join([slab, panel])), (f"{name}_vents", kit.join([*vents, *fittings])), (f"{name}_teeth", kit.join(teeth))]


def elevator(spec: HeavySpec, style: Style) -> list[tuple[str, Mesh]]:
    """The elevator: a dark ribbed frame under the yoke with the bearing the yoke turns on, and a column down the shaft."""
    plate, steel, mach = style.material("spine_top"), style.material("vane_frame"), style.material("machinery")
    top = spec.yoke_y
    frame = box((spec.bay_x - 1.4, 0.9, spec.bay_z - 1.4), plate, center=(0.0, top - 0.75, 0.0))
    ribs = kit.slats((spec.bay_x - 2.4, 0.2, spec.bay_z - 2.4), 12, 0, mach, (0.0, top - 0.25, 0.0), gap=0.5)
    ring = kit.turned([(0.0, 0.0), (0.0, 3.4), (0.3, 3.4), (0.3, 0.0)], steel, (0.0, top - 0.3, 0.0), 28, kit.Z_TO_Y)
    column = box((3.0, 1.4, 3.0), plate, center=(0.0, top - 1.9, 0.0))
    return [("elevator", kit.join([frame, ribs, ring, column]))]


def yoke(spec: HeavySpec, style: Style) -> list[tuple[str, Mesh]]:
    """The yoke in the yaw frame (origin at its foot): the turntable, the cross beam, and the twin side arms with their round
    bearing caps and hydraulic struts."""
    grey, steel, mach, dark = (style.material(k) for k in ("spine_top", "vane_frame", "machinery", "recess"))
    t, x0 = spec.trunnion_up, spec.arm_x
    table = kit.turned([(0.0, 0.0), (0.0, 3.2), (0.5, 3.2), (0.5, 0.0)], grey, (0.0, 0.0, 0.0), 28, kit.Z_TO_Y)
    beam = box((2.0 * x0 + 1.6, 1.0, 3.0), grey, center=(0.0, 1.0, 0.0))
    side = [kit.wedge([(-1.5, 1.5), (1.5, 1.5), (1.1, t + 1.3), (-1.1, t + 1.3)], 1.2, grey, rotation_y(0.5 * math.pi), (x0, 0.0, 0.0)),
            kit.cyl((x0 - 0.75, t, 0.0), (x0 + 0.95, t, 0.0), 1.6, steel, 24),
            kit.cyl((x0 + 0.95, t, 0.0), (x0 + 1.2, t, 0.0), 0.9, mach, 18)]
    foot, head = np.array((x0 + 0.9, 1.5, 1.1)), np.array((x0 + 0.9, t - 1.9, 0.5))
    mid = foot + 0.55 * (head - foot)
    side += [kit.cyl(foot, mid, 0.34, dark, 12), kit.cyl(mid, head, 0.18, steel, 10)]
    ribs = kit.mirror_x(kit.slats((0.14, t - 2.4, 2.0), 5, 2, mach, (x0 - 0.67, 0.5 * t + 0.6, 0.0), gap=0.5))
    return [("yoke", kit.join([table, beam, ribs])), ("side_arms", kit.mirror_x(kit.join(side)))]


def cannon(spec: HeavySpec, style: Style) -> list[tuple[str, Mesh]]:
    """The cannon in the pitch frame (origin at the trunnion): the stadium muzzle housing with its bevelled rim, the deep
    gunmetal bore with its stepped rings (dark at rest: the green comes only with the charge), the long oval barrel with its
    bands, the boxy body with its breech, the cooling ribs stacked along the underside, the conduits along each flank, the
    trunnion pins and the two side pods, the left one higher and leaning forward."""
    hull, grey, steel, dark, mach = (style.material(k) for k in ("spine_top", "spine", "vane_frame", "recess", "machinery"))
    n = spec.oval_points
    z0 = spec.muzzle_z
    zb = z0 + spec.housing_m
    lip = 0.55
    outer = [(racetrack(spec.muzzle_w - 2.0 * lip, spec.muzzle_h - 2.0 * lip, n), z0), (racetrack(spec.muzzle_w, spec.muzzle_h, n), z0 + lip),
             (racetrack(spec.muzzle_w, spec.muzzle_h, n), zb - 0.4), (racetrack(spec.muzzle_w - 0.8, spec.muzzle_h - 0.6, n), zb)]
    shell = tube(outer, dark, caps=False)
    bore = racetrack(spec.bore_w, spec.bore_h, n)
    face = annulus(outer[0][0], bore, z0, -1.0, dark)
    deep = z0 + spec.bore_depth_m
    walls = tube([(bore[::-1], z0), (bore[::-1], deep)], GUNMETAL, caps=False)
    plate = tube([(bore, deep), (bore, deep + 0.1)], GUNMETAL_DEEP)
    narrow = racetrack(spec.bore_w - 0.5, spec.bore_h - 0.5, n)
    rings = []
    for d in spec.bore_rings:
        za, zr = z0 + d, z0 + d + 0.5
        rings += [tube([(narrow[::-1], za), (narrow[::-1], zr)], GUNMETAL_DEEP, caps=False), annulus(bore, narrow, za, -1.0, GUNMETAL_DEEP),
                  annulus(bore, narrow, zr, 1.0, GUNMETAL_DEEP)]
    bands = [band(spec.muzzle_w + 0.5, spec.muzzle_h + 0.5, spec.muzzle_w, spec.muzzle_h, z - 0.22, z + 0.22, n, steel) for z in (z0 + 1.5, z0 + 2.6)]
    neck_w, neck_h = spec.muzzle_w - 1.0, spec.muzzle_h - 0.4
    neck = tube([(racetrack(neck_w, neck_h, n), zb), (racetrack(neck_w, neck_h, n), spec.body_front_z + 0.4)], hull, caps=False)
    hoops = [band(neck_w + 0.4, neck_h + 0.4, neck_w, neck_h, z - 0.3, z + 0.3, n, steel)
             for z in np.linspace(zb + 1.6, spec.body_front_z - 0.8, 3)]
    back = annulus(outer[-1][0], racetrack(neck_w, neck_h, n), zb, 1.0, dark)
    bw, bh = spec.body_w, spec.body_h
    body = tube([(chamfered(bw, bh, 1.0), spec.body_front_z), (chamfered(bw, bh, 1.0), spec.body_back_z)], hull)
    breech = tube([(chamfered(bw - 1.4, bh - 1.0, 0.8), spec.body_back_z), (chamfered(bw - 3.0, bh - 2.0, 0.6), spec.rear_z)], grey)
    dorsal = box((3.4, 0.9, 5.0), grey, center=(0.0, 0.5 * bh + 0.45, 0.8))
    ribs = kit.slats((bw - 1.2, 0.9, spec.body_back_z - z0 - 3.0), 19, 2, steel, (0.0, -0.5 * bh - 0.45, 0.5 * (spec.body_back_z + z0 + 3.0)), gap=0.5,
                     tilt_rad=0.3)
    keel = box((1.6, 0.9, spec.body_back_z - z0 - 3.4), dark, center=(0.0, -0.5 * bh - 0.45, 0.5 * (spec.body_back_z + z0 + 3.0)))
    conduits = []
    for y in (-0.9, 0.8):
        x = 0.5 * bw + 0.35
        path = np.array([(x, y, spec.body_back_z - 0.6), (x, y, spec.body_front_z - 0.2), (x + 0.25, 0.6 * y, spec.body_front_z - 1.2),
                         (0.5 * spec.muzzle_w + 0.3, 0.5 * y, zb - 0.3), (0.5 * spec.muzzle_w + 0.3, 0.5 * y, z0 + 1.0)])
        conduits.append(kit.pipe(path, 0.3, mach, 10))
    pins = kit.mirror_x(kit.cyl((0.5 * bw, 0.0, 0.0), (spec.arm_x - 0.6, 0.0, 0.0), 1.1, steel, 20))
    pod_r = style.material("trim")
    pods = [kit.cyl((-0.5 * bw - 1.1, 1.5, -1.6), (-0.5 * bw - 0.9, 2.4, -5.2), 0.85, pod_r, 16),
            kit.cyl((-0.5 * bw - 0.95, 2.45, -5.2), (-0.5 * bw - 0.9, 2.55, -5.7), 0.55, steel, 14),
            kit.cyl((0.5 * bw + 1.0, 0.4, -1.8), (0.5 * bw + 1.0, 0.4, -5.0), 0.85, pod_r, 16),
            kit.cyl((0.5 * bw + 1.0, 0.4, -5.0), (0.5 * bw + 1.0, 0.4, -5.5), 0.55, steel, 14)]
    return [("muzzle", kit.join([shell, face, back, *bands])), ("bore", kit.join([walls, plate, *rings])),
            ("body", kit.join([neck, *hoops, body, breech, dorsal])),
            ("ribs", kit.join([ribs, keel])), ("conduits", kit.join([kit.mirror_x(kit.join(conduits)), pins])), ("pods", kit.join(pods))]


def rig(spec: HeavySpec = DEFAULT_SPEC) -> Rig:
    style = kit.fine_style(2.4, 2.0)
    bay, bay_marks = housing(spec, style)
    yaw_at = (0.0, spec.yoke_y, 0.0)
    trunnion = (0.0, spec.trunnion_up, 0.0)
    lift = (0.0, spec.yoke_y + spec.trunnion_up, 0.0)
    nodes = (
        Node("housing", tuple(bay), markings=tuple(bay_marks)),
        Node("door_left", tuple(door(spec, style, -1.0)), motion=kit.slide((0.0, 0.0, 0.0), (0.0, 0.4), (-spec.door_travel, 0.0, 0.0))),
        Node("door_right", tuple(door(spec, style, 1.0)), motion=kit.slide((0.0, 0.0, 0.0), (0.0, 0.4), (spec.door_travel, 0.0, 0.0))),
        Node(CARRIAGE, tuple(elevator(spec, style)), motion=kit.slide((0.0, -spec.rise_m, 0.0), (0.3, 0.8))),
        Node(YAW, tuple((n, m.translated(yaw_at)) for n, m in yoke(spec, style)), CARRIAGE, yaw_at),
        Node(PITCH, tuple((n, m.translated(lift)) for n, m in cannon(spec, style)), YAW, lift),
    )
    return kit.apart(kit.sized(Rig(ASSET_ID, GENERATOR_VERSION, nodes, trunnion, (spec.muzzle(),), volley=1, deploy_s=spec.deploy_s, park_elevation_deg=90.0,
               unpark_at=0.78, arc_deg=180.0, muzzle_radius_m=0.5 * spec.muzzle_h, lenses=((0.0, 0.0, spec.muzzle_z + 1.2),), atlas_px=2048,
               panel_m=2.4, extra={"muzzle_size_m": [spec.muzzle_w, spec.muzzle_h],
                                   "bay": {"mouth": "top", "inside_m": [spec.bay_x, round(spec.bay_depth, 3), spec.bay_z]}})))


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the turret into ``ctx.out_dir``. Option: ``model_atlas_px`` (default 2 048)."""
    return kit.build_rig(ctx, rig())

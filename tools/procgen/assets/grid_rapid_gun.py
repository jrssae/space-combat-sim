"""``grid_rapid_gun``: the defense grid's rapid-fire gun, an original model after written notes on the show's gun behind
the "H1" hatch: a quad-barrel gun in a dark bay behind a top-hinged armored hatch, which rides out along floor rails until it is
clear of the hull, where a fan of armor plates flares out behind its breech.

The gun is a wide, flat chassis (about 2:1) with four long slender barrels in a 2 x 2 square, each with a thick silver collar
at the breech and a bulbous dark muzzle brake with a red ring, and a large slatted cooling drum on each side of the barrel
block. Built from primitives, never traced.

Frame and rig: ``parts/grid_turret_kit.py``. The bay opens toward -Z; its floor is y = 0 and the hull's face the plane
z = ``face_z``, behind the deployed gun, which stands on the end of the rails' tongue. Stowed, everything waits behind the
shut hatch: the tongue slides out of the sill as the hatch swings up, and the trolley follows it. Nodes: ``housing`` (the bay),
``hatch`` (hinged along its top edge), ``sled`` (the tongue and its rails), ``carriage`` (the rail trolley), ``yaw`` (the
turntable and yoke), ``pitch`` (the gun) and ``fan`` (the shield behind the breech, which grows out of its hub as the gun comes
clear).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, box, rotation_y, rotation_z
from ..core.markings import Marking
from ..parts import grid_turret_kit as kit
from ..parts.grid_turret_kit import CARRIAGE, PITCH, YAW, Node, Rig
from ..styles import Style

ASSET_ID = "grid_rapid_gun"
GENERATOR_VERSION = 1


@dataclass(frozen=True)
class RapidSpec:
    """Sizes in metres, in the mount's frame."""

    chassis_w: float = 12.0
    chassis_h: float = 6.0
    chassis_d: float = 5.0
    barrel_m: float = 18.0  # beyond the chassis' face: 1.5 times its width
    barrel_dx: float = 1.7
    barrel_dy: float = 1.5
    barrel_radius: float = 0.32
    drum_radius: float = 2.0  # two thirds of the chassis' height across
    drum_dx: float = 4.1
    drum_slats: int = 26
    trunnion_y: float = 6.2  # above the bay's floor
    fan_radius: float = 8.0
    fan_plates: int = 11
    face_z: float = 6.0  # the hull's face behind the deployed gun
    mouth_w: float = 16.0
    mouth_h: float = 10.5
    wall_m: float = 1.0
    deploy_s: float = 3.0

    @property
    def muzzle_z(self) -> float:
        return -0.5 * self.chassis_d - self.barrel_m

    @property
    def slide_m(self) -> float:
        """How far back the trolley waits: the muzzles a metre behind the hatch."""
        return self.face_z + 1.0 - self.muzzle_z

    @property
    def tongue_m(self) -> float:
        """The tongue's length: from the hull's face to past the deployed trolley."""
        return self.face_z + 4.0

    @property
    def bay_d(self) -> float:
        return self.slide_m + 0.5 * self.chassis_d + 2.0 - self.face_z

    def pitch_muzzles(self) -> tuple[tuple[float, float, float], ...]:
        """The muzzles in the pitch frame in firing order: seen from in front, top left, top right, bottom right, bottom left."""
        x, y = self.barrel_dx, self.barrel_dy
        return ((x, y, self.muzzle_z), (-x, y, self.muzzle_z), (-x, -y, self.muzzle_z), (x, -y, self.muzzle_z))


DEFAULT_SPEC = RapidSpec()


def housing(spec: RapidSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The bay behind the hull's face, the hinge beam over its mouth, the strip lights along its ceiling and the floor rails."""
    hull, plate, dark, steel = (style.material(k) for k in ("drum_grey", "spine", "bay_dark", "vane_frame"))
    light = kit.lamp("strip_light", 0xFFF2C8, 3.0)
    w, h, d, f = spec.mouth_w, spec.mouth_h, spec.bay_d, spec.face_z
    shell = kit.open_box((w, h, d), spec.wall_m, hull, dark, 2, -1.0, (0.0, 0.5 * h, f + 0.5 * d))
    beam = box((w + 2.0 * spec.wall_m, 0.9, 0.9), plate, center=(0.0, h + 0.45, f - 0.45))
    lights = []
    for k in range(6):
        z = f + 2.0 + k * (d - 4.0) / 5.0
        for x in (-0.3 * w, 0.3 * w):
            lights.append(box((2.4, 0.12, 0.5), light, center=(x, h - 0.5, z)).transformed(rotation_z(0.0), (0.0, 0.0, 0.0)))
            lights.append(box((2.8, 0.3, 0.8), plate, center=(x, h - 0.25, z)))
    rails = [box((0.5, 0.35, d - 0.4), steel, center=(x, 0.175, f + 0.5 * d)) for x in (-3.0, 3.0)]
    return [("bay", shell), ("bay_beam", beam), ("bay_lights", kit.join(lights)), ("bay_rails", kit.join(rails))], []


def sled(spec: RapidSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The tongue that carries the rails out to where the gun stands, deployed: a deck out of the bay's sill with a warning band
    along each edge. It stands a little proud of the bay's floor, which it slides over."""
    plate, steel = style.material("spine"), style.material("vane_frame")
    f, n, top = spec.face_z, spec.tongue_m, 0.06
    tongue = box((9.0, 0.9 + top, n), plate, center=(0.0, 0.5 * (top - 0.9), f - 0.5 * n))
    rails = [box((0.5, 0.35, n), steel, center=(x, top + 0.175, f - 0.5 * n)) for x in (-3.0, 3.0)]
    marks: list[Marking] = []
    for side in (-1.0, 1.0):
        marks += kit.hazard_stripes("tongue", (side * 4.1, top, f - 0.5 * n), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (n, 0.8))
    return [("tongue", tongue), ("tongue_rails", kit.join(rails))], marks


def hatch(spec: RapidSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The armored hatch, shut, hanging from its top edge: a grey slab with a raised middle panel in a warning border, two
    recessed round ports over the orange "H1", placards, and four heavy brackets along the top edge."""
    hull, plate, dark, steel, mach = (style.material(k) for k in ("drum_grey", "spine", "recess", "vane_frame", "machinery"))
    w, h, z = spec.mouth_w, spec.mouth_h, spec.face_z
    slab = box((w - 0.2, h - 0.2, 0.5), hull, center=(0.0, 0.5 * h, z - 0.25))
    panel_w, panel_h, panel_y = 7.4, 6.6, 0.5 * h - 0.4
    panel = box((panel_w, panel_h, 0.18), hull, center=(0.0, panel_y, z - 0.59))
    side_panels = kit.mirror_x(box((2.6, 6.0, 0.12), plate, center=(5.9, panel_y, z - 0.56)))
    ports = []
    for x in (-1.9, 1.9):
        at = (x, panel_y + 1.7, z - 0.68)
        ports.append(kit.turned([(0.0, 0.0), (0.0, 0.95), (0.12, 0.95), (0.12, 0.7), (0.3, 0.7), (0.3, 0.0)], [steel, steel, steel, dark, dark],
                                at=(at[0], at[1], z - 0.8)))
    foot = box((panel_w, 0.5, 0.3), dark, center=(0.0, panel_y - 0.5 * panel_h - 0.6, z - 0.62))
    brackets = []
    for x in (-6.2, -2.1, 2.1, 6.2):
        brackets.append(box((1.5, 1.8, 0.7), plate, center=(x, h - 0.7, z - 0.85)))
        brackets.append(kit.bar((x, h - 0.6, z - 1.1), (x, h + 0.45, z - 0.45), 0.7, 0.6, mach))
        brackets.append(kit.cyl((x - 0.6, h + 0.45, z - 0.45), (x + 0.6, h + 0.45, z - 0.45), 0.4, steel, 12))
    front, right, up = (0.0, 0.0, -1.0), (-1.0, 0.0, 0.0), (0.0, 1.0, 0.0)
    marks = kit.hazard_frame("hatch_panel", (0.0, panel_y, z - 0.68), right, up, front, (panel_w, panel_h), 0.45, stripe_m=0.45)
    marks.append(Marking.text("hatch_panel", "H1", (0.0, panel_y - 1.2, z - 0.68), right, up, front, 2.3, kit.STENCIL_ORANGE, 0.42))
    marks.append(Marking.rect("hatch_panel", (0.0, panel_y + 1.7, z - 0.68), right, up, front, (1.3, 1.1), kit.PLACARD))
    for x in (-5.9, 5.9):
        marks.append(Marking.rect("hatch_sides", (x, panel_y + 0.8, z - 0.62), right, up, front, (1.5, 2.2), kit.PLACARD))
        marks.append(Marking.text("hatch_sides", "KEEP", (x, panel_y + 1.3, z - 0.62), right, up, front, 0.35, kit.DECK_RED))
        marks.append(Marking.text("hatch_sides", "CLEAR", (x, panel_y + 0.7, z - 0.62), right, up, front, 0.35, kit.DECK_RED))
    for x in (-6.2, -2.1, 2.1, 6.2):
        marks.append(Marking.rect("hatch_brackets", (x, h - 0.7, z - 1.2), right, up, front, (1.0, 0.7), kit.PLACARD))
    marks.append(Marking.text("hatch_foot", "KEEP CLEAR", (0.0, panel_y - 0.5 * panel_h - 0.6, z - 0.77), right, up, front, 0.32,
                              kit.STENCIL_ORANGE))
    return [("hatch_slab", slab), ("hatch_panel", panel), ("hatch_sides", side_panels), ("hatch_ports", kit.join(ports)),
            ("hatch_foot", foot), ("hatch_brackets", kit.join(brackets))], marks


def trolley(spec: RapidSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The rail trolley under the turntable: a deck on four bogies, with the turntable's bearing ring."""
    plate, steel, mach = style.material("spine"), style.material("vane_frame"), style.material("machinery")
    deck = box((8.0, 0.8, 8.0), plate, center=(0.0, 1.0, 0.0))
    bogies = [box((1.2, 0.5, 1.8), mach, center=(x, 0.6, z)) for x in (-3.0, 3.0) for z in (-2.6, 2.6)]
    ring = kit.turned([(0.0, 0.0), (0.0, 3.6), (0.3, 3.6), (0.3, 0.0)], steel, (0.0, 1.4, 0.0), 28, kit.Z_TO_Y)
    return [("trolley", kit.join([deck, *bogies, ring]))]


def yoke(spec: RapidSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The turntable and the yoke that carries the gun's trunnions, in the yaw frame (origin on the bearing ring)."""
    grey, steel, mach = style.material("arm_grey"), style.material("vane_frame"), style.material("machinery")
    lift = spec.trunnion_y - 1.7
    table = kit.turned([(0.0, 0.0), (0.0, 3.3), (0.5, 3.3), (0.5, 0.0)], grey, (0.0, 0.0, 0.0), 28, kit.Z_TO_Y)
    arm_x = 0.5 * spec.chassis_w + 0.6
    bar = box((2.0 * arm_x + 0.8, 0.6, 2.6), grey, center=(0.0, 0.8, 0.0))
    arms = kit.mirror_x(kit.join([
        kit.wedge([(-1.3, 1.1), (1.3, 1.1), (0.8, lift + 0.9), (-0.8, lift + 0.9)], 0.7, grey, rotation_y(0.5 * math.pi), (arm_x, 0.0, 0.0)),
        kit.cyl((arm_x - 0.4, lift, 0.0), (arm_x + 0.55, lift, 0.0), 0.8, steel),
        kit.bar((arm_x, 1.1, 1.0), (arm_x, lift - 0.6, 0.2), 0.3, 0.3, mach)]))
    return [("yoke", kit.join([table, bar, arms]))]


def barrel(spec: RapidSpec, style: Style) -> Mesh:
    """One barrel, its muzzle at the origin, running back along +Z: the bulbous dark brake, the long slender tube and the thick
    silver collar at the breech. The red ring is painted on (``gun`` marks it)."""
    silver, dark, bore, tube = (style.material(k) for k in ("vane_frame", "recess", "bay_void", "machinery"))
    r0, n = spec.barrel_radius, spec.barrel_m
    profile = [(0.5, 0.0), (0.5, 0.34), (0.0, 0.34), (0.0, 0.52), (0.25, 0.62), (1.35, 0.62), (1.6, 0.5), (1.9, r0),
               (n - 1.7, r0), (n - 1.7, 0.72), (n - 0.3, 0.72), (n - 0.3, 0.85), (n, 0.85), (n, 0.0)]
    mats = [bore, bore, dark, dark, dark, dark, dark, tube, silver, silver, silver, silver, silver]
    return kit.turned(profile, mats, segments=18)


def drum(spec: RapidSpec, style: Style) -> Mesh:
    """One cooling drum, its front face in the plane z = 0, running back along +Z: a ring of radial slats, dark and metallic in
    turn, round a rotary housing."""
    silver, dark, mach, plate = (style.material(k) for k in ("vane_frame", "recess", "machinery", "spine"))
    rad, depth = spec.drum_radius, 4.4
    shell = kit.turned([(0.0, rad - 0.25), (0.0, rad), (depth, rad), (depth, 0.0)], plate, segments=spec.drum_slats)
    back = kit.turned([(0.35, 0.0), (0.35, rad - 0.25), (0.4, rad - 0.25), (0.4, 0.0)], dark, segments=spec.drum_slats)
    slat_list = []
    step = 2.0 * math.pi / spec.drum_slats
    for k in range(spec.drum_slats):
        inner, outer = 0.95, rad - 0.3
        half_in, half_out = 0.42 * step * inner, 0.42 * step * outer
        slat = kit.wedge([(-half_in, inner), (half_in, inner), (half_out, outer), (-half_out, outer)], 0.14,
                         silver if k % 2 == 0 else dark, rotation_z(k * step), (0.0, 0.0, 0.2 if k % 2 == 0 else 0.26))
        slat_list.append(slat)
    hub = kit.turned([(0.0, 0.0), (0.0, 0.9), (0.5, 0.9), (0.5, 0.0)], mach, (0.0, 0.0, -0.1), 18)
    spokes = [box((0.9, 0.22, 0.16), dark, center=(0.15, y, -0.14)) for y in (-0.4, 0.0, 0.4)]
    spokes.append(box((0.22, 1.0, 0.16), dark, center=(-0.35, 0.0, -0.14)))
    return kit.join([shell, back, *slat_list, hub, *spokes])


def gun(spec: RapidSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The gun in the pitch frame (origin at the trunnion): the plated chassis with its struts and lifting eyes, the two drums,
    the trunnion pins and the four barrels, each brake with its red ring."""
    hull, plate, steel, dark, mach = (style.material(k) for k in ("drum_grey", "spine", "vane_frame", "recess", "machinery"))
    w, h, d = spec.chassis_w, spec.chassis_h, spec.chassis_d
    core = box((w - 0.6, h - 1.2, d), hull, center=(0.0, 0.0, 0.0))
    rims = [box((w, 0.6, d + 0.2), plate, center=(0.0, y, 0.0)) for y in (-0.5 * h + 0.3, 0.5 * h - 0.3)]
    block = box((2.0 * spec.barrel_dx + 2.0, 2.0 * spec.barrel_dy + 1.9, 0.5), plate, center=(0.0, 0.0, -0.5 * d - 0.25))
    struts = []
    for x in (-0.5 * w + 0.3, -2.9, 2.9, 0.5 * w - 0.3):
        struts.append(box((0.3, h - 1.2, 0.3), mach, center=(x, 0.0, -0.5 * d - 0.15)))
    eyes = []
    for x in (-2.4, 2.4):  # the lifting eyes on the roof
        eyes.append(kit.pipe(np.array([(x - 0.9, 0.5 * h, 0.0), (x - 0.9, 0.5 * h + 0.5, 0.0), (x - 0.5, 0.5 * h + 0.85, 0.0), (x + 0.5, 0.5 * h + 0.85, 0.0),
                                       (x + 0.9, 0.5 * h + 0.5, 0.0), (x + 0.9, 0.5 * h, 0.0)]), 0.14, mach, 8))
    roof = [box((1.6, 0.5, 2.2), plate, center=(x, 0.5 * h + 0.25, 0.6)) for x in (-4.6, 0.0, 4.6)]
    breech = box((w - 3.0, h - 2.2, 0.9), dark, center=(0.0, 0.0, 0.5 * d + 0.45))
    pins = kit.mirror_x(kit.cyl((0.5 * w, 0.0, 0.0), (0.5 * w + 0.45, 0.0, 0.0), 0.6, steel))
    one_drum = drum(spec, style)
    drums = kit.join([one_drum.translated((x, 0.0, -0.5 * d - 0.9)) for x in (-spec.drum_dx, spec.drum_dx)])
    one = barrel(spec, style)
    barrels = kit.join([one.translated(m) for m in spec.pitch_muzzles()])
    lift = np.array([0.0, spec.trunnion_y, 0.0])
    marks = [Marking.band("barrels", tuple(np.asarray(m) + lift), (0.0, 0.0, 1.0), 0.85, 0.3, kit.BAND_RED) for m in spec.pitch_muzzles()]
    return [("chassis", kit.join([core, *rims, block, breech, pins])), ("chassis_fittings", kit.join([*struts, *eyes, *roof])),
            ("drums", drums), ("barrels", barrels)], marks


def fan(spec: RapidSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The shield behind the breech, about its hub: a half circle of long armor plates, each lapping the next."""
    hull, steel = style.material("drum_grey"), style.material("vane_frame")
    plates = []
    span = math.pi / spec.fan_plates
    for k in range(spec.fan_plates):
        a = -0.5 * math.pi + (k + 0.5) * span
        inner, outer = 2.2, spec.fan_radius
        half_in, half_out = 0.5 * span * inner, 0.62 * span * outer
        plate = kit.wedge([(-half_in, inner), (half_in, inner), (half_out, outer - 0.5), (0.0, outer), (-half_out, outer - 0.5)], 0.16, hull,
                          rotation_z(a) @ rotation_y(0.12), (0.0, 0.0, 0.0))
        plates.append(plate.translated((0.0, 0.0, 0.05 * (k % 2))))
    hub = kit.turned([(0.0, 0.0), (0.0, 2.4), (0.3, 2.4), (0.3, 0.0)], steel, (0.0, 0.0, -0.1), 20)
    return [("fan", kit.join([*plates, hub]))]


def rig(spec: RapidSpec = DEFAULT_SPEC) -> Rig:
    style = kit.fine_style(1.8)
    bay, bay_marks = housing(spec, style)
    door, door_marks = hatch(spec, style)
    barrels, gun_marks = gun(spec, style)
    deck, deck_marks = sled(spec, style)
    yaw_at = (0.0, 1.7, 0.0)
    trunnion = (0.0, spec.trunnion_y - yaw_at[1], 0.0)
    lift = (0.0, spec.trunnion_y, 0.0)
    fan_at = (0.0, spec.trunnion_y, 0.5 * spec.chassis_d + 1.0)
    hinge_at = (0.0, spec.mouth_h + 0.45, spec.face_z - 0.45)
    nodes = (
        Node("housing", tuple(bay), markings=tuple(bay_marks)),
        Node("hatch", tuple(door), origin=hinge_at, motion=kit.hinge((1.0, 0.0, 0.0), 0.0, 100.0, (0.0, 0.4)), markings=tuple(door_marks)),
        Node("sled", tuple(deck), motion=kit.slide((0.0, 0.0, spec.tongue_m + 0.6), (0.2, 0.6)), markings=tuple(deck_marks)),
        Node(CARRIAGE, tuple(trolley(spec, style)), motion=kit.slide((0.0, 0.0, spec.slide_m), (0.3, 0.85))),
        Node(YAW, tuple((n, m.translated(yaw_at)) for n, m in yoke(spec, style)), CARRIAGE, yaw_at),
        Node(PITCH, tuple((n, m.translated(lift)) for n, m in barrels), YAW, lift, markings=tuple(gun_marks)),
        Node("fan", tuple((n, m.translated(fan_at)) for n, m in fan(spec, style)), PITCH, fan_at,
             motion=kit.scale((0.12, 0.12, 1.0), (0.75, 1.0))),
    )
    return kit.sized(Rig(ASSET_ID, GENERATOR_VERSION, nodes, trunnion, spec.pitch_muzzles(), volley=1, deploy_s=spec.deploy_s,
               traverse_deg=100.0, arc_deg=200.0, muzzle_radius_m=0.6, atlas_px=2048, panel_m=1.8,
               extra={"bay": {"mouth": "front", "inside_m": [spec.mouth_w, spec.mouth_h, round(spec.bay_d, 3)], "face_z": spec.face_z}}))


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the gun into ``ctx.out_dir``. Option: ``model_atlas_px`` (default 2 048)."""
    return kit.build_rig(ctx, rig())

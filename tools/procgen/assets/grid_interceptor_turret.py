"""``grid_interceptor_turret``: the defense grid's interceptor, an original model after written notes on the show's
interceptors: a heavy quad-tube energy turret stowed under a two-leaf hull hatch that folds down into its bay, which an
elevator lifts out of the bay while the weapon cradle, stowed pointing straight up, pitches forward onto the horizontal.

The cradle is a boxy armored hull with a sloped front shield and louvered vents, flanked by four thick emitter barrels, two
stacked on each side, each with a silver collar, a red band and a dark recessed lens, tapering back into square housings behind
the pivot. It lifts between two A-frame uprights, each with a hydraulic strut, on a turntable on a ribbed platform over an open
lattice. Built from primitives, never traced.

Frame and rig: ``parts/grid_turret_kit.py``. The bay opens toward +Y; the hull's skin is y = 0 and the bay lies below it. Nodes:
``housing`` (the bay, its rim and apron), ``hatch_left`` and ``hatch_right`` (the leaves, hinged along the opening's sides,
folding down inside it), ``carriage`` (the elevator platform and lattice), ``yaw`` (the turntable and A-frames) and ``pitch`` (the cradle).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, box, rotation_x, rotation_y
from ..core.markings import Marking
from ..parts import grid_turret_kit as kit
from ..parts.grid_turret_kit import CARRIAGE, PITCH, YAW, Node, Rig
from ..styles import Style

ASSET_ID = "grid_interceptor_turret"
GENERATOR_VERSION = 3


@dataclass(frozen=True)
class InterceptorSpec:
    """Sizes in metres, in the mount's frame (the pitch frame for the cradle: z along the barrels, negative ahead)."""

    barrel_dx: float = 3.9
    barrel_dy: float = 2.3
    barrel_radius: float = 1.6
    front_z: float = -6.0  # the lenses
    rear_z: float = 4.0  # the back of the square housings
    hull_w: float = 4.6
    hull_h: float = 4.4
    trunnion_up: float = 5.0  # above the platform
    platform_y: float = -0.5  # the platform's top once raised
    bay_x: float = 15.0  # the bay's opening
    bay_z: float = 11.0
    lattice_m: float = 4.0
    wall_m: float = 1.0
    apron_m: float = 3.0  # the deck plate round the rim
    deploy_s: float = 2.0

    @property
    def rise_m(self) -> float:
        """How far the platform rises: stowed, the upright barrels' lenses sit just under the hatch."""
        return self.platform_y + self.trunnion_up - self.front_z + 0.6

    @property
    def bay_depth(self) -> float:
        return self.rise_m - self.platform_y + self.lattice_m + 0.9

    def pitch_muzzles(self) -> tuple[tuple[float, float, float], ...]:
        """The lenses in the pitch frame in firing order, one barrel a shot: seen from in front, the left side's top then
        its bottom, then the right side's."""
        return tuple((x, y, self.front_z) for x in (self.barrel_dx, -self.barrel_dx) for y in (self.barrel_dy, -self.barrel_dy))


DEFAULT_SPEC = InterceptorSpec()


def housing(spec: InterceptorSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The bay: its shaft, the raised rim with its warning border, the apron round it with red deck markings, and the guide
    columns down the shaft's corners."""
    hull, plate, dark, steel = (style.material(k) for k in ("drum_grey", "spine", "bay_dark", "vane_frame"))
    bx, bz, depth = spec.bay_x, spec.bay_z, spec.bay_depth
    shell = kit.open_box((bx, depth, bz), spec.wall_m, hull, dark, 1, 1.0, (0.0, -0.5 * depth, 0.0))
    a = spec.apron_m
    apron = []
    for sign in (-1.0, 1.0):
        apron.append(box((bx + 2.0 * a, 0.3, a - spec.wall_m), plate, center=(0.0, -0.15, sign * (0.5 * bz + 0.5 * (a + spec.wall_m)))))
        apron.append(box((a - spec.wall_m, 0.3, bz + 2.0 * spec.wall_m), plate, center=(sign * (0.5 * bx + 0.5 * (a + spec.wall_m)), -0.15, 0.0)))
    rim = []
    for sign in (-1.0, 1.0):
        rim.append(box((bx + 1.6, 0.4, 0.8), hull, center=(0.0, 0.2, sign * (0.5 * bz + 0.4))))
        rim.append(box((0.8, 0.4, bz), hull, center=(sign * (0.5 * bx + 0.4), 0.2, 0.0)))
    guides = [box((0.6, depth - 0.5, 0.6), steel, center=(sx * (0.5 * bx - 0.3), -0.5 * depth, sz * (0.5 * bz - 0.3))) for sx in (-1.0, 1.0)
              for sz in (-1.0, 1.0)]
    up, right, ahead = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, -1.0)
    marks: list[Marking] = []
    for sign in (-1.0, 1.0):
        marks += kit.hazard_stripes("bay_rim", (0.0, 0.4, sign * (0.5 * bz + 0.4)), right, ahead, up, (bx + 1.6, 0.8), 0.5)
        marks += kit.hazard_stripes("bay_rim", (sign * (0.5 * bx + 0.4), 0.4, 0.0), right, ahead, up, (0.8, bz), 0.5)
    front_z = -(0.5 * bz + 0.5 * (a + spec.wall_m))
    marks.append(Marking.text("bay_apron", "CLEAR", (-3.4, 0.0, front_z), right, ahead, up, 1.0, kit.DECK_RED))
    marks.append(Marking.rect("bay_apron", (3.0, 0.0, front_z), right, ahead, up, (4.2, 0.35), kit.DECK_RED))
    marks.append(Marking.rect("bay_apron", (5.3, 0.0, front_z), right, ahead, up, (0.35, 1.3), kit.DECK_RED))
    return [("bay", shell), ("bay_apron", kit.join(apron)), ("bay_rim", kit.join(rim)), ("bay_guides", kit.join(guides))], marks


def hatch(spec: InterceptorSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[tuple[str, Mesh]], list[Marking]]:
    """The hatch, shut: two grey leaves meeting over the opening's middle, each with a low panel and a warning band, hinged
    along the opening's long sides just inside its edge. They fold down into the bay against its side walls, so the opening
    stays flush with the deck and nothing stands up. Returns the left leaf's parts, the right leaf's and the markings."""
    hull, plate = style.material("drum_grey"), style.material("spine")
    bx, bz = spec.bay_x, spec.bay_z
    half = 0.5 * bx - 0.15
    leaves = []
    for side in (-1.0, 1.0):
        tag = "l" if side < 0.0 else "r"
        slab = box((half, 0.45, bz - 0.1), hull, center=(side * (0.05 + 0.5 * half), 0.2, 0.0))
        panel = box((half - 2.0, 0.1, bz - 4.5), plate, center=(side * (0.05 + 0.5 * half), 0.47, -0.6))
        leaves.append([(f"hatch_slab_{tag}", slab), (f"hatch_panel_{tag}", panel)])
    up, right, ahead = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, -1.0)
    marks = []
    for side in (-1.0, 1.0):
        tag = "l" if side < 0.0 else "r"
        x = side * (0.05 + 0.5 * half)
        marks += kit.hazard_stripes(f"hatch_panel_{tag}", (x, 0.52, -0.5 * (bz - 4.5) - 0.2), right, ahead, up, (half - 2.0, 0.8), 0.45)
    marks.append(Marking.rect("hatch_panel_r", (2.9, 0.52, 0.6), right, ahead, up, (4.0, 1.6), kit.HAZARD_YELLOW))
    marks.append(Marking.text("hatch_panel_r", "I5", (2.9, 0.52, 0.6), right, ahead, up, 1.1, kit.HAZARD_BLACK))
    marks.append(Marking.rect("hatch_slab_l", (-0.5 * bx + 1.0, 0.425, 0.0), right, ahead, up, (0.3, bz - 3.0), kit.DECK_RED))
    return leaves[0], leaves[1], marks


# Where each leaf's hinge runs (along z) and how far it turns to hang down inside the bay: the left leaf (x < 0) turns about +z by
# -90 degrees, the right by +90.
def leaf_hinges(spec: InterceptorSpec) -> tuple[tuple[tuple[float, float, float], float], ...]:
    x = 0.5 * spec.bay_x - 0.3
    return (((-x, 0.2, 0.0), -90.0), ((x, 0.2, 0.0), 90.0))


def elevator(spec: InterceptorSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The elevator: the ribbed platform, and under it the open lattice, cross-braced on every side."""
    plate, steel, mach = style.material("spine"), style.material("vane_frame"), style.material("machinery")
    px, pz, top = spec.bay_x - 1.4, spec.bay_z - 1.4, spec.platform_y
    deck = box((px, 0.5, pz), plate, center=(0.0, top - 0.25, 0.0))
    ribs = kit.slats((px - 1.0, 0.12, pz - 1.0), 14, 2, steel, (0.0, top + 0.06, 0.0), gap=0.55)
    lattice = []
    y0, y1 = top - 0.5 - spec.lattice_m, top - 0.5
    hx, hz = 0.5 * px - 0.4, 0.5 * pz - 0.4
    corners = [(-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)]
    for k, (x, z) in enumerate(corners):
        nx, nz = corners[(k + 1) % 4]
        lattice.append(kit.bar((x, y0, z), (x, y1, z), 0.4, 0.4, steel))
        lattice.append(kit.bar((x, y0, z), (nx, y0, nz), 0.35, 0.35, steel))
        mx, mz = 0.5 * (x + nx), 0.5 * (z + nz)
        lattice.append(kit.bar((x, y0, z), (mx, y1, mz), 0.24, 0.24, mach))
        lattice.append(kit.bar((nx, y0, nz), (mx, y1, mz), 0.24, 0.24, mach))
    return [("platform", kit.join([deck, ribs])), ("lattice", kit.join(lattice))]


def uprights(spec: InterceptorSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The turntable and the two A-frame uprights with their pivot cylinders and hydraulic struts, in the yaw frame (origin on
    the platform)."""
    grey, steel, mach, dark = (style.material(k) for k in ("arm_grey", "vane_frame", "machinery", "recess"))
    t = spec.trunnion_up
    x0 = spec.barrel_dx + spec.barrel_radius + 0.5
    table = kit.turned([(0.0, 0.0), (0.0, 4.6), (0.4, 4.6), (0.4, 3.9), (0.7, 3.9), (0.7, 0.0)], [steel, steel, grey, grey, grey],
                       (0.0, 0.0, 0.0), 28, kit.Z_TO_Y)
    beam = box((2.0 * x0 + 1.2, 0.6, 2.4), grey, center=(0.0, 0.95, 0.0))
    side = []
    for z in (-2.6, 2.6):  # the A's two legs
        side.append(kit.bar((x0, 0.7, z), (x0, t, 0.0), 0.7, 0.5, grey))
    side.append(kit.bar((x0, 0.45 * t, -1.5), (x0, 0.45 * t, 1.5), 0.5, 0.4, grey))
    side.append(box((0.9, 0.6, 6.4), grey, center=(x0, 0.95, 0.0)))
    side.append(kit.cyl((x0 - 0.55, t, 0.0), (x0 + 0.55, t, 0.0), 0.9, steel, 18))
    # The hydraulic strut: a dark cylinder from the frame's foot and a bright rod up to the pivot cylinder.
    foot, head = np.array((x0 + 0.5, 0.9, 2.4)), np.array((x0 + 0.5, t - 0.3, 0.5))
    mid = foot + 0.55 * (head - foot)
    side.append(kit.cyl(foot, mid, 0.3, dark, 12))
    side.append(kit.cyl(mid, head, 0.16, steel, 10))
    return [("turntable", kit.join([table, beam])), ("a_frames", kit.mirror_x(kit.join(side)))]


def emitter(spec: InterceptorSpec, style: Style) -> Mesh:
    """One emitter barrel, its lens at the origin, running back along +Z: the dark recessed lens in a rim, the silver collar,
    the thick barrel (its red band painted on) and the taper into the square housing behind the pivot."""
    silver, dark, lens, grey, plate = (style.material(k) for k in ("vane_frame", "recess", "bay_void", "arm_grey", "spine"))
    rad = spec.barrel_radius
    length = spec.rear_z - spec.front_z
    profile = [(0.7, 0.0), (0.7, rad - 0.42), (0.0, rad - 0.3), (0.0, rad), (0.35, rad), (0.35, rad + 0.1), (1.1, rad + 0.1), (1.1, rad),
               (0.5 * length, rad), (0.58 * length, rad - 0.35), (0.58 * length, 0.0)]
    mats = [lens, dark, dark, dark, silver, silver, silver, grey, grey, grey]
    tube = kit.turned(profile, mats, segments=24)
    back = box((1.9 * rad * 0.8, 1.9 * rad * 0.8, 0.42 * length), plate, center=(0.0, 0.0, 0.79 * length))
    greebles = [box((0.5, 0.6, 1.4), grey, center=(0.0, 0.8 * rad, 0.74 * length)), box((0.7, 0.4, 0.9), silver, center=(0.3, -0.8 * rad, 0.86 * length))]
    return kit.join([tube, back, *greebles])


def cradle(spec: InterceptorSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[Marking]]:
    """The cradle in the pitch frame (origin at the trunnion): the armored hull with its sloped front shield and louvered vents,
    the trunnion axle, the arms out to the barrels and the four emitters."""
    hull, plate, steel, dark = (style.material(k) for k in ("drum_grey", "spine", "vane_frame", "recess"))
    w, h = spec.hull_w, spec.hull_h
    z0, z1 = spec.front_z + 1.6, spec.rear_z - 0.8
    side = np.array([(z0 - 1.6, -0.5 * h), (z1, -0.5 * h), (z1, 0.5 * h), (z0 + 1.6, 0.5 * h), (z0 - 1.6, -0.5 * h + 1.3)])
    body = kit.wedge(side, w, hull, rotation_y(-0.5 * math.pi))
    vents = []
    for k in range(5):
        vents.append(box((w - 1.2, 0.12, 0.5), dark, center=(0.0, 0.5 * h + 0.05, z0 + 2.6 + 0.9 * k)).transformed(rotation_x(0.0), (0.0, 0.0, 0.0)))
    louvers = kit.mirror_x(kit.slats((0.1, 1.6, 3.0), 6, 2, dark, (0.5 * w + 0.05, 0.0, -0.8), gap=0.5))
    axle = kit.cyl((-spec.barrel_dx - spec.barrel_radius - 0.5, 0.0, 0.0), (spec.barrel_dx + spec.barrel_radius + 0.5, 0.0, 0.0), 0.6, steel, 18)
    arms = kit.mirror_x(kit.join([box((spec.barrel_dx - 0.5 * w, 1.2, 2.6), plate, center=(0.5 * (spec.barrel_dx + 0.5 * w), 0.0, 0.3)),
                                  box((0.9, 2.0 * spec.barrel_dy, 2.2), plate, center=(spec.barrel_dx, 0.0, 0.6))]))
    one = emitter(spec, style)
    emitters = kit.join([one.translated(m) for m in spec.pitch_muzzles()])
    return [("cradle", kit.join([body, axle, arms])), ("cradle_vents", kit.join([*vents, louvers])), ("emitters", emitters)], []


def rig(spec: InterceptorSpec = DEFAULT_SPEC) -> Rig:
    style = kit.fine_style(1.8)
    bay, bay_marks = housing(spec, style)
    left, right, door_marks = hatch(spec, style)
    (left_at, left_deg), (right_at, right_deg) = leaf_hinges(spec)
    head, _ = cradle(spec, style)
    yaw_at = (0.0, spec.platform_y, 0.0)
    trunnion = (0.0, spec.trunnion_up, 0.0)
    lift = (0.0, spec.platform_y + spec.trunnion_up, 0.0)
    band_marks = [Marking.band("emitters", tuple(np.asarray(m) + np.asarray(lift)), (0.0, 0.0, 1.0), 1.75, 0.45, kit.BAND_RED)
                  for m in spec.pitch_muzzles()]
    nodes = (
        Node("housing", tuple(bay), markings=tuple(bay_marks)),
        Node("hatch_left", tuple(left), origin=left_at, motion=kit.hinge((0.0, 0.0, 1.0), 0.0, left_deg, (0.0, 0.35)),
             markings=tuple(m for m in door_marks if m.part.endswith("_l"))),
        Node("hatch_right", tuple(right), origin=right_at, motion=kit.hinge((0.0, 0.0, 1.0), 0.0, right_deg, (0.0, 0.35)),
             markings=tuple(m for m in door_marks if m.part.endswith("_r"))),
        Node(CARRIAGE, tuple(elevator(spec, style)), motion=kit.slide((0.0, -spec.rise_m, 0.0), (0.3, 0.9))),
        Node(YAW, tuple((n, m.translated(yaw_at)) for n, m in uprights(spec, style)), CARRIAGE, yaw_at),
        Node(PITCH, tuple((n, m.translated(lift)) for n, m in head), YAW, lift, markings=tuple(band_marks)),
    )
    return kit.apart(kit.sized(Rig(ASSET_ID, GENERATOR_VERSION, nodes, trunnion, spec.pitch_muzzles(), volley=1, deploy_s=spec.deploy_s,
               park_elevation_deg=90.0, unpark_at=0.7, arc_deg=200.0, muzzle_radius_m=spec.barrel_radius - 0.4,
               lenses=spec.pitch_muzzles(), atlas_px=2048, panel_m=1.8,
               extra={"bay": {"mouth": "top", "inside_m": [spec.bay_x, round(spec.bay_depth, 3), spec.bay_z]}})))


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the turret into ``ctx.out_dir``. Option: ``model_atlas_px`` (default 2 048)."""
    return kit.build_rig(ctx, rig())

"""``grid_small_turret``: the defense grid's small turret, an original model after written notes on the show's recessed
twin turrets: a pair of quad-barrel gun heads in a dark bay behind a shutter, which slide forward to the bay's mouth to fire.

Each head is a rectangular housing with a comb of cooling fins under it and four barrels in a 2 x 2 square, every barrel with a
wide collar at the housing's face and a toothed crown round its muzzle. It lifts in a C-shaped yoke that turns on a post, on a
blocky pedestal with a recessed panel in its front and a triangular cheek plate each side. Both pedestals ride one sled on the
bay's floor rails. Built from primitives, never traced.

Frame and rig: ``parts/grid_turret_kit.py``. The bay opens toward -Z; its floor is y = 0 and its mouth the plane z = 0, where the
heads' posts stand once deployed. Nodes: ``housing`` (the bay), ``shutter_1`` to ``shutter_3`` (the cover's slats, which rise
into the header), ``carriage`` (the sled and pedestals), and per head ``yaw`` (post and yoke) and ``pitch`` (the gun head).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, box, rotation_x, rotation_y
from ..parts import grid_turret_kit as kit
from ..parts.grid_turret_kit import CARRIAGE, PITCH, YAW, Node, Rig
from ..styles import Style

ASSET_ID = "grid_small_turret"
GENERATOR_VERSION = 3


@dataclass(frozen=True)
class SmallSpec:
    """Sizes in metres, in the mount's frame."""

    bay_w: float = 22.0  # the bay's inside
    bay_h: float = 9.0
    bay_d: float = 13.0
    header_m: float = 3.6  # the space over the mouth the shutter rises into
    wall_m: float = 1.0
    head_dx: float = 5.5  # each head's post off the centre plane
    post_y: float = 2.7  # the pedestals' top, where the posts turn
    trunnion_up: float = 3.7  # the trunnion above the post's foot
    head_w: float = 4.4
    head_h: float = 3.4
    head_front_z: float = -1.6
    head_back_z: float = 2.0
    barrel_dx: float = 1.0
    barrel_dy: float = 0.8
    barrel_radius: float = 0.4
    muzzle_z: float = -7.0
    slide_m: float = 9.0  # how far back the sled waits, from the mouth
    run_out: float = 2.5  # how far ahead of the mouth the deployed posts stand, so a head turned square to the bay clears the hull
    teeth: int = 9
    deploy_s: float = 2.4

    def heads(self) -> tuple[tuple[float, float, float], ...]:
        """Each head's post on the carriage: the turret's left first."""
        return ((-self.head_dx, self.post_y, 0.0), (self.head_dx, self.post_y, 0.0))

    def pitch_muzzles(self) -> tuple[tuple[float, float, float], ...]:
        """One head's muzzles in its pitch frame in firing order: seen from in front, the left pair (top, bottom), then the
        right pair."""
        return tuple((x, y, self.muzzle_z) for x in (self.barrel_dx, -self.barrel_dx) for y in (self.barrel_dy, -self.barrel_dy))


DEFAULT_SPEC = SmallSpec()


def housing(spec: SmallSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The bay: its walls, the header plate over the mouth, the ceiling with its row of hanging housings, a bent pipe in each
    upper corner, stepped blocks on the back wall and the floor's rails."""
    hull, plate, dark, void, mach, steel = (style.material(k) for k in ("drum_grey", "spine", "bay_dark", "bay_void", "machinery",
                                                                       "vane_frame"))
    w, h, d, top = spec.bay_w, spec.bay_h, spec.bay_d, spec.bay_h + spec.header_m
    shell = kit.open_box((w, top, d), spec.wall_m, hull, dark, 2, -1.0, (0.0, 0.5 * top, 0.5 * d))
    header = box((w, spec.header_m, 0.6), hull, center=(0.0, h + 0.5 * spec.header_m, 0.3))
    lip = box((w + 2.0 * spec.wall_m, 0.5, 0.5), plate, center=(0.0, h + 0.1, -0.25))
    ceiling = box((w, 0.4, d - 1.8), dark, center=(0.0, h + 0.2, 1.8 + 0.5 * (d - 1.8)))
    hung = []
    for k in range(4):  # the row of bevelled housings under the overhang
        x = (k - 1.5) * 4.6
        hung.append(kit.wedge([(-1.9, 0.0), (1.9, 0.0), (1.5, -0.7), (-1.5, -0.7)], 2.4, plate, at=(x, h, 3.2)))
        hung.append(box((1.6, 0.12, 1.2), void, center=(x, h - 0.72, 3.2)))
    pipes = []
    for side in (-1.0, 1.0):
        x = side * 0.5 * w
        pipes.append(box((1.2, 1.6, 1.6), plate, center=(x - side * 0.6, 6.6, 5.4)))
        bend = kit.arc((x - side * 1.2, 8.6, 5.4), (x - side * 1.2, 6.6, 5.4), (x - side * 3.2, 8.6, 5.4))
        pipes.append(kit.pipe(np.vstack([bend, [[x - side * 3.2, 9.0, 5.4]]]), 0.42, mach))
    blocks = []
    for k, (x, y, sx, sy) in enumerate([(-7.5, 2.4, 4.0, 3.2), (-2.0, 4.6, 3.4, 5.0), (3.4, 2.0, 3.0, 2.6), (7.8, 5.2, 3.6, 4.4), (0.6, 7.6, 6.0, 1.4)]):
        blocks.append(box((sx, sy, 0.5 + 0.25 * (k % 3)), plate, center=(x, y, d - 0.25 - 0.125 * (k % 3))))
    rails = [box((0.5, 0.3, d - 0.6), steel, center=(x, 0.15, 0.5 * d)) for x in (-7.5, -3.5, 3.5, 7.5)]
    return [("bay", shell), ("bay_front", kit.join([header, lip])), ("bay_fittings", kit.join([ceiling, *hung, *blocks])),
            ("bay_pipes", kit.join(pipes)), ("bay_rails", kit.join(rails))]


def shutter(spec: SmallSpec, style: Style) -> list[tuple[str, Mesh, tuple[float, float, float], float]]:
    """The cover's slats, top first, shut: each ``(name, mesh, its middle, how far it rises)``. They lap like clapboard, the
    lower ones further in, so they stack in the header."""
    plate, steel = style.material("spine"), style.material("vane_frame")
    slat_h = spec.bay_h / 3.0
    out = []
    for k in range(3):
        at = (0.0, spec.bay_h - (k + 0.5) * slat_h, 0.85 + 0.3 * k)
        slab = box((spec.bay_w - 0.1, slat_h + 0.2, 0.22), plate, center=at)
        ribs = [box((spec.bay_w - 0.1, 0.25, 0.1), steel, center=(0.0, at[1] + dy, at[2] - 0.16)) for dy in (-0.9, 0.9)]
        rise = spec.bay_h + 0.5 * spec.header_m - at[1]
        out.append((f"shutter_{k + 1}", kit.join([slab, *ribs]), at, rise))
    return out


def carriage(spec: SmallSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The sled with its segmented rail and the two pedestals: each a blocky column with a recessed panel in its front and a
    triangular cheek plate angled out from each side."""
    plate, grey, dark, steel, pink = (style.material(k) for k in ("spine", "arm_grey", "recess", "vane_frame", "cargo"))
    sled = box((2.0 * spec.head_dx + 6.0, 0.4, 5.0), plate, center=(0.0, 0.5, 1.0))
    runners = [box((0.9, 0.2, 5.0), steel, center=(x, 0.4, 1.0)) for x in (-7.5, -3.5, 3.5, 7.5)]
    segments = [box((1.1, 0.5, 0.9), pink, center=(x, 0.95, -1.0)) for x in np.arange(-0.5 * (2.0 * spec.head_dx + 4.8), 0.5 * (2.0 * spec.head_dx + 4.8) + 0.1, 1.5)]
    pedestals = []
    col_h = spec.post_y - 0.7
    for side in (-1.0, 1.0):
        x = side * spec.head_dx
        pedestals.append(box((2.6, col_h, 2.6), grey, center=(x, 0.7 + 0.5 * col_h, 0.0)))
        pedestals.append(box((1.5, col_h - 0.7, 0.1), dark, center=(x, 0.7 + 0.5 * col_h, -1.31)))  # the recessed front panel
        pedestals.append(box((1.9, col_h - 0.3, 0.12), steel, center=(x, 0.7 + 0.5 * col_h, -1.26)).translated((0.0, 0.0, 0.03)))
        for flank in (-1.0, 1.0):  # a cheek plate leaning out from each side
            cheek = kit.wedge([(-1.3, 0.0), (1.3, 0.0), (0.0, col_h)], 0.25, plate, rotation_y(0.5 * math.pi) @ rotation_x(flank * 0.35))
            pedestals.append(cheek.translated((x + flank * 1.75, 0.7, 0.0)))
        pedestals.append(box((3.0, 0.3, 3.0), steel, center=(x, spec.post_y - 0.15, 0.0)))
    return [("sled", kit.join([sled, *runners])), ("sled_rail", kit.join(segments)), ("pedestals", kit.join(pedestals))]


def yoke(spec: SmallSpec, style: Style) -> list[tuple[str, Mesh]]:
    """One head's post and C-shaped trunnion bracket, in the yaw frame (origin at the post's foot)."""
    grey, steel = style.material("arm_grey"), style.material("vane_frame")
    post = kit.cyl((0.0, 0.0, 0.0), (0.0, 0.7, 0.0), 0.55, steel)
    arm_x = 0.5 * spec.head_w + 0.5
    bar = box((2.0 * arm_x + 0.4, 0.5, 1.6), grey, center=(0.0, 0.95, 0.0))
    cheeks = kit.mirror_x(kit.join([
        kit.wedge([(-0.8, 1.2), (0.8, 1.2), (0.55, spec.trunnion_up + 0.7), (-0.55, spec.trunnion_up + 0.7)], 0.4, grey,
                  rotation_y(0.5 * math.pi), (arm_x, 0.0, 0.0)),
        kit.cyl((arm_x - 0.25, spec.trunnion_up, 0.0), (arm_x + 0.35, spec.trunnion_up, 0.0), 0.6, steel)]))
    return [("yoke", kit.join([post, bar, cheeks]))]


def barrel(spec: SmallSpec, style: Style) -> Mesh:
    """One barrel along -Z in the pitch frame's depth: the wide collar at the housing's face, a dark ribbed sleeve, the tube, and
    the muzzle with its bore and its crown of triangular teeth."""
    steel, dark, bore, mach = (style.material(k) for k in ("vane_frame", "recess", "bay_void", "machinery"))
    r0 = spec.barrel_radius
    length = spec.head_front_z - spec.muzzle_z
    # (distance back from the muzzle, radius), front to back.
    profile = [(0.25, 0.0), (0.25, 0.28), (0.0, 0.28), (0.0, r0 + 0.1), (0.3, r0 + 0.1), (0.3, r0)]
    mats = [bore, bore, steel, steel, steel]
    d = 0.3
    for _ in range(4):  # rings down the tube
        profile += [(d + 0.55, r0), (d + 0.55, r0 + 0.06), (d + 0.7, r0 + 0.06), (d + 0.7, r0)]
        mats += [mach, steel, steel, steel]
        d += 0.7
    profile += [(length - 2.1, r0), (length - 2.1, r0 + 0.14), (length - 0.9, r0 + 0.14), (length - 0.9, r0 + 0.26), (length, r0 + 0.26),
                (length, 0.0)]
    mats += [mach, dark, dark, steel, steel, steel]
    tube = kit.turned(profile, mats, segments=18)
    crown = kit.toothed_crown(r0 + 0.08, spec.teeth, 0.24, 0.12, steel)
    return kit.join([tube, crown])


def head(spec: SmallSpec, style: Style) -> list[tuple[str, Mesh]]:
    """One gun head in the pitch frame (origin at the trunnion): the housing, the comb of leaning fins under it, the open frame
    behind it, the trunnion pins and the four barrels."""
    hull, plate, steel, dark, mach = (style.material(k) for k in ("drum_grey", "spine", "vane_frame", "recess", "machinery"))
    w, h = spec.head_w, spec.head_h
    length = spec.head_back_z - spec.head_front_z
    zc = 0.5 * (spec.head_back_z + spec.head_front_z)
    block = box((w, h, length), hull, center=(0.0, 0.0, zc))
    face = box((w - 0.5, h - 0.5, 0.12), plate, center=(0.0, 0.0, spec.head_front_z - 0.06))
    fins = kit.slats((w, 0.55, length), 11, 2, steel, (0.0, -0.5 * h - 0.3, zc), gap=0.5, tilt_rad=-0.5)
    side_panels = kit.mirror_x(box((0.1, h - 1.0, length - 1.0), dark, center=(0.5 * w + 0.05, 0.1, zc)))
    frame = []
    for y in (-0.5 * h + 0.2, 0.5 * h - 0.2):
        for x in (-0.5 * w + 0.2, 0.5 * w - 0.2):
            frame.append(kit.bar((x, y, spec.head_back_z), (x, y, spec.head_back_z + 1.0), 0.25, 0.25, mach))
    frame.append(box((w, 0.25, 0.25), mach, center=(0.0, 0.5 * h - 0.2, spec.head_back_z + 1.0)))
    frame.append(box((w, 0.25, 0.25), mach, center=(0.0, -0.5 * h + 0.2, spec.head_back_z + 1.0)))
    frame.append(kit.bar((-0.5 * w + 0.2, -0.5 * h + 0.2, spec.head_back_z + 1.0), (0.5 * w - 0.2, 0.5 * h - 0.2, spec.head_back_z + 1.0), 0.2, 0.2, mach))
    frame.append(box((1.6, 1.6, 0.8), dark, center=(0.0, 0.0, spec.head_back_z + 0.4)))
    pins = kit.mirror_x(kit.cyl((0.5 * w, 0.0, 0.0), (0.5 * w + 0.3, 0.0, 0.0), 0.45, steel))
    one = barrel(spec, style)
    barrels = kit.join([one.translated(m) for m in spec.pitch_muzzles()])
    return [("head", kit.join([block, face, side_panels, pins])), ("head_fins", fins), ("head_frame", kit.join(frame)),
            ("barrels", barrels)]


def rig(spec: SmallSpec = DEFAULT_SPEC) -> Rig:
    style = kit.fine_style(1.6)
    first = np.asarray(spec.heads()[0])
    trunnion = (0.0, spec.trunnion_up, 0.0)
    # The bay and its shutter stand `run_out` behind the deployed posts; the sled runs out that much further.
    back = (0.0, 0.0, spec.run_out)
    nodes = [Node("housing", tuple((n, m.translated(back)) for n, m in housing(spec, style)))]
    for name, mesh, at, rise in shutter(spec, style):
        nodes.append(Node(name, ((name, mesh.translated(back)),), origin=tuple(np.asarray(at) + np.asarray(back)),
                          motion=kit.slide((0.0, 0.0, 0.0), (0.0, 0.5), (0.0, rise, 0.0))))
    nodes.append(Node(CARRIAGE, tuple(carriage(spec, style)), motion=kit.slide((0.0, 0.0, spec.slide_m + spec.run_out), (0.3, 1.0))))
    # The first head's cuts, drawn again at the second head's post.
    nodes.append(Node(YAW, tuple((n, m.translated(tuple(first))) for n, m in yoke(spec, style)), CARRIAGE, tuple(first)))
    lift = tuple(first + np.asarray(trunnion))
    nodes.append(Node(PITCH, tuple((n, m.translated(lift)) for n, m in head(spec, style)), YAW, lift))
    return kit.apart(kit.sized(Rig(ASSET_ID, GENERATOR_VERSION, tuple(nodes), trunnion, spec.pitch_muzzles(), volley=2, deploy_s=spec.deploy_s,
               heads=spec.heads(), traverse_deg=90.0, arc_deg=340.0, muzzle_radius_m=spec.barrel_radius, atlas_px=2048,
               panel_m=1.6, extra={"bay": {"mouth": "front", "inside_m": [spec.bay_w, spec.bay_h, spec.bay_d], "face_z": spec.run_out}})))


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the turret into ``ctx.out_dir``. Option: ``model_atlas_px`` (default 2 048)."""
    return kit.build_rig(ctx, rig())

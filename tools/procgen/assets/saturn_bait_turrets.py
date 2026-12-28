"""The bait ship's guns (``saturn_4_bait``), both after the defense grid's and built at two fifths of their size.

``saturn_bait_pod_turret``: the twin turret that comes out of a pod's slope. Its two gun heads are the grid's small turret's, four
barrels each, side by side on one turntable, so that they turn together and neither ever fires through the other. Nodes:
``door_fore`` and ``door_aft`` (they slide apart under the pod's skin), ``carriage`` (the elevator platform), ``yaw`` (the
turntable, the yokes and the ammunition housing between them) and ``pitch`` (both heads on one shaft). The bay is the pod's
(``parts/saturn_bait.py``).

``saturn_bait_interceptor``: the grid's interceptor without its bay and hatch, standing on the spine all the time. Nodes: ``yaw``
and ``pitch``.

Frame and rig: ``parts/grid_turret_kit.py``. Numbers are the drawing's; ``sized`` builds them at ``GUN_SIZE``.
"""

from __future__ import annotations

import math
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, box, rotation_y
from ..core.markings import Marking
from ..parts import grid_turret_kit as kit
from ..parts import saturn_bait as bait
from ..parts.grid_turret_kit import CARRIAGE, PITCH, YAW, Node, Rig
from ..styles import Style
from . import grid_interceptor_turret as interceptor
from . import grid_small_turret as small

GENERATOR_VERSION = 1
HEAD = small.SmallSpec()
SPINE_GUN = interceptor.InterceptorSpec(trunnion_up=6.0, rear_z=3.0, platform_y=0.0)  # shorter behind and higher than the grid's: its breech clears its base at every tilt


@dataclass(frozen=True)
class PodTurretSpec:
    """The pod turret's own sizes (drawing meters, the mount's frame)."""

    head_dx: float = 4.0  # each head off the turntable's middle
    post_z: float = 2.05  # the turning axis behind the opening's middle, so the stowed guns fill the bay evenly
    platform_y: float = 0.2  # the platform's top once raised, just over the rim
    trunnion_up: float = 4.4  # above the platform: the heads' breeches clear the turntable at every tilt
    travel: float = 7.05
    platform: tuple[float, float] = (7.3, 5.3)  # half sizes
    door_y: tuple[float, float] = (-0.42, -0.12)  # the leaves' underside and top, inside the pocket
    door_half_x: float = 7.75
    door_z: float = 5.72  # each leaf's length from the seam
    deploy_s: float = 2.4


POD = PodTurretSpec()


def _doors(spec: PodTurretSpec, style: Style) -> tuple[list[tuple[str, Mesh]], list[list[Marking]]]:
    """The two leaves, shut: light plates that meet over the opening's middle, a warning band along the seam."""
    plate, steel = style.material("vane_frame"), style.material("spine")
    y0, y1 = spec.door_y
    half = spec.door_z - 0.03
    leaves, marks = [], []
    up, right = (0.0, 1.0, 0.0), (1.0, 0.0, 0.0)
    for tag, s in (("fore", -1.0), ("aft", 1.0)):
        mid = s * (0.03 + 0.5 * half)
        slab = box((2.0 * spec.door_half_x, y1 - y0 - 0.07, half), steel, center=(0.0, 0.5 * (y0 + y1 - 0.07), mid))
        # Three raised panels on the leaf, so it reads as a door and not as skin.
        width = 2.0 * spec.door_half_x / 3.0
        panels = [box((width - 0.35, 0.11, half - 0.16), plate, center=((k - 1) * width, y1 - 0.055, mid)) for k in range(3)]
        name = f"door_{tag}"
        leaves.append((name, kit.join([slab, *panels])))
        ahead = (0.0, 0.0, -1.0)
        marks.append(kit.hazard_stripes(name, (0.0, y1, s * 0.62), right, ahead, up, (2.0 * spec.door_half_x, 0.95), 0.6, 0.2))
    return leaves, marks


def _platform(spec: PodTurretSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The elevator's platform, ribbed, over a skirt."""
    plate, steel, mach = style.material("spine"), style.material("vane_frame"), style.material("machinery")
    px, pz = (2.0 * v for v in spec.platform)
    top = spec.platform_y
    deck = box((px, 0.3, pz), plate, center=(0.0, top - 0.15, 0.0))
    skirt = box((px - 1.0, 0.24, pz - 1.0), mach, center=(0.0, top - 0.4, 0.0))
    # The tread stops short of the turntable, which stands on the bare deck.
    tread = [box((0.16, 0.08, pz - 0.6), steel, center=(x, top + 0.03, 0.0)) for x in np.arange(-0.5 * px + 0.5, 0.5 * px - 0.4, 0.7) if abs(x) > 3.5]
    return [("platform", kit.join([deck, skirt])), ("platform_tread", kit.join(tread))]


def _yokes(spec: PodTurretSpec, style: Style) -> list[tuple[str, Mesh]]:
    """The turntable, the beam across it with two cheeks to each head, and the housing that feeds them (the yaw node's frame)."""
    grey, steel, dark, plate = (style.material(k) for k in ("arm_grey", "vane_frame", "recess", "spine"))
    table = kit.turned([(0.09, 0.0), (0.09, 3.1), (0.42, 3.1), (0.42, 2.6), (0.5, 2.6), (0.5, 0.0)], [steel, steel, grey, grey, grey], segments=28, rotation=kit.Z_TO_Y)
    arm = 0.5 * HEAD.head_w + 0.5
    beam = box((2.0 * (spec.head_dx + arm) + 0.5, 0.4, 2.2), grey, center=(0.0, 0.62, 0.0))
    top = spec.trunnion_up
    cheeks = []
    for x in (spec.head_dx - arm, spec.head_dx + arm):
        cheeks.append(kit.wedge([(-1.0, 0.75), (1.0, 0.75), (0.6, top + 0.65), (-0.6, top + 0.65)], 0.4, grey, rotation_y(0.5 * math.pi), (x, 0.0, 0.0)))
        cheeks.append(kit.cyl((x - 0.3, top, 0.0), (x + 0.3, top, 0.0), 0.62, steel))
    # The housing between the inner cheeks, low enough for the shaft over it.
    housing = [box((1.5, 2.3, 2.6), plate, center=(0.0, 0.8 + 1.15, 0.0)), box((1.0, 1.4, 0.1), dark, center=(0.0, 2.0, -1.34)),
               box((0.9, 0.5, 1.4), steel, center=(0.0, 3.2, 0.3))]
    return [("turntable", kit.join([table, beam])), ("yokes", kit.mirror_x(kit.join(cheeks))), ("ammo_housing", kit.join(housing))]


def _heads(spec: PodTurretSpec, style: Style) -> list[tuple[str, Mesh]]:
    """Both gun heads on their shaft (the pitch node's frame)."""
    steel = style.material("machinery")
    inner = spec.head_dx - 0.5 * HEAD.head_w
    shaft = kit.cyl((-inner - 0.1, 0.0, 0.0), (inner + 0.1, 0.0, 0.0), 0.34, steel)
    parts = [(name, kit.join([mesh.translated((sx * spec.head_dx, 0.0, 0.0)) for sx in (-1.0, 1.0)])) for name, mesh in small.head(HEAD, style)]
    return [*parts, ("shaft", shaft)]


def pod_muzzles(spec: PodTurretSpec = POD) -> tuple[tuple[float, float, float], ...]:
    """The eight muzzles in firing order, a pair (top, bottom) a shot: the heads take turns."""
    b = HEAD
    pairs = ((-spec.head_dx - b.barrel_dx), (spec.head_dx + b.barrel_dx), (-spec.head_dx + b.barrel_dx), (spec.head_dx - b.barrel_dx))
    return tuple((x, y, b.muzzle_z) for x in pairs for y in (b.barrel_dy, -b.barrel_dy))


def pod_rig(spec: PodTurretSpec = POD) -> Rig:
    style = kit.fine_style(1.6)
    leaves, marks = _doors(spec, style)
    # Stowed the leaves meet; deployed each has slid its own length into its pocket.
    nodes = [Node(name, ((name, mesh),), motion=kit.slide((0.0, 0.0, 0.0), (0.0, 0.42), (0.0, 0.0, s * (spec.door_z - 0.02))), markings=tuple(own))
             for (name, mesh), own, s in zip(leaves, marks, (-1.0, 1.0), strict=True)]
    nodes.append(Node(CARRIAGE, tuple(_platform(spec, style)), motion=kit.slide((0.0, -spec.travel, 0.0), (0.4, 1.0))))
    post = (0.0, spec.platform_y, spec.post_z)
    nodes.append(Node(YAW, tuple((n, m.translated(post)) for n, m in _yokes(spec, style)), CARRIAGE, post))
    lift = (0.0, spec.platform_y + spec.trunnion_up, spec.post_z)
    nodes.append(Node(PITCH, tuple((n, m.translated(lift)) for n, m in _heads(spec, style)), YAW, lift))
    b = bait.BAY
    drawn = Rig(bait.POD_TURRET_ID, GENERATOR_VERSION, tuple(nodes), (0.0, spec.trunnion_up, 0.0), pod_muzzles(spec), volley=2, deploy_s=spec.deploy_s, arc_deg=180.0,
                muzzle_radius_m=HEAD.barrel_radius, panel_m=1.6, atlas_px=2048,
                extra={"bay": {"mouth": "top", "inside_m": [round(v / bait.GUN_SIZE, 4) for v in (2.0 * b.half_x, b.depth, 2.0 * b.half_z)]}})
    return kit.apart(kit.sized(drawn, bait.GUN_SIZE))


def interceptor_rig(spec: interceptor.InterceptorSpec = SPINE_GUN) -> Rig:
    style = kit.fine_style(1.8)
    head, _ = interceptor.cradle(spec, style)
    trunnion = (0.0, spec.trunnion_up, 0.0)
    bands = tuple(Marking.band("emitters", tuple(np.asarray(m) + np.asarray(trunnion)), (0.0, 0.0, 1.0), 1.75, 0.45, kit.BAND_RED) for m in spec.pitch_muzzles())
    nodes = (Node(YAW, tuple(interceptor.uprights(spec, style))),
             Node(PITCH, tuple((n, m.translated(trunnion)) for n, m in head), YAW, trunnion, markings=bands))
    return kit.apart(kit.sized(Rig(bait.INTERCEPTOR_ID, GENERATOR_VERSION, nodes, trunnion, spec.pitch_muzzles(), volley=1, deploy_s=spec.deploy_s, arc_deg=200.0,
                                   muzzle_radius_m=spec.barrel_radius - 0.4, lenses=spec.pitch_muzzles(), atlas_px=2048, panel_m=1.8), bait.GUN_SIZE))


RIGS: dict[str, Callable[[], Rig]] = {bait.POD_TURRET_ID: pod_rig, bait.INTERCEPTOR_ID: interceptor_rig}


def _builder(make: Callable[[], Rig]) -> Callable[[BuildContext], AssetOutputs]:
    return lambda ctx: kit.build_rig(ctx, make())


BUILDERS = {asset_id: _builder(make) for asset_id, make in RIGS.items()}

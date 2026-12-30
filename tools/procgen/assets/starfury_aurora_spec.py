"""The Starfury's parametric description and its pinned physics: the fuselage, gun, pod, strut and claw specs measured off the
reference model, and the body frame, mass and chunk joints every recorded battle was flown on. ``assets/starfury_aurora.py``
builds the ship from them and re-exports every name here; this module is not an asset of its own."""

from __future__ import annotations

from dataclasses import dataclass

from ..parts.cockpit import CockpitSpec, LowerWindowSpec, UpperWindowSpec
from ..parts.framed_canopy import CanopyLine, FramedCanopySpec
from ..parts.hull import WedgeFuselageSpec, WedgeStation
from ..parts.propulsion import NozzleSpec
from ..parts.starfury import (
    BladeSpec,
    ClawMountSpec,
    FittingsSpec,
    FuryClawSpec,
    FuryGunSpec,
    FuryPodSpec,
    FuryStrutSpec,
    KnuckleSpec,
    PlateStation,
)

# The ship's physics, pinned: the body frame's origin (the offset subtracted from the authored positions), the centre of mass's
# z, the inertia, and each break-up chunk's centre and joint, as measured off the hull when the battles were recorded (the values
# every recorded battle was flown on). The mesh is no longer measured for them, so a cosmetic edit (moving the cockpit faces and
# struts shifted the samples' centroid 0.6 mm) never moves the collision shapes, hardpoints, muzzles or mass.
# `test_starfury_aurora` keeps them within millimetres of the hull's own measure; change them only with the ship's physics,
# and re-record the battles' fixtures then.
PINNED_OFFSET = (0.0, -0.09556897141823485, -0.5214634907453102)
PINNED_COM_Z = -0.23521167112836344
PINNED_INERTIA = (286990.7655121238, 943427.760313847, 961133.3714586722)
PINNED_CHUNK_OFFSETS = {
    "cabin": (2.499369777097279e-15, -0.4050795146712997, -2.148622349648229),
    "arm_ur": (3.9791543617969265, 1.9158335350743763, 0.404511071862347),
    "arm_lr": (4.022558525813827, -1.809286882862259, 0.4131911809664041),
    "arm_ul": (-3.9791543617969265, 1.9158335350743763, 0.404511071862347),
    "arm_ll": (-4.022558525813827, -1.809286882862259, 0.4131911809664041),
}
PINNED_JOINTS = {
    "arm_ur": [0.975, 0.66557, -1.36604],
    "arm_lr": [1.0, -1.10443, -1.25354],
    "arm_ul": [-0.975, 0.66557, -1.36604],
    "arm_ll": [-1.0, -1.10443, -1.25354],
    "cabin": [0.0, -0.21943, -1.30979],
}


# --- the parametric description --------------------------------------------------------------
# Authored frame: the reference model's, metres (its bounding box centred on the origin, the nose at z = -4.93, the pods'
# axes at x = +-5.53, y = +-2.295). Stations and outlines are measured off its silhouettes and sections.
# The canopy: six flat panes in raised frames round a low eight-sided nose cap, a middle one above and below and one a side above
# and below, widest at the cap's height. The lines are measured off the reference model's own frame bars; its lower panes run on
# to y = -1.4, ours end where this hull's lower deck begins.
STARFURY_CANOPY = FramedCanopySpec(
    lines=(
        # The upper bar: three lines round its bevel, then the upper side pane.
        CanopyLine((0.185, 0.19, -4.88), (0.445, 0.857, -4.19), collar=6),
        CanopyLine((0.26, 0.15, -4.87), (0.50, 0.82, -4.20), collar=6),
        CanopyLine((0.30, 0.12, -4.86), (0.53, 0.76, -4.19), collar=5, pane=True),
        # The shoulder bar, level with the cap, and the wide bevel under it, then the lower side pane.
        CanopyLine((0.35, 0.06, -4.81), (0.81, 0.05, -4.03), collar=4),
        CanopyLine((0.40, -0.03, -4.84), (0.83, -0.02, -4.03), collar=4),
        CanopyLine((0.38, -0.12, -4.82), (0.81, -0.08, -4.04), collar=3),
        CanopyLine((0.24, -0.27, -4.79), (0.81, -0.08, -4.04), collar=3, pane=True),
        # The lower bar.
        CanopyLine((0.24, -0.27, -4.79), (0.42, -1.03, -4.33), collar=2),
        CanopyLine((0.185, -0.325, -4.787), (0.355, -1.065, -4.385), collar=2),
        CanopyLine((0.13, -0.35, -4.78), (0.27, -1.08, -4.39), collar=1),
    ),
    crown=((0.12, 0.09, -4.93), (0.23, 0.02, -4.93), (0.22, -0.07, -4.915), (0.12, -0.19, -4.88)),
    collar=(
        (0.0, -1.12, -4.31), (0.29, -1.12, -4.31), (0.46, -1.07, -4.24), (0.845, -0.09, -3.97),
        (0.845, 0.05, -3.97), (0.555, 0.775, -4.12), (0.445, 0.885, -4.13), (0.0, 0.885, -4.13),
    ),
    hinge=(0.945, -4.06, 0.40),
)  # fmt: skip
STARFURY_FUSELAGE = WedgeFuselageSpec(
    stations=(
        # The body between the strut roots: flat top under the deck, shoulders at mid height, a narrow keel; it ends in
        # the dark rear panel. The canopy stands ahead of -3.5 (behind the deck's lip, the port blocks and the
        # teardrops), so the cockpit's rear bulkhead is behind the pilot.
        WedgeStation(-3.50, 0.98, 0.55, 0.90, -0.04, 0.45, -1.25),
        WedgeStation(-2.00, 1.00, 0.56, 0.95, -0.08, 0.55, -1.30),
        WedgeStation(-0.85, 0.98, 0.50, 0.90, -0.10, 0.50, -1.25),
    ),
    chamfer=0.045,
    window_end=0,
    eye=(0.0, 0.70, -3.85),
    canopy=STARFURY_CANOPY,
    lining_inset=0.02,  # keeps the cabin's roof 20 cm from the pilot's eye
    mass_kg=16_000.0,
)
# The first-person interior and its screens; the hull's own window stays as it was for the view from outside.
# Its lower windows' struts run along the canopy's bars either side of the middle pane below, so inside and outside show the same panes. The
# ones over the pilot reach as high as those below reach down: past that stands the leading edge of the ship's own deck.
STARFURY_COCKPIT = CockpitSpec(floor_y=-1.15, lower=LowerWindowSpec(), upper=UpperWindowSpec())
STARFURY_GUNS = FuryGunSpec()
STARFURY_FITTINGS = FittingsSpec()
# The upper pods' envelope in the rendered frame, for what holds a racked Starfury by them (the Cobra hall's launch carriages):
# |x|, top y and z of their middles, and their radius.
FURY_POD = (5.53, 3.21, 0.77)
FURY_POD_R = 0.82
STARFURY_POD = FuryPodSpec(
    # Pod frame (pod centre at z = 0.25 of the authored frame). A narrow ring-faced intake widening to a groove, the
    # long body swelling to 0.93 m at the rear groove, then the rear housing tapering to the main bell's face.
    profile=(
        (-2.82, 0.41), (-2.78, 0.47), (-2.72, 0.495), (-1.97, 0.615), (-1.93, 0.6), (-1.88, 0.545),
        (-1.83, 0.545), (-1.78, 0.6), (-1.73, 0.645), (-1.65, 0.655), (-0.5, 0.77), (0.5, 0.85),
        (1.17, 0.928), (1.21, 0.915), (1.26, 0.86), (1.33, 0.81), (1.39, 0.84), (1.45, 0.883),
        (2.1, 0.76), (2.7, 0.633), (2.75, 0.618), (2.8, 0.565),
    ),
    grooves=(-1.855, 1.31),
    clamps=((-2.05, -1.6, 0.13), (1.1, 1.5, 0.11)),
    rails=(1.5, 2.6),
    knuckles=(
        # The pod's two side nozzles, up (down on the lower pods) and outboard: the same flared column ending as the pod's nose does.
        KnuckleSpec(90.0, -1.0, ((0.5, 0.55), (0.7, 0.45), (0.85, 0.39), (1.0, 0.35), (1.1, 0.32), (1.15, 0.3),
                                 (1.16, 0.28), (1.4, 0.28), (1.42, 0.27)), ring_r=0.215,
                    bell=NozzleSpec(throat_r=0.08, exit_r=0.16, length=0.22, wall=0.025, segments=32, profile_steps=1), stretch=1.3, round_from=0.95),
        KnuckleSpec(0.0, -1.0, ((0.5, 0.55), (0.7, 0.45), (0.85, 0.39), (1.0, 0.35), (1.1, 0.33), (1.15, 0.33),
                                (1.16, 0.3), (1.42, 0.3), (1.44, 0.29)), ring_r=0.23,
                    bell=NozzleSpec(throat_r=0.085, exit_r=0.17, length=0.22, wall=0.025, segments=32, profile_steps=1), stretch=1.3, round_from=0.95),
    ),
    mass_kg=5_000.0,
)  # fmt: skip
# Hazard stripes on the deck just behind its leading edge, between the hull and the pod.
STARFURY_STRUT = FuryStrutSpec(
    # (x, centre y, thickness, leading edge z, trailing edge z). The deck spans the fuselage's top from the centre line
    # (a notch over the canopy, cheeks either side of it, a tooth in its trailing edge at x = 2-2.8) and climbs out to
    # the pod's flank.
    deck=tuple(PlateStation(*s) for s in (
        (0.0, 1.2, 0.41, -4.02, 0.22), (0.4, 1.17, 0.42, -4.03, 0.21), (0.55, 1.15, 0.44, -4.25, 0.2),
        (0.95, 1.14, 0.42, -4.27, 0.17), (1.1, 1.14, 0.42, -4.15, 0.05), (1.25, 1.15, 0.42, -3.94, 0.03),
        (1.4, 1.16, 0.44, -3.69, 0.03), (1.55, 1.17, 0.46, -3.45, 0.01), (1.7, 1.2, 0.46, -3.21, 0.01),
        (1.85, 1.25, 0.44, -2.99, 0.03),
        (1.97, 1.3, 0.44, -2.88, 0.62), (2.5, 1.52, 0.41, -2.53, 0.9), (2.72, 1.62, 0.4, -2.4, 0.9),
        (2.82, 1.66, 0.4, -2.33, 0.55), (3.25, 1.85, 0.38, -2.03, 0.74), (3.75, 2.07, 0.35, -1.71, 0.98),
        (4.25, 2.27, 0.34, -1.45, 1.2), (4.95, 2.5, 0.32, -1.25, 1.45),
    )),
    # The brace climbs from the fuselage's shoulder and runs under the deck from x = 3, a slot between them.
    brace=tuple(PlateStation(*s) for s in (
        (0.75, 0.05, 0.55, -2.95, -0.6), (1.0, 0.0, 0.6, -2.9, -0.55), (1.5, 0.17, 0.66, -2.75, -0.46),
        (1.75, 0.445, 0.57, -2.6, -0.3), (2.0, 0.645, 0.47, -2.4, -0.17), (2.5, 0.91, 0.44, -2.12, 0.13),
        (3.25, 1.285, 0.43, -1.7, 0.57), (3.75, 1.54, 0.42, -1.42, 0.86), (4.25, 1.68, 0.46, -1.3, 1.05),
        (4.95, 1.72, 0.5, -1.2, 1.3),
    )),
    mass_kg=1_500.0,
)  # fmt: skip
# The lower arms are not quite the upper ones mirrored: their deck runs under the keel, and their brace stays close under
# it, rooted in the fuselage's lower flank instead of diving to the shoulder. Authored mirrored up (as the upper right
# arm); the asset mirrors it down.
STARFURY_LOWER_STRUT = FuryStrutSpec(
    deck=tuple(PlateStation(*s) for s in (
        (0.0, 1.22, 0.45, -4.3, -0.05), (0.5, 1.22, 0.45, -4.2, -0.08), (1.0, 1.2, 0.45, -3.4, -0.15),
        (1.3, 1.2, 0.45, -3.23, -0.14), (1.75, 1.285, 0.45, -3.01, -0.06), (1.85, 1.31, 0.45, -2.95, -0.05),
        (1.97, 1.375, 0.45, -2.86, 0.6), (2.5, 1.56, 0.44, -2.56, 0.85), (2.72, 1.64, 0.42, -2.45, 0.85),
        (2.82, 1.68, 0.42, -2.38, 0.5), (3.25, 1.85, 0.42, -2.1, 0.67), (3.75, 2.04, 0.4, -1.79, 0.92),
        (4.25, 2.27, 0.34, -1.48, 1.2), (4.95, 2.5, 0.32, -1.28, 1.45),
    )),
    brace=tuple(PlateStation(*s) for s in (
        (0.6, 0.86, 0.3, -2.8, -0.35), (1.25, 0.86, 0.3, -2.8, -0.35), (1.75, 0.86, 0.28, -2.78, -0.34),
        (2.0, 0.905, 0.31, -2.58, -0.25), (2.5, 1.1, 0.32, -2.32, 0.02), (3.25, 1.4, 0.32, -1.92, 0.39),
        (3.75, 1.6, 0.32, -1.66, 0.64), (4.25, 1.67, 0.46, -1.45, 1.0), (4.95, 1.72, 0.5, -1.3, 1.3),
    )),
    mass_kg=1_500.0,
)  # fmt: skip
STARFURY_CLAW = FuryClawSpec(
    blades=(
        # The outboard pincer (pod frame, (x, y) from the pod axis): a plate bent along its length, over the pod's
        # outboard flank, that splits at z = 3 into an upper prong (its top band) and a lower one (its side).
        BladeSpec((
            (1.35, ((0.95, 0.92), (1.25, 0.75), (1.4, 0.45), (1.42, -0.24))),
            (1.65, ((1.0, 1.1), (1.3, 0.9), (1.45, 0.55), (1.47, -0.3))),
            (1.95, ((1.05, 1.11), (1.38, 0.92), (1.53, 0.58), (1.55, -0.12))),
            (2.25, ((1.1, 1.15), (1.45, 0.95), (1.6, 0.6), (1.62, 0.04))),
            (2.55, ((1.14, 1.18), (1.55, 0.95), (1.7, 0.6), (1.7, 0.07))),
            (2.85, ((1.19, 1.22), (1.62, 0.95), (1.77, 0.6), (1.77, 0.1))),
            (3.0, ((1.21, 1.25), (1.64, 0.94), (1.79, 0.6), (1.79, 0.1))),
        )),
        BladeSpec((
            (2.95, ((1.2, 1.24), (1.64, 0.94))),
            (3.15, ((1.23, 1.27), (1.65, 0.93))),
            (3.45, ((1.4, 1.24), (1.73, 0.97))),
            (3.75, ((1.56, 1.21), (1.8, 1.02))),
            (4.05, ((1.72, 1.19), (1.88, 1.06))),
            (4.35, ((1.85, 1.16), (1.95, 1.1))),
            (4.65, ((1.88, 1.14), (1.93, 1.11))),
        ), thickness=0.09),
        BladeSpec((
            (2.95, ((1.79, 0.6), (1.79, 0.1))),
            (3.15, ((1.8, 0.56), (1.8, 0.09))),
            (3.45, ((1.88, 0.6), (1.88, 0.22))),
            (3.75, ((1.97, 0.64), (1.97, 0.36))),
            (4.05, ((2.05, 0.67), (2.05, 0.49))),
            (4.35, ((2.12, 0.7), (2.12, 0.6))),
            (4.65, ((2.12, 0.69), (2.12, 0.63))),
        ), thickness=0.09),
        # The inboard blade, under the strut: shorter, splitting at z = 2.8.
        BladeSpec((
            (1.3, ((-1.0, 0.0), (-0.98, -0.3), (-0.85, -0.55), (-0.7, -0.7))),
            (1.6, ((-1.18, -0.04), (-1.13, -0.35), (-0.98, -0.6), (-0.8, -0.76))),
            (2.0, ((-1.29, -0.1), (-1.24, -0.4), (-1.08, -0.65), (-0.92, -0.79))),
            (2.4, ((-1.41, -0.1), (-1.36, -0.42), (-1.18, -0.7), (-0.98, -0.88))),
            (2.85, ((-1.51, -0.27), (-1.47, -0.5), (-1.33, -0.72), (-1.2, -0.85))),
        )),
        BladeSpec((
            (2.8, ((-1.51, -0.27), (-1.47, -0.5))),
            (3.0, ((-1.56, -0.36), (-1.55, -0.5))),
            (3.2, ((-1.6, -0.44), (-1.59, -0.52))),
            (3.45, ((-1.62, -0.47), (-1.61, -0.52))),
        ), thickness=0.08),
        BladeSpec((
            (2.8, ((-1.33, -0.72), (-1.2, -0.85))),
            (3.0, ((-1.44, -0.73), (-1.32, -0.83))),
            (3.2, ((-1.49, -0.76), (-1.43, -0.81))),
            (3.45, ((-1.5, -0.77), (-1.47, -0.8))),
        ), thickness=0.08),
    ),
    mounts=(
        # The model holds each blade by a slanting arm between two ribs on the rear housing: a long one outboard, a short one inboard.
        ClawMountSpec(23.5, rib_z=(1.42, 2.58), arm_z=(1.52, 1.97), head_z=(1.74, 1.97), head_r=(1.55, 1.612)),
        ClawMountSpec(205.0, rib_z=(1.46, 2.15), arm_z=(1.5, 1.86), head_z=(1.62, 1.86), head_r=(1.13, 1.23), rib_height=0.07,
                      arm_width=0.16, head_width=0.3),
    ),
    collision_blades=3,
    mass_kg=1_000.0,
)  # fmt: skip


@dataclass(frozen=True)
class StarfurySpec:
    fuselage: WedgeFuselageSpec = STARFURY_FUSELAGE
    gun_mount: FuryGunSpec = STARFURY_GUNS
    fittings: FittingsSpec = STARFURY_FITTINGS
    pod: FuryPodSpec = STARFURY_POD
    pod_center: tuple[float, float, float] = (5.53, 2.295, 0.25)  # upper right; mirrored to the others
    strut: FuryStrutSpec = STARFURY_STRUT
    lower_strut: FuryStrutSpec = STARFURY_LOWER_STRUT
    claw: FuryClawSpec = STARFURY_CLAW


DEFAULT_SPEC = StarfurySpec()

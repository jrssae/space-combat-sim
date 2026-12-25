"""What the reference station carries over from the station it replaced, which was 8 km long: the lights and the tour's stops by name
and place, the wings' names, and the numbers of a launch and of the lanes into its bays.

Places are in the station frame (``station_frames``) of that 8 km station; ``station_ref_points`` moves them onto the model. A light
whose place the model alone decides (a beacon on a vane's tip, a lamp in a bay) has none here.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from .station_frames import DRUM, FRAME, arm_axes, marker, rgb, rounded

LENGTH_M = 8000.0
ARM_NAMES = ("top", "starboard", "bottom", "port")
# Each arm's wing (the maintainer, 2026-11-13), seen from the bow: Alpha top (0 degrees), Beta starboard (90), Delta bottom (180),
# Zeta port (270).
WINGS = ("alpha", "beta", "delta", "zeta")
BOW_VIEW_DEG = (0.0, 90.0, 180.0, 270.0)
DOORS = 6  # the launch doors an arm
APPROACH_M = (1500.0, 300.0)  # the docking approach's far and near points, ahead of the mouth along the axis
FURY_HALF = (7.7, 4.9)  # a Starfury's half span (across the arm) and half length (along it)
CLEAR_MARGIN_DEG = 10.0  # 1.2 s of the drum's turn: the drop from the rack through the release point, while the arm keeps turning

# The cargo bay's lane, ahead of the bow tip on the slot's line.
CARGO_HOLD_Z = -700.0  # where a Saturn waits (its 158 m clear of the prongs and the docking bay's path)
CARGO_APPROACH_Z = -1800.0
CARGO_RELEASE_Z = -640.0  # where its pods are let go, just ahead of where it holds
CARGO_SLOT_Z = -60.0  # the slot's mouth, just ahead of the prongs' tips

# The middles of the old bays' mouths, which the lamps round them are placed about: the docking bay's half size (across, up) and the
# cargo bay's height.
DOCKING_MOUTH_HALF = (36.6222, 15.0222)
CARGO_MOUTH_Y = 339.0

RED, PINK, AMBER = "#FF2A1A", "#FF6A8A", "#FFA860"
BAY_LAMP_RED, ARM_RED = "#E0281A", "#FF2A4A"

# The station's lights as the maintainer approved them: blinking red beacons on the extremities, the pink-red navigation ring
# round the forward body's flare and the red-pink navigation lights on the Cobra arms' aft parts (the Cobra arms capture), the bays'
# red lamps, and the floods that light the hull in pools from fixed fixtures (the bow and arms captures). A drawn light carries a
# `marker`: its radius on the hull and its colour as the marker shader takes it (linear, before its gain); a flood its fixture
# (`position`), `direction`, cone, throw and colour times `energy`.
# The beacons' beat (the maintainer, 2026-11-15): a 4 s cycle on sim time, 1 s dark, 1 s fading up, 1 s full, 1 s fading down; all
# beacons together.
BLINK_PERIOD_S, BLINK_OFF_S, BLINK_RAMP_S, BLINK_FULL_S = 4.0, 1.0, 1.0, 1.0
FLOOD_WARM, FLOOD_PINK = "#FFE2C2", "#FF9A88"
NAV_RED = (0.42, 0.012, 0.040)  # red-pink (hue about 350) that the bloom and the tone mapper leave red-pink
E_ARMS, E_ARMS_AFT, E_SPINE, E_RING, E_FACE = 4.5, 3.0, 2.0, 4.5, 4.5
ARM_DEG = (90.0, 0.0, 270.0, 180.0)


def _ring(r: float, deg: float, z: float) -> np.ndarray:
    a = math.radians(deg)
    return np.array([r * math.cos(a), r * math.sin(a), z])


def floods() -> list[dict]:
    """The floods. A flood casts no shadow, so each is aimed to end on the hull it lights: the arms' sideways or along them, and none
    forward across the sphere's rear face, which the arms capture shows dark."""
    out: list[dict] = []

    def flood(name: str, body: str, at, aim, outer_deg: float, inner_deg: float, range_m: float, colour: str, energy: float) -> None:
        at, aim = np.asarray(at, dtype=float), np.asarray(aim, dtype=float)
        d = (aim - at) / np.linalg.norm(aim - at)
        out.append({"name": name, "kind": "flood", "body": body, "position": rounded(at), "direction": rounded(d),
                    "outer_deg": outer_deg, "inner_deg": inner_deg, "range_m": range_m, "rgb": rgb(colour), "energy": energy})

    for deg in ARM_DEG:
        u, t = arm_axes(deg)
        arm = int(deg)
        for side, sign in (("a", -1.0), ("b", 1.0)):
            # The arms from the forward body's flare, either side of each arm, thrown no further than the arms.
            flood(f"flood_arm_{arm}_flare_{side}", DRUM, _ring(282.0, deg + sign * 16.0, 1350.0), _ring(236.0, deg, 1080.0), 26.0, 12.0,
                  380.0, FLOOD_PINK, E_ARMS)
            # The aft part and the hull round its root, from the core between the arms: off the waist's aft step forward onto the flank,
            # underside and crease; off the core's front aft onto the taper and the step where it leaves the body.
            flood(f"flood_arm_{arm}_aft_step_{side}", DRUM, _ring(190.0, deg + sign * 45.0, 1318.0), u * 212.0 + t * sign * 44.0
                  + [0.0, 0.0, 1290.0], 44.0, 24.0, 380.0, FLOOD_PINK, E_ARMS_AFT)
            flood(f"flood_arm_{arm}_aft_core_{side}", DRUM, _ring(137.0, deg + sign * 45.0, 1030.0), u * 214.0 + t * sign * 44.0
                  + [0.0, 0.0, 1200.0], 32.0, 16.0, 480.0, FLOOD_PINK, E_ARMS_AFT)
            # The fore part, lit as the aft: that set mirrored about the arms' middle (z 1020), each fixture on the hull at its new place;
            # the core pair's mirror turned outward onto the neck and narrowed, clear of the sphere's rear face.
            flood(f"flood_arm_{arm}_fore_sphere_{side}", DRUM, _ring(269.0, deg + sign * 45.0, 722.0), u * 265.0 + t * sign * 50.0
                  + [0.0, 0.0, 750.0], 44.0, 24.0, 380.0, FLOOD_PINK, E_ARMS_AFT)
            flood(f"flood_arm_{arm}_fore_core_{side}", DRUM, _ring(163.0, deg + sign * 45.0, 1010.0), u * 250.0 + t * sign * 50.0
                  + [0.0, 0.0, 985.0], 16.0, 9.0, 480.0, FLOOD_PINK, E_ARMS_AFT)
            # The head where it meets the sphere: from the sphere just ahead of it, aft onto its nose and flanks.
            flood(f"flood_arm_{arm}_head_{side}", DRUM, _ring(247.0, deg + sign * 28.0, 660.0), u * 280.0 + t * sign * 45.0
                  + [0.0, 0.0, 770.0], 36.0, 20.0, 260.0, FLOOD_PINK, E_ARMS_AFT * 0.8)
    # Along the spine, from the beam's edges aft and up across its flanks and the modules.
    for z in (1300.0, 2700.0, 4100.0):
        for sx, side in ((-1.0, "port"), (1.0, "starboard")):
            flood(f"flood_spine_{int(z)}_{side}", FRAME, (sx * 174.0, 396.0, z), (sx * 110.0, 480.0, z + 420.0), 32.0, 16.0, 900.0,
                  FLOOD_WARM, E_SPINE)
    # The ring in front of the vanes (the aft band's fore slope), from the green zone ahead of it.
    for deg in (45.0, 135.0, 225.0, 315.0):
        flood(f"flood_aft_band_{int(deg)}", DRUM, _ring(338.0, deg, 4560.0), _ring(400.0, deg, 4830.0), 35.0, 18.0, 420.0, FLOOD_WARM,
              E_RING)
    # The biggest band's forward face and the hull ahead of it: from the forward body aft onto the face, and from the face forward.
    for k in range(4):
        deg = 45.0 + 90.0 * k
        flood(f"flood_band_face_{k + 1}", DRUM, _ring(332.0, deg, 1560.0), _ring(392.0, deg, 1795.0), 40.0, 20.0, 380.0, FLOOD_WARM,
              E_FACE)
        flood(f"flood_band_ahead_{k + 1}", DRUM, _ring(405.0, deg + 45.0, 1794.0), _ring(318.0, deg + 45.0, 1560.0), 40.0, 20.0, 380.0,
              FLOOD_WARM, E_FACE)
    return out


def _light(name: str, kind: str, body: str, colour: str, at: Sequence[float] | None = None, **extra: object) -> dict:
    return {"name": name, "kind": kind, "body": body, "position": None if at is None else rounded(at), "colour": colour, **extra}


def lights() -> list[dict]:
    """The light hardpoints: beacons (blinking red) on the bow spike's two tips, every vane's tip and the reactor's aft tip; the
    navigation lights (the ring round the flare, eight on each Cobra arm's aft part); a light in each Cobra bay; the main docking
    bay's red lamps down its mouth and round it; the cargo bay's red lamps in it and at its mouth; and the floods (``floods``)."""
    out = []
    beacon = {"blink": True, "blink_period_s": BLINK_PERIOD_S, "blink_off_s": BLINK_OFF_S, "blink_ramp_s": BLINK_RAMP_S,
              "blink_full_s": BLINK_FULL_S, "marker": marker(4.5, RED)}
    sides = ("port", "starboard")
    names = [f"beacon_bow_{side}" for side in sides]
    names += [f"beacon_vane_{side}_{pair}_{end}" for side in sides for pair in (1, 2, 3) for end in ("top", "bottom")]
    out += [_light(name, "beacon", FRAME, RED, **beacon) for name in (*names, "beacon_reactor")]
    # The navigation ring on the forward body's flare beside the arms, between them (the arms capture's pink ring round the band's edge).
    for k in range(36):
        deg = 5.0 + 10.0 * k
        if math.fmod(deg + 10.0, 90.0) < 20.0:
            continue
        out.append(_light(f"nav_ring_{int(deg)}", "nav", DRUM, PINK, _ring(305.0, deg, 1400.0), marker=marker(3.6, PINK)))
    # Each arm's aft part: two along it at its crease and its lower edge, on both flanks (four a flank, as the capture); the aft pair at
    # the root section's end (z 1290), where its edges still stand (aft of z 1300 the arm tapers into the flare).
    for deg in ARM_DEG:
        u, t = arm_axes(deg)
        for sign, side in ((-1.0, "a"), (1.0, "b")):
            for z in (1150.0, 1290.0):
                for p, edge in ((u * 241.6 + t * sign * 24.8, "crease"), (u * 202.2 + t * sign * 47.9, "lower")):
                    out.append(_light(f"nav_arm_{int(deg)}_{side}_{edge}_{int(z)}", "nav", DRUM, ARM_RED, p + [0.0, 0.0, z],
                                      marker=marker(4.2, NAV_RED)))
    out += [_light(f"bay_light_{wing}_{door}", "bay", DRUM, AMBER) for wing in WINGS for door in range(1, DOORS + 1)]
    # Down the docking bay's mouth, one near the face and one near the doors (the game lights these two), then the lamps round it.
    out += [_light(f"main_docking_bay_red_{k}", "main_docking_bay", DRUM, BAY_LAMP_RED) for k in (1, 2)]
    round_mouth = ((-39.6222, 0.0), (39.6222, 0.0), (-28.0, -17.4222), (-28.0, 17.4222), (28.0, -17.4222), (28.0, 17.4222))
    out += [_light(f"main_docking_bay_entrance_{k}", "main_docking_bay", DRUM, BAY_LAMP_RED, (x, y, 478.9), marker=marker(2.4, RED))
            for k, (x, y) in enumerate(round_mouth, 1)]
    out += [_light(f"cargo_bay_red_{k}", "cargo_bay", FRAME, BAY_LAMP_RED) for k in (1, 2)]  # in its room
    corners = ((-31.5, 325.8), (-31.5, 352.2), (31.5, 325.8), (31.5, 352.2))  # a lamp at each corner of its mouth
    out += [_light(f"cargo_bay_mouth_{k}", "cargo_bay", FRAME, RED, (x, y, 418.8), marker=marker(2.4, RED))
            for k, (x, y) in enumerate(corners, 1)]
    return out + floods()


def tour_points() -> list[dict]:
    """The exterior tour's stops: a name, the camera's position and the point it looks at, and the view direction. All on
    the frame (the camera does not spin) except the Cobra arm's, which rides the drum with its arm, inside the radius of everything
    on the frame over the docking sphere (the command section's strut, r 310) so it stays clear through a whole turn."""
    stops = (
        ("bow", FRAME, (260.0, 520.0, -700.0), (0.0, 250.0, 450.0)),
        ("main_docking_bay", FRAME, (60.0, -40.0, 120.0), (0.0, 0.0, 470.0)),
        ("cargo_bay", FRAME, (120.0, 420.0, 250.0), (0.0, 345.0, 450.0)),
        ("cobra_arm", DRUM, (160.0, 215.0, 1010.0), (0.0, 243.0, 1160.0)),
        ("grid_tower", FRAME, (180.0, 520.0, 330.0), (0.0, 410.0, 520.0)),
        ("drum", FRAME, (1100.0, -350.0, 2300.0), (0.0, 0.0, 3200.0)),
        ("vanes", FRAME, (1500.0, 700.0, 3900.0), (535.0, 600.0, 4800.0)),
        ("reactor", FRAME, (420.0, 260.0, 8450.0), (0.0, 0.0, 7700.0)),
    )
    out = []
    for name, body, at, aim in stops:
        d = np.asarray(aim) - np.asarray(at)
        out.append({"name": name, "body": body, "position": rounded(at), "look_at": rounded(aim),
                    "direction": rounded(d / np.linalg.norm(d))})
    return out


# The damage sections (Q5): what a hit counts against, each a run of the render sections (T19) of one piece, bow to stern.
DAMAGE_SECTIONS = (
    ("command", FRAME, ("bow", "bow_ring", "spine_sphere")),
    ("docking_sphere", DRUM, ("aperture", "sphere_fore", "sphere_aft")),
    ("cobra_bays", DRUM, ("waist",)),
    ("forward_drum", DRUM, ("fwd_body", "fwd_band")),
    ("green_zone", DRUM, ("green_1", "green_2", "green_band", "green_3", "green_4")),
    ("aft_drum", DRUM, ("aft_band",)),
    ("spine", FRAME, ("ramp", "radiators")),
    ("cargo", FRAME, ("cargo_1", "cargo_2", "cargo_3")),
    ("vanes", FRAME, ("vanes_1", "vanes_2", "vanes_3")),
    ("hub", FRAME, ("hub", "cone")),
    ("reactor", FRAME, ("truss", "torus_shaft", "reactor")),
)


def damage_sections(section_boxes: dict[str, dict[str, tuple[list[float], list[float]]]]) -> list[dict]:
    """Each damage section with its render sections and their box in the piece's frame (``section_boxes``: piece -> name -> box)."""
    out = []
    for name, body, sections in DAMAGE_SECTIONS:
        lo = np.min([section_boxes[body][s][0] for s in sections], axis=0)
        hi = np.max([section_boxes[body][s][1] for s in sections], axis=0)
        out.append({"name": name, "body": body, "sections": list(sections), "aabb_min": rounded(lo), "aabb_max": rounded(hi)})
    return out


__all__ = ["APPROACH_M", "ARM_NAMES", "BOW_VIEW_DEG", "CLEAR_MARGIN_DEG", "DAMAGE_SECTIONS", "FURY_HALF", "LENGTH_M", "NAV_RED", "WINGS",
           "damage_sections", "floods", "lights", "tour_points"]

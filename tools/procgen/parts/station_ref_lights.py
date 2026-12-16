"""The reference station's own lights (``parts/station_ref_points.lights``), matched to ``references/station lighting references``.
The 8 km station's lights are carried onto the model name for name; this module restyles some of them and adds what the references
show that the 8 km station lacks:

* a faint orange glow on the Cobra doors' frames (the lit bay doors): a low flood over each pair, just off the frames' tops and
  turned onto the plate between the two doors, nothing in or through the openings;
* the docking tunnel lit inside from its walls (the red floodlights, the inner doors closing): red throughout, the first third at
  half the strength of the rest so its walls still read, and four warm lamps at the shut inner doors;
* a white glow in the open space under each of the four arms that cross the docking sphere's face to the tunnel's mouth, and no
  flood on the face itself (the 8 km station's docking ring floods are left out here);
* a dim white light in each of the four depressions on the docking block's outer edge, where its chamfered ends run between the
  arms, lighting a small patch of the face beside it;
* four white strobes round the tunnel's mouth (the strobe and flood lights);
* warm floods under the frame over the docking sphere, their fixtures showing (the cargo area floods);
* the cargo bay's room lit red as the docking tunnel is: full red behind its doors (on their back and along the walls to the
  back wall, where the pods are worked), and the doors' front face in the mouth's dimmer red;
* the Cobra core's floods warm white, their fixtures showing as glare (the core floods);
* a ring of small white lights round the forward band's front lip (the side lights render).

Everything is placed in the station frame on the model's skin (``Skin``) and written in its piece's frame.
"""

from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np

from . import station_ref_cargo_doors as cargo_doors
from . import station_ref_cobra as cobra
from . import station_ref_collision as sc
from .station_hardpoints import DRUM, FRAME, NAV_RED, Frames, _marker, _r, _rgb

# Colours: the tunnel's red, the warm floods' white and the strobes'.
TUNNEL_RED = "#FF0805"
TUNNEL_MOUTH = "#FF4A3C"  # red with a touch of white, so the first third's walls still read
WARM_WHITE = "#FFD6A8"
DOOR_LAMP = (1.0, 0.55, 0.25)
STROBE_WHITE = (1.0, 1.0, 1.0)
SIDE_WHITE = (0.85, 0.9, 1.0)
# The strobes' beat: a short flash every 1.5 s, all together.
STROBE_PERIOD_S, STROBE_ON_S = 1.5, 0.12
# A pair of hatches' faint flood: how far over the frames' tops it hangs between the two doors, its cone and throw, so a low orange
# reaches the frames of both (one flood a pair keeps the Cobra arms' section within the hull shader's 64 floods).
HATCH_LIFT_M, HATCH_OUTER_DEG, HATCH_INNER_DEG, HATCH_RANGE_M, HATCH_ENERGY = 1.5, 84.0, 66.0, 40.0, 1.0
TUNNEL_MOUTH_ENERGY, TUNNEL_RED_ENERGY = 1.5, 3.0  # the first third at half the back two thirds' red
# The glows under the face's four arms (at 45, 135, 225 and 315 degrees): how far out, the recessed face they hang over (station z,
# from in front of it), how far off it, and their throw.
ARM_GLOW_R, ARM_GLOW_FROM_Z, ARM_GLOW_LIFT_M, ARM_GLOW_RANGE_M, ARM_GLOW_ENERGY = 200.0, 1330.0, 3.0, 140.0, 2.5
# The docking block round the tunnel's mouth (long along the tunnel, 45 degrees): its chamfered ends' outer edge, from where the
# crossing arms leave it to the towers, as (along the block, out from its axis) in m; and the dim light in each end's depression,
# how far under the block's top (station z) and off the wall it hangs, its cone, throw and energy (its patch reads from about 500 m).
BLOCK_CHAMFER = ((80.0, 77.0), (180.0, 34.0))
BLOCK_TOP_Z, NICHE_DEPTH_M, NICHE_OFF_M = 1291.0, 9.0, 2.0
NICHE_OUTER_DEG, NICHE_INNER_DEG, NICHE_RANGE_M, NICHE_ENERGY = 35.0, 18.0, 90.0, 2.4
# The 8 km station's lights this model leaves out: the docking ring's floods, which would land on the sphere's face.
DROPPED = ("flood_ring_",)
CORE_ENERGY = 5.0
CARGO_ENERGY = 3.5
# The forward band's front lip, where the side lights run round: its radius and z, and how many.
SIDE_LIP_R, SIDE_LIP_Z, SIDE_LIGHTS = 1160.0, 4330.0, 36


def _flood(name: str, body: str, at: np.ndarray, aim: np.ndarray, outer: float, inner: float, range_m: float, colour: str,
           energy: float, f: Frames, **extra: object) -> dict:
    d = (np.asarray(aim, dtype=float) - at) / np.linalg.norm(np.asarray(aim, dtype=float) - at)
    return {"name": name, "kind": "flood", "body": body, "position": f.to(body, at), "direction": _r(d), "outer_deg": outer,
            "inner_deg": inner, "range_m": range_m, "rgb": _rgb(colour), "energy": energy, **extra}


def _point(name: str, kind: str, body: str, at: np.ndarray, colour: str | tuple, radius_m: float, f: Frames, **extra: object) -> dict:
    hexed = colour if isinstance(colour, str) else "#%02X%02X%02X" % tuple(round(255 * c) for c in colour)
    return {"name": name, "kind": kind, "body": body, "position": f.to(body, at), "colour": hexed,
            "marker": _marker(radius_m, colour), **extra}


def restyle(light: dict) -> dict:
    """One of the carried-over lights as the references show it here: the ring round the flare red-pink as the arms' lights (the
    arms capture), the core's floods warm white. The Cobra bays' lights stay as the 8 km station has them, unmarked: no glow in
    the door openings."""
    name = light["name"]
    if name.startswith("nav_ring_"):
        return {**light, "marker": {**light["marker"], "rgb": _rgb(NAV_RED)}}
    if name.startswith("flood_arm_") and "_aft_core_" in name:
        return {**light, "rgb": _rgb(WARM_WHITE), "energy": CORE_ENERGY, "marker": _marker(6.0, (1.0, 0.85, 0.6))}
    if name.startswith("flood_arm_") and "_fore_core_" in name:
        return {**light, "rgb": _rgb(WARM_WHITE), "energy": CORE_ENERGY}
    return light


def hatch_lights(bays: list[dict], f: Frames) -> list[dict]:
    """A faint flood each pair of hatches along an arm, just over the frames' tops between their doors and turned onto the plate
    there, so it lights the frames round both and nothing through the openings (``bays`` in the station frame, an arm's six in door
    order)."""
    out = []
    for first, second in zip(bays[0::2], bays[1::2], strict=True):
        door = 0.5 * (np.asarray(first["door"], dtype=float) + np.asarray(second["door"], dtype=float))
        normal = np.asarray(first["normal"], dtype=float)
        at = door + normal * (cobra.FRAME_TOP_R - cobra.DOOR_R + HATCH_LIFT_M)
        out.append(_flood(f"hatch_flood_{first['wing']}_{second['door_number'] // 2}", DRUM, at, door,
                          HATCH_OUTER_DEG, HATCH_INNER_DEG, HATCH_RANGE_M, "#FF6B1F", HATCH_ENERGY, f))
    return out


def tunnel_lights(skin: object, f: Frames) -> list[dict]:
    """The docking tunnel's floods on its walls, lighting its inside (``inside``): near the mouth a red at half strength over the
    first third, with a touch of white so its walls read; further in wide red ones laid along the walls over the back two thirds;
    and the warm lamps at its shut doors."""
    long, short = sc.tunnel_axes()
    out = []
    mouth, doors = sc.TUNNEL_MOUTH_Z, sc.TUNNEL_DOORS_Z
    k = 0
    # On the short walls (the long sides): near the mouth a dimmer red thrown wide across the first third; the full red a little
    # further in, wide along its own wall, lighting the back two thirds with the walls showing between its pools.
    for z, deeper, colour in ((mouth + 25.0, 100.0, "mouth"), (mouth + 110.0, 200.0, "red")):
        for side in (-1.0, 1.0):
            for along in (-40.0, 40.0):
                wall = short * side
                at, _ = skin.drop(long * along + [0.0, 0.0, z], wall, 1.0)
                k += 1
                if colour == "mouth":
                    aim = long * -along * 0.5 - wall * sc.TUNNEL_WALLS[1] + [0.0, 0.0, z + deeper]
                    out.append(_flood(f"tunnel_flood_{k}", DRUM, at - wall * 1.0, aim, 70.0, 40.0, 200.0, TUNNEL_MOUTH,
                                      TUNNEL_MOUTH_ENERGY, f, inside=True))
                else:
                    aim = long * along * 1.5 + wall * (sc.TUNNEL_WALLS[1] - 12.0) + [0.0, 0.0, z + deeper]
                    out.append(_flood(f"tunnel_flood_{k}", DRUM, at - wall * 1.0, aim, 60.0, 28.0, 380.0, TUNNEL_RED,
                                      TUNNEL_RED_ENERGY, f, inside=True))
    for k, (a, b) in enumerate(((-1.0, -1.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 1.0))):
        at, _ = skin.drop(long * a * 50.0 + short * b * 30.0 + [0.0, 0.0, doors - 40.0], (0.0, 0.0, 1.0), 1.0)
        out.append(_point(f"tunnel_door_lamp_{k + 1}", "main_docking_bay", DRUM, at, DOOR_LAMP, 2.4, f))
    return out


def arm_glows(skin: object, f: Frames) -> list[dict]:
    """A white glow in the open space under each of the four arms crossing the docking sphere's face: a short, wide throw from just
    off the recessed face under the arm, lighting the arm's underside and the gap round it. Its fixture shows no point: a spot on
    the face would read as a spotlight."""
    out = []
    for k, deg in enumerate((45.0, 135.0, 225.0, 315.0)):
        radial = np.array([math.cos(math.radians(deg)), math.sin(math.radians(deg)), 0.0])
        face, _ = skin.drop(radial * ARM_GLOW_R + [0.0, 0.0, ARM_GLOW_FROM_Z], (0.0, 0.0, 1.0), 1.0)
        at = face - np.array([0.0, 0.0, ARM_GLOW_LIFT_M])
        out.append(_flood(f"aperture_glow_{k + 1}", DRUM, at, at + radial * 40.0 - [0.0, 0.0, 30.0], 85.0, 50.0, ARM_GLOW_RANGE_M,
                          "#E6ECFF", ARM_GLOW_ENERGY, f))
    return out


def niche_lights(skin: object, f: Frames) -> list[dict]:
    """A dim white light in the depression on each of the docking block's four chamfered edges (one each side of each end), hung
    just off the wall a little under the block's top and turned steeply aft, so it lights a small patch of the face beside the
    block; no point shows."""
    out = []
    axis, side = np.array([1.0, 1.0, 0.0]) / math.sqrt(2.0), np.array([1.0, -1.0, 0.0]) / math.sqrt(2.0)
    (u0, w0), (u1, w1) = BLOCK_CHAMFER
    edge = np.array([u1 - u0, w1 - w0]) / math.hypot(u1 - u0, w1 - w0)
    normal = np.array([-edge[1], edge[0]])  # the edge's outward normal, away from the block's axis
    for k, (su, sw) in enumerate(((1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0))):
        mid = 0.5 * np.array([u0 + u1, w0 + w1])
        out_dir = su * normal[0] * axis + sw * normal[1] * side
        spot = su * mid[0] * axis + sw * mid[1] * side + [0.0, 0.0, BLOCK_TOP_Z + NICHE_DEPTH_M]
        wall, _ = skin.drop(spot, -out_dir, 30.0)
        at = wall + out_dir * NICHE_OFF_M
        out.append(_flood(f"face_niche_light_{k + 1}", DRUM, at, at + out_dir * 0.4 + [0.0, 0.0, 0.92], NICHE_OUTER_DEG,
                          NICHE_INNER_DEG, NICHE_RANGE_M, "#E6ECFF", NICHE_ENERGY, f))
    return out


def mouth_strobes(skin: object, f: Frames) -> list[dict]:
    """Four white strobes on the drum's front, either side of the tunnel's mouth."""
    long, short = sc.tunnel_axes()
    out = []
    for k, (a, b) in enumerate(((-1.0, -1.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 1.0))):
        at, _ = skin.drop(long * a * (sc.TUNNEL_WALLS[0] + 12.0) + short * b * 24.0 + [0.0, 0.0, sc.TUNNEL_MOUTH_Z - 120.0], (0.0, 0.0, 1.0), 1.0)
        out.append(_point(f"mouth_strobe_{k + 1}", "strobe", DRUM, at, STROBE_WHITE, 4.5, f, strobe=True, strobe_period_s=STROBE_PERIOD_S,
                          strobe_on_s=STROBE_ON_S))
    return out


def cargo_floods(skin: object, f: Frames) -> list[dict]:
    """Warm floods under the frame over the docking sphere, thrown down onto it, their fixtures showing."""
    out = []
    for k, (x, z) in enumerate(((-200.0, 1750.0), (200.0, 1750.0), (-180.0, 2250.0), (180.0, 2250.0))):
        at, _ = skin.drop((x, 700.0, z), (0.0, 1.0, 0.0), 1.0)
        at = at - np.array([0.0, 1.5, 0.0])
        out.append(_flood(f"cargo_flood_{k + 1}", FRAME, at, (x * 1.6, 450.0, z + 60.0), 32.0, 16.0, 700.0, WARM_WHITE, CARGO_ENERGY, f,
                          marker=_marker(5.0, (1.0, 0.8, 0.5))))
    return out


def cargo_bay_lights(skin: object, f: Frames) -> list[dict]:
    """The cargo bay's room in red (``inside``): behind the doors wide floods on the side walls thrown aft along them, and two from
    the roof by the back wall onto the doors' back; ahead of them two in the mouth's dimmer red on the side walls, onto their front."""
    out = []
    mid_y, doors, back = cargo_doors.SEAM_Y, cargo_doors.DOORS_Z, cargo_doors.BACK_WALL_Z
    half = cargo_doors.ROOM_HALF_X
    k = 0
    for side in (-1.0, 1.0):
        for lift in (-35.0, 35.0):
            # From well inside the room: low down its chamfered corner stands in from the side wall.
            at, _ = skin.drop((side * half, mid_y + lift, doors + 25.0), (side, 0.0, 0.0), 40.0)
            k += 1
            out.append(_flood(f"cargo_bay_flood_{k}", FRAME, at - np.array([side, 0.0, 0.0]), (-side * 60.0, mid_y - lift, doors + 160.0),
                              60.0, 28.0, 380.0, TUNNEL_RED, TUNNEL_RED_ENERGY, f, inside=True))
    for side in (-1.0, 1.0):
        at, _ = skin.drop((side * 70.0, cargo_doors.ROOM_Y[1], back - 20.0), (0.0, 1.0, 0.0), 5.0)
        k += 1
        out.append(_flood(f"cargo_bay_flood_{k}", FRAME, at - np.array([0.0, 1.0, 0.0]), (side * 40.0, mid_y, doors), 50.0, 30.0, 260.0,
                          TUNNEL_RED, TUNNEL_RED_ENERGY, f, inside=True))
    for side in (-1.0, 1.0):
        at, _ = skin.drop((side * half, mid_y, doors - 90.0), (side, 0.0, 0.0), 40.0)
        k += 1
        out.append(_flood(f"cargo_bay_flood_{k}", FRAME, at - np.array([side, 0.0, 0.0]), (-side * 50.0, mid_y, doors), 60.0, 34.0,
                          200.0, TUNNEL_MOUTH, TUNNEL_MOUTH_ENERGY, f, inside=True))
    return out


def side_lights(skin: object, f: Frames) -> list[dict]:
    """Small white lights round the forward band's front lip."""
    out = []
    for k in range(SIDE_LIGHTS):
        a = math.radians(5.0 + 360.0 * k / SIDE_LIGHTS)
        radial = np.array([math.cos(a), math.sin(a), 0.0])
        at, _ = skin.drop(radial * SIDE_LIP_R + [0.0, 0.0, SIDE_LIP_Z], (0.0, 0.0, 1.0), 400.0)
        out.append(_point(f"side_light_{k + 1}", "nav", DRUM, at, SIDE_WHITE, 4.0, f))
    return out


def extra(skins: Mapping[str, object], bays: list[dict], f: Frames) -> list[dict]:
    """The lights the references show beyond the 8 km station's."""
    drum = skins[DRUM]
    return (hatch_lights(bays, f) + tunnel_lights(drum, f) + arm_glows(drum, f) + niche_lights(drum, f) + mouth_strobes(drum, f)
            + cargo_floods(skins[FRAME], f) + cargo_bay_lights(skins[FRAME], f) + side_lights(drum, f))


__all__ = ["DROPPED", "STROBE_ON_S", "STROBE_PERIOD_S", "extra", "restyle"]

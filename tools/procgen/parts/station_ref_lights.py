"""The reference station's own lights (``parts/station_ref_points.lights``), matched to ``references/station lighting references``.
The 8 km station's lights are carried onto the model name for name; this module restyles some of them and adds what the references
show that the 8 km station lacks:

* the Cobra bays' hatches glowing orange, a glow on each and a wide, short flood just off each pair lighting the doors (the lit bay
  doors);
* the docking tunnel flooded red inside, from its walls (the red floodlights, the inner doors closing), with four warm lamps at the
  shut inner doors;
* four white strobes round the tunnel's mouth (the strobe and flood lights);
* warm floods under the frame over the docking sphere, their fixtures showing (the cargo area floods);
* the Cobra core's floods warm white, their fixtures showing as glare (the core floods);
* a ring of small white lights round the forward band's front lip (the side lights render).

Everything is placed in the station frame on the model's skin (``Skin``) and written in its piece's frame.
"""

from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np

from . import station_ref_collision as sc
from .station_hardpoints import DRUM, FRAME, NAV_RED, Frames, _marker, _r, _rgb

# Colours: the hatches' orange, the tunnel's red, the warm floods' white and the strobes'.
HATCH_ORANGE = (1.0, 0.42, 0.12)
TUNNEL_RED = "#FF0805"
WARM_WHITE = "#FFD6A8"
DOOR_LAMP = (1.0, 0.55, 0.25)
STROBE_WHITE = (1.0, 1.0, 1.0)
SIDE_WHITE = (0.85, 0.9, 1.0)
# The strobes' beat: a short flash every 1.5 s, all together.
STROBE_PERIOD_S, STROBE_ON_S = 1.5, 0.12
# A pair of hatches' flood: how far off the doors it hangs, its cone and throw, so its pool fills about both doors (one flood a pair
# keeps the Cobra arms' section within the hull shader's 64 floods).
HATCH_LIFT_M, HATCH_OUTER_DEG, HATCH_INNER_DEG, HATCH_RANGE_M, HATCH_ENERGY = 3.0, 85.0, 64.0, 45.0, 3.0
TUNNEL_ENERGY = 2.2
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
    arms capture), the Cobra bays' lights glowing orange on their hatches, the core's floods warm white."""
    name = light["name"]
    if name.startswith("nav_ring_"):
        return {**light, "marker": {**light["marker"], "rgb": _rgb(NAV_RED)}}
    if name.startswith("bay_light_"):
        return {**light, "colour": "#FF6B1F", "marker": _marker(7.0, HATCH_ORANGE)}
    if name.startswith("flood_arm_") and "_aft_core_" in name:
        return {**light, "rgb": _rgb(WARM_WHITE), "energy": CORE_ENERGY, "marker": _marker(6.0, (1.0, 0.85, 0.6))}
    if name.startswith("flood_arm_") and "_fore_core_" in name:
        return {**light, "rgb": _rgb(WARM_WHITE), "energy": CORE_ENERGY}
    return light


def hatch_lights(bays: list[dict], f: Frames) -> list[dict]:
    """A flood each pair of hatches along an arm, hung just off the middle between their doors and turned onto them (``bays`` in the
    station frame, an arm's six in door order)."""
    out = []
    for first, second in zip(bays[0::2], bays[1::2], strict=True):
        door = 0.5 * (np.asarray(first["door"], dtype=float) + np.asarray(second["door"], dtype=float))
        normal = np.asarray(first["normal"], dtype=float)
        out.append(_flood(f"hatch_flood_{first['wing']}_{second['door_number'] // 2}", DRUM, door + normal * HATCH_LIFT_M, door,
                          HATCH_OUTER_DEG, HATCH_INNER_DEG, HATCH_RANGE_M, "#FF6B1F", HATCH_ENERGY, f))
    return out


def tunnel_lights(skin: object, f: Frames) -> list[dict]:
    """The docking tunnel's red floods on its walls, lighting its inside (``inside``), and the warm lamps at its shut doors."""
    long, short = sc.tunnel_axes()
    out = []
    mouth, doors = sc.TUNNEL_MOUTH_Z, sc.TUNNEL_DOORS_Z
    k = 0
    # On the short walls (the long sides) near the mouth and half way in, each thrown across and deeper in.
    for z, deeper in ((mouth + 25.0, 220.0), (0.5 * (mouth + doors), 150.0)):
        for side in (-1.0, 1.0):
            for along in (-40.0, 40.0):
                wall = short * side
                at, _ = skin.drop(long * along + [0.0, 0.0, z], wall, 1.0)
                aim = long * -along * 0.5 - wall * sc.TUNNEL_WALLS[1] + [0.0, 0.0, z + deeper]
                k += 1
                out.append(_flood(f"tunnel_flood_{k}", DRUM, at - wall * 1.0, aim, 60.0, 30.0, 420.0, TUNNEL_RED, TUNNEL_ENERGY, f,
                                  inside=True))
    for k, (a, b) in enumerate(((-1.0, -1.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 1.0))):
        at, _ = skin.drop(long * a * 50.0 + short * b * 30.0 + [0.0, 0.0, doors - 40.0], (0.0, 0.0, 1.0), 1.0)
        out.append(_point(f"tunnel_door_lamp_{k + 1}", "main_docking_bay", DRUM, at, DOOR_LAMP, 2.4, f))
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
    return (hatch_lights(bays, f) + tunnel_lights(drum, f) + mouth_strobes(drum, f) + cargo_floods(skins[FRAME], f)
            + side_lights(drum, f))


__all__ = ["STROBE_ON_S", "STROBE_PERIOD_S", "extra", "restyle"]

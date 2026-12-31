"""``ea_survey_shuttle``: the survey shuttle, 47.5 m, after the show's Skydancer (``parts/ea_survey_shuttle.py``) in its look
(``styles/ea_survey_shuttle.py``), through the shuttles' shared build (``build_craft``). Unarmed. It docks in bays only, its poles and wires
pulled in, so it has no docking port."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace

import numpy as np

from ..core import civilian as cv
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.portable_math import hypot
from ..core.seams import Cut, Feature, Hatch, SeamLayout
from ..core.textures import Marking
from ..parts import Part, ea_survey_cockpit
from ..parts import ea_survey_shuttle as sp
from ..parts.ea_survey_shuttle_source import missing
from ..styles.ea_civilian import lin
from ..styles.ea_shuttle import Look
from ..styles.ea_survey_shuttle import BLACK, LIME, RED_BAR, SURVEY_LOOK, YELLOW
from .ea_shuttles import Craft, Port, build_craft, no_docks, plating

SURVEY_ID = "ea_survey_shuttle"
FLIP = np.array([-1.0, 1.0, 1.0])
GEAR = ("poles", "pole_tips", "wires", "wire_tips")  # what pulls in for a bay
CHUNKS = ("bow", "middle", "stern", "drum_l", "drum_r", "rack", *GEAR)
LAMP_OUT = 0.12  # a running light stands this far off what carries it
Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]


def _paint(part: str, color: int, cover: Cover) -> Marking:
    """A coat laid out in the model's units, on the hull as built."""
    return Marking.paint(part, capture_albedo(color), lambda p, n: np.asarray(cover(p / sp.SCALE, n), dtype=float), placed=True)


def _calm(features: list[Feature]) -> list[Feature]:
    """The shuttles' patchwork laid flatter: the show's hull reads as painted plates, not as blocks."""
    return [replace(f, depth=0.5 * f.depth, dark=0.55 * f.dark) for f in features]


def _striped(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The bands at a drum's ends, on its own skin: not on the mounts and antennas that stand there."""
    z = p[:, 2]
    skin = hypot(np.abs(p[:, 0]) - sp.DRUM_X, p[:, 1] - sp.DRUM_Y) < sp.DRUM_R + 0.02
    return skin & np.any([(z > lo) & (z < hi) for lo, hi in sp.STRIPES], axis=0)


def _slanted(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark half of a drum's slanted end stripes, eight round it, leaning the same way at both ends."""
    turn = np.arctan2(p[:, 1] - sp.DRUM_Y, np.abs(p[:, 0]) - sp.DRUM_X) / (2.0 * np.pi)
    lean = 1.3 * np.abs(p[:, 2] - 0.5 * sum(sp.DRUM_Z)) / (2.0 * np.pi * sp.DRUM_R)
    return _striped(p, n) & (np.mod(8.0 * (turn - lean), 1.0) < 0.5)


def _yellow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The nose's yellow: a line round each flank, the after end of the hood and a patch on the roof behind it."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    flank = (np.abs(n[:, 0]) > 0.8) & (z < -12.7) & (y > 10.7) & (y < 13.95) & ((y > 13.32) | (z < -24.15) | (y < 10.98)) & (x > 4.0)
    hood = (x < 3.3) & (y > 14.6) & (z > -15.2) & (z < -12.75)
    return flank | hood | ((x < 2.3) & (np.abs(y - 16.56) < 0.12) & (z >= -12.75) & (z < -9.02))


def _red_bar(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The light bar along the upper edge of the front window."""
    return ((np.abs(p[:, 0]) < 2.95) & (p[:, 1] > 15.86) & (p[:, 1] < 16.13) & (p[:, 2] < -18.8) & (n[:, 2] < -0.3)).astype(float)


def dress(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]:
    """Frames along the hull, hatches on its keel, the patchwork, then the drums' stripes, the nose's yellow and its light bar."""
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (-19.5, *sp.CUTS, 8.0)]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (-22.6, -16.0, -12.6, -5.6, -2.0, 1.2, 10.6)]
    full.append(Hatch(centre=(0.0, 8.12, -4.0), right=sp.X_AXIS, up=sp.Z_AXIS, size=(3.0, 2.4), corner_m=0.1, sunk=0.6, tone=0.92, level=2,
                      facing=(0.0, -1.0, 0.0), min_dot=0.8))  # fmt: skip
    layout = SeamLayout.of(major + full + _calm(plating(look, (3.0, 2.0), 2951))).mirrored_too()
    drum = SeamLayout.of([*(Cut(axis=2, at=z, level=2) for z in (*sp.DRUM_GRAY, *(z for ends in sp.STRIPES for z in ends))), *_calm(plating(look, (3.0, 2.4), 2963))]).mirrored_too()
    bare = {"frames_r", "rails_r", "can_starboard", "antennas", *GEAR}  # thin bars: too small for plates
    dressed = [p if p.name in bare else cv.Piece(p.part.with_seams(drum if p.name == "drum_r" else layout), p.solid, p.side, p.fine) for p in pieces]
    stripes = {name: (_paint(name, LIME, _striped), _paint(name, BLACK, _slanted)) for name in ("drum_r", "drum_l")}
    nose = (_paint("hull_bow", YELLOW, _yellow), Marking.glow("hull_bow", lin(RED_BAR), 4.0, lambda p, n: _red_bar(p / sp.SCALE, n)))
    return dressed, {**stripes, "hull_bow": nose}


def ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS on the skin (``r_`` names are mirrored), clear of the drums."""
    down = (0.0, -1.0, 0.0)
    out: list[Port] = []
    for name, z, x, side_z in (("bow", -15.0, 3.7, -20.0), ("stern", 10.4, 7.2, 11.2)):
        out += [(f"r_{name}", sp.on_skin((0.0, 12.4, side_z), sp.X_AXIS), sp.X_AXIS), (f"r_{name}_up", sp.on_skin((x, 12.4, z), sp.Y_AXIS), sp.Y_AXIS),
                (f"r_{name}_down", sp.on_skin((x, 12.4, z), down), down)]
    return out


def lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights: red and green on the drums' flanks, white on the stern's crown, the red pair at the rails' ends, the cabin's glow."""
    top = by_name["hull_stern"].anchor("top").position
    ends = np.array(sp.RAIL_LAMP) + [0.0, 0.0, 0.3 + LAMP_OUT]
    return {"starboard": np.array([sp.DRUM_X + sp.DRUM_R + LAMP_OUT, sp.DRUM_Y, 0.5 * sum(sp.DRUM_GRAY)]), "top": top + np.array([0.0, LAMP_OUT, 0.0]),
            "top_lamp": top + np.array([0.0, 3.0, 0.0]), "corners": [ends, ends * FLIP], "cabin": np.array(sp.EYE)}


def joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: the hull's at its cuts, a drum at its bracket, the rack under the hull, the gear at its mounts."""
    at = lambda z: np.array([0.0, sp.THRUST_Y, z])  # noqa: E731
    drum = by_name["drum_r"].anchor("joint").position
    return {"bow": at(sp.CUTS[0]), "middle": at(0.5 * sum(sp.CUTS)), "stern": at(sp.CUTS[1]), "drum_r": drum, "drum_l": drum * FLIP,
            "rack": np.array([0.0, 6.0, 0.0]), **{name: by_name[name].anchor("joint").position for name in GEAR}}


SURVEY = Craft(SURVEY_ID, 0.45, CHUNKS, SURVEY_LOOK, sp.assemble, dress, sp.THRUST_Y,
               (("l", "left", "engine_l", sp.ENGINE_R), ("r", "right", "engine_r", sp.ENGINE_R)), 0.0, sp.BRAKE.port, ports, lights, joints, no_docks,
               scale=sp.SCALE, far_mesh=True, cabin=ea_survey_cockpit.cabin, cabin_lamp=ea_survey_cockpit.CABIN_LAMP, add_ons=GEAR, backs=True, mouths=(sp.ENGINE_SLOT,), brake=sp.BRAKE)  # fmt: skip


def build(ctx: BuildContext) -> AssetOutputs:
    return build_craft(SURVEY, ctx)


__all__ = ["CHUNKS", "GEAR", "SURVEY", "SURVEY_ID", "build", "dress", "joints", "lights", "missing", "ports"]

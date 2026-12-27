"""``ea_survey_shuttle``: the survey shuttle, 47.5 m, an original design (``parts/ea_survey_shuttle.py``) in its look
(``styles/ea_survey_shuttle.py``), through the shuttles' shared build (``build_craft``). Unarmed. It docks in bays only, its gear folded,
so it has no docking port."""

from __future__ import annotations

import numpy as np

from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.seams import Cut, Feature, Hatch, SeamLayout
from ..core.textures import Marking
from ..parts import Part
from ..parts import ea_survey_cockpit
from ..parts import ea_survey_shuttle as sp
from ..styles.ea_shuttle import Look
from ..styles.ea_survey_shuttle import SURVEY_LOOK
from .ea_shuttles import NAV_CLEARANCE_M, Craft, Port, _bands, build_craft, no_docks, plating

SURVEY_ID = "ea_survey_shuttle"
FLIP = np.array([-1.0, 1.0, 1.0])
CHUNKS = ("bow", "middle", "stern", "boom_l", "boom_r", "mast")


def dress(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]:
    """Frames round the hull, hatches on roof and keel, the patchwork, then the ochre bands round the middle."""
    major: list[Feature] = [Cut(axis=2, at=z, level=1, width=1.4) for z in (8.6, *sp.CUTS)]
    full: list[Feature] = [Cut(axis=2, at=z, level=2) for z in (11.2, 18.0, 22.0, 26.0, 34.0, 38.0)]
    full += [
        Hatch(centre=(2.2, 3.7, 24.0), right=sp.X_AXIS, up=sp.Z_AXIS, size=(1.8, 2.4), corner_m=0.1, sunk=0.6, tone=0.92, level=2, facing=sp.Y_AXIS, min_dot=0.8),
        Hatch(centre=(0.0, -2.8, 28.0), right=sp.X_AXIS, up=sp.Z_AXIS, size=(3.0, 2.2), corner_m=0.1, sunk=0.6, tone=0.9, level=2,
              facing=(0.0, -1.0, 0.0), min_dot=0.8),
    ]
    layout = SeamLayout.of(major + full + plating(look, (2.6, 1.7), 2951)).mirrored_too()
    dressed = [cv.Piece(p.part.with_seams(layout), p.solid, p.side, p.fine) for p in pieces]
    return dressed, {"hull_mid": _bands("hull_mid", look)}


def ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS on the skin (``r_`` names are mirrored)."""
    down = (0.0, -1.0, 0.0)
    out: list[Port] = []
    for name, z, x in (("bow", 11.0, 2.6), ("stern", 37.0, 2.4)):
        out += [(f"r_{name}", sp.on_skin(z, sp.X_AXIS), sp.X_AXIS), (f"r_{name}_up", sp.on_skin(z, sp.Y_AXIS, x), sp.Y_AXIS),
                (f"r_{name}_down", sp.on_skin(z, down, x), down)]
    return out


def lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights on what never folds: the sponsons and the stern's vents."""
    x, y, z = sp.BOOM_ROOT
    top = by_name["hull_stern"].anchor("top").position
    return {"starboard": np.array([x + 0.5 + NAV_CLEARANCE_M, y - 0.6, z]), "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]),
            "top_lamp": top + np.array([0.0, 3.0, 0.0]), "cabin": np.array(sp.EYE)}


def joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away; the booms' and the mast's are the hinges they fold about."""
    at = lambda z: np.array([0.0, sp.AXIS_Y, z])  # noqa: E731
    boom = by_name["boom_r"].anchor("joint").position
    return {"bow": at(sp.CUTS[0]), "middle": at(0.5 * sum(sp.CUTS)), "stern": at(sp.CUTS[1]), "boom_r": boom, "boom_l": boom * FLIP,
            "mast": by_name["mast"].anchor("joint").position}


SURVEY = Craft(SURVEY_ID, 0.42, CHUNKS, SURVEY_LOOK, sp.assemble, dress, sp.AXIS_Y,
               (("l", "left", "engine_l", sp.BELL_R), ("r", "right", "engine_r", sp.BELL_R)), 0.0, sp.RETRO, ports, lights, joints, no_docks,
               far_mesh=True, cabin=ea_survey_cockpit.cabin, cabin_lamp=ea_survey_cockpit.CABIN_LAMP, add_ons=("boom_r", "boom_l", "mast"))  # fmt: skip


def build(ctx: BuildContext) -> AssetOutputs:
    return build_craft(SURVEY, ctx)

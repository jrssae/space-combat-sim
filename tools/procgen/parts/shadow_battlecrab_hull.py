"""The Shadow battlecrab's hull: one smooth body and 20 round limbs, from the measured spec (``assets/shadow_battlecrab.py``
picks the size; docs/assets-capital/ships/shadow_battlecrab.md).

* the body (``shadow_battlecrab_body``): the source model's two shells melted into one, with a collar where each limb
  leaves it (``shadow_battlecrab_limbs``); meshed once, thinned and cut into the damage sections by ``core/organic``;
* the limbs: ten starboard modules, whose port twins the framework mirrors;
* the hardpoints, each found from the skin as drawn: the two beam mouths (a beam starts a little off the skin), where the
  jump point weapon's ball forms, and where the fighters pass through the underside;
* the body's collision (``shadow_battlecrab_collision``).

Nothing here is a seam, a panel, a window or a lamp: the Shadows' skin has none (Q46), and the ship has no engine to draw.
All in the ship's frame at 1 000 m across (x starboard, y up, z aft from the foremost tip).
"""

from __future__ import annotations

import dataclasses
import functools
import math

import numpy as np

from ..core import civilian, organic, sdf
from ..core.geometry import Material
from . import capital as cp
from . import shadow_battlecrab_body as body
from . import shadow_battlecrab_collision as collision
from . import shadow_battlecrab_limbs as limbs

SPAN_M = 1000.0
COLLAR_BLEND_M = 3.0  # the fillet where a collar meets the body's own limb stub
CELL_M = 1.5  # the grid the body's skin is cut on
BODY_TRIANGLES = 52_000
BODY_TOLERANCE_M = 6.0  # how far the body's collision may stand off its skin (parts/shadow_battlecrab_collision.py)
BODY_MAX_SHAPES = 160  # for a section; the tolerance is met with far fewer
BODY_HULL_POINTS = 32
NORMAL_REACH_M = 1.5
SPLIT_Y = 70.5  # between the model's shells: the crown above, the core below
MIRROR = np.diag([-1.0, 1.0, 1.0])
# The limbs' damage sections: the upper shell's four, the long curved arm, the lower forward spines, the legs.
SECTION_OF = {1: "spines_r", 2: "spines_r", 3: "spines_r", 4: "spines_r", 5: "arm_r", 6: "claws_r", 7: "claws_r", 8: "legs_r", 9: "legs_r", 10: "legs_r"}
AHEAD, UP, DOWN = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0)
# Where the hardpoints are looked for: a ray from outside onto the skin (start, way).
MOUTH_A_RAY = ((0.0, 66.0, 200.0), (0.0, 0.0, 1.0))  # the body's front, on the middle line, where the shells join
MOUTH_B_RAY = ((0.0, -60.0, 330.0), (0.0, 1.0, 0.0))  # the middle of the underside
# Mouth A sits in a notch of the body's front, and from the skin itself the body would take most of its swing: its beam starts
# ahead of the skin, in the glow at its mouth. Mouth B's starts on the skin.
MOUTH_A_STANDS_OFF_M = 15.0
MOUTH_B_STANDS_OFF_M = 0.4
# Where the jump point weapon's ball forms: just off the crown's front edge on the middle line, where the upper spines'
# roots meet the body (the show's still collapse_01), 49 m up and ahead of mouth A.
BALL_RAY = ((0.0, 88.0, 200.0), (0.0, 0.0, 1.0))
BALL_STANDS_OFF = (0.0, 6.0, -26.0)
BALL_RADIUS_M = 15.0
# The six places on the underside the fighters pass through, starboard ones (x, z); port mirrors them.
FIGHTER_XZ = ((30.0, 300.0), (30.0, 335.0), (60.0, 362.0))
BEAM_SWING_DEG = 175.0  # "almost 180 degrees each way": what the mount asks for; the hull's own shadow is swept in the game
BEAM_APERTURE_M = 9.0
BEAM_WEAPON = "ancient_slicer"


def _both(values: list) -> list:
    return [v for value in values for v in (value, value.mirrored(0))]


@functools.lru_cache(maxsize=1)
def _fields() -> tuple[sdf.Field, tuple[sdf.Field, ...]]:
    """The body's field, and the parts it is melted from (the model's middle, then every limb's collar)."""
    balls = [limbs.cleared(limb) for limb in limbs.limbs()]
    middles = np.concatenate([m for m, _ in balls] + [m * [-1.0, 1.0, 1.0] for m, _ in balls])
    radii = np.concatenate([r for _, r in balls] * 2)
    core = body.body(middles, radii)
    collars = _both([limbs.collar(limb) for limb in limbs.limbs()])
    return sdf.smooth_union(core, *collars, blend=COLLAR_BLEND_M), (core, *collars)


def body_field() -> sdf.Field:
    return _fields()[0]


def shading_field() -> sdf.Field:
    """The body's field with every limb's section going on past its collar: the body's normals are taken from it, so the
    skin shines on over the place where it sinks into a limb."""
    return sdf.smooth_union(_fields()[1][0], *_both([limbs.section(limb) for limb in limbs.limbs()]), blend=COLLAR_BLEND_M)


def _solid_field() -> sdf.Field:
    """The body as it collides: every limb's section ends where the limb's own hulls have taken over, short of the drawn
    collar's end."""
    return sdf.smooth_union(_fields()[1][0], *_both([limbs.section(limb, 1.0) for limb in limbs.limbs()]), blend=COLLAR_BLEND_M)


def on_skin(ray: tuple[tuple[float, float, float], tuple[float, float, float]], step_m: float = 0.25, reach_m: float = 400.0) -> np.ndarray:
    """Where a ray from outside first meets the body's skin."""
    start, way = (np.asarray(v, dtype=float) for v in ray)
    along = np.arange(0.0, reach_m, step_m)
    values = body_field()(start + along[:, None] * way)
    inside = np.nonzero(values < 0.0)[0]
    if len(inside) == 0 or inside[0] == 0:
        raise ValueError(f"the ray from {start} does not meet the body from outside")
    k = int(inside[0])
    t = along[k - 1] + step_m * values[k - 1] / (values[k - 1] - values[k])
    return start + t * way


def hardpoints() -> dict[str, list[cp.Hardpoint]]:
    """The body's hardpoints by section. Mouth A rests pointing ahead and mouth B down, each where its beam starts, off the
    skin; the ball forms over the crown; the fighters leave straight down through the skin (no bay, door or hatch: Q223)."""
    beam = {"weapon": BEAM_WEAPON, "arc_deg": BEAM_SWING_DEG, "aperture_m": BEAM_APERTURE_M}
    a = on_skin(MOUTH_A_RAY) + MOUTH_A_STANDS_OFF_M * np.array(AHEAD)
    b = on_skin(MOUTH_B_RAY) + MOUTH_B_STANDS_OFF_M * np.array(DOWN)
    ball = on_skin(BALL_RAY)
    core = [cp.Hardpoint("beam_a", cp.BEAM, tuple(a), AHEAD, UP, dict(beam)), cp.Hardpoint("beam_b", cp.BEAM, tuple(b), DOWN, AHEAD, dict(beam))]
    for k, (x, z) in enumerate(FIGHTER_XZ):
        for side, sx in (("r", 1.0), ("l", -1.0)):
            at = on_skin(((sx * x, -60.0, z), (0.0, 1.0, 0.0)))
            core.append(cp.Hardpoint(f"fighter_{k}_{side}", cp.MARK, tuple(at), DOWN, AHEAD, {"role": "fighter_exit"}))
    crown = [cp.Hardpoint("collapse_ball", cp.MARK, tuple(ball + np.array(BALL_STANDS_OFF)), AHEAD, UP,
                          {"role": "muzzle", "weapon": "jump_point_collapse", "radius_m": BALL_RADIUS_M})]
    return {"core": core, "crown": crown}


def modules(skin: Material, limb_skin: Material, cell_m: float = CELL_M, body_triangles: int = BODY_TRIANGLES) -> list[cp.Module]:
    """Every module at 1 000 m, in its section: the body's two, then the ten starboard limbs."""
    field = body_field()
    wide = 4.0 * SPAN_M
    regions = {"crown": sdf.box((wide, wide, wide), (0.0, SPLIT_Y + 0.5 * wide, 0.0)), "core": sdf.box((wide, wide, wide), (0.0, SPLIT_Y - 0.5 * wide, 0.0))}
    cut = functools.partial(organic.sectioned, regions=regions, cell_m=cell_m, triangles=body_triangles, material=skin, tolerance_m=BODY_TOLERANCE_M,
                            max_pieces=1, skin=cp.SKIN_HULL)
    out = cut(field, hardpoints=hardpoints())
    # The body's own collision in place of the framework's one hull a section: cut where the body is hollow.
    solid = _solid_field()
    skin_points = np.concatenate([m.part.mesh.vertices for m in cut(solid)])
    bands = {"crown": (SPLIT_Y, math.inf), "core": (-math.inf, SPLIT_Y)}
    out = [dataclasses.replace(m, shapes=tuple(collision.body_shapes(m.name, skin_points, solid, bands[m.name], BODY_TOLERANCE_M, BODY_MAX_SHAPES,
                                                                   BODY_HULL_POINTS))) for m in out]
    for limb in limbs.limbs():
        made = limbs.module(limb, limb_skin)
        named = dataclasses.replace(made, part=dataclasses.replace(made.part, name=f"{limb.name}_r"),
                                    shapes=tuple(s.renamed(s.name.replace(limb.name, f"{limb.name}_r", 1)) for s in made.shapes))
        out.append(named.in_section(SECTION_OF[limb.number]))
    shading = shading_field()
    # The body's normals from the field over a wider reach than its grid's cell, so the grid does not show in its shine.
    return [m if m.part.mesh.vertex_normal is None or m.name.startswith("limb_") else
            dataclasses.replace(m, part=dataclasses.replace(m.part, mesh=dataclasses.replace(m.part.mesh, vertex_normal=shading.normals(m.part.mesh.vertices, NORMAL_REACH_M))))
            for m in out]


def scaled(module: cp.Module, k: float) -> cp.Module:
    """A module ``k`` times as big about the foremost tip, with every length its hardpoints carry."""
    if k == 1.0:
        return module
    grown = lambda v: [round(k * float(c), 3) for c in v] if isinstance(v, list | tuple) else round(k * float(v), 3)  # noqa: E731
    points = tuple(dataclasses.replace(h, params={n: grown(v) if n.endswith("_m") else v for n, v in h.params.items()})
                   for h in (p.transformed(k * np.eye(3)) for p in module.hardpoints))
    return dataclasses.replace(module, part=civilian.scaled_part(module.part, k), shapes=tuple(q.transformed(k * np.eye(3)) for q in module.shapes),
                               hardpoints=points, solid=None if module.solid is None else civilian.scaled_solid(module.solid, k))


__all__ = ["BALL_RADIUS_M", "BEAM_APERTURE_M", "BEAM_SWING_DEG", "BEAM_WEAPON", "BODY_TRIANGLES", "CELL_M", "FIGHTER_XZ", "SECTION_OF", "SPAN_M", "body_field", "hardpoints", "modules", "on_skin", "scaled", "shading_field"]

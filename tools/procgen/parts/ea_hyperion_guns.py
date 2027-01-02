"""The Hyperion's guns: the hooded dome turrets on the roofs, the flanks and the drums under the tower, the roof cannons in the deck's well, the
beam emitters in the side wings' fronts and the four round covers of the torpedo tubes on the module's roof.

A roof cannon's cradle and barrels tilt, so they are a model of their own (:func:`cannon_rig`), one for both sides; the hull carries the cheeks.

A dome turret is built on a mount (+y its normal, -z its front). The hull carries the smooth dome; the hood that turns round it and the twin
barrels that tilt in it are models of their own (:func:`dome_rig`), resting as the pictures show them, the barrels raised."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import collision as col
from ..core import crossing
from ..core.geometry import Mesh, rotation_x
from ..styles import Style
from . import capital as cp
from . import capital_lofts as lofts
from . import capital_solids as cs
from . import grid_turret_kit as kit
from .ea_hyperion_dims import DARK, HULL, MODULE_Y, PANEL, WELL_FLOOR

REST_DEG = 30.0  # a dome's barrels at rest, about as the deck's and the crown's stand in (6)
HOOD_W = 0.35  # the hood's half width over the dome's radius (the flank dome of (6))


DOME_TILT_DEG, INTERCEPTOR_TILT_DEG = (-5.0, 85.0), (0.0, 90.0)
# The models of what turns on a dome, each for the domes up to a radius: a hood built for 15.3 m sits on the tower's 15.6 and the drums' 15.0.
DOME_RIGS, DOME_RIG_VERSION = {15.3: "ea_hyperion_dome_small", 21.3: "ea_hyperion_dome_deck", 23.0: "ea_hyperion_dome_flank"}, 1
DOME_SEEN_RAD = 0.003  # a hood is as long as two of its barrels, so it draws from further off than a bare pair


def dome_rig_radius(radius: float) -> float:
    """The radius the model that stands on a dome of ``radius`` is built for."""
    return min(DOME_RIGS, key=lambda r: abs(r - radius))


def _dome_heights(r: float) -> tuple[float, float]:
    foot = 0.06 * r
    return foot, foot + r  # the foot's top, the crown


def dome_turret(name: str, radius: float, s: Style, kind: str = cp.TURRET) -> cp.Module:
    """What stands still of a dome turret: the smooth dark dome on its foot. What turns on it is the model its mount names (:func:`dome_rig`);
    the mount stands on the dome's axis, as high as the barrels' trunnion."""
    r = radius
    dark, dome_mat = s.material("dark_steel"), s.material("turret_dome")
    foot, top = _dome_heights(r)
    arc = [(foot + r * np.sin(a), r * np.cos(a)) for a in np.linspace(0.0, 0.5 * np.pi, 13)[1:-1]]
    profile = [(0.0, 0.0), (0.0, 1.07 * r), (foot, 1.07 * r), (foot, r), *arc, (top, 0.0)]
    dome = cs.round_body("dome", (0.0, 0.0, 0.0), (0.0, top, 0.0), profile, s, [dark, dark, dark, *([dome_mat] * 12)], sides=40, creases={1, 2, 3}, skin=cp.SKIN_FITTING)
    held = cs.round_body("dome", (0.0, 0.0, 0.0), (0.0, top, 0.0), [(0.0, 1.07 * r), *((d, 1.01 * w_) for d, w_ in arc[1::4]), (foot + 1.01 * r, 0.12 * r)], s, sides=16).shapes
    tilt = INTERCEPTOR_TILT_DEG if kind == cp.INTERCEPTOR else DOME_TILT_DEG
    built = dome_rig_radius(r)
    turn = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(tilt), "rest_tilt_deg": REST_DEG, "barrels_meet": True}
    params = {"traverse_deg": 180.0, "elevation_deg": list(tilt), "rig": DOME_RIGS[built], "rig_up": (0.0, 1.0, 0.0), "arc": turn}
    length = round(DOME_BARREL * built, 3)
    params |= {"radius_m": round(r, 3)} if kind == cp.INTERCEPTOR else {"barrel_m": length, "barrels": 2}
    point = cp.Hardpoint(name, kind, (0.0, top + PIN_UP * r, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), params)
    shapes = tuple(q.renamed(f"{name}_{k}") for k, q in enumerate(held))
    return dataclasses.replace(cs.compound(name, [dome]), hardpoints=(point,), shapes=shapes, fine=0.5)


PIN_UP, PIN_AHEAD, DOME_BARREL = 0.06, 0.12, 1.02  # the trunnion over the crown and ahead of the axis, and a barrel's length, over the radius


def dome_rig(radius: float, s: Style) -> kit.Rig:
    """What turns on a dome of ``radius``: the raised hood that runs over it from front to back with the gun block at its crown, and the twin
    barrels that tilt out of the block. Its origin is the mount: on the dome's axis, as high as the trunnion."""
    r = radius
    foot, top = _dome_heights(r)
    down = np.array([0.0, -(top + PIN_UP * r), 0.0])
    w, lift = HOOD_W * r, 0.055 * r
    rings = []
    for a in np.radians(np.linspace(12.0, 142.0, 15)):  # from the back over the top
        c, d = np.cos(a), np.sin(a)
        out = [(x, foot + (r * k) * d, (r * k) * c) for x, k in ((w, 0.9), (w, 1.0 + 0.6 * lift / r), (w - 0.5 * lift, 1.0 + lift / r), (-w + 0.5 * lift, 1.0 + lift / r), (-w, 1.0 + 0.6 * lift / r), (-w, 0.9))]
        rings.append(np.array(out) + down)
    hood = lofts.shell("hood", rings, s, "turret_hood", [], skin_kind=cp.SKIN_FITTING, covered=False)
    block = cs.convex("block", [tuple(np.array(p) + down) for p in _block_corners(r)], s, dataclasses.replace(DARK, side="turret_hood", deck="turret_hood"), skin=cp.SKIN_FITTING)
    length, bore_r = DOME_BARREL * r, max(0.032 * r, 0.42)
    bar, bore = s.material("barrel"), s.material("bore")
    profile = [(0.0, 0.0), (0.0, 1.9 * bore_r), (0.45 * length, 1.9 * bore_r), (0.5 * length, bore_r), (0.93 * length, bore_r), (0.93 * length, 1.35 * bore_r), (length, 1.35 * bore_r), (length, 0.6 * bore_r),
               (length - 1.6 * bore_r, 0.0)]
    pin = (0.0, 0.0, -PIN_AHEAD * r)
    guns = [cs.round_body(f"gun_{k}", (x, 0.0, pin[2]), (x, 0.0, pin[2] - length), profile, s, [*([bar] * 7), bore], sides=18, creases={1, 2, 3, 4, 5, 6, 7}) for k, x in enumerate((0.1 * r, -0.1 * r))]
    yaw = kit.Node(kit.YAW, (("hood", hood.part.mesh), ("block", block.part.mesh)))
    pitch = kit.Node(kit.PITCH, tuple((f"gun_{k}", g.part.mesh) for k, g in enumerate(guns)), kit.YAW, pin)
    return kit.Rig(DOME_RIGS[r], DOME_RIG_VERSION, (yaw, pitch), pin, ((0.1 * r, 0.0, -length), (-0.1 * r, 0.0, -length)), volley=1, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0,
                   muzzle_radius_m=0.6 * bore_r, atlas_px=512, panel_m=4.0, extra={"min_elevation_deg": DOME_TILT_DEG[0], "max_elevation_deg": INTERCEPTOR_TILT_DEG[1], "seen_rad": DOME_SEEN_RAD})  # fmt: skip


def _block_corners(r: float) -> list[tuple[float, float, float]]:
    """The gun block's corners over a dome of ``r``, from the dome's foot."""
    _, top = _dome_heights(r)
    return [(sx * bx, y, z) for sx in (-1.0, 1.0) for bx, y, z in ((0.3 * r, top - 0.12 * r, 0.3 * r), (0.3 * r, top - 0.14 * r, -0.34 * r), (0.2 * r, top + 0.19 * r, 0.12 * r), (0.2 * r, top + 0.16 * r, -0.2 * r))]


def dome_shapes(radius: float) -> dict[str, tuple[col.Shape, ...]]:
    """What a shot meets of the model: each barrel about the trunnion, and the gun block with the hood's crown. The hood's foot hugs the dome."""
    r = radius
    _, top = _dome_heights(r)
    down, bore_r, turn = top + PIN_UP * r, max(0.032 * r, 0.42), 2.0 * np.pi * np.arange(8) / 8
    barrels = tuple(col.hull(f"gun_{k}", np.array([(x + 1.9 * bore_r * np.cos(t), 1.9 * bore_r * np.sin(t), z) for t in turn for z in (0.0, CANNON_CLEAR_M - DOME_BARREL * r)])) for k, x in enumerate((0.1 * r, -0.1 * r)))
    return {"pair": barrels, "carriage": (col.hull("block", np.array([(x, y - down, z) for x, y, z in _block_corners(r)])),)}


# --- the roof cannons ---------------------------------------------------------------------------------------------------------------
CANNON_RIG, CANNON_VERSION = "ea_hyperion_cannon", 1  # the model of what moves, one for both sides
CANNON_X, CANNON_Y, CANNON_Z = 9.1, 50.5, 207.0  # each mount's hinge, on the line of the model's barrels
CANNON_REST_DEG, CANNON_LENGTH, CANNON_GAP = 12.0, 50.0, 3.4  # as the model's rest, tips and all; the barrels stand this far above and below the hinge's line
CANNON_TILT_DEG = (-4.0, 41.0)  # 45 degrees in all, from the lowest at which the lower barrel's shot clears the front of the bow's roof
CANNON_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it


def roof_cannon(name: str, s: Style) -> cp.Module:
    """What stands still of the starboard roof cannon: the two cheeks on the well's floor, with the hinge its model tilts on."""
    x, y, z = CANNON_X, CANNON_Y, CANNON_Z
    floor = WELL_FLOOR - 0.3
    cheeks = [cs.convex("cheek", [(x + sx + dx, yy, zz) for dx in (-0.7, 0.7) for yy, zz in ((floor, z - 6.0), (floor, z + 7.0), (y + 2.6, z - 2.4), (y + 2.6, z + 2.8))], s, PANEL, skin=cp.SKIN_FITTING)
              for sx in (-4.3, 4.3)]
    arc = {"side": "ahead", "from_deg": 0.0, "to_deg": 0.0, "rest_deg": 0.0, "tilt_deg": list(CANNON_TILT_DEG), "rest_tilt_deg": CANNON_REST_DEG}
    params = {"traverse_deg": 0.0, "elevation_deg": list(CANNON_TILT_DEG), "barrel_m": CANNON_LENGTH, "barrels": 2, "rig": CANNON_RIG, "rig_up": [0.0, 1.0, 0.0], "arc": arc}
    point = cp.Hardpoint(name, cp.TURRET, (x, y, z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), params)
    return dataclasses.replace(cs.compound(name, cheeks), hardpoints=(point,), fine=0.4)


def cannon_rig(s: Style) -> kit.Rig:
    """The roof cannon's moving model, level: the hinge between the cheeks, and the cradle with two stacked barrels that tilts on it. Its
    origin is the hinge's middle."""
    hinge = cs.round_body("hinge", (-5.6, 0.0, 0.0), (5.6, 0.0, 0.0), [(0.0, 0.0), (0.0, 2.0), (11.2, 2.0), (11.2, 0.0)], s, s.material("nozzle"), sides=20, creases={1, 2})
    cradle = cs.convex("cradle", [(dx, b, -a) for dx in (-2.7, 2.7) for a, b in _CRADLE], s, DARK)
    bar, bore, sleeve = s.material("barrel"), s.material("bore"), s.material("turret_hood")
    length = CANNON_LENGTH - 6.0
    profile = [(0.0, 0.0), (0.0, 1.95), (20.0, 1.95), (21.0, 1.2), (0.62 * length, 1.2), (0.62 * length, 1.5), (0.65 * length, 1.5), (0.65 * length, 1.1), (length - 4.0, 1.1), (length - 4.0, 1.5), (length, 1.5), (length, 0.85),
               (length - 3.0, 0.0)]
    guns = [cs.round_body(name, (0.0, y, -6.0), (0.0, y, -CANNON_LENGTH), profile, s, [sleeve, sleeve, sleeve, *([bar] * 8), bore], sides=20, creases=set(range(1, 12))) for name, y in _BARRELS]
    tilts = tuple((name, m.part.mesh) for name, m in (("cradle", cradle), *zip((n for n, _ in _BARRELS), guns, strict=True)))
    muzzles = tuple((0.0, y, -CANNON_LENGTH) for _, y in _BARRELS)
    return kit.Rig(CANNON_RIG, CANNON_VERSION, (kit.Node(kit.YAW, (("hinge", hinge.part.mesh),)), kit.Node(kit.PITCH, tilts, kit.YAW)), (0.0, 0.0, 0.0), muzzles, volley=2, deploy_s=0.0,
                   traverse_deg=0.0, arc_deg=0.0, muzzle_radius_m=0.85, atlas_px=1024, panel_m=4.0, extra={"min_elevation_deg": CANNON_TILT_DEG[0], "max_elevation_deg": CANNON_TILT_DEG[1]})  # fmt: skip


def cannon_shapes() -> tuple[col.Shape, ...]:
    """The collision of what tilts: the cradle and the two barrels, in the hinge's frame."""
    turn = 2.0 * np.pi * np.arange(8) / 8
    barrels = [col.hull(name, np.array([(1.95 * np.cos(t), y + 1.95 * np.sin(t), z) for t in turn for z in (-6.0, CANNON_CLEAR_M - CANNON_LENGTH)])) for name, y in _BARRELS]
    return (col.hull("cradle", np.array([(dx, b, -a) for dx in (-2.7, 2.7) for a, b in _CRADLE])), *barrels)


_CRADLE = ((-7.0, -4.0), (-7.0, 4.0), (-8.4, 0.0), (14.0, -5.4), (14.0, 5.4), (-2.0, -5.4), (-2.0, 5.4))  # its side's corners: ahead of the hinge, above it
_BARRELS = (("barrel_low", -CANNON_GAP), ("barrel_high", CANNON_GAP))


def cannons_at_rest(s: Style) -> list[tuple[str, Mesh]]:
    """Both roof cannons' moving models as they rest on the ship, for pictures and scores."""
    whole = Mesh.concatenate([m for n in cannon_rig(s).nodes for _, m in n.meshes])
    return [(f"plasma_heavy_{side}", whole.transformed(rotation_x(np.radians(CANNON_REST_DEG)), np.array([x, CANNON_Y, CANNON_Z]))) for side, x in (("r", CANNON_X), ("l", -CANNON_X))]


# --- the beams and the torpedo tubes --------------------------------------------------------------------------------------------------
BEAM_AT = (91.0, -33.0, 424.0)  # low and outboard in the wing's front, clear of the flank dome ahead of it
BEAM_R = 5.0


def beam_emitter(name: str, s: Style) -> cp.Module:
    """A round lens in a deep collar in the wing's front. The two beams swing in to cross at the target's range, parallel at most."""
    x, y, z = BEAM_AT
    r = BEAM_R
    hull, dark, bore, lens = s.material("hull_panel"), s.material("hull_dark"), s.material("bore"), s.material("beam_lens")
    back = z + 31.0
    profile = [(0.0, 0.0), (0.0, 1.35 * r), (27.0, 1.35 * r), (28.4, 1.25 * r), (31.0, 1.2 * r), (31.0, r), (27.5, 0.86 * r), (27.5, 0.62 * r), (28.6, 0.4 * r), (29.0, 0.0)]
    body = cs.round_body(name, (x, y, back), (x, y, z), profile, s, [dark, hull, hull, hull, dark, bore, bore, lens, lens], sides=32, creases={1, 2, 3, 4, 5, 6, 7}, skin=cp.SKIN_FITTING)
    body = dataclasses.replace(body, shapes=cs.round_body(name, (x, y, back), (x, y, z), [(0.0, 1.35 * r), (31.0, 1.25 * r)], s, dark, sides=12).shapes)
    point = cp.Hardpoint(name, cp.BEAM, (x, y, z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"aperture_m": round(1.6 * r, 2)})
    return dataclasses.replace(body, hardpoints=(crossing.locked_ahead(point),))


COVER_AT = ((43.0, 828.0), (43.0, 870.0))  # the starboard covers, half way from the roof's dome to its edge; the port ones are their twins
COVER_R = 9.0
TUBE_ARC_DEG = 125.0  # half of a tube's cone round straight up: a torpedo turns down onto a target at the ship's own height


def torpedo_cover(name: str, at_: tuple[float, float], s: Style) -> cp.Module:
    """A round lid over a vertical launch tube, in two halves that part to let the torpedo out."""
    x, z = at_
    y, r = MODULE_Y[1], COVER_R
    lid, dark, rim = s.material("cover_lid"), s.material("hull_dark"), s.material("hull_panel")
    dome = [(1.0 + 3.2 * np.sin(a), (r - 0.9) * np.cos(a)) for a in np.linspace(0.0, 0.5 * np.pi, 9)[1:-1]]
    profile = [(0.0, 0.0), (0.0, r + 0.9), (1.2, r + 0.6), (1.2, r - 0.3), (0.7, r - 0.4), (0.7, r - 0.9), (1.0, r - 0.9), *dome, (4.2, 0.0)]
    body = cs.round_body(name, (x, y - 0.4, z), (x, y + 3.8, z), profile, s, [dark, rim, rim, dark, dark, lid, *([lid] * 8)], sides=40, creases={1, 2, 3, 4, 5, 6}, skin=cp.SKIN_FITTING)
    body = dataclasses.replace(body, shapes=cs.round_body(name, (x, y - 0.4, z), (x, y + 3.8, z), [(0.0, r + 0.9), (1.4, r), (4.2, 0.35 * r)], s, lid, sides=12).shapes)
    seam = cs.convex("seam", [(x + dx, yy, z + dz) for dx in (-0.22, 0.22) for yy, dz in ((y + 0.4, -r + 0.9), (y + 0.4, r - 0.9), (y + 3.0, -5.0), (y + 3.0, 5.0), (y + 3.85, -1.5), (y + 3.85, 1.5))], s, DARK)
    point = cp.Hardpoint(name, cp.MISSILE, (x, y + 4.4, z), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), {"cells": [1, 1], "cell_m": round(1.6 * r, 2), "arc_deg": TUBE_ARC_DEG})
    return dataclasses.replace(cs.compound(name, [body, seam]), shapes=body.shapes, hardpoints=(point,))


__all__ = ["DOME_RIGS", "BEAM_AT", "CANNON_LENGTH", "CANNON_REST_DEG", "CANNON_RIG", "CANNON_TILT_DEG", "CANNON_X", "CANNON_Y", "CANNON_Z", "COVER_AT", "COVER_R", "HULL", "REST_DEG", "beam_emitter", "cannon_rig",
           "cannon_shapes", "cannons_at_rest", "dome_rig", "dome_shapes", "dome_turret", "roof_cannon", "torpedo_cover"]

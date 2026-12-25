"""``drazi_sky_serpent``: the Drazi Sky Serpent heavy fighter, a pooled AI fighter (M10-T39, Q106; docs/assets-fighters.md,
"Sky Serpent"; repainted from its own stills by T93, Q111).

Composition only: parts from ``parts/sky_serpent.py`` (and the Sentri's span lofts, the Nial's plate) on the fighter's own colours in
the Drazi texture pack (``styles/drazi.SKY_SERPENT``), the plating drawn by ``layouts.sky_serpent()``, and every output derived
from the placed parts by the faction fighters' shared writer (``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

The shape is the reference model's (``references/Drazi_Sky_serpant_fighter_19m.stl`` at 19.12 m, Q106;
never committed), held to the 90 % rule. Its pointed cone is the bow and the round bulb the tail (the maintainer, Q112; T39
had them the other way round). Authored frame, metres: the reference's ship frame, the cone's tip at z = 0 and +z aft (Godot's -Z
forward), x and y on the reference's box centre:

* a long fuselage from a pointed cone (the canopy on its top, spikes reaching forward) to a round tail bulb, a dorsal spine along
  its top;
* a dorsal housing with a U-shaped run of windows, the pilot's cabin behind them (``parts/drazi_sky_serpent_cockpit.py``);
* two gull wings rising from its flanks to a gun pod each (x +-4.5, y +1.8), a short fin outboard of each pod;
* a third gun pod under the tail on a pylon; each pod's gun in its pointed front, twin drive nozzles in its blunt tail.

The sample set is exactly mirror-symmetric in x; the measured skin's samples' centroid's y and z are moved to the origin, so the
hardpoints frame equals the rendered frame. The mesh is the table thinned (T94, ``placed_parts``): the mass, the frame and the
collision boxes stay the full table's. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

import dataclasses

from collections.abc import Callable, Sequence
from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, lathe
from ..core.obj import write_obj
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Anchor, Part, layouts
from ..parts import drazi_sky_serpent_cockpit as cockpit
from ..parts import sky_serpent_shells as shells
from ..parts.cabin_kit import cleared
from ..parts.frazi import retro_port
from ..parts.nial import plate
from ..parts.propulsion import pilot_tags
from ..parts.sentri import SpanStation, span_boxes
from ..parts.sky_serpent import (LEAN_TOL_M, EggStation, Hidden, bored_pod, egg_boxes, fittings, gun_mouth, lean, measured, measured_loft, measured_rings,
                                 measured_solid, ring_boxes, shifted)
from ..styles import Style
from ..styles.drazi import PORT_GLOW_SRGB, RUST, SKY_SERPENT
from ..styles.ea_civilian import lin
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "drazi_sky_serpent"
STYLE = SKY_SERPENT
GENERATOR_VERSION = 4
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas

# The reference model: its file's axes onto (right, up, aft) at T01's length (Q106); the 90 % rule scores against it.
REFERENCE_LENGTH_M = 19.12
REFERENCE_MAPPING = ("-x", "+z", "+y")  # the cone is the bow (Q112)

DEFAULT_SPACING_M = 0.06
BURIED_MARGIN_M = 0.01
LEAN_BURIED_M = 0.03  # the lean mesh may leave the table only this deep inside another shell, so no seam opens at a junction (T94)
# How far each table's lean loft may leave it (T94; the rest LEAN_TOL_M): the small parts further, the tail bulb and the strakes
# less, since the fuselage's last section is small enough for a centimetre to show.
LEAN_TOLS = {"body_aft": 0.006, "strake": 0.006, "wing": 0.015,
             **dict.fromkeys(("fin", "collar_low", "collar_high", "keel", "ridge", "deck", "pylon"), 0.02)}
CHASE_ANCHOR = (0.0, 5.0, 22.0)
CHUNK_ORDER = ("hull", "wing_l", "wing_r", "pod")
MUZZLE_ORDER = ("left", "bottom", "right")  # a gun in each pod, taking turns (ALTERNATING)
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.0
NAV_LAMP_RANGE_M = 5.5
NAV_CABIN_RANGE_M = 1.4


def _eggs(rows: tuple[tuple[float, ...], ...]) -> tuple[EggStation, ...]:
    return tuple(EggStation(*row) for row in rows)


# --- the parametric description (authored frame; measured off the reference's sections) --------------------------------------
# The fuselage: z, half width, belly, top, the height of its widest line, the section's power (diamond at the cone, rounder aft).
BODY = _eggs((
    (0.52, 0.05, 0.85, 0.9, 0.88, 2.0), (0.57, 0.355, 0.548, 1.016, 0.886, 1.9), (0.72, 0.619, 0.476, 1.056, 0.814, 1.9),
    (1.02, 0.772, 0.021, 1.138, 0.823, 1.4), (1.52, 1.018, -0.114, 1.255, 0.836, 1.5), (2.12, 1.285, -0.276, 1.38, 0.848, 1.5),
    (2.82, 1.51, -0.405, 1.48, 0.848, 1.5), (3.52, 1.674, -0.53, 1.575, 0.844, 1.5), (4.32, 1.831, -0.605, 1.992, 0.846, 1.3),
    (5.12, 1.945, -0.665, 2.018, 0.845, 1.4), (5.92, 2.019, -0.703, 2.029, 0.838, 1.4), (6.72, 2.067, -0.71, 2.042, 0.826, 1.4),
    (7.52, 2.088, -0.717, 2.055, 0.809, 1.4), (8.32, 2.085, -0.701, 2.047, 0.788, 1.3), (9.12, 2.067, -0.669, 2.01, 0.764, 1.3),
    (9.92, 2.036, -0.638, 1.927, 0.738, 1.3), (10.72, 2.0, -0.608, 1.84, 0.717, 1.3), (11.52, 1.961, -0.581, 1.722, 0.702, 1.3),
    (12.32, 1.92, -0.553, 1.717, 0.674, 1.2), (13.12, 1.881, -0.539, 1.817, 0.638, 1.1), (13.92, 1.842, -0.613, 1.904, 0.615, 1.0),
    (14.72, 1.803, -0.669, 1.961, 0.601, 1.1), (15.52, 1.739, -0.695, 1.961, 0.603, 1.1), (16.32, 1.632, -0.63, 1.867, 0.602, 1.1),
    (16.92, 1.506, -0.513, 1.727, 0.605, 1.2), (17.52, 1.292, -0.324, 1.488, 0.611, 1.3), (18.12, 0.994, -0.018, 1.273, 0.613, 1.3),
    (18.52, 0.698, 0.175, 1.079, 0.612, 1.5), (18.82, 0.409, 0.375, 0.88, 0.616, 1.0), (18.99, 0.12, 0.52, 0.72, 0.62, 1.0),
))  # fmt: skip
GLASS_Z = (2.0, 3.4)  # the canopy along the cone's top
GLASS_UP = 0.7  # how squarely up the glazed surface faces
# A gun pod from its pointed front (z = 0), centred on y = 0: every pod is this one, moved.
POD = _eggs((
    (0.0, 0.05, -0.03, 0.03, 0.0, 2.0), (0.07, 0.415, -0.222, 0.222, 0.0, 3.0), (0.27, 0.62, -0.358, 0.358, 0.0, 3.0),
    (0.57, 0.666, -0.389, 0.389, 0.0, 3.0), (1.27, 0.898, -0.567, 0.566, 0.0, 2.6), (2.77, 0.941, -0.522, 0.521, 0.0, 3.4),
    (4.77, 0.945, -0.516, 0.516, 0.0, 3.4), (6.77, 0.906, -0.473, 0.473, 0.0, 3.4), (8.77, 0.836, -0.45, 0.451, 0.0, 2.6),
    (9.77, 0.761, -0.407, 0.399, 0.0, 2.7), (10.17, 0.711, -0.369, 0.355, 0.0, 3.1), (10.47, 0.669, -0.327, 0.328, 0.0, 3.5),
    (10.77, 0.598, -0.283, 0.283, 0.0, 3.5),
))  # fmt: skip
POD_LENGTH = 10.77
VENTRAL_POD = (0.0, -1.775, 8.35)  # x, y, z of a pod's pointed front
WING_POD = (4.514, 1.775, 2.78)
BORE_DX = 0.326  # the twin drive bores either side of a pod's centre, sunk into its blunt tail
BORE_R = 0.25
BORE_FROM = 9.74  # from the pod's front
SKIN_BORE_FROM = 9.72  # the same on the measured skin, which the mass comes from
# Each pod's gun: a round bore in its pointed front's face (0.57 m by 0.30 m, already blunt), a dark barrel whose floor carries the
# pale glow T93 painted over the whole tip; the muzzle sits at the bore's mouth.
GUN_BORE_R = 0.11
GUN_BORE_DEPTH_M = 0.3
# The paint the stills show: the cone rust-red back to CONE_Z, each pod's first POD_TIP_M rust-red round its gun's glowing bore,
# two rows of lit ports on each flank of the tail bulb.
CONE_Z = 4.2
POD_TIP_M = 1.4
PORTS = ((16.8, 0.75), (2.4, 0.9), (0.6, 0.45), (0.44, 0.34))  # centre (z, y), size, pitch, port: metres along z and y
PORT_STRENGTH = 3.0
PORTS_LIT = 0.85


def _span(rows: tuple[tuple[float, ...], ...]) -> tuple[SpanStation, ...]:
    """Wing sections, each a slab with its edges thinned a little."""
    out = []
    for x, z_le, z_te, y_low, y_high in rows:
        chord, thick = z_te - z_le, y_high - y_low
        out.append(SpanStation(x, z_le, z_te, y_low, y_high, min(0.12, 0.4 * thick), min(0.5, 0.3 * chord), min(0.5, 0.3 * chord),
                               min(0.06, 0.4 * thick)))
    return tuple(out)


# x, leading edge z, trailing edge z, belly y, top y: the gull wing from the fuselage up into the pod, and the fin outboard of it.
WING = _span((
    (1.7, 3.79, 5.43, 0.59, 1.13), (1.9, 3.92, 10.4, 0.56, 1.17), (2.1, 4.07, 10.06, 0.7, 1.2), (2.4, 4.28, 9.41, 0.87, 1.34),
    (2.7, 4.41, 8.83, 1.02, 1.48), (3.0, 4.39, 8.38, 1.16, 1.62), (3.3, 4.22, 8.07, 1.31, 1.76), (3.5, 4.03, 7.93, 1.4, 1.86),
    (3.65, 3.78, 7.79, 1.45, 2.01), (3.8, 3.72, 7.72, 1.5, 2.05),
))  # fmt: skip
FIN = _span((
    (5.2, 4.47, 8.37, 1.47, 1.96), (5.35, 4.54, 8.28, 1.45, 1.93), (5.5, 4.62, 8.18, 1.42, 1.88), (5.9, 4.87, 7.86, 1.34, 1.71),
    (6.3, 5.11, 7.51, 1.27, 1.53), (6.5, 5.57, 7.32, 1.23, 1.43), (6.57, 6.78, 7.18, 1.26, 1.32),
))  # fmt: skip
# The ventral pod's pylon, (z, y) round its outline in the centre plane.
PYLON = ((10.52, -1.354), (10.12, -0.716), (9.62, -0.429), (9.27, -0.25), (11.12, -0.25), (12.12, -0.493), (13.12, -0.832),
         (14.12, -1.036), (15.12, -1.209), (16.02, -1.353))  # fmt: skip
PYLON_M = 0.43
# The measured shells on the centre line besides the fuselage's fore piece: (table name, part name, material role).
CENTRE_SHELLS = (("body_aft", "body_aft", "hull"), ("dorsal", "dorsal", "hull_panel"), ("deck", "deck", "hull"),
                 ("ridge", "ridge", "hull_panel"), ("keel", "keel", "hull_dark"), ("collar_low", "collar_low", "hull_dark"),
                 ("collar_high", "collar_high", "hull_dark"))
# Each measured shell's table by part: the centre's, then the starboard side's (placed as ``_r`` and mirrored to ``_l``).
CENTRE_TABLE = {"body": "body_fore", **{part: name for name, part, _ in CENTRE_SHELLS}, "pod": "pod_ventral", "pylon": "pylon"}
SIDE_TABLE = {"wing": "wing", "fin": "fin", "strake": "strake", "pod": "pod"}
POD_HALF = (0.95, 0.57)  # a pod's half width and half height
EYE = cockpit.EYE
# The hull round the cabin: below the windows' sills from the pilot's eye, or the housing itself. The cockpit view leaves it out, and
# what else reaches into the cabin (the wings' roots, the strakes).
ROUND_THE_PILOT = ("body", "dorsal", "fittings")
MAIN_R, RETRO_R = 0.35, 0.1


# The per-part section check (T93, the 90 % rule's sections for a fighter): (part, axis, value, window (u0, u1, v0, v1)) in the
# authored frame, scored at SECTION_PIXEL_M. Left out: the cone's last half metre (a section a few pixels across), z 4.0 to 5.0
# (the reference's rows leak at the dorsal housing's front, so its fill is not its shape) and the pods' last 1.05 m (the bored
# tails: walls a few pixels thick, 0.85 to 0.87).
SECTION_PIXEL_M = 0.04
_BODY_W = (-2.4, 2.4, -1.0, 2.4)
SECTION_PLANES = (
    *[("fuselage", 2, z, _BODY_W) for z in (1.5, 2.5, 3.5, 5.5, 6.5, 7.5, 8.5, 9.5, 10.5, 11.5, 12.5, 13.5, 14.5, 15.5, 16.5, 17.5, 18.5)],
    ("spine", 0, 0.0, (0.0, 19.2, -1.0, 2.4)),
    *[("pod_r", 2, WING_POD[2] + d, (WING_POD[0] - 1.1, WING_POD[0] + 1.1, WING_POD[1] - 0.8, WING_POD[1] + 0.8)) for d in (1.0, 3.0, 6.0, 9.0)],
    *[("pod", 2, VENTRAL_POD[2] + d, (-1.1, 1.1, VENTRAL_POD[1] - 0.8, VENTRAL_POD[1] + 0.8)) for d in (1.0, 3.0, 6.0, 9.0)],
    ("wing root", 0, 2.2, (3.0, 11.0, 0.0, 2.0)),
    ("wing", 0, 3.2, (3.0, 11.0, 0.5, 2.3)),
    ("pylon", 0, 0.0, (8.0, 19.2, -2.6, -0.2)),
)


# --- parts ------------------------------------------------------------------------------------------------------------------
def _pod(style: Style, name: str, at: tuple[float, float, float], shell: str, hidden: Hidden, tol: float | None) -> Part:
    """A gun pod (the measured ``shell``), its gun's bore in the pointed front and its twin drive bores glowing in the blunt tail."""
    x, y, z = at
    rings = lean(measured_rings(shell)[1], 2, hidden, tol)
    hull = style.material("hull")
    mesh = Mesh.concatenate([
        bored_pod(rings, BORE_DX, BORE_R, z + (SKIN_BORE_FROM if tol is None else BORE_FROM), hull, style.material("nozzle"), style.material("nozzle_throat"), open_front=True),
        gun_mouth(rings[0], (x, y), GUN_BORE_R, GUN_BORE_DEPTH_M, hull, style.material("bore"), style.material("gun_glow")),
    ])
    front, tail = float(rings[0][0, 2]), float(rings[-1][0, 2])
    anchors = {"muzzle": Anchor((x, y, front), (0.0, 0.0, -1.0)), "rear": Anchor((x, y, tail), (0.0, 0.0, 1.0))}
    return Part(name, mesh, anchors, egg_boxes(shifted(POD, z, y), ((0, 7), (7, 12)), "", x))


def _near(box: Sequence[float], at: tuple[float, float, float], reach: float) -> bool:
    """Whether a fitting's box sits on the pod whose pointed front is ``at``."""
    x, y, z = at
    c = 0.5 * (np.asarray(box[0:3]) + np.asarray(box[3:6]))
    return abs(c[0] - x) < POD_HALF[0] + reach and abs(c[1] - y) < POD_HALF[1] + reach and z - reach < c[2] < z + POD_LENGTH + reach


def _mirrored_too(boxes: list) -> list:
    """Starboard fittings and their port twins (the measured table holds the starboard side and the centre)."""
    out = []
    for b in boxes:
        out.append(b)
        if b[0] > 0.02:
            out.append([-b[3], b[1], b[2], -b[0], b[4], b[5], b[6]])
    return out


def _fitting_sets() -> tuple[list, list, list]:
    """The measured fittings split three ways: the centre's (both sides), the ventral pod's, the starboard pod's."""
    centre, ventral, starboard = [], [], []
    for b in measured()["pieces"]:
        if _near(b, VENTRAL_POD, 0.15):
            ventral.append(b)
        elif _near(b, WING_POD, 0.15):
            starboard.append(b)
        else:
            centre.append(b)
    return _mirrored_too(centre), ventral, starboard


Tol = Callable[[str], float | None]  # a table's lean tolerance (None: the full table)


def _fittings(style: Style, boxes: list, role: str, name: str, on: Callable[[Sequence[float]], bool], full: bool) -> Part:
    """One body's fittings: its boxes for the measured skin (``full``), else the short ones' and the long ones' own faces."""
    if full:
        return fittings(style.material(role), boxes, name)
    return shells.fittings(style, boxes, role, name, on)


def _centre_parts(style: Style, hidden: Callable[[str], Hidden], tol: Tol, full: bool) -> list[Part]:
    hull = style.material("hull")
    body = measured_loft("body_fore", hull, "body", hidden("body"), None)[0].mesh if full else shells.body(style)
    body = Part("body", body, {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}, egg_boxes(BODY, ((0, 9), (9, 20), (20, 29)), ""))
    parts = [body]
    if not full:
        parts.append(Part("dorsal", shells.housing(style)))
    for name, part, material in CENTRE_SHELLS:
        if not full and part in ("dorsal", "deck"):  # the housing above; the deck is part of the drawn fuselage
            continue
        parts.append(measured_loft(name, style.material(material), part, hidden(part), tol(name))[0])
    pod = _pod(style, "pod", VENTRAL_POD, "pod_ventral", hidden("pod"), tol("pod_ventral"))
    pylon, rings = measured_loft("pylon", style.material("hull_dark"), "pylon", hidden("pylon"), tol("pylon"))
    pylon = Part("pylon", pylon.mesh, collision=ring_boxes(rings, (), "pylon"))
    centre, ventral, _ = _fitting_sets()
    on_pod = lambda box: _near(box, VENTRAL_POD, 0.15)  # noqa: E731
    off_pods = lambda box: not on_pod(box) and not _near(box, WING_POD, 0.15)  # noqa: E731
    return [*parts, pod, pylon, _fittings(style, centre, "barrel", "fittings", off_pods, full),
            _fittings(style, ventral, "hull_dark", "pod_fit", on_pod, full)]


def _starboard_parts(style: Style, hidden: Callable[[str], Hidden], tol: Tol, full: bool) -> list[Part]:
    hull = style.material("hull")
    wing, _ = measured_loft("wing", hull, "wing", hidden("wing_r"), tol("wing"))
    wing = Part("wing", wing.mesh, collision=span_boxes(WING, ((0, 1), (1, 5), (5, 9)), "span"))
    fin, _ = measured_loft("fin", style.material("hull_panel"), "fin", hidden("fin_r"), tol("fin"))
    fin = Part("fin", fin.mesh, collision=span_boxes(FIN, ((0, 6),), "span"))
    strake = measured_loft("strake", style.material("hull_panel"), "strake", hidden("strake_r"), None)[0] if full else Part("strake", shells.strake(style))
    pod = _pod(style, "pod", WING_POD, "pod", hidden("pod_r"), tol("pod"))
    x, y, z = WING_POD
    retro = retro_port(RETRO_R, style).translated((x, y - 0.6, z + 1.2))
    main_at = np.array(pod.anchor("rear").position)
    pod = Part("pod", Mesh.concatenate([pod.mesh, retro.mesh]),
               {**pod.anchors, "retro": retro.anchor("exit"), "main": Anchor(main_at, (0.0, 0.0, 1.0)), "center": Anchor((x, y, z + 0.5 * POD_LENGTH))},
               pod.collision)
    _, _, starboard = _fitting_sets()
    return [wing, fin, strake, pod, _fittings(style, starboard, "hull_dark", "pod_fit", lambda box: _near(box, WING_POD, 0.15), full)]


def visible_area(placed: list[Placed], spacing: float) -> float:
    """The hull's showing skin, for its mass: the measured shells overlap, and what one buries inside another is not hull. Each
    kept surface sample stands for ``spacing`` squared of skin (``sample_mesh`` draws about area / spacing**2)."""
    return sum(len(p.samples.positions) for p in placed if p.hull and p.samples is not None) * spacing * spacing


def _sided(test):
    """A starboard part's burial test that serves its port twin too."""
    def inside(points: np.ndarray, margin: float) -> np.ndarray:
        p = np.array(points, dtype=float).reshape(-1, 3)
        p[:, 0] = np.abs(p[:, 0])
        return test(p, margin)

    return inside


def _boxed(table: str) -> Callable[[np.ndarray, float], np.ndarray]:
    """A measured shell's burial test, asked only about the points inside its box (the lean lofts ask it often, and most of the
    ship is far from any one shell)."""
    solid = measured_solid(table)
    others = [i for i in range(3) if i != solid.axis]
    flat = np.concatenate(solid.rings)
    lo, hi = np.empty(3), np.empty(3)
    lo[solid.axis], hi[solid.axis] = solid.levels[0], solid.levels[-1]
    lo[others], hi[others] = flat.min(axis=0), flat.max(axis=0)

    def inside(points: np.ndarray, margin: float) -> np.ndarray:
        p = np.asarray(points, dtype=float).reshape(-1, 3)
        out = np.zeros(len(p), dtype=bool)
        near = np.all((p > lo) & (p < hi), axis=1)
        if near.any():
            out[near] = solid.contains(p[near], margin)
        return out

    return inside


def _burial_tests() -> dict[str, Callable[[np.ndarray, float], np.ndarray]]:
    """Each placed shell's burial test by part name, from the full table (a starboard one serves its port twin too)."""
    tests = {part: _boxed(table) for part, table in CENTRE_TABLE.items()}
    return tests | {f"{part}_r": _sided(_boxed(table)) for part, table in SIDE_TABLE.items()}


def _buried(tests: dict[str, Callable[[np.ndarray, float], np.ndarray]], name: str, margin: float) -> Hidden:
    """What the shells other than ``name`` bury deeper than ``margin``."""
    def hidden(points: np.ndarray) -> np.ndarray:
        out = np.zeros(len(points), dtype=bool)
        for other, inside in tests.items():
            if other != name:
                out |= inside(points, margin)
        return out

    return hidden


def build_parts(style: Style, ctx: BuildContext, spacing: float, full: bool = False) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric);
    samples inside another body are dropped, and the lean lofts may cut through what another body buries. ``full``: the lofts
    through the whole table and every fitting's box, the measured skin the mass and the frame come from."""
    tests = _burial_tests()
    hidden = lambda name: _buried(tests, name, LEAN_BURIED_M)  # noqa: E731
    tol = lambda table: None if full else LEAN_TOLS.get(table, LEAN_TOL_M)  # noqa: E731
    centre_parts = _centre_parts(style, hidden, tol, full)
    side_parts = _starboard_parts(style, hidden, tol, full)
    surface = layouts.sky_serpent([p.name for p in centre_parts] + [f"{p.name}_r" for p in side_parts])

    def placed(part: Part, symmetric: bool) -> Placed:
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))
        samples = samples.subset(~_buried(tests, part.name, BURIED_MARGIN_M)(samples.positions))
        if not full:
            part = dataclasses.replace(part, mesh=cleared(part.mesh, None if part.name in ROUND_THE_PILOT else cockpit.reaching_in(part.mesh, EYE)))
        return Placed(part, samples.symmetrized("x") if symmetric else samples)

    out = [placed(p.renamed(p.name, group="hull").with_seams(surface[p.name].mirrored_too()), True) for p in centre_parts]
    for part in side_parts:
        right = placed(part.renamed(f"{part.name}_r").with_seams(surface[f"{part.name}_r"]), False)
        left = Placed(right.part.mirrored("x").renamed(f"{part.name}_l"), right.samples.mirrored("x"))
        out += [right, left]
    if not full:
        out.append(Placed(Part("cockpit_interior", cockpit.interior(EYE, style), group="hull"), None, hull=False))
    return out


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a wing with its fin, pod and the pod's fittings, the ventral pod with its pylon and
    fittings, the rest (the strakes too) the hull."""
    kind, _, side = part_name.rpartition("_")
    if side in ("l", "r") and kind in ("wing", "fin", "pod", "pod_fit"):
        return f"wing_{side}"
    if part_name in ("pod", "pylon", "pod_fit"):
        return "pod"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
def glass_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The canopy (centred frame): the cone's upward faces between ``GLASS_Z``, a dark frame line across it."""
    a = points + offset
    within = np.clip((a[:, 2] - GLASS_Z[0]) / 0.05, 0.0, 1.0) * np.clip((GLASS_Z[1] - a[:, 2]) / 0.05, 0.0, 1.0)
    frame = np.abs(a[:, 2] - 2.6) > 0.06
    return within * frame * (normals[:, 1] > GLASS_UP)


def _ahead_of(z0: float):
    """Paint cover ahead of ``z0`` (centred frame), its edge softened over 5 cm."""
    return lambda q, n: np.clip((z0 - q[:, 2]) / 0.05, 0.0, 1.0)


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centred frame), as the Sky Serpent's stills show it: the rust-red
    cone with its canopy, the pods' rust-red fronts (their guns' bores glow), the tail bulb's lit ports, soot behind the drive."""
    off = np.asarray(offset, dtype=float)
    rust, glass = capture_albedo(RUST), STYLE.material("canopy_glass").albedo
    out: dict[str, tuple[Marking, ...]] = {}
    cone = Marking.paint("", tuple(rust), _ahead_of(CONE_Z - float(off[2])))
    for p in placed:
        name = p.part.name
        if name in ("pod", "pod_r", "pod_l"):
            front = p.part.anchor("muzzle").position
            marks = [Marking.paint(name, tuple(rust), _ahead_of(float(front[2]) + POD_TIP_M))]
            if "main" in p.part.anchors:
                main = p.part.anchor("main")
                marks.append(Marking.soot(name, main.position, main.direction, 0.45, 0.5, 0.6))
            out[name] = tuple(marks)
        elif name == "body":
            out[name] = (dataclasses.replace(cone, part=name), Marking.paint(name, tuple(glass), lambda q, n: glass_cover(q, n, off)))
        elif name == "body_aft":
            (z, y), size, pitch, port = PORTS
            out[name] = tuple(Marking.windows(name, np.array((0.0, y, z)) - off, (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), (side, 0.0, 0.0), size,
                                              pitch, port, lin(PORT_GLOW_SRGB), PORT_STRENGTH, lit=PORTS_LIT) for side in (1.0, -1.0))
        elif name == "dorsal":  # the housing's front is red round its windows, never over them
            out[name] = (Marking.paint(name, tuple(rust), lambda q, n: _ahead_of(CONE_Z - float(off[2]))(q, n) * ~shells.on_glass(q + off)),)
        elif name in ("strake_r", "strake_l", "keel"):
            out[name] = (dataclasses.replace(cone, part=name),)
    return out


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports (centred frame): up, down and outboard on the cone, up and down at each fin's tip, outboard on the tail
    bulb; the port side mirrors starboard."""
    starboard = (
        ("nose_u", (0.6, 1.35, 2.6), (0.0, 1.0, 0.0)), ("nose_d", (0.6, -0.07, 2.6), (0.0, -1.0, 0.0)),
        ("nose_x", (1.49, 0.85, 2.8), (1.0, 0.0, 0.0)), ("tip_u", (6.2, 1.52, 6.3), (0.0, 1.0, 0.0)),
        ("tip_d", (6.2, 1.28, 6.3), (0.0, -1.0, 0.0)), ("tail_x", (1.55, 0.6, 16.6), (1.0, 0.0, 0.0)),
    )  # fmt: skip
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        for place, where, exhaust in starboard:
            out.append((f"{side}_{place}", side, np.array(where) * flip - offset, np.array(exhaust) * flip))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]], spacing: float = DEFAULT_SPACING_M,
               skin: list[Placed] | None = None) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries; the mass
    from ``skin`` (``placed_parts``), else from ``placed``."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(by_name["pod_r"].anchor("main").position[1])
    skin = placed if skin is None else skin
    mass = mass_properties(skin, thrust_y, visible_area(skin, spacing))
    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        part = by_name[f"pod_{name}"]
        main, retro = part.anchor("main"), part.anchor("retro")
        pods.append({"name": name, "side": side, "center": rounded(part.anchor("center").position),
                     "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": MAIN_R},
                     "retro": {"position": rounded(retro.position), "exhaust": rounded(retro.direction), "radius": RETRO_R}})
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(ex), "tags": pilot_tags(at, ex, mass.center_of_mass)}
           for n, pod, at, ex in _rcs_ports(offset)]
    muzzle_part = {"left": "pod_l", "bottom": "pod", "right": "pod_r"}
    muzzles = [{"name": n, "position": rounded(by_name[muzzle_part[n]].anchor("muzzle").position), "direction": [0.0, 0.0, -1.0]}
               for n in MUZZLE_ORDER]
    joints = {
        "hull": np.array([0.0, thrust_y, 0.0]),
        **{f"wing_{s}": np.array([sign * 2.0, 0.95, 6.6]) - offset for s, sign in (("l", -1.0), ("r", 1.0))},
        "pod": np.array([0.0, -0.6, 12.1]) - offset,
    }
    eye = by_name["body"].anchor("eye")
    tip = np.array([FIN[-1].x + NAV_LIGHT_CLEARANCE_M, 0.5 * (FIN[-1].y_low + FIN[-1].y_high), 0.5 * (FIN[-1].z_le + FIN[-1].z_te)]) - offset
    top = np.array([0.0, float(hi[1]) + offset[1] + NAV_LIGHT_CLEARANCE_M, 7.1]) - offset
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": mass.mass_kg,
        "inertia_estimate_kg_m2": rounded(mass.inertia),
        "center_of_mass": rounded(mass.center_of_mass),
        "cockpit_camera": {"position": rounded(eye.position), "forward": rounded(eye.direction), "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": muzzles,
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "sky_serpent_gun", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(tip),
            "top": rounded(top),
            "top_lamp": rounded(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye.position),
            "cabin_range_m": NAV_CABIN_RANGE_M,
        },
        "screens": {name: {key: rounded(screen[key]) for key in ("center", "size", "normal", "up")} | {"corner": round(float(screen["corner"]), 5)}
                    for name, screen in cockpit.screens(eye.position).items()},
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def placed_parts(ctx: BuildContext, spacing: float) -> tuple[list[Placed], list[Placed], np.ndarray]:
    """The lean parts and the measured skin, both in the skin's centred frame, and that frame's offset. The mass, the frame and so
    the collision boxes come from the measured table, so thinning the mesh never moves the ship's physics (T94)."""
    skin, offset = centre(build_parts(STYLE, ctx, spacing, full=True))
    return [p.translated(-offset) for p in build_parts(STYLE, ctx, spacing)], skin, offset


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, skin, offset = placed_parts(ctx, spacing)
    interior = next(p.part.mesh for p in placed if p.part.name == "cockpit_interior")
    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    cabin, light = cockpit.lit(interior, np.array(EYE) - offset)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)
    # The light's square root keeps its dark steps fine in the 8 bits a vertex color has.
    paths = write_obj(ctx.out_dir / "cockpit_interior.obj", cabin, "cockpit_interior", comments, colors=np.sqrt(light))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, extra_paths=tuple(paths))
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset),
                         lambda chunks: hardpoints(placed, offset, chunks, spacing, skin))


__all__ = ["ASSET_ID", "BODY", "SECTION_PIXEL_M", "SECTION_PLANES", "CHUNK_ORDER", "GENERATOR_VERSION", "GUN_BORE_DEPTH_M", "GUN_BORE_R", "MUZZLE_ORDER",
           "POD", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE", "VENTRAL_POD", "WING_POD", "build", "build_parts", "chunk_of", "hardpoints", "markings_for", "placed_parts"]

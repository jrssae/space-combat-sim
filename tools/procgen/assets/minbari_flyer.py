"""``minbari_flyer``: the Minbari Flyer, a diplomatic transport 40 m long (M10-T58, Q67; rebuilt from its reference's measured
shells in T97, Q115; docs/assets-civilian.md and docs/design-references.md, "Minbari Flyer").

Composition only: the pieces of ``parts/minbari_flyer.py`` in one of the looks of ``styles/minbari_flyer.py``, through the
shuttles' shared build (``assets/ea_shuttles.py``, ``build_craft``). The skin is the Minbari's hexagonal grid (Q45) under
the branching band pattern (Q90, ``assets/minbari_flyer_pattern.py``); the nose cap inside the petals is the cockpit's tinted glass. A small craft by the class budgets (M10 Q38).

Its drive is gravitic (Q92): the spindles' tails glow and make no plume. The thrusters that do are at the bow (Q97): the two
pods on each blade fire forward (they brake and turn it), and the small pod just inside each blade swings its plume up, down
and sideways for the side and vertical thrust; it sits in the outer hull's front. Two plasma guns fire forward from the inner
hulls' fronts, either side of the fuselage (Q91).

``SECTION_PLANES`` are the cuts the shape is held to against the reference (the 90 % rule's per-part sections, T97).

Option ``look`` names the surface option; ``p1`` is the only one.
"""

from __future__ import annotations

from dataclasses import replace

import numpy as np

from ..core import civilian as cv
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..core.seams import FULL, MAJOR, Hexes, SeamLayout
from ..core.textures import Marking
from ..parts import Part
from ..parts import minbari_flyer as mp
from ..parts import minbari_flyer_cockpit as cockpit
from ..parts.cabin_kit import cleared
from . import minbari_flyer_pattern as mfp
from ..styles import Style
from ..styles.minbari_flyer import DEFAULT_OPTION, GLASS_RIM_SRGB, Look, looks
from .ea_shuttles import NAV_CLEARANCE_M, Craft, Muzzle, Port, build_craft

ASSET_ID = "minbari_flyer"
FORWARD = (0.0, 0.0, -1.0)
REFERENCE_LENGTH_M = 40.0
REFERENCE_MAPPING = ("+y", "+z", "+x")  # the reference file's right, up and aft
# Where each pod's braking thrust acts: the blade's nose, between its two thruster pods, which draw it (x, y, z, radius).
BLADE_NOSE = (mp.BLADE_NOSE[0], 0.0, mp.BLADE_NOSE[2], mp.THRUSTER_HOLE_R)
# How far the inner pods' plume swings from straight ahead, degrees (Q97): 170 in all up and down; inboard until it would
# reach across to the other side, outboard only until it would touch the blade beside it.
VECTOR_UP_DEG, VECTOR_IN_DEG, VECTOR_OUT_DEG = 85.0, 80.0, 20.0
INNER_PORT_R = 0.27
FINS = ("blade_r", "blade_l", "spindle_r", "spindle_l")  # the darker blue on the stills
IN_CABIN = ("body", mp.CANOPY, mp.LOCK)  # the pieces round the cabin
CROSSBAR = "crossbar"  # bright blue above and below, its bands in darker blues without the purple
GLASS_RIM_FROM = 0.3  # the share of the dome's radius where the glass starts to lighten
GLASS_RIM_COVER = 0.8  # how much of the rim's lighter tint shows at the very edge
BODY_SEAM = (1.6, 1.6, 2.5)  # the hexagon seams off the fins: width, depth, darkness
BODY_OUTLINE, BODY_EDGE = 2.0, 6.0  # the body's blue outlines against the fins': wide and full enough to read from 12 m (round 3)
_BLADE = mfp.Sheet(along=2, across=1, centre=0.0, reach_m=3.6)
_BODY = {"outline": BODY_OUTLINE, "edge": BODY_EDGE}
_BARE = {**_BODY, "line": False}  # bands without a line: fewer lines run the hull's length (round 3)
TRACK_STEP = 6  # every so many stations of a curving hull, where its paint's line follows it


def _track(shell: str, side: float) -> tuple[tuple[float, float], ...]:
    """A curving hull's centre line (z, x), for the pattern to follow."""
    return tuple((float(r[0, 2]), side * float(0.5 * (r[:, 0].min() + r[:, 0].max()))) for r in mp.rings_of(shell)[::TRACK_STEP])


_WEB = mfp.Sheet(2, 0, 5.0, 1.3, mirror=True, scale=0.6, flat=True, **_BARE)
_FIN = mfp.Sheet(2, 1, 0.0, 1.5, scale=0.5, **_BARE)  # the inner fins wear the body's paint, not the blades' blue
_WAIST = {"cy": mp.WAIST_AT[1], "split_y": True, "scale": 0.45, **_BARE}
LOBES: dict[str, mfp.Tube | mfp.Sheet] = {
    "body": mfp.Tube(0.0, **_BODY),
    "pod_r": mfp.Tube(0.0, track=_track("inner", 1.0), scale=0.6, **_BODY), "pod_l": mfp.Tube(0.0, track=_track("inner", -1.0), scale=0.6, **_BODY),
    "lobe_r": mfp.Tube(0.0, track=_track("outer", 1.0), scale=0.6, **_BARE), "lobe_l": mfp.Tube(0.0, track=_track("outer", -1.0), scale=0.6, **_BARE),
    "waist_r": mfp.Tube(mp.WAIST_AT[0], **_WAIST), "waist_l": mfp.Tube(-mp.WAIST_AT[0], **_WAIST),
    "blade_r": _BLADE, "blade_l": _BLADE, "spindle_r": _BLADE, "spindle_l": _BLADE,
    "web_r": _WEB, "web_l": _WEB, "fin_r": _FIN, "fin_l": _FIN,
    "crossbar": mfp.Sheet(0, 2, 0.5 * sum(mp.CROSSBAR_Z), 2.1, scale=0.8, flat=True, **_BODY),
}  # fmt: skip
HOLED = ("pod_r", "pod_l", "lobe_r", "lobe_l", "blade_r", "blade_l")  # the pieces with a forward hole

# The cuts each part is held to against the reference (the 90 % rule's sections, T97): part, axis (0 x, 1 y, 2 z), where, the
# window round the part in the plane's (u, v), and the pixel. Authored frame. Thin parts (the crossbar, the rods, the web) are
# scored at the finer pixel: at the coarser one a section a dozen pixels thick loses a tenth to the pixel grid alone.
# Left out, with the reason in docs/assets-civilian.md: cuts along the crossbar (y and z planes), whose reference shell is open
# at its tips and does not fill, and the first metre behind each forward hole (Q91, Q97: the game's, not the reference's).
SECTION_PIXEL_M = 0.04
FINE_PIXEL_M = 0.02
_BODY_W, _TAIL_W, _INNER_W, _OUTER_W = (-3.4, 3.4, -3.4, 3.4), (-1.6, 1.6, -1.6, 1.6), (0.4, 5.0, -1.6, 1.6), (2.4, 8.5, -1.7, 1.7)
_BLADE_W, _WAIST_W, _FIN_W, _SPINDLE_W, _ROD_W = (7.3, 9.4, -4.3, 4.3), (1.4, 3.0, -1.5, 1.5), (2.6, 3.8, -1.9, 1.9), (7.2, 9.5, -3.9, 3.9), (7.8, 8.9, -0.7, 0.9)
_BAR_W = (29.5, 35.1, -0.6, 0.5)
SECTION_PLANES = (
    *(("fuselage", 2, z, _BODY_W, SECTION_PIXEL_M) for z in (1.2, 2.5, 4.0, 5.5, 8.0, 12.0, 16.0, 20.0)),
    *(("fuselage", 2, z, _TAIL_W, SECTION_PIXEL_M) for z in (25.0, 29.5, 36.0, 38.5)),
    ("fuselage", 0, 0.01, (0.5, 39.8, -3.4, 3.4), SECTION_PIXEL_M),
    *(("inner_hull", 2, z, _INNER_W, SECTION_PIXEL_M) for z in (4.8, 8.0, 12.0, 18.0, 24.0, 29.5, 35.0, 37.4)),
    ("inner_hull", 1, 0.01, (0.0, 5.0, 4.8, 29.8), SECTION_PIXEL_M),
    ("inner_hull", 0, 1.15, (28.0, 40.0, -1.0, 1.0), SECTION_PIXEL_M),
    ("tail_fork", 1, 0.01, (-5.0, 5.0, 34.8, 40.0), SECTION_PIXEL_M),
    *(("outer_hull", 2, z, _OUTER_W, SECTION_PIXEL_M) for z in (2.6, 4.0, 8.0, 12.0, 16.0, 20.0, 25.0, 29.5)),
    ("outer_hull", 1, 0.6, (2.4, 8.6, 1.0, 32.0), SECTION_PIXEL_M),
    ("web", 0, 5.0, (2.0, 31.0, -1.7, 1.7), FINE_PIXEL_M),
    ("web", 1, 0.01, (1.0, 9.3, 4.8, 29.8), SECTION_PIXEL_M),
    *(("blade", 2, z, _BLADE_W, SECTION_PIXEL_M) for z in (1.6, 3.4, 5.0, 7.0, 10.0, 13.0)),
    ("blade", 0, 8.35, (0.0, 14.0, -4.3, 4.3), SECTION_PIXEL_M),
    ("blade", 1, 2.6, (7.3, 9.4, 0.5, 9.0), SECTION_PIXEL_M),
    *(("thruster_pod", 2, z, (7.5, 9.2, sy * 0.3 - 1.0 + sy, sy * 0.3 + 1.0 + sy), SECTION_PIXEL_M) for sy in (1.0, -1.0) for z in (1.2, 2.1, 3.8)),
    ("thruster_pod", 1, 1.28, (7.4, 9.3, 0.95, 4.5), SECTION_PIXEL_M),
    *(("waist_pod", 2, z, _WAIST_W, SECTION_PIXEL_M) for z in (24.0, 26.0, 28.5)),
    ("waist_pod", 0, 2.2, (23.0, 29.6, -1.5, 1.5), SECTION_PIXEL_M),
    ("waist_pod", 1, 0.65, (1.4, 3.0, 23.0, 29.6), SECTION_PIXEL_M),
    *(("inner_fin", 2, z, _FIN_W, SECTION_PIXEL_M) for z in (23.0, 26.0, 29.0)),
    ("inner_fin", 0, 3.15, (21.5, 33.3, -1.9, 1.9), SECTION_PIXEL_M),
    *(("crossbar", 0, x, _BAR_W, FINE_PIXEL_M) for x in (0.01, 1.8, 4.5, 6.0, 7.2)),
    *(("spindle", 2, z, _SPINDLE_W, SECTION_PIXEL_M) for z in (29.8, 31.5, 33.4, 35.0, 37.0, 39.0)),
    ("spindle", 0, 8.33, (29.2, 40.2, -3.9, 3.9), SECTION_PIXEL_M),
    *(("rods", 2, z, _ROD_W, FINE_PIXEL_M) for z in (25.5, 26.95, 28.0, 29.3)),
    ("rods", 1, 0.42, (7.8, 8.9, 25.0, 31.0), FINE_PIXEL_M),
    ("rods", 1, -0.27, (7.8, 8.9, 26.4, 31.2), FINE_PIXEL_M),
)  # fmt: skip


def _everywhere(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    return np.ones(len(points))


def glass_rim(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """How far out on the cockpit dome each point sits: the tint lightens towards the rim so the window reads as glass."""
    rim = float(np.abs(np.concatenate(mp.rings_of("cap"))[:, :2]).max())
    k = np.clip((hypot(points[:, 0], points[:, 1]) / rim - GLASS_RIM_FROM) / (1.0 - GLASS_RIM_FROM), 0.0, 1.0)
    return GLASS_RIM_COVER * k * k * (3.0 - 2.0 * k)


def dress(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict[str, tuple[Marking, ...]]]:
    """The hexagonal grid (Q45), subtle: each cell's shade kept in the low set, faint seams in the full one; then the pattern
    (Q90) on every lobe, each band's blue outline, its purple core and the dark line over them; the fins darker blue under it,
    their outboard faces bright blue with darker outlines so the bands still show; the crossbar the brightest blue."""
    layout = SeamLayout.of([Hexes(level=MAJOR, cell_m=look.hex_m, tone=look.hex_tone, sheen=0.04, depth=0.0, dark=0.0, seed=907),
                            Hexes(level=FULL, cell_m=look.hex_m, tone=0.0, sheen=0.0, dark=0.6, seed=907)])
    # The pale body washes a seam out in full light, so its seams are cut wider, deeper and darker to read as the fins' do.
    cells, seams = layout.features()
    body_layout = SeamLayout.of([cells, replace(seams, width=BODY_SEAM[0], depth=BODY_SEAM[1], dark=BODY_SEAM[2])])
    # The cockpit window keeps its plain tinted glass and the docking lock its plain metal: no grid, no pattern.
    dressed = [p if p.name in (mp.CANOPY, mp.LOCK) else cv.Piece(p.part.with_seams(layout if p.name in FINS else body_layout), p.solid, p.side, p.fine)
               for p in pieces]
    marks: dict[str, list[Marking]] = {name: [] for name in LOBES}
    marks[mp.CANOPY] = [Marking.paint(mp.CANOPY, capture_albedo(GLASS_RIM_SRGB), glass_rim, placed=True)]
    for name in FINS:
        marks[name].append(Marking.paint(name, capture_albedo(look.fins), _everywhere))
        marks[name].append(Marking.paint(name, capture_albedo(look.fin_outer), mfp.outboard, placed=True))
    marks[CROSSBAR].append(Marking.paint(CROSSBAR, capture_albedo(look.bar), _everywhere))
    colours = {"blue": capture_albedo(look.band_blue), "purple": capture_albedo(look.purple), "dark": capture_albedo(look.dark)}
    for k, (name, lobe) in enumerate(LOBES.items()):
        seed = 1.3 + 0.71 * k
        for layer in mfp.LAYERS:
            colour = colours["dark"] if layer == "blue" and name in FINS else colours[layer]
            if name == CROSSBAR and layer == "purple":
                colour = colours["dark"]
            marks[name].append(Marking.paint(name, colour, mfp.cover_fn(lobe, seed, layer), placed=True))
    # Last, so nothing paints a hole's inside: the forward holes stay dark.
    bore = look.style.material("interior").albedo[:3]
    for name in HOLED:
        marks[name].append(Marking.paint(name, bore, mp.in_holes, placed=True))
    return dressed, {name: tuple(m) for name, m in marks.items() if m}


def ports(by_name: dict[str, Part]) -> list[Port]:
    """The bow's thrusters (Q97; authored frame, ``r_`` names are mirrored): each blade's two pods fire forward from their
    holes, drawing the braking thrust; the small pod inside each blade vectors its plume for the side and vertical thrust."""
    x, y = mp.THRUSTER_AT
    z = mp.THRUSTER_Z
    swing = {"up_deg": VECTOR_UP_DEG, "down_deg": VECTOR_UP_DEG, "in_deg": VECTOR_IN_DEG, "out_deg": VECTOR_OUT_DEG}
    return [("r_blade_up", (x, y, z), FORWARD, {"radius": mp.THRUSTER_HOLE_R, "retro": True}),
            ("r_blade_down", (x, -y, z), FORWARD, {"radius": mp.THRUSTER_HOLE_R, "retro": True}),
            ("r_inner", by_name["lobe_r"].anchor("inner").position, FORWARD, {"radius": INNER_PORT_R, "vector": swing})]


def muzzles(by_name: dict[str, Part]) -> list[Muzzle]:
    """The two plasma guns (Q91, Q97): at the mouth of the bore in each inner hull's front, either side of the fuselage."""
    return [("r_gun", by_name["pod_r"].anchor("gun").position)]


def lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights on the spindles' flanks, white on the fuselage's crown, the cabin glow in the bow."""
    top = by_name["body"].anchor("top").position
    return {"starboard": by_name["spindle_r"].anchor("tip").position + np.array([NAV_CLEARANCE_M, 0.0, 0.0]),
            "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]), "top_lamp": top + np.array([0.0, 2.0, 0.0]), "cabin": np.array(mp.EYE)}


def joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: the bow's blades and outer hulls at their webs, the tail at the waist, the crossbar at the
    fuselage, a spindle at its root."""
    spindle = np.array([mp.SPINDLE_X, 0.0, 32.0])
    return {"body": np.array([0.0, 0.0, 10.0]), "bow": np.array([0.0, 0.0, 8.0]), "tail": np.array([0.0, 0.0, 26.0]),
            "crossbar": np.array([0.0, 0.0, 32.4]), "spindle_r": spindle, "spindle_l": spindle * np.array([-1.0, 1.0, 1.0])}


def docks(by_name: dict[str, Part]) -> list[tuple[str, np.ndarray, np.ndarray]]:
    """The lock on its back, which a White Star's collar meets."""
    lock = by_name[mp.LOCK].anchor("lock")
    return [("dorsal_lock", lock.position, lock.direction)]


def assemble(style: Style) -> list[cv.Piece]:
    """The ship's pieces; the fuselage with its petals, which the cabin stands in, is left out of the cockpit view as its glass is."""
    return [replace(p, part=replace(p.part, mesh=cleared(p.part.mesh))) if p.name in IN_CABIN else p for p in mp.assemble(style)]


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin round the pilot's eye (body frame), looking out through the nose's glass: its mesh, its light, its screens."""
    mesh, light = cockpit.lit(cockpit.interior(eye, cockpit.style()), eye)
    return mesh, light, cockpit.screens(eye)


CRAFT = Craft(ASSET_ID, 0.25, ("body", "bow", "tail", "crossbar", "spindle_l", "spindle_r"), looks()[DEFAULT_OPTION], assemble, dress,
              0.0, (("l", "left", "spindle_l", 0.3), ("r", "right", "spindle_r", 0.3)), 0.0, BLADE_NOSE, ports, lights, joints,
              docks, muzzles=muzzles, cabin=cabin, add_ons=(mp.LOCK,))  # fmt: skip


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Flyer into ``ctx.out_dir``; option ``look`` picks the surface option, the rest as ``build_craft``."""
    options = looks()
    option = str(ctx.option("look", DEFAULT_OPTION))
    if option not in options:
        raise ValueError(f"{ASSET_ID} has no look {option!r} (one of {sorted(options)})")
    return build_craft(replace(CRAFT, look=options[option]), ctx)

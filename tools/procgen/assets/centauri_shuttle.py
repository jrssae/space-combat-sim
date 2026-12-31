"""``centauri_shuttle``: the Centauri shuttle, 36 m long and 52 m across (M10-T58; rebuilt from its reference's measured shells
in T97, Q115; docs/assets-civilian.md and docs/design-references.md, "Centauri shuttle").

Composition only: the pieces of ``parts/centauri_shuttle.py`` in the chosen look of ``styles/centauri_shuttle.py``, through
the shuttles' shared build (``assets/ea_shuttles.py``, ``build_craft``): one textured mesh with a full and a low texture
set, the break-up chunks, ``hardpoints.json`` and the manifest. A small craft by the class budgets (M10 Q38), unarmed, on a
reaction drive whose plumes come from the main nozzle either side of the stern column; it lands in bays and has no docking
port (Q93). The pilot's cabin comes from ``parts/centauri_shuttle_cockpit.py``.

``SECTION_PLANES`` are the cuts the shape is held to against the reference (the 90 % rule's per-part sections, T97).
"""

from __future__ import annotations

from dataclasses import dataclass, replace

import numpy as np

from ..core import civilian as cv
from ..core.context import AssetOutputs, BuildContext
from ..core.color import capture_albedo
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..core.seams import MAJOR, Feature, Relief, SeamLayout
from ..core.textures import Marking, value_noise
from ..parts import Part
from ..parts import centauri_cabin
from ..parts import centauri_shuttle as cp
from ..parts import centauri_shuttle_cockpit as cockpit
from ..parts.ea_shuttle import drawn, hide
from ..styles import Style
from ..styles.centauri_shuttle import BRASS_SRGB, COAT, GLINT, SHUTTLE_LOOK, Look
from .ea_shuttles import NAV_CLEARANCE_M, ROOT_PORT, Craft, Port, build_craft, no_docks

ASSET_ID = "centauri_shuttle"
UP, DOWN, OUT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (1.0, 0.0, 0.0)
REFERENCE_LENGTH_M = 36.0
REFERENCE_MAPPING = ("+y", "+z", "+x")  # the reference file's right, up and aft

CREST_AT = (5.6, 26.4)  # x (either side of the spine) and z of each crest's centre, on the deck between blisters and fins
CREST_R = 1.5
GOLD_LINES_Z = (11.5, 19.5, 27.6)  # lines across the deck
GOLD_LINE_X = 7.4  # a line along the deck either side, from GOLD_LINE_Z
GOLD_LINE_Z = (15.0, 29.0)
LINE_M = 0.22
FINS_FROM_Z, FINS_TO_X = 29.3, 8.8  # the deck's fins: gold panels keep clear of them
RETRO_R = 0.3
SCRIBE_M = 0.12  # a scribed outline's painted width: the reference's grooves are 0.05 m, one texel
SCRIBE_COVER, DIMPLE_COVER = 0.7, 0.8  # how much of the machinery's dark an outline and a dimple take

# The cuts each part is held to against the reference (the 90 % rule's sections, T97): part, axis (0 x, 1 y, 2 z), where, the
# window round the part in the plane's (u, v), the pixel, and how the two sections are compared. Authored frame.
# OUTLINE: each row filled between its outer edges, for a part the reference models as an open sheet (the blisters, a skin
# with no floor) or as a hollow shell a few pixels thick (a nozzle's bell).
# NO_WINGS: against the reference without its four wing skins. Each is open at its root, inside the stern's pocket, so every
# row through a wing runs on as 'solid' across the whole pocket and the engines in it.
# TURNED: both turned a quarter about z first, so an x cut's rows run up the hull, not along it (a long, low part's outline).
OUTLINE, NO_WINGS, TURNED = "outline", "no_wings", "turned"
SECTION_PIXEL_M = 0.04
FINE_PIXEL_M = 0.02
_HULL_W, _SPINE_W, _STERN_W = (-15.0, 15.0, -7.2, 3.0), (-2.6, 2.6, -2.4, 2.6), (-12.7, 12.7, -7.2, 2.8)
_WING_X, _WING_Z, _BLISTER_W, _FINS_W = (18.5, 36.3, -4.0, 7.6), (9.5, 26.6, -4.2, 7.6), (1.5, 5.9, -2.3, 0.5), (1.6, 9.6, -1.8, 1.9)
_BLISTERS = (14.0, 18.0, 22.0)  # hull cuts that pass through the blisters
SECTION_PLANES = (
    *(("fuselage", 2, z, _HULL_W, SECTION_PIXEL_M, (OUTLINE,) if z in _BLISTERS else ()) for z in (1.0, 3.0, 6.0, 10.0, 14.0, 18.0, 22.0, 26.0, 29.0, 31.5)),
    ("fuselage", 0, 0.01, (-0.2, 34.4, -7.2, 2.8), SECTION_PIXEL_M, ()),
    ("fuselage", 0, 5.0, (9.0, 34.4, -5.6, 1.2), SECTION_PIXEL_M, (NO_WINGS,)),
    ("fuselage", 0, 10.0, (20.0, 34.4, -4.6, 0.2), SECTION_PIXEL_M, (NO_WINGS,)),
    ("fuselage", 1, -2.28, (-15.0, 15.0, -0.2, 32.0), SECTION_PIXEL_M, ()),
    *(("spine", 2, z, _SPINE_W, FINE_PIXEL_M, ()) for z in (7.4, 8.5, 10.0, 12.5, 16.0, 22.4, 27.0, 31.8)),
    ("nose_fin", 2, 3.0, (-2.6, 2.6, -3.4, -0.8), FINE_PIXEL_M, ()),
    *(("blister", 2, z, _BLISTER_W, FINE_PIXEL_M, (OUTLINE,)) for z in (13.0, 15.0, 18.0, 21.0, 23.0)),
    ("blister", 1, 3.66, (-0.4, 2.2, 11.4, 24.3), FINE_PIXEL_M, (OUTLINE, TURNED)),
    *(("deck_fins", 2, z, _FINS_W, FINE_PIXEL_M, (NO_WINGS,)) for z in (30.5, 32.0, 33.5)),
    ("deck_fins", 0, 3.95, (29.0, 34.4, -1.2, 1.4), FINE_PIXEL_M, ()),
    *(("stern_recess", 2, z, _STERN_W, SECTION_PIXEL_M, (NO_WINGS,)) for z in (32.4, 33.0, 33.5)),
    ("radiators", 0, 1.45, (31.8, 34.2, -5.2, 0.9), FINE_PIXEL_M, ()),
    ("stern_column", 0, 0.5, (31.8, 35.0, -7.0, 2.4), FINE_PIXEL_M, ()),
    ("keel", 2, 30.0, (-2.0, 2.0, -7.0, -4.4), FINE_PIXEL_M, ()),
    ("keel", 2, 32.5, (-2.0, 2.0, -7.0, -4.4), FINE_PIXEL_M, (NO_WINGS,)),
    *(("nozzle", 0, x, (31.9, 35.7, y - r, y + r), FINE_PIXEL_M, (OUTLINE, NO_WINGS)) for x, y, r in ((3.29, -2.28, 2.3), (6.81, -2.28, 1.6), (9.44, -2.28, 1.2))),
    *(("nozzle", 2, z, (x - r, x + r, -2.28 - r, -2.28 + r), FINE_PIXEL_M, (OUTLINE, NO_WINGS)) for x, z, r in ((3.29, 34.8, 2.2), (6.81, 34.0, 1.5), (9.44, 33.4, 1.1))),
    *(("collar", 2, z, (x - r, x + r, -2.28 - r, -2.28 + r), FINE_PIXEL_M, (NO_WINGS,)) for x, z, r in ((3.29, 33.0, 2.3), (6.81, 32.7, 1.55), (9.44, 32.5, 1.1))),
    ("nozzle", 1, -2.28, (1.0, 10.6, 31.9, 35.7), FINE_PIXEL_M, (OUTLINE, NO_WINGS)),
    ("stern_thrusters", 0, 5.45, (31.9, 33.1, -3.9, -0.6), FINE_PIXEL_M, (OUTLINE, NO_WINGS)),
    ("stern_thrusters", 0, 8.39, (31.9, 33.1, -3.4, -1.2), FINE_PIXEL_M, (OUTLINE, NO_WINGS)),
    *(("wing", 0, x, _WING_X, SECTION_PIXEL_M, ()) for x in (10.0, 12.0, 15.0, 18.0, 21.0, 24.0)),
    ("wing", 0, 25.5, (30.5, 36.3, 4.2, 7.4), FINE_PIXEL_M, ()),
    *(("wing", 2, z, _WING_Z, SECTION_PIXEL_M, ()) for z in (24.0, 28.0, 31.0, 34.6)),
    ("wing_tip", 2, 35.0, (22.0, 26.4, 3.6, 7.2), FINE_PIXEL_M, ()),
)  # fmt: skip


def without_wings(reference: np.ndarray, labels: np.ndarray) -> np.ndarray:
    """The reference's triangles (ship frame) less its wing skins: the shells (``labels``) whose boxes reach past the hull's rim
    and are wider than a tip pod."""
    keep = np.ones(len(reference), dtype=bool)
    for i in np.unique(labels):
        x = np.abs(reference[labels == i][:, :, 0])
        if x.max() > cp.JOINT_X + 1.0 and x.max() - x.min() > 2.0 and x.min() > 1.0:
            keep[labels == i] = False
    return reference[keep]


@dataclass(frozen=True)
class Mottle(Feature):
    """Soft darker clouds on the paint (Q83): seeded noise at ``size_m`` and finer, where it rises above the share left
    clear the paint darkens by up to ``darker``, the edges blended over a band."""

    size_m: float = 2.0
    share: float = 0.4
    darker: float = 0.1
    seed: int = 0

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        q = np.asarray(p, dtype=float)
        noise = (0.6 * value_noise(q, self.size_m, self.seed) + 0.28 * value_noise(q, 0.43 * self.size_m, self.seed + 1)
                 + 0.12 * value_noise(q, 0.17 * self.size_m, self.seed + 2))  # fmt: skip
        cover = np.clip((noise - (1.0 - self.share) * 0.75 - 0.12) / 0.1, 0.0, 1.0)
        out.tint *= 1.0 - self.darker * cover * ok


def _smooth(x: np.ndarray) -> np.ndarray:
    return np.clip(x / 0.06 + 0.5, 0.0, 1.0)


def crest_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Where the crests lie, one either side of the spine: a ring round a rising crescent and a tall spike, open at the top,
    standing on a short bar: our own sign in the Centauri manner, nose up."""
    p = np.asarray(points, dtype=float)
    u, v = np.abs(p[:, 0]) - CREST_AT[0], CREST_AT[1] - p[:, 2]  # v points to the nose
    r = hypot(u, v)
    ring = _smooth(0.11 - np.abs(r - CREST_R)) * _smooth(0.65 * CREST_R - v)  # the ring, open over its top
    outer, inner = hypot(u, v + 0.25), hypot(u, v + 0.75)
    crescent = _smooth(0.95 - outer) * _smooth(inner - 0.95) * _smooth(v + 0.4)  # horns rising towards the nose
    spike = _smooth(0.12 * (1.6 - v) - np.abs(u)) * _smooth(v + 0.2) * _smooth(1.55 - v)
    bar = _smooth(0.1 - np.abs(v + 1.05)) * _smooth(0.7 - np.abs(u))
    up = np.asarray(normals, dtype=float)[:, 1] > 0.5
    return np.clip(np.maximum.reduce([ring, crescent, spike, bar]), 0.0, 1.0) * up


def _outline_cover(u: np.ndarray, v: np.ndarray, segments: np.ndarray) -> np.ndarray:
    """A line ``SCRIBE_M`` wide along each segment ``(u0, v0, u1, v1)``, soft at its edges."""
    p = np.column_stack([u, v])
    best = np.full(len(p), np.inf)
    for u0, v0, u1, v1 in segments:
        a, ab = np.array([u0, v0]), np.array([u1 - u0, v1 - v0])
        t = np.clip(((p - a) @ ab) / max(float(ab @ ab), 1e-12), 0.0, 1.0)
        best = np.minimum(best, np.linalg.norm(p - (a + t[:, None] * ab), axis=1))
    return SCRIBE_COVER * _smooth(0.5 * SCRIBE_M - best)


def _closed(corners: np.ndarray) -> np.ndarray:
    return np.column_stack([corners, np.roll(corners, -1, axis=0)])


def belly_segments() -> np.ndarray:
    """The belly's scribed outlines on the starboard side, as (x, z) segments: two hatches, and two panels each split along its
    length; the nose's panel lies astride the centre plane, which is its split."""
    out = [_closed(np.asarray(h)) for h in cp.SKIN["hatches"]]
    for panel in cp.SKIN["panels"]:
        x0, x1, z0, z1 = panel["box"]
        out.append(_closed(np.array([[x0, z0], [x1, z0], [x1, z1], [x0, z1]])))
        if panel["split"] is not None:
            out.append(np.array([[panel["split"], z0, panel["split"], z1]]))
    return np.concatenate(out)


def belly_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The hatches' and panels' outlines, on the belly only, the same either side."""
    p = np.asarray(points, dtype=float)
    return _outline_cover(np.abs(p[:, 0]), p[:, 2], belly_segments()) * (np.asarray(normals, dtype=float)[:, 1] < -0.5)


def keel_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The frames nested under the keel housing."""
    p = np.asarray(points, dtype=float)
    frames = np.concatenate([_closed(np.array([[-x, z0], [x, z0], [x, z1], [-x, z1]])) for x, z0, z1 in cp.SKIN["keel_grid"]])
    return _outline_cover(p[:, 0], p[:, 2], frames) * (np.asarray(normals, dtype=float)[:, 1] < -0.5)


def canopy_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The three long dimples in each flank of the canopy, as dark ovals."""
    p = np.asarray(points, dtype=float)
    cover = np.zeros(len(p))
    for oval in cp.SKIN["ovals"]:
        y0, y1, z0, z1 = oval["box"]
        r = hypot((p[:, 1] - 0.5 * (y0 + y1)) / (0.5 * (y1 - y0)), (p[:, 2] - 0.5 * (z0 + z1)) / (0.5 * (z1 - z0)))
        cover = np.maximum(cover, _smooth((1.0 - r) * 0.5 * (y1 - y0)) * (np.abs(p[:, 0]) > oval["x"][0] - 0.3))
    return DIMPLE_COVER * cover * (np.abs(np.asarray(normals, dtype=float)[:, 0]) > 0.5)


def scribed_markings(look: Look) -> dict[str, list[Marking]]:
    """What the reference scribes in its skin, painted in the machinery's dark: lines on the mottle, not seams (Q83). The canopy's
    dimples are on the spine's skin; they ride with the canopy's piece, since the spine's own list is its brass strip."""
    dark = look.style.material("hull_dark").albedo
    return {"body": [Marking.paint("body", dark, belly_cover, placed=True)], "keel": [Marking.paint("keel", dark, keel_cover, placed=True)],
            "canopy": [Marking.paint("spine", dark, canopy_cover, placed=True)]}


def gold_panel_spots() -> list[tuple[float, float, tuple[float, float]]]:
    """Where the small gold panels lie on the deck, the same either side: rows across it, clear of the spine, the blisters,
    the crests and the fins; their sizes vary from spot to spot."""
    blister = np.concatenate(cp.loft_rings(cp.measured()["lofts"]["blister"]))
    lo, hi = blister.min(axis=0), blister.max(axis=0)
    spots = []
    for i, z in enumerate(np.arange(7.6, 31.0, 1.7)):
        w = cp.half_width(float(z))
        for j, share in enumerate((0.3, 0.5, 0.7, 0.88)):
            x = share * w
            clear = (x > cp.SPINE_HALF[0] + 1.0 and not (lo[0] - 0.5 < x < hi[0] + 0.5 and lo[2] - 2.6 < z < hi[2] + 0.4)
                     and hypot(x - CREST_AT[0], z - CREST_AT[1]) > CREST_R + 0.5 and not (z > FINS_FROM_Z - 0.6 and x < FINS_TO_X + 0.4))
            if clear and (3 * i + 5 * j) % 4 != 0:
                k = (7 * i + 3 * j) % 5
                size = (0.45 + 0.15 * k, 0.3 + 0.08 * ((i + j) % 4))
                spots += [(x, float(z), size), (-x, float(z), size)]
    return spots


def gold_markings(look: Look) -> dict[str, list[Marking]]:
    """The gold on the deck (lines, small panels, the crests) and the brass strip down the spine and the ridge and ribs on it."""
    gold = look.style.material("stripe").albedo
    body = []
    for z in GOLD_LINES_Z:
        w = 0.9 * cp.half_width(z)
        body.append(Marking.rect("body", (0.0, cp.deck_y(0.0, z), z), OUT, (0.0, 0.0, 1.0), UP, (2.0 * w, LINE_M), gold))
    z0, z1 = GOLD_LINE_Z
    for side in (1.0, -1.0):
        zc = 0.5 * (z0 + z1)
        body.append(Marking.rect("body", (side * GOLD_LINE_X, cp.deck_y(GOLD_LINE_X, zc), zc), OUT, (0.0, 0.0, 1.0), UP, (LINE_M, z1 - z0), gold))
    body.append(Marking.paint("body", gold, crest_cover, placed=True))
    body += [Marking.rect("body", (x, cp.deck_y(x, z), z), OUT, (0.0, 0.0, 1.0), UP, size, gold) for x, z, size in gold_panel_spots()]
    spine = cp.loft_rings(cp.measured()["lofts"]["spine"])
    z0, z1 = cp.STRIP_FROM_Z, float(spine[-1][0, 2])
    top = max(float(r[:, 1].max()) for r in spine)
    strip = lambda part: Marking.rect(part, (0.0, top, 0.5 * (z0 + z1)), OUT, (0.0, 0.0, 1.0), UP, (look.spine_strip_m, z1 - z0), capture_albedo(BRASS_SRGB))  # noqa: E731
    return {"body": body, "spine": [strip("spine")], "spine_fit": [strip("spine_fit")]}


def dress(pieces: list[cv.Piece], look: Look) -> tuple[list[cv.Piece], dict]:
    """No seams: the solid violet under the look's soft darker mottle (Q83), kept in the low set; then the gold and the
    outlines scribed in the belly, the keel and the canopy's flanks."""
    layout = SeamLayout.of([Mottle(level=MAJOR, size_m=size, share=share, darker=darker, seed=829 + 13 * k)
                            for k, (size, share, darker) in enumerate(look.mottle)])
    gold, scribed = gold_markings(look), scribed_markings(look)
    marks = {name: (*gold.get(name, ()), *scribed.get(name, ())) for name in (*gold, *(n for n in scribed if n not in gold))}
    return [cv.Piece(p.part.with_seams(layout), p.solid, p.side, p.fine) for p in pieces], marks


def ports(by_name: dict[str, Part]) -> list[Port]:
    """Cosmetic RCS (authored frame; ``r_`` names are mirrored): at the nose and, for the side thrust, on the outer face of
    each wing's root, with a port up and a port down beside it for the lift and the roll (Q97); none at the wing tips (M10 Q93)."""
    z = cp.NOSE_PORT_Z
    return [
        ("r_nose", (cp.half_width(z), 0.5 * (cp.deck_y(99.0, z) + cp.belly_y(99.0, z)), z), OUT),
        ("nose_up", (0.0, cp.nose_fin_top(2.0 * z), 2.0 * z), UP),
        ("nose_down", (0.0, cp.belly_y(0.0, 2.0 * z), 2.0 * z), DOWN),
        ("r_root", cp.wing_root_port(), OUT, ROOT_PORT),
        ("r_root_up", cp.wing_root_lift_port(1.0), UP, ROOT_PORT),
        ("r_root_down", cp.wing_root_lift_port(-1.0), DOWN, ROOT_PORT),
    ]


def lights(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Running lights at the wing tips, white on the spine's crown aft, the cabin glow behind the canopy."""
    top = by_name["spine"].anchor("top").position
    return {"starboard": by_name["wing_r"].anchor("tip").position + np.array([NAV_CLEARANCE_M, 0.0, 0.0]),
            "top": top + np.array([0.0, NAV_CLEARANCE_M, 0.0]), "top_lamp": top + np.array([0.0, 2.0, 0.0]), "cabin": np.array(cp.EYE)}


def joints(by_name: dict[str, Part]) -> dict[str, np.ndarray]:
    """Where each chunk breaks away: the body at its middle, the stern at the pocket's back wall, a wing at its fold."""
    wing = by_name["wing_r"].anchor("joint").position
    return {"body": np.array([0.0, cp.NOZZLE_Y, 18.0]), "stern": np.array([0.0, cp.NOZZLE_Y, 32.0]), "wing_r": wing, "wing_l": wing * np.array([-1.0, 1.0, 1.0])}


BEHIND_M = 0.01  # a face this far behind the window's plane is out of sight
WINDOW_X = 1.55  # half the canopy's window, its frame included
IN_CABIN = ("body", "spine", "canopy", "nose_fit", "spine_fit")  # the pieces that reach into the cabin or stand before its window


def _window_backs(mesh: Mesh) -> np.ndarray:
    """The faces behind the window that look back at the cabin: the panes' backs and ends, and the ends of the bars and the nose's fin under
    them. Nobody sees them from outside, and they would close the window off."""
    _, foot, head = cp.window_plane()
    out = np.array([0.0, head[1] - foot[1], foot[0] - head[0]])  # the way the window faces: up and ahead
    out /= np.linalg.norm(out)
    middle, normal = mesh.vertices[mesh.faces].mean(axis=1), mesh.face_normals()
    behind = (np.abs(middle[:, 0]) < WINDOW_X) & (middle[:, 2] > foot[1] - 0.05) & (middle[:, 2] < cp.EYE[2]) & ((middle - (0.0, *foot)) @ out < -BEHIND_M)
    return behind & ((normal @ out < -0.9) | (normal[:, 2] > 0.9))


def assemble(style: Style) -> list[cv.Piece]:
    """The ship's pieces; those round the cabin and before its window are left out of the cockpit view (``centauri_cabin.cleared``),
    and the faces that would close the window off from the cabin are not drawn."""
    out = []
    for p in cp.assemble(style):
        if p.part.name.removesuffix("_r") in IN_CABIN:
            mesh = p.part.mesh
            backs = _window_backs(mesh) if p.name in ("canopy", "nose_fit") else np.zeros(mesh.face_count, dtype=bool)
            p = replace(p, part=replace(p.part, mesh=hide(centauri_cabin.cleared(mesh), backs)))
        out.append(p)
    return out


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin round the pilot's eye (body frame), looking out through the canopy's window."""
    panes, foot, head = cp.window_plane()
    y, z = cp.EYE[1:]
    mesh, light = centauri_cabin.lit(cockpit.interior(eye, panes, foot - (y, z), head - (y, z), CABIN), eye)
    return mesh, light, cockpit.screens(eye)


CABIN = replace(SHUTTLE_LOOK.style, materials={**SHUTTLE_LOOK.style.materials, **centauri_cabin.cabin_materials()})
CRAFT = Craft(ASSET_ID, 0.25, ("body", "stern", "wing_l", "wing_r"), SHUTTLE_LOOK, assemble, dress, cp.NOZZLE_Y,
              (("l", "left", "engine_l", cp.NOZZLE_EXIT_R), ("r", "right", "engine_r", cp.NOZZLE_EXIT_R)), 0.0,
              (*cp.RETRO_AT, RETRO_R), ports, lights, joints, no_docks, drawn=drawn, cabin=cabin, mouths=cp.MOUTHS,
              surface=lambda: {"coat": dict(COAT), "glint": dict(GLINT)})  # fmt: skip


def build(ctx: BuildContext) -> AssetOutputs:
    return build_craft(CRAFT, ctx)

"""The Earth-built cockpits' kit: what the interiors of the Kestrel, the crew shuttle, the construction tender and the raider share. Its paints, window
frames, beams, key banks, readouts, vents, seats, the dash with the Starfury's three screens and lamp row, and the cabin's baked light.

An interior is drawn in cabin meters round the eye, then shrunk toward it by the ship's ``scale`` so that it fits inside the hull: the eye never
moves, so the picture stays the same. Frame: the eye's position plus Godot axes (-Z forward).
"""

from __future__ import annotations

import math
from copy import copy
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Material, Mesh, unit
from . import cabin_light
from .cockpit import _BEZEL_GROW, _BEZEL_PROUD, _SCREEN_PROUD, INDICATORS, CockpitSpec, Plane, _on, _outline, _Shell, _surround, _wing_plane, cockpit_screens
from .narn_frazi_cockpit import _bezel, _inset, _Panel, _raised

TEXELS_PER_M = 1200.0  # a console screen's own fineness at full scale (``CockpitScreens.PIXELS_PER_M``)
FINE_M = 0.10  # the longest edge a face keeps, for the baked light
# The cabins' surfaces (linear). ``MeshMaterials.cockpit`` in the game gives what glows its glow by name.
PAINTS = {
    "grey": (0.215, 0.225, 0.235), "trim": (0.40, 0.41, 0.40), "slate": (0.095, 0.102, 0.115), "charcoal": (0.045, 0.047, 0.053), "metal": (0.10, 0.10, 0.105),
    "dark": (0.020, 0.020, 0.022), "band": (0.20, 0.022, 0.016), "brown": (0.085, 0.050, 0.038), "hazard": (0.62, 0.36, 0.025), "seat": (0.045, 0.055, 0.085),
    "rust": (0.17, 0.085, 0.07), "rustdark": (0.075, 0.040, 0.035),
    "green": (0.10, 0.52, 0.10), "amber": (0.72, 0.34, 0.03), "blue": (0.06, 0.20, 0.62), "white": (0.52, 0.52, 0.46), "red": (0.55, 0.022, 0.014), "haze": (0.22, 0.32, 0.46),
    "lamp": (0.36, 0.35, 0.31), "rim": (0.62, 0.68, 0.70), "mauve": (0.20, 0.105, 0.10), "plum": (0.075, 0.040, 0.042),
    "mint": (0.10, 0.52, 0.29), "pink": (0.72, 0.27, 0.25), "lilac": (0.36, 0.31, 0.66), "peach": (0.76, 0.34, 0.13), "grid": (0.13, 0.10, 0.10),
    "cyan": (0.06, 0.50, 0.66),
}  # fmt: skip
GLOWING = ("green", "amber", "blue", "white", "red", "haze", "lamp", "rim", "mint", "pink", "lilac", "peach", "grid", "cyan")
Place = tuple[float, float]


def paint(name: str) -> Material:
    """A cabin surface's material."""
    return Material(f"ec_cockpit_{name}", PAINTS[name])


def state_lamp(name: str) -> Material:
    """A lamp of the indicator row; the game lights it by its name."""
    return Material(f"ef_cockpit_ind_{name}", (0.05, 0.05, 0.05))


# --- panels ------------------------------------------------------------------------------------------------------------------------
def wall(shell: _Shell, middle: Sequence[float], across: Sequence[float], up: Sequence[float], mirrored: bool = True) -> _Panel:
    """A flat wall whose places are given in meters from ``middle``."""
    m, u, v = (np.array(p, dtype=float) for p in (middle, across, up))
    return _Panel(shell, (m, m + u, m + u + v, m + v), mirrored)


class PicturePanel(_Panel):
    """A panel whose places are where the pilot sees them: 1080p pixels from the picture's middle, y up."""

    def __init__(self, shell: _Shell, spec: CockpitSpec, plane: Plane, mirrored: bool = True) -> None:
        self.shell, self.mirrored, self.spec, self.plane, self.normal = shell, mirrored, spec, plane, unit(plane[1])

    def at(self, u: float, v: float, lift: float = 0.0) -> np.ndarray:
        return _on(self.spec, u, v, self.plane) + lift * self.normal


def face(panel: _Panel, places: Sequence[Place], material: Material, lift: float = 0.0) -> None:
    """A flat piece lying on a panel."""
    panel.put(panel.outline(places) + lift * panel.normal, material)


def rect(x0: float, y0: float, x1: float, y1: float) -> list[Place]:
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def rings(panel: _Panel, outline: np.ndarray, steps: Sequence[tuple[float, float, Material]]) -> None:
    """Sloped bands round an outline, from the outermost in: each ring's distance out from it, its height and the paint of the band inside it."""
    lines = [(_inset(outline, panel.normal, -out) + high * panel.normal, material) for out, high, material in steps]
    for (low, material), (top, _) in zip(lines, lines[1:], strict=False):
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            panel.put([low[i], low[j], top[j], top[i]], material)


def wall_round(panel: _Panel, corners: np.ndarray, hole: np.ndarray, material: Material) -> None:
    """A flat wall with a hole in it, corner for corner."""
    for i in range(len(corners)):
        j = (i + 1) % len(corners)
        panel.put([corners[i], corners[j], hole[j], hole[i]], material)


def lifted(panel: _Panel, high: float) -> _Panel:
    """The same places on a surface standing ``high`` over a panel: the top of a plate raised on it."""
    top = copy(panel)
    if isinstance(panel, PicturePanel):
        top.plane = (np.asarray(panel.plane[0]) + high * panel.normal, panel.plane[1])
        return top
    top.a, top.b, top.c, top.d = (p + high * panel.normal for p in (panel.a, panel.b, panel.c, panel.d))
    return top


def beam(panel: _Panel, a: Place, b: Place, width: float, high: float, top: Material, side: Material, bevel: float = 0.010, low: float = 0.0) -> None:
    """A raised bar with sloped sides lying on a panel from ``a`` to ``b``."""
    along = np.array(b) - np.array(a)
    out = 0.5 * width * np.array([-along[1], along[0]]) / float(np.linalg.norm(along))
    places = [tuple(np.array(a) - out), tuple(np.array(b) - out), tuple(np.array(b) + out), tuple(np.array(a) + out)]
    panel.plate(places, top, side, low, high, bevel)


def bolts(panel: _Panel, spots: Sequence[Place], radius: float, high: float, material: Material) -> None:
    for x, y in spots:
        panel.dome(x, y, radius, radius, high, high + 0.4 * radius, material, paint("dark"))


# --- fittings ----------------------------------------------------------------------------------------------------------------------
def keys(panel: _Panel, x0: float, y0: float, x1: float, y1: float, columns: int, rows: Sequence[str], rim: float = 0.008, high: float = 0.012) -> None:
    """A bank of lit keys in a pale rim on a dark plate, a paint for each key in ``rows``, repeated along its row (``-``: a dark key)."""
    panel.bezel(rect(x0, y0, x1, y1), rim, high, paint("metal"))
    panel.box(x0, y0, x1, y1, paint("dark"), paint("dark"), 0.001, 0.002, 0.0)
    names = {"g": "green", "a": "amber", "b": "blue", "w": "white", "r": "red", "-": "slate", "m": "mint", "p": "pink", "l": "lilac", "o": "peach", "c": "cyan"}
    dx, dy = (x1 - x0) / columns, (y1 - y0) / len(rows)
    for r, row in enumerate(rows):
        for c in range(columns):
            x, y = x0 + c * dx, y1 - (r + 1) * dy
            panel.box(x + 0.12 * dx, y + 0.16 * dy, x + 0.88 * dx, y + 0.84 * dy, paint(names[row[c % len(row)]]), paint("dark"), 0.002, 0.7 * high, 0.15 * high)


def readout(panel: _Panel, x0: float, y0: float, x1: float, y1: float, kind: int, rim: float = 0.010, high: float = 0.014) -> None:
    """A small screen of the show's sort: blocks and bars of green, amber and blue on black. ``kind`` picks one of three pictures."""
    panel.bezel(rect(x0, y0, x1, y1), rim, high, paint("charcoal"))
    panel.box(x0, y0, x1, y1, paint("dark"), paint("dark"), 0.001, 0.002, 0.0)
    pictures = (
        # a bar graph over two rows of blocks
        (*((0.08 + 0.075 * k, 0.56, 0.05, h, "a") for k, h in enumerate((0.12, 0.22, 0.17, 0.30, 0.26, 0.33))), *((0.56 + 0.075 * k, 0.56, 0.05, h, "w") for k, h in enumerate((0.20, 0.10, 0.25, 0.15, 0.29))),
         (0.08, 0.48, 0.84, 0.025, "a"), (0.08, 0.30, 0.30, 0.10, "g"), (0.42, 0.30, 0.18, 0.10, "g"), (0.66, 0.30, 0.26, 0.10, "b"), (0.08, 0.12, 0.50, 0.10, "b"), (0.64, 0.12, 0.28, 0.10, "a")),
        # stacked buttons in two columns
        (*((0.10, 0.84 - 0.115 * k, 0.34, 0.075, c) for k, c in enumerate("ggbgaggg")), *((0.54, 0.84 - 0.115 * k, 0.36, 0.075, c) for k, c in enumerate("gagbbgaa"))),
        # a plot: a frame, three traces and a row of marks
        ((0.08, 0.88, 0.84, 0.02, "g"), (0.08, 0.26, 0.84, 0.02, "g"), (0.08, 0.26, 0.015, 0.64, "g"), (0.18, 0.40, 0.22, 0.02, "a"), (0.40, 0.40, 0.015, 0.28, "a"), (0.40, 0.68, 0.30, 0.02, "a"),
         (0.24, 0.54, 0.50, 0.02, "b"), (0.72, 0.46, 0.10, 0.10, "r"), *((0.10 + 0.21 * k, 0.09, 0.16, 0.09, c) for k, c in enumerate("gagb"))),
    )  # fmt: skip
    names = {"g": "green", "a": "amber", "b": "blue", "w": "white", "r": "red"}
    w, h = x1 - x0, y1 - y0
    for u, v, du, dv, c in pictures[kind % 3]:
        face(panel, rect(x0 + u * w, y0 + v * h, x0 + (u + du) * w, y0 + (v + dv) * h), paint(names[c]), 0.004)


def vent(panel: _Panel, x0: float, y0: float, x1: float, y1: float, slats: int, material: Material) -> None:
    """A dark hollow in a rim with slats across it."""
    panel.bezel(rect(x0, y0, x1, y1), 0.010, 0.014, material)
    face(panel, rect(x0, y0, x1, y1), paint("dark"), 0.001)
    step = (y1 - y0) / slats
    for k in range(slats):
        panel.box(x0 + 0.006, y0 + (k + 0.25) * step, x1 - 0.006, y0 + (k + 0.75) * step, material, paint("dark"), 0.002, 0.011, 0.004)


def hazard(panel: _Panel, x0: float, y0: float, x1: float, y1: float, count: int, high: float = 0.008, color: str = "hazard") -> None:
    """A raised strip of slanted stripes, ``color`` and black."""
    panel.box(x0, y0, x1, y1, paint("dark"), paint("dark"), 0.0, high, 0.003)
    step, lean = (x1 - x0) / count, 0.5 * (y1 - y0)
    for k in range(count):
        a, b = x0 + k * step + 0.1 * step, x0 + k * step + 0.6 * step
        places = [(max(min(x, x1), x0), y) for x, y in ((a - lean, y0), (b - lean, y0), (b + lean, y1), (a + lean, y1))]
        face(panel, places, paint(color), high + 0.0015)


def lamp(panel: _Panel, x0: float, y0: float, x1: float, y1: float, color: str = "lamp") -> None:
    """A lit cover in a deep dark rim."""
    panel.bezel(rect(x0, y0, x1, y1), 0.014, 0.022, paint("slate"))
    face(panel, rect(x0, y0, x1, y1), paint(color), 0.004)


def seat(shell: _Shell, middle: Sequence[float], width: float, mirrored: bool = False, top: float = -0.08, foot: float = -0.90) -> None:
    """A seat's back seen from ahead: a dark shell with a padded back, a headrest and two straps. ``middle`` is on its face at eye height."""
    back = wall(shell, middle, (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), mirrored)
    h = 0.5 * width
    places = [(-h, foot), (h, foot), (1.06 * h, top - 0.30), (0.62 * h, top), (-0.62 * h, top), (-1.06 * h, top - 0.30)]
    outline = back.outline(places)
    rings(back, outline, ((0.0, -0.16, paint("charcoal")), (0.0, 0.0, paint("metal")), (-0.012, 0.012, paint("charcoal")), (-0.030, 0.004, paint("charcoal"))))
    back.put(_inset(outline, back.normal, 0.030) + 0.004 * back.normal, paint("charcoal"))
    for pad in (((-0.50, -0.16), (0.50, -0.16), (0.44, -0.035), (-0.44, -0.035)), ((-0.80, -0.44), (0.80, -0.44), (0.76, -0.20), (-0.76, -0.20)),
                ((-0.78, -0.80), (0.78, -0.80), (0.80, -0.47), (-0.80, -0.47))):  # fmt: skip
        back.plate([(x * h, top + y) for x, y in pad], paint("seat"), paint("seat"), 0.004, 0.032, 0.022)
    for x in (-0.42 * h, 0.42 * h):
        back.box(x - 0.018, top - 0.78, x + 0.018, top - 0.18, paint("slate"), paint("dark"), 0.030, 0.037, 0.003)


def stick(shell: _Shell, x: float, z: float, floor_y: float, high: float, mirrored: bool = False) -> None:
    """A control stick on its pedestal: a pale foot, a dark boot and a grip, standing on the deck."""
    deck = wall(shell, (x, floor_y, z), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), mirrored)
    deck.box(-0.11, -0.13, 0.11, 0.13, paint("grey"), paint("grey"), 0.0, high - 0.24, 0.025)
    top = lifted(deck, high - 0.24)
    top.box(-0.055, -0.055, 0.055, 0.055, paint("dark"), paint("dark"), 0.0, 0.06, 0.022)
    lifted(top, 0.06).box(-0.024, -0.030, 0.024, 0.030, paint("charcoal"), paint("charcoal"), 0.0, 0.15, 0.004)
    head = lifted(top, 0.20)
    head.box(-0.034, -0.050, 0.034, 0.040, paint("charcoal"), paint("charcoal"), 0.0, 0.05, 0.010)
    lifted(head, 0.05).box(-0.010, -0.030, 0.010, -0.010, paint("red"), paint("dark"), 0.0, 0.006, 0.002)


# --- the dash ----------------------------------------------------------------------------------------------------------------------
def screens(spec: CockpitSpec, eye: Sequence[float] | np.ndarray, scale: float, square: bool) -> dict[str, dict]:
    """The dash's screens for the hardpoints, in the uniform places on the picture; ``square``: the radar's corners are not cut."""
    found = _own_screens(spec, square)
    for screen in found.values():
        screen["center"] = (np.asarray(eye, dtype=float) + scale * np.array(screen["center"])).tolist()
        screen["size"] = [scale * v for v in screen["size"]]
        screen["corner"] *= scale
        screen["texels_per_m"] = TEXELS_PER_M / scale
    return found


def _own_screens(spec: CockpitSpec, square: bool) -> dict[str, dict]:
    found = cockpit_screens(spec, np.zeros(3))
    if square:
        found["octagon"]["corner"] = 0.0
    return found


def console(shell: _Shell, spec: CockpitSpec, square: bool, case: str = "metal", rim: str = "rim") -> None:
    """The three screens in their raised surrounds and the lamp row on the radar's upper rim; ``case`` paints the surrounds."""
    dark, metal, lit = paint("dark"), paint(case), paint(rim)
    found = _own_screens(spec, square)
    radar = found["octagon"]
    _surround(shell, radar, 1.0, dark, metal, lit)
    for sign in (1.0, -1.0):
        _surround(shell, found["right"], sign, dark, metal, dark)
    centre, up, normal = (np.array(radar[k]) for k in ("center", "up", "normal"))
    right = np.cross(up, normal)
    row = centre + (0.5 * radar["size"][1] + 0.5 * (0.004 + _BEZEL_GROW)) * up + (_BEZEL_PROUD - _SCREEN_PROUD + 0.001) * normal
    for i, name in enumerate(INDICATORS):
        at = row + (i - 0.5 * (len(INDICATORS) - 1)) * 0.042 * right
        shell.poly([at + a * 0.014 * right + b * 0.0045 * up for a, b in ((-1, 1), (1, 1), (1, -1), (-1, -1))], state_lamp(name))


def radar_block(shell: _Shell, spec: CockpitSpec, square: bool, material: Material, grow: float, deep: float) -> None:
    """The radar's housing: a thick raised frame round its surround, its sides running ``deep`` back into the dash."""
    radar = _own_screens(spec, square)["octagon"]
    normal = np.array(radar["normal"])
    inner, outer = np.array(_outline(radar, _BEZEL_GROW - 0.002)), np.array(_outline(radar, _BEZEL_GROW + grow))
    count = len(inner)
    for (a, ha), (b, hb) in (((inner, -0.004), (inner, 0.004)), ((inner, 0.004), (outer, 0.004)), ((outer, 0.004), (outer, -deep))):
        for i in range(count):
            j = (i + 1) % count
            shell.poly([a[i] + ha * normal, a[j] + ha * normal, b[j] + hb * normal, b[i] + hb * normal], material)


def dash_panel(shell: _Shell, spec: CockpitSpec) -> PicturePanel:
    """The face the side screens stand on, addressed by where the pilot sees it."""
    return PicturePanel(shell, spec, _wing_plane(spec))


# --- the baked light ---------------------------------------------------------------------------------------------------------------
Lamp = tuple[Sequence[float], Sequence[float], float]  # where it hangs, its color and strength, how far it reaches


def lit(mesh: Mesh, eye: Sequence[float] | np.ndarray, scale: float, lamps: Sequence[Lamp], floor: float = 0.05, half: bool = True,
        edge_m: float = FINE_M) -> tuple[Mesh, np.ndarray]:
    """The interior cut fine, shrunk to its place at ``eye``, with the light baked on it as an RGB share per vertex: grooves and the feet of
    raised plates dark, ``lamps`` on the rest, what glows of itself a little dimmer toward its edges. ``half``: the cabin is a mirror image.
    ``edge_m``: the longest edge a face keeps."""
    coarse, cut = mesh, cabin_light.fine(mesh, edge_m)
    at, looks, back = cabin_light.corners(cut)
    names = np.array([m.name.rpartition("_")[2] for m in mesh.materials])
    kind = np.empty(len(at), dtype=names.dtype)
    kind[back[cut.faces.reshape(-1)]] = np.repeat(names[cut.face_material], 3)
    tris = coarse.vertices[coarse.faces]
    flip = np.where(at[:, :1] < 0.0, [-1.0, 1.0, 1.0], [1.0, 1.0, 1.0]) if half else np.ones(3)
    _, first, twin = np.unique(np.round(np.hstack([at * flip * 4e3, looks * flip * 50.0])), axis=0, return_index=True, return_inverse=True)
    open_to = cabin_light.open_share(at[first], looks[first], tris)[twin.reshape(-1)]

    def facing(spot: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        way = spot - at
        far = np.linalg.norm(way, axis=1)
        return np.clip(np.einsum("ij,ij->i", way, looks) / np.maximum(far, 1e-6), 0.0, 1.0), far

    share = 0.30 + 0.70 * open_to
    out = np.full((len(at), 3), floor)
    for spot, color, reach in lamps:
        turned, far = facing(np.array(spot, dtype=float))
        out += ((0.12 + 0.88 * turned) / (1.0 + (far / reach) ** 2))[:, None] * np.array(color, dtype=float)
    out *= share[:, None]
    glowing = np.isin(kind, GLOWING)
    own = (0.30 + 0.70 * open_to**1.3) * (0.62 + 0.38 * facing(np.zeros(3))[0])
    out[glowing] = own[glowing, None]
    placed = Mesh(cut.vertices * scale + np.asarray(eye, dtype=float), cut.faces, cut.face_material, cut.materials)
    return placed, np.clip(np.round(out, 3), 0.0, 1.0)[back]


def joined(meshes: Sequence[Mesh]) -> Mesh:
    """Meshes as one, each paint once."""
    paints = tuple(dict.fromkeys(m for mesh in meshes for m in mesh.materials))
    base = np.cumsum([0, *(len(mesh.vertices) for mesh in meshes)])
    index = [np.array([paints.index(m) for m in mesh.materials])[mesh.face_material] for mesh in meshes]
    return Mesh(np.concatenate([m.vertices for m in meshes]), np.concatenate([m.faces + b for m, b in zip(meshes, base, strict=False)]), np.concatenate(index), paints)


def around(yaw_deg: float, distance: float, y: float = 0.0) -> np.ndarray:
    """A point ``yaw_deg`` to starboard of the nose, that far from the eye across the deck."""
    a = math.radians(yaw_deg)
    return np.array([distance * math.sin(a), y, -distance * math.cos(a)])


def meet(a: Plane, b: Plane, y: float) -> np.ndarray:
    """Where two walls and the height ``y`` meet."""
    rows = np.array([a[1], b[1], [0.0, 1.0, 0.0]])
    return np.linalg.solve(rows, np.array([a[1] @ a[0], b[1] @ b[0], y]))


__all__ = ["GLOWING", "PAINTS", "PicturePanel", "around", "beam", "bolts", "console", "dash_panel", "face", "hazard", "joined", "keys", "lamp", "lifted", "lit", "meet", "paint",
           "radar_block", "readout", "rect", "rings", "screens", "seat", "state_lamp", "stick", "vent", "wall", "wall_round", "_bezel", "_inset", "_raised"]

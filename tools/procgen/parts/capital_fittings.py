"""Capital fittings (M10-T05, D12.1): rotating sections, antennae and lamps.

* A rotating section is built about the z axis with its middle at the origin: a collar round the hull and arms carrying
  habitat blocks. It turns as a piece of its own (``core/capital.py``, ``PieceSpec``: a pivot on the axis and a spin), so
  the generator puts it in a section of that piece and the game drives it as an ``AnimatableBody3D`` (the station's drum).
* An antenna and a lamp are built on a mount (+y the normal, -z the front); stand them with ``Module.mounted``. A lamp's
  light hardpoint (``hardpoints.lights[]``) has ``forward`` the way it shines and ``params``: ``role`` (``port``,
  ``starboard``, ``top``, ``beacon`` or ``flood``), ``colour`` (linear RGB) and ``range_m``.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import Material, Mesh, box, lathe, rotation_x, rotation_z, tapered_box
from ..styles import Style
from .capital import LIGHT, MARK, SKIN_FITTING, SKIN_HULL, SKIN_NONE, Hardpoint, Module, module
from .raider_carrier import tube

LIGHT_ROLES = ("port", "starboard", "top", "beacon", "flood")
TIP = "tip"  # the role of a light drawn by the game as a point, with no lamp on the hull
COLLAR_SIDES = 16


def rotating_section(name: str, collar_m: tuple[float, float, float], arm_m: tuple[float, float], block_m: tuple[float, float, float],
                     style: Style, arms: int = 2) -> Module:
    """A rotating section: a collar (inner radius, outer radius, length) round the axis, ``arms`` arms (width, reach from
    the axis to the block's inner face) and a habitat block (width, height along the arm, length along the axis) on each.
    The collar's bore is left open for the hull that runs through it."""
    r_in, r_out, length = collar_m
    arm_w, reach = arm_m
    bw, bh, bl = block_m
    if not 0.0 < r_in < r_out or length <= 0.0 or reach <= r_out or arms < 1 or min(arm_w, bw, bh, bl) <= 0.0:
        raise ValueError(f"rotating section {name!r}: the collar, the arms and the blocks need sizes, the arms reaching past the collar")
    hull, dark = style.material("hull"), style.material("hull_dark")
    half = 0.5 * length
    collar = lathe([(-half, r_in), (-half, r_out), (half, r_out), (half, r_in), (-half, r_in)], COLLAR_SIDES, [dark, hull, dark, dark],
                   creases={1, 2, 3})
    grow = 1.0 / math.cos(math.pi / COLLAR_SIDES)
    meshes = [collar]
    shapes = col.ring_sectors(f"{name}_collar", (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), r_in, r_out * grow, -half, half, 12)
    for k in range(arms):
        turn = rotation_z(2.0 * math.pi * k / arms)
        arm_len = reach - r_out + 0.3 * (r_out - r_in)
        arm_mid = (0.0, reach - 0.5 * arm_len, 0.0)
        arm = box((arm_w, arm_len, 0.6 * min(length, bl)), dark, arm_mid).transformed(turn)
        block = tapered_box(bl, (bw, bh), (bw, bh), hull, center=(0.0, reach + 0.5 * bh, 0.0),
                            materials_by_face={"top": style.material("hull_panel")}).transformed(turn)
        meshes += [arm, block]
        shapes += [col.box(f"{name}_arm_{k + 1}", arm_mid, (arm_w, arm_len, 0.6 * min(length, bl))).transformed(turn),
                   col.box(f"{name}_block_{k + 1}", (0.0, reach + 0.5 * bh, 0.0), (bw, bh, bl)).transformed(turn)]
    return module(name, Mesh.concatenate(meshes), shapes, skin=SKIN_HULL)


def antenna(name: str, height_m: float, style: Style, dish_m: float = 0.0, spars: int = 2) -> Module:
    """An antenna: a mast ``height_m`` tall with ``spars`` cross spars, and a dish ``dish_m`` across at its top when given."""
    if height_m <= 0.0 or dish_m < 0.0 or spars < 0:
        raise ValueError(f"antenna {name!r} needs a height")
    r = max(0.012 * height_m, 0.08)
    metal = style.material("rcs")
    meshes = [tube((0.0, 0.0, 0.0), (0.0, height_m, 0.0), [(0.0, 1.6 * r), (0.3 * height_m, r), (height_m, 0.6 * r)], 6, metal)]
    shapes = [col.capsule_between(name, (0.0, r, 0.0), (0.0, height_m - r, 0.0), 1.6 * r)]
    for k in range(spars):
        y = height_m * (0.45 + 0.4 * k / max(spars, 1))
        span = 0.22 * height_m * (1.0 - 0.35 * k)
        meshes.append(tube((-span, y, 0.0), (span, y, 0.0), [(0.0, 0.5 * r), (2.0 * span, 0.5 * r)], 5, metal))
        shapes.append(col.capsule_between(f"{name}_spar_{k + 1}", (-span, y, 0.0), (span, y, 0.0), 0.6 * r))
    if dish_m > 0.0:
        d = 0.5 * dish_m
        bowl = lathe([(0.0, 0.0), (0.06 * d, 0.55 * d), (0.3 * d, d), (0.35 * d, d), (0.12 * d, 0.6 * d), (0.04 * d, 0.0)], 12, style.material("hull_panel"))
        meshes.append(bowl.transformed(rotation_x(math.pi), (0.0, height_m, -0.3 * d)))
        shapes.append(col.box(f"{name}_dish", (0.0, height_m, -0.5 * d), (dish_m, dish_m, 0.4 * d)))
    return module(name, Mesh.concatenate(meshes), shapes, skin=SKIN_NONE, fine=0.5)


def lamp(name: str, role: str, colour: tuple[float, float, float], range_m: float, size_m: float = 0.8, strength: float = 4.0) -> Module:
    """A running light: a small glowing housing and its light hardpoint, shining along the mount's normal."""
    if role not in LIGHT_ROLES:
        raise ValueError(f"lamp {name!r}: role must be one of {LIGHT_ROLES}")
    if range_m <= 0.0 or size_m <= 0.0:
        raise ValueError(f"lamp {name!r} needs a range and a size")
    albedo = tuple(0.5 * float(c) for c in colour)
    glow = Material(f"lamp_{role}", albedo, emissive=tuple(float(c) for c in colour), emissive_strength=strength)
    mesh = tapered_box(size_m, (size_m, 0.5 * size_m), (size_m, 0.5 * size_m), glow, center=(0.0, 0.25 * size_m, 0.0))
    point = Hardpoint(name, LIGHT, (0.0, 0.5 * size_m + 0.1, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0),
                      {"role": role, "colour": [round(float(c), 4) for c in colour], "range_m": round(range_m, 2)})
    return module(name, mesh, [col.box(name, (0.0, 0.25 * size_m, 0.0), (size_m, 0.5 * size_m, size_m))], [point], skin=SKIN_NONE)


def tip_light(name: str, tip: Sequence[float], along: Sequence[float], colour: tuple[float, float, float], radius_m: float, clear_m: float = 1.0,
              drive: bool = False, blink: bool = False) -> Hardpoint:
    """A small light at the ``tip`` of a mast or an aerial pointing ``along``: a glowing point ``radius_m`` across its soft edge, drawn by the
    game (``CapitalTipLights``) so it still reads where a lamp that size is under a pixel. It stands ``clear_m`` past the tip, so the mast
    never covers it from the side. A ``drive`` one is part of the nearest engine's light and follows its thrust; a
    ``blink`` one goes slowly on and off. No geometry is made here."""
    if radius_m <= 0.0 or clear_m < 0.0:
        raise ValueError(f"tip light {name!r} needs a radius, and cannot stand inside its mast")
    axis = np.asarray(along, dtype=float) / np.linalg.norm(along)
    up = (0.0, 0.0, -1.0) if abs(axis[1]) > 0.9 else (0.0, 1.0, 0.0)
    at = tuple(float(v) for v in np.asarray(tip, dtype=float) + clear_m * axis)
    return Hardpoint(name, LIGHT, at, tuple(float(v) for v in axis), up, {"role": TIP, "colour": [round(float(c), 4) for c in colour], "radius_m": round(radius_m, 2), **({"drive": True} if drive else {}), **({"blink": True} if blink else {})})


def hull_mark(name: str, at: Sequence[float], normal: Sequence[float], up: Sequence[float], height_m: float,
              colour: tuple[float, float, float] = (0.84, 0.85, 0.87), text: str = "initial", only_faction: str = "", stretch: float = 1.0,
              outline: bool | float = False, placard: tuple[tuple[float, float, float], tuple[float, float, float]] | None = None, layer: int = 0, glow: dict | None = None) -> Hardpoint:
    """A place for painted lettering on a hull (``core/glyphs.py``): ``at`` is the letter's centre on the face, ``normal`` the
    face's outward direction and ``up`` the way the letters stand. ``text`` is what the ship wears, chosen when it is spawned:
    ``initial`` the first letter of its name (the EA destroyers' bows), ``name`` its whole name (the Hyperion's roof and tower), or a
    fixed string. ``only_faction`` shows it only on a ship of that faction (the renegades' red X); ``stretch`` widens the print
    (the Hyperion's bow name is wider than its tower's); ``outline`` rims the letters in black, ``True`` as
    wide as ``glyphs.OUTLINE`` or a number for its width in letter heights (one width a hull: the letters share a print); ``placard`` sets the lettering on a panel of its first colour ringed by a line of its second (the destroyers' name
    boards), sized by the game to the text; ``layer`` over 0 prints it on top of the marks under it (light letters over their dark print);
    ``glow`` is a flood lamp's light on the letters and their board, as ``hull_image`` takes it.
    The game draws it; no geometry is made here."""
    if height_m <= 0.0 or stretch <= 0.0:
        raise ValueError(f"mark {name!r} needs a height and a positive stretch")
    return Hardpoint(name, MARK, tuple(at), tuple(normal), tuple(up),
                     {"text": text, "height_m": round(height_m, 2), "colour": [round(float(c), 4) for c in colour],
                      **({"only_faction": only_faction} if only_faction else {}), **({"stretch": round(stretch, 3)} if stretch != 1.0 else {}),
                      **({"outline": outline if outline is True else round(outline, 3)} if outline else {}), **({"layer": layer} if layer else {}), **({"placard": _placard(*placard)} if placard else {}), **({"glow": glow} if glow else {})})


PLACARD_MARGIN, PLACARD_LINE = 0.35, 0.07  # the panel's clear margin round the letters and its line's width, in letter heights


def _placard(colour: tuple[float, float, float], line: tuple[float, float, float]) -> dict:
    return {"colour": [round(float(c), 4) for c in colour], "line_colour": [round(float(c), 4) for c in line], "margin": PLACARD_MARGIN,
            "line_width": PLACARD_LINE}


def hull_image(name: str, at: Sequence[float], normal: Sequence[float], up: Sequence[float], image: str, width_m: float, height_m: float,
               glow: dict | None = None) -> Hardpoint:
    """A place for a painted picture on a hull (``core/hull_decals.IMAGES``: the Earth Alliance emblem), drawn by the game as a sharp
    decal; placed as ``hull_mark``'s lettering is. ``glow`` is a flood lamp's light on it, in the picture's own frame (``lamp`` and
    ``direction`` along its right, up and out; the cone, range, linear ``colour`` and ``strength``), as the hull's pools are baked."""
    if width_m <= 0.0 or height_m <= 0.0:
        raise ValueError(f"image mark {name!r} needs a size")
    return Hardpoint(name, MARK, tuple(at), tuple(normal), tuple(up),
                     {"image": image, "width_m": round(width_m, 3), "height_m": round(height_m, 3), **({"glow": glow} if glow else {})})


__all__ = ["LIGHT_ROLES", "TIP", "antenna", "hull_image", "hull_mark", "lamp", "rotating_section", "tip_light"]

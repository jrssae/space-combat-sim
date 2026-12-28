"""The EA Aegis platform's paint: gray plates with dark joints under the fleet's near tile, a dark collar, a pale streaked gun, blue heat
exchangers in gray frames, gold foil, and white rods. The colors are read off the show's stills in the untracked ``references/`` (nothing of
them is copied), as sRGB."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.geometry import Material
from ..core.markings import Marking
from ..core.portable_math import hypot
from ..parts import ea_aegis_hull as hull
from ..parts.ea_aegis_solids import MIDDLE_Z, UNIT_M, way
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .ea_warlock import TILE
from .patch_skin import PatchSkin

PREFIX = "aeg"
PLATE, JOINT, COLLAR, GUN, POD, RIM = 0x625D67, 0x1C1B1F, 0x45434B, 0x8E8991, 0x34323A, 0x6A6870
BLUE, FRAME, ROD, TRUSS, GOLD, LENS, CONE, TANK = 0x0F1040, 0x77737A, 0xC6C0C4, 0x7F978E, 0x8C6722, 0xB0607A, 0x8C878F, 0xA8A4AC
STUD, PALE, BLUE_LIGHT = 0x2B2A2F, 0xB8B3BA, 0x2640FF
ROUGHNESS, METALLIC = 0.74, 0.2
WEAR = (0.10, 0.12, 0.12)  # edge wear, streaks, grime
COAT = {"share": 0.10, "roughness": 0.75}
SKIN = PatchSkin(tone=0.0, patches=(), proud=0.0, scratches=0.0, sheen=0.08, tile_m=16.0, tile=TILE)
SOFT_M = 0.18  # a painted line's edge fades over this


def _lifted(srgb: int) -> tuple[float, float, float]:
    """A paint, brightened by what the near tile darkens it."""
    lift = 1.0 / SKIN.tile.mean()
    return tuple(min(1.0, float(c) * lift) for c in _lin(srgb))  # type: ignore[return-value]


def _paint(role: str, srgb: int, paneled: bool = True, rough: float = ROUGHNESS, metal: float = METALLIC) -> Material:
    return Material(f"{PREFIX}_{role}", _lifted(srgb), paneled=paneled, metallic=metal, roughness=rough)


def _light(role: str, srgb: int, strength: float) -> Material:
    c = _lin(srgb)
    return Material(f"{PREFIX}_{role}", tuple(0.25 * v for v in c), emissive=c, emissive_strength=strength, roughness=0.5)


def ea_aegis() -> CapitalStyle:
    """The platform's style."""
    plate = _paint("plate", PLATE, False)
    flat = {"seam": 0x100F12, "joint": JOINT, "collar": COLLAR, "collar_top": 0x38363D, "scoop": 0x4B4951, "seat": 0x3A383F, "stud": STUD, "strut": 0x323036, "hub": 0x5E5B62, "patch": 0x57535C,
            "waist": 0x59555D, "waist_dark": 0x3A383F, "cone": CONE, "under": 0x3E3C43, "truss": TRUSS, "speckled": STUD, "gun_dark": 0x39373E}  # fmt: skip
    metal = {"gun": (GUN, 0.5, 0.45), "gun_pale": (PALE, 0.55, 0.3), "gun_metal": (0x5A5760, 0.45, 0.55), "frame_pale": (PALE, 0.6, 0.1), "rod": (ROD, 0.45, 0.2), "tank": (TANK, 0.4, 0.3), "dish": (0x9A959D, 0.5, 0.3),
             "frame": (FRAME, 0.5, 0.45), "gold": (GOLD, 0.55, 0.6), "gold_dark": (0x3A2A10, 0.4, 0.6), "tube": (0x7E7A82, 0.45, 0.5), "pod_rim": (RIM, 0.55, 0.4), "blue": (BLUE, 0.16, 0.35)}  # fmt: skip
    materials = {
        "plate": plate, "hull": plate, "hull_panel": plate, "hull_dark": _paint("hull_dark", COLLAR), **{role: _paint(role, c, False) for role, c in flat.items()},
        **{role: _paint(role, c, False, rough, share) for role, (c, rough, share) in metal.items()},
        "pod": _paint("pod", POD), "pod_deck": _paint("pod_deck", 0x1E1D22, False), "pod_slat": _paint("pod_slat", 0x4A4850, False), "rcs": _paint("rcs", COLLAR, False),
        "stripe": _paint("stripe", COLLAR), "hazard": _paint("hazard", PALE), "hazard_dark": _paint("hazard_dark", STUD), "steel": _paint("steel", COLLAR, False, 0.5, 0.5), "barrel": _paint("barrel", GUN, False, 0.5, 0.5),
        **{role: Material(f"{PREFIX}_{role}", _lin(0x050506), metallic=0.8, roughness=1.0) for role in ("bore", "nozzle", "nozzle_throat", "interior")},
        "lens": _light("lens", LENS, 0.5), "blue_lamp": _light("blue_lamp", BLUE_LIGHT, 9.0), "window": _light("window", PALE, 1.0),
        "canopy_glass": Material(f"{PREFIX}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": _paint("canopy_frame", STUD),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    style = Style(
        name="ea_aegis",
        materials=materials,
        panel_size_m=5.0,
        panel_line_width_m=0.22,
        panel_tint_jitter=0.06,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.03, "smudge": 0.07, "smudge_scale_m": 2.0, "speckle": 0.0, "streak_length_m": 2.5, "clean_edges": 1.0, **MOTTLE,
               "crease_band_m": 0.45, "crease_band_shade": 0.62, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.3, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": tuple(materials[role].name for role in ("collar", "cone", "strut", "hub"))},
    )  # fmt: skip
    return CapitalStyle(style.name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": 0.62, "rough": 0.08}, "coat": dict(COAT)})


def gun_style() -> Style:
    """The turning parts' paint: the hull's as it reads under its near tile, which they go without, and with no edge band."""
    style, mean = ea_aegis().style, SKIN.tile.mean()
    materials = {k: m if m.emissive_strength > 0.0 else dataclasses.replace(m, albedo=tuple(c * mean for c in m.albedo)) for k, m in style.materials.items()}
    return dataclasses.replace(style, materials=materials, extra={**style.extra, "crease_band_m": 0.0})


# --- what is painted on: plates and their joints, the exchangers' cells, the gun's streaks -------------------------------------------
def _hash(*at: np.ndarray | int) -> np.ndarray:
    """A steady number from 0 to 1 for whole numbers ``at``: the same on every machine."""
    out = np.zeros(np.broadcast(*at).shape, dtype=np.uint64)
    with np.errstate(over="ignore"):
        for k, v in enumerate(at):
            out = (out ^ (np.asarray(v, dtype=np.int64).astype(np.uint64) * np.uint64(0x9E3779B97F4A7C15) + np.uint64(k * 7919 + 13))) * np.uint64(0xBF58476D1CE4E5B9)
            out ^= out >> np.uint64(29)
    return (out >> np.uint64(11)).astype(float) / 2.0**53


def _kit(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Points of the authored frame as radius (kit units), bearing (degrees) and height along the gun."""
    x, y = -p[:, 0] / UNIT_M, p[:, 1] / UNIT_M
    return hypot(x, y), np.degrees(np.arctan2(y, x)), MIDDLE_Z - p[:, 2] / UNIT_M


def _line(off: np.ndarray, half: float) -> np.ndarray:
    """How much of a line ``half`` kit units wide to either side covers a point ``off`` it."""
    return np.clip(0.5 + (half - off) * UNIT_M / (2.0 * SOFT_M), 0.0, 1.0)


def _joints(u: np.ndarray, v: np.ndarray, cell: tuple[float, float], half: float, seed: int, wrap: int = 0) -> np.ndarray:
    """The joints of irregular plates on a grid of ``cell``s: each side of a cell has one or none. ``wrap`` cells close round the body."""
    iu, iv = np.floor(u / cell[0]), np.floor(v / cell[1])
    fu, fv = u - iu * cell[0], v - iv * cell[1]
    column = lambda i: np.mod(i, wrap) if wrap else i  # noqa: E731
    out = np.zeros(len(u))
    for off, i in ((fu, iu), (cell[0] - fu, iu + 1)):
        out = np.maximum(out, _line(off, half) * (_hash(column(i), iv, seed) > 0.38))
    for off, j in ((fv, iv), (cell[1] - fv, iv + 1)):
        out = np.maximum(out, _line(off, half) * (_hash(column(iu), j, seed + 5) > 0.45))
    return out


def _round(bearing: np.ndarray, cells: int, cell: float) -> np.ndarray:
    """A bearing as a length round the body that closes after ``cells`` cells."""
    return np.mod(bearing, 360.0) / 360.0 * cells * cell


def body_joints(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    """The body's plates: two grids of joints over each other, the seam round its middle, and none near its ends."""
    _, bearing, z = _kit(p)
    fine = _joints(_round(bearing, 32, 3.4), z, (3.4, 2.6), 0.13, 3, 32)
    broad = _joints(np.mod(_round(bearing, 21, 5.3) + 1.3, 21 * 5.3), z + 0.8, (5.3, 4.4), 0.17, 9, 21)
    return np.maximum(fine, broad)


def _tones(seed: int, share: float) -> object:
    """Whole plates a shade darker."""

    def cover(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
        _, bearing, z = _kit(p)
        return share * _hash(np.mod(np.floor(_round(bearing, 32, 3.4) / 6.8), 16), np.floor(z / 5.2), seed)

    return cover


def waist_joints(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    _, bearing, z = _kit(p)
    return _joints(_round(bearing, 18, 4.2), z, (4.2, 3.1), 0.12, 21, 18) * (z > 9.2)


def gun_streaks(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    """Long soft streaks down the gun."""
    _, bearing, z = _kit(p)
    out = np.zeros(len(p))
    for cells, share in ((90, 0.6), (37, 0.5)):
        at = np.mod(bearing, 360.0) / 360.0 * cells
        i, f = np.floor(at), at - np.floor(at)
        s = f * f * (3.0 - 2.0 * f)
        a, b = (_hash(np.mod(i + k, cells), np.floor(z / 9.0), cells) for k in (0, 1))
        out += share * np.clip(a + (b - a) * s - 0.35, 0.0, 1.0)
    return np.clip(out, 0.0, 0.8)


def _panel_frame(p: np.ndarray, bearing: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    q = np.stack([-p[:, 0], p[:, 1]], axis=1) / UNIT_M
    out = way(bearing)[:2]
    return q @ out - hull.EXCHANGER_OUT, MIDDLE_Z - p[:, 2] / UNIT_M, np.abs(q @ np.array([-out[1], out[0]]))


def _cells(bearing: float) -> object:
    """The thin bright pipes across an exchanger's blue, every so often a header along it."""

    def cover(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
        r, z, off = _panel_frame(p, bearing)
        half = np.interp(r, [17.25, 24.6, 78.75], [7.0, 11.4, 5.3]) - 1.0
        on = (off < 0.36) & (np.abs(z) < half) & (r > 18.3) & (r < 77.75)
        pipes = _line(np.abs(np.mod(r, 1.3) - 0.65), 0.10) * 0.45
        headers = _line(np.abs(np.abs(z) - 0.5 * half), 0.13)
        return np.maximum(pipes, headers) * on

    return cover


def boom_specks(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    """The square plate's pale specks."""
    out, side = way(hull.PLATE_BOOM)[:2], way(hull.PLATE_BOOM + 90.0)[:2]
    q = np.stack([-p[:, 0], p[:, 1]], axis=1) / UNIT_M
    u, v = q @ side, MIDDLE_Z - p[:, 2] / UNIT_M
    a, b = np.floor(u / 0.75), np.floor(v / 0.75)
    return (q @ out > 65.3) * (_hash(a, b, 2) > 0.52) * (0.4 + 0.6 * _hash(a, b, 7))


def markings() -> tuple[tuple[str, Marking], ...]:
    paint = lambda part, color, cover: (part, Marking.paint(part, color, cover, placed=True))  # noqa: E731
    dark, joint = _lifted(0x46424A), _lifted(JOINT)
    return (
        paint("body", dark, _tones(4, 0.85)),
        paint("body", joint, body_joints),
        paint("waist", joint, waist_joints),
        paint("gun", _lifted(0x55515A), gun_streaks),
        paint("booms", _lifted(0xB9B2C8), boom_specks),
        *(paint(f"exchanger_{k + 1}", _lifted(0x34357E), _cells(bearing)) for k, bearing in enumerate(hull.PANELS)),
    )


__all__ = ["BLUE_LIGHT", "COAT", "LENS", "PREFIX", "ea_aegis", "gun_style", "markings"]

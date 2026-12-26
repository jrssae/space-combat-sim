"""How the mining transport is worn: it closes on asteroids and crushes them, so every scuff has a reason and a place.

* **where rock rubs:** the paint is gone from the lips of the doors in ragged bites down to bare steel, with a rim of dark primer round
  each; gouges run out from the lips over both halves; the hold's wall and rims are scraped bright, and so are the gears where they mesh;
* **where the ship works:** the warning stripes and the orange ring are partly worn through, the saucer's leading edge is pitted by grit,
  the rods are polished along the way they slide, the docking collars' ring is scuffed;
* **where dirt settles:** pale rock dust on what faces up or aft and thickest beside the doors, dark streaks running aft from the parting,
  the sunken bands and the clamps, soot at the engines' mouths, grease round the gears' axles;
* **where it was mended:** a few plates replaced in fresh paint, primer or plain steel.

Nothing here changes the shape. Each :class:`Layer` paints a color before the hull's own patches and scratches run over it and gives
the same place its finish: bare steel catches the light, dust and soot take it away. Frame and numbers as ``ea_mining_transport.py``'s.
"""

from __future__ import annotations

import math
import zlib
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.color import capture_albedo
from ..core.markings import Marking
from ..core.plating import value_noise
from ..core.portable_math import hypot
from . import ea_mining_transport as ship
from . import ea_mining_transport_hull as hull

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]


@dataclass(frozen=True)
class Wear:
    """How hard the ship was used."""

    lip_m: float  # how far the bare steel reaches in from the doors' edge, on the whole
    rubbed: float  # how much of the stripes and the ring is worn through (0..1)
    gouges: int  # how many runs of scratches on each half
    dust: float  # how thick the rock dust lies (0..1)
    streaks: float  # how dark the streaks are (0..1)
    steel: float  # how much of the hold and the gears is scraped bright (0..1)
    pitted: float  # how much of the saucer's leading edge is pitted (0..1)
    plates: int  # how many plates were replaced on each half


MEDIUM = Wear(lip_m=1.1, rubbed=0.34, gouges=80, dust=0.65, streaks=0.55, steel=0.4, pitted=0.35, plates=7)
HEAVY = Wear(lip_m=2.2, rubbed=0.5, gouges=150, dust=0.85, streaks=0.72, steel=0.55, pitted=0.55, plates=12)
STRENGTHS = {"medium": MEDIUM, "heavy": HEAVY}

STEEL, PRIMER, DUST, GRIME, SOOT, GREASE = 0xC9C9C6, 0x6A6157, 0x8D8475, 0x453F37, 0x1D1B19, 0x332D26
KNOCKED = 0x9C9B97  # the steel that shows through the machinery's dark paint
MENDED = (0xAEAFAB, 0x9A9286, 0x9DA0A2)  # a replaced plate's paint: fresh gray, primer, plain steel
STEEL_METAL, STEEL_ROUGH = 0.4, -0.38  # what bare steel adds to the paint's metal and roughness
DUST_ROUGH = 0.12
SOFT_M = 0.5  # an edge fades over two texels, and no noise is finer than that: finer, it would come out as steps


def _step(x: np.ndarray, low: float, high: float) -> np.ndarray:
    """0 below ``low``, 1 above ``high``, smooth between."""
    t = np.clip((x - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _rough_noise(p: np.ndarray, size_m: float, seed: int) -> np.ndarray:
    """Noise with ragged edges, 0..1 about a half: blotches ``size_m`` across, broken up at two finer sizes."""
    return 0.5 * value_noise(p, size_m, seed) + 0.3 * value_noise(p, 0.46 * size_m, seed + 1) + 0.2 * value_noise(p, 0.21 * size_m, seed + 2)


def _rand(count: int, seed: int) -> np.ndarray:
    """``count`` rows of eight even numbers, 0..1, the same on every machine."""
    return np.random.Generator(np.random.PCG64(seed)).random((count, 8))


def _along(p: np.ndarray, across_m: float, along_m: float) -> np.ndarray:
    """Points drawn out so that noise a meter across becomes streaks ``along_m`` long down the ship and ``across_m`` wide round it: on
    the sphere each streak follows a meridian."""
    r = np.maximum(hypot(p[:, 0], p[:, 1]), 1e-6)
    k = ship.SPHERE_R / (r * across_m)
    return np.column_stack([p[:, 0] * k, p[:, 1] * k, p[:, 2] / along_m])


# --- the sphere ----------------------------------------------------------------------------------------------------------------------
def _on_skin(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Which of a half's points lie on its outside: not in the hold, nor on the rim the halves meet at."""
    outward = p[:, 0] * n[:, 0] + p[:, 1] * n[:, 1] + (p[:, 2] - ship.SPHERE_Z) * n[:, 2]
    return (outward > 0.0) & (np.abs(p[:, 2] - ship.PART_Z) > ship.SEAM_M + 0.01)


def _from_door(p: np.ndarray) -> np.ndarray:
    return np.abs(p[:, 2] - ship.PART_Z)


def _bites(p: np.ndarray, wear: Wear, more: float) -> np.ndarray:
    """How far inside the paint's ragged edge along the doors a point is (m): long bites here and there, a thin line of steel between."""
    long = _step(value_noise(p, 17.0, 401), 0.45, 0.8)
    reach = wear.lip_m * more * (0.25 + 2.6 * long) * (0.35 + 1.3 * _rough_noise(p, 3.4, 403))
    return reach - _from_door(p)


def _gouges(p: np.ndarray, wear: Wear, aft: bool, wide: float) -> np.ndarray:
    """Scratches where rock was dragged over the skin: a long stroke away from them, often with a shorter one or two beside it, most near the doors."""
    out = np.zeros(len(p))
    r = hypot(p[:, 0], p[:, 1])
    door = _from_door(p)
    angle = np.arctan2(p[:, 1], p[:, 0])
    ragged = 0.35 + 1.3 * value_noise(p, 1.3, 431)
    for turn, away, lean, long, thick, strokes, gap, bend in _rand(wear.gouges, 877 + aft):
        middle = 2.0 + 70.0 * away ** 3
        half = 2.0 + 13.0 * long * long
        near = np.abs(door - middle) < half + 3.0
        side = np.mod(angle[near] - 2.0 * math.pi * turn + math.pi, 2.0 * math.pi) - math.pi
        u, v = side * r[near], door[near] - middle
        a = 1.2 * (2.0 * lean - 1.0) ** 3 + 0.25 * (bend - 0.5)
        along, across = v * math.cos(a) + u * math.sin(a), u * math.cos(a) - v * math.sin(a)
        across = across + (bend - 0.5) * 0.014 * along * along
        for k, (share, shift) in enumerate(((1.0, 0.0), (0.55, 1.0 + 2.2 * gap), (0.3, -1.4 - gap))[: 1 + int(3.0 * strokes * strokes)]):
            at = along - (0.5 - lean) * half * k
            taper = np.clip(1.0 - np.abs(at) / (half * share), 0.0, 1.0)
            width = (0.12 + 0.3 * thick * thick) * wide * np.sqrt(taper) * ragged[near]
            out[near] = np.maximum(out[near], np.clip((width - np.abs(across - shift)) / SOFT_M + 0.5, 0.0, 1.0) * (taper > 0.0))
    return out


def _worn_through(p: np.ndarray, share: float, seed: int) -> np.ndarray:
    """Where a coat of paint is rubbed away: blotches with ragged edges, drawn out along the ship."""
    field = 0.6 * _rough_noise(p, 9.0, seed) + 0.4 * value_noise(_along(p, 2.1, 13.0), 1.0, seed + 5)
    middle = 0.5 + 0.34 * (0.5 - share)
    return _step(field, middle - 0.035, middle + 0.035)


def shell_steel(wear: Wear, aft: bool) -> Cover:
    """The skin's bare steel: along the lips, in the gouges, and the rim the halves meet at."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        skin = _on_skin(p, n)
        out = np.zeros(len(p))
        q = p[skin]
        out[skin] = np.maximum(_step(_bites(q, wear, 1.0), 0.0, SOFT_M), 0.85 * _gouges(q, wear, aft, 0.9))
        rest = ~skin
        out[rest] = _hold_steel(p[rest], n[rest], wear)
        return out

    return cover


def shell_primer(wear: Wear, aft: bool) -> Cover:
    """The dark primer that shows round the bare steel, where the top coat is broken."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        skin = _on_skin(p, n)
        out = np.zeros(len(p))
        q = p[skin]
        out[skin] = 0.85 * np.maximum(_step(_bites(q, wear, 1.22), -0.2, 0.5), 0.8 * _gouges(q, wear, aft, 1.6))
        return out

    return cover


def _hold_steel(p: np.ndarray, n: np.ndarray, wear: Wear) -> np.ndarray:
    """The hold's scraped wall and rims: long scuffs running in from the doors, most of them near the mouth, and blotches on its flat ends."""
    deep = _from_door(p)
    flat = np.abs(n[:, 2]) > 0.8
    long = np.where(flat, _rough_noise(p * np.array([1.0, 0.45, 1.0]), 7.0, 449), _rough_noise(_along(p, 5.0, 26.0), 1.0, 443))
    scuffs = 0.55 * long + 0.45 * _rough_noise(p, 13.0, 447)
    middle = 0.5 + 0.3 * (0.5 - wear.steel) + 0.0011 * np.minimum(deep, 90.0)
    wall = 0.85 * _step(scuffs, middle - 0.05, middle + 0.07)
    # The flat rims the halves meet at are ground almost clean, dull only in soft patches.
    rim = (0.45 + 0.5 * wear.steel) * (0.55 + 0.45 * _step(long, 0.34, 0.62))
    return np.where(flat & (deep < 6.0), rim, wall)


def _hold_grime(p: np.ndarray, n: np.ndarray, wear: Wear) -> np.ndarray:
    """Rock flour and grease in the hold's far ends and between the scuffs."""
    deep = np.clip(_from_door(p) / 120.0, 0.0, 1.0)
    return wear.dust * np.clip(0.25 + 0.6 * deep, 0.0, 1.0) * _step(_rough_noise(p, 24.0, 461), 0.36, 0.62)


def rubbed(wear: Wear) -> Cover:
    """The warning stripes and the ring, partly worn through to the hull's own coat."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        skin = _on_skin(p, n)
        ring = skin & (p[:, 2] > ship.RING_Z[0] - 0.3) & (p[:, 2] < ship.RING_Z[1] + 0.3)
        stripes = skin & (_from_door(p) < ship.STRIPES_M + ship.SEAM_M + 0.1)
        out[ring] = 0.9 * _worn_through(p[ring], 0.72 * wear.rubbed, 503)
        out[stripes] = 0.88 * _worn_through(p[stripes], wear.rubbed, 521)
        return out

    return cover


def _settles(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How well dust lies on a face, 0..1: on what looks up, and on what looks aft, out of the way of the grit the ship flies through."""
    return np.clip(_step(n[:, 1], 0.1, 0.95) + 0.6 * _step(n[:, 2], 0.15, 0.85), 0.0, 1.0)


def shell_dust(wear: Wear) -> Cover:
    """Rock dust: blown out of the doors as fans over both halves, and lying on the upper and aft sides."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        skin = _on_skin(p, n)
        q, door = p[skin], _from_door(p[skin])
        fans = _step(value_noise(_along(q, 11.0, 900.0), 1.0, 541), 0.4, 0.85) * np.exp(-door / 34.0)
        cloud = _step(_rough_noise(q * np.array([1.0, 1.0, 0.55]), 34.0, 547), 0.36, 0.66)
        out[skin] = wear.dust * np.clip(0.95 * _settles(q, n[skin]) * (0.2 + 0.8 * cloud) + 0.8 * fans * (0.4 + 0.6 * cloud), 0.0, 1.0)
        out[~skin] = _hold_grime(p[~skin], n[~skin], wear)
        return out

    return cover


def _run(p: np.ndarray, from_z: float, long_m: float, seed: int, across_m: float = 1.7) -> np.ndarray:
    """Streaks that start at ``from_z`` and run aft, each fading over a length of its own."""
    past = p[:, 2] - from_z
    out = np.zeros(len(p))
    on = (past > 0.0) & (past < 3.5 * long_m)
    q = p[on]
    line = _along(q, across_m, 1.0e4)
    reach = long_m * (0.15 + 1.1 * value_noise(line, 3.1, seed + 7))
    strong = _step(0.6 * value_noise(line, 1.0, seed) + 0.4 * value_noise(line, 4.0, seed + 3), 0.44, 0.74)
    out[on] = strong * np.exp(-past[on] / reach) * _step(past[on], 0.0, 0.8)
    return out


def shell_streaks(wear: Wear, aft: bool) -> Cover:
    """Dark streaks running aft from the parting and from the sunken bands."""
    starts = ((ship.PART_Z + ship.SEAM_M, 26.0), (ship.mirrored(ship.GROOVE[0][0]), 13.0)) if aft else ((ship.RING_Z[0] - 5.0, 9.0), (ship.GROOVE[-1][0], 24.0))

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        skin = _on_skin(p, n)
        for k, (z, long) in enumerate(starts):
            out[skin] = np.maximum(out[skin], _run(p[skin], z, long, 601 + 17 * k))
        return wear.streaks * out

    return cover


def _plate_list(wear: Wear, aft: bool) -> list[tuple[float, float, float, float, float, int]]:
    """The replaced plates of a half, most of them two that adjoin: (bearing, how far round from it, how far off the doors, half its width
    round, half its length, its paint)."""
    out = []
    for k, (turn, away, wide, long, paint, pair, part, step) in enumerate(_rand(wear.plates, 929 + aft)):
        bearing, door = 2.0 * math.pi * (k + 0.2 + 0.6 * turn) / wear.plates, 20.0 + 44.0 * away
        w, h, own = 3.0 + 8.0 * wide * wide, 2.5 + 4.0 * long, int(len(MENDED) * paint)
        out.append((bearing, 0.0, door, w, h, own))
        if pair < 0.7:
            w2, h2 = 1.8 + 3.5 * part, h * (0.45 + 0.5 * step)
            out.append((bearing, w + w2, door + (h - h2) * (1.0 if step > 0.5 else -1.0), w2, h2, (own + 1) % len(MENDED)))
    return out


def mended(wear: Wear, aft: bool, paint: int | None) -> Cover:
    """The replaced plates in one paint, or with None the welds round all of them."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        skin = _on_skin(p, n)
        q, door = p[skin], _from_door(p[skin])
        r, angle = hypot(q[:, 0], q[:, 1]), np.arctan2(q[:, 1], q[:, 0])
        got = np.zeros(len(q))
        for bearing, round_m, away, wide, long, own in _plate_list(wear, aft):
            side = (np.mod(angle - bearing + math.pi, 2.0 * math.pi) - math.pi) * r - round_m
            inside = np.minimum(wide - np.abs(side), long - np.abs(door - away))
            if paint is None:
                got = np.maximum(got, 0.3 * np.clip((0.2 - np.abs(inside)) / SOFT_M + 0.5, 0.0, 1.0))
            elif paint == own:
                got = np.maximum(got, 0.6 * np.clip(inside / SOFT_M + 0.5, 0.0, 1.0))
        out[skin] = got
        return out

    return cover


# --- the bow, the face and the engines ----------------------------------------------------------------------------------------------
def pits(wear: Wear) -> Cover:
    """The saucer's leading edge and the block behind it, pitted to steel by the grit the ship flies through."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        facing = _step(-n[:, 2], 0.05, 0.8)
        field = 0.6 * value_noise(p, 1.1, 641) + 0.2 * value_noise(p, 2.6, 643) + 0.2 * value_noise(p, 11.0, 647)
        middle = 0.75 - 0.24 * wear.pitted * facing
        return 0.7 * facing * _step(field, middle - 0.06, middle + 0.06)

    return cover


def lying(wear: Wear, share: float) -> Cover:
    """Dust on what faces up or aft."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        return share * wear.dust * _settles(p, n) * (0.25 + 0.75 * _step(_rough_noise(p, 15.0, 653), 0.34, 0.64))

    return cover


def smears(wear: Wear, share: float) -> Cover:
    """Dark smears running aft along the hull."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = p / np.array([1.5, 1.5, 26.0])
        field = 0.6 * value_noise(q, 1.0, 661) + 0.4 * _rough_noise(p, 12.0, 667)
        return share * wear.streaks * _step(field, 0.5, 0.72) * (np.abs(n[:, 2]) < 0.75)

    return cover


def soot(wear: Wear) -> Cover:
    """Soot round an engine's mouth, running forward in tongues."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        ahead = np.maximum(hull.ENGINE_MOUTH_Z + 8.0 - p[:, 2], 0.0)
        tongue = 9.0 + 34.0 * value_noise(p / np.array([1.0, 1.0, 14.0]), 3.4, 673)
        return (0.35 + 0.5 * wear.streaks) * np.exp(-ahead / tongue)

    return cover


def scuffed(wear: Wear, size_m: float, share: float, seed: int) -> Cover:
    """Steel showing where a part is knocked about: small ragged chips, gathered in a few places and none between them."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        hit = _step(value_noise(p, 21.0, seed + 11), 0.56, 0.86)
        middle = 0.74 - share * (0.24 + 0.28 * wear.rubbed) * hit
        field = 0.65 * value_noise(p, size_m, seed) + 0.35 * value_noise(p, 0.5 * size_m, seed + 1)
        return 0.8 * _step(field, middle - 0.06, middle + 0.06)

    return cover


def outside_bores(cover: Cover) -> Cover:
    """``cover`` on an engine but down its bore, which stays black."""
    def outside(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        up = np.where(p[:, 1] > 0.0, hull.ENGINE_Y["top"], hull.ENGINE_Y["low"])
        off = hypot((np.abs(p[:, 0]) - hull.ENGINE_X) / hull.ENGINE_BORE[0], (p[:, 1] - up) / hull.ENGINE_BORE[1])
        return cover(p, n) * ((off > 1.13) | (p[:, 2] < hull.ENGINE_FLOOR_Z - 2.0))

    return outside


# --- what moves in the hold ----------------------------------------------------------------------------------------------------------
PITCH_R = {"gear_sun": 28.5, "gear_ring": 142.0, "gear_1": 57.0, "gear_2": 57.0, "gear_3": 57.0}  # where each gear's teeth meet its neighbors'


def _gear_axis(name: str) -> tuple[float, float]:
    return ship.planets()[int(name[-1]) - 1] if name[-1].isdigit() else (0.0, 0.0)


def _from_teeth(p: np.ndarray, name: str) -> np.ndarray:
    """How far each point is from the circle its gear meshes on (m)."""
    axis = _gear_axis(name)
    return np.abs(hypot(p[:, 0] - axis[0], p[:, 1] - axis[1]) - PITCH_R[name])


def gear_steel(name: str, wear: Wear) -> Cover:
    """A gear bright where it meshes: the flanks of its teeth, and a band on its faces beside them that fades toward the hub."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        off = _from_teeth(p, name)
        face = np.abs(n[:, 2]) > 0.9
        dull = 0.75 + 0.25 * _step(value_noise(p, 16.0, 683), 0.3, 0.7)
        return (0.3 + wear.steel) * dull * np.where(face, 0.65 * _step(10.0 - off, 0.0, 9.0), _step(11.0 - off, 0.0, 4.0))

    return cover


def gear_grease(name: str, wear: Wear) -> Cover:
    """Grease and rock flour on a gear's faces, thickest round the hub and thin at the teeth."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        cloud = 0.6 + 0.4 * _step(value_noise(p, 26.0, 691), 0.25, 0.75)
        return 0.85 * wear.streaks * (0.15 + 0.85 * _step(_from_teeth(p, name), 4.0, 26.0)) * cloud

    return cover


def rod_grease(wear: Wear) -> Cover:
    """The rods: long dull smears between the polished lines the halves leave as they slide."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = p / np.array([1.3, 1.3, 30.0])
        return 0.9 * wear.streaks * _step(0.7 * value_noise(q, 1.0, 701) + 0.3 * value_noise(p, 9.0, 703), 0.42, 0.62)

    return cover


# --- all of it, by module -----------------------------------------------------------------------------------------------------------
class Once:
    """A cover that remembers its last answer: a hull asks for the same points for the paint and the finish of each of its texture sets."""

    def __init__(self, cover: Cover) -> None:
        self.cover, self.key, self.answer = cover, None, None

    def __call__(self, p: np.ndarray, n: np.ndarray) -> np.ndarray:
        key = (len(p), zlib.crc32(np.ascontiguousarray(p)), zlib.crc32(np.ascontiguousarray(n)))
        if key != self.key:
            self.key, self.answer = key, self.cover(p, n).astype(np.float32)
        return self.answer


@dataclass(frozen=True)
class Layer:
    """A coat over a module: its color (sRGB), where it lies, and what it adds to the roughness and the metal under it."""

    color: int
    cover: Cover
    rough: float = 0.0
    metal: float = 0.0

    def markings(self, module: str, lift: float) -> list[tuple[str, Marking]]:
        paint = tuple(min(1.0, lift * float(c)) for c in capture_albedo(self.color))
        cover = Once(self.cover)
        out = [(module, Marking.paint(module, paint, cover, placed=True))]
        if self.rough or self.metal:
            out.append((module, Marking.finish(module, self.rough, cover, self.metal, placed=True)))
        return out


def _steel(cover: Cover, color: int = STEEL) -> Layer:
    return Layer(color, cover, STEEL_ROUGH, STEEL_METAL)


def _shell(wear: Wear, aft: bool, under: int) -> list[Layer]:
    return [Layer(under, rubbed(wear)), *(Layer(color, mended(wear, aft, k)) for k, color in enumerate(MENDED)), Layer(GRIME, mended(wear, aft, None)),
            Layer(GRIME, shell_streaks(wear, aft)), Layer(DUST, shell_dust(wear), DUST_ROUGH), Layer(PRIMER, shell_primer(wear, aft)), _steel(shell_steel(wear, aft))]


def layers(wear: Wear, under: int) -> dict[str, list[Layer]]:
    """What each module wears, the lowest coat first; ``under`` is the hull's own paint (sRGB), which shows where the stripes are worn through."""
    engine = [Layer(color, outside_bores(cover), *finish) for color, cover, *finish in (
        (GRIME, smears(wear, 1.0)), (DUST, lying(wear, 0.45), DUST_ROUGH), (SOOT, soot(wear), DUST_ROUGH), (KNOCKED, scuffed(wear, 2.8, 0.6, 719), STEEL_ROUGH, STEEL_METAL))]
    works = [Layer(GRIME, smears(wear, 1.0)), Layer(DUST, lying(wear, 0.85), DUST_ROUGH), _steel(scuffed(wear, 2.6, 0.75, 727), KNOCKED)]
    out = {
        "fore_shell": _shell(wear, False, under),
        "aft_shell": _shell(wear, True, under),
        "saucer": [Layer(GRIME, smears(wear, 0.7)), Layer(DUST, lying(wear, 0.6), DUST_ROUGH), _steel(pits(wear))],
        "spine": works,
        "collar": [Layer(DUST, lying(wear, 0.7), DUST_ROUGH), _steel(scuffed(wear, 2.0, 0.6, 733), KNOCKED)],
        "face": [Layer(DUST, lying(wear, 0.7), DUST_ROUGH), _steel(scuffed(wear, 1.8, 0.4, 739), KNOCKED)],
        "engine_frame": works,
        "clamps_fore": [_steel(scuffed(wear, 2.4, 1.3, 743))],
        "clamps_aft": [_steel(scuffed(wear, 2.4, 1.3, 743))],
        "pins": [Layer(GREASE, rod_grease(wear), 0.3, -0.35)],
        "axles": [Layer(GREASE, rod_grease(wear), 0.3, -0.35)],
        **{name: engine for name in ("engine_low_l", "engine_low_r", "engine_top_l", "engine_top_r")},
        **{name: [Layer(GREASE, gear_grease(name, wear), 0.1), _steel(gear_steel(name, wear))] for name in PITCH_R},
    }
    return out


def markings(wear: Wear, under: int, lift: float) -> tuple[tuple[str, Marking], ...]:
    """The wear as the capital framework bakes it, by module; ``lift`` brightens every color by what the skin's near tile takes away."""
    return tuple(mark for module, coats in layers(wear, under).items() for coat in coats for mark in coat.markings(module, lift))


__all__ = ["HEAVY", "MEDIUM", "STRENGTHS", "Layer", "Wear", "layers", "markings"]

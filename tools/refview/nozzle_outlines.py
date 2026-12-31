"""Every ship's plumes against the nozzles on its model, seen from astern: how many there are, where, how big and what shape.

``python3 -m tools.refview.nozzle_outlines [asset ...]`` prints a table. A nozzle is what the model shows from astern in its throat's
material (its nozzle's metal where no throat faces astern), in pieces that touch; a plume is the outline the game draws at its opening
(``src/ship/thruster_visuals.gd``, ``mouth_plumes.gd``, ``capital_plumes.gd``). Only ships that draw main plumes are compared."""

from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from tools.procgen.core.obj import read_obj
from tools.procgen.parts.mouths import outline

from .raster import rasterize

ROOT = Path(__file__).resolve().parents[2]
BUILT = ROOT / "assets" / "generated"
SPECS = ROOT / "assets" / "ships"
REFERENCE_NOZZLE_M, REFERENCE_PLUME_M = 0.43, 0.4  # ThrusterVisuals: the Starfury's nozzle and its plume, whose size a smaller nozzle's keeps
PX = 480  # pixels across the nozzles of one ship's widest view
THROAT = re.compile("throat|drive_core")
METAL = re.compile("nozzle|bell|engine_dome")
VANES = re.compile("vane$")  # the slats across an opening: the nozzle is seen through them
JOIN_SHARE = 0.04  # two pieces of one throat may stand this far apart, in plume radii (a bar or a rib across it)
DEEP = 12.0  # light further ahead of the foremost plume than this, in the biggest plume's radii, is no nozzle's
SMALL_SHARE = 0.15  # a piece smaller than this against the ship's smallest plume is no nozzle


@dataclass(frozen=True)
class Plume:
    """One plume at its opening: ``outline`` its polygon in the ship's (x, y), ``z`` where it starts."""

    name: str
    outline: np.ndarray
    z: float

    def middle(self) -> np.ndarray:
        return 0.5 * (self.outline.min(axis=0) + self.outline.max(axis=0))

    def reach(self) -> float:
        return float(np.sqrt(area(self.outline) / np.pi))


@dataclass
class Match:
    """A plume, and the nozzles under it: ``shape`` how alike the outlines are at one size (1: the same), ``size`` the plume's width over the
    nozzle's, ``off`` how far its middle is from the nozzle's in nozzle radii."""

    plume: Plume
    nozzles: int = 0
    shape: float = 0.0
    size: float = 0.0
    off: float = 0.0


@dataclass
class Report:
    asset: str
    matches: list[Match] = field(default_factory=list)
    bare: list[tuple[float, float]] = field(default_factory=list)  # nozzles no plume leaves


def area(polygon: np.ndarray) -> float:
    x, y = polygon[:, 0], polygon[:, 1]
    return 0.5 * abs(float(np.sum(x * np.roll(y, -1) - y * np.roll(x, -1))))


def _oval(at: list[float], half: tuple[float, float], up: list[float] = (0.0, 1.0, 0.0), square: bool = False) -> np.ndarray:
    entry = {"position": at, "half_m": half, "up": up}
    return outline({**entry, "corner_m": 1e-3} if square else entry)


def specs() -> dict[str, tuple[float, bool]]:
    """Per asset: its plumes' scale and whether it draws any."""
    out = {}
    for path in sorted(SPECS.glob("*.tres")):
        text = path.read_text(encoding="utf-8")
        asset = re.search(r'^asset_id = &?"([^"]+)"', text, re.MULTILINE)
        scale = re.search(r"^main_plume_scale = ([\d.]+)", text, re.MULTILINE)
        if asset:
            out[asset[1]] = float(scale[1]) if scale else 1.0, "\nmain_plumes = false" not in text and "\ndark_drive = true" not in text
    return out


def plumes_of(hardpoints: dict, scale: float = 1.0) -> list[Plume]:
    """The main plumes the game draws for a hardpoints document."""
    share = scale * REFERENCE_PLUME_M / REFERENCE_NOZZLE_M
    out = []
    for engine in hardpoints.get("engines", []):
        r = engine["radius_m"]
        throat = engine.get("throat", {})
        out.append(Plume(engine["name"], _oval(engine["position"], tuple(throat.get("half_m", (r, r))), engine.get("mouth_up", (0.0, 1.0, 0.0)), throat.get("square", False)), engine["position"][2]))
    mouths = hardpoints.get("mouths", [])
    fed = {nozzle for mouth in mouths for nozzle in mouth["of"]}
    for pod in [] if out else hardpoints.get("pods", []):
        if f"{pod['name']}_main" not in fed:
            r = REFERENCE_PLUME_M * scale * max(pod["main"].get("radius", 0.0) / REFERENCE_NOZZLE_M, 1.0)
            out.append(Plume(pod["name"], _oval(pod["main"]["position"], (r, r)), pod["main"]["position"][2]))
    return out + [Plume(m["name"], outline({**m, "half_m": [share * h for h in m["half_m"]], **({"corner_m": share * m["corner_m"]} if "corner_m" in m else {})}), m["position"][2]) for m in mouths]


def _filled(polygon: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    """Which points (x, y) lie inside a polygon."""
    inside = np.zeros(np.broadcast(x, y).shape, dtype=bool)
    for (xa, ya), (xb, yb) in zip(polygon, np.roll(polygon, -1, axis=0), strict=True):
        if ya != yb:
            inside ^= ((ya > y) != (yb > y)) & (x < (xb - xa) * (y - ya) / (yb - ya) + xa)
    return inside


def _grown(mask: np.ndarray, by: int) -> np.ndarray:
    out = mask.copy()
    for _ in range(by):
        out[1:] |= out[:-1].copy()
        out[:-1] |= out[1:].copy()
        out[:, 1:] |= out[:, :-1].copy()
        out[:, :-1] |= out[:, 1:].copy()
    return out


def _pieces(mask: np.ndarray) -> list[np.ndarray]:
    """The pieces of a mask that touch, as masks, biggest first."""
    label = np.where(mask, np.arange(1, mask.size + 1).reshape(mask.shape), 0)
    while True:
        last = label.copy()
        for axis in (0, 1):  # the biggest label runs along each unbroken row and column
            for flip in (1, -1):
                run = np.moveaxis(label, axis, 0)[::flip]
                for i in range(1, len(run)):
                    run[i] = np.where(run[i] > 0, np.maximum(run[i], run[i - 1]), 0)
        if (label == last).all():
            break
    names, counts = np.unique(label[label > 0], return_counts=True)
    return [label == name for name in names[np.argsort(-counts)]]


def hull(points: np.ndarray) -> np.ndarray:
    """The convex outline of points in the plane (monotone chain)."""
    rows = np.unique(points, axis=0)
    sides = []
    for run in (rows, rows[::-1]):
        side: list[np.ndarray] = []
        for p in run:
            while len(side) > 1 and (side[-1][0] - side[-2][0]) * (p[1] - side[-2][1]) - (side[-1][1] - side[-2][1]) * (p[0] - side[-2][0]) <= 0.0:
                side.pop()
            side.append(p)
        sides += side[:-1]
    return np.array(sides)


def _whole(piece: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    """A nozzle's piece with what stands in front of it filled in: its convex outline."""
    ys, xs = np.nonzero(piece)
    return _filled(hull(np.column_stack([x[0, xs], y[ys, 0]])), x, y) | piece if len(xs) > 2 else piece


def shape_match(mask: np.ndarray, x: np.ndarray, y: np.ndarray, polygon: np.ndarray) -> float:
    """Overlap over union of a mask and a polygon laid on its middle at its area."""
    ys, xs = np.nonzero(mask)
    cell = float(abs(x[0, 1] - x[0, 0]))
    centre = np.array([0.5 * (x[0, xs.min()] + x[0, xs.max()]), 0.5 * (y[ys.min(), 0] + y[ys.max(), 0])])
    middle = 0.5 * (polygon.min(axis=0) + polygon.max(axis=0))
    laid = _filled(centre + (polygon - middle) * np.sqrt(mask.sum() * cell * cell / area(polygon)), x, y)
    return float((laid & mask).sum() / max((laid | mask).sum(), 1))


def _faces(folder: Path) -> tuple[np.ndarray, np.ndarray]:
    obj = read_obj(folder / f"{folder.name}.obj")
    return obj.vertices[obj.faces], np.asarray(obj.face_materials, dtype=object)


def _facing_aft(tris: np.ndarray) -> np.ndarray:
    """The faces seen from astern, a bell's steep wall too."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return normal[:, 2] > 0.05 * np.linalg.norm(normal, axis=1)


def compare(asset: str, root: Path = BUILT, scale: float = 1.0) -> Report:
    """Every nozzle ``asset``'s model shows from astern against its plumes."""
    folder = root / asset
    plumes = plumes_of(json.loads((folder / "hardpoints.json").read_text(encoding="utf-8")), scale)
    tris, names = _faces(folder)
    solid = np.array([not VANES.search(n) for n in names])
    tris, names = tris[solid], names[solid]
    corners = np.concatenate([p.outline for p in plumes])
    biggest = max(p.reach() for p in plumes)
    throat = np.array([bool(THROAT.search(n)) for n in names])
    lit = throat if (throat & _facing_aft(tris)).any() else np.array([bool(METAL.search(n)) for n in names])
    lit &= tris[:, :, 2].min(axis=1) > min(p.z for p in plumes) - DEEP * biggest
    reach = np.concatenate([corners, tris[lit][:, :, :2].reshape(-1, 2)])
    lo, hi = reach.min(axis=0) - 0.5 * biggest, reach.max(axis=0) + 0.5 * biggest
    cell = max(float((hi - lo).max()) / (4 * PX), biggest / 60.0)
    width, height = (int(n) for n in np.ceil((hi - lo) / cell))
    seen = (tris[:, :, 0].max(axis=1) > lo[0]) & (tris[:, :, 0].min(axis=1) < hi[0]) & (tris[:, :, 1].max(axis=1) > lo[1]) & (tris[:, :, 1].min(axis=1) < hi[1])
    screen = np.stack([(tris[seen][:, :, 0] - lo[0]) / cell, (hi[1] - tris[seen][:, :, 1]) / cell, -tris[seen][:, :, 2]], axis=-1)
    _, index = rasterize(screen, width, height)
    mask = np.where(index >= 0, lit[seen][index], False)
    x, y = lo[0] + (np.arange(width) + 0.5)[None, :] * cell, hi[1] - (np.arange(height) + 0.5)[:, None] * cell
    grow = max(int(JOIN_SHARE * min(p.reach() for p in plumes) / cell), 1)
    pieces = [p for p in (piece & mask for piece in _pieces(_grown(mask, grow))) if p.any()]
    floor = SMALL_SHARE * np.pi * (min(p.reach() for p in plumes) / cell) ** 2
    pieces = [p for p in pieces if p.sum() > floor]
    laid = [_filled(p.outline, x, y) for p in plumes]
    report = Report(asset)
    for plume, on in zip(plumes, laid, strict=True):
        match = Match(plume)
        under = [p for p in pieces if (p & on).sum() > 0.2 * min(p.sum(), on.sum())]
        if under:
            piece = _whole(under[0], x, y)
            match.nozzles = 1 + sum(1 for p in under[1:] if (p & piece).sum() < 0.5 * p.sum())  # a core in a ring's middle is the ring's
            ys, xs = np.nonzero(piece)
            ends = np.array([[x[0, xs.min()], y[ys.max(), 0]], [x[0, xs.max()], y[ys.min(), 0]]])
            match.shape = shape_match(piece, x, y, plume.outline)
            match.size = float(np.ptp(plume.outline[:, 0]) / max(np.ptp(ends[:, 0]) + cell, cell))
            match.off = float(np.linalg.norm(ends.mean(axis=0) - plume.middle()) / (np.sqrt(piece.sum() / np.pi) * cell))
        report.matches.append(match)
    for piece in pieces:
        if not any((piece & on).sum() > 0.2 * min(piece.sum(), on.sum()) for on in laid):
            ys, xs = np.nonzero(piece)
            report.bare.append((round(float(x[0, xs].mean()), 2), round(float(y[ys, 0].mean()), 2)))
    return report


def ships(root: Path = BUILT) -> dict[str, float]:
    """The assets built under ``root`` that draw main plumes and their scale."""
    return {a: scale for a, (scale, draws) in specs().items() if draws and (root / a / f"{a}.obj").is_file() and (root / a / "hardpoints.json").is_file()
            and plumes_of(json.loads((root / a / "hardpoints.json").read_text(encoding="utf-8")))}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("assets", nargs="*")
    args = parser.parse_args(argv)
    for asset, scale in ships().items():
        if args.assets and asset not in args.assets:
            continue
        report = compare(asset, scale=scale)
        print(f"{asset}: {len(report.matches)} plumes" + (f", no plume at {report.bare}" if report.bare else ""))
        for m in report.matches:
            print(f"  {m.plume.name:18s} nozzles {m.nozzles}  shape {m.shape:.2f}  width {m.size:.2f}  off {m.off:.2f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

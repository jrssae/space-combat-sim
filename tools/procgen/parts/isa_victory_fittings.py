"""The lining of the Victory's hangar (``isa_victory_hall``) as a model of its own beside the hull's, for craft pass it at a few meters and the
hull's maps have a texel of over a meter.

Few of the lamps are lights of the game: only two at once can be. The rest glow, and the light they throw on the floor, the walls and the
frames is painted on: :func:`light_at` adds up every lamp's share at each point. Nothing stands in a lamp's way there, but a lamp lights only
its own part of the hangar (:data:`REACH_M`).

What the game needs goes into the bay's ``fittings`` in ``hardpoints.json``: ``mesh``, the maps, and ``parts``, a file each for the hall, the
outer section and the lane ahead of it, with whether the sun is kept off it.
"""

from __future__ import annotations

import dataclasses
import json
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

import numpy as np

from ..core import civilian as cv
from ..core.capital import HARDPOINTS_NAME
from ..core.chunks import ChunkCut, chunk_mesh_name
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..core.textures import Marking
from ..styles.centauri import _lin
from ..styles.isa_victory import FILL, GLOW, HANGAR, PLATE_M, isa_victory
from . import isa_victory_bay as bay
from . import isa_victory_hall as hall
from .centauri_primus_hull import mesh_of

ATLAS_PX = 2048
TEXEL_M = 0.16
PARTS = ("hall", "porch", "lane")
SUNLIT = ("lane",)  # the parts under the open sky
REACH_M = 45.0  # how far a lamp's light is followed
STRENGTH, SOFT = 1.6, 1.4  # the brightest painted light, and where bright light starts to level off


def light_at(points: np.ndarray, normals: np.ndarray, lamps: list[hall.Lamp], part: str) -> np.ndarray:
    """The light that falls on each point from the lamps of its part of the hangar, red, green and blue."""
    colour, gain = FILL[part]
    out = np.tile(np.asarray(_lin(colour), dtype=float) * gain, (len(points), 1))
    own = np.array([str(p) for p in hall.part_of(np.array([lamp.at for lamp in lamps]))])
    order = np.argsort(points[:, 2], kind="stable")
    p, n, z = points[order], normals[order], points[order, 2]
    summed = np.zeros((len(p), 3))
    for lamp, where in zip(lamps, own, strict=True):
        if where != part:
            continue
        a, b = np.searchsorted(z, (lamp.at[2] - REACH_M, lamp.at[2] + REACH_M))
        d = np.asarray(lamp.at) - p[a:b]
        far2 = (d * d).sum(axis=1)
        from_lamp = np.maximum(-(d * np.asarray(lamp.way)).sum(axis=1), 0.0)
        onto = np.maximum((d * n[a:b]).sum(axis=1), 0.0)
        fade = np.clip(1.0 - far2 / REACH_M**2, 0.0, 1.0)
        share = lamp.area * from_lamp * onto * fade / (np.pi * far2 * (far2 + lamp.area) + 1.0e-6)
        colour, gain = GLOW[lamp.light]
        summed[a:b] += share[:, None] * np.asarray(_lin(colour), dtype=float) * gain
    out[order] += summed
    return out / (1.0 + out / SOFT)


def _pools(name: str, role: str, part: str, lamps: list[hall.Lamp], offset: np.ndarray) -> tuple[Marking, ...]:
    """The lamps' light on one paint: a marking a channel, so that light of several colors adds up."""
    paint = np.asarray(_lin(HANGAR[role][0]), dtype=float)
    kept: dict[int, np.ndarray] = {}

    def channel(k: int) -> Callable[[np.ndarray, np.ndarray], np.ndarray]:
        def cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
            if len(points) not in kept:
                kept.clear()
                kept[len(points)] = light_at(points + offset, normals, lamps, part) * paint / STRENGTH
            return np.clip(kept[len(points)][:, k], 0.0, 1.0)

        return cover

    return tuple(Marking.glow(name, tuple(float(j == k) for j in range(3)), STRENGTH, channel(k)) for k in range(3))


def add_fittings(out_dir: Path, manifest: Mapping[str, Any], seed: int, atlas_px: int = ATLAS_PX) -> list[Path]:
    """Writes the lining beside the built hull (``manifest``) and what the game needs of it into its hardpoints; returns the files written."""
    stem, offset = f"{manifest['asset_id']}_hangar", np.asarray(manifest["centroid_offset"], dtype=float)
    style, lining = dataclasses.replace(isa_victory().style, panel_size_m=PLATE_M, panel_tint_jitter=0.08), hall.lining()
    soup, roles = np.concatenate(lining.soups), np.concatenate(lining.roles)
    where = hall.part_of(soup[..., :3].mean(axis=1))
    parts, cuts = [], []
    for part in PARTS:
        names = []
        for role in sorted(set(roles[where == part])):
            faces = soup[(where == part) & (roles == role)]
            name = f"{part}_{role}"
            mesh = mesh_of(faces, np.full(len(faces), role, dtype=object), style).translated(-offset)
            parts.append(TexturedPart(mesh, phase_steps(name, False), _pools(name, role, part, lining.lamps, offset) if role in HANGAR else (), name))
            names.append(name)
        cuts.append(ChunkCut(part, tuple(names), (0.0, 0.0, 0.0)))
    files, section = write_textured_mesh(out_dir, stem, parts, cv.at_texel(style, TEXEL_M), atlas_px=atlas_px, texel_m=TEXEL_M * ATLAS_PX / atlas_px, seed=seed, occlusion=False,
                                         normal_scale=1, chunks=cuts, detail_levels=cv.DETAIL_LEVELS, high_quality_keys=("emissive",))  # fmt: skip
    path = out_dir / HARDPOINTS_NAME
    hardpoints = json.loads(path.read_text(encoding="utf-8"))
    (own,) = (b for b in hardpoints["bays"] if b["name"] == bay.NAME)
    own["fittings"] = {"mesh": section, "parts": [{"part": part, "file": chunk_mesh_name(stem, part), "sunlit": part in SUNLIT} for part in PARTS]}
    path.write_text(json.dumps(hardpoints, indent=2) + "\n", encoding="utf-8", newline="\n")
    return files


__all__ = ["ATLAS_PX", "PARTS", "add_fittings", "light_at"]

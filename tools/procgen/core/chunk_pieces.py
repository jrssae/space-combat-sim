"""Which hulls' break-up chunks are closed with torn metal, and closing those of a built hull again without its bake.

A capital's chunks stay as wreckage among the ships, so ``core/capital.py`` closes them (``core/chunk_walls.py``) as it writes them.
Fighters' and small civilian craft's are gone in seconds and stay open skins. ``redo`` does that one step on the files of a hull built before:
``python3 -m tools.procgen pieces <hull>... | all``. The bake calls the same code on the same numbers, so both give the same files.
"""

from __future__ import annotations

import json
from collections.abc import Mapping
from pathlib import Path
from typing import Any

from .chunk_walls import TORN_SURFACE, closing, wall_depth
from .glb import read_glb
from .textured_mesh import write_hull_glb

DATA = Path(__file__).resolve().parents[3] / "data"
CATALOGUE, CAPITALS = DATA / "ships" / "catalogue.json", DATA / "capitals" / "capitals.json"


def torn_metal(asset_id: str) -> bool:
    """Whether the chunks of the capital ``asset_id`` are closed with torn metal. Not the ancients', whose hulls are grown: the Shadow
    ships leave no wreckage (``breakup.no_pieces``), and the Vorlon transport's pieces stay the living skin they are."""
    capitals = json.loads(CAPITALS.read_text(encoding="utf-8"))
    ancients = {side for side, blast in capitals["blasts"]["factions"].items() if capitals["breakup"]["classes"].get(blast, {}).get("one_blast")}
    faction = next((s["faction"] for s in _capitals() if s["asset"] == asset_id), None)
    return faction not in ancients and asset_id not in capitals["breakup"]["no_pieces"]


def _capitals() -> list[Mapping[str, Any]]:
    ships = json.loads(CATALOGUE.read_text(encoding="utf-8"))["ships"]
    return [s for s in ships if s.get("role") == "capital" and s.get("asset")]


def hulls() -> list[str]:
    """Every capital of the catalogue whose chunks are closed, sorted."""
    return sorted({str(s["asset"]) for s in _capitals() if torn_metal(str(s["asset"]))})


def redo(out_dir: Path) -> dict[str, tuple[int, int]]:
    """Closes the chunks of the hull built in ``out_dir`` again; per chunk the triangles of its skin and of its torn metal."""
    out_dir = Path(out_dir)
    length_m = float(json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))["dimensions_m"]["length"])
    chunks = json.loads((out_dir / "hardpoints.json").read_text(encoding="utf-8"))["chunks"]
    out = {}
    for chunk in chunks:
        path = out_dir / chunk["mesh"]
        skin = [p for p in read_glb(path).primitives if not p.material.startswith(TORN_SURFACE)]
        inside = closing(skin, wall_depth(length_m))
        write_hull_glb(path, [*skin, *([inside] if inside else [])], path.stem)
        out[chunk["name"]] = tuple(sum(len(p.indices) // 3 for p in some) for some in (skin, [inside] if inside else []))
    return out


__all__ = ["hulls", "redo", "torn_metal"]

"""The step that makes a built capital's break-up chunks whole: which faces break away together (``core/chunk_groups.py``), then torn metal
where they were cut (``core/chunk_walls.py``).

A capital's chunks stay as wreckage among the ships. Fighters' and small civilian craft's are gone in seconds and stay open skins. The bake
(``core/capital.py``) ends with this step on the chunks it cut, and ``python3 -m tools.procgen pieces <hull>... | all`` does it alone on a
hull built before. Done twice it deals nothing out again and closes the same chunks the same way, so all three give the same files.
"""

from __future__ import annotations

import json
from collections.abc import Iterator, Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np

from .chunk_groups import RIDES, SHELLS, Fragment, areas, deal_shapes, dealt_out, ride
from .chunk_tears import TEARS, Tear
from .chunk_walls import TORN_SURFACE, closing, wall_depth
from .glb import GlbPrimitive, read_glb
from .textured_mesh import write_hull_glb

DATA = Path(__file__).resolve().parents[3] / "data"
GROUPED = "chunks_grouped"  # in hardpoints.json: its chunks have been dealt out
CATALOGUE, CAPITALS = DATA / "ships" / "catalogue.json", DATA / "capitals" / "capitals.json"


def torn_metal(asset_id: str) -> bool:
    """Whether the chunks of the capital ``asset_id`` are closed with torn metal. Not the ancients', whose hulls are grown and
    leave no wreckage (``breakup.no_pieces``)."""
    capitals = json.loads(CAPITALS.read_text(encoding="utf-8"))
    faction = next((s["faction"] for s in _capitals() if s["asset"] == asset_id), None)
    return faction not in capitals["breakup"]["no_pieces"]


def _capitals() -> list[Mapping[str, Any]]:
    ships = json.loads(CATALOGUE.read_text(encoding="utf-8"))["ships"]
    return [s for s in ships if s.get("role") in ("capital", "station", "platform") and s.get("asset")]


def hulls() -> list[str]:
    """Every capital, station, and platform of the catalogue whose chunks are closed, sorted."""
    return sorted({str(s["asset"]) for s in _capitals() if torn_metal(str(s["asset"]))})


def redo(out_dir: Path) -> dict[str, tuple[int, int]]:
    """Makes the chunks of the hull built in ``out_dir`` whole; per file the triangles of its skin and of its torn metal."""
    out_dir = Path(out_dir)
    manifest = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
    hardpoints = json.loads((out_dir / "hardpoints.json").read_text(encoding="utf-8"))
    if not hardpoints.get(GROUPED):
        _deal(out_dir, manifest, hardpoints)
        hardpoints[GROUPED] = True
        (out_dir / "hardpoints.json").write_text(json.dumps(hardpoints, indent=2) + "\n", encoding="utf-8", newline="\n")
    depth, out = wall_depth(float(manifest["dimensions_m"]["length"])), {}
    for name in files(hardpoints["chunks"]):
        path = out_dir / name
        skin = _skin(path)
        inside = closing(skin, depth)
        write_hull_glb(path, [*skin, *([inside] if inside else [])], path.stem)
        out[path.stem] = tuple(sum(len(p.indices) // 3 for p in some) for some in (skin, [inside] if inside else []))
    return out


def files(chunks: Any) -> Iterator[str]:
    """The mesh files of ``hardpoints.chunks``, every fragment's too."""
    for chunk in chunks:
        yield from (entry["mesh"] for entry in (chunk, *chunk.get("fragments", ())))


def _skin(path: Path) -> list[GlbPrimitive]:
    return [p for p in read_glb(path).primitives if not p.material.startswith(TORN_SURFACE)]


def _deal(out_dir: Path, manifest: Mapping[str, Any], hardpoints: dict[str, Any]) -> None:
    """Writes the open skin of every fragment and says in ``hardpoints.chunks`` what each section leaves as. An entry's ``fragments`` are
    the bodies beside its own, each with its ``mesh`` and ``offset``; ``share`` is a body's share of the section's skin; ``shapes`` the
    collision shapes it takes with it, by section, where they are not simply its section's; ``rides`` the body it is stuck in; ``cut`` the
    corners of the collision shapes it has a half of."""
    asset, chunks = str(hardpoints["asset_id"]), hardpoints["chunks"]
    by_name = {c["name"]: c for c in chunks}
    pivots = {r["piece"]: np.asarray(r["pivot"], dtype=float) for r in hardpoints.get("rotors", ())}
    boxes = {e["name"]: [_box(s, pivots.get(e.get("piece"), np.zeros(3))) for s in e["shapes"]] for e in manifest["collision"]["pieces"]}
    dealt: dict[str, list[Fragment]] = {}
    tear = TEARS.get(asset)
    for piece in dict.fromkeys(c["piece"] for c in chunks):
        mine = {c["name"]: (_skin(out_dir / c["mesh"]), np.asarray(c["offset"], dtype=float)) for c in chunks if c["piece"] == piece}
        fragments = dealt_out(mine, SHELLS.get(asset), tear if tear is not None and tear.front in mine else None)
        deal_shapes(fragments, {name: boxes.get(name, []) for name in mine})
        for f in fragments:
            dealt.setdefault(f.section, []).append(f)
    for name, on in RIDES.get(asset, {}).items():
        whole = Fragment(name, [p for f in dealt[name] for p in f.surfaces])
        dealt[name] = ride(whole, dealt[on])
        deal_shapes(dealt[name], {name: boxes.get(name, [])})
    moved = any(f.shapes.get(name, []) != list(range(len(boxes.get(name, [])))) for name, some in dealt.items() for f in some[:1])
    cut = _cut_shapes(tear, manifest, dealt) if tear is not None else {}
    for name, some in dealt.items():
        chunk, whole_m2 = by_name[name], sum(float(areas(f.tris).sum()) for f in some)
        entries = []
        for k, f in enumerate(some):
            entry = {"mesh": chunk["mesh"] if k == 0 else f"{Path(chunk['mesh']).stem}_{k + 1}.glb",
                     "offset": chunk["offset"] if len(some) == 1 and not (tear and name in tear.sections) else [round(float(v), 3) + 0.0 for v in f.middle],
                     **({"share": round(float(areas(f.tris).sum()) / whole_m2, 4)} if len(some) > 1 else {}),
                     **({"shapes": f.shapes} if moved else {}),
                     **({"cut": mine} if (mine := _nearest(cut.get(name, []), some, k)) else {}),
                     **({"rides": {"section": f.rides[0], "fragment": f.rides[1]}} if f.rides else {})}  # fmt: skip
            write_hull_glb(out_dir / entry["mesh"], f.drawn_from(np.asarray(entry["offset"], dtype=float)), Path(entry["mesh"]).stem)
            entries.append(entry)
        chunk.update(entries[0])
        if entries[1:]:
            chunk["fragments"] = entries[1:]


def _nearest(halves: Sequence[list[list[float]]], some: Sequence[Fragment], k: int) -> list[list[list[float]]]:
    """Those of ``halves`` that go with fragment ``k`` of ``some``: the one whose middle is nearest theirs."""
    middles = np.asarray([f.middle for f in some], dtype=float)
    at = [np.asarray(half, dtype=float).mean(axis=0) for half in halves]
    return [half for half, middle in zip(halves, at, strict=True) if int(((middles - middle) ** 2).sum(axis=1).argmin()) == k]


def _cut_shapes(tear: Tear, manifest: Mapping[str, Any], dealt: Mapping[str, Sequence[Fragment]]) -> dict[str, list[list[list[float]]]]:
    """The halves of the collision shapes the tear parts, by the section that takes them; the whole ones are taken from their fragments."""
    out: dict[str, list[list[list[float]]]] = {}
    shapes = {e["name"]: e["shapes"] for e in manifest["collision"]["pieces"]}
    for name in tear.outer:
        for k, shape in enumerate(shapes[name]):
            halves = tear.halves(shape)
            if halves is None:
                continue
            for f in (f for some in dealt.values() for f in some):
                f.shapes[name] = [i for i in f.shapes.get(name, []) if i != k]
            for section, points in zip((tear.front, tear.rear), halves, strict=True):
                out.setdefault(section, []).append(points)
    for f in (f for some in dealt.values() for f in some):
        f.shapes = {name: some for name, some in f.shapes.items() if some}
    return out


def _box(shape: Mapping[str, Any], pivot: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The box of one of the manifest's collision shapes, in the body frame."""
    if shape["type"] != "hull":
        middle = np.asarray(shape["position"], dtype=float) + pivot
        axes = np.asarray([shape["basis"][k] for k in "xyz"], dtype=float) if "basis" in shape else np.eye(3)
        size = shape["size"] if shape["type"] == "box" else [float(shape["height"] if k == shape["axis"] else 2.0 * shape["radius"]) for k in "xyz"]
        reach = 0.5 * sum(np.abs(axes[k]) * float(size[k]) for k in range(3))
        return middle - reach, middle + reach
    points = np.asarray(shape["points"], dtype=float) + pivot
    return points.min(axis=0), points.max(axis=0)


__all__ = ["GROUPED", "files", "hulls", "redo", "torn_metal"]

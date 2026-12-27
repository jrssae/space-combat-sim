"""Two hulls built round the same part share its maps: the second names the first one's files and keeps none of its own.

The game loads a file once, whoever names it, so the part's maps lie on the graphics card once. Both assets stand side by side under
``assets/generated``; the second is of no use without the first.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Callable, Sequence
from pathlib import Path
from typing import Any

from .context import AssetOutputs
from .manifest import write_manifest


def _renamed(value: Any, name: Callable[[str], str]) -> Any:
    if isinstance(value, dict):
        return {k: _renamed(v, name) for k, v in value.items()}
    if isinstance(value, list):
        return [_renamed(v, name) for v in value]
    return name(value) if isinstance(value, str) else value


def shared_names(asset_id: str, owner: str, stems: Sequence[str]) -> Callable[[str], str]:
    """What a file of ``asset_id`` is called once it uses ``owner``'s: its maps ``<asset_id>_<stem>_*.png`` are, for each of ``stems``."""
    own = tuple(f"{asset_id}_{stem}_" for stem in stems)
    return lambda name: f"../{owner}/{owner}{name[len(asset_id):]}" if name.startswith(own) and name.endswith(".png") else name


def use_maps_of(outputs: AssetOutputs, owner: str, stems: Sequence[str]) -> AssetOutputs:
    """The finished build with the maps of ``stems`` named as ``owner``'s files and its own copies gone."""
    name = shared_names(outputs.asset_id, owner, stems)
    dropped = {p for p in outputs.files if name(Path(p).name.removesuffix(".import")) != Path(p).name.removesuffix(".import")}
    for path in dropped:
        Path(path).unlink()
    manifest = _renamed(outputs.manifest, name)
    write_manifest(outputs.out_dir, manifest)
    return dataclasses.replace(outputs, manifest=manifest, files=tuple(p for p in outputs.files if p not in dropped))


__all__ = ["shared_names", "use_maps_of"]

"""One asset's build, checked (``python3 -m tools.procgen build``): importable, so ``--jobs`` can run it in worker processes
(M4-T30d)."""

from __future__ import annotations

import dataclasses
import sys
import time
from pathlib import Path
from typing import Any

from .assets import ASSETS
from .core.context import AssetOutputs, BuildContext
from .core import cockpit_hull, dock_mesh, outline_mesh
from .core.manifest import MANIFEST_NAME, read_manifest, validate_manifest, write_manifest


def build_one(asset_id: str, seed: int, out_root: Path, options: dict[str, Any] | None = None) -> AssetOutputs:
    """Build ``asset_id`` into ``out_root/<asset_id>`` and check what it wrote: its manifest, valid, and every file it reported."""
    out_dir = out_root / asset_id
    out_dir.mkdir(parents=True, exist_ok=True)
    outputs = ASSETS[asset_id](BuildContext(out_dir=out_dir, seed=seed, options=dict(options or {})))
    manifest_path = out_dir / MANIFEST_NAME
    if not manifest_path.is_file():
        raise RuntimeError(f"{asset_id}: build() did not write {MANIFEST_NAME}")
    validate_manifest(outputs.manifest)
    outputs = add_cockpit_hull(add_docks(add_outlines(outputs)))
    missing = [str(p) for p in outputs.files if not Path(p).is_file()]
    if missing:
        raise RuntimeError(
            f"{asset_id}: build() reported files that do not exist: {missing}"
        )
    return outputs


BuildResult = tuple[AssetOutputs | None, str, float, int]


def peak_mb() -> int:
    """The most memory this process has held, MB (0 on Windows, which does not say): a build's own only in a worker of its own."""
    try:
        import resource
    except ImportError:
        return 0
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // (1 << 20 if sys.platform == "darwin" else 1 << 10)


def timed_build(asset_id: str, seed: int, out_root: Path, options: dict[str, Any]) -> BuildResult:
    """One asset's build: its outputs (or why it failed), how long it took and the process's peak memory."""
    started = time.perf_counter()
    try:
        outputs = build_one(asset_id, seed, out_root, options)
    except Exception as exc:  # noqa: BLE001 - report which asset failed, keep building the rest
        return None, f"{type(exc).__name__}: {exc}", time.perf_counter() - started, peak_mb()
    return outputs, "", time.perf_counter() - started, peak_mb()


def add_outlines(outputs: AssetOutputs) -> AssetOutputs:
    """A hull that can be an unknown contact gets the outline it shows as one (``outline_mesh``), from its finished files."""
    if not outline_mesh.wanted(outputs.asset_id):
        return outputs
    manifest = read_manifest(outputs.out_dir)
    written = outline_mesh.add_outlines(outputs.out_dir, manifest)
    write_manifest(outputs.out_dir, manifest)
    return dataclasses.replace(outputs, manifest=manifest, files=(*outputs.files, *written))


def add_docks(outputs: AssetOutputs) -> AssetOutputs:
    """A hull with bays or cradles gets the piece of itself round each that the target menu draws (``dock_mesh``)."""
    written = dock_mesh.add_docks(outputs.out_dir, outputs.manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *written)) if written else outputs


def add_cockpit_hull(outputs: AssetOutputs) -> AssetOutputs:
    """A hull with a cabin gets itself as its pilot sees it (``cockpit_hull``), from its finished files."""
    if not cockpit_hull.wanted(outputs.out_dir):
        return outputs
    written = cockpit_hull.write(outputs.out_dir, outputs.asset_id, str(outputs.manifest["mesh"]["file"]))
    return dataclasses.replace(outputs, files=(*outputs.files, *written))

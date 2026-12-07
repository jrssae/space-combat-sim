"""Asset builds shared by every test module in one process (M9-T32, S3): the Starfury and the station's small bake are built by
several modules' classes alike, and in one process (an unsharded run, or one shard) each was built again for each class. As
``omega_fixture.py`` does for the Omega, a build is made once per ``(asset, seed, options, args)`` and handed to every class that
asks for it.

The builds are read-only: a test that writes into its build's folder or changes its outputs builds its own instead.
"""

from __future__ import annotations

import atexit
import json
import tempfile
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from tools.procgen.core.context import BuildContext


@dataclass(frozen=True)
class SharedBuild:
    out_dir: Path
    result: Any  # what the build function returned (an AssetOutputs for every asset so far)
    seconds: float  # the build's own time, when it was made


_BUILDS: dict[tuple, SharedBuild] = {}
_ROOT: list[tempfile.TemporaryDirectory] = []


def shared_build(asset_id: str, build: Callable[..., Any], *, seed: int = 42, options: Mapping[str, Any] | None = None,
                 args: tuple = ()) -> SharedBuild:
    """The build of ``asset_id`` by ``build(BuildContext(dir, seed, options), *args)``, made once for the whole process."""
    key = (asset_id, seed, json.dumps(dict(options or {}), sort_keys=True), tuple(args))
    if key not in _BUILDS:
        if not _ROOT:
            _ROOT.append(tempfile.TemporaryDirectory(prefix="procgen_shared_"))
            atexit.register(_ROOT[0].cleanup)
        out = Path(_ROOT[0].name) / f"{asset_id}_{len(_BUILDS)}"
        started = time.perf_counter()
        result = build(BuildContext(out, seed=seed, options=dict(options or {})), *args)
        _BUILDS[key] = SharedBuild(out, result, time.perf_counter() - started)
    return _BUILDS[key]

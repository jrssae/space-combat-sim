"""A build that writes down everything it read, so that CI rebuilds an asset only when one of those things has changed.

``record_build`` builds one asset in a fresh process and leaves ``<out>/.records/<asset_id>.json`` beside the assets: a digest of
every file of the repository the build opened, looked for or listed, of every module it ran, and of every file it wrote.
``fresh`` holds a record against the checkout: the same inputs give the same bytes, so an asset whose record still holds needs no
build. Nobody lists an asset's inputs by hand, so none can be forgotten. A build this cannot watch (it starts another process, or
reads another generated asset) fails instead of leaving a record that says too little.

The registry (``assets/__init__.py``) imports every generator, which would tie each asset to all of them: the build runs with a
stand-in that holds its own asset only.
"""

from __future__ import annotations

import hashlib
import importlib
import inspect
import json
import os
import re
import sys
import types
import zlib
from collections.abc import Iterator
from importlib import metadata
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
REGISTRY = "tools.procgen.assets"
RECORDS = ".records"  # a hidden folder: Godot and the artifact for Windows and macOS leave it out
NARROW = {("outline_mesh.py", "wanted"): "wanted", ("crossing.py", "shot_width"): "shot_width",
          ("chunk_pieces.py", "torn_metal"): "torn_metal"}
"""Reads that use one fact of a file that changes often: the record keeps the fact, worked out by the very function that read it."""
POINTER = re.compile(rb"version https://git-lfs[^\n]*\n(?:[^\n]*\n)*?oid sha256:([0-9a-f]{64})\n")
STARTS_PROCESS = ("subprocess.Popen", "os.fork", "os.forkpty", "os.posix_spawn", "os.exec", "os.system")


def environment() -> dict[str, str]:
    """What a build depends on outside the repository: Python, NumPy, Pillow, which decodes the source textures, and zlib, which
    packs the PNGs."""
    versions = {"python": f"{sys.version_info[0]}.{sys.version_info[1]}", "zlib": zlib.ZLIB_RUNTIME_VERSION}
    for package in ("numpy", "pillow"):
        try:
            versions[package] = metadata.version(package)
        except metadata.PackageNotFoundError:
            versions[package] = "none"
    return versions


def entry_of(asset_id: str) -> str:
    """Where the registry's builder of ``asset_id`` lives, ``module:name``, so a build can import that module alone."""
    from .assets import ASSETS

    build = ASSETS[asset_id]
    function = getattr(build, "func", build)  # a functools.partial: a family's BUILDERS entry
    module = sys.modules[function.__module__]
    if getattr(module, function.__name__, None) is build:
        return f"{module.__name__}:{function.__name__}"
    if getattr(module, "BUILDERS", {}).get(asset_id) is build:
        return f"{module.__name__}:BUILDERS"
    raise ValueError(f"{asset_id}: register a function of its module, or an entry of the module's BUILDERS")


# --- the digests -------------------------------------------------------------------------------------------------------------
def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def digest(key: str, asset_id: str) -> str:
    """The present state of one input. A Git LFS pointer counts as the file it stands for (its id is that file's SHA-256)."""
    kind, _, rest = key.partition(":")
    if kind == "wanted":
        return str(importlib.import_module("tools.procgen.core.outline_mesh").wanted(asset_id))
    if kind == "torn_metal":
        return str(importlib.import_module("tools.procgen.core.chunk_pieces").torn_metal(asset_id))
    if kind == "shot_width":
        try:
            return repr(inspect.unwrap(importlib.import_module("tools.procgen.core.crossing").shot_width)(rest))
        except FileNotFoundError:
            return "absent"
    path = ROOT / rest
    if kind == "names":
        return _sha("\n".join(sorted(n for n in os.listdir(path) if n != "__pycache__")).encode()) if path.is_dir() else "absent"
    if path.is_dir():
        return "folder"
    if not path.is_file():
        return "absent"
    data = path.read_bytes()
    pointer = POINTER.match(data) if len(data) < 1024 else None
    return pointer.group(1).decode() if pointer else _sha(data)


def output_digests(out_dir: Path) -> dict[str, str]:
    """The SHA-256 of every file of a built asset, by its path in the asset's folder."""
    return {p.relative_to(out_dir).as_posix(): _sha(p.read_bytes()) for p in sorted(out_dir.rglob("*")) if p.is_file()}


# --- the records -------------------------------------------------------------------------------------------------------------
def record_path(out_root: Path, asset_id: str) -> Path:
    return out_root / RECORDS / f"{asset_id}.json"


def read_record(out_root: Path, asset_id: str) -> dict[str, Any] | None:
    try:
        record = json.loads(record_path(out_root, asset_id).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return record if isinstance(record, dict) else None


def changes(record: dict[str, Any] | None, asset_id: str) -> list[str]:
    """What no longer holds of a record; empty when the asset needs no build."""
    if record is None:
        return ["no record"]
    if not record.get("inputs") or not record.get("outputs"):
        return ["an empty record"]
    out = [name for name, now in (("environment", environment()), ("entry", entry_of(asset_id))) if record.get(name) != now]
    return out + [key for key, then in record["inputs"].items() if digest(key, asset_id) != then]


def fresh(out_root: Path, asset_id: str) -> bool:
    return not changes(read_record(out_root, asset_id), asset_id)


# --- watching a build --------------------------------------------------------------------------------------------------------
class Watch:
    """Python's audit events of this process as a set of inputs. It cannot be taken off, so it lives in a build's own process."""

    def __init__(self, out_root: Path, asset_id: str) -> None:
        self.inputs: set[str] = set()
        self.problems: set[str] = set()
        self.out_root = os.path.abspath(out_root)
        self.own = os.path.join(self.out_root, asset_id)

    def start(self) -> None:
        real_stat = os.stat

        def stat(path: Any, *args: Any, **kwargs: Any) -> os.stat_result:
            self.saw("file", path)  # no audit event tells of a file looked for, which may appear later
            return real_stat(path, *args, **kwargs)

        os.stat = stat
        sys.addaudithook(self.heard)

    def heard(self, event: str, args: tuple[Any, ...]) -> None:
        if event == "open":
            self.saw("file", args[0])
        elif event in ("os.listdir", "os.scandir"):
            self.saw("names", args[0] if args[0] is not None else ".")
        elif event in STARTS_PROCESS:
            self.problems.add(f"it starts another process ({event}), whose reads nobody sees")

    def saw(self, kind: str, path: Any) -> None:
        if not isinstance(path, (str, bytes, os.PathLike)):
            return  # an open file's number
        full = os.path.abspath(os.fsdecode(path))
        if full == self.own or full.startswith(self.own + os.sep) or full == self.out_root:
            return
        if full.startswith(self.out_root + os.sep):
            self.problems.add(f"it reads another generated asset ({os.path.relpath(full, self.out_root)})")
            return
        name = repo_name(full)
        if name is None:
            return
        callers = list(_callers())
        if kind == "names" and callers[0][0].startswith("<frozen importlib"):
            return  # the import system looking for a module: the modules that ran are read off sys.modules
        for caller in callers:
            if kind == "file" and (os.path.basename(caller[0]), caller[1]) in NARROW:
                fact = NARROW[os.path.basename(caller[0]), caller[1]]
                self.inputs.add(f"{fact}:{Path(name).stem if fact == 'shot_width' else ''}")
                return
        self.inputs.add(f"{kind}:{name}")

    def finish(self, asset_id: str) -> dict[str, str]:
        """Every input's digest, the modules that ran among them."""
        for module in list(sys.modules.values()):
            name = repo_name(os.path.abspath(module.__file__)) if getattr(module, "__file__", None) else None
            if name is not None:
                self.inputs.add(f"file:{name}")
        return {key: digest(key, asset_id) for key in sorted(self.inputs)}


def repo_name(full: str) -> str | None:
    """A path's name in the repository, or None for one outside it, an installed package or compiled bytecode."""
    root = str(ROOT) + os.sep
    if not full.startswith(root) or full.startswith(os.path.abspath(sys.prefix) + os.sep) or full.endswith(".pyc"):
        return None
    name = Path(full[len(root):])
    return None if "site-packages" in name.parts or "__pycache__" in name.parts else name.as_posix()


def _callers() -> Iterator[tuple[str, str]]:
    """The file and function of every frame above the watch, nearest first."""
    frame = sys._getframe(1)
    while frame is not None:
        if frame.f_code.co_filename != __file__:
            yield frame.f_code.co_filename, frame.f_code.co_name
        frame = frame.f_back


def record_build(entry: str, asset_id: str, seed: int, out_root: Path, options: dict[str, Any]) -> tuple[Any, ...]:
    """``build.timed_build`` in this (new) process, watched; the record is written last, so only a whole build has one."""
    import shutil

    shutil.rmtree(out_root / asset_id, ignore_errors=True)
    record_path(out_root, asset_id).unlink(missing_ok=True)
    if REGISTRY in sys.modules:
        raise RuntimeError("a recorded build needs a process that has not loaded the registry")
    watch = Watch(out_root, asset_id)
    watch.start()
    registry = types.ModuleType(REGISTRY)
    registry.__path__ = [str(Path(__file__).parent / "assets")]
    sys.modules[REGISTRY] = registry
    module_name, _, name = entry.partition(":")
    found = getattr(importlib.import_module(module_name), name)
    registry.ASSETS = {asset_id: found[asset_id] if name == "BUILDERS" else found}

    from .build import timed_build

    result = timed_build(asset_id, seed, out_root, options)
    if result[0] is None:
        return result
    if watch.problems:
        return None, f"cannot be recorded: {'; '.join(sorted(watch.problems))}", *result[2:]
    record = {
        "asset": asset_id, "entry": entry, "environment": environment(), "seed": seed, "options": options,
        "seconds": round(result[2], 1), "peak_mb": result[3], "inputs": watch.finish(asset_id), "outputs": output_digests(out_root / asset_id),
    }  # fmt: skip
    path = record_path(out_root, asset_id)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(record, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    return result

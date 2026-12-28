"""Command line: ``python3 -m tools.procgen list | build <asset_id>... | build all``.
``outline``, ``docks`` and ``pieces`` redo one step on assets already built: the unknown contact's outline, the pieces round the
docking places, a capital's break-up pieces.

``--option key=value`` lands in ``BuildContext.options``; assets read what they understand
(``starfury_aurora``: ``render_triangles``, ``atlas_px``, ``texel_m``) and ignore the rest.
``--jobs N`` builds up to N assets at once in worker processes (M4-T30d: the textured hulls made a
one-at-a-time ``build all`` too slow); every asset's output is the same either way.
A build starts only while the running builds' measured peaks fit ``PROCGEN_MEM_MB`` (else 80% of the free memory).
"""

from __future__ import annotations

import argparse
import multiprocessing
import os
import json
import re
import subprocess
import sys
from concurrent.futures import FIRST_COMPLETED, Future, ProcessPoolExecutor, wait
from concurrent.futures.process import BrokenProcessPool
from multiprocessing.context import BaseContext
from collections.abc import Sequence
from pathlib import Path
from typing import Any

from .assets import ASSETS, BUILD_ALONE, DEFAULT_PEAK_MB, PEAK_MB, buildable
from .core.context import DEFAULT_OUT_ROOT, DEFAULT_SEED
from .build import BuildResult, timed_build
from .recorded import entry_of, record_build

WORKER_DIED = "its worker process died (killed, or out of memory?)"

EXIT_OK = 0
EXIT_BUILD_FAILED = 1
EXIT_USAGE = 2


def _seed(text: str) -> int:
    try:
        value = int(text)
    except ValueError as exc:
        raise argparse.ArgumentTypeError(
            f"invalid seed {text!r}: expected an integer"
        ) from exc
    if value < 0:
        raise argparse.ArgumentTypeError(f"invalid seed {text!r}: must be >= 0")
    return value


def _jobs(text: str) -> int:
    try:
        value = int(text)
    except ValueError as exc:
        raise argparse.ArgumentTypeError(f"invalid jobs {text!r}: expected an integer") from exc
    if value < 1:
        raise argparse.ArgumentTypeError(f"invalid jobs {text!r}: must be >= 1")
    return value


def _option(text: str) -> tuple[str, Any]:
    """``key=value`` with the value parsed as JSON when possible (so ``overlap=1.2`` is a number)."""
    key, sep, raw = text.partition("=")
    if not sep or not key:
        raise argparse.ArgumentTypeError(f"invalid option {text!r}: expected key=value")
    try:
        value: Any = json.loads(raw)
    except json.JSONDecodeError:
        value = raw
    return key, value


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python3 -m tools.procgen",
        description="Procedural asset generators (docs/architecture.md section 9).",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("list", help="print the ids of the assets this machine can build, one per line")

    build = sub.add_parser("build", help="generate assets into <out>/<asset_id>/")
    build.add_argument(
        "assets",
        nargs="+",
        metavar="asset_id",
        help="asset ids to build, or 'all' for every asset this machine can build, in sorted order",
    )
    build.add_argument(
        "--seed",
        type=_seed,
        default=DEFAULT_SEED,
        help=f"random seed (default {DEFAULT_SEED})",
    )
    build.add_argument(
        "--out",
        type=Path,
        default=DEFAULT_OUT_ROOT,
        help="output root (default: <repo>/assets/generated)",
    )
    build.add_argument(
        "--jobs",
        type=_jobs,
        default=1,
        metavar="N",
        help="build up to N assets at once in worker processes (default 1: one after another, in this process)",
    )
    build.add_argument(
        "--option",
        type=_option,
        action="append",
        default=[],
        metavar="KEY=VALUE",
        help="extra BuildContext option (JSON value), e.g. --option overlap=1.2; repeatable",
    )
    build.add_argument(
        "--record",
        action="store_true",
        help="build each asset from an empty folder and write down what it read (tools/procgen/recorded.py; CI's builds)",
    )
    outline = sub.add_parser("outline", help="add the unknown contact's outline to hulls already built (no rebuild)")
    outline.add_argument("assets", nargs="+", metavar="asset_id", help="asset ids, or 'all' for every hull that can be unknown")
    outline.add_argument("--out", type=Path, default=DEFAULT_OUT_ROOT, help="output root (default: <repo>/assets/generated)")
    docks = sub.add_parser("docks", help="add the pieces round the docking places to hulls already built (no rebuild)")
    docks.add_argument("assets", nargs="+", metavar="asset_id", help="asset ids, or 'all' for every built hull with a docking place")
    docks.add_argument("--out", type=Path, default=DEFAULT_OUT_ROOT, help="output root (default: <repo>/assets/generated)")
    cockpit = sub.add_parser("cockpit", help="add the hull as its pilot sees it to ships already built (no rebuild)")
    cockpit.add_argument("assets", nargs="+", metavar="asset_id", help="asset ids, or 'all' for every built hull with a cabin")
    cockpit.add_argument("--out", type=Path, default=DEFAULT_OUT_ROOT, help="output root (default: <repo>/assets/generated)")
    pieces = sub.add_parser("pieces", help="close the break-up pieces of capitals already built with torn metal again (no rebuild)")
    pieces.add_argument("assets", nargs="+", metavar="asset_id", help="asset ids, or 'all' for every built capital that leaves wreckage")
    pieces.add_argument("--out", type=Path, default=DEFAULT_OUT_ROOT, help="output root (default: <repo>/assets/generated)")
    return parser


def _outline(requested: Sequence[str], out_root: Path) -> int:
    """Writes the outline of each built hull in ``requested`` (``outline_mesh``) and records it in its manifest."""
    import time

    from .core import outline_mesh
    from .core.manifest import read_manifest, write_manifest

    ids = sorted(outline_mesh.catalogue_assets() | set(outline_mesh.EXTRA_ASSETS)) if "all" in requested else list(requested)
    failed = 0
    for asset_id in ids:
        out_dir = out_root / asset_id
        if not outline_mesh.wanted(asset_id) or not (out_dir / "manifest.json").is_file():
            print(f"error: {asset_id} is not a built hull that can be unknown", file=sys.stderr)
            failed += 1
            continue
        started = time.perf_counter()
        manifest = read_manifest(out_dir)
        written = outline_mesh.add_outlines(out_dir, manifest)
        write_manifest(out_dir, manifest)
        print(f"outlined {asset_id}: {len(written)} files ({time.perf_counter() - started:.1f}s)")
    return EXIT_BUILD_FAILED if failed else EXIT_OK


def _docks(requested: Sequence[str], out_root: Path) -> int:
    """Writes the piece round each docking place of each built hull in ``requested`` (``dock_mesh``)."""
    from .core import dock_mesh
    from .core.manifest import read_manifest

    ids = sorted(a for a in ASSETS if (out_root / a / "manifest.json").is_file()) if "all" in requested else list(requested)
    failed = 0
    for asset_id in ids:
        out_dir = out_root / asset_id
        written = dock_mesh.add_docks(out_dir, read_manifest(out_dir)) if (out_dir / "manifest.json").is_file() else []
        if written:
            print(f"docking places of {asset_id}: {len(written)} files", flush=True)
        elif "all" not in requested:
            print(f"error: {asset_id} is not a built hull with a docking place", file=sys.stderr)
            failed += 1
    return EXIT_BUILD_FAILED if failed else EXIT_OK


def _cockpit(requested: Sequence[str], out_root: Path) -> int:
    """Writes the cockpit view's hull of each built hull in ``requested`` (``cockpit_hull``)."""
    from .core import cockpit_hull
    from .core.manifest import read_manifest

    ids = sorted(d.name for d in out_root.iterdir() if cockpit_hull.wanted(d)) if "all" in requested else list(requested)
    failed = 0
    for asset_id in ids:
        out_dir = out_root / asset_id
        if not cockpit_hull.wanted(out_dir):
            print(f"error: {asset_id} is not a built hull with a cabin", file=sys.stderr)
            failed += 1
            continue
        written = cockpit_hull.write(out_dir, asset_id, str(read_manifest(out_dir)["mesh"]["file"]))
        print(f"cockpit view of {asset_id}: {written[0].name}")
    return EXIT_BUILD_FAILED if failed else EXIT_OK


def _pieces(requested: Sequence[str], out_root: Path) -> int:
    """Closes the break-up pieces of each built hull in ``requested`` again (``chunk_pieces``)."""
    import time

    from .core import chunk_pieces

    ids = [a for a in chunk_pieces.hulls() if (out_root / a / "manifest.json").is_file()] if "all" in requested else list(requested)
    failed = 0
    for asset_id in ids:
        if not (out_root / asset_id / "manifest.json").is_file() or not chunk_pieces.torn_metal(asset_id):
            print(f"error: {asset_id} is not a built capital whose pieces are closed", file=sys.stderr)
            failed += 1
            continue
        started = time.perf_counter()
        counts = chunk_pieces.redo(out_root / asset_id)
        skin, torn = (sum(c[k] for c in counts.values()) for k in (0, 1))
        print(f"closed {len(counts)} pieces of {asset_id}: {skin} + {torn} triangles ({time.perf_counter() - started:.1f}s)", flush=True)
    return EXIT_BUILD_FAILED if failed else EXIT_OK


def _wrong_numpy() -> int:
    """Only the shared NumPy (no BLAS, the pinned version) builds the same bits on every machine: refuse any other."""
    from tools.numpy_check import problems as numpy_problems

    wrong = numpy_problems()
    for line in wrong:
        print(f"error: {line}", file=sys.stderr)
    return EXIT_USAGE if wrong else EXIT_OK


def _buildable() -> list[str]:
    """Every asset this machine can build, sorted; the ones it cannot are named on stderr."""
    ids, left_out = buildable()
    for asset_id, reason in left_out.items():
        print(f"skipped {asset_id}: {reason}", file=sys.stderr)
    return ids


def _resolve_ids(requested: Sequence[str]) -> list[str]:
    """Expand 'all' to every asset this machine can build and keep the user's order otherwise; raise KeyError on unknown ids."""
    if "all" in requested:
        return _buildable()
    unknown = [name for name in requested if name not in ASSETS]
    if unknown:
        raise KeyError(unknown)
    # Build each id once even if it was repeated.
    return list(dict.fromkeys(requested))


def _pool_context() -> BaseContext | None:
    """The process start method for ``--jobs`` workers: the platform's default (tests fork, to carry a patched registry)."""
    return None


def available_mb_from_vm_stat(text: str) -> int:
    """macOS's reclaimable memory from `vm_stat` output: free, inactive, speculative and purgeable pages, which the system
    gives back without swapping. Active and wired pages are left out, so the budget stays safe on a 16 GB machine."""
    page = re.search(r"page size of (\d+) bytes", text)
    if page is None:
        raise ValueError("no page size in vm_stat output")
    pages = 0
    for name in ("free", "inactive", "speculative", "purgeable"):
        counted = re.search(rf"^Pages {name}:\s+(\d+)", text, re.MULTILINE)
        if counted is None:
            raise ValueError(f"no '{name}' line in vm_stat output")
        pages += int(counted.group(1))
    return pages * int(page.group(1)) // (1 << 20)


def memory_budget_mb() -> int:
    """The memory the pooled builds may share: PROCGEN_MEM_MB, else 80% of what the machine has free now (M10-T21: CI's 16 GB
    runner died running two 6 GB bakes side by side; M9-T25: macOS has no /proc/meminfo, it reads vm_stat)."""
    if os.environ.get("PROCGEN_MEM_MB"):
        return int(os.environ["PROCGEN_MEM_MB"])
    try:
        if sys.platform == "darwin":
            vm_stat = subprocess.run(["vm_stat"], capture_output=True, text=True, timeout=10, check=True).stdout
            return available_mb_from_vm_stat(vm_stat) * 8 // 10
        with open("/proc/meminfo", encoding="ascii") as meminfo:
            fields = dict(line.split(":", 1) for line in meminfo)
        return int(fields["MemAvailable"].split()[0]) * 8 // 10240
    except (OSError, KeyError, ValueError, subprocess.SubprocessError):
        return 1 << 30  # no way to know: the job count is the only limit


def _parallel(asset_ids: Sequence[str], jobs: int, seed: int, out_root: Path, options: dict[str, Any],
              record: bool = False) -> list[BuildResult]:
    """Build ``asset_ids`` in up to ``jobs`` workers, starting a build only while the running ones' measured peaks
    (``PEAK_MB``) fit the memory budget, so the machine never swaps or kills the job. Each build gets a fresh worker, so no
    worker carries one build's memory into the next. When a worker dies, every asset that had not finished is built again in a
    worker of its own, so only the one that kills its worker is reported failed. The ``BUILD_ALONE`` assets, and any too big
    for the budget beside another, wait for the pool and are then built one at a time. ``record``: each build is watched (``recorded``), in a process that
    starts empty."""
    budget = memory_budget_mb()
    results: dict[str, BuildResult] = {}
    alone = [a for a in asset_ids if a in BUILD_ALONE or PEAK_MB.get(a, DEFAULT_PEAK_MB) * 2 > budget]
    pending = [a for a in asset_ids if a not in alone]
    unfinished: list[str] = []

    def submit(executor: ProcessPoolExecutor, asset_id: str) -> Future[BuildResult]:
        if record:
            return executor.submit(record_build, entry_of(asset_id), asset_id, seed, out_root, options)
        return executor.submit(timed_build, asset_id, seed, out_root, options)

    if pending:
        context = _pool_context() or multiprocessing.get_context("spawn")
        fresh = {} if context.get_start_method() == "fork" else {"max_tasks_per_child": 1}  # tests fork, which cannot recycle
        with ProcessPoolExecutor(max_workers=min(jobs, len(pending)), mp_context=context, **fresh) as executor:
            running: dict[Future[BuildResult], str] = {}
            while pending or running:
                in_use = sum(PEAK_MB.get(a, DEFAULT_PEAK_MB) for a in running.values())
                fits = [a for a in pending if not running or in_use + PEAK_MB.get(a, DEFAULT_PEAK_MB) <= budget]
                if fits and len(running) < jobs:
                    pending.remove(fits[0])
                    try:
                        running[submit(executor, fits[0])] = fits[0]
                        continue
                    except BrokenProcessPool:  # a worker died since the last look
                        unfinished.append(fits[0])
                done, _ = wait(running, return_when=FIRST_COMPLETED)
                for future in done:
                    asset_id = running.pop(future)
                    try:
                        results[asset_id] = future.result()
                    except BrokenProcessPool:
                        unfinished.append(asset_id)
                if unfinished:
                    # A dead worker breaks the pool: everything still running or waiting is built alone below.
                    for future, asset_id in running.items():
                        try:
                            results[asset_id] = future.result()
                        except BrokenProcessPool:
                            unfinished.append(asset_id)
                    unfinished += pending
                    pending, running = [], {}
    for asset_id in [a for a in asset_ids if a in unfinished or a in alone]:
        with ProcessPoolExecutor(max_workers=1, mp_context=multiprocessing.get_context("spawn") if record else _pool_context()) as single:
            try:
                results[asset_id] = submit(single, asset_id).result()
            except BrokenProcessPool:
                results[asset_id] = (None, WORKER_DIED, 0.0, 0)
    return [results[asset_id] for asset_id in asset_ids]


def _display(path: Path) -> str:
    try:
        return str(Path(path).resolve().relative_to(Path.cwd().resolve()))
    except ValueError:
        return str(path)


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    if args.command == "list":
        for asset_id in _buildable():
            print(asset_id)
        return EXIT_OK

    if args.command == "outline":
        return _outline(args.assets, args.out)
    if args.command == "docks":
        return _docks(args.assets, args.out)

    if args.command == "cockpit":
        return _cockpit(args.assets, args.out)

    if args.command == "pieces":
        return _wrong_numpy() or _pieces(args.assets, args.out)

    try:
        asset_ids = _resolve_ids(args.assets)
    except KeyError as exc:
        known = ", ".join(sorted(ASSETS)) or "(none)"
        print(
            f"error: unknown asset id(s): {', '.join(exc.args[0])}; known: {known}",
            file=sys.stderr,
        )
        return EXIT_USAGE

    if _wrong_numpy():
        return EXIT_USAGE

    options: dict[str, Any] = dict(args.option)

    workers = args.record or (args.jobs > 1 and len(asset_ids) > 1)
    if workers:
        results = _parallel(asset_ids, args.jobs, args.seed, args.out, options, args.record)
    else:
        results = (timed_build(asset_id, args.seed, args.out, options) for asset_id in asset_ids)

    failed = 0
    for asset_id, (outputs, error, elapsed, peak) in zip(asset_ids, results):
        if outputs is None:
            print(
                f"error: {asset_id} failed: {error}",
                file=sys.stderr,
            )
            failed += 1
            continue
        print(
            f"built {asset_id}: {outputs.summary}, {len(outputs.files)} files "
            f"-> {_display(outputs.out_dir)} ({elapsed:.1f}s{f', {peak} MB' if workers and peak else ''})"
        )
        for warning in outputs.warnings:
            print(f"  warning: {warning}", file=sys.stderr)
    return EXIT_BUILD_FAILED if failed else EXIT_OK


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Split the generator's unittest modules into CI shards.

Goal: keep every "python tests" job well under its timeout while guaranteeing that each
tools/procgen/tests/test_*.py module runs in exactly one shard, so a new test file is
never silently skipped.

Usage:
    python3 scripts/python_shards.py modules K [N]   # dotted module names of shard K (1..N), one per line (N defaults to SHARDS)
    python3 scripts/python_shards.py matrix          # JSON list of shard numbers, for the workflow's matrix
    python3 scripts/python_shards.py plan [N]        # every shard with its estimated time
    python3 scripts/python_shards.py check [N]       # exit 1 unless the shards cover every module exactly once

SHARDS is the only place the CI shard count lives; the workflow reads it through `matrix`. `scripts/run_tests.sh --jobs N`
passes its own N to split the tests over the processes of one machine.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS_DIR = ROOT / "tools" / "procgen" / "tests"
PACKAGE = "tools.procgen.tests"

# Seconds per module on a CI runner: each module's last result line to the previous module's (the first from the shard's start)
# in the logs of the six Python shards of CI run 47686498745 (M9-T32, commit 8ff815b6). Only the modules that take 10 s or more
# need an entry; the balance is a heuristic, coverage never depends on it. A module with no entry counts as DEFAULT_WEIGHT (the
# measured mean of the small modules, 2.2 s, rounded up). Modules whose reference checks skip on CI run longer locally.
WEIGHTS: dict[str, float] = {
    "test_ea_asimov": 1052,  # M9-T32 R11: scaled by its local time after the cut (800 to 749 s)
    "test_saturn_family": 457,  # M9-T32 R13: two variants built twice, not five (386 to 324 s)
    "test_ea_omega_modules": 356,
    "test_ea_omega_build": 328,
    "test_station_sections": 282,
    "test_babylon5_station": 279,
    "test_ea_hyperion": 265,
    "test_station_ref_points": 400,  # M10-T139: these two as measured on oscar; CI builds their asset since then
    "test_babylon5_station_ref": 120,
    "test_raider_strike_carrier_stl": 405,  # M10-T148: as measured on oscar
    "test_starfury_aurora": 170,  # the default build and a second one for the seed tests
    "test_ea_omega_looks": 256,
    "test_ea_shuttles": 187,  # M9-T32 R12: no seed-7 build (local 104 to 82 s)
    "test_textured_hulls": 235,
    "test_organic_test_hull": 220,
    "test_ea_nova": 219,
    "test_skylark_transport": 163,  # M9-T32 R12 (140 to 110 s)
    "test_centauri_brezebel": 141,  # M9-T32 R12 (170 to 133 s)
    "test_brakiri_bokmai": 148,  # M9-T32 R12 (114 to 105 s)
    "test_textured_mesh": 157,
    "test_station_hardpoints": 130,
    "test_raider_fighter": 79,  # M9-T32 R12 (195 to 122 s)
    "test_b5_interior": 118,
    "test_seams": 83,
    "test_centauri_brezebel_recipe": 68,
    "test_centauri_minbari_craft": 67,
    "test_starfury_hardpoints": 57,  # its own default build when no other Starfury module shares the shard
    "test_ea_work_ships": 29,  # M9-T32 R12 (62 to 30 s)
    "test_capital_test_cruiser": 45,
    "test_skylark_recipe": 44,
    "test_asteroids": 41,
    "test_jumpgate": 34,
    "test_far_mesh": 30,
    "test_ea_shuttle_recipe": 29,
    "test_ea_atmo_shuttle_recipe": 28,
    "test_cargo_pod_craft": 26,
    "test_planet": 20,
    "test_glyphs": 19,
    "test_drazi_sky_serpent": 18,
    "test_brakiri_bokmai_recipe": 17,
    "test_narn_transport": 12,  # M9-T32 R12 (18 to 13 s)
    "test_sky_default": 16,
    "test_raider_strike_carrier": 15,
    "test_ea_thunderbolt": 13,
    "test_minbari_nial": 11,
    "test_narn_transport_recipe": 11,
    "test_station_sealed": 11,
    "test_maintenance_bot": 10,
}
DEFAULT_WEIGHT = 3.0

# Six shards: the suite grew to about 95 minutes of tests (the Omega's alone about 15), and shard 4 of five hit the 25-minute
# job limit (2026-11-30), so each shard now carries about 16 minutes.
SHARDS = 6


def discover() -> list[str]:
    """Every test module name, sorted, found the way `unittest discover` finds them."""
    return sorted(p.stem for p in TESTS_DIR.glob("test*.py"))


def on_disk() -> list[str]:
    """Every test module under the tests folder, subfolders too, as a dotted name relative to it (the folder's own are bare)."""
    out = []
    for p in TESTS_DIR.rglob("test*.py"):
        if "__pycache__" not in p.parts:
            out.append(".".join(p.relative_to(TESTS_DIR).with_suffix("").parts))
    return sorted(out)


def assign(modules: list[str], shards: int) -> list[list[str]]:
    """Heaviest module first onto the lightest shard; ties break by name, so the split is deterministic."""
    ordered = sorted(modules, key=lambda m: (-WEIGHTS.get(m, DEFAULT_WEIGHT), m))
    buckets: list[list[str]] = [[] for _ in range(shards)]
    loads = [0.0] * shards
    for module in ordered:
        lightest = min(range(shards), key=lambda i: (loads[i], i))
        buckets[lightest].append(module)
        loads[lightest] += WEIGHTS.get(module, DEFAULT_WEIGHT)
    return [sorted(b) for b in buckets]


def load(bucket: list[str]) -> float:
    return sum(WEIGHTS.get(m, DEFAULT_WEIGHT) for m in bucket)


def problems(modules: list[str], buckets: list[list[str]]) -> list[str]:
    """Empty when the buckets hold every module exactly once."""
    seen: dict[str, int] = {}
    for bucket in buckets:
        for module in bucket:
            seen[module] = seen.get(module, 0) + 1
    out = [f"{m} runs in no shard" for m in modules if m not in seen]
    out += [f"{m} runs in {n} shards" for m, n in sorted(seen.items()) if n != 1]
    out += [f"{m} is not a test module" for m in sorted(seen) if m not in modules]
    return out


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    modules_cmd = sub.add_parser("modules")
    modules_cmd.add_argument("shard", type=int, help="1..N")
    modules_cmd.add_argument("shards", type=int, nargs="?", default=SHARDS, help="shard count N (default SHARDS)")
    sub.add_parser("matrix")
    for name in ("plan", "check"):
        sub.add_parser(name).add_argument("shards", type=int, nargs="?", default=SHARDS)
    args = parser.parse_args(argv)

    if args.cmd == "matrix":
        print(json.dumps(list(range(1, SHARDS + 1))))
        return 0

    if args.shards < 1:
        print(f"shard count {args.shards} must be at least 1", file=sys.stderr)
        return 2
    modules = discover()
    if not modules:
        print(f"no test modules under {TESTS_DIR}", file=sys.stderr)
        return 1
    buckets = assign(modules, args.shards)

    if args.cmd == "modules":
        if not 1 <= args.shard <= args.shards:
            print(f"shard {args.shard} out of range 1..{args.shards}", file=sys.stderr)
            return 2
        for module in buckets[args.shard - 1]:
            print(f"{PACKAGE}.{module}")
        return 0

    if args.cmd == "plan":
        for i, bucket in enumerate(buckets, 1):
            print(f"shard {i}/{args.shards}: ~{load(bucket):.0f}s, {len(bucket)} modules")
            for module in bucket:
                print(f"    {module}  ({WEIGHTS.get(module, DEFAULT_WEIGHT):.0f}s)")
        return 0

    # Checked against the folder itself, not the list the shards were made from, so a module `discover` misses (a subfolder's)
    # is caught as running in no shard.
    found = problems(on_disk(), buckets)
    for line in found:
        print(f"python_shards: {line}", file=sys.stderr)
    if not found:
        print(f"python_shards: {len(on_disk())} modules, each in exactly one of {args.shards} shards")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

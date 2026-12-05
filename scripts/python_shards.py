#!/usr/bin/env python3
"""Split the generator's unittest modules into CI shards.

Goal: keep every "python tests" job well under its timeout while guaranteeing that each
tools/procgen/tests/test_*.py module runs in exactly one shard, so a new test file is
never silently skipped.

Usage:
    python3 scripts/python_shards.py modules K   # dotted module names of shard K (1..SHARDS), one per line
    python3 scripts/python_shards.py matrix      # JSON list of shard numbers, for the workflow's matrix
    python3 scripts/python_shards.py plan        # every shard with its estimated time
    python3 scripts/python_shards.py check       # exit 1 unless the shards cover every module exactly once

SHARDS is the only place the shard count lives; the workflow reads it through `matrix`.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS_DIR = ROOT / "tools" / "procgen" / "tests"
PACKAGE = "tools.procgen.tests"

# Rough seconds per module on a CI runner, measured from the run log of 2026-11-30 (run 46350899150; the Omega's tests grew to
# 15 minutes and ran shard 4 past its limit). Only the heavy modules need an entry; the balance is a heuristic, coverage never
# depends on it. A module with no entry counts as DEFAULT_WEIGHT, so a new heavy test file lands somewhere sensible even before
# someone adds it here.
WEIGHTS: dict[str, float] = {
    "test_ea_omega_build": 315,  # M10-T68: the Omega in three files, local times (one file took 10.3 min, 2026-12-03)
    "test_ea_omega_looks": 200,
    "test_ea_omega_modules": 150,  # 155 s with the Agamemnon section tests, which CI skips
    "test_saturn_family": 440,
    "test_cockpit": 375,
    "test_babylon5_station": 290,
    "test_ea_asimov": 280,
    "test_station_sections": 280,
    "test_color": 260,
    "test_textured_hulls": 235,
    "test_textured_mesh": 205,
    "test_minbari_nial": 200,
    "test_starfury_aurora": 190,
    "test_ea_craft_bay_clearance": 180,
    "test_raider_fighter": 170,
    "test_coplanar_overlaps": 155,
    "test_station_hardpoints": 140,
    "test_ea_hyperion": 110,
    "test_b5_interior": 100,
    "test_organic_test_hull": 92,
    "test_ea_nova": 50,
    "test_capital_loadouts": 45,
    "test_jumpgate": 43,
    "test_skylark_transport": 140,  # M10-T97: measured off the reference, built twice (137 s locally, 2026-12-04)
    "test_skylark_recipe": 40,  # its reference checks skip on CI
    "test_narn_transport": 28,
    "test_cli": 28,
    "test_planet": 27,
    "test_cargo_pod_craft": 26,
    "test_drazi_sky_serpent": 25,
    "test_ea_work_ships": 23,
    "test_centauri_brezebel": 100,  # M10-T97: rebuilt from its reference's shells (99 s locally, 2026-12-04)
    "test_centauri_brezebel_recipe": 30,  # its reference checks skip on CI
    "test_raider_strike_carrier": 22,
    "test_station_sealed": 21,
    "test_parallel_build": 21,
    "test_capital_test_cruiser": 19,
    "test_glyphs": 18,
    "test_brakiri_bokmai": 18,
    "test_centauri_minbari_craft": 17,
}
DEFAULT_WEIGHT = 10.0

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
    sub.add_parser("modules").add_argument("shard", type=int, help="1..SHARDS")
    sub.add_parser("matrix")
    sub.add_parser("plan")
    sub.add_parser("check")
    args = parser.parse_args(argv)

    if args.cmd == "matrix":
        print(json.dumps(list(range(1, SHARDS + 1))))
        return 0

    modules = discover()
    if not modules:
        print(f"no test modules under {TESTS_DIR}", file=sys.stderr)
        return 1
    buckets = assign(modules, SHARDS)

    if args.cmd == "modules":
        if not 1 <= args.shard <= SHARDS:
            print(f"shard {args.shard} out of range 1..{SHARDS}", file=sys.stderr)
            return 2
        for module in buckets[args.shard - 1]:
            print(f"{PACKAGE}.{module}")
        return 0

    if args.cmd == "plan":
        for i, bucket in enumerate(buckets, 1):
            print(f"shard {i}/{SHARDS}: ~{load(bucket):.0f}s, {len(bucket)} modules")
            for module in bucket:
                print(f"    {module}  ({WEIGHTS.get(module, DEFAULT_WEIGHT):.0f}s)")
        return 0

    # Checked against the folder itself, not the list the shards were made from, so a module `discover` misses (a subfolder's)
    # is caught as running in no shard.
    found = problems(on_disk(), buckets)
    for line in found:
        print(f"python_shards: {line}", file=sys.stderr)
    if not found:
        print(f"python_shards: {len(on_disk())} modules, each in exactly one of {SHARDS} shards")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

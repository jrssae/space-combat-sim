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

# Seconds per module on a CI runner, never a local time: this machine's differ by up to four times either way. Each is the
# median of CI runs 50719833465, 50738035906 and 51173032527 (2026-12-21 and 22), read from the job logs: a module's last
# result line less the previous module's (the first from the shard's start). Only the modules that take 10 s or more need an
# entry; the balance is a heuristic, coverage never depends on it. A module with no entry counts as DEFAULT_WEIGHT. Modules
# whose reference checks skip on CI run longer locally.
WEIGHTS: dict[str, float] = {
    "test_ea_asimov": 1067,
    "test_saturn_family": 724,
    "test_ea_mining_transport": 600,  # from a busy desktop, until it has run on CI
    "test_raider_strike_carrier": 439,
    "test_ea_omega_build": 396,
    "test_station_ref_flicker": 336,
    "test_centauri_vorchan": 283,
    "test_ea_omega_looks": 261,
    "test_ea_hyperion": 249,
    "test_skylark_transport": 246,
    "test_babylon5_station_ref": 220,
    "test_raider_fighter": 202,
    "test_starfury_aurora": 202,
    "test_ea_thunderbolt": 200,  # estimated, until it has run on CI
    "test_textured_hulls": 198,
    "test_ea_nova": 196,
    "test_ea_omega_modules": 181,
    "test_minbari_sharlin": 400,  # this and its layout from a busy desktop, until they have run on CI
    "test_minbari_sharlin_layout": 110,
    "test_isa_whitestar": 300,  # from a busy desktop too
    "test_isa_victory": 400,  # this and its layout estimated from the Sharlin's, until they have run on CI
    "test_isa_victory_layout": 90,
    "test_shadow_battlecrab": 200,
    "test_drakh_raider": 200,
    "test_drazi_sunhawk": 200,
    "test_drazi_warbird": 200,
    "test_ea_warlock": 400,  # from a busy desktop as well
    "test_isa_whitestar_door": 300,  # and this, which shares the build above when both run in one shard
    "test_narn_gquan": 200,
    "test_ea_explorer": 300,
    "test_drazi_stormfalcon": 200,
    "test_drakh_carrier": 600,  # a first guess, from a busy desktop
    "test_centauri_primus": 170,  # this and the next estimated from the Nova's, until they have run on CI
    "test_centauri_primus_layout": 60,
    "test_centauri_brezebel": 220,  # with its bridge; this and the cabins from a busy desktop
    "test_organic_test_hull": 155,
    "test_brakiri_bokmai": 149,
    "test_ea_shuttles": 145,
    "test_textured_mesh": 114,
    "test_brakiri_avioki": 109,
    "test_ea_thunderbolt_far": 100,  # estimated
    "test_ea_thunderbolt_paint": 100,  # estimated
    "test_starfury_hardpoints": 80,
    "test_station_ref_points": 80,
    "test_seams": 69,
    "test_centauri_brezebel_recipe": 65,
    "test_centauri_cabins": 45,
    "test_ea_work_ships": 64,
    "test_ea_cockpits": 130,
    "test_asteroids": 55,
    "test_skylark_recipe": 55,
    "test_capital_test_cruiser": 50,
    "test_wait_scripts": 50,
    "test_ea_atmo_shuttle_recipe": 42,
    "test_far_mesh": 42,
    "test_centauri_minbari_craft": 36,
    "test_jumpgate": 34,
    "test_grid_turrets": 31,
    "test_station_ref_grid_bays": 30,
    "test_ea_shuttle_recipe": 29,
    "test_glyphs": 23,
    "test_cargo_pod_craft": 21,
    "test_narn_transport": 21,
    "test_asset_parts": 21,  # estimated, until it has run on CI
    "test_planet": 21,
    "test_brakiri_falkosi": 45,
    "test_vorlon_fighter": 150,  # estimated, until it has run on CI
    "test_shadow_fighter": 60,  # estimated, until it has run on CI
    "test_shadow_scout": 60,  # estimated, until it has run on CI
    "test_drazi_sky_serpent": 120,  # bakes its cabin's light twice; from a busy desktop, until it has run on CI
    "test_brakiri_bokmai_recipe": 19,
    "test_station_ref_cobra": 18,
    "test_ea_panama_recipe": 17,
    "test_sky_default": 16,
    "test_tests_for": 13,
    "test_centauri_sentri": 190,  # rebuilt from its model; from a busy desktop, until it has run on CI
    "test_minbari_nial": 300,  # rebuilt from its model; from a busy desktop, until it has run on CI
    "test_textures": 11,
    "test_sfx_combat": 10,
}
DEFAULT_WEIGHT = 3.0

# Six shards: the suite grew to about 95 minutes of tests (the Omega's alone about 15), and shard 4 of five hit the 25-minute
# job limit (2026-11-30). The limit is 40 now and each shard carries about 21 minutes, 26 on a slow runner.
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

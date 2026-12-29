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

# Seconds per module on a CI runner, never a local time: this machine's differ by up to four times either way. Each is from CI
# run 51849706365 (2026-12-25), read from the job logs: a module's last result line less the previous module's (the first from
# the shard's start). Only the modules that take 10 s or more need an entry, but those do: two without one, 10 minutes together,
# pushed a shard over its limit. A module with no entry counts as DEFAULT_WEIGHT. Coverage never depends on the balance.
# Modules whose reference checks skip on CI run longer locally.
WEIGHTS: dict[str, float] = {
    "test_vorlon_destroyer": 15,
    "test_vorlon_heavy_cruiser": 20,
    "test_saturn_family": 832,
    "test_ea_omega_build": 602,
    "test_ea_mining_transport": 537,
    "test_ea_asteroid_base": 240,  # from a local run
    "test_ea_earthforce_one": 100,
    "test_minbari_sharlin": 483,
    "test_station_ref_flicker": 460,
    "test_saturn_cargo": 331,
    "test_raider_strike_carrier": 330,
    "test_centauri_brezebel": 305,
    "test_babylon5_station_ref": 282,
    "test_raider_fighter": 277,
    "test_ea_asimov": 274,
    "test_beam_muzzles": 267,
    "test_ea_shuttles": 261,
    "test_brakiri_bokmai": 252,
    "test_ea_omega_looks": 246,
    "test_narn_jastat": 240,  # from a desktop, until it has run on CI
    "test_skylark_transport": 231,
    "test_isa_victory": 230,
    "test_ea_nova": 223,
    "test_shadow_battlecrab": 223,
    "test_saturn_bait": 220,  # an estimate until it has run on CI: one variant's share of `test_saturn_family`
    "test_centauri_vorchan": 221,
    "test_ea_explorer": 218,
    "test_textured_hulls": 207,
    "test_isa_whitestar_door": 204,
    "test_drakh_carrier": 197,
    "test_ea_omega_modules": 187,
    "test_textured_mesh": 187,
    "test_ea_warlock": 185,
    "test_starfury_aurora": 183,
    "test_centauri_minbari_craft": 175,
    "test_centauri_station": 500,  # from a desktop, until it has run on CI
    "test_vree_xill": 150,  # from a desktop, until it has run on CI
    "test_drazi_stormfalcon": 144,
    "test_organic_test_hull": 141,
    "test_isa_whitestar": 134,
    "test_narn_jadul": 400,  # from a desktop, until it has run on CI
    "test_centauri_primus_driver": 145,  # from a desktop, until it has run on CI
    "test_centauri_blockade_platform": 120,  # from a desktop, until it has run on CI
    "test_ea_aegis": 150,  # from a desktop, until it has run on CI
    "test_narn_defense_platform": 125,  # from a desktop, until it has run on CI
    "test_centauri_primus": 132,
    "test_narn_gquan": 126,
    "test_drazi_warbird": 125,
    "test_centauri_brezebel_recipe": 118,
    "test_narn_transport": 118,
    "test_ea_hyperion": 97,
    "test_brakiri_avioki": 96,
    "test_varn_exile": 96,  # from a local run
    "test_ea_cockpits": 95,
    "test_minbari_nial": 94,
    "test_minbari_sharlin_layout": 94,
    "test_io_transfer_station": 250,  # from a desktop, until it has run on CI
    "test_minbari_sharlin_door": 65,  # from a local run
    "test_drazi_sunhawk": 85,
    "test_station_ref_points": 84,
    "test_ea_hyperion_flicker": 83,
    "test_ea_work_ships": 82,
    "test_starfury_hardpoints": 80,  # alone; next to nothing in a shard with `test_starfury_aurora`, whose build it shares
    "test_cockpit_views": 75,
    "test_loose_pieces": 50,  # from a desktop, until it has run on CI
    "test_far_mesh": 68,
    "test_skylark_recipe": 68,
    "test_vorlon_fighter": 61,
    "test_drakh_raider": 60,
    "test_shadow_fighter": 60,  # estimated, until it has run on CI
    "test_shadow_scout": 60,  # estimated, until it has run on CI
    "test_ea_thunderbolt_far": 56,
    "test_centauri_sentri": 51,
    "test_centauri_primus_driver_layout": 60,  # from a desktop, until it has run on CI
    "test_centauri_primus_layout": 48,
    "test_wait_scripts": 47,
    "test_ea_atmo_shuttle_recipe": 45,
    "test_ea_thunderbolt": 44,
    "test_ea_survey_shuttle": 44,
    "test_asteroids": 43,
    "test_seams": 43,
    "test_narn_frazi": 38,
    "test_narn_transport_recipe": 38,
    "test_isa_victory_layout": 36,
    "test_brakiri_falkosi": 35,
    "test_capital_test_cruiser": 34,
    "test_station_ref_grid_bays": 30,  # estimated, until it has run on CI
    "test_vorlon_destroyer": 60,  # estimated from the Vorlon fighter's, until it has run on CI
    "test_ea_shuttle_recipe": 28,
    "test_planet": 28,
    "test_jumpgate": 26,
    "test_glyphs": 24,
    "test_grid_turrets": 24,
    "test_minbari_flyer_cockpit": 24,
    "test_brakiri_bokmai_recipe": 22,
    "test_sky_default": 22,
    "test_cargo_pod_craft": 20,
    "test_engine_light": 19,
    "test_station_ref_cobra": 19,
    "test_ea_thunderbolt_paint": 18,
    "test_textures": 18,
    "test_drazi_sky_serpent": 16,
    "test_ea_panama_recipe": 15,
    "test_minbari_flyer_lock": 15,
    "test_asset_parts": 14,
    "test_tests_for": 14,
    "test_maintenance_bot": 13,
    "test_hull_controls": 12,
    "test_parallel_build": 11,
    "test_app_icon": 10,
}
DEFAULT_WEIGHT = 3.0

# Eight shards: the suite takes about 200 minutes of runner time, and with six one of them hit the 40-minute job limit
# of then (2026-12-25). Each carries about 25 minutes now, up to twice that on a slow runner (limit 60).
SHARDS = 8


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

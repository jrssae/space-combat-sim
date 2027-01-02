#!/usr/bin/env python3
"""Build the generated assets in parts on CI, and only the ones whose inputs have changed.

Every asset CI builds carries a record of what its build read (tools/procgen/recorded.py). `plan` holds the records of the last
joined assets against the checkout and splits the assets that need a build over PARTS runners; `join` puts the parts' assets among
the ones kept, and fails unless every asset is there with a record that holds and the very files it names.

Usage:
    python3 scripts/asset_parts.py plan [--all] [--out DIR]    # `name=value` lines for $GITHUB_OUTPUT; the reasons on stderr
    python3 scripts/asset_parts.py join --parts DIR [--out DIR]
                                                    # DIR holds what the parts built; prints the joined assets' `key=` line
    python3 scripts/asset_parts.py update [--out DIR]          # plan, build and join on this one machine
    python3 scripts/asset_parts.py show                        # the split of a build from nothing, with its estimated times
    python3 scripts/asset_parts.py check                       # exit 1 unless every asset is in exactly one part

--all builds every asset, kept or not: `join` then fails if one whose record still held came out in other bytes, because its record
misses an input or its build is not deterministic. A plain scripts/gen_assets.sh uses none of this.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
from collections.abc import Iterable
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from tools.procgen import recorded  # noqa: E402
from tools.procgen.assets import ASSETS, BUILD_ALONE, DEFAULT_PEAK_MB, PEAK_MB  # noqa: E402

OUT = ROOT / "assets" / "generated"
KEY_PREFIX = "assets-Linux-py3.12-"  # the workflows restore by it

# Seconds per asset on a CI runner, from the slower of two (run 51490225601, 2026-12-24, four builds at once; a faster runner took
# three quarters of them). Only the balance depends on these: an asset with no entry counts as DEFAULT_SECONDS, about a new hull's.
# The parts' logs give new ones ("built ..."). The Victory's, the Centauri station's, the Sharlin's, the White Star's, the battlecrabs', the G'Quan's, the Sentri's, the Explorer's, the Stormfalcon's, the Warlock's, the Drakh carrier's and the stations' and platforms' are estimates from desktop builds until then.
SECONDS: dict[str, float] = {
    "babylon5_station_ref": 1247, "isa_victory": 1000, "drakh_carrier": 900, "ea_warlock": 800, "minbari_sharlin": 900, "isa_whitestar": 800, "shadow_battlecrab": 600, "shadow_battlecrab_1500": 600, "shadow_battlecrab_2000": 600, "ea_omega": 532, "narn_gquan": 520, "narn_jadul": 900, "narn_jastat": 700, "ea_asteroid_base": 600, "ea_asteroid_colony": 550, "ea_explorer": 700, "vree_xill": 900, "drazi_stormfalcon": 500, "centauri_vorchan": 517, "centauri_vorchan_ii": 515, "ea_asimov": 441, "io_transfer_station": 600, "ea_mining_transport": 900,
    "brakiri_avioki": 347, "centauri_station": 400, "varn_exile": 560, "asteroids": 317, "raider_strike_carrier": 289, "centauri_primus": 277, "centauri_primus_driver": 330, "ea_nova": 274, "ea_hyperion": 249, "ea_hyperion_dome_small": 10, "ea_hyperion_dome_deck": 10, "ea_hyperion_dome_flank": 10, "ea_omega_turret_r": 10, "ea_omega_turret_l": 10,
    "saturn_3_freighter": 214, "saturn_8_tanker": 195, "ea_thunderbolt": 181, "saturn_4_tanker": 177, "saturn_4_transport": 162, "saturn_4_bait": 170,
    "ea_shuttle": 159, "ea_earthforce_one": 300, "ea_survey_shuttle": 210, "saturn_8_transport": 158, "narn_frazi": 150, "raider_fighter": 143, "ea_panama": 120, "skylark_transport": 118,
    "brakiri_bokmai": 116, "drazi_sky_serpent": 112, "starfury_aurora": 110, "centauri_brezebel": 145, "organic_test_hull": 103,
    "minbari_nial": 190, "centauri_sentri": 200, "brakiri_falkosi": 100, "drakh_raider": 300, "drazi_sunhawk": 300, "drazi_warbird": 300, "vorlon_fighter": 130, "vorlon_destroyer": 130, "vorlon_heavy_cruiser": 200, "shadow_fighter": 130, "shadow_scout": 300, "capital_test_cruiser": 75, "ea_atmo_shuttle": 70, "minbari_flyer": 51,
    "centauri_shuttle": 65, "centauri_blockade_platform": 150, "centauri_blockade_platform_ring": 15, "ea_aegis": 420, "ea_aegis_pod": 20, "ea_aegis_turret": 15, "narn_defense_platform": 150, "narn_defense_platform_guns": 60, "isa_victory_turret": 45, "narn_jadul_turret": 30, "narn_jastat_turret": 20, "ea_construction_tender": 44, "gamma_leporis_ii": 41, "epsilon_iii": 39, "narn_transport": 37, "jumpgate": 31,
    "ea_nova_interceptor_pair": 30, "ea_nova_swivel_pair": 30, "ea_nova_hangar_pair": 30, "cargo_pod_craft": 18,
    "saturn_bait_pod_turret": 20, "saturn_bait_interceptor": 12, "grid_ramp_deck": 8, "grid_rapid_gun": 15, "grid_small_turret": 14, "grid_interceptor_battery": 13, "sky_default": 12, "grid_heavy_cannon": 12,
    "grid_interceptor_turret": 12, "grid_heavy_turret": 11, "maintenance_bot": 11, "centauri_primus_big_turret": 9,
    "centauri_primus_small_turret": 9, "drakh_carrier_pod_bow": 20, "drakh_carrier_pod_stern_lower": 20, "drakh_carrier_pod_stern_upper": 20,
    "ea_warlock_big_turret": 20, "ea_warlock_torpedo": 5, "ea_asteroid_base_turret": 10, "ea_asteroid_colony_turret": 10, "ea_warlock_small_turret_l": 15, "ea_warlock_small_turret_r": 15, "nav_buoy": 4, "app_icon": 3, "sfx_combat": 2, "docking_collar": 1, "space_mines": 1, "sfx_picks": 3, "sfx_ui": 1,
}  # fmt: skip
DEFAULT_SECONDS = 300.0

# The station takes one runner about 20 minutes whatever the count. Eight parts held until nine new capital hulls came at once, which left
# every part at 26 minutes; the count grows with the hulls, so that every part stays under the aim of 22.
PARTS = 16
JOBS = 4  # builds at once on a runner, as scripts/gen_assets.sh
SPEEDUP = 3.5  # what four builds at once gain on a runner's four threads
BUDGET_MB = 12000  # PROCGEN_MEM_MB in the workflows


def seconds(asset_id: str) -> float:
    return SECONDS.get(asset_id, DEFAULT_SECONDS)


def cost(part: Iterable[str]) -> float:
    """About how long a runner takes for a part: the builds that need its memory one after another, the others side by side."""
    alone = pooled = longest = 0.0
    for asset_id in part:
        if asset_id in BUILD_ALONE or PEAK_MB.get(asset_id, DEFAULT_PEAK_MB) * 2 > BUDGET_MB:
            alone += seconds(asset_id)
        else:
            pooled += seconds(asset_id)
            longest = max(longest, seconds(asset_id))
    return alone + max(longest, pooled / SPEEDUP)


def assign(asset_ids: Iterable[str], parts: int = PARTS) -> list[list[str]]:
    """The slowest asset first into the part that is then done soonest; ties go to the emptier part, so the split is always the
    same and few assets each get a runner of their own."""
    ordered = sorted(asset_ids, key=lambda a: (-seconds(a), a))
    out: list[list[str]] = [[] for _ in range(min(parts, len(ordered)))]
    for asset_id in ordered:
        best = min(range(len(out)), key=lambda i: (cost([*out[i], asset_id]), len(out[i]), i))
        out[best].append(asset_id)
    return [sorted(part) for part in out]


def problems(asset_ids: Iterable[str], parts: list[list[str]]) -> list[str]:
    """Empty when the parts hold every asset exactly once."""
    wanted, placed = set(asset_ids), [a for part in parts for a in part]
    out = [f"{a} is in no part" for a in sorted(wanted - set(placed))]
    out += [f"{a} is in {placed.count(a)} parts" for a in sorted(set(placed)) if placed.count(a) != 1]
    return out + [f"{a} is not an asset" for a in sorted(set(placed) - wanted)]


def say(text: str) -> None:
    print(text, file=sys.stderr)


def stale(out: Path, every: bool = False) -> list[str]:
    """The assets to build, each with its reason on stderr."""
    ids = []
    for asset_id in sorted(ASSETS):
        why = recorded.changes(recorded.read_record(out, asset_id), asset_id)
        if why or every:
            ids.append(asset_id)
            say(f"build {asset_id}: {', '.join(why[:4]) or 'asked for'}{f' and {len(why) - 4} more' if len(why) > 4 else ''}")
    say(f"{len(ids)} of {len(ASSETS)} assets to build")
    return ids


def leftovers(out: Path) -> list[str]:
    """What lies among the assets and is none (an asset taken out of the registry)."""
    return sorted(p.name for p in out.iterdir() if p.name != recorded.RECORDS and p.name not in ASSETS) if out.is_dir() else []


def plan(out: Path, every: bool) -> int:
    ids = stale(out, every)
    parts = assign(ids)
    wrong = problems(ids, parts)
    for line in wrong:
        say(f"error: {line}")
    matrix = []
    for number, part in enumerate(parts, 1):
        say(f"part {number}: about {cost(part):.0f} s: {' '.join(part)}")
        matrix.append({"number": number, "assets": " ".join(part)})
    # A matrix may not be empty, and a skipped job would skip every job after it: with nothing to build one part does nothing.
    print(f"parts={json.dumps(matrix or [{'number': 0, 'assets': ''}])}")
    print(f"count={len(ids)}")
    print(f"changed={'true' if ids or leftovers(out) else 'false'}")
    return 1 if wrong else 0


def key(out: Path) -> str:
    """The joined assets' cache key, made of every asset's inputs and outputs: the same assets always have the same key."""
    whole = hashlib.sha256()
    for asset_id in sorted(ASSETS):
        record = recorded.read_record(out, asset_id) or {}
        kept = {name: record.get(name) for name in ("asset", "entry", "environment", "seed", "options", "inputs", "outputs")}
        whole.update(json.dumps(kept, sort_keys=True).encode())
    return KEY_PREFIX + whole.hexdigest()


def join(out: Path, parts: Path | None) -> int:
    """Move the assets under ``parts`` into ``out`` and check the whole; nothing is good until every asset is."""
    errors, same, other = [], 0, []
    out.mkdir(parents=True, exist_ok=True)
    for name in leftovers(out):
        say(f"removed {name}: not an asset any more")
        shutil.rmtree(out / name) if (out / name).is_dir() else (out / name).unlink()
    built = sorted(p.name for p in parts.iterdir() if p.name != recorded.RECORDS) if parts is not None and parts.is_dir() else []
    for asset_id in built:
        if asset_id not in ASSETS:
            errors.append(f"{asset_id}: a part built it, but it is not an asset")
            continue
        if (out / asset_id).is_dir():
            before, now = recorded.output_digests(out / asset_id), recorded.output_digests(parts / asset_id)
            if before == now:
                same += 1
            else:
                other.append(asset_id)
                if recorded.fresh(out, asset_id):
                    differs = sorted(n for n in before.keys() | now.keys() if before.get(n) != now.get(n))
                    errors.append(f"{asset_id}: its inputs are the same, its bytes are not ({', '.join(differs[:5])}): its record misses "
                                  "an input, or its build is not deterministic")
            shutil.rmtree(out / asset_id)
        record = recorded.record_path(out, asset_id)
        record.unlink(missing_ok=True)
        shutil.move(parts / asset_id, out / asset_id)
        if recorded.record_path(parts, asset_id).is_file():
            record.parent.mkdir(exist_ok=True)
            shutil.move(recorded.record_path(parts, asset_id), record)
    for asset_id in sorted(ASSETS):
        record = recorded.read_record(out, asset_id)
        if not (out / asset_id).is_dir():
            errors.append(f"{asset_id}: missing")
            continue
        if why := recorded.changes(record, asset_id):
            errors.append(f"{asset_id}: not built from this checkout ({', '.join(why[:4])})")
            continue
        now = recorded.output_digests(out / asset_id)
        if now != record["outputs"]:
            errors.append(f"{asset_id}: its files are not the ones its record names")
        total = hashlib.sha256(json.dumps(now, sort_keys=True).encode()).hexdigest()
        say(f"{asset_id}: {total[:16]}, {'built' if asset_id in built else 'kept'}, {record['seconds']} s, {record['peak_mb']} MB")
    if built:
        say(f"{len(built)} built: {same} in the same bytes as before, {len(other)} in others{': ' if other else ''}{' '.join(other)}")
    for line in errors:
        say(f"error: {line}")
    if errors:
        return 1
    print(f"key={key(out)}")
    return 0


def update(out: Path) -> int:
    ids = stale(out)
    if ids:
        command = [sys.executable, "-m", "tools.procgen", "build", *ids, "--record", "--jobs", str(JOBS), "--out", str(out)]
        code = subprocess.run(command, cwd=ROOT, check=False, stdout=sys.stderr).returncode
        if code:
            return code
    return join(out, None)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    for name in ("plan", "join", "update"):
        command = sub.add_parser(name)
        command.add_argument("--out", type=Path, default=OUT)
        if name == "plan":
            command.add_argument("--all", action="store_true")
        if name == "join":
            command.add_argument("--parts", type=Path, required=True)
    sub.add_parser("show")
    sub.add_parser("check")
    args = parser.parse_args(argv)
    if args.cmd == "plan":
        return plan(args.out, args.all)
    if args.cmd == "join":
        return join(args.out, args.parts)
    if args.cmd == "update":
        return update(args.out)
    parts = assign(ASSETS)
    found = problems(ASSETS, parts)
    for line in found:
        say(f"asset_parts: {line}")
    if args.cmd == "show":
        for number, part in enumerate(parts, 1):
            print(f"part {number}/{len(parts)}: ~{cost(part):.0f} s: {' '.join(part)}")
    elif not found:
        print(f"asset_parts: {len(ASSETS)} assets, each in exactly one of {len(parts)} parts")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""Split the GUT test files into CI shards.

Goal: keep every "test (GUT shard K)" job well under its 40-minute GUT timeout (scripts/run_tests.sh) while guaranteeing that
each tests/**/test_*.gd file runs in exactly one shard, so a new test file is never silently skipped. A plain "every Nth file"
split let one new file move a slow test into another shard and push it past the timeout (M7-T43); weighting by measured time
keeps the shards level whatever gets added.

Usage:
    python3 scripts/gut_shards.py files K [N]   # res:// paths of shard K, comma-separated, for GUT's -gtest (N defaults to SHARDS)
    python3 scripts/gut_shards.py matrix        # JSON list of shard numbers, for the workflow's matrix
    python3 scripts/gut_shards.py plan [N]      # every shard with its estimated time
    python3 scripts/gut_shards.py check [N]     # exit 1 unless the shards cover every test file exactly once
    python3 scripts/gut_shards.py files K N --no-wall-clock   # shard K of N without the wall-clock files (run_tests.sh --jobs)
    python3 scripts/gut_shards.py wall-clock    # the wall-clock files, comma-separated, which --jobs runs alone afterwards

SHARDS is the only place the shard count lives; the workflow reads it through `matrix`. The balance files
(tests/balance_suite.txt) are ordinary test files here: they gate only their balance tests, and the rest of them runs in
whichever shard they land in, exactly as in the unsharded run.
"""

from __future__ import annotations

import argparse
import functools
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS_DIR = ROOT / "tests"

# Seconds per file on a CI runner: each file's start to the next file's start (the last one to GUT's "Run Summary" line) in the
# GUT logs of the seven shards of CI run 47686498745 (M9-T32, commit 8ff815b6). Only the files that take 5 s or more need an
# entry; the balance is a heuristic, coverage never depends on it. A file with no entry counts as DEFAULT_WEIGHT (the measured
# mean of the small files, 0.46 s, rounded up), so a new heavy file lands somewhere sensible even before someone adds it here.
# Refresh it by re-running that parse over a new run's shard logs (`gh run view <id> --log --job <id>`).
WEIGHTS: dict[str, float] = {
    "integration/test_civilian_escort_crossing.gd": 354,
    # These two measured on a local run, which matched CI within a second for the earlier full hull sweep (1 442 s here,
    # 1 443 s on CI).
    "integration/test_gate_line_up_hulls.gd": 461,
    "integration/test_gate_civilian_departure.gd": 533,
    "integration/test_carrier_traffic.gd": 220,
    "integration/test_civilian_escort_waves.gd": 120,
    "integration/test_capital_solid_aim.gd": 76,
    "integration/test_carrier_launch.gd": 75,
    "integration/test_carrier_leave.gd": 170,
    "integration/test_far_exits.gd": 190,
    "integration/test_carrier_wings.gd": 130,
    "integration/test_capital_brain_threads.gd": 64,
    "integration/test_flown_carrier_wings.gd": 55,
    "integration/test_carrier_wings_threads.gd": 165,
    "integration/test_carrier_wings_reach.gd": 90,
    "integration/test_civilian_escort.gd": 57,
    # Measured on a local run.
    "integration/test_centauri_vorchan.gd": 132,
    "integration/test_brakiri_avioki.gd": 95,
    "integration/test_minbari_sharlin.gd": 95,
    "integration/test_isa_whitestar.gd": 60,
    "integration/test_isa_victory.gd": 90,
    "integration/test_victory_hangar.gd": 85,
    "integration/test_flown_big_gun.gd": 20,
    "integration/test_shadow_battlecrab.gd": 60,
    "integration/test_shadow_scout.gd": 20,
    "integration/test_shadow_scout_gun.gd": 25,
    "integration/test_narn_gquan.gd": 60,
    "integration/test_ea_explorer.gd": 60,
    "integration/test_beam_charge_light.gd": 5,
    "integration/test_drazi_stormfalcon.gd": 40,
    "integration/test_drakh_raider.gd": 60,
    "integration/test_drazi_sunhawk.gd": 15,
    "integration/test_drazi_warbird.gd": 15,
    "integration/test_fused_beam_and_jets.gd": 15,
    "integration/test_drakh_carrier.gd": 90,
    "integration/test_centauri_primus.gd": 150,
    "integration/test_civilian_flee_stop_short.gd": 96,
    "integration/test_cargo_bay.gd": 202,
    "integration/test_cargo_bay_convoys.gd": 178,
    "integration/test_tier_outcomes.gd": 45,
    "integration/test_liner_visit.gd": 306,
    "integration/test_encounters.gd": 107,
    "integration/test_encounters_pace.gd": 182,
    "integration/test_tutorial.gd": 276,
    "integration/test_station_goto.gd": 255,
    "integration/test_gate_jump_at_speed.gd": 242,
    "integration/test_faction_fights.gd": 200,
    "integration/test_docking.gd": 114,
    "integration/test_docking_wings.gd": 125,
    "integration/test_gate_jump_hazards.gd": 235,
    "integration/test_jumpgate_in_play.gd": 224,
    "unit/test_cargo_carry_clearance.gd": 216,
    "unit/test_cargo_crew_hand.gd": 60,
    "unit/test_cargo_crew_sizes.gd": 39,
    "unit/test_cargo_formation.gd": 42,
    "integration/test_strike_carrier.gd": 90,
    "integration/test_strike_carrier_flight.gd": 215,
    "integration/test_launch_bay.gd": 70,
    "integration/test_launch_bay_wings.gd": 132,
    "integration/test_freighter_cargo.gd": 187,
    "integration/test_brain_tolerance.gd": 181,
    "integration/test_gate_jumps_back_to_back.gd": 169,
    "integration/test_station_traffic.gd": 150,
    "integration/test_tutorial_lessons.gd": 142,
    "integration/test_station_wing_follow.gd": 134,
    "integration/test_vortex_hold.gd": 134,
    "unit/test_tier_fire.gd": 129,
    "integration/test_wing_gaps.gd": 106,
    "integration/test_station_run.gd": 100,
    "integration/test_vortex_keep_out.gd": 99,
    "integration/test_ship_dock.gd": 97,
    "integration/test_own_jump_points.gd": 45,
    "integration/test_capital_gun_pair_threads.gd": 33,  # as measured on oscar
    "integration/test_bench.gd": 30,
    "integration/test_capital_handling.gd": 40,
    "integration/test_bench_battle.gd": 45,
    "integration/test_bench_arrivals.gd": 21,
    "integration/test_gravity_orbit.gd": 93,
    "integration/test_station_tour.gd": 93,
    "integration/test_liner_traffic.gd": 91,
    "integration/test_ai_attack.gd": 90,
    "integration/test_turret_defense.gd": 89,
    "integration/test_rebase_in_play.gd": 86,
    "integration/test_capital_brain.gd": 76,
    "integration/test_nav_goto.gd": 73,
    "integration/test_ai_ram.gd": 68,
    "integration/test_civilian_flight.gd": 66,
    "integration/test_speed_and_autotrack.gd": 64,
    "integration/test_heavy_cannon.gd": 62,
    "integration/test_capital_ship.gd": 61,
    "integration/test_mine_flight_threads.gd": 61,
    "integration/test_flight_fight.gd": 60,
    "integration/test_ai_evade.gd": 54,
    "integration/test_station_grid.gd": 54,
    "integration/test_mission_skip.gd": 51,
    "integration/test_flight_parity_fight.gd": 49,
    "integration/test_ship_physics.gd": 49,
    "integration/test_station_in_game.gd": 47,
    "integration/test_capital_guns.gd": 46,
    "integration/test_ai_objective.gd": 45,
    "integration/test_tier_handover.gd": 45,
    "integration/test_grid_aim_call_sites.gd": 44,
    "integration/test_carrier_launch_threads.gd": 42,
    "integration/test_arrivals_survive.gd": 41,
    "integration/test_capital_gun_threads.gd": 41,
    "integration/test_saturn_reverse_pitch.gd": 40,
    "integration/test_capital_far_helm.gd": 39,
    "integration/test_contact_registry.gd": 38,
    "integration/test_wing_form_fire.gd": 38,
    "integration/test_instructor_route.gd": 37,
    "integration/test_squadron_launch.gd": 37,
    "integration/test_ai_skill.gd": 36,
    "integration/test_capital_helm_turns.gd": 36,
    "integration/test_turret_threads.gd": 35,
    "integration/test_autopilot_camera_legs.gd": 33,
    "integration/test_wing_reform.gd": 33,
    "integration/test_ai_avoidance.gd": 31,
    "integration/test_capital_interceptor_threads.gd": 31,
    "integration/test_clock_ticks.gd": 31,
    "integration/test_launch_by_hull.gd": 31,
    "integration/test_weapon_rows_battle.gd": 31,
    "integration/test_ai_slash.gd": 30,
    "integration/test_autopilot_abort.gd": 30,
    "integration/test_station_grid_threads.gd": 30,
    "integration/test_wave_director.gd": 30,
    "integration/test_breakup_threads.gd": 29,
    "integration/test_ai_formation.gd": 28,
    "integration/test_turret_focus.gd": 28,
    "integration/test_vortex_transits.gd": 28,
    "integration/test_wing_orders.gd": 28,
    "integration/test_scene_repeat.gd": 27,
    "integration/test_jump_points_kill.gd": 26,
    "integration/test_m3_run.gd": 26,
    "unit/test_core_threads.gd": 26,
    "integration/test_dogfight.gd": 25,
    "integration/test_station_visitors.gd": 25,
    "unit/test_core_snapshot.gd": 25,
    "integration/test_rocks_and_mines.gd": 24,
    "integration/test_frame_return.gd": 23,
    "integration/test_capital_far_fire_threads.gd": 22,
    "integration/test_far_drum_hits.gd": 20,
    "integration/test_free_flight_all_ships.gd": 60,
    "integration/test_mine_field_threads.gd": 21,
    "integration/test_capital_gun_pairs.gd": 20,  # as measured on oscar
    "integration/test_blast_landing_parity.gd": 19,
    "integration/test_capital_far_fleet.gd": 19,
    "integration/test_centauri_minbari_craft.gd": 19,
    "integration/test_manoeuvres_jolt.gd": 19,
    "integration/test_ship_lights.gd": 19,
    "integration/test_capital_far_fire.gd": 18,
    "integration/test_ship_showcase.gd": 18,
    "integration/test_turret_line_of_fire.gd": 18,
    "integration/test_capital_crossing.gd": 50,  # as measured on oscar
    "integration/test_flown_capital.gd": 45,  # as measured on oscar
    "integration/test_flown_weapons.gd": 45,  # as measured on oscar
    "integration/test_flown_gate.gd": 75,  # as measured on oscar
    "integration/test_warship_turns.gd": 60,
    "integration/test_civilian_flee_station.gd": 17,
    "integration/test_collision_layers.gd": 17,
    "integration/test_frame_carry.gd": 17,
    "integration/test_fx_pool.gd": 17,
    "integration/test_nav_targets.gd": 17,
    "integration/test_raider_flight.gd": 17,
    "integration/test_ram_damage.gd": 17,
    "integration/test_station_commands.gd": 17,
    "integration/test_ai_patrol.gd": 16,
    "integration/test_docking_wing.gd": 16,
    "integration/test_ea_asimov.gd": 16,
    "integration/test_ea_mining_transport.gd": 25,
    "integration/test_ea_nova.gd": 16,
    "integration/test_capital_breakup.gd": 15,
    "integration/test_capital_missile_strikes.gd": 15,
    "integration/test_civilian_ships.gd": 15,
    "integration/test_controls_screen.gd": 8,
    "integration/test_controls_screen_binding.gd": 7,
    "integration/test_ea_omega.gd": 15,
    "unit/test_ferry_pod.gd": 15,
    "unit/test_turret_kernel.gd": 15,
    "integration/test_ai_guard.gd": 14,
    "integration/test_civilian_attacked.gd": 14,
    "integration/test_comms_menu_input.gd": 14,
    "integration/test_ea_hyperion.gd": 14,
    "integration/test_running_lights_in_play.gd": 14,
    "integration/test_flights.gd": 13,
    "integration/test_m2_run.gd": 13,
    "integration/test_target_menu.gd": 13,
    "integration/test_ai_driver.gd": 12,
    "integration/test_capital_hulks.gd": 12,
    "integration/test_capital_interceptors.gd": 12,
    "integration/test_pause_menu.gd": 12,
    "integration/test_station_pools.gd": 12,
    "integration/test_station_threads.gd": 12,
    "integration/test_beam_threads.gd": 11,
    "integration/test_comms_panel.gd": 11,
    "integration/test_mission_runner.gd": 11,
    "integration/test_station_sheltered.gd": 11,
    "integration/test_vortex_clear_mouth.gd": 11,
    "unit/test_core_state.gd": 11,
    "integration/test_beam_landing_parity.gd": 10,
    "integration/test_brain_in_play.gd": 10,
    "integration/test_debrief.gd": 10,
    "integration/test_menu_repeat_input.gd": 10,
    "integration/test_thrust_smoothness.gd": 10,
    "integration/test_blast_threads.gd": 9,
    "integration/test_bots_on_station.gd": 9,
    "integration/test_capital_markers.gd": 9,
    "integration/test_cinematic_camera.gd": 9,
    "integration/test_hulk_threads.gd": 9,
    "integration/test_main_scene.gd": 9,
    "integration/test_mine_field.gd": 9,
    "integration/test_reaction_mass.gd": 9,
    "unit/test_sweep_math.gd": 9,
    "integration/test_frame_position.gd": 8,
    "integration/test_pilot_kernels_in_play.gd": 8,
    "unit/test_cargo_convoy.gd": 8,
    "unit/test_launch_shot_clearance.gd": 8,
    "integration/test_audio_director.gd": 7,
    "integration/test_beam_cost.gd": 7,
    "integration/test_capital_beams.gd": 7,
    "integration/test_capital_orders.gd": 7,
    "integration/test_cockpit_screens.gd": 7,
    "integration/test_destruction.gd": 7,
    "integration/test_evade_leash.gd": 7,
    "integration/test_flight_batch.gd": 7,
    "integration/test_jump_holds.gd": 7,
    "integration/test_station_ai.gd": 7,
    "integration/test_respawn_in_play.gd": 6,
    "integration/test_rock_bodies.gd": 6,
    "unit/test_bot_crew.gd": 6,
    "unit/test_row_commands.gd": 6,
    "integration/test_ally_pool.gd": 5,
    "integration/test_ram_scale.gd": 5,
    "integration/test_wing_hull_rule.gd": 20,
    "integration/test_wing_replenish.gd": 5,
    "unit/test_bench_layout.gd": 5,
    "unit/test_bolt_rows.gd": 3,
    "unit/test_bolt_cannon_rows.gd": 3,
}
DEFAULT_WEIGHT = 0.5

# Shard 1 also runs the Rust kernel tests before GUT (about 70 s) and the console smoke runs after it (about 240 s), measured
# in run 47686498745; it starts that far "loaded" so the whole job, not only GUT, ends level.
EXTRA_SECONDS: dict[int, float] = {1: 310}

# Seven shards (M8-T17): with six, the M8 gate-jump and vortex files left shard 1 at 31 minutes (GUT 24 plus the Rust and smoke
# steps) and shard 6 at 26 minutes of GUT. Seven put every shard near 20 minutes of GUT, about 24 for the whole job.
# Eight (M9-T32): GUT grew to 184 minutes of runner time, so seven left every shard near 27 minutes, past 60 % of the 40-minute
# timeout; eight bring each back to about 24.
# Nine (M9.6-T14): the gate line-up files grew to 461 and 533 s, which left eight at about 25.7 minutes, past 60 %; nine put
# each near 23.
# Ten: nine new capital hulls' tests left nine at 60 % of the timeout to the second; ten put each near 22.
SHARDS = 10


# Files whose asserts read the machine's wall clock (WallClockBudget's budgets, the bench harness's real-time runs): beside other
# processes they fail on a loaded machine (M9-T32: a rebase at 557 us against 550). run_tests.sh --jobs runs them alone after the
# parallel shards; CI's shards keep them, each runner being a machine of its own.
WALL_CLOCK_MARKER = "WallClockBudget."
WALL_CLOCK_FILES = ("integration/test_bench.gd", "integration/test_bench_battle.gd", "integration/test_bench_arrivals.gd")


def res_path(path: Path) -> str:
    return "res://" + path.relative_to(ROOT).as_posix()


def discover() -> list[str]:
    """Every test file as GUT finds it with -gdir=res://tests -ginclude_subdirs, as res:// paths, sorted."""
    return sorted(res_path(p) for p in TESTS_DIR.rglob("test_*.gd"))


def wall_clock(files: list[str]) -> list[str]:
    """The files among `files` that must run on a quiet machine."""
    out = []
    for path in files:
        source = (ROOT / path.removeprefix("res://")).read_text(encoding="utf-8")
        if path.removeprefix("res://tests/") in WALL_CLOCK_FILES or WALL_CLOCK_MARKER in source:
            out.append(path)
    return out


# Full-run files (tests/fixtures/full_tests.gd) skip themselves unless GUT_FULL=1 (run_tests.sh --full, CI's nightly and manual
# runs), so outside such a run they weigh what a skipped file does.
FULL_MARKER = "return FullTests.skip_reason()"


@functools.cache
def full_only(path: str) -> bool:
    source = ROOT / path.removeprefix("res://")
    return source.is_file() and FULL_MARKER in source.read_text(encoding="utf-8")


def weight(path: str) -> float:
    if os.environ.get("GUT_FULL") != "1" and full_only(path):
        return DEFAULT_WEIGHT
    return WEIGHTS.get(path.removeprefix("res://tests/"), DEFAULT_WEIGHT)


def assign(files: list[str], shards: int) -> list[list[str]]:
    """Heaviest file first onto the lightest shard; ties break by path, so the split is deterministic."""
    ordered = sorted(files, key=lambda f: (-weight(f), f))
    buckets: list[list[str]] = [[] for _ in range(shards)]
    loads = [EXTRA_SECONDS.get(i + 1, 0.0) for i in range(shards)]
    for path in ordered:
        lightest = min(range(shards), key=lambda i: (loads[i], i))
        buckets[lightest].append(path)
        loads[lightest] += weight(path)
    return [sorted(b) for b in buckets]


def load(bucket: list[str], shard: int) -> float:
    return EXTRA_SECONDS.get(shard, 0.0) + sum(weight(f) for f in bucket)


def problems(files: list[str], buckets: list[list[str]]) -> list[str]:
    """Empty when the buckets hold every file exactly once."""
    seen: dict[str, int] = {}
    for bucket in buckets:
        for path in bucket:
            seen[path] = seen.get(path, 0) + 1
    out = [f"{f} runs in no shard" for f in files if f not in seen]
    out += [f"{f} runs in {n} shards" for f, n in sorted(seen.items()) if n != 1]
    out += [f"{f} is not a test file" for f in sorted(seen) if f not in files]
    return out


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    files_cmd = sub.add_parser("files")
    files_cmd.add_argument("shard", type=int, help="1..N")
    files_cmd.add_argument("shards", type=int, nargs="?", default=SHARDS, help="shard count N (default SHARDS)")
    files_cmd.add_argument("--no-wall-clock", action="store_true", help="leave the wall-clock files out")
    sub.add_parser("matrix")
    sub.add_parser("wall-clock")
    for name in ("plan", "check"):
        sub.add_parser(name).add_argument("shards", type=int, nargs="?", default=SHARDS)
    args = parser.parse_args(argv)

    if args.cmd == "matrix":
        print(json.dumps(list(range(1, SHARDS + 1))))
        return 0

    if args.cmd == "wall-clock":
        print(",".join(wall_clock(discover())))
        return 0

    if args.shards < 1:
        print(f"shard count {args.shards} must be at least 1", file=sys.stderr)
        return 2
    files = discover()
    if not files:
        print(f"no test files under {TESTS_DIR}", file=sys.stderr)
        return 1
    if args.cmd == "files" and args.no_wall_clock:
        quiet = set(wall_clock(files))
        files = [f for f in files if f not in quiet]
    buckets = assign(files, args.shards)

    if args.cmd == "files":
        if not 1 <= args.shard <= args.shards:
            print(f"shard {args.shard} out of range 1..{args.shards}", file=sys.stderr)
            return 2
        print(",".join(buckets[args.shard - 1]))
        return 0

    if args.cmd == "plan":
        for i, bucket in enumerate(buckets, 1):
            print(f"shard {i}/{args.shards}: ~{load(bucket, i):.0f}s, {len(bucket)} files")
            for path in sorted(bucket, key=lambda f: (-weight(f), f)):
                if path.removeprefix("res://tests/") in WEIGHTS:
                    print(f"    {path.removeprefix('res://tests/')}  ({weight(path):.0f}s)")
        return 0

    # Checked against the folder itself (a fresh walk, not the list the shards were made from).
    found = problems(discover(), buckets)
    for line in found:
        print(f"gut_shards: {line}", file=sys.stderr)
    if not found:
        print(f"gut_shards: {len(discover())} test files, each in exactly one of {args.shards} shards")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

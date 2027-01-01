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
# GUT logs of the Linux shards of CI's full run 52027795383. The few files that run did not have keep a local measure. Only the
# files that take 5 s or more need an entry; the balance is a heuristic, coverage never depends on it. A file with no entry
# counts as DEFAULT_WEIGHT (the measured mean of the small files, 0.46 s, rounded up), so a new heavy file lands somewhere
# sensible even before someone adds it here.
# Refresh it by re-running that parse over a new run's shard logs (`gh run view <id> --log --job <id>`).
WEIGHTS: dict[str, float] = {
    "integration/test_gate_civilian_departure.gd": 528,
    "integration/test_gate_line_up_hulls.gd": 472,
    "integration/test_dock_turns_big.gd": 353,
    "integration/test_fleet_jump_points.gd": 345,
    "integration/test_raid_stops_ships.gd": 350,
    "integration/test_cargo_bay_convoys.gd": 327,
    "integration/test_gate_heavy_freighters.gd": 308,  # from a local run
    "integration/test_strike_carrier_flight.gd": 307,
    "integration/test_hangar_recall_omega.gd": 303,
    "integration/test_freighter_cargo.gd": 298,
    "integration/test_capital_fields.gd": 290,
    "integration/test_jump_points_and_fields.gd": 289,
    "integration/test_tutorial.gd": 275,
    "unit/test_cargo_carry_clearance.gd": 266,
    "integration/test_gate_jump_hazards.gd": 265,
    "integration/test_liner_visit.gd": 263,
    "integration/test_gate_queue.gd": 240,
    "integration/test_strike_carrier.gd": 235,
    "integration/test_flown_aim.gd": 231,
    "integration/test_civilian_escort_waves.gd": 218,
    "integration/test_traffic_change_of_plan.gd": 218,
    "integration/test_capital_event_stories.gd": 216,
    "integration/test_encounters_pace.gd": 211,
    "integration/test_docking_wings.gd": 210,
    "integration/test_gate_heavy_from_afar.gd": 204,  # from a local run
    "integration/test_launch_bay_wings.gd": 199,
    "integration/test_capital_bow_held.gd": 198,
    "integration/test_carrier_wings_threads.gd": 198,
    "integration/test_cargo_bay.gd": 197,
    "integration/test_gate_users.gd": 195,
    "integration/test_dock_cast_off.gd": 192,
    "integration/test_hulls_inside_the_funnel.gd": 192,
    "integration/test_jump_call.gd": 188,
    "integration/test_whitestar_collar.gd": 185,
    "integration/test_carrier_turns.gd": 184,
    "integration/test_hangar_recall.gd": 184,
    "integration/test_brain_tolerance.gd": 181,
    "integration/test_capital_stations.gd": 180,
    "integration/test_carrier_leave.gd": 180,
    "integration/test_station_traffic.gd": 179,
    "integration/test_station_wing_follow.gd": 179,
    "unit/test_tier_fire.gd": 179,
    "integration/test_loaded_freighter.gd": 177,
    "integration/test_jumpgate_in_play.gd": 174,
    "integration/test_gate_jumps_back_to_back.gd": 171,
    "integration/test_turret_defense.gd": 170,
    "integration/test_warship_racks.gd": 169,
    "integration/test_own_jump_point.gd": 166,
    "integration/test_sharlin_bay_door.gd": 165,  # from a local run
    "integration/test_speeds_in_a_moving_frame.gd": 163,  # from a local run
    "integration/test_vortex_hold.gd": 150,
    "integration/test_ship_dock.gd": 148,
    "integration/test_capital_encounters.gd": 146,
    "integration/test_far_exits.gd": 146,
    "integration/test_gate_jump_at_speed.gd": 145,
    "integration/test_tutorial_lessons.gd": 143,
    "integration/test_warship_turns.gd": 140,
    "integration/test_wing_gaps.gd": 139,
    "integration/test_capital_crossing.gd": 132,
    "integration/test_station_goto.gd": 130,
    "integration/test_heavy_cannon.gd": 125,
    "integration/test_centauri_blockade_platform.gd": 90,  # from a local run
    "integration/test_ea_aegis.gd": 120,  # from a local run
    "integration/test_narn_defense_platform.gd": 150,  # from a local run
    "integration/test_centauri_primus.gd": 121,
    "integration/test_station_attacked.gd": 121,
    "integration/test_gate_run_in_drift.gd": 120,
    "integration/test_vortex_cover.gd": 115,
    "integration/test_civilian_escort.gd": 113,
    "integration/test_flown_weapons.gd": 113,
    "integration/test_mass_driver.gd": 110,  # from a desktop, until it has run on CI
    "integration/test_station_tour.gd": 112,
    "integration/test_hold_stops_in_time.gd": 110,  # from a local run
    "integration/test_capitals_apart.gd": 109,
    "integration/test_capital_brain.gd": 107,
    "integration/test_carrier_launch.gd": 107,
    "integration/test_gate_arms.gd": 101,  # from a local run
    "integration/test_station_run.gd": 100,
    "integration/test_capital_rocks.gd": 98,
    "integration/test_guns_spare_friends.gd": 97,
    "integration/test_own_jump_points.gd": 97,
    "integration/test_bench_battle.gd": 96,
    "integration/test_minbari_sharlin.gd": 96,
    "integration/test_ship_dock_visitors.gd": 96,
    "integration/test_station_grid.gd": 96,
    "integration/test_capital_brain_threads.gd": 95,
    "integration/test_flown_capital.gd": 94,
    "integration/test_own_jump_call.gd": 94,
    "integration/test_hangar_section_loss.gd": 92,
    "integration/test_ai_attack.gd": 90,
    "integration/test_civilian_flee_stop_short.gd": 90,
    "integration/test_hangar_recall_orders.gd": 90,
    "integration/test_own_ship_mines.gd": 89,
    "integration/test_station_grid_capitals.gd": 89,
    "integration/test_carrier_traffic.gd": 88,
    "integration/test_ea_warlock_bays.gd": 87,
    "integration/test_gate_small_ships.gd": 86,
    "integration/test_grid_aim_call_sites.gd": 86,
    "integration/test_sharlin_bay.gd": 85,  # from a local run
    "integration/test_arrivals_survive.gd": 83,
    "integration/test_station_grid_turrets.gd": 83,
    "integration/test_capital_gun_threads.gd": 82,
    "integration/test_missile_rack_threads.gd": 81,
    "integration/test_centauri_vorchan.gd": 79,
    "integration/test_fleet_spawner.gd": 79,
    "integration/test_faction_fights.gd": 78,
    "integration/test_vorlon_arrivals.gd": 78,
    "integration/test_vortex_keep_out.gd": 78,
    "integration/test_fleet_sandbox_fight.gd": 76,
    "integration/test_blocked_lanes.gd": 75,  # from a local run
    "integration/test_civilian_flight.gd": 73,
    "integration/test_nav_goto.gd": 73,
    "integration/test_shadow_battlecrab.gd": 72,
    "integration/test_carrier_wings.gd": 71,
    "integration/test_isa_whitestar.gd": 71,
    "integration/test_isa_victory.gd": 68,
    "integration/test_civilian_escort_crossing.gd": 67,
    "integration/test_freighter_cargo_doors.gd": 67,
    "integration/test_vortex_center.gd": 67,
    "integration/test_big_ship_room.gd": 66,
    "integration/test_jump_leftovers.gd": 65,
    "integration/test_speed_and_autotrack.gd": 65,
    "integration/test_capital_solid_aim.gd": 64,
    "integration/test_victory_hangar.gd": 64,
    "integration/test_capital_gun_pair_threads.gd": 62,
    "integration/test_launch_bay.gd": 62,
    "integration/test_narn_gquan.gd": 62,
    "integration/test_narn_jastat.gd": 60,
    "integration/test_station_alert.gd": 62,
    "integration/test_flight_fight.gd": 60,
    "integration/test_ai_ram.gd": 59,
    "integration/test_autopilot_abort.gd": 59,
    "integration/test_hangar_recall_threads.gd": 59,
    "integration/test_dock_turns.gd": 58,
    "integration/test_rebase_in_play.gd": 58,
    "integration/test_gravity_orbit.gd": 57,
    "integration/test_capital_handling.gd": 56,
    "integration/test_gate_wing_group.gd": 56,
    "unit/test_cargo_crew_hand.gd": 56,
    "integration/test_ai_evade.gd": 55,
    "integration/test_flight_parity_fight.gd": 55,
    "unit/test_cargo_crew_sizes.gd": 55,
    "integration/test_ship_dock_dark.gd": 54,
    "integration/test_docking.gd": 53,
    "integration/test_flown_gate.gd": 53,
    "integration/test_jump_collapser_recharge.gd": 53,
    "integration/test_vorlon_trigger.gd": 53,
    "integration/test_ea_hyperion.gd": 52,
    "integration/test_gun_pods.gd": 50,
    "integration/test_mission_skip.gd": 49,
    "integration/test_ship_physics.gd": 49,
    "integration/test_clear_shot.gd": 48,
    "integration/test_gun_pods_threads.gd": 45,
    "integration/test_jump_holds.gd": 47,
    "integration/test_tier_handover.gd": 47,
    "unit/test_cargo_formation.gd": 47,
    "integration/test_jump_collapser.gd": 46,
    "integration/test_shadow_fighters.gd": 45,
    "integration/test_tier_outcomes.gd": 45,
    "integration/test_capital_guns.gd": 44,
    "integration/test_carrier_wings_reach.gd": 44,
    "integration/test_launch_by_hull.gd": 44,
    "integration/test_bay_traffic.gd": 43,
    "integration/test_capital_bystanders.gd": 43,
    "unit/test_launch_shot_clearance.gd": 43,
    "integration/test_carrier_launch_threads.gd": 42,
    "integration/test_carrier_turns_threads.gd": 42,
    "integration/test_ship_showcase.gd": 42,
    "integration/test_standing_kin.gd": 42,  # from a local run
    "integration/test_mine_drift.gd": 42,  # from a local run
    "integration/test_station_in_game.gd": 41,
    "integration/test_brakiri_avioki.gd": 40,
    "integration/test_varn_exile.gd": 40,  # from a local run
    "integration/test_free_flight_all_ships.gd": 40,
    "integration/test_mine_order_threads.gd": 40,
    "integration/test_saturn_reverse_pitch.gd": 40,
    "integration/test_station_grid_threads.gd": 40,
    "integration/test_vortex_transits.gd": 40,
    "integration/test_player_standing.gd": 40,  # from a local run
    "integration/test_launch_tubes.gd": 40,  # from a local run
    "integration/test_moored_hull.gd": 40,  # from a local run
    "integration/test_narn_jadul.gd": 60,  # from a local run
    "integration/test_ea_asteroid_base.gd": 60,  # from a local run
    "integration/test_platform_threads.gd": 40,  # from a local run
    "integration/test_narn_platform_threads.gd": 40,  # from a local run
    "integration/test_dock_turns_threads.gd": 39,
    "integration/test_flown_carrier_turns.gd": 39,
    "integration/test_contact_registry.gd": 38,
    "integration/test_vortex_walls.gd": 38,
    "integration/test_ai_objective.gd": 37,
    "integration/test_capital_comeback.gd": 37,
    "integration/test_capital_far_helm.gd": 37,
    "integration/test_capital_ship.gd": 37,
    "integration/test_carrier_followers.gd": 37,
    "integration/test_instructor_route.gd": 37,
    "integration/test_strike_carrier_bay.gd": 37,
    "integration/test_wing_form_fire.gd": 37,
    "integration/test_autopilot_camera_legs.gd": 36,
    "integration/test_opening_hull.gd": 36,
    "integration/test_strike_carrier_capital.gd": 36,
    "integration/test_strike_carrier_complement.gd": 36,
    "integration/test_strike_carrier_recall.gd": 36,
    "integration/test_turret_threads.gd": 36,
    "integration/test_wrecks_in_the_way.gd": 36,  # from a local run
    "integration/test_ai_skill.gd": 35,
    "integration/test_big_hull_avoidance.gd": 34,
    "integration/test_own_ship_orders.gd": 34,
    "integration/test_plumes_at_nozzles.gd": 34,
    "integration/test_turret_order_threads.gd": 34,
    "integration/test_vorlon_destroyer.gd": 34,
    "integration/test_bays_never_hold.gd": 33,
    "integration/test_bench_arrivals.gd": 33,
    "integration/test_far_round_pool_threads.gd": 33,
    "integration/test_phase_transit.gd": 33,
    "integration/test_vortex_way_out.gd": 33,
    "integration/test_wing_reform.gd": 33,
    "integration/test_missile_docking.gd": 33,  # from a local run
    "integration/test_capital_far_fire_threads.gd": 32,
    "integration/test_civilian_flee_station.gd": 32,
    "integration/test_weapon_rows_battle.gd": 32,
    "integration/test_carriers_share_fighters.gd": 32,  # from a local run
    "integration/test_ai_avoidance.gd": 31,
    "integration/test_capital_interceptor_threads.gd": 31,
    "integration/test_clock_ticks.gd": 31,
    "integration/test_gate_queue_threads.gd": 31,
    "integration/test_healing_threads.gd": 31,
    "integration/test_jump_collapser_gate.gd": 31,
    "integration/test_warship_racks_threads.gd": 52,
    "integration/test_joined_pieces.gd": 265,  # from a local run
    "integration/test_joined_pieces_threads.gd": 100,  # from a local run
    "integration/test_own_joined_pieces.gd": 148,  # from a local run
    "integration/test_wave_director.gd": 31,
    "integration/test_player_standing_threads.gd": 31,  # from a local run
    "integration/test_warships_spare_civilians.gd": 31,  # from a local run
    "integration/test_pilots_spare_civilians.gd": 60,  # from a local run
    "integration/test_capital_parting.gd": 190,  # from a local run
    "integration/test_ai_slash.gd": 30,
    "integration/test_attack_keeps_up.gd": 120,  # from a local run
    "integration/test_breakup_threads.gd": 29,
    "integration/test_drazi_stormfalcon.gd": 29,
    "integration/test_own_fade.gd": 29,
    "integration/test_squadron_launch.gd": 29,
    "integration/test_turret_focus.gd": 29,
    "integration/test_tender_rescue.gd": 100,  # from a local run
    "integration/test_tender_welder.gd": 29,  # from a local run
    "integration/test_ai_formation.gd": 28,
    "integration/test_capital_plumes.gd": 28,
    "integration/test_scene_repeat.gd": 28,
    "integration/test_shadow_scout_gun.gd": 28,
    "integration/test_wing_orders.gd": 28,
    "integration/test_capital_far_fire.gd": 27,
    "integration/test_ea_explorer.gd": 27,
    "integration/test_m3_run.gd": 27,
    "integration/test_own_ship_racks.gd": 27,
    "integration/test_own_ship_wings.gd": 27,
    "integration/test_dogfight.gd": 26,
    "integration/test_drive_light.gd": 26,
    "integration/test_fixed_collar_loss.gd": 26,  # from a local run
    "integration/test_own_hold.gd": 26,
    "unit/test_core_snapshot.gd": 26,
    "unit/test_core_threads.gd": 26,
    "integration/test_capital_breakup.gd": 25,
    "integration/test_station_visitors.gd": 25,
    "integration/test_stealth_ships.gd": 25,
    "integration/test_torpedo_tubes.gd": 25,
    "unit/test_lane_run_threads.gd": 25,
    "integration/test_drakh_carrier.gd": 24,
    "integration/test_far_drum_hits.gd": 24,
    "integration/test_flown_carrier_wings.gd": 24,
    "integration/test_jump_points_kill.gd": 24,
    "integration/test_liner_traffic.gd": 24,
    "integration/test_rocks_and_mines.gd": 24,
    "integration/test_beam_threads.gd": 23,
    "integration/test_carrier_comeback.gd": 23,
    "integration/test_drazi_sunhawk.gd": 23,
    "integration/test_drazi_warbird.gd": 23,
    "integration/test_frame_return.gd": 23,
    "integration/test_autopilot_notice.gd": 21,
    "integration/test_capital_gun_pairs.gd": 21,
    "integration/test_engines_lost.gd": 21,
    "integration/test_gun_modes.gd": 21,
    "integration/test_ship_lights.gd": 21,
    "integration/test_stealth_threads.gd": 21,
    "integration/test_capital_poses.gd": 20,
    "integration/test_hud_stealth.gd": 20,
    "integration/test_mine_field_threads.gd": 20,
    "integration/test_vorlon_heavy_cruiser_wing.gd": 20,
    "unit/test_ferry_pod.gd": 20,
    "unit/test_tier_target_term.gd": 20,
    "integration/test_turrets_spare_bystanders.gd": 20,  # from a local run
    "integration/test_own_gun_pods.gd": 20,
    "integration/test_encounters.gd": 19,
    "integration/test_manoeuvres_jolt.gd": 19,
    "integration/test_mine_field.gd": 19,
    "integration/test_turret_line_of_fire.gd": 19,
    "integration/test_flown_strike_carrier.gd": 19,  # from a local run
    "integration/test_blast_landing_parity.gd": 18,
    "integration/test_centauri_minbari_craft.gd": 18,
    "integration/test_civilian_ships.gd": 18,
    "integration/test_ea_nova.gd": 18,
    "integration/test_flown_big_gun.gd": 18,
    "integration/test_nav_targets.gd": 18,
    "integration/test_station_commands.gd": 18,
    "integration/test_collision_layers.gd": 17,
    "integration/test_ea_asimov.gd": 17,
    "integration/test_ea_omega.gd": 17,
    "integration/test_frame_carry.gd": 17,
    "integration/test_fx_pool.gd": 20,
    "integration/test_sprays.gd": 14,  # from a local run
    "integration/test_gate_departure_forming.gd": 17,
    "integration/test_own_ship_status.gd": 17,
    "integration/test_raider_flight.gd": 17,
    "integration/test_vorlon_heavy_cruiser.gd": 17,
    "unit/test_cargo_convoy.gd": 17,
    "unit/test_station_call.gd": 17,
    "integration/test_shadows_hunt.gd": 17,  # from a local run
    "integration/test_capital_far_fleet.gd": 16,
    "integration/test_cargo_doors_in_flight.gd": 16,
    "integration/test_dark_carrier_recall.gd": 16,
    "integration/test_io_transfer_station.gd": 60,  # from a local run
    "integration/test_ea_mining_transport.gd": 16,
    "integration/test_ea_earthforce_one.gd": 20,
    "integration/test_jump_run.gd": 16,
    "unit/test_bot_routes_clear_of_hull.gd": 16,
    "integration/test_ai_patrol.gd": 15,
    "integration/test_capital_recovery.gd": 15,
    "integration/test_capital_jump_points.gd": 25,
    "integration/test_capital_retreat.gd": 15,
    "integration/test_docking_wing.gd": 15,
    "integration/test_running_lights_in_play.gd": 15,
    "integration/test_capital_interceptors.gd": 14,
    "integration/test_civilian_attacked.gd": 14,
    "integration/test_craft_parts.gd": 14,
    "integration/test_far_hulls.gd": 14,
    "integration/test_flights.gd": 14,
    "integration/test_pause_menu.gd": 14,
    "integration/test_raider_performance.gd": 14,
    "integration/test_station_pools.gd": 14,
    "integration/test_target_menu.gd": 14,
    "integration/test_centauri_station.gd": 60,
    "integration/test_vree_xill.gd": 14,
    "unit/test_turret_kernel.gd": 14,
    "integration/test_ai_guard.gd": 13,
    "integration/test_comms_menu_input.gd": 13,
    "integration/test_lights_out.gd": 13,
    "integration/test_m2_run.gd": 13,
    "integration/test_mission_runner.gd": 13,
    "integration/test_ram_damage.gd": 13,
    "integration/test_station_threads.gd": 13,
    "unit/test_cargo_bay_doors.gd": 13,
    "integration/test_ai_driver.gd": 12,
    "integration/test_capital_hulks.gd": 12,
    "integration/test_reactor_lost.gd": 33,  # from a local run
    "integration/test_capital_weapon_sounds.gd": 12,
    "integration/test_hud_wires.gd": 12,
    "integration/test_jump_collapser_retreat.gd": 12,
    "integration/test_shadow_scout.gd": 12,
    "integration/test_station_sheltered.gd": 12,
    "integration/test_wing_hull_rule.gd": 12,
    "integration/test_menu_text_size.gd": 12,  # from a local run
    "integration/test_cargo_volumes.gd": 12,  # from a local run
    "integration/test_called_off_follow.gd": 12,  # from a local run
    "integration/test_cinematic_camera.gd": 11,
    "integration/test_comms_panel.gd": 11,
    "integration/test_debrief.gd": 11,
    "integration/test_missile_racks.gd": 11,
    "integration/test_vortex_clear_mouth.gd": 11,
    "unit/test_tour_book.gd": 11,
    "integration/test_blocked_station_lanes.gd": 11,  # from a local run
    "integration/test_vortex_slowing.gd": 11,  # from a local run
    "unit/test_target_list.gd": 11,  # from a local run
    "integration/test_beam_landing_parity.gd": 10,
    "integration/test_bench.gd": 10,
    "integration/test_brain_in_play.gd": 10,
    "integration/test_capital_markers.gd": 10,
    "integration/test_collapser_mode.gd": 10,
    "integration/test_drakh_raider.gd": 10,
    "integration/test_main_scene.gd": 10,
    "integration/test_menu_repeat_input.gd": 10,
    "integration/test_target_list.gd": 10,
    "integration/test_thrust_smoothness.gd": 10,
    "unit/test_core_state.gd": 10,
    "integration/test_tender_station.gd": 10,  # from a local run
    "integration/test_blast_reach.gd": 25,
    "integration/test_blast_threads.gd": 9,
    "integration/test_capital_orders.gd": 9,
    "integration/test_fused_beam_and_jets.gd": 9,
    "integration/test_reaction_mass.gd": 9,
    "integration/test_station_ai.gd": 9,
    "integration/test_stealth_fights.gd": 9,
    "unit/test_sweep_math.gd": 9,
    "integration/test_beam_cost.gd": 8,
    "integration/test_bots_on_station.gd": 8,
    "integration/test_controls_screen.gd": 8,
    "integration/test_controls_screen_binding.gd": 8,
    "integration/test_destruction.gd": 8,
    "integration/test_ea_warlock.gd": 8,
    "integration/test_frame_position.gd": 8,
    "integration/test_grid_toughness.gd": 8,
    "integration/test_hulk_threads.gd": 8,
    "integration/test_pilot_kernels_in_play.gd": 8,
    "unit/test_evade_leash.gd": 8,  # from a local run
    "integration/test_audio_director.gd": 7,
    "integration/test_blur_at_cuts.gd": 7,
    "integration/test_capital_exit_ask.gd": 7,
    "integration/test_capital_missile_strikes.gd": 7,
    "integration/test_capital_rebase_answers.gd": 7,
    "integration/test_evade_leash.gd": 7,
    "integration/test_flight_batch.gd": 7,
    "integration/test_list_menus_wrap.gd": 7,
    "integration/test_stopped_ships.gd": 7,
    "integration/test_target_preview.gd": 7,
    "unit/test_bench_layout.gd": 7,
    "unit/test_bolt_cannon_rows.gd": 7,
    "integration/test_capital_beams.gd": 6,
    "integration/test_capital_helm_turns.gd": 6,
    "integration/test_cockpit_screens.gd": 6,
    "integration/test_engine_audio.gd": 6,
    "integration/test_gravity_movers.gd": 6,
    "integration/test_respawn_in_play.gd": 6,
    "integration/test_rock_bodies.gd": 6,
    "integration/test_wing_replenish.gd": 6,
    "unit/test_bot_crew.gd": 6,
    "unit/test_hangar_motion.gd": 6,
    "integration/test_gate_sunlit_take.gd": 6,  # from a local run
    "integration/test_batch_landing.gd": 6,  # from a local run
    "integration/test_ai_retreat.gd": 5,
    "integration/test_ai_think_rate.gd": 5,
    "integration/test_ally_pool.gd": 5,
    "integration/test_capital_event_sounds.gd": 5,
    "integration/test_every_mission.gd": 5,
    "integration/test_explosion_lod.gd": 5,
    "integration/test_ram_scale.gd": 5,
    "integration/test_ship_choice.gd": 5,
    "integration/test_showcase_display_models.gd": 5,
    "integration/test_target_dome.gd": 5,
    "unit/test_brain_think_parity.gd": 5,
    "unit/test_driver_step.gd": 5,
    "unit/test_row_commands.gd": 5,
    "unit/test_comms_orders.gd": 1,  # from a local run
    "integration/test_starfury_breakup.gd": 5,  # from a local run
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
# Fourteen: GUT grew to 307 minutes, and files without a weight put two of the ten shards past the timeout; fourteen put each
# near 23.
# Fifteen: the dock and new ships' tests left fourteen past 60 % of the timeout.
# Eighteen: files without a weight put one of the fifteen at 37 minutes on Linux and past the timeout on Windows; GUT is at 401
# minutes, and eighteen put each near 22.
SHARDS = 19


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

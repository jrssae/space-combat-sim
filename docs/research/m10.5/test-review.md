# M10.5-T04: test-suite review (shorter test times)

> **Research only. Nothing was removed or changed.** Branch `m10`, reviewed at `59836bc6` (the branch has moved on by planning commits
> only, `f520d029`). Written 2026-12-05. Format follows `docs/history/research/test-review/removal-candidates.md`.

## Sources and how far to trust the numbers

- **GUT timings**: CI run `47438841057` (branch `m10`, commit `47438841`, green, 2026-12-04), the seven GUT shard logs. Per test file and
  per test: the gap between GUT's "start of test" lines. Sum over all 642 files: **10,968 s of runner time (183 min)**; 83 files of 30 s
  or more hold **9,241 s (84 %)**; 371 files take under 1 s. GUT's balance tests were off (`GUT_BALANCE=0`), `GUT_SLOW=1` on.
- **Python timings**: the six Python shard logs of the same run (1,954 tests, **7,051 s**, 117 min). `unittest -v` prints no durations, so a
  test's time is the gap to the previous finished test. **A class's `setUpClass` build lands on the alphabetically first test**, so
  a big number on one test can be its class's build. Where that matters the note says so.
- **Rust**: 442 tests, 56 s to compile, 0.6 s to run (same log, shard 1). The smokes: about 100 s for twelve runs.
- All times below are **CI runner seconds** (2-core runner). oscar's ratio to CI is unknown; savings scale with it. Nothing was run
  locally (the instructions forbid the long fights; the short files are already 0 to 1 s).
- Old numbers in `timings.md` (m5, 2026-11-09) are out of date: the suite has grown from 3,299 to **5,687 GUT tests** and the slow
  scenario files (station, docking, gate jumps, capitals) now dominate.
- **CONFIRMED** = I read the test code and the saving is real. **PLAUSIBLE** = inferred from names, headers and timings: read both sides
  before acting. Every proposal keeps each `tests/fixtures/parity/*.json` read, the damping guard, `test_the_kernels_hold_no_engine_type`
  and the 1-vs-6 / threaded-vs-delayed tests (CLAUDE.md).

## Where the time is (CI runner seconds)

| Group | Files | Time | Share of GUT |
| --- | --- | --- | --- |
| Gate jumps and vortices (`gate_jump*`, `jumpgate_in_play`, `vortex_*`, `gate_civilian_departure`) | 8 | 1,199 | 11 % |
| Station, docking, cargo, liners, launch bay | about 25 | 2,784 | 25 % |
| Faction fights (Sentri, Frazi, Sky Serpent, Nial) | 4 | 721 | 7 % |
| `civilian_escort` (771), `tutorial` (275), `tutorial_lessons` (143) | 3 | 1,189 | 11 % |
| Tier / tolerance / parity fights (`tier_outcomes`, `brain_tolerance`, `flight_parity_fight`, `weapon_rows_battle`) | 4 | 612 | 6 % |
| 1-vs-6 thread tests (`*_threads.gd`, 15 files) | 15 | 410 | 4 % |
| Everything else (about 570 files) | | about 4,000 | 36 % |

Slowest single tests: `liner_visit` 311, `civilian_escort::a_fought_run_ends_each_wave...` 246, three faction fights 211 each,
`tier_outcomes::an_even_fight...` 181, `brain_tolerance` 181, `gate_jump_hazards::a_jump_asked_at_speed_from_the_side...` 172,
`gate_jumps_back_to_back` 169, `freighter_cargo::each_saturn...` 137, `civilian_escort::a_saturn_8_crosses_the_belt...` 134.

## Summary table

"Saved" is CI runner seconds in the tier named. "Balance +" is time that moves into `--balance`/`--full`, not saved overall.

| Id | File(s) | Status | Action | What keeps the coverage | Saved | Tier |
| --- | --- | --- | --- | --- | --- | --- |
| R1 | `test_centauri_sentri_fight`, `test_narn_frazi_fight`, `test_drazi_sky_serpent_fight` (and `test_minbari_nial_fight`'s slow half) | CONFIRMED (same code) / PLAUSIBLE (one seed is enough) | shorten: `SEEDS` 3 to 1 in the standard tier, 3 seeds behind `BalanceTests`; merge the four into one table-driven file | the placement test (0 s) and one seed's fight; balance keeps 3 seeds | 420 (Balance +420) | standard |
| R2 | `test_civilian_escort::a_fought_run_ends_each_wave_at_three_left_before_the_next_comes` | PLAUSIBLE | move tier: `BalanceTests.skip`, like its six seed siblings | the scripted-wave tests in the same file, `test_wave_director` | 246 (Balance +246) | standard |
| R3 | `test_tier_outcomes`: the even fight (181), the cruiser fight (60), far missiles (62) | PLAUSIBLE | move tier: statistical fairness judgements on held-out seeds | the duel test (45 s) stays; `test_tier_fire`, `test_tier_handover`, `test_clock_ticks` keep the tier's mechanics | 303 (Balance +303) | standard |
| R4 | Gate-jump family: drop the 1 km/s case; fold `jumping_again_*` (89 + 71) into one three-jump flight; make `vortex_keep_out`'s wingmen-jump test and `back_to_back` one | PLAUSIBLE | merge / remove | `gate_jump_at_speed` 200 m/s and 3 km/s, `jumpgate_in_play` first test, `back_to_back` (3 jumps with the wing) | 300 | standard |
| R5 | `test_docking_traffic::the_player_docks_twice_through_the_stations_run...` vs `test_docking::a_second_dock_with_civilians_at_the_bay_goes_through...` | PLAUSIBLE (same title and set-up by name) | remove one | the kept one (`test_docking`, 68 s, or traffic 92 s: keep the shorter) | 68 | standard |
| R6 | `test_liner_traffic::a_liner_at_its_spot_sends_both_shuttles_into_the_docking_bay_and_takes_them_back` (72) vs `test_liner_visit` (311, the whole visit with two cycles) | PLAUSIBLE | remove the traffic one | `liner_visit` | 72 | standard |
| R7 | `test_station_goto`: eight 31 s survival runs | PLAUSIBLE | shorten: 30 s to 12 s after the launch ends (a ram happens inside the first seconds of contact); the 8 points stay | the eight points stay, only the wait shrinks | 150 | standard |
| R8 | `test_encounters`: the three "keeps its pace / does not stall" tests (61 + 60 + 59) | PLAUSIBLE | merge into one run that asserts all three | the merged test | 90 | standard |
| R9 | Bench and cost files that only record: `test_station_jolt_cost` (69), `test_mine_cost` (21), `test_ai_think_time` (20), the slow `test_bench` runs | CONFIRMED (`WallClockBudget` only records on CI) | move out: into `scripts/bench_quick.sh` | the deterministic work-count tests stay (`test_bench` harness tests, `test_mine_field`) | 130 | standard |
| R10 | Console smokes `rebase`, `destruction`, `damage` in `run_tests.sh` | CONFIRMED (same commands as GUT, D6/E25/E26) | remove 3 of 12 | `test_rebase_in_play`, `test_destruction`, `test_damage` | 25 | standard |
| R11 | Python `test_ea_asimov::test_a_crew_shuttle_backs_onto_each_collar_clear_of_the_hull` | CONFIRMED (cost), PLAUSIBLE (symmetry) | shorten: the left collars only (the right ones are asserted mirrored), 9 poses (corners and centre) instead of 28 | the left collars plus the existing twin assertion | 380 | python |
| R12 | Python "a different seed changes the wear but not the design" in 11 asset files (Starfury 125, raider 65, Brezebel 62, Skylark 55, EA shuttles 46, EA work ships 36, Bokmai, Narn transport, ...) | PLAUSIBLE | merge: keep Starfury and Saturn 3 freighter; the others lose it | the two kept; the shared wear/texture code path | 320 | python |
| R13 | Python `test_saturn_family::SaturnDeterminismTests::test_same_seed_gives_byte_identical_output` (202) | PLAUSIBLE | shorten: `saturn_3_freighter` and `saturn_8_transport` only (its docstring: "every variant shares the code path it checks") | the kept two; `test_parallel_build` | 120 | python |

**Total if all taken:** standard GUT about **1,800 s (16 %)**, Python about **820 s (12 %)**; balance gains about 970 s.
The 15 thread tests and the E1 to E22 overlaps are not in the table: see "Not worth it".

## Notes

### R1: faction fights
`test_centauri_sentri_fight.gd` and `test_narn_frazi_fight.gd` differ only in names (`diff` shows 12 changed lines in 124); the
Sky Serpent file has the same shape, the Nial file adds a balance test. Each flies three seeds (1 to 3) of a 4-v-4 for up to 420 s of
sim time at 6x, about 70 s a seed, and asserts only that both sides landed a hit and a ship was lost within 420 s. The 3 seeds
cost 2 x 70 s more than one seed would, to check the same three lines. The "who wins" verdict is printed, not judged.
Suggested shape: one `test_faction_fights.gd` with a table `{scenario, pilot, hull ids}`, one seed in the standard tier,
seeds 1 to 3 (and the existing balance judgement) behind `BalanceTests`. Add the files to `tests/balance_suite.txt` if the
seeds move. The Nial test's balance half already follows this pattern.

### R2 and R3: fought runs that judge rather than guard
Both `a_fought_run_ends_each_wave_at_three_left...` (it asserts a script outcome of a whole fought escort) and the tier's
"even fight" / "cruiser" / "missiles" tests judge how a fight comes out against a reference ("ends as it does at full fidelity"
within a 1/3 win-share spread). The file's own six seed siblings are already `BalanceTests`. The tier's mechanics stay in
`test_tier_fire` (22 tests, 129 s), `test_tier_handover`, `test_clock_ticks`. Ask the maintainer: the tier's fairness
(architecture §17.14) is an acceptance rule, so keeping the duel (45 s) in standard and moving only the three fights is the safe cut.

### R4: gate jumps
Eight files fly the same gate ritual (target, hold X, autopilot, orange vortex out, blue vortex back) with a variation each:
speed (`gate_jump_at_speed`: 200 m/s about 20 s, 1 km/s 104 s, 3 km/s 118 s), side approach (`hazards`), wing in tow
(`back_to_back` 169, `vortex_hold` 134, `vortex_keep_out` 99), jump again (`jumpgate_in_play`: 89 + 71). The 1 km/s case
"runs through the mouth" like its two neighbours; the 3 km/s case adds the overshoot. Read the set-up of
`jumping_again_*` against `back_to_back` before folding. Keep one wing-in-tow test per distinct claim (formation, hold, keep-out).

### R5, R6: near-duplicate scenario tests
`test_docking.gd::a_second_dock_with_civilians_at_the_bay_goes_through_and_they_dock_after` and
`test_docking_traffic.gd::the_player_docks_twice_through_the_stations_run_of_civilians_and_they_dock_after` have the same
claim in their titles; read both set-ups, keep the one that uses the station run's traffic if it asserts the civilians' docks.
The liner pair: `liner_visit` is the end-to-end test (gate, standoff, two shuttle cycles, leave); `liner_traffic` sends both
shuttles in and back once.

### R7: `test_station_goto`
Eight tests, each boots the station and waits 30 s after the launch (31 s each in the log). The claim is "not rammed or hurt";
the interesting seconds are the first ones at the tour point. Halving the wait saves about 150 s without dropping a tour point.

### R9: benchmark-like tests in the gate
`WallClockBudget.assert_under` records and passes on `CI=true`, so on CI these cannot fail; on oscar they assert on a noisy
wall clock. `test_ai_think_time` (20 s) compares `AiPilot` with M2's `AttackBrain` (still in `src/ai/`, used by the AI tests); since M4-T17 the
pilots think in the native batch, so check what `ai.think_us` still measures (old F2). `test_station_jolt_cost` prints medians
and asserts under 1 ms a tick. These are what `scripts/bench_quick.sh` is for.

### R11: the Asimov collar test
It builds 4 ports x 28 poses (centred, then 3 x 3 x 3 offsets and rolls), each an all-pairs polygon gap against every collision shape of
the liner: 467 s on CI, the single largest Python test. The ports are asserted mirrored (`twin` check just above), so the right
collars repeat the left ones; the worst case over a 3 x 3 x 3 grid is on its corners for a gap that varies this smoothly (check once
by running the full grid and the corners and comparing).

### R12, R13: seed and determinism checks repeated per hull
11 asset files build the asset a second time with `seed=7` to show the albedo hash changes while the triangle count and design stay;
the code path (`BuildContext` seed, texture wear) is shared. One build costs the class's `setUpClass` again: Starfury about 125 s,
raider 65, Brezebel 62, Skylark 55, EA shuttles 46 (CI estimates from the first-test gaps; the m5 `--durations` run measured 128 / 47 / 16 / 25
on the maintainer's machine). The hull-specific half (the hardpoints do not move) is also what each hull's own recipe test pins.
The Saturn determinism loop builds all five Saturns twice at coarse spacing for 202 s.

## Re-check of sections E to H of `removal-candidates.md`

Section A to D were applied in M6-T18; the entries still standing from C and D were kept by the maintainer. State today:

| Entry | Still valid? | Time at stake | Verdict |
| --- | --- | --- | --- |
| E1 weapons vs pulse-cannon gate | yes (all 6 tests still there) | `test_weapons` 0 s | not worth it (no time) |
| E2 weapon charge vs capacitor | yes | 0 s | not worth it |
| E3 hit resolver / friendly fire / hit scale | yes | 0 to 1 s | not worth it |
| E4 rams (collision layers vs ram damage) | yes | 17 + 14 s | PLAUSIBLE: keep one of the three `collision_layers` ram tests, about 8 s |
| E5 break-up "third set" x4 | yes | 0 to 5 s | not worth it |
| E6 pooled nodes never move | yes | 1 s | not worth it |
| E7 raider flight vs ship physics | yes | `raider_flight` 17 s | not worth it |
| E8 empty tank x4 | yes | 7 to 9 s | not worth it |
| E9 textured hull drawn x5 | yes | 0 to 1 s | not worth it |
| E10 canopy cleared | yes, still in `test_speed_and_autotrack` (65 s file) | 65 s file, 2 tests | move the two tests into `test_ship_scene`; time only if the file's set-up is the cost: check |
| E11 muzzle and explosion lights | yes | 21 s | PLAUSIBLE: the 60 ms flash test pair, about 3 s. Keep one explosion test driven through `advance` (see removal-candidates header) |
| E12 `test_main_scene` input tests | **partly gone**: the two buoy tests (`target_next_selects_the_nearest_buoy`, `holding_dpad_up...`) no longer exist; `test_rebase_keeps_flying` still does | 10 s | gone or not worth it |
| E13 multi-ship vs targeting | yes | 1 s | not worth it |
| E14 raider layout fixture | yes (`test_raider_layout.gd`, 4 tests) | 0 s | PLAUSIBLE (stale copy risk, no time) |
| E15 skipped-run test x3 | yes: `test_mission_skip` (51 s file), `test_mission_sequencer`, `test_civilian_escort` | 51 s file | PLAUSIBLE: drop the bare-world copy or the real-scene copy: `mission_skip::a_skipped_run_leaves...` takes 48 s |
| E16 20 live triggers x3 | yes | 0 to 11 s | not worth it |
| E17 menu pages | **partly gone** (`test_settings_and_controls_open_in_the_frame_and_go_back` and `test_the_settings_entry_opens_a_settings_page` no longer exist) | 3 to 10 s | gone |
| E18 boot routing | yes | 2 s | not worth it |
| E19 `test_controls_screen` vs `test_binding_capture` | yes (36 tests, 15 s now) | 15 s | no longer the slowest UI file; not worth it |
| E20 profile migrations | yes (not duplicates) | 0 s | keep |
| E21 console key / B tap-hold | **`test_b_is_tap...` gone**; `test_console_key_is_never_bound` stays | 0 s | keep |
| E22 `test_measure_exec` | yes | 0 s | not worth it |
| E23 three waves cleared x5 | yes | `m2_run` 13, `wave_director` 32, `rebase_in_play::a_sandbox_fight_with_wingmen_rebasing...` 53; `m3_sandbox` is balance now | PLAUSIBLE: the rebase sandbox fight (53 s) repeats `wave_director` + the rebase tests: about 53 s |
| E24 dogfight scenario x4 | partly: `test_dogfight` is balance-gated (25 s standard) | `ai_ram` two dogfights 68 s, `m3_run` 26 s | PLAUSIBLE: `ai_ram::a_committed_rammer_hits_its_target_in_at_least_8_of_10_runs` (42 s) shortened to 5 runs: about 15 s |
| E25 rebase smoke vs `rebase_in_play` | yes | 5 s | R10 |
| E26 destruction smoke vs `test_destruction` | yes | 8 s | R10 |
| F1 wall-clock budgets | yes: `WallClockBudget` records on CI. Users: `rebase_in_play`, `m2_run`, `m3_run`, `ai_think_time`, `hit_resolver`, `world_frame` | 85 + 26 + 20 + 13 + 1 + 0 | R9 covers the cost-only files; the rest also drive real scenarios, keep |
| F2 `test_ai_think_time` vs `AttackBrain` | `AttackBrain` still exists and the test still compares with it by wall clock | 20 s | R9 |
| F3 tolerance halves (`brain_tolerance`, `flight_parity_fight`, `weapon_rows_battle`, `tier_outcomes`) | **closed for time**: `brain_tolerance`'s tolerance half reads the same threaded run as its exact half (no second fight); the recordings stay read by the exact half either way. `flight_parity_fight` (52 s) and `weapon_rows_battle` (31 s) are single runs too | 0 s saved by dropping the tolerance halves | keep; only `tier_outcomes` has time at stake (R3) |
| F4 pending fights | **changed**: `BalanceTests` moved the dogfight, sandbox and turret balance out of the gate; `test_dogfight` runs 25 s, `test_m3_sandbox` 1 s, `test_turret_balance` 0 s in standard | done | applied since m5 |
| G1 civilian-hull Python files repeat a contract | yes, still (`brakiri_bokmai` 43 tests, `saturn_family` 182, ...) | a parameterised contract saves code, not build time (builds dominate) | not worth it for time |
| G1b most Python time is `setUpClass` builds | yes, now worse: `ea_asimov` 1,079 s, `saturn_family` 820 s, `ea_omega_*` 1,022 s over 3 files | see R11 to R13 and S3 | |
| G2 determinism tests per asset | yes | R12, R13 | PLAUSIBLE |
| G3 `test_textured_hulls` vs per-asset contract | not checked in detail (`test_textured_hulls` 164 s, `test_textured_mesh` 206 s: both rebuild the Starfury and other hulls) | S3 | |
| G4 `test_mesh_only.py` | keep | tiny | keep |
| H1 Rust tests never run | **fixed**: `rust_tests` runs 442 tests in `run_tests.sh` and CI (56 s compile, 0.6 s run) | | applied |
| H2 fixture tests | keep | | keep |
| H3 stale names (`warp_is_fixed_at_one_in_m1`, `environment_accel_is_zero_in_m1`) | not re-checked: no time | | |
| C7 `PlaceholderScreen` | still dead: only `src/frontend/placeholder_screen.gd` mentions it | | report to the maintainer |

## Not worth it (so the next reader does not redo it)

- **E1 to E22 as a block**: nearly all their files run in 0 to 17 s; the total at stake is under 60 s for about 40 tests.
  The risk (losing a wiring or input-path test) is higher than the gain. The 15 `*_threads` files (410 s) are the
  required identity tests (CLAUDE.md); only a shorter duration could save time, and none was verified.
- **The stand-ins are not stale**: `CapitalStandin` is the capital body (used by 20+ files in `src/`), `StandinDirector` by the tier and
  bench. `MissileStandin.steer` was still `test_missile_kernel`'s oracle then (since M9.6-T04 the recording `tests/fixtures/parity/missile_kernel.json` replaced it, and the function is gone), so `test_missile_guidance` (7 tests, 0 s) stays.
- **Tests that assert nothing**: a grep for `assert_true(true)`, `assert_eq(1, 1)`, `assert_false(false)` finds none; M6-T18 removed
  `test_runner_works`. `test_bench.gd` (17 tests, 94 s) asserts counts and presence, which is its own header's stated claim.
- **Rust tests**: 442 tests, 0.6 s: nothing to cut; only the 56 s compile counts (see S4).

## Non-removal speed-ups

| Id | Change | Estimate | Tier |
| --- | --- | --- | --- |
| S1 | **`run_tests.sh --jobs N`**: run `GUT_SHARD=k/N` processes in parallel, and the Python tests as one more process (`scripts/python_shards.py` already splits them). The lock scripts let readers overlap; CI already runs 7 GUT + 6 Python shards this way. Needs `N` x the RAM of one headless Godot | oscar's two hours down by about N times, bounded by the slowest shard; the one-process GUT total is 183 min of CI time | standard, full |
| S2 | **Re-weight the shards**: `scripts/gut_shards.py` WEIGHTS are from run `44828040201` (M8-T17): `test_cargo_bay` (380 s) has no entry, `test_civilian_escort` is 979 (now 771), `test_tutorial` 255 (275). GUT shards finished between 28 and 36 min in run `47438841057`. `scripts/python_shards.py` has `test_ea_asimov` at 280 (now about 1,079): the Python shards ran 12 to 29 min | CI critical path: GUT 36 to about 31 min, Python 29 to about 18 min | CI |
| S3 | **Share asset builds between Python classes**: the Starfury is built by `test_starfury_aurora` (2 classes, 252 + 82 s), `test_textured_mesh` (84 + 105 s), `test_textured_hulls`; the station by `test_babylon5_station` (200), `test_station_sections` (219), `test_station_hardpoints` (173), `test_b5_interior`. A process-wide cache keyed by `(asset, seed, options)` like `omega_fixture.py` does for the Omega's modules | 300 to 600 s when one process runs the modules (an unsharded run); less on CI shards | python |
| S4 | **Build the native library once**: `build_native_or_fail` (46 s) and `rust_tests` (56 s) compile `scs_native` twice; `cargo test --release --lib` and the release build share dependencies only. Skipping the second compile on CI shard 1 is not possible without a shared target dir, but `scripts/run_tests.sh` can run `cargo test` after the build in the same target dir (already so locally) | about 0 to 50 s | all |
| S5 | **Raise the sim speed of the long scenario flights** the way the gate and docking files already do (`Engine.time_scale` and physics rate together): `test_liner_visit` (40 min of flight), `civilian_escort::a_civilian_taken_from_its_routes_end...` (123 s), `a_saturn_8_crosses_the_belt` (134 s) | PLAUSIBLE: up to 100 to 200 s if the headless step has headroom; check the step stays under the tick budget | standard |
| S6 | **A slow tier that is not the merge gate**: the standard tier runs `GUT_SLOW=1`. The 12 slowest scenario files (liner_visit, station_goto, strike_carrier, launch_bay, ...) are sound regression tests but each is a 100 to 300 s run; moving the least-changed ones (those untouched for a milestone) to `--full` is a maintainer policy call, about 1,000 s | policy | standard |

## Totals

| Tier | Now (CI runner s) | Saving, removals (R) | Saving, speed-ups (S) | Notes |
| --- | --- | --- | --- | --- |
| standard GUT | 10,968 | about 1,800 (R1 to R10) | S5 100 to 200; S6 about 1,000 if the maintainer agrees | no coverage dropped that a kept test lacks, except R3 moves a rule to the balance tier |
| Python | 7,051 | about 820 (R11 to R13) | S3 300 to 600 on an unsharded run | |
| Rust | 56 compile + 0.6 | 0 | S4 0 to 50 | |
| smokes | about 100 | 25 (R10) | | |
| balance | not measured here | +970 (R1 to R3 moved in) | | the balance tier grows; it is not a gate |
| quick | unchanged | 0 | | none of the removals touch `tests/quick_suite.txt` files |
| wall time on oscar | over 2 h | about 15 % from R | **S1 is the big one**: parallel shards, N-fold | |

Recommended order for the maintainer: **S1, S2**, then **R11, R1, R2, R3** (one task each, they are independent), then the PLAUSIBLE
scenario merges R4 to R8 one at a time, reading both sides first.

## As built in M10-T113 (awaiting the maintainer)
M10-T113 built R4 to R8 and S5 after reading both sides of each (round 1), then R1, R2, R3, R9 and S6 once the maintainer
approved them (round 2). Times are local seconds from the standard suite's `--jobs 3` JUnit files, before (`f4c6f742`), after
round 1 (`863860b2` plus its changes) and after round 2 (`7b9a6c2d`), all on `m10`, which gained other tasks' tests in between;
CI seconds are the review's.

| Id | Built | Coverage kept | Saved |
| --- | --- | --- | --- |
| R4 | `gate_jump_at_speed` loses the 1 km/s case; `jumpgate_in_play`'s roll test folds into its three-jump flight; `vortex_keep_out`'s FORM ON ME test folds into `gate_jumps_back_to_back` | 1 km/s brakes inside the capped 10 km reach (its log: farthest 9.6 km) with the 3 km/s case's run-in (both 11.2 s, predicted 11.2 s); `gate_jump_hazards` flies 1.5 km/s from just inside 10 km. Jumps 2 and 3 of the three are asked rolled 60 and 180 degrees as the ship comes out, with the old roll test's two limits (under 10 degrees summed, under 5 degrees a second) on all three. Every wingman sent through on each of the three jumps is asserted alive, in sight, in its slot and within 2.5 km of the player, as the folded test did for two | 203 (`gate_jump_at_speed` 104, `jumpgate_in_play` 73, `vortex_keep_out` 27; `back_to_back` unchanged, 172) |
| R5 | `test_docking_traffic` removed | `test_docking_wings`' second dock with civilians at the bay asserts more on the fighter's side (waits beside the lane, no civilian within 60 m, no ram, a wingman docks too) and that both civilians dock after; the station run's own queue docking is `test_station_run`'s; the lane yield and the held queue have their own tests there | 100 |
| R6 | `liner_traffic`'s shuttle-trip test folds into `test_liner_visit` | the visit now also asserts each shuttle inside the station (off the radar), the liner's hull untouched, the gate expecting it as it leaves, and the cost under 200 us; "no trip starts once the stay is over" is a new unit test, `test_liner_shuttles` | 72 (`liner_visit` unchanged: 389 before, 356 after) |
| R7 | `test_station_goto` holds 12 s at the seven frame points | the eight points stay; the Cobra arm's point rides the turning drum (0.148 rad/s), so it keeps 30 s for the drum's parts to sweep past; the frame's points have nothing moving near a ship at rest (the drum point is 1.15 km off the axis, the drum's radius 417 m) | 127 (31 s a point to 13 s) |
| R8 | `encounters_pace`: the free-flight pace test folds into the no-stall test | not all three: the first flies its own pools (a patrol the two allies cannot fly) and `_pace` shoots raiders down, which the no-stall test must not (the cap has to fill). The merged run keeps every gap at 10 to 30 s plus what that event waited for room, the first within its gap, the run going, and the no-stall test's own four claims | 67 (the two tests took 67 and 61 s, the merged one 62 s) |
| S5 | the escort's civilian-only flights (`a_saturn_8_crosses_the_belt`, `a_civilian_taken_from_its_routes_end`) run at 8x instead of 4x (`CivilianEscortCase.LONG_FLIGHT_SPEED`; `_run_on` raises the steps a frame with it) | the same assertions on the same 1/60 s step | 146 (135 to 68 s and 141 to 63 s) |
| R1 | the four faction fight files become `test_faction_fights.gd`, one `FIGHTS` row each | the gate flies each fighter's gate seed (the Frazi seed 2, as seed 1 loses no ship on 4.8) until both sides hit and a ship is lost, plus the placement test; every seed to the end (the Frazi counted over its seeds) and F1 at time scale 1 are balance tests | 701 (786 to 85) |
| R2 | `civilian_escort_crossing`'s fought run is a balance test; the file joins `balance_suite.txt` | its six AI-fought siblings already used `BalanceTests` but were not listed, so `--balance` never ran them; now it runs all seven | 284 (360 to 75) |
| R3 | `tier_outcomes`' even fight, cruiser fight and far missiles are balance tests | the duel's to-hit check stays in the gate; `test_tier_fire`, `test_tier_handover` keep the tier's mechanics | 303 (348 to 45) |
| R9 | `test_station_jolt_cost`, `test_mine_cost`, `test_ai_think_time` skip unless `GUT_BENCH=1` (`BenchTests`); `bench_quick.sh` runs them first | the three still run, with their budgets, in every quick check (all three passed in a trial run, 110 s); `test_bench`'s harness tests stay in the gate | 110 |
| S6 | the ten files below skip unless `GUT_FULL=1` (`FullTests`): `--full`, and CI's nightly and manual runs (Linux shards on schedule and dispatch, `windows-full` always) | all ten passed with `GUT_FULL=1` in a staged copy (64 tests, 830 s); `test_full_tests` checks the switch, the files and both setters | 897 |

Round 1: 715 s less runner time in the files touched. Round 2: 2,295 s more (R1 701, R2 284, R3 303, R9 110, S6 897); GUT runner
time 12,471 s before T113, 9,303 s after. Final standard run, `--jobs 3`, `7b9a6c2d`: 3,606 s wall (about 150 s of it waiting
for the shared Godot lock), GUT shards 2,805, 3,092 and 3,226 s, wall-clock files 214 s, Python 2,199, 2,231 and 2,167 s, smokes
209 s. Its three failures are not T113's: `test_driver_step`'s hosted-step rows (M10-T115's native line-up, `38d88acf`),
`test_game_services`' tick priorities (fixed later by M10-T115, `776e1d4d`) and `test_textured_hulls`' station sections (34
against 32, from the Babylon 5 asset built in the copy).
Round 1's standard suite, `--jobs 3`, wall time: 4,724 s before, 4,496 s after (slowest
GUT shard 4,393 to 4,039 s); other agents' runs shared the machine both times, and in the second a shared-asset build queued
behind the shards held the smokes back (2,606 s against 209 s), off the critical path.

S5 and the liner: `test_liner_visit` ran at 8x and failed at 16x and 32x (3 and 1 of the 4 docks, shuttle rams). T113 blamed the
bay doors; M10-T121 found the cause in the far ships' think periods, counted in engine ticks rather than sim time
(`SimClock.ticks_per_second()`, `0d381f36`), and the visit now flies at 16x and at 32x. T113 left it at 8x.

S6, as approved and built: the slow files with no commit since 2026-11-21 (untouched through M9, M9.5, M9.6 and M10 so far), by
CI seconds (local in brackets): `test_vortex_hold` 134 (133), `test_cargo_carry_clearance` 216 (101), `test_gravity_orbit` 93
(127), `test_station_tour` 93 (93), `test_ai_attack` 90 (90), `test_turret_defense` 89 (89), `test_nav_goto` 73 (72),
`test_ai_ram` 68 (66), `test_speed_and_autotrack` 64 (64), `test_heavy_cannon` 62 (62); about 980 s of CI time, 900 s locally.
Their last commits are from 2026-11-02 to 2026-11-20 (M4 to M8); none reads a parity recording or holds a damping, kernel or
thread test. Left out: `test_station_wing_follow`, `test_civilian_flight`, `test_flight_fight` (threaded-vs-delayed and 1-vs-6
tests), `test_station_jolt_cost` (R9), and `test_station_goto` and `test_vortex_keep_out` (changed here).

# Parity recordings (M4-T37)

M4-T37 removed the GDScript paths that the native code was paired against (Q67). Before each path went, its parity test
recorded what the GDScript reference gave on the test's seeds into a JSON file here, and the test now compares the native
path with that recording. A test fails when the native result moves, as it did when both paths ran side by side.

- One file per test file, one entry per case. `ParityFixture` (`tests/fixtures/parity_fixture.gd`) reads and writes them.
- Values are plain JSON at full precision: vectors as `[x, y, z]`, integers past 2^53 as strings. Bulky outputs (a battle's
  rows every tick, a long log) are kept as a SHA-256 digest beside the counts a reader can check (hits, rams, ticks).
- The recorders are the tests themselves: each `ParityFixture.expected(file, case, recorder)` call runs its recorder when
  the run sets `SCS_RECORD_FIXTURES=1` (never on CI: with `CI=true` it refuses and reads the recordings).
- **Provenance.** Every recording was taken at `0586e3e`, the commit that added this file, where every GDScript path and
  switch still existed (`weapon_rows_battle.json` is the exception, below). The game and native code of `0586e3e` is the
  tag `m4-gdscript-reference` (`095c73d`, on `main`) plus only the start-up refusal (`src/game/main.gd`, `src/perf/native_lib.gd`), which no recorded path reads.
  After T37 the switches are gone, so a recorder run on a later commit records the native path; re-record only on purpose
  and say so in the commit.

**`weapon_rows_battle.json` is a native recording (M6-T07).** Its GDScript recording (918 hits, 446 by capitals, 174 beam
shots, 150 launches, 26 missiles shot down, 0 mines set off; taken at `0586e3e` and committed in `7987de4`) was made under
M4's moon stand-in, with the tier off (its default then) and the sim clock not reset. M6-T07 removed the moon, so the
battle was compared again with no gravity on either side, tier off, clock reset, seed 1: the GDScript stand-ins at
`0586e3e` give 920, 431, 185, 151, 24, 0 and the native rows at `c4e4d785` give the same 920 hits one for one (tick,
shooter, damage, relative speed); seed 2 likewise (728 hits), seed 3 too (717) but for the last digits of one missile's
relative speed. The stored case is that native battle in the bench's orbit of Epsilon III, tier off: 933, 420, 174, 151,
25, 1. For reference, at `0586e3e` under the moon with the clock reset both paths give 955, 470, 180, 151, 26, 0; with
the tier on (the default since M4-T23) the native battle's resolver lands 822 and 362 with no gravity and 802 and 359 in
orbit, since far ships' fire is then rolled by the tier and never reaches the resolver.

To record again from the GDScript paths, check out `0586e3e` (the tag has the paths but not the recorders) in a separate
worktree, build the library (`scripts/build_native.sh`), and run the test file with the variable set, for example:

```
SCS_RECORD_FIXTURES=1 GUT_SLOW=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd \
    -gtest=res://tests/unit/test_core_state.gd -gexit
```

The Q16 fights (`brain_tolerance.json`, `flight_parity_fight.json`) held two references each: the GDScript fight on the
single-thread step (Q16's reference, which the native code matched bit for bit on that step when recorded) and the native
fight on the delayed step (the threaded step's bit-for-bit reference). `brain_tolerance.json` holds only the native one
since its GDScript half was retired on Godot 4.8 (below). See each test's header for what is gated.

**M7-T16 re-recorded the native entries** (the raider rebuilt to its reference model: a new hull, hit volumes and muzzles move
every seeded battle with raiders in it). `ParityFixture.rerecorded(file, case, value[, key])` writes what the test just flew
when the run sets `SCS_RECORD_FIXTURES=1`; the Q16 fights record their `native` references from the delayed step, which the
threaded fight then matched bit for bit. Run, at the M7-T16 commit:

```
SCS_RECORD_FIXTURES=1 GUT_SLOW=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit \
    -gtest=res://tests/integration/test_brain_tolerance.gd,res://tests/integration/test_flight_parity_fight.gd,res://tests/integration/test_weapon_rows_battle.gd,res://tests/unit/test_bolt_rows.gd,res://tests/unit/test_core_state.gd,res://tests/unit/test_driver_step.gd,res://tests/unit/test_row_commands.gd
```

The GDScript entries (`gdscript`, `gdscript_*`) stayed as recorded at `0586e3e` on the old raider: `brain_tolerance` held
Q16's hits and mix against them and `flight_parity_fight` its hits and mix (both retired on Godot 4.8, see the last sections).
What moved (old → new): `weapon_rows_battle` 933, 420, 174, 151, 25, 1 → 779, 380, 144, 145, 25, 1; the 100-ship battle of
`bolt_rows`, `core_state`, `driver_step` and `row_commands` 62 → 67 hits (thinks 12 033 → 12 034 near and far, 8 238 → 8 239 far
rate; the row, command, hit and pilot digests new); `brain_tolerance` native hits furball 264, 315, 256 → 268, 248, 285, spread
355, 301, 298 → 330, 324, 293; `flight_parity_fight` 127 → 144 hits over 30 s, mix attack 18 evade 7 → attack 20 evade 5.


**M7-T48 re-recorded `weapon_rows_battle` alone**: the bench's 1 000 rocks became the generated asteroids (a shape and turn per
rock, one to three collision spheres each, in place of one sphere of the rock's radius), so the seeded battle flies among other
obstacles. HEAD before the change still gave 780, 380, 144, 145, 25, 1 against the stored 779, 380, 144, 145, 25, 1; with the
generated rocks the battle gives 704, 321, 132, 146, 25, 1 (capitals' hits 15 % down, outside the 10 % gate), the same on a
second run. No other recording holds rocks: the other battles are fighters only (`SeededBattle`) or furballs.


**M7-T64 re-recorded `mine_kernel` (`edge_of_a_trigger`, `belt_seed_23`)**: a blast sets off neighbouring mines and a touch sets one
off whoever's it is; trigger arithmetic unchanged. (`edge_of_a_trigger`: two mines go off from another's blast at tick 1;
`belt_seed_23`: blasts carry on from tick 0 and a fighter touches a mine at tick 801.)


**M7-T65 re-recorded `weapon_rows_battle` (`battle_100_seed_1`)**: the bench's mines are laid as groups in the fights, so the
100-ship battle sets off 36 mines instead of 1; hits, beams and missiles unchanged (704, 321, 132, 146, 25, 1 → 704, 321, 132,
146, 25, 36).


**M7-T64 also re-recorded `turret_kernel` (`seed_7`, `rebase_at_90`, `relation_changed_at_120`)**, found by the full check after
the commit: the miniature battle flies through a mine belt, and a blast now sets off its neighbours, so a few mines go off a few
ticks early. Only the mine fields of those ticks moved (mines set off, the mines' hits, the mines left to check: `seed_7` ticks
26-38, `rebase_at_90` 3-18, `relation_changed_at_120` 18-24); every turret's pick, aim and shot, every projectile made, every
kill and the end counts are byte for byte the old recording's (compared against the log of the commit before M7-T64, which still
gave the stored digests).


**M10-T14's follow-up re-recorded the native entries of every fight with Starfuries in it** (Q76: the Starfury fires both cannons
together, a pair every 0.25 s from a capacitor of 200 at +50/s, twice M5's bolts; a bolt still does 10). Run as M7-T16's command
above. What moved (old → new): `weapon_rows_battle` 704, 321, 132, 146, 25, 36 → 1 156, 340, 133, 145, 24, 36; the 100-ship
battle of `bolt_rows`, `core_state`, `driver_step` and `row_commands` 67 → 119 hits, 1 → 4 kills (thinks 8 239 → 8 242 far rate,
12 034 → 12 037; the digests new); `flight_parity_fight` 43 → 95 hits over 10 s and 144 → 247 over 30 s, mix attack 20 evade 5 →
attack 16 evade 9; `brain_tolerance` native hits furball 268, 248, 285 → 485, 537, 457, spread 330, 324, 293 → 568, 561, 515.
The GDScript entries cannot be flown again with two cannons, so both Q16 files print their hits against them, no longer gate
them; `brain_tolerance` then still gated the mix (within 5 points on every seed; retired on Godot 4.8, see the last section)
and both gate the native step bit for bit.

**Q79 re-recorded the same native entries**: the Starfury starts in alternating fire (one bolt every 0.125 s, the same bolt rate
as Q76's linked pairs). Run as M7-T16's command above. What moved (old → new): `weapon_rows_battle` 1 156, 340, 133, 145, 24, 36 →
1 315, 355, 147, 144, 25, 56; the 100-ship battle 119 → 89 hits, 4 → 3 kills (thinks 8 242 → 8 250 far rate, 12 037 → 12 042);
`flight_parity_fight` 95 → 98 hits over 10 s and 247 → 371 over 30 s, mix attack 16 evade 9 → attack 18 evade 7;
`brain_tolerance` native hits furball 485, 537, 457 → 680, 710, 644, spread 568, 561, 515 → 618, 888, 513. Its mix gate against
the GDScript fight fails on spread seed 1 (evade 5.5 points against the 5 allowed); left for the maintainer, not widened.

**Q80 re-recorded the same native entries**: a bolt hit's reaction counts from the first hit the pilot has not yet answered,
not the latest (under alternating fire a hit every 0.125 s kept resetting a 0.25 s reaction, so raiders evaded only once a burst
stopped). Run as M7-T16's command above. What moved (old → new): `weapon_rows_battle` 1 315, 355, 147, 144, 25, 56 → 966, 339,
127, 138, 24, 36; the 100-ship battle 89 → 93 hits (thinks 8 250 → 8 251 far rate; the player's battle 89 → 88 hits);
`flight_parity_fight` 98 → 54 hits over 10 s and 371 → 201 over 30 s, mix attack 18 evade 7 → attack 15 evade 10;
`brain_tolerance` native hits furball 680, 710, 644 → 368, 446, 394, spread 618, 888, 513 → 460, 427, 378. Its mix gate against
the GDScript fight passes again: worst furball 3.6, 2.2, 0.4 points, spread 1.4, 0.6, 0.3.

**M10-T15 re-recorded `turret_kernel.json`** (the seeded scene's 90 mines are `MineField`s now: they blast with the table's falloff, cause `blast`,
instead of a flat 200, and the log no longer carries `checked`; `weapon_rows_battle.json` and its counts are unchanged). Recorded from the
native path with `SCS_RECORD_FIXTURES=1 GUT_SLOW=1 ... -gtest=res://tests/unit/test_turret_kernel.gd`. `mine_kernel.json` is gone with
its test: the mine kernels' own cargo tests and `test_mine_field` replace it.

**M10-T76 recorded `blast_landing.json` from the GDScript landing** (`BlastResolver._land`, before the native batch), in the real
main scene (free flight, Babylon 5 in play): a fighter group with low hulls blowing in turn, an Omega with its sections nearly
spent taking torpedoes and energy-mine blasts and its death blast, Babylon 5's sections and grid, and an Omega dying beside a
100-mine line with raiders at its far end. Recorded with
`SCS_RECORD_FIXTURES=1 ... -gselect=test_blast_landing_parity.gd -gunit_test_name=test_blasts_and`; the file's 1-thread and
`delayed` cases read the same entry. Recorded again from the same GDScript landing (HEAD 1c57fc10's code in a staged copy) when
the native batch's commit added four probe blasts over the fighter group to time the landing a hull at a time (133 → 137
blasts, 80 → 140 hits, 126 events); the native batch matches it bit for bit.

**M10-T68 re-recorded `beam_landing.json` and `blast_landing.json` from the native batches** (HEAD's native library built from
its sources in a staged copy, `--build-native`), when the Omega was rebuilt to the Agamemnon reference: its new hull and
sections change where the beams and blasts land. Recorded with `SCS_RECORD_FIXTURES=1 GUT_SLOW=1 ...` and
`-gunit_test_name=test_beam_hits` and `test_blasts_and`, then every case run again against the new entries. What moved
(old → new): beams 1 171 → 1 171 hits, 19 → 11 damage events; blasts 143 → 142, 140 → 138 hits, 125 → 131 events, the
same with 1 and 6 threads, delayed and a slow frame.

**M10-T68 re-recorded `beam_landing.json` again** when a capital's brain began aiming at the box round a section's largest
collision volume instead of the section's own box (the maintainer's fix for the Omega's fuel section, two tanks with a gap
between): the Omega's beams land elsewhere on the target. Recorded on freshly generated assets (with the Starfury's pinned
centre of mass), native library built from the staged sources. What moved: 1 171 → 1 171 hits, 11 → 18 damage events.
`blast_landing.json` is unchanged and passes on the same assets.

**M10-T68 re-recorded `beam_landing.json` and `blast_landing.json` for the Omega's skin pass (Q109)**: the board behind the name
letter and the plate behind the emblem are left off, and the z-fighting pass moves flush fittings a few centimetres, so beams and
blasts meet the hull a little differently. Recorded on freshly generated assets, every case run again against the new entries.
What moved: beams 1 171 → 1 171 hits, 18 → 19 damage events; blasts 142 blasts, 138 hits and 131 events as before, their tick by
tick record changed.

**M10-T68 re-recorded both again for the bleed-through pass (Q109's v4)**: three pieces buried in other parts are left out, so a
few beam and blast points meet the hull a little differently; the counts are as before (beams 1 171 hits, 19 events; blasts 142,
138 hits, 131 events), the tick by tick records changed. Recorded on freshly generated assets, every case run again.

**M10-T68 re-recorded both again for the final flicker pass (2026-12-03)**: the drum rim's strips sat exactly 2 cm from the
plates under them and fought once imported in single precision, so the Omega's z-fighting pass now keeps 5 mm more
(`ea_omega.FLICKER_MARGIN_M`) and a few rim faces moved 3 cm. The counts are as before (beams 1 171 hits, 19 events; blasts 142,
138 hits, 131 events); the end states changed. Recorded on freshly generated assets, every case run again.

**M10-T68 re-recorded both again for the turrets on the model's own seats (2026-12-03)**: the twelve gun houses lost the
generated turret drawn inside each measured house, so their collision is now the measured house, gun block and platform. Beams
land as before (1 171 hits) with 17 damage events instead of 19; blasts as before (142 blasts, 138 hits, 131 events); the tick by
tick records and end states changed. Recorded on freshly generated assets, every case run again.

**M10-T68 re-recorded both again for the drum's lattice (2026-12-03)**: the collar fittings inside the drum's span moved from the
fixed `magazine` to the arms' `hangar_r` and `hangar_l`, so hits on the drum's fore-face lattice land on the hangars. Counts as
before (beams 1 171 hits, 17 events; blasts 142, 138 hits, 131 events); the tick by tick records and end states changed.
Recorded on freshly generated assets, every case run again.


**M9-T04 re-recorded** `brain_tolerance`, `pilot_kernels` and `turret_kernel`: the native kernels take their transcendentals from
the `libm` crate (the same bits on Linux and Windows) instead of the host's libm, so a few results moved in their last bits.
Run with the M7-T16 command's list plus `res://tests/unit/test_pilot_kernels.gd,res://tests/unit/test_turret_kernel.gd`; only
these three files changed, every other recording (the 100-ship battles, `flight_parity_fight`, `weapon_rows_battle`,
`core_state`, `sim_core`, `pilot_kernels_in_play`, `targeting_on_read`) still matches bit for bit. What moved (old → new):

- `brain_tolerance` native, `furball_50_seed_2` and `spread_50_seed_2`: one ship's position at 10 s (by 8e-6 m and 1e-4 m);
  hits (248, 324) and mix unchanged; the other four cases unchanged.
- `pilot_kernels` `avoidance` 10 of 600 filtered velocities, `ties` 6 of 400, by at most 4 and 2 32-bit ULP; no urgency
  verdict and no tie's side changed; `lanes` unchanged. **The moved `avoidance` and `ties` entries end their GDScript
  provenance** (`AvoidanceMath`, recorded at M4-T42): they are native self-recordings from here on; `lanes` is still the
  GDScript verdicts.
- `turret_kernel` `seed_7` 594 of 600 ticks, `rebase_at_90` 239 of 240, `relation_changed_at_120` 125 of 240: only each
  turret's logged aim error (`angle_to`, now `libm::atan2f`) moved, in its last digit; every pick, aim vector, shot,
  projectile made, hit, kill and the end counts are byte for byte the old log's (compared field by field against the build
  before M9-T04). Already a native recording since M7-T64.


**M9-T05: the recordings on Windows.** The recordings are Linux's bits. A run that goes through Jolt (not cross-platform
deterministic, D9.5), GDScript gameplay or the engine's trig (the host's libm) gives other last bits on Windows, so
`ParityFixture.exact()` (Linux, unless `SCS_PARITY_WINDOWS_MODE=1` forces the Windows mode there) decides per case whether the
recording is read bit for bit. The Windows mode never reads a Linux digest and never records. The 20 test files on `m9`:

- **Exact everywhere** (no Jolt step, no engine trig; stepped by hand), read in both modes: `contact_field`, `sweep_cells`,
  `bolt_sync`, `hit_broad_phase`, `hit_scale`, `targeting_on_read`; `mine_kernel`'s `edge_of_a_trigger`,
  `pilot_kernels_in_play`'s `facades`.
- **Pure native, exact with `libm`** (M9-T04), read in both modes: `pilot_kernels`.
- **Turned inputs, made portable**, read in both modes: `ram_sweep_cull`, `body_registry`, `sim_core`'s hit-sweep and ram cases.
  Their bases come from `PortableBasis.from_euler` (`tests/fixtures/portable_basis.gd`): the engine's products over a 64-bit
  `sin` and `cos` rounded to 32 bits, except at the angles where glibc's `sinf` or `cosf` is an ULP off that (about 1 % of
  them), whose values are stored in `engine_trig.json` (2 228 angles, one case per test). On Linux the engine's basis is used
  and each portable one must equal it (`PortableBasis.finish`), so no output was re-recorded.
- **Windows mode** (the recording on Linux; in the Windows mode the run is compared with itself in one process):
  `bolt_rows`, `core_state` (the battle and the selection signals; the melee and its Jolt contacts, 1 394 on Godot 4.8), `driver_step`,
  `row_commands`: the battle again on six threads, bit for bit, plus the counts (hits, drivers hosted). `sim_core`'s
  `flight_step_from_the_server`, `pilot_kernels_in_play`'s fight, `turret_kernel`'s three logs and `mine_kernel`'s belt: a
  second run, bit for bit. `brain_tolerance` and `flight_parity_fight` (slow): the threaded fight against the delayed step
  flown live, bit for bit; `flight_parity_fight`'s threaded fight against the delayed step flown live, bit for bit (its GDScript
  tolerance gate was retired on Godot 4.8, below).
  `weapon_rows_battle` (slow) needs nothing: it holds counts within 10 % of the recording, the same in both modes.


**M9-T20 re-recorded** `brain_tolerance`, `turret_kernel` and `weapon_rows_battle`, after merging `main` (M10's work in
progress, `d776625b`) into `m9` and moving M10's native code onto `libm` (35 calls on 29 lines in 11 files). Run with M9-T04's
list. Both sides had re-recorded `brain_tolerance` and `turret_kernel`, so the merge took `main`'s as placeholders; `main`'s
native build still gives them bit for bit on the merged tree, and every other recording (the 100-ship battles,
`flight_parity_fight`, `pilot_kernels`, M10's `beam_landing`, `blast_landing`, `capital_helm`, `damage_rules`) matches as it
was. What moved (old → new):

- `brain_tolerance` native, `furball_50_seed_2` and `spread_50_seed_2`: one ship's position at 10 s (by 4e-5 m and 5e-4 m),
  as at M9-T04; hits (446, 427) and mix unchanged; the other four cases unchanged.
- `turret_kernel` `seed_7` 594 of 600 ticks, `rebase_at_90` 239 of 240, `relation_changed_at_120` 125 of 240: only each
  turret's logged aim error (`libm::atan2f`), by at most 2e-7 of itself; every pick, aim vector, shot, projectile made, hit,
  kill, mine and the end counts are the old log's (compared field by field against `main`'s native build).
- `weapon_rows_battle` 966 → 967 hits (the other counts unchanged): not from this task. `origin/main` alone (its code, its
  native build, assets from its generators) gives 967 too, and the battle is not bit for bit from run to run: a run under the
  sharded suite's load gave 968 and 340 capitals' hits. Its gate (10 %) is what holds it.

**M9-T20: M10's parity files** take M9-T05's classes. The 23 test files on `m9` now: M9-T05's 20 less `mine_kernel` (gone
with its test in M10-T15), plus

- **Exact everywhere:** `damage_rules` (synthetic hulls and ops on the damage store: no Jolt, no engine trig).
- **Turned inputs, made portable:** `capital_helm` (still the GDScript helm's recording, within 1e-5). Its poses come from
  `PortableBasis.from_axis_angle` (the engine's `Basis(axis, angle)` in its own 32-bit steps) and its flips from
  `PortableBasis.from_euler`; 6 angles needed an entry (`engine_trig.json`'s `capital_helm_singles`). No output moved.
- **Windows mode:** `beam_landing` (the seeded battle, Jolt and GDScript: one thread against six, bit for bit) and
  `blast_landing` (the main scene: each case, one thread, the `delayed` step and the slow frame, against a six-thread run in
  the same process, and the six-thread case against a second one).


**M9.6-T04 re-recorded the Jolt-stepped recordings on Godot 4.8** (engine build `4.8.stable.official.6b1d9928d`, 2026-12-11, Linux).
Jolt 5.6 changed contact and friction handling, so every recording that flies bodies through it moved in its last bits
(the flight drifts from tick 3, the AI's commands follow two ticks later, the first hit lands differently near tick 80); the
cause and the full list are in [../../../docs/research/m9.6-jolt-drift.md](../../../docs/research/m9.6-jolt-drift.md). Re-recorded
from the native path, nine files: `sim_core` (`flight_step_from_the_server`), `pilot_kernels_in_play` (`fight_without_kernels`),
`core_state` (`battle_on_the_old_paths`, `melee_rams`), `bolt_rows`, `driver_step` (`battle_near_and_far`, `battle_far_rate`),
`row_commands`, `flight_parity_fight` (`native_30s`; `native_10s` unchanged), `brain_tolerance` (`native` of all six cases) and
`beam_landing`. The three GDScript references with no recorder (`flight_step_from_the_server`, `fight_without_kernels`,
`melee_rams`) were written with `ParityFixture.rerecorded` in one run and the tests put back to `stored`; `test_core_state`'s
`MELEE_CONTACTS` takes the new count. What moved: the melee's Jolt contacts 2 959 → 1 394 (rams 11 → 13); `flight_parity_fight`
30 s hits 201 → 200; `brain_tolerance` native hits furball 368, 446, 394 → 379, 445, 396, spread 460, 427, 378 → 462, 426, 378;
the 100-ship battle's hits (93), kills (3) and thinks as before, its row, command, hit and pilot digests new. The other 15
recordings (`weapon_rows_battle`, `blast_landing`, the kernels and the rest) are byte for byte as they were.

**Godot 4.8: `brain_tolerance`'s GDScript half retired** (the maintainer's decision, 2026-12-11). Its `gdscript` entries were
the 4.7.2-era fight on the GDScript brains, which the test's mix gate (each behaviour's share within 5 points) compared the
native fight against. That path is gone, so the entries could never be taken again, and an engine change that moved the mix
past the gate would have had no refresh path. The six `gdscript` entries and the mix gate are removed; the `native` entries
(re-recorded on 4.8 above) are byte for byte as they were, and the threaded fight still matches them bit for bit. The three
GDScript references with no recorder (`flight_step_from_the_server`, `fight_without_kernels`, `melee_rams`) are native
self-snapshots since the 4.8 re-record: they now hold what the native path gave on 4.8.

**Godot 4.8: `flight_parity_fight`'s GDScript half retired too** (the maintainer's rule, 2026-12-11: GDScript entries with no GDScript
left that runs are removed). The `gdscript_10s` and `gdscript_30s` entries and what compared the native fight against them (the
twin distance, the hits and the behaviour mix, all printed, and the check that the reference landed hits) are removed;
`native_10s` and `native_30s` are byte for byte as they were, and the threaded fight still matches them bit for bit. Every
recording that stays and was first taken from a GDScript path (`contact_field`, `sweep_cells`, `hit_broad_phase`, `hit_scale`,
`damage_rules`, `capital_helm`, `pilot_kernels` `lanes`, `pilot_kernels_in_play` `facades`, the `selection_check_signals` of
`core_state`) is held as the native code's regression snapshot: the native path reproduces it bit for bit, there is no GDScript
side left to compare, and none of it is re-recorded from GDScript.

**M9.6-T04: `ram_sweep_native.json`** replaces `tests/fixtures/ram_sweep_reference.gd` (a frozen copy of the GDScript ram sweep,
`RamSweepReference`, that `test_ram_sweep_native` ran beside the native kernel). Recorded on Linux, 2026-12-11, by running that
copy on the test's seeds (`capital_seed_6801`: 480 sweeps, 146 ram points, with the volumes each placed; `scale_seed_6802`: 40
sweeps of a fighter resized beside a capital); the native kernel gave the same points, bit for bit, and the same volumes placed
in the same run. The seeded hulls' turns are `PortableBasis` bases (class "turned inputs, made portable"): `engine_trig.json`
gained the cases `ram_sweep_native_capital` and `ram_sweep_native_scale`, and the recording is read in both modes.

**M9.6-T04: `RamBroadPhase` removed** (`tests/fixtures/ram_broad_phase.gd`, a GDScript twin of the native ram broad phase kept only
for `test_ram_broad_phase`; the maintainer's rule: GDScript kept only as a test oracle for code that now runs in `native/` is
removed). It had no recording to take: the test only checked its GDScript against properties of the pass (every pair whose spheres
meet is a candidate, order, far pairs skipped, contact pairs always in). Those eight checks are Rust tests of `kernels::ram::pairs`
in `native/src/kernels/tests.rs`, and the native pass keeps its recorded rounds in `sim_core.json`.

**M9.6-T04: `ram_tracker.json`** replaces `tests/fixtures/ram_tracker.gd` (`RamTracker`, the GDScript twin of `ScsRamTracker` that
`test_ram_tracker` ran beside it). Recorded on Linux, 2026-12-11, by running the twin and the native tracker side by side on the
test's 1 500-tick seeded run (six bodies, contacts, thrust, swept and kept pairs, rebases): they gave the same bits. Kept: every
landed ram (tick, hull, other, dv, severity, point, normal, relative speed; 2 945 of them, in digests of 100), the 2 832 answers to
the pair queries and the count of swept meetings (783). Pure native with no trig or Jolt, read in both modes.

**M9.6-T04: `missile_kernel.json`** replaces `MissileStandin.steer` (the GDScript proportional navigation `test_missile_kernel`
held the native kernel to). Recorded on Linux, 2026-12-11, by running that maths beside the kernel: the kernel's steering on 5 000
seeded inputs (digests of 100) and four seeded flights at a weaving target (every tick's velocity in digests of 100, the end point,
whether the target was kept); both agreed bit for bit. The weave is now a triangle wave in plain arithmetic, so no host sine enters
the flight and the recording reads the same everywhere.

**M9.6-T04: `turret_kernel.json` gained `turned_toward_seed_20`**, replacing `TurretStandin.turned_toward` (the GDScript limited
turn `test_turret_kernel` compared the native turn with). Recorded on Linux, 2026-12-11: the GDScript function's result for each of
the 4 000 seeded inputs (engine libm), run beside the native turn, which agreed within the test's 2 ULP. The test reads the
recording and keeps the 2 ULP tolerance, since the native turn takes its trig from the `libm` crate. The other cases of the file are
untouched (the diff is additions only).

**`lane_run.json` is a GDScript recording taken at `1cdae73f` (M10-T115).** Before the gate's line-up moved into the native
core (`native/src/lane_run.rs`), a one-off recorder ran `GateLineUp`, `GateFacing` and `GateAutopilot` as they stood at
`1cdae73f` on 300 seeded poses (seed 115) and stored each pose's inputs beside the answers, so every platform feeds the same
numbers; `-1` stands for INF. To record again, check out `1cdae73f` and call those functions on the stored inputs.
`test_lane_run_parity.gd` compares within its stated tolerances, since the two paths round the same maths in f32 and f64.

**M10-T152 re-recorded the native entries of every fight with raiders in it** (the raider built at its model's scale: 16 m long
and 34.7 m across, 2.17 times its old size, so its hit volumes, muzzles, mass and bounding radius of 18.3 m move every seeded
battle it flies in; a far fighter's rolled shot counts 0.85 of that radius, `ShipSpec.tier_target_scale`). A raider is hit about
twice as often as before. Run, with the rescaled raider built and the native library rebuilt:

```
SCS_RECORD_FIXTURES=1 GUT_SLOW=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit \
    -gtest=res://tests/integration/test_beam_landing_parity.gd,res://tests/integration/test_blast_landing_parity.gd,res://tests/integration/test_brain_tolerance.gd,res://tests/integration/test_flight_parity_fight.gd,res://tests/integration/test_weapon_rows_battle.gd,res://tests/unit/test_bolt_cannon_rows.gd,res://tests/unit/test_core_state.gd,res://tests/unit/test_driver_step.gd,res://tests/unit/test_row_commands.gd
```

What moved (old → new): `weapon_rows_battle` 967, 339, 127, 138, 24, 36 → 1 367, 374, 163, 144, 26, 36; the 100-ship battle
of `bolt_rows` and `core_state` 93 → 111 hits (`bolt_rows` 3 → 5 kills), of `driver_step` 93 → 111 at the far rate and
88 → 108 near and far (thinks 8 251 → 8 267 and 12 042 → 12 055), `row_commands` with it (the row, command, hit and pilot
digests new); `brain_tolerance` native hits furball 379, 445, 396 → 681, 722, 572, spread 462, 426, 378 → 718, 646, 530;
`flight_parity_fight` 54 → 136 hits at 10 s and 200 → 310 at 30 s, mix attack 15 evade 10 → attack 17 evade 8;
`beam_landing`'s battle 17 → 22 events; `blast_landing`'s scene 138 → 139 hits (counts 142, 138, 130 → 142, 139, 131).

**M10-T141 re-recorded `blast_landing` alone**: the assets are now built the same on every machine (NumPy without BLAS, its
AVX-512 loops off, portable math, canonical tie-breaks), and the hulls' collision moved with it (the Hyperion's reactor module,
the interceptor domes and the retro throats keep every corner now). Every other recording matched the rebuilt assets as it
was. Run alone, after rebuilding every asset (`scripts/gen_assets.sh`):

```
SCS_RECORD_FIXTURES=1 GUT_SLOW=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit \
    -gtest=res://tests/integration/test_blast_landing_parity.gd
```

What moved: only digests (the tick-by-tick chunks and the hulls' end state); the counts stay 142 blasts, 139 hits, 131 events,
the same with one and six threads, threaded and delayed.

**M10-T182 re-recorded `beam_landing` alone**: a capital's beam now goes off while a friendly craft crosses it. One of the first
Omega's own fighters flies through its beam, so that beam stays off from tick 118 to 175: the 26 beam hits on the fighter and 33 on the
other Omega are gone, and the same beam time lands on the other Omega afterwards. Every other hit is the same bit for bit. Run alone:

```
SCS_RECORD_FIXTURES=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit \
    -gtest=res://tests/integration/test_beam_landing_parity.gd
```

What moved: the hit digests of ticks 100 to 349 and the hulls' end state; the counts stay 1 171 hits and 22 events.

**M10-T150 re-recorded `blast_landing`'s end state**: the reference Babylon 5's 23 grid mounts became Q164's 17, and the end
state lists every mount's health, so its hash moved. The tick-by-tick chunks matched as recorded, and the counts stay 142
blasts, 139 hits, 131 events with one and six threads, threaded and delayed. Recorded on every asset rebuilt from the commit's
generators, as T141 says above.

**M10-T160 re-recorded `blast_landing`**: the grid's mounts were set into the hull (Q167): bays cut through the reference Babylon
5's skin, the deck casemates back-mounted, S3's twins moved under the bow's prongs as E3 and E1 under the frame ring. The station's
collision and the mounts' places moved, so every tick-by-tick chunk and the end state's hash moved; the counts stay 142 blasts,
139 hits, 131 events with one and six threads, threaded and delayed. Recorded alone on the assets rebuilt from the commit's
generators (the station and the three grid turrets; every other asset as T141 left it), with the command T141 gives above.

**M10-T160 re-recorded `blast_landing` again**: the recording above had been taken on a station built before the commit's last
generator inputs, so the commit's own build (reproducible bit for bit, rebuilt twice) failed it from tick 0. Recorded on the
station and grid turrets built from the commit's generators (with the bays' portable `hypot`), every other asset as T141 left
it; the counts stay 142 blasts, 139 hits, 131 events with one and six threads, threaded and delayed.

**M10-T45 re-recorded `weapon_rows_battle` as `battle_100_omegas_seed_1`**: M4's stand-in capitals are gone from the bench, so the
battle flies real hulls (`hull=ea_omega`: every weapon counted has a target in reach within the 30 s) with friendly fire at its
default. The counts are the hits the resolver landed, the capitals' share of them, their gun shots, beam hits, launches, shots
downed and mines set off: 1 298, 314, 1 638, 3 012, 90, 446, 8. A change to the Omega's weapons, the damage or the flight moves
them: record again on purpose, alone, and say so in the commit:

```
GUT_SLOW=1 SCS_RECORD_FIXTURES=1 .tools/godot/godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit \
    -gtest=res://tests/integration/test_weapon_rows_battle.gd
```

**The capital stand-ins' own cases are history (M10-T45)**: the stand-ins and their weapon rows are gone. `turret_kernel.json` and
`missile_kernel.json` are unchanged; the tests still read `turned_toward_seed_20` and `guidance_seed_31`, through `ScsWeaponMaths`.
Nothing reads `seed_7`, `rebase_at_90`, `relation_changed_at_120` and `flights_seed_4` any more, which held the stand-ins' own fire.

**M10-T105 added `capital_rotors`** (`test_capital_rotor_parity`): the turning pieces of an Omega, an Asimov, the test cruiser and a
Primus over 600 ticks at 60 Hz, recorded from the GDScript path (`CapitalRotor.step`) before the core took it over: each piece's
turn and pose every 30th tick, and on every tick whether its body moved in Jolt. The core has the same turns, the same ticks and the
same poses, bar a last bit here and there (`libm` against the C runtime's `cosf`). That path is gone, so a new recording would only hold the core to itself.

**M10-T210 re-recorded `blast_landing` alone**: every capital flies by the raider carrier's baseline since then, so the two Omegas brake what a
blast's push gave them at another rate (the commit before T210 matches the old recording, T210 does not). Recorded with the command T141 gives
above. What moved: the tick-by-tick chunks and the hulls' end state; the event log is the same, and the counts stay 142 blasts, 139 hits, 131
events with one and six threads, threaded and delayed.

**M10-T223 re-recorded `capital_rotors` for the Asimov alone**: its recessed parts were set back 2 to 3 cm so that no wall lies flush with its neighbor, which moved the
model's origin by 2.2 cm. Its drum's place moved by exactly that in every pose recorded; its turns, its bases and the other ships are as they were,
but for one Omega pose in its last bit (the C runtime's cosine, which the test allows).

**M10-T53 re-recorded `capital_rotors` for the Asimov alone**: its hull is drawn from its own model since then, which moved the ship's
middle, the origin its turning band is placed from, 5.9 m aft and 0.35 m up. The band's place moved by exactly that (5.8985 m) in every pose
recorded; its turns, its bases, the ticks it moves on and the other ships are as they were.

**M10-T210 re-recorded `weapon_rows_battle` alone**: every capital handles by the raider carrier's baseline since then, so the bench's
Omegas push and turn faster (4.4 m/s2 in place of 1.2, 30.6 degrees a second in place of 2) and fight the seeded battle from other places. What moved
(old → new): 1 298, 314, 1 638, 3 012, 90, 446, 8 → 1 254, 347, 1 348, 4 112, 90, 369, 8. The commits just before it give the old counts
and it gives the new ones, as does everything merged since. Recorded with M10-T45's command above.

**M10-T154 recorded `weapon_rows_battle` with another seed, as `battle_100_omegas_seed_4`**: since then a capital with no clear line between rocks
slows and goes through bow first, so among the bench's 1 000 rocks its Omegas fly on other lines, and with seed 1 none comes near a mine within the
30 s (mines set off 8 → 0, gun shots 1 348 → 1 505, the other counts within 10 %; the commit before gives the old counts). The mines are not at
fault: before that task seeds 2 and 3 set off none either, and after it seed 4 sets off 6. The new recording: 1 226, 331, 1 490, 3 654, 88, 425, 6.
Run with M10-T45's command above.

**M10-T130 re-recorded the native entries of the fights with raiders in them** (the raider is drawn from its own model since then, so its hit
volumes, muzzles, and mass moved; with the old raider in the same code every entry matched as it was). Run with M10-T152's command above, without
`weapon_rows_battle`, which did not move. What moved (old → new): `beam_landing` 22 → 23 events; `brain_tolerance` native hits furball 681, 722, 572 →
656, 754, 549, spread 718, 646, 530 → 699, 667, 540; `flight_parity_fight` 310 → 327 hits at 30 s; in `blast_landing`, `bolt_rows`, `core_state`, `driver_step`, and
`row_commands` only digests, with the counts as before.

**M10-T231 re-recorded `beam_landing`, `blast_landing`, and `capital_rotors` for the Omega alone**: its turrets, bow gun housings and hangar mouth
were drawn anew, collision with them, which moved the ship's middle 0.53 m forward and 0.03 m up in the model. What moved: the points hits land at (the
tick-by-tick chunks) and the hulls' end states; the counts stay 1 171 beam hits and 23 events, 142 blasts, 139 hits and 131 events. The rotating
section's place moved by exactly that 0.53 m in every pose recorded; its turns, its bases and the other ships are as they were. Recorded with
M10-T141's command above, for each of the three tests.

**M10-T239 re-recorded `beam_landing`, `blast_landing`, and `capital_rotors` for the Omega alone**: the lamps over its names stand on longer
arms, which moved the ship's middle by 2.7 cm. What moved: the points hits land at and the hulls' end states; the counts stay 1 171 beam hits and
23 events, 142 blasts, 139 hits and 131 events. In `capital_rotors` only the Omega's rotating section moved, by no more than 2.7 cm in any pose. With the
Omega and the Nova as they were before, the same code matches the earlier recordings. Recorded with M10-T141's command above, for each of the
three tests.

**M10-T243 re-recorded `weapon_rows_battle` alone**: capital bolt guns that fired every 6 s or slower fire twice as often at half the damage a shot, and
the Omega has four such guns (`ea_plasma_heavy`, 10 s and 40 → 5 s and 20). More bolts fly, so more hit and the interceptors shoot more down. What moved
(old → new): 1 226, 331, 1 490, 3 654, 88, 425, 6 → 1 327, 448, 1 742, 3 403, 88, 515, 6. With that one gun as it was, the same code passes against the
old recording (1 232, 342, 1 474, 3 404, 88, 401, 6). Recorded with M10-T45's command above.

**`weapon_rows_battle` was recorded again for two rules of flight and fire**, told apart by flying the same battle on both sides of each commit. A big
ship that turns keeps the engines on both sides burning, so the Omegas stand otherwise when their beams fire (old → new): 1 341, 458, 1 801, 2 709,
175, 444, 6 → 1 401, 470, 1 754, 2 240, 175, 419, 6. Captains save missiles and torpedoes for big ships: → 1 431, 367, 1 677, 2 240, 138, 483, 13.
The same numbers on a second run. Then the guns that aim at a part of a big ship began to look again on each beat as
both ships turn, and the last balance numbers went in: → 1 449, 385, 1 664, 2 240, 138, 498, 13. `beam_landing` was recorded with it.

**`flight_parity_fight` was recorded again for the reused craft that starts in no wing** (`WingDirector._on_somebody_new`): the bench
takes the sandbox's own ships out of play and in again within one tick, and three of its Starfuries used to stay on ALPHA's slots,
covering the player instead of fighting. At the commit that brought the rule, the code without it still gave the old recording. Hits 136 → 173 after 10 s and 327 → 381 after
30 s, rams 1 and 1 as before. Every other recording matched as it was.

**`brain_think.json` holds the GDScript pilot's thinks**, taken just before the GDScript behaviors went, at the commit that
adds the file: `test_brain_think_parity` flew a GDScript twin beside every native brain, 240 ticks a scenario, and stored what
the twins did. Per pilot it keeps how many thinks each behavior had in control and a digest of every 40 thinks (the flight and
combat command, the wanted target, the dodge, the wish and the scores), so a difference names the pilot and the second it
began in. The native brains gave the same bits in the run that recorded it. To record from the twins again, check out that
commit; on a later one a recorder run stores the native thinks, so do it only on purpose and say so in the commit.

**The GDScript pilots gone**: `pilot_kernels_in_play.json` lost its `fight_without_kernels` entry, the seeded fight of eight
GDScript attack brains, with the test that flew it (there is no such brain to fly). Its `facades` entry and every other
recording are byte for byte as they were.

**A blast reaches no farther than a fifth past its fireball** (Q589, Q596): `blast_landing.json` recorded again from the native
batch. At the old spacing only 29 blasts were left, so the scene stands closer: the fighter group stacked 16 m apart, the mine line
from 0.7 km off Omega B. What moved (old → new): blasts 142 → 139, hits 139 → 100, events 131 → 128; every case run again.

**`beam_landing` was recorded again for pilots that fly round big hulls** (M10-T305): the fighters in the battle now keep to a way round the two Omegas. All 1 171
beam hits are the same tick by tick; events 23 → 22 and the hulls' end state moved, the same numbers on two more runs. Without T305's commits the same
code still gives the old recording, and every other recording matched as it was.

**M10-T332 re-recorded `beam_landing`, `blast_landing`, `capital_rotors`, and `weapon_rows_battle` for the Omega alone**: its forward thrusters are open
cups with collision of their own and many of its fittings have their true shape, which moved the ship's middle 4.1 m forward and 0.25 m up in the
model. What moved in the first two: the points hits land at and the hulls' end states; the counts stay as they were. In `capital_rotors` only the
Omega's rotating section moved, by less than 4 m in any coordinate. The battle of 15 Omegas goes otherwise once their guns and beams stand elsewhere (old → new): 1 449, 385,
1 664, 2 240, 138, 498, 13 → 1 461, 386, 1 720, 2 789, 138, 561, 13. With the old Omega's asset the same code still matches all four
earlier recordings, and the new ones came out alike on a second run. Recorded with M10-T141's command above, for each of the four tests.

**M10-T90 re-recorded `beam_landing` alone**: interceptors no longer fire at a shot already covered or one their pulse would reach after it lands, and
time a guided round to the hull, not to its bounding sphere. The two Omegas' batteries stop 69 shots, not 65, so events 22 → 21 and the hulls' end state
moved; all 1 171 beam hits are the same tick by tick. The code before still gives the old recording, and the new one came out alike on two more runs.

**M10-T355 re-recorded the native entries of the fights with raiders in them** (`bolt_rows`, `brain_tolerance`, `core_state`, `driver_step`,
`flight_parity_fight`, `row_commands`): the raider's braking jets moved 5 m forward along their own line, so their push and their turning force are
the same, but the last bits round differently. Places move by millimeters after 10 s; thinks and hits stay as they were, but for `spread_50_seed_1`,
699 → 698 hits. With the raider's asset from before the same code still matches all six earlier recordings. Run as M7-T16's command above.

**The gun run circles its target** (Q734): a pilot no longer breaks off and flies out after each pass, so every battle with an attack in it flies anew.
Recorded again with `ParityFixture.rerecorded` and the recorders, then replayed bit for bit: `brain_think`, `brain_tolerance`, `flight_parity_fight`,
`weapon_rows_battle`, `bolt_rows`, `core_state`, `driver_step`, `row_commands`, and `beam_landing` (its fighters; the first 100 ticks are as they were).
What moved (old → new): `brain_tolerance` hits, furball 656, 754, 549 → 1060, 1174, 768, spread 698, 667, 540 → 1031, 843, 911; `weapon_rows_battle`
1461, 386, 1720, 2789, 561, 13 → 1551, 323, 1859, 2458, 559, 19. The kernels' own recordings are byte for byte as they were.
`brain_think` once more when a large ship that is no civilian got darts too: its stand-ins for capitals are such ships.
`weapon_rows_battle` and `beam_landing` once more on the code joined with the torpedoes that climb and curve, the bow brakes, and disabled ships that
drift: the same battle now lands 1603, 337, 1867, 2571, 136, 541, 12.
`beam_landing` once more on the code joined with the gun houses that turn and blasts that land once a ship: each alone keeps the record, together only the
ships' end state moves; its 1 171 hits and 34 events stay, and three runs agreed before it was recorded.

**M10-T358 re-recorded `weapon_rows_battle` alone** for the Omega's gun houses, which turn onto their target before they fire. What moved (old → new): 1603, 337, 1867, 2571,
136, 541, 12 → 1640, 310, 1282, 2549, 138, 464, 12. The battle flown on both sides of the commit: 1585 gun shots before it, 1161 after.

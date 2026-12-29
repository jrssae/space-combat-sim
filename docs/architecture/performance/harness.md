# Architecture: Performance, targets, harness and layouts

Part of [Performance](../performance.md): the M1 targets and the M4 benchmark cycles and layouts (§11, §17.1 to §17.6).

## 11. Performance targets (M1)

- 1920×1080, 60 fps sustained on the tester's Linux desktop (discrete Vulkan GPU); floor: GTX 1060 / RX 580 class.
- Physics 60 Hz fixed; `_physics_process` for the ship < 0.2 ms.
- Input-to-thrust latency: one physics tick after the input event.
- Startup to flyable < 5 s after import (the first import of the generated meshes and maps takes longer; a one-time cost).
- Many ships (M4): the tick budget for 100-500 ships (median ≤ 8 ms, p99 ≤ 12 ms headless at 60 Hz) and how it is
  measured are in `docs/milestones/m4-performance-and-scale.md`.
- The entity budget (M4-T25, the editor build headless, the tier on at 10 km): the usual mission (`typical`, 50 fighters and
  8 capitals with every weapon, 1 000 rocks and a moon) ticks in 1.9 ms; the grand battle (`battle`, 15 % capitals) holds the
  budget to 400 ships (6.6 ms) and is at the line at 500 (7.7 to 8.1 ms); 1 000 ships tick in 10.5 ms (11.0 at 20 % capitals)
  and keep real time. The tier carries the far share (580 of 850 fighters and 97 of 150 capitals at 1 000), so the cost grows
  by about 5 us a ship past 500. The milestone's Report P3 has the tables.
- The render bar (Q20, Q52): fullscreen at the panel's size with the 3D at 1 080 lines; at the headline battle the floor is
  30 FPS and the target 60, and the bar the maintainer judges is 60 FPS at the screen with vsync on (H). Measured through
  Wayland (M4-T25): the average holds 60 FPS to 1 000 ships (65 to 71 there), the 1 % low drops under 60 from about 500 and
  stays over 30 everywhere, and the GPU draws a frame in under 1 ms at every count, so the main thread binds. Through Wayland
  Godot paces frames to at most about 145 FPS (6.9 ms); through X11 `typical` runs at 314 FPS.



## 17. Performance and scale (M4)

What M4 adds (tasks in `docs/milestones/m4-performance-and-scale.md`, where the budget and the cycle log live). Every earlier
rule still holds; task ids below are M4 tasks.

### §17.1 Benchmark harness (T01)

```
src/perf/perf_stats.gd      RefCounted, pure: median, p99, the budget verdict, max N over a sweep, the paired on/off cost
src/perf/bench_layout.gd    RefCounted, pure: where furball, spread and transit ships start, seeded
src/perf/perf_probe.gd      Node (Main/PerfProbe): times every tick's stages; provider `perf`, command `perf [on|off]`
src/perf/bench_runner.gd    Node (Main/BenchRunner): command `bench`, runs a layout on the live scene, writes the report
src/perf/bench_fleet.gd     RefCounted, pure: the mixed fleet of `hull=mix`: every finished ship of the catalog, and room for its hulls
src/perf/bench_ships.gd, bench_records.gd, bench_mines.gd   its parts: the ships placed, what a run records, the battle's mines
src/perf/bench_report.gd    RefCounted: a run's and a sweep's summary.json and summary.md, and the machine they ran on
src/perf/bench_paths.gd     RefCounted: the reports folder, the project's `reports/` or `user://reports` in an exported build (M8-T14)
scripts/bench.sh, bench_sweep.gd   the sweep: one headless process per run, pinned to the performance cores, then the summary
scripts/bench_quick.sh      the quick check: ramps furball and spread until 30 FPS, one short run per count, under 10 minutes
```

- **The tick** is the whole physics frame: the sync of the bodies back to their nodes, every script and Jolt's step.
  `PerfProbe` reads the wall clock at `SceneTree.physics_frame` (before any script), at marker nodes between the systems'
  priorities (-11 and -9 around the AI drivers, 99 and 101 around targeting, 211 after the resolvers), at its own sampler last
  in the tick (2 000 000, after the `RebaseSettler`), and at the next frame's start (the end of Jolt's step). So the stages
  split the tick without timing any system from inside: `ai`, `flight` (priority 0: the console, `Main`, the rebase's shift,
  the ships' flight model, bolts, props), `targeting`, `resolvers`, `late` (wings, waves, the rebase's reset), `physics` (Jolt and
  the body sync with the engine's flushes around them) and `other`, the remainder before the AI drivers. `scan` (the contact
  scans, timed inside `AiPilotDriver.perceive` only while the probe is on), `think` (the drivers' own timer), `hit` and `ram`
  (the resolvers' own `resolve_us`) and `rebase` (the shift, `WorldFrame.last_rebase_us`) are listed inside them. The engine's
  `Performance.TIME_PHYSICS_PROCESS` is the worst step of each second, not a per-tick number, so it is only a check on the
  probe's window: the two agree within noise.
- **The body sync** happens after the last frame and before the scripts, so it is only timed when nothing sits in between:
  headless the engine sleeps up to 6.9 ms between frames (`OS.low_processor_usage_mode_sleep_usec`), and a bench run sets that
  to 0 for its duration (`PerfProbe.time_sync`; `sleep=keep` leaves it, to measure what the busy loop changes). With a window
  open the frame's drawing sits there instead and `sync_us` stays 0. When ticks run back to back (a simulation behind real
  time) a tick's sync lands in the previous tick's engine window, so `sync` is a lower bound; summaries give the share of ticks
  in which it was timed.
- **The quick check** (`scripts/bench_quick.sh`) first runs the cost files (the GUT files that hold a tick's cost to a budget,
  `GUT_BENCH=1`; `QUICK_COST=0` skips them), then ramps furball and spread from 10 ships up, one seed, 2 s of warm-up and 6 s
  measured per count, and stops a layout at the first count under 30 FPS (simulation ticks per wall second, 60 while it keeps
  real time; `QUICK_MIN_FPS`) or when its share of a 9 minute budget runs out. Per count it prints the FPS, tick, p99, worst
  rebase tick and the three costliest stages; when a layout stops it lists the counts that passed the budget, those over budget
  but still above the floor (with why), and the count where it failed. One short run is indicative only: it is for iterating,
  and the sweep gives max N.
- **A run** (`bench <layout> <n> [seconds] [warmup=] [seed=] [label=] [probe=paired] [rebase_m=]`) parks every pool ship,
  grows the pools to the layout's count (`Main.ensure_pool`; that is the run's load time), stops the waves, turns god mode on,
  turns the player to face -Z and gives it 60 m/s, lowers the rebase threshold to 180 m (a rebase every 3 s, under 1 % of the
  ticks), makes the sides neutral for `transit`, and takes `BenchLayout`'s ships from the pools, invulnerable so the count holds.
  N counts those ships; the player flies too. The rebase budget is on the whole tick that held a rebase, not the shift alone.
  Windows are counted in ticks; real time kept is the recorded ticks' sim time against the wall time they took. The command
  holds the console queue until it ends (`DebugConsole.release_wait`); a run under a tenth of real time is cut short. Afterwards
  everything it changed is put back, and its ships stay in play. So do its capitals, rocks and mines (M7-T50: the battle
  flies on, the bench-only sides joining the game's factions as the fighters do), all of them mortal from then on (M7-T59:
  `BenchShips.keep_after_run` and `_put_back` clear `invulnerable`); the next run takes them away. A run that
  dies without a report leaves a failing placeholder, so the sweep counts it as a failed run (one surviving pass cannot pass
  a count) and still sees the count.
- **The mixed fleet** (`hull=mix`, `battle` and `typical`, M10-T202): `BenchFleet` turns the plan into real ships. Types come from
  shuffled bags of every `finalized` hull, so each appears once there is room for all, and a larger run's fleet begins with the smaller
  one's; one small craft in four is a civilian. Capitals and civilians move up or down in steps of 2 km until nothing comes within
  300 m of their bounding sphere for 90 s of everyone's course (neighboring fights' capitals fly at each other at 60 m/s), the
  player's and Babylon 5 (its box and 500 m) included, and the rocks keep clear of the capitals' courses. Hangars stay empty, no carrier launches,
  and hulls, drums and gun pairs are invulnerable, as in every run, so N and every section hold. The summary's `fleet` counts the ships by type; a missing ship or a hull with no model ends the run as aborted.
  Compare a mixed run with mixed runs only: its hulls are not the sides' own.
- **Tests** never assert milliseconds: `test_perf_stats`, `test_bench_layout` and `test_bench_report` are pure; `test_bench`
  checks per tick that the stages split the tick and that each inner stage fits in its own (scan and think in ai, hit and ram in
  resolvers, sync in physics, the rebase in flight and late), and that runs write their reports; `run_tests.sh` runs
  `bench furball 25 5` and checks the report is there.
- **A release build** (M4-T03r): numbers come from the editor build (debug), which the suite uses. To measure what players
  run, `scripts/setup_export_templates.sh` installs the official Linux templates under `.tools/godot/templates/`, and its
  header gives the steps: snapshot a commit with `git archive`, export it with a "Linux release" preset, link the export's
  `reports/` to the snapshot's, and point `GODOT_BIN` at a wrapper that drops `--path` (a template cannot open a project
  folder). The release export runs GDScript stages about 1.2 to 1.3 times faster (Cycle log, cycle 2).

### §17.2 Cycle 1: only the player's targeting keeps a list (T02)

- **Before**, every ship's `TargetingController` turned every targetable into a `TargetInfo` each tick, so targeting cost
  O(N^2) and was two thirds of a 100-ship tick (74 of 109 ms in the furball), the same in every layout.
- **Now** `TargetingController.keeps_candidates` says whether the whole list is rebuilt every tick. `ShipAssembly` sets it from
  `is_player`: the player's list is read by the HUD and the radar every frame and is built as before. Every other ship's
  controller checks only its selection each tick (the target still exists, is in play, is not its own, and is within the
  sensors or its own broadcast range) and builds a list only when asked: `candidates()`, the target edges and `select_by_name`
  gather on demand, `select_id` checks the one target, and `select_nearest_hostile` walks the targetables for the nearest hostile
  without building a `TargetInfo` (the same pick as the head of `TargetingSystem.cycle_order`). A target picked this way is held
  as the system's only candidate, so `TargetingSystem` keeps its rule that a selection is among its candidates.
- **Behaviour** is the same: `test_targeting_scale` runs a controller of each kind side by side over 400 seeded steps and
  compares every answer, selection and `target_changed` signal, and a seeded bench run gives identical outcomes before and after.
  One difference stays inside a tick: a target that left play or reach since the last refresh can no longer be selected by id
  before the next refresh, where the last tick's list used to allow it until the refresh at priority 100 cleared it.
- **Work count**: `TargetInfo.built_count` (every `TargetInfo` built in the process), for tests and profiling.

### §17.3 Cycle 2: the ram resolver's broad phase (T03)

- **Before**, `RamResolver`'s swept pass looked at every pair of active hulls every tick: a velocity difference, the tunnelling
  test and either the shape sweep or `ScsRamTracker.keep_touching`, about 1.5 us a pair, so O(N^2) and 7.8 of the 9.5 ms of rams at
  100 ships in every layout, though nearly every pair was hundreds of metres apart.
- **Now** the broad phase (native as `ScsRamPhase` since M4-T15; its GDScript reference `RamBroadPhase` removed in M9.6-T04)
  boxes each hull's bounding sphere along its path through the tick, grown by a metre, and sorts
  and sweeps the boxes along x. Only overlapping pairs, and the pairs Jolt reported touching in its last step, reach the old
  per-pair code, in the old pass's order (a ram earlier in the pass can destroy a hull a later pair holds).
- **Why nothing changes**: a pair whose boxes do not overlap cannot meet the resolver's first exact test (the two bounding spheres
  meeting over the tick), so its shape sweep would have found nothing; and `keep_touching` only acts on a pair Jolt holds in
  contact, which is always looked at. So `ScsRamTracker` sees the same calls that matter, and a skipped pair stops touching exactly
  when it did before. The Rust tests of `kernels::ram::pairs` (`native/src/kernels/tests.rs`) check every candidate against the
  sphere test on seeded crowds near the origin and 45 km out; `test_ram_scale` counts the pairs looked at per tick and pins the rams that must still land.

### §17.4 Cycle 3: the AI think rate and nearest-k contacts (T04)

- **Before**, every AI ship perceived, thought and filtered its wish through avoidance every tick, against every contact
  within 5 km: the AI was 56 % of a 50-ship furball tick and grew faster than N (each ship scored and avoided all N).
- **Think rate** (Q8, settings `ai_think_rate` on, `ai_think_near_m` 2 000, `ai_think_far_hz` 20). A ship within
  `ai_think_near_m` of the live player thinks every tick. A farther one thinks every `AiThinkRate.period_ticks` ticks (3 at
  20 Hz and 60 Hz physics; counted on `SimClock.ticks_per_second`, ticks a second of sim time, so a fast sim that raises the
  tick rate and the time scale together keeps 20 thinks a sim second; the tier's `tier_hz` and `tier_brain_hz` too), on a beat shifted by its driver's place in the tree when its pilot was set, so consecutive pool
  ships share the ticks evenly. Between thinks the driver leaves the ship's last `FlightCommand` and `CombatCommand` in place:
  `Ship` keeps flying a command until it is replaced (edges act once, `fire` holds), so the flight model and Jolt still step
  every tick. Each think is given the time since the last one, so the brain's timers keep sim time. A new pilot or a hit
  (`Damageable.hit_taken`) wakes the ship for the next tick; anything else waits at most one far period (50 ms). Avoidance
  (D33) runs with the think, against the contacts of that think. **With no player in play, or the player dead, every AI ship
  thinks at the far rate.** The player is the `Combatant` `ShipAssembly` built with `is_player` (`AiPilotDriver.player`,
  cleared when that ship leaves the tree). The rate is counted in physics ticks, so `Engine.time_scale` stretches it in sim time:
  at 4 to 6 times speed-up (the integration tests, the console's time scale) a far ship decides every 0.2 to 0.3 s of sim time.
- **Nearest-k** (option 4, setting `ai_nearest_k`, 12; 0 = every contact). The perception's `contacts` are the nearest k of
  the contacts within 5 km (`ContactScan.nearest_for`, a partial selection over the scan's packed positions, back in scan
  order, so with k or fewer in range it is `contacts_for`'s list). When the cut leaves anything out, the nearest hostile
  ship joins them (a crowd of friends must not hide the fight: without it some furball ships idled), and so do the contacts
  the brain keeps: an `AiPilot`'s wingmates, leader, the leader's target, its attack target
  and the route's pace ship, its objective and guarded ship by name (`Brain::keep_ids`), the ship's selection and whoever
  hit it in the last `KEEP_ATTACKER_S` (10 s). The kept lists are built only then (`AiPilotDriver._keep_lists`, called by the
  scan), so a ship that sees k or fewer pays nothing for them, and until more than k are in range the scan only gathers, like
  `contacts_for`, so where nothing is cut nearest-k costs what the full list did. Behaviours, the avoidance filter and the fire lane all read
  that one list. Broadcasts are not cut.
- **Holding the command, not the decision.** Re-running the steering between thinks was allowed if held commands misbehaved.
  They did not: a veteran against a straight-flying drone for 60 s keeps it in its fire gate within 1 % as long at 20 Hz as at
  60 Hz, with no shot outside the gate and 3 % more change in turn rate per tick (Cycle log, cycle 3). So nothing is re-run on a
  held tick.
- **Console**: provider `ai` gains `thinks_near`, `thinks_far`, `held` and `contacts_max` (the latest tick's work counts) and
  `mean_speed_mps`. Both settings off give the M3 behaviour bit for bit (a seeded bench comparison in the Cycle log).
- **Tests**: `test_ai_think_rate` (work counts per tick against the near ships plus a third of the far ones, contacts per ship
  against k, and the behaviour pins), `test_nearest_contacts` (the selection against a full sort on seeded crowds) and
  `test_ai_think_rate_math`.

### §17.5 The native library (cycle 4, T05)

```
native/                         Rust crate scs_native (cdylib), skipped by Godot's scan (.gdignore); one native class per file
native/Cargo.toml, Cargo.lock   gdext pinned "=0.5.5" with feature api-custom (bindings from the engine `GODOT4_BIN` names); every crate locked
native/rust-toolchain.toml      the one Rust version (1.99.1); rustup installs it on first use
bin/scs_native.gdextension      committed; points Godot at bin/libscs_native.so (Linux) or bin/scs_native.dll (Windows); built, ignored by git
scripts/build_native.sh         cargo build --release --locked into .tools/native-target, then copies the library to bin/ (its name per OS: scripts/native_lib_name.sh)
src/perf/native_lib.gd          NativeLib: the only way GDScript reaches a native class
src/perf/native_probe.gd        NativeProbe: facade over the trivial ScsNativeProbe, the pattern for later ports
src/perf/native_boundary_bench.gd   what a call into the library costs (console `native bench`)
native/src/contact_field.rs     ScsContactField: the contact scan's queries (T05b, N1), behind ContactScan
```

- **Optional until M4-T37** (maintainer Q9). No GDScript named a native class: `NativeLib.instantiate(&"ScsName")` returned null
  when the library was not loaded or the setting `perf_native` was off, and the facade then ran its GDScript code, so a missing
  or stale library never broke parsing, the suite or the game, and a bench could pair native against GDScript in one process.
  M4-T37 ended this (Q57, Q67): the library is required (`Main` refuses to start without it, naming the missing classes and
  `scripts/build_native.sh`), `perf_native` is gone, and the parity tests compare with recordings in `tests/fixtures/parity/`.
  A native class gets its own name (`Scs...`), since a GDScript `class_name` cannot share it.
- **Out of date.** `native/build.rs` puts a hash of the crate's sources into the library (`native/src/source_hash.rs`: `src/**/*.rs`,
  the Cargo files, the toolchain file, `.cargo/config.toml`, `build.rs`; carriage returns skipped). `NativeLib.out_of_date` has the
  library hash `res://native` and compares, once a process, about 7 ms; a difference, or a library that knows no hash, stops `Main`
  as a missing class does. An exported game (no `editor` feature) compares nothing. So editing `native/` without building also
  stops the next start, and a scratch copy needs a library built from its own sources (`--build-native`).
- **Building.** `scripts/build_native.sh` builds only when the library is missing, was not built by it from the files now under
  `native/` (checksums, not file times) or was built for another engine; with no `cargo` it says the game needs the library and exits 1 (until M4-T37 it exited 0 and the game fell back to GDScript).
  `run_tests.sh` runs it before the import and stops when the build fails or leaves no library, and CI builds once per job
  with cargo's files cached on `Cargo.lock` and the toolchain file. The library is built for baseline x86-64, never
  `target-cpu=native`, so the same CPU features are used on every machine; the same bits on every OS need more than that, since
  the platforms' C runtimes round differently: the kernels' transcendentals come from the `libm` crate and never reach the C
  runtime (M9-T04; guard `test_the_native_maths_never_reach_the_c_runtime`, `maths_golden`), and the Windows DLL links the C
  runtime statically (`native/.cargo/config.toml`, M9-T03), so it needs no VC++ redistributable. On Windows the build needs
  rustup's MSVC toolchain and fails with a message while a Godot has the DLL loaded (Windows locks it).
- **Crossing the boundary** (Cycle log, cycle 4, debug editor build): a native call with one int costs 0.12 us, 0.22 us through
  a facade, against 0.08 us for a GDScript call; one with a packed array in and one out about 0.35 us plus a few ns per element.
  Packed arrays share their data (copy on write). So the seam is one call per ship per query with packed arrays in and indices
  out, never a call per contact, and native code never reads a GDScript object. Results are collected in Rust and handed over once.
- **Threads** are allowed inside native code later (N3, maintainer Q9), with a test that one thread and six give the same
  output; T05a adds none.
- **Following the setting.** `NativeLib.enabled()` cached `perf_native` until M4-T37 removed both. `NativeLib.version`
  takes the class to ask.
- **The contact field (T05b, N1).** `ContactScan` keeps its interface, so brains, drivers and tests are unchanged. On a
  scan's first native query it makes an `ScsContactField` and hands it the scan's arrays in one `load` call: body ids,
  positions, factions, ship flags, broadcast reaches, the bolts, and the sensor range as the grid's cell size. The field
  sorts the bodies into a uniform grid of 5 km cells; a contact or nearest query tests only the bodies in the cells its range
  reaches (or every body when the range spans more cells than there are bodies), then works through them in scan order.
  `contacts`, `nearest` (the nearest k and the nearest hostile ship, then a -1 marker when the cut left something out),
  `broadcasts` and `incoming` return body indices or a count; the freed-body check (`bodies_alive`) moved too. The facade
  still calls the brain's keeper and adds what it names (ids and case-insensitive names) in GDScript, sorts, and builds the
  `Array[Contact]` from the faction's shared list. Factions cross as `StringName`s, and the facade sends each querying
  faction's hostility row (from `Factions`, which native code never calls).
- **Bad input never panics.** `load` checks that the parallel arrays line up (bodies, positions, factions, ship flags, reach
  when given, and the four bolt arrays). On a mismatch it logs one error, keeps an empty scan (every query answers nothing) and
  returns false; `ContactScan` then marks the scan rejected, and it answers nothing (it answered from GDScript until M4-T42
  removed the loops). The grid's cell count is a checked
  product, so a range too large to enumerate (a huge finite one saturates the cell indices) tests every body instead.
- **Parity is bit for bit** (maintainer, 2026-11-02). The field repeats GDScript's arithmetic: 32-bit vectors, 64-bit scalars,
  the engine's order (`x*x + y*y + z*z`), a float rounded to 32 bits before it scales a vector, the same comparisons
  (`<=` for contacts, "not greater" for nearest-k, equal ranges to the earlier body) and no fused multiply-add (Rust never
  contracts). `test_contact_field` compares the field with the GDScript loops' recorded answers (M4-T37; the loops went in
  M4-T42) on seeded worlds of 1 to 300 bodies and on bolts that graze the 15 m line, where only the same precision gives
  the same count.
- **Contacts are made when first handed out.** Each faction's list starts empty and a `Contact` is built the first time a
  query returns that body (a broadcaster nobody hears, or a body no ship of the faction sees, costs nothing).
  The objects are still one per body per faction per scan, shared and read-only.

### §17.6 The battle and typical layouts (T07)

```
src/perf/battle_mix.gd              BattleMix, pure: the typical and grand profiles, the fleets, counts per entity type from N
src/perf/bench_layout.gd            + battle and typical: fights on an 8 km lattice, capitals, rocks, the orbit, the sides
src/perf/bench_ships.gd             BenchShips: the plan's ships into play, the carriers' launch cycle
src/perf/bench_field.gd             BenchField (World/BenchField): the run's rocks and mines
src/perf/bench_counts.gd            BenchCounts: what the battle holds per entity type, what its weapons did and cost
src/world/asteroid_belt.gd          AsteroidBelt.build_rocks: the bench's rocks as a belt's generated rocks (since M7-T48)
scripts/fullscreen_check.sh         a layout fullscreen (or in a window, FULLSCREEN_WINDOW_FLAGS), the 3D at 1080p, under the GPU lock, with the Q20 verdict
```

- **What they are for.** Q19 and Q21 put capital ships, turrets, interceptors, missiles, mines, asteroid fields and a body's
  gravity in the battles the game must hold. All of it is the game's own: M4's stand-in hulls, which carried that load until the
  ships existed, are gone (M10-T45), so an older report's capitals, weapons and `standins` stage do not compare with a new one's.
- **The mix** (`BattleMix`): a profile is a Dictionary of parameters and `counts(profile, n)` gives fighters, capitals by class
  slot and by hull, turrets, interceptors, beams, mines, asteroids, sides and the area. `typical` is 1 capital in 7 (8 at N 58),
  two sides; `grand` is `round(0.15 N)` capitals, carriers `floor(0.2 c)`, destroyers `round(c / 3)`, four sides. Every run of a
  battle or typical layout prints its mix and writes it in `summary.json` (`mix`, `mix_line`).
- **The fleets** (`BattleMix.FLEETS`): the capitals go to the sides in turn, and each side names a hull for each slot.

  | Side | carrier | destroyer | cruiser |
  |---|---|---|---|
  | Earth Alliance | `ea_omega` | `ea_nova` | `ea_hyperion` |
  | raiders | `raider_strike_carrier` | `raider_strike_carrier` | `raider_strike_carrier` |
  | `bench_c` | `centauri_primus` | `centauri_primus` | `centauri_vorchan` |
  | `bench_d` | `brakiri_avioki` | `brakiri_avioki` | `brakiri_avioki` |

  Turrets (guns and launchers), beams and interceptors are what those hulls' loadouts hold (`BattleMix.mounts_of`), so a new
  loadout moves the mix's counts. `hull=<type>` makes every capital one hull.
- **The layouts.** N counts fighters and capitals. Fights of 24 sit on an 8 km lattice in as many layers as the area's depth
  holds, the player's fight first, 2.5 km ahead. In each fight every side comes in from its own direction (+Z, -Z, +X, -X; the
  player's side, Earth Alliance, from +Z) in a 400 m ball 800 m out, facing in. A side's capitals sit 5 km behind its fights,
  taken in turn, side by side 2.5 km apart, cruising into the fight at 30 m/s, each side at its own height
  (`CAPITAL_HEIGHTS_M`) so columns of different sides pass over each other clear of the tallest hulls. The rock slab (20 by 5 by 20 km, 1 000 rocks of
  20 to 200 m, log-uniform) is centred on the player's fight and clears every hull by 100 m. Its gravity (M6-T07, which
  removed M4's point-source moon, `GravityStandin`) comes from a body of the star system's data: the runner anchors the
  World's frame on a 400 km circular orbit of Epsilon III through the battle's centre (`BenchLayout.gravity_orbit`), so every
  mover feels the tide of a real body (about 0.026 m/s^2 10 km out), and puts the frame's anchor back after. Sides 3 and 4 (`bench_c`, `bench_d`) fly raider and Starfury hulls with their own faction, so the
  runner installs a session `FactionTable` with every pair hostile and puts the game's table and every pool ship's own faction
  back afterwards.
- **Capitals** are `CapitalShip`s with nothing aboard (their own hangars would add fighters the mix does not count), their helm
  held on the cruise (`set_course`), invulnerable in the bench like the fighters. Their guns, launchers, interceptors, beams and
  mine layers fight as in play (§22). One that cannot open a jump point (the Nova, the Vorchan) comes in out of a point of the
  bench's own, held by nothing, so the battle keeps its shape whatever the fleets.
- **The asteroid field** draws every rock with one `MultiMeshInstance3D` and collides through one static sphere body per rock
  made by RID (`PhysicsServer3D`), with no mesh or physics node per rock. The scan and the hit and ram resolvers still find hulls
  through `Damageable` nodes, so each rock also has one bare marker `Node3D` with an unbreakable, `hit_by_anyone` sphere hull: the
  scan sees it as a static row (not a ship, no velocity, its radius) and bolts hit it. The field node is shiftable; after a rebase
  `on_rebased` moves the RID bodies. T09's registry and T08's sweep can read rows from the field instead of the markers.
- **Gravity** (M6-T07, D66) is the World frame's residual alone: `WorldFrame.environment_accel` returns it. Every mover takes it:
  ships and capitals (the flight step, natively), the tier's rows, the core's bolts, and the GDScript movers through `HeldPull`.
- **Carrier launches**: every 5 s each capital in a carrier slot (first launches spread over the period) releases one in-play
  fighter of its side to the pool, taken in turn, and acquires one again 40 m below its keel with a new brain and 80 m/s along
  its nose, so N holds and the pool's release and acquire run in play.
- **Counters.** `PerfProbe` records per tick `fighters_near` and `fighters_far` (in Jolt, and rows of the low-attention tier),
  `capitals`, `tier_capitals`, `turrets`, `interceptors`, `beams`, `missiles`, `mines`, `asteroids`, `launches` and `sides`; the
  `perf` provider shows them and a run's summary has `entities` (means per tick, launches summed) beside the ship count. A tick
  reads only totals the systems keep; the capitals, mounts and mines are counted once a second, so no counter walks the ships
  every tick. A sweep's summary lists them per ship count, and its headline is battle's max N when battle was measured.
- **The weapons' window** (`weapons`): the near and far capitals' gun shots, launches, shots their interceptors downed, beam hits
  and damage, the far rolls and hits, the mines set off, and the mean cost a tick of the guns' step (`guns`, the far rolls inside
  it and alone as `far_fire`), the beams' step and landing (`beams`) and the launch cycle (`launches`).
- **The fullscreen check** (Q20) runs `scripts/measure_fight.gd` with `scene=quiet` and the bench as its console statement,
  fullscreen with vsync off and the chase camera, 20 s after 8 s of warm-up, and writes the verdict: the battle's floor 30 FPS
  and target 60, typical 60 with a frame mean of 12 ms or under. The maintainer's screens are 3840x2160, so a fullscreen window
  is 4K; the check renders the 3D at 1 080 lines (`scale3d=1080p`, the HUD at the screen's size) to measure Q20's 1080p, and
  `FULLSCREEN_SCALE=1` measures the screen's own resolution.
- **Tests**: `test_battle_mix` (the table at 58, 100, 500 and 1 000, scaling, parameters), `test_bench_layout` (seeded plans,
  spacing hull to hull, the 8 km lattice, a quarter of the capitals a side, the sides' heights clear of each other, four sides
  every pair hostile, the slab clear of every ship), `test_bench_battle` and `test_bench_arrivals` (battle and typical runs write
  every entity count, the bench factions go afterwards while the battle flies on, and the next run takes it away) and
  `test_weapon_rows_battle` (slow: a recorded battle of Omegas, its hits, shots, beams, launches and downed shots within 10 %).


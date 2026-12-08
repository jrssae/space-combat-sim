# Architecture: Performance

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
- **The quick check** (`scripts/bench_quick.sh`) ramps furball and spread from 10 ships up, one seed, 2 s of warm-up and 6 s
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
  `StandinDirector.keep_after_run` and `_put_back` clear `invulnerable`); the next run takes them away. A run that
  dies without a report leaves a failing placeholder, so the sweep counts it as a failed run (one surviving pass cannot pass
  a count) and still sees the count.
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
  test and either the shape sweep or `RamTracker.keep_touching`, about 1.5 us a pair, so O(N^2) and 7.8 of the 9.5 ms of rams at
  100 ships in every layout, though nearly every pair was hundreds of metres apart.
- **Now** `RamBroadPhase` (pure; native as `ScsRamPhase` since M4-T15, the GDScript kept in `tests/fixtures/` since M4-T42)
  boxes each hull's bounding sphere along its path through the tick, grown by a metre, and sorts
  and sweeps the boxes along x. Only overlapping pairs, and the pairs Jolt reported touching in its last step, reach the old
  per-pair code, in the old pass's order (a ram earlier in the pass can destroy a hull a later pair holds).
- **Why nothing changes**: a pair whose boxes do not overlap cannot meet the resolver's first exact test (the two bounding spheres
  meeting over the tick), so its shape sweep would have found nothing; and `keep_touching` only acts on a pair Jolt holds in
  contact, which is always looked at. So `RamTracker` sees the same calls that matter, and a skipped pair stops touching exactly
  when it did before. `test_ram_broad_phase` checks every candidate against the sphere test on seeded crowds near the origin and
  45 km out; `test_ram_scale` counts the pairs looked at per tick and pins the rams that must still land.

### §17.4 Cycle 3: the AI think rate and nearest-k contacts (T04)

- **Before**, every AI ship perceived, thought and filtered its wish through avoidance every tick, against every contact
  within 5 km: the AI was 56 % of a 50-ship furball tick and grew faster than N (each ship scored and avoided all N).
- **Think rate** (Q8, settings `ai_think_rate` on, `ai_think_near_m` 2 000, `ai_think_far_hz` 20). A ship within
  `ai_think_near_m` of the live player thinks every tick. A farther one thinks every `AiThinkRate.period_ticks` ticks (3 at
  20 Hz and 60 Hz physics), on a beat shifted by its driver's place in the tree when its pilot was set, so consecutive pool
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
  the brain keeps: its wanted target (`PilotBrain.keep_ids`; an `AiPilot` adds its wingmates, leader, the leader's target, its
  attack target and the route's pace ship, and keeps its objective and guarded ship by name), the ship's selection and whoever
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
native/Cargo.toml, Cargo.lock   gdext pinned "=0.5.5" with feature api-4-7; every crate locked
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
- **Building.** `scripts/build_native.sh` builds only when the library is missing or older than a file under `native/`; with no
  `cargo` it says the game needs the library and exits 1 (until M4-T37 it exited 0 and the game fell back to GDScript).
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

### §17.6 The battle and typical layouts and the stand-ins (T07)

```
src/perf/battle_mix.gd              BattleMix, pure: the typical and grand profiles, counts per entity type from N
src/perf/bench_layout.gd            + battle and typical: fights on an 8 km lattice, capitals, rocks, the orbit, the sides
src/perf/standins/standin_director.gd   Node3D (World/Standins): holds and steps the stand-ins, counts the battle
src/perf/standins/capital_standin.gd    RigidBody3D: a box hull with Targetable (kind capital) and Damageable, cruising
src/perf/standins/turret_standin.gd     Node3D under a capital: a gun or an interceptor, stepped by the director
src/perf/standins/asteroid_field.gd     Node3D: one MultiMeshInstance3D, static sphere bodies by RID, a marker per rock
scripts/fullscreen_check.sh         a layout fullscreen, the 3D at 1080p, under the GPU lock, with the Q20 verdict
```

- **What they are for.** Q19 and Q21 put capital ships, turrets, interceptors, missiles, mines, asteroid fields and a moon's
  gravity in the battles the game must hold, and none of them exist yet (M6, M12, M14). The stand-ins put their load on the
  tick so every M4 task measures against it: bench-only (the runner spawns them; no scenario does), built by code with no
  assets, and replaced by the roadmap's real work. Missiles, beams and mines are T12's.
- **The mix** (`BattleMix`): a profile is a Dictionary of parameters and `counts(profile, n)` gives fighters, capitals by class,
  turrets, interceptors, beams, missiles, mines, asteroids, sides and the area. `typical` is 1 capital in 7 (8 at N 58), two
  sides; `grand` is `round(0.15 N)` capitals, carriers `floor(0.2 c)`, destroyers `round(c / 3)`, four sides. Every run of a
  battle or typical layout prints its mix and writes it in `summary.json` (`mix`, `mix_line`).
- **The layouts.** N counts fighters and capitals. Fights of 24 sit on an 8 km lattice in as many layers as the area's depth
  holds, the player's fight first, 2.5 km ahead. In each fight every side comes in from its own direction (+Z, -Z, +X, -X; the
  player's side, Earth Alliance, from +Z) in a 400 m ball 800 m out, facing in. A side's capitals sit 5 km behind its fights,
  taken in turn, side by side 2.5 km apart, cruising into the fight at 30 m/s. The rock slab (20 by 5 by 20 km, 1 000 rocks of
  20 to 200 m, log-uniform) is centred on the player's fight and clears every hull by 100 m. Its gravity (M6-T07, which
  removed M4's point-source moon, `GravityStandin`) comes from a body of the star system's data: the runner anchors the
  World's frame on a 400 km circular orbit of Epsilon III through the battle's centre (`BenchLayout.gravity_orbit`), so every
  mover feels the tide of a real body (about 0.026 m/s^2 10 km out), and puts the frame's anchor back after. Sides 3 and 4 (`bench_c`, `bench_d`) fly raider and Starfury hulls with their own faction, so the
  runner installs a session `FactionTable` with every pair hostile and puts the game's table and every pool ship's own faction
  back afterwards.
- **Capitals** are Newtonian bodies like ships (no damping; engines re-apply a force every tick that holds the cruise velocity
  and the environment's pull, capped at 2 m/s^2). Their `Targetable` has `kind` capital (new: `Targetable.Kind`, default ship),
  so later scans and broad phases can tell them apart; the scan sees them as ships today. Hull points only, invulnerable in
  the bench like the fighters.
- **Turrets** do not process themselves: the director steps them once per tick at priority -5, after the AI drivers built the
  tick's shared `ContactScan`. A gun asks the scan for the nearest hostile fighter within 4 km every sixth tick (staggered across
  guns; contacts over 50 m are capitals or rocks until the scan carries kinds, T09), turns at 30 deg/s toward the
  `InterceptMath` lead and fires a pulse-cannon bolt through its own `PulseCannonGate` (1 s) only while the aim is within 1.5 deg.
  The bolt is a normal `Projectile` with the capital as shooter, so the hit resolver, the scan's incoming fire and the
  interceptors see it like any other. An interceptor shoots down the nearest hostile bolt within 1.5 km every 0.5 s (staggered
  ticks) by spending it; T12 adds missiles. No turret has a mesh.
- **The asteroid field** draws every rock with one `MultiMeshInstance3D` and collides through one static sphere body per rock
  made by RID (`PhysicsServer3D`), with no mesh or physics node per rock. The scan and the hit and ram resolvers still find hulls
  through `Damageable` nodes, so each rock also has one bare marker `Node3D` with an unbreakable, `hit_by_anyone` sphere hull: the
  scan sees it as a static row (not a ship, no velocity, its radius) and bolts hit it. The field node is shiftable; after a rebase
  `on_rebased` moves the RID bodies. T09's registry and T08's sweep can read rows from the field instead of the markers.
- **Gravity** (M6-T07, D66) is the World frame's residual alone: `WorldFrame.environment_accel` returns it, and the M4 seam
  for a field of the World's own (`environment_field`, the moon stand-in) is gone. Every mover takes it: ships (the flight
  step, natively), capitals (their engines hold it off and the body takes it too), the tier's rows, the core's bolts, and the
  GDScript movers through `HeldPull`.
- **Carrier launches**: every 5 s each carrier (first launches spread over the period) releases one in-play fighter of its side
  to the pool, taken in turn, and acquires one again at its bay with a new brain and 80 m/s along its nose, so N holds and the
  pool's release and acquire run in play.
- **Counters.** `PerfProbe` records the director's own time (`standins`, inside `flight`) and per tick `fighters_near` and
  `fighters_far` (within 10 km of the player, the tier's radius to come), `capitals`, `turrets`, `interceptors`, `beams`,
  `missiles`, `mines` (0 until T12), `asteroids`, `launches` and `sides`; the `perf` provider shows them and a run's summary has
  `entities` (means per tick, launches summed) beside the ship count. A sweep's summary lists them per ship count, and its
  headline is battle's max N when battle was measured.
- **The fullscreen check** (Q20) runs `scripts/measure_fight.gd` with `scene=quiet` and the bench as its console statement,
  fullscreen with vsync off and the chase camera, 20 s after 8 s of warm-up, and writes the verdict: the battle's floor 30 FPS
  and target 60, typical 60 with a frame mean of 12 ms or under. The maintainer's screens are 3840x2160, so a fullscreen window
  is 4K; the check renders the 3D at 1 080 lines (`scale3d=1080p`, the HUD at the screen's size) to measure Q20's 1080p, and
  `FULLSCREEN_SCALE=1` measures the screen's own resolution.
- **Tests**: `test_battle_mix` (the table at 58, 100, 500 and 1 000, scaling, parameters), `test_bench_layout` (seeded plans,
  spacing hull to hull, the 8 km lattice, a quarter of the capitals a side, four sides every pair hostile, the slab clear of
  every ship, the moon), `test_standins` (a gun fires only at hostiles within 4 km and only inside its gate at a limited turn
  rate, an interceptor removes only hostile bolts within 1.5 km, rocks are static rows that bolts hit, a rebase moves rocks and
  capitals, the moon bends a coasting path about 13.5 m in 30 s) and `test_bench` (battle and typical runs write every entity
  count, the bench factions go afterwards while the stand-ins fly on, and the next run takes them away).

### §17.7 The hit broad phase and projectile kinds (T08)

- **Before**, `HitResolver` put every projectile against every active hull each tick (a bounding-sphere test, then the shape
  sweep for the few that passed): projectiles times hulls, so about N squared in a fight (3.7 ms of a 17 ms tick at furball 100,
  300 bolts against 100 hulls).
- **Now** the resolver gathers the tick's hulls and projectiles into packed arrays once and asks `HitBroadPhase` (pure,
  `src/combat/hit_broad_phase.gd`) for the pairs that pass the sphere test, as `bolt * hulls + hull` in ascending order, which is
  the old loop's order. Only those pairs reach the faction, shooter and destroyed checks and the shape sweep, unchanged.
- **Any hull size.** Hulls sit in a grid of five levels (cells of 64 m, 256 m, 1 km, 4 km and 16 km); each goes into the finest
  level whose cell is at least twice its reach, at the cell holding its centre, and each level keeps its largest reach. A
  projectile looks, per level, at the cells its reach plus that largest reach can touch, so a 10 m fighter and a 1 km capital
  are both found from anywhere they reach without filling the fine cells. A look that would cover more cells than the level
  has hulls (a 3 km beam), and a hull that fits no cell (not finite, beyond the top level or the grid), test everything instead.
- **Native and GDScript ran the same grid.** `ScsHitSweep` (`native/src/hit_sweep.rs`) answers; the GDScript code was the
  reference until M4-T37 removed it (its work counts are recorded in `tests/fixtures/parity/hit_broad_phase.json`). Both use the same levels, cells and
  fallbacks and the sphere test in 32-bit vectors with 64-bit scalars in the engine's order, so the pairs and the work count
  (`pairs_visited`) are the same bit for bit. The plan named sort and sweep for the fallback; the same grid was chosen so the
  two paths can be compared pair for pair and count for count.
- **Why nothing changes**: the broad phase returns exactly the pairs the old sphere test accepted, in the old order, so the
  resolver sweeps the same pairs and lands the same hits (`test_hit_scale` compares a seeded melee against a broad phase that
  tests every pair, on both paths). A hit handler that retires a later projectile still stops it, as before.
- **Projectile kinds.** `Projectile.kind` is `bolt`, `beam`, `missile` or `mine`, each with a stand-in hit radius
  (`HIT_RADIUS_BY_KIND`, set by `set_kind`) until roadmap M12 brings the real weapons. The resolver treats every kind alike: a
  sphere of the projectile's radius swept along the segment it flew this tick, so a beam is a projectile that flies its whole
  length in the tick it fires, and a proximity mine a slow one with a fuse-sized radius.
- **The windowed hit spike (AC6)** was not the sweep: `ImpactFlash` built a quad and two materials for every hit, and in a
  window that creation stalled the tick by about 7 ms on many hits. Flashes now share them per bolt colour; the fade is per
  instance (`transparency`), so the look is unchanged.
- **Not moved**: `ContactScan.incoming_fire` still tests every bolt per querying ship inside the native contact field; T15's
  simulation core unifies the two.

### §17.8 The body registry and entity kinds (M4-T09)

```
native/src/body_registry.rs     ScsBodyRegistry: the scan's bodies, read natively in one refresh a tick (removed by M4-T42)
src/ai/body_kind.gd             BodyKind: ship, capital, turret, missile, mine, static, prop; rocks and mines are obstacles
```

- **What it ends.** After cycle 4 the scan's queries were native but the scan itself was still gathered in GDScript every
  tick (`ContactScan.from_tree`: walking the groups and reading about fifteen properties a body), with the broadcast scan
  built the same way and a freed-body check on every `shared` call. On a world with no core, `shared` then came from
  `ContactScan.from_registry`: no per-body GDScript a tick, with `from_tree` as the reference. Since M4-T42 every world
  has a core, so the registry (now the core's own registration, §17.13) is read only through the core; `from_registry`,
  `from_tree`, `from_broadcasters`, `ScsBodyRegistry` and the `gathers` count are gone.
- **Membership** (as built in M4-T09; the core keeps the same rules, §17.13). The registry was told the `targetable` and
  `damageable` groups (`set_members`, the group arrays passed whole) when they changed: `ContactScan` listened to the
  tree's `node_added` and `node_removed` for markers and hulls. A
  pool ship stays in the tree when parked, so play rarely changes the members; spawning and parking do not.
- **The refresh** (the core's first sync since M4-T15). Each tick's first scan called `refresh` once. For every member it asks the engine what
  `Targetable.is_active()` and `Damageable.is_active()` ask (in the tree, visible, processing; a hull's `destroyed` flag only
  for a body with no active marker), then reads the active body's global transform and its `linear_velocity` (a prop's
  marker `velocity`) through the node's own getters, so every value is the one GDScript reads. The plan said
  `PhysicsServer3D` by RID; that differs from the node by a quaternion round trip after any teleport (a spawn, a rebase),
  which breaks bit parity, so the node's getters are used (they are engine calls, not script). The axes are normalised as
  `Vector3.normalized` does it, in 32 bits. Faction, name, kind and radius are read only when a body turns active, when it
  is hidden or shown (each body's `visibility_changed` touches it, which covers the pool's release and acquire in one
  tick), or after `ContactScan.touch(body)` or `invalidate()`. Rows come in group order (markers, then hulls with no
  active marker, deduplicated by body), then the node-less static rows.
- **Hull and selection** are read when a contact is first handed out (`Contact`s are made lazily since cycle 4; the tree
  gather did the same until M4-T42 removed it), so a scan hands out what is true when it is asked, whatever changes between
  its build and its queries (a hit, the console, the player). A driver that changes its ship's selection first calls
  `ContactScan.note_selection`, so this frame's scans still hand out the selection they were built with (M3's behaviour).
- **The broadcast scan** is the core's `select` (the registry's until M4-T42): a row, read now, for each active marker of
  `Targetable.broadcasters()` in that list's order (a body's second marker gets its own row, as `from_broadcasters` gave),
  with each broadcaster's range read in GDScript. A body's hull is its first `Damageable` in group order, which is child
  order, so it is the one `Damageable.of(body)` finds.
- **Kinds** (`BodyKind`). A marker's `kind` property (M4-T07 adds it to `Targetable`) is read as a name or a value; a
  body without one is a ship. `static` and `mine` rows are never contacts: `contacts_for` and `nearest_for` skip them, so a rock field or a mine belt never fills a fighter's twelve. `statics_for(own, at, faction, k)` gives the
  `k` nearest by surface distance (centre distance less radius, equal ones to the earlier row) within the sensor range,
  in scan order; the field searches the cells the range plus the largest static radius reaches. `Perception.statics`
  holds them (setting `ai_nearest_static_k`, 4; 0 = none) and `AiPilotDriver` adds them to avoidance's contacts:
  `AvoidanceMath` treats a contact as an obstacle with its radius and velocity; for a rock or mine its horizon is at least
  the time a sideways RCS burn takes to clear the obstacle's reach (plus `URGENT_SETTLE_S`), so a 150 m rock is seen early
  enough to go round, while ship-sized contacts keep M3's horizon. The fire lane does not read statics.
- **Rows with no node.** `ContactScan.register_static(id, position, radius, kind, faction, world)` adds a rock (by RID) or
  a mine row to the scan, after the bodies, in registration order; `unregister_static`, `clear_statics`. A row belongs to
  the `WorldFrame` it was registered with (its position is in that frame): that world's `rebase` calls
  `shift_statics(shift, self)` and moves only its own rows, once, by the nodes' shift; a row with no world never moves. Ids
  must be unique and not instance ids.
- **NaN radii.** A static whose surface distance is NaN (a NaN radius or position) is never an obstacle.
- **Bad input never panics.** `set_statics` and the field's `set_kinds` check their array lengths, log one error and keep
  nothing; the scan then answers nothing, as for a rejected `load` (it answered from GDScript until M4-T42 removed the
  loops).
- **Still per tick in GDScript:** the bolts' gather for `incoming_fire` (T15 unifies it with the hit sweep's rows).

### §17.9 The native flight step (T10, N4)

```
native/src/flight_step.rs       ScsFlightStep: FlightModel.compute, the SpeedGovernor and the ship's force application for every
                                batched ship in one call, by body RID through PhysicsServer3D
src/ship/flight_batch.gd        FlightBatch: a child of World at physics priority -1; gathers, steps, keeps the outputs; the
                                `flight` console provider
src/ship/ship.gd                a ship is `batched` (every ship but the player's); its _physics_process then only takes the edges
```

- **One call for all AI ships.** After the AI drivers (-10) and before the ships (0), `FlightBatch` packs each batched ship's
  `FlightCommand` (the four group levels, strafe, rot, the track and face directions, the environment acceleration, and the
  flags brake, autotrack, assist and propellant) into packed arrays and calls `ScsFlightStep.step` once. The step reads each
  body's basis and velocities from the physics server (what `RigidBody3D` reads too), runs the model, the governor's gain and
  cap and the hard ceiling, and applies the nozzle forces at their positions, the RCS force and torque, the cap and the
  environment force to the body in the order `Ship._physics_process` applied them. The outputs (the applied force and torque,
  the body-frame forces and torques, the levels, the RCS shares, the flow, the flags) come back as two packed arrays; a ship
  reads its row only when asked (`applied_force()` for the ram resolver, `get_flight_output()` for the glow and the audio),
  and the batch draws the reaction mass when the tank is finite. The per-nozzle `nozzle_forces` of a batched ship's output
  stay empty: nothing reads them for an AI ship.
- **The player's ship never joins** (`console_owner` switches `batched` off in `_ready`), so the GDScript path stays the
  reference and the player's feel is untouched. Any ship can be taken out (`batched = false`). Until M4-T37 a library without
  the class, `perf_native` off or `perf_native_flight` off left every ship on its own model; M4-T37 removed both settings,
  the game refuses to start without the library, and the batch always flies the AI ships.
- **The assist's state follows the ship.** `FlightAssist.pod_yaw_smoothed` is the model's only state; the native slot keeps
  its own copy. When a ship changes path the value is carried over (to native at the next gather, back to the model at the
  next GDScript tick), and `set_assist` and `reset_to` clear both.
- **Parity is bit for bit.** The step repeats GDScript's arithmetic: 32-bit vectors, 64-bit scalars, a scalar rounded to 32
  bits before it scales a vector, Godot's `Vector3` operator order, its `clampf`, `minf`, `maxf` and `signf` comparisons, and
  `exp` and `atan2`. Since M9-T04 the native step takes them from the `libm` crate (pure Rust, the same bits on Linux and
  Windows) while GDScript calls the host's libm, so the two may part by an ULP or so on the fields downstream of those calls.
  `test_flight_step` runs 10 000 seeded commands and states per ship type through both: every field bit for bit except those,
  which hold to a measured ULP tolerance written in the test; `test_flight_batch` flies a batched ship and its GDScript twin
  through one position (collisions off: Jolt rounds the torque of a force at a point against the body's world position, so
  twins at different positions can never match bit for bit) and finds the same velocity, spin, track and applied force.
- **Entity-type-agnostic.** A slot is a spec (mass, thrusts, gains, limits, inertia, maxima) and a layout (any number of
  nozzles in the four groups, their positions and exhausts, the group torque axes), so a capital ship's or any other
  `ShipSpec` and hardpoints register the same way; nothing in the step is sized for a fighter. `register` snapshots the spec,
  mass included: anything that changes a ship's mass or thrust at runtime (burnt fuel, damage, a capital ship's modules) must
  register the ship again (`FlightBatch.join` on a joined ship does that).
- **Bad input never panics.** `register` checks the arrays line up and returns -1 after one error; `step` checks the per-ship
  array sizes and that every slot is known, and on a mismatch logs one error, applies nothing and returns false, so nothing
  flies that tick (M4-T44 removed the GDScript fallback that flew each ship's own model). A body not in a space (a parked pool ship) gives a row of zeros and no force.

### §17.10 Far-ship dots and the node diet for AI ships (T11)

History (M4-T31): the node diet below was measured on the M3 renderer. T31 removed its level nodes, their pose sync and the depth
proxy; a lean ship now draws its hull on one `Hull` node (11 nodes of its own besides its guns, was 16), and the far dot's colour is
the manifest's `mesh.mean_albedo` (M4-T30d). The far dot itself is unchanged.

```
src/ship/ship.gd                 `lean` (AI ships): no cockpit, anchor or fallback node; collision shapes as shape owners;
                                 `set_far_dot` hides the ship's visuals and hands it to the world's FarDots
src/ship/thruster_visuals.gd     `instanced`: every plume of a ship is an instance of one multimesh (cone and core in one surface)
src/ship/running_lights.gd       `instanced`: the three markers are instances of one multimesh (the colour in the custom data)
src/ship/hull_depth_proxy.gd     (removed with the splats, T31) the proxy draws the fallback mesh merged into one surface; on a lean ship it also draws the
                                 fallback mesh itself
src/rendering/lod_switcher.gd    the far level: under settings.far_ship_dot_px on screen an AI ship is a dot (M7-T26)
src/rendering/far_dots.gd        FarDots: one MultiMeshInstance3D under World, a point per far ship, updated each frame
assets/shaders/far_ship_dot.gdshader   the dot: the hull's angular size with a 1 px floor, dimmed by the inverse square under it
```

- **Why.** A pooled AI Starfury was 112 nodes and a raider 74 (the player's 123): a `CollisionShape3D` per hit volume (14 and
  13), a `Node3D` and two mesh instances per plume (24 and 4 plumes), three marker meshes, the cockpit interior and anchor, a
  fallback mesh node. The rebase shifts and resets every one of them, the body sync propagates every transform, and each
  visible surface is a draw call: the depth proxy alone drew the hull's 13 material surfaces (9 on a raider). Measured on the
  GPU, an idle AI ship in view cost about 15 draw calls.
- **The lean set** (`ShipAssembly` option `lean`, on for every pool ship, never the player's): the body; the collision shapes as
  shape owners of the body (`create_shape_owner`, the same shapes, contacts and ray hits, no node); the splat levels and their
  `SplatPoseSync`; one `HullDepthProxy` node that draws the proxy while the splats are drawn and the fallback mesh with its own
  materials when the fallback is on; `ThrusterVisuals` on the body as one multimesh; `RunningLights` as one multimesh; the guns
  (a marker and a flash per muzzle, the weapons' own) and the gameplay components (`Targeting`, `AiPilotDriver`, `Damageable`,
  `Targetable`, `LodSwitcher`). A Starfury ally is 19 nodes (112 before) and a raider 24 (74): 16 and 16 besides
  their guns' muzzles and flashes, the plan's bound. The player's Starfury stays at 123.
- **One surface per part.** The proxy is the fallback mesh merged into one surface of positions and normals (all its shader
  reads), made once per mesh and shared, for every ship (the player's too: the picture is the same). The instanced plume is the
  unit cone and the core disc in one surface with one material: the core texture's radial falloff is baked into the disc's
  vertex colours, the disc sits at a share of the length, and the level is the instance colour's alpha (the nodes used the mesh
  `transparency`). The markers share the quad and the shader of §7.3, the colour read from the instance's custom data
  (`use_instance_tint`). So a near AI ship draws three surfaces; measured on the GPU, 20 idle raiders in view add 45 draw calls
  (the probe counted 2.25 a ship, but it does not count the markers' multimesh, so the real figure is higher; with splats a near AI ship measured about 5 draw calls), against about 15 a ship before. The plan's target of under 3 was not met: each visible splat node adds about 2 calls (T27 looks at it).
- **Far dots** (§14.4's last level). Each frame the `LodSwitcher` measures the ship's size on screen; once its bounding radius
  is under `settings.far_ship_dot_px` (2 px; a fixed 3 000 m before M7-T26) an AI ship is a dot: `Ship.set_far_dot` hides its splat levels, proxy, plumes, markers
  and guns, and `FarDots` (one `MultiMeshInstance3D` under `World`, never culled) draws it as one instance, so every
  far ship together is one draw call. It shows its level again at 90 % of the distance (`LodSwitcherMath.far_dot`), never
  flapping on the line. The dot is the hull's opacity-weighted mean paint from its coarsest level's splats, lit as §7.3's
  lit side (1.2, applied before the sRGB to linear step as GDGS applies it), at the hull's angular size with a 1 px floor
  and dimmed by the inverse square under it, like a running light; alpha-blended and depth-tested, so a nearer hull's proxy
  hides it. Each frame it writes every shown ship's drawn pose in World-local metres. It is shiftable, so a rebase moves the
  dots with everything else (no frame shows one at its old place); on `rebased` it goes back to the World's origin and moves
  the dots instead, so its own offset never grows. A parked ship draws none, a forced level (`lod`) and the player's ship never become dots, and a ship back from the
  pool starts drawn in full. Headless there is a camera too, so dots are taken there as well; it costs the frame, not the tick.
- **What it does not change.** Ships, physics, contacts and the gameplay components are the same; the player's ship keeps
  every node. The plumes' lights stay emitters on the plume positions (the ship's `ThrusterVisuals` is their anchor), and a
  hidden instanced ship's lights go dark. The look of the plumes, markers and dots is the maintainer's (H).
- **Console**: the `lod` provider's `far_dots` counts the ships drawn as dots; setting `far_ship_dot_px` (M7-T26; was `far_ship_dot_m`).

### §17.11 Missile, beam, interceptor and mine stand-ins (T12)

```
src/perf/standins/missile_standin.gd   MissileStandin (RefCounted): a missile's steering, proportional navigation, the launch
src/perf/standins/beam_standin.gd      BeamStandin (Node3D under a capital): fires a 3 km hitscan beam as a one-tick projectile
src/perf/standins/mine_standin.gd      (gone, M10-T15: `MineField`, section 22.9) every mine of the battle as rows
src/weapons/projectile.gd              + `steering` (a guided projectile's hook), `fire_beam` (a beam's one tick)
src/combat/hit_resolver.gd             + a beam is retired after the resolve that swept it
```

- **What they are for.** The rest of Q19's and Q21's weapons, so the hit sweep, the interceptors and the per-entity counters are
  measured with every kind: guided missiles, beam lasers, interceptors that also hunt missiles, and proximity mines. Bench-only
  like T07's stand-ins, built by code with no assets, replaced by M12's weapons.
- **Missiles** are `Projectile`s of kind missile (hit radius 2 m) whose `steering` hook gives the tick's velocity before the
  projectile moves: proportional navigation (gain 4) at a constant 350 m/s, the turn limited to 0.6 rad/s (about 21 g), for 20 s.
  The hook's object rides on the projectile (`guidance`), because a `Callable` does not keep a `RefCounted` alive. The director
  keeps the mix's count in flight (`missile_target`, 0.4 per fighter): at most two launches a tick, from the capitals in turn, each
  at its capital's strike target, the nearest hostile fighter within 6 km (looked up again every 30 ticks), aimed at the lead.
  Without its target a missile flies straight on until its lifetime ends. The hit resolver sweeps it like any projectile.
- **Beams** are two emitters per capital (`BeamStandin`), each firing every 2 s at its capital's strike target when that is within
  3 km. A beam is a `Projectile` of kind beam laid by `fire_beam`: its whole 3 km segment is its one tick of flight (it does not
  move in its own tick), so the resolver sweeps it through the hit broad phase in the tick it fires and the earliest hit along the
  segment, the first hull, takes it. The resolver retires every beam after its resolve, hit or not; beams are fired after the
  scan is built, so they never reach the scan's incoming fire. A 3 km look covers more cells than the grid holds hulls, so the
  broad phase tests a beam against every hull (§17.7); at 0.5 Hz per emitter that is about one beam a tick at battle 300.
- **Interceptors** now take candidates from the hit broad phase: once a tick the director gathers every projectile in flight but
  beams and asks the grid which lie within 1.5 km of each interceptor due (the interceptors as hulls of 1.5 km reach, the
  projectiles as points), then each interceptor shoots down the nearest hostile missile in reach, else the nearest hostile bolt.
- **Mines** (M4-T12; since M10-T15 the `MineField` of section 22.9, with T03's 60 m trigger and falloff blasts, where this note's flat numbers no longer hold) are rows in one node (no node per mine, one `MultiMeshInstance3D` draws them): 50 m trigger, 100 m blast,
  200 hull points. The layout lays the mix's mines (`max(100, N)`, every one) as small groups (M7-T65): each side's share in seeded
  groups of 4 to 8 (sizes adding up to the share), laid only in the fights inside the rock slab, where the fighters were measured
  to fight: 2.5 to 4.4 km out from a fight's centre along a side's direction, 700 m either way across it and 1 km below to 300 m
  above the centre (the knot ahead of each side's capitals, where its fighters come out of their jump points and the others meet
  them). A side's groups lie on the other sides' approaches, in turn. Within a group each mine lies 40 to 70 m from one laid
  before it and 30 m or more from the rest, so every mine is inside a neighbour's blast and a group goes off as a chain; the
  nearest mines of two groups lie at least 250 m apart, so no chain crosses. None inside a starting hull's trigger (the player's
  start too), within 10 m of a rock or within 100 m of the slab's edge. Each tick a third of the mines (by index) ask the grid for a hull hostile to
  their layer whose sphere comes inside the trigger; one that finds one goes off, applies a `HitInfo` with cause `mine` to every
  hull whose sphere lies within the blast (friend or foe) and is removed. During a bench run it is laid again in its place
  after 10 s, so the groups hold the mix over the run (not after it, M7-T59). The hulls are the director's per-tick list of what
  flies (the pool's fighters, the capitals, the player). Mines are not in today's contact scan: they have no `Targetable`, and
  T09's body registry takes them as rows of kind `Targetable.Kind.MINE` (`position_of`, `faction_of`, `kind`,
  `TRIGGER_RADIUS_M`, and the `laid` and `detonated` signals).
- **Mines go off whoever's they are (M7-T64).** Besides the hostile trigger, a mine goes off when anything touches or hits its
  3 m body (`DRAWN_RADIUS_M`), whatever its side and the other's: a hull touching it (checked every tick for every mine, along
  the hull's last move, so a fast ship cannot pass through between checks; a fighter-sized hull by its sphere, a bigger one by
  its hit volumes, since a capital's sphere is far from its box), a bolt, beam or missile reaching it (the hit resolver keeps
  every belt's mines beside the rocks and calls `MineStandin.strike`; it goes off at the mines' next step), or another mine's
  blast reaching it (the same tick, so a dense belt can go off in a chain). Only the 50 m trigger still asks whether the hull
  is hostile to the layer. Mines stay out of the target list: the player aims at the drawn sphere. Making them targets would
  need the targeting system, the HUD, the radar and the target menu to take a row with no node, and would show a side the
  enemy mines Q27 hides. Provider `mines`: `laid`, `in_play`, `set_off`, `by_trigger`, `by_touch`, `by_shot`, `by_blast`,
  `relays` and the nearest mine in play to the player (`nearest_m`, `nearest_side`, `nearest_hostile`); `combat` gains
  `mines_struck`.
- **A mine that goes off explodes (M7-T64 follow-up).** `StandinDirector.add_mines` hands the belt to
  `DestructionDirector.watch_mines`, which draws each `detonated` (shot, touch, trigger or chain, one per mine) at the mine's
  place as a death is drawn (M4-T23's `ExplosionLod`): its fireball grows to the 100 m blast (radius `BLAST_RADIUS_M /
  Explosion.FIREBALL_FINAL_SCALE`), the full `Explosion` near, the reduced one farther, a `FarFlashes` point past that (energy
  `MineStandin.BLAST_ENERGY_J`). At most `MINE_BLASTS_MAX` (12) mine explosions are alive at once and the rest are far flashes,
  so a battle's chains (about 960 per 30 s at 1000 ships) never pile up nodes. A full one plays the ships' `explosion` sound,
  once a tick (`mine_exploded`), so a chain sounds as one blast. `mine_blasts` counts them by level.
- **Counters**: `beams` (emitters), `missiles` (in flight) and `mines` (in play) per tick, beside T07's; a run's summary has
  `weapons` (launches, missiles shot down, beam shots, mines set off over the window) and the director's cost by part
  (`parts_us`: gather, engines and guns, interceptors, beams, missiles, mines, launches) with the missiles' steering, which runs
  in the projectiles' own tick.
- **Tests**: `test_missile_guidance` (a crossing fighter hit within the lifetime at the turn rate and missed at a tenth of it, the
  turn per tick limited, the speed held), `test_mine_trigger` (hostile only, the trigger from a hull's surface, the native and
  GDScript grids agree with the plain definition, the blast's reach) and `test_standins` (a beam hits the first hull and none
  behind it and is gone after its tick, beams at 0.5 Hz within 3 km, an interceptor takes a missile in reach first and never
  anything outside 1.5 km, a missile hits a crossing fighter through the resolver, the count in flight holds, a mine goes off on
  a hostile, never a friend, hurts every hull in its blast and is gone, checks every third tick and is laid again, a rebase moves
  the mines), `test_bench_layout` (the mines hold the mix per side; M7-T65: groups of 4 to 8 of one side, each a chain, no blast
  reaching another group, all in the rock slab on a fight's approach, clear of every ship and rock, seeded) and `test_bench`
  (a battle run counts beams, missiles and mines; M7-T65, slow: in a battle of 300 AI fighters set mines off and their groups
  follow). M7-T64: `test_standins` (a bolt or missile of any side sets off a mine of
  any side and one clear of the body flies on, a touch of any side sets one off on any tick and a fast pass-through too, a
  friend inside the trigger does not, a capital touches with its hull and not its sphere, a blast carries on through the mines
  it reaches), `test_bench` (after a run the player's side shoots and flies into a mine of its own and an enemy's, each taking its
  group with it (M7-T65), and an untouched own group 30 m off stays), the Rust tests in `native/src/weapon_kernels/tests.rs` (trigger, touch, swept touch,
  blast reach) and `test_mine_kernel` (a carrier's reach: the mines it reaches all go off, any other only by a blast).
  `test_mine_blast` (a mine that goes off shows one explosion at its place, as big as the blast, and a sound; a chain one per
  mine and one sound; the reduced effect between, a point flash and no node far away; past the cap a flash).

### §17.12 Jolt collision layers and far-ship interpolation (T14)

```
src/ship/collision_layers.gd        CollisionLayers: the layers, the masks by kind, and `collide` (the either-way rule)
src/ship/ship.gd                    layers by kind at `_ready` (the lean AI ship is a fighter, any other ship the player's kind);
                                    a far dot's body is not interpolated
src/perf/standins/capital_standin.gd, asteroid_field.gd   the capitals' and the rocks' layers
src/combat/ram_resolver.gd          a rigid pair whose layers do not meet in Jolt (none today) goes through the swept test at any speed
src/world/world_frame.gd            `last_settle_resets`: the nodes the end-of-tick interpolation reset reached
```

| kind | layer | mask (collides with) |
|---|---|---|
| player (a ship that is not lean, and any body left on the default layer) | 1 | everything |
| AI fighter (a lean ship) | 2 | player, fighter, capital, rock |
| capital | 4 | player, fighter, capital, rock |
| rock (the RID body of T07's field) | 8 | player, fighter, capital |

Two bodies collide when either mask holds the other's layer (Godot's rule; the masks above are symmetric, so it does not
matter). Everything the table does not list is as before: a bolt (a `Node3D` flown by hand, §17.7) and a mine (a row of
`StaticRows`, §17.16) have no Jolt body, so they have no layer.

- **Fighters collide with fighters (Q33).** The first build took AI fighters out of each other's mask and let the ram resolver's
  swept test do their collisions; the maintainer ruled against it: two fighters that pass through each other, with no momentum
  exchanged and only an inelastic ram, break Newtonian motion, and it bought no measured time (the physics stage did not fall).
  So any two AI fighters, allies included, get Jolt's contact response as before layers existed, and the ram resolver is the
  base's for them: Jolt's contacts decide below tunnelling speed, the sweep above it. `_jolt_can_touch` stays as a guard for a
  rigid pair whose layers do not meet, none of which exist today. The player keeps the default layer and collides with everything.
  A ship that is given layers before it enters the tree keeps them. What the layers do now is name the kinds, keep a rock from
  pairing with a rock, and leave room for a later kind (debris, props) to opt out.
- **Capitals and rocks.** Capitals pair with every kind (a fighter into a capital is a Jolt contact as before). T29 made rocks
  rows with no node; they are still RID static bodies in Jolt (their row id is the body's RID id), so a fighter into a rock still
  bounces off it in Jolt and still takes the prop ram of §17.16 from the rock's row. Their layer only keeps rocks out of pairs
  with each other.
- **The settle.** A rebase inside a tick resets the interpolation of every visible, interpolated shiftable node at the end of the
  tick (§10, `WorldFrame._settle`), and `reset_physics_interpolation` walks the node's whole subtree. A far dot's ship
  (`Ship.set_far_dot`, §17.10) is drawn by `FarDots` from its tick pose, so its body is set to `PHYSICS_INTERPOLATION_MODE_OFF` and
  the settle skips it, subtree and all; back near, the mode returns to inherit and the interpolation is reset once. A dot moves
  at the tick rate, by one tick of travel at most (2.5 m at 150 m/s, 10 m at 600 m/s; a few pixels at the 3 km a dot starts at, (H)). `WorldFrame.last_settle_resets`
  counts the nodes the last settle reached.
- **Settings.** `collision_layers` and `far_ship_interpolation_off` were the switches for measuring either half alone; M4-T37
  removed them, so every body takes its kind's layers and a far dot is never interpolated.
- **Measured** (battle 300 and 500, Cycle log, M4-T14): the physics stage and the tick median are unchanged within noise; the
  rebase shift falls by 1.5 to 2 ms, a third, which is the far ships' interpolation alone.
- **Tests**: `test_collision_layers` (the table, two fighters meeting report a Jolt contact and exchange momentum,
  allied fighters collide, 30 m/s costs each at least half its hull once as a contact ram, 600 m/s takes the swept ram, a 4 m/s
  bump hurts nobody, the player bounces off a fighter, a capital and a rock pair with a fighter, a bolt and a mine have no body,
  the settle walks only the interpolated nodes, a far ship is left out of it and returns) and `test_fighter_melee` (a seeded melee
  of eight fighters, 2 966 contacts and 11 rams, whose digest equals the base's byte for byte; since M6-T18 the melee and
  its contact count are pinned in `test_core_state`).

### §17.13 The native core (T15)

See the [native-core index](native-core.md) for the overview and split sections.

### §17.14 The low-attention tier (T21)

```
native/src/tier.rs               the tier's rows (far fighters and capitals with no body and no node) and the integrator: the
                                 pose advanced every tick, the forces recomputed on the row's beat; the pull from point sources;
                                 the candidate walks; engine-free, under test_sim_core's guard
native/src/tier_rows.rs          the core's shell: types, add, attrs, control, hulk, take, state, period, gravity, the walks
native/src/sim_core.rs           the tier stepped inside sync_in and its rows appended after the statics, flagged FLAG_TIER
src/ai/tier_director.gd          TierDirector: a child of World at -12 (before the core's sync); the radius and the hysteresis,
                                 promotion and demotion, the row and body handover; the `tier` console provider
src/game/ship_pool.gd            park_in_tier, return_from_tier; release takes a tiered ship's row with it
src/ship/ship.gd                 park_for_tier, unpark_from_tier, assist_state, set_assist_state, hulk
src/perf/standins/capital_standin.gd   park_for_tier, unpark_from_tier; the director skips a parked capital's engines and weapons
```

- **Why.** At `battle` 500 half the fighters and most capitals are more than 10 km from the player, out of sensor range of
  anything the player sees, and each still cost Jolt's step, the body sync and the propagation of its transform to fifteen
  child nodes (T19: 2.8 us a ship for the sync alone, about a third of the physics stage), a flight step, a cannon step and a
  slot in every broad phase. The tier takes those ships out of Jolt and out of the scene's processing and keeps them as rows
  the core integrates itself (Q15, Q22), so the tick scales with the near count. T22 gives the rows brains and fire, T23 their
  dots and radar blips.
- **What a tier row is.** One row in the core's tier table: the body's id and its hull's, the kind (a fighter of a registered
  type, or a capital), faction, radius, broadcast reach, hull fraction, name, position, velocity, attitude, spin, a capital's
  cruise velocity, the command a fighter flies when the brains hold none for it, the assist's smoothed pod-yaw state, the hulk
  flag, a stagger ordinal and what the last beat left to apply (acceleration, angular acceleration, the speed ceiling). A
  fighter type is the flight kernel's `Body` (T10's maths: the same spec, nozzles and torque axes `ScsFlightStep` flies) plus the
  centre of mass its nozzles turn it about; the director registers each `ShipSpec` once (`FlightBatch.type_arrays`).
- **The integrator.** Inside every `sync_in`, before the bodies are read, the core steps the tier for the current tick, so a
  tier row in the scan leads the body rows by one tick's motion (a demotion shows two ticks' motion in one scan step, a
  promotion the same pose twice; the steps per tick stay exact, and `test_tier_handover` checks the scan stays within that
  tick of its path). Every row advances semi-implicitly as Jolt does: the velocity by the
  held acceleration, then the position by the new velocity, the spin by the held angular acceleration, the attitude by the
  spin (the axis-angle rotation, re-orthonormalised). On its beat (every `tier_hz` ticks, staggered by ordinal) a fighter's
  held command (the row command the brains wrote, `row_commands` by body id, else the command it was demoted with) goes
  through `kernels::flight::tick` with the beat's dt: the engines' force (nozzles, RCS, the assist's cap; the pull is
  added every tick, below) over the mass is the acceleration; the RCS torque plus each nozzle force's moment about the centre of mass, turned into
  the body frame and divided by the spec's inertia, the angular acceleration; the spec's speed limit clamps every tick. A
  capital follows `CapitalStandin.cruise_force`'s law (toward its cruise at 2 m/s^2 at most, holding off the pull) and keeps
  its attitude. A hulk holds no force and no brain: it coasts on its last motion and is never removed for being idle (M12's
  disabled hulks, `docs/roadmap.md`). The pull (M6-T07) is the World frame's residual, worked out for every row at once from
  the tick's one sample (`Frame::residual_rows`, the bits a ship at the same place gets) and applied every tick on top of the
  held engine acceleration (the beat takes it only as the brake's and the cruise law's feed-forward), so a parked ship falls as
  its body would. Fuel is not drawn in the tier.
- **The rows in the scan.** After the statics the core appends the tier rows to `Rows`, flagged `FLAG_TIER` and `FLAG_HULL`
  (a hulk `FLAG_HULK` too), `rigid` (a ship to the brains' contacts; a hulk is not) but never `FLAG_RIGID` (no Jolt body) and
  never `FLAG_HULL_ACTIVE` (nothing sweeps or rams a tier row in T21; T22 adds the sphere sweep and the fire). So the near
  brains see far ships as contacts, `row_of_id`, the handles (negative for a tier row) and `rows_digest` hold them, while the
  kernels that write to a body or fire from one skip them: the hosted drivers' step holds a tier ship (the tier replaces the
  far think rate for it; T22's tier brains think for it), the cannon kernel fires nothing from it, the weapon rows treat a
  tier capital as having no row (its turrets, beams, launches and strike wait for T22's aggregated fire), the selection check
  leaves its parked controller alone. The scan GDScript builds from the core (`snapshot`, the first `node_count` rows) never
  carries them. A rebase shifts the tier table and the pull's sources with the rows.
- **Promotion and demotion.** `TierDirector` runs at -12, before the core's first sync, so a tick's rows never hold a body
  and its tier row at once. Each tick the core names, from the rows as the last sync left them and the player's position
  (`AiPilotDriver.driver_frame`), the fighters and capitals in Jolt beyond `tier_radius_m` plus 10 % (`tier_far_bodies`;
  the player's own body left out) and the tier rows within `tier_radius_m` (`tier_near_rows`): the hysteresis keeps a ship on
  the line from flipping every tick. The director hands over at most 64 of them a tick, promotions first (a battle's start
  would otherwise park hundreds in one tick); the budget counts successful demotions only, so a far body the director cannot
  demote (a ship outside the pool) never uses one up. A demotion reads the body's pose and motion through the same getters the core
  reads (so the row starts bit for bit where the body was), its held command (`held_command`: the row command when it flies
  one, else the ship's own command and trigger; that fallback carries the ten scalars and the trigger only, so a GDScript-piloted
  ship's `autotrack` and its track and face directions are dropped in the tier, which matters little since native pilots fly row
  commands) and its assist state, adds the row with the ship's attributes, and parks the
  body: hidden and not processing, which takes it out of Jolt (`CollisionObject3D`'s disable mode removes the body from the
  space), out of the scan (its marker inactive) and out of every per-ship pass; its hosted driver is marked not live by the
  same notification the pool's parking sends, its cannon idles, its name, pilot, hull, selection and wing slot state stay.
  A promotion takes the row (`tier_take`) and sets the body's transform, velocities and assist state from it exactly, then
  shows it; the row command stays in the map, so the flight step flies it again at -1 and the ship's own command is what
  it left with. A capital goes with its turrets and emitters (children of its body) and comes back with them where they were.
  With no live player nothing moves tier; with `tier_radius_m` 0, or the core off, every row is promoted (the bodies come
  back where the rows had flown to; with the core gone, where they were parked, re-placed in today's frame from the world's
  origin at park time, since the rebase skipped them). A pooled ship released while tiered takes
  its row with it (`ShipPool.release`); a capital freed by the bench's `clear` loses its row at the next tick.
- **A hulk's promotion** brings the body back as a hulk: `Ship.hulk` (its assist off for good; `set_hulk` clears its command),
  its pilot dropped, its trigger released, so it coasts under Jolt as it drifted in the tier; demoted again it goes back into a
  row as a hulk. The pool clears `hulk` when it hands the ship out again. Since M10-T10 a disabled capital goes in as a hulk row
  (§22.5); no fighter is disabled without being destroyed yet.
- **What a tier ship is not, in T21.** Not hittable (no sweep, no ram, no blast: T22), not drawn (T23: a dot from its row; its
  far dot leaves with its hidden body), not on the player's radar or targetable by the player (both read active markers; T23),
  not fuelled, not heard. It stays a wing member: `WingDirector` counts a tier-parked, undestroyed ship as in play, so a
  wingman keeps its slot and a group leader its lead. Not a GDScript contact either: the contact field attached to the core
  reads only the rows the GDScript scan holds (`Rows.tier_rows` marks the tier rows at the end), so a GDScript pilot never gets
  a tier row's index; native brains still see tier rows. A hosted driver over a tier row (rare: a parked ship's driver is not
  live) counts in its own events slot, `ai.tiered`, not in the far rate's `held`. Its parked node keeps its last pose: readers of a
  tiered ship's node position (the pool's console list) see where it was demoted, not where its row is.
- **Bit for bit.** The handover copies: a demotion's row equals the body's pose, motion, command and assist state, and a
  promotion's body equals the row's (`test_tier_handover`: 100 handovers over a 20 s flight with no handover error at all,
  on both of T24's schedules). Its scan is not a copy check: the core steps the tier for the current tick before it reads the
  bodies, so a tier row leads the body rows by one tick's motion (a demotion shows two ticks' motion in one scan step, a
  promotion the same pose twice), and the test checks every scan step across the handovers stays within a tick's motion of the
  ship's path. The integrator itself is not Jolt (a 20 Hz force update against Jolt's 60 Hz step; the same
  flight maths), so a ship demoted and promoted flies a slightly different path from one that stayed; the near set, which
  is what the player sees and fights, is untouched. One thread and six give the same rows with tier rows among the
  contacts; `threaded` equals `delayed` (the tier runs on the main thread inside the sync; the job only reads its rows).
- **The rebase** (refactor finding 11) walks the shiftable group once: the nodes it moved are kept for the end-of-tick
  interpolation reset, and a body parked for the tier is left where it stands (its row moves with the core and promotion
  places it); a second rebase before the end-of-tick settle keeps the first one's nodes. **Since M6-T21 the walk is a kept
  list**, `ShiftableRegistry`: the group's nodes in play, World by World, kept from the tree's `node_added` and
  `node_removed` (no site registers by hand), with what the pools and the tier park (`ShiftableRegistry.set_out`: the
  tier's and the pool's parked ships, idle debris chunks and effect emitters) out of it until they are back. A node that
  joins the group after entering the tree (test fixtures; `Projectile` now joins in `_init`) is caught by comparing the
  group's size with what is known before each walk, which reads the group again. The velocity rebase walks the same list.
- **Settings and console.** `tier_radius_m` (10 000 since T23; 0 = off, live), `tier_hz` (20, live). Provider `tier`: `radius_m`,
  `period_ticks`, `fighters`, `capitals`, `rows`, `hulks`, `promotions`, `demotions`, `step_us` (the tier's integration inside
  the sync), `director_us`. Provider `perf` and the bench's entity counts gain `tier_fighters` and `tier_capitals`;
  `fighters_far` counts a tiered fighter as far.
- **Tests.** `test_tier` (the integrator on a hand-held tick: coasting keeps the velocity and spin bit for bit, the pull equals
  the stand-in's, a held command pushes and the ceiling holds, the assist's held acceleration, the capital's cap, a hulk drifts
  and stays, the rows join the scan after the statics flagged tier, a rebase shifts rows and pull once, the candidate walks,
  take hands the state back exactly), `test_tier_handover` (above), `test_sim_core` (the tier's guard; `slot_of` bounded over
  spawn and release cycles, an old handle to a reused slot refused), `test_world_frame` (the rebase and the parked body).

**Tier brains and fire (T22).**

```
native/src/tier_fire.rs          the fighter shot's chance, the seeded roll, the soft fire gate, the far capitals' chances and their
                                 nearest hostile fighter; engine-free, under test_sim_core's guard
native/src/brain_step.rs         a hosted driver handed to the tier thinks on the tier's beat in the AI step's job
native/src/cannons.rs            a tier ship's parked cannon fires through its own gate in a pass of its own; each shot a roll
native/src/weapon_rows.rs        a far capital's guns, beams and interceptors once a second, its launches resolved at launch
native/src/sim_core.rs           the hit sweep's rows: the hull rows, then the tier rows (sweep_rows, sweep_columns)
src/ai/tier_director.gd          hands a fighter's driver to the tier, lands the rolled hits, keeps a row's hull, the costs
src/combat/destruction_director.gd   a tier death where its row flew; every death's blast on its killing hit
```

- **Brains.** A tier fighter's hosted driver is handed to the tier (`AiPilotDriver.set_tiered`, `ScsBrains.set_driver_tiered`)
  when it is demoted, so the AI step's job (T24, on the worker thread, one tick behind) keeps thinking for it on the same rows
  and contact grid as the near brains, every `tier_brain_hz` (3 since fix round 2: every 20 ticks, staggered by the driver's ordinal;
  at once when it is handed over). A tier think is lean (fix round 2, Q65): it skips the rocks and mines, the incoming fire
  and the avoidance, which a tier row cannot use (it collides with nothing and dodges no bolt), and its nearest-contacts
  query walks the ships' rows in scan order (`contact::nearest_among`), the same contacts as the grid's gather for fewer rows
  and no sort. A think went from 10.65 to about 2.5 us. A tier think whose follow path is in control raises the settle event a
  near one raises (`brain_step::tier_events`; M8-T17), and the parked driver settles its pilot's mirror: a route's progress
  and end are seen while the ship is a tier row (before, an encounter patrol that ended its route out there was never released). 2 Hz was tried and failed the loose fairness checks (the raiders
  lost half their hits). A hit does not wake a tier think (fix round 1): it waits for its beat, so the thinks stay staggered
  however the far hits fall (every landed hit used to wake one, and a ship hit every tick thought every tick). The job counts
  and times the tier thinks (`ScsBrains.tier_thinks`, `tier_think_us`, on the job's own clock: the worker thread when threaded,
  the main thread on the inline step, until M4-T37 removed it). Its command goes to the core's row commands, which the tier's integrator flies; its driver
  gets no event (its node is parked). A ship whose native pilot the host does not step yet waits in Jolt until it does, so no
  tier ship is left without a brain. A hulk never thinks. The think also writes what the roll reads with the command: the
  target the pilot wants, its aim error and its fire gate (the miss distance and the cone).
- **A new command flies at once** (fix round 1). A row whose command a think wrote since its last beat (`RowCommand.seq`)
  gets its beat in the next tier step rather than at its stagger: waiting for the beat added up to two ticks of steering lag
  on top of the step's one-tick handover, enough to swing a 4 Hz pilot's nose off its gate, and made the tier's fights
  differ between the inline step (removed by M4-T37) and the threaded step (the same seed's raiders held their trigger 62 %
  more ticks on inline).
- **A fighter's fire.** Its parked cannon (`ScsCannons`, T35) keeps its gate and capacitor: in a pass after the near cannons
  (a tier shot makes no bolt, so the bolt order holds) the gate fires on the row command's trigger as on the body, and each
  shot is a seeded roll against the pilot's target, with no bolt row. The chance (`tier_fire::hit_chance`) is a circular
  Gaussian miss against the disc the hull presents (0.78 of its bounding radius plus the bolt's hit radius; 0.7 until M7-T16, and
  still 0.7 for a far capital's gun): the miss spread by
  the gate's miss distance, the nose's wander (0.007 rad), the pilot's aim error (its skill) and the target's manoeuvres over
  the bolt's flight (8 m/s^2, the flight time from the range and the closing speed), and offset by how far outside the gate
  the row's nose points (a 4 Hz brain holds its trigger for a quarter second after a near pilot's gate would have closed),
  then scaled by the shooter hull's term (`ShipSpec.tier_hit_scale`: 2.3 for the allied Starfury, 2.8 for the raider since
  M7-T16, 0.92 and 1.25 before; a 4 Hz brain flown at 20 Hz changes each hull's shots differently, and the term evens the sides). How the constants were found,
  never on the seeds the fairness tests use (fix round 1): the model's by maximum likelihood over every full-fidelity shot of
  six 12 against 12 melees (seeds 11 to 16, 2 853 shots) and of ten rounds of head-on duels (seeds from 50 000, 3 284
  shots), each hit matched to its shot; the hull terms from the tier against full fidelity in the even fight (12 Starfuries
  against 40 raiders, the maintainer's Q63, found by a full-fidelity sweep) on seeds 101 to 103, both schedules (the Cycle
  log has the sweep and the steps). **M7-T16 refit.** The raider's hull became its reference model's: a smaller bounding radius
  (8.4 m, was 8.8) with more hull across a shot's path, so full fidelity hit it 17 % more while the model's size term shrank,
  and the tier had drifted below full fidelity since M4 (the even fight on the test seeds: 449 tier hits against 761 with the old
  hull). Refitted the same way, never on the test seeds: the size share by matching the model's expected hits to the landed ones
  on held-out duels (seeds from 50 000, 3 521 shots: 0.80) and the 12 against 12 melees (seeds 11 to 16, the shots matched to the
  hostile nearest the nose: 0.75), 0.78 taken; the hull terms on the even fight's fit seeds, widened to 101 to 106 because three seeds flipped the win share on margins of a
  few hundredths (2.3 and 2.8: the tier's Starfuries win 4 of 6 against full fidelity's 3; Starfury hits 378 in the tier against
  452, raider hits 930 against 1 227, mean hull loss 1.55 against 2.04 and 1.58 against 1.88; at 2.2 the tier's Starfuries win 1
  of 6, at 2.4 five). The raider's term barely moves its hits (2.6 to 3.8 gave 972, 786 and 868): its close shots already roll
  near certain, and a tier raider takes fewer of them than a full-fidelity one. The draw (`tier_fire::roll`, SplitMix64 over the seed (the bench's,
  `TierDirector.seed_value`), the core's own sync count, the row's ordinal and the muzzle) is the same on every thread count
  and every run of a seeded fight; the beat keys on the core's sync count too (T21 keyed it on the engine's frame). The hits wait in the core
  (`tier_take_hits`) until the director's next tick (-12), which lands each through the target's `Damageable.apply_hit`
  (a `HitInfo` of cause bolt with the shooter's faction), so the hull, `hit_taken`, `damaged`, `destroyed`, the score, the
  wing's losses, the pool's release and the respawns all run as for a near hit; a kill parks its ship before the sync.
- **Hits on a tier row.** The hit sweep tests the tier rows after the hull rows (`sweep_rows`; the resolver reads
  `sweep_columns`, the ram resolver keeps `hull_columns`): a near ship's bolt lands on a tier ship's hit shapes at its row's
  pose and hurts its `Damageable` (no flash on a parked node). The ram phase, the strike target, the mines' blasts and the
  near turrets keep to the hull rows (a tier ship is not rammed, struck or turret-targeted by near ships). The director
  watches each tiered body's `damaged` and writes its hull to the row, which the brains read.
- **A far capital's fire** (`ScsWeaponRows.step`): once a second each (staggered), its guns roll as one group against the
  nearest hostile fighter within 4 km (near or tier; `tier_fire::turret_chance`: the gun's 1.5 degree gate and the fighter's
  manoeuvres over the bolt's flight), its beams (each every 2 s, alternate seconds) against the nearest within the strike
  reach when it is inside 3 km (0.95), and its interceptors remove up to two hostile missiles each within 1.5 km (the near
  interceptors' pick, sharing their spent mask; a removal is certain, as a near interceptor's shot is, not a roll). Its
  launches join the mix's top-up in turn: a far capital's missile is resolved at launch (the hit rolled from the range,
  `missile_chance`), counts in flight until it would arrive (350 m/s), and then is shot down when an interceptor hostile to
  it (on a near or a tier capital) came within its reach of the missile's path (from its capital to the target) with a shot
  to spare that second (two a second each),
  else lands if it rolled a hit and the target still flies, is not a hulk, and is on the hull life it was launched at
  (`Damageable.life`, bumped by every restore: a released and re-used pool ship is not the same target). The standin
  director lands the hits through `land_hits`.
- **Rams** (fix round 1). A committed rammer (its row command's `ram`, which the tier thinks note too) meeting its target
  where one of the two is a tier row, tier against tier or near against tier, lands ram damage once on first contact: the
  core finds the pairs whose straight paths come within 0.7 of their bounding radii summed over the tick
  (`tier_ram_contacts`), and the director lands them by the near swept rule (`RamResolver.ram_pending`: each hull's share of
  the velocity change when the two move on together), through the ram resolver when there is one so `ram_resolved` hears
  them. Two near ships ram through the ram resolver as before.
- **Deaths.** A tier ship destroyed goes through `DestructionDirector` as a near one does (released to the pool, its row
  with it, `ship_destroyed` and `raider_destroyed`), its pose read from its row (`TierDirector.row_pose`), with no explosion
  or debris (since T23 a far death is drawn by the explosion level of detail). Every pooled ship's or the player's killing hit carries the
  death's blast (`HitInfo.blast_energy_j`, `blast_radius_m`, `blast_point`), for T23; since M10-T09 sized by class and cargo
  and landed on whatever is near, a tier row too (§22.4).
- **Cost.** The tier's main-thread work (the integration, the cannons' tier pass, the landing; the far capitals' rolls and
  launches, with their share of the integration) is timed and its means since the bench window began are `tier.cost_us` and
  the bench summary's tier line, beside the tier thinks (count, most in a tick, their time on the step's clock): at `battle`
  500 0.20 us a fighter row on the main thread plus 0.12 us of thinks (on the worker thread; on the main thread under the inline
  step, which existed at the time), 0.31 us a capital row (fix round 2; it was 0.24 plus 0.72). The main thread's share is the integration with
  its flight beats (about 0.1 us), the cannons' tier pass (0.04) and landing the hits through `Damageable` in GDScript
  (about 14 us a hit, 0.06 us a row). The row commands use an id hasher (`CommandMap`), the core keeps a tier row's hull
  from `note_hull` (no per-ship hull signal in the director), and the landing finds hulls through a cache.
- **Settings and console.** `tier_brain_hz` (3, live; 4 until fix round 2). Provider `tier` gains `brain_period_ticks`, `shots`, `hits`,
  `hits_landed`, `land_us`, `capital_rolls`, `capital_hits`, `capital_fire_us`, `cost_us`.
- **What a tier ship still is not, after T22:** drawn, on the player's radar or targetable by the player (all three since T23); struck
  by a near capital's missiles or targeted by its turrets; selected on its parked targeting (its pilot's target rides in its
  row command; the driver selects it again when promoted).
- **Tests.** `test_tier_fire` (the chance's shape, thinks at `tier_brain_hz`, the brain steering, rolled shots through the
  `Damageable` with no bolt row, one thread and six rolling the same hits, a near bolt on a tier row, a tier kill through the
  destruction director with its blast, a near death's blast, a far capital's group rolls, launches resolved at launch and
  counted in flight, interceptors; fix round 2: a tier think does not avoid; fix round 1: thinks timed and kept on their beat, far missiles shot down, the tier's rams,
  the seed, a far missile on a re-used ship, a kill by a roll through the wing, a pending hit after a promotion, a hit on a
  hulk), `test_tier_outcomes` (slow: the duel, the even 12 against 40 for seeds 1 to 3 with the per-side bound reported
  pending, a cruiser against 12 fighters, far missiles' share shot down, each tier against full fidelity on both schedules), `test_sim_core` (the guard on `tier_fire.rs`),
  `test_tier_handover` (a tier ship thinks at the tier's rate).

**Far proxies, the radar and the explosion level of detail (T23).**

```
native/src/tier.rs               adds each row's proxy (a far dot's paint, or a far hull class), fill_dots, fill_hulls and
                                 clear_of_statics (a promoted row moved clear of a rock or mine), engine-free
native/src/tier_rows.rs          tier_set_proxy, tier_fill_dots, tier_fill_hulls, tier_targets, tier_target, tier_position,
                                 tier_cleared; tier_take clears the row of the statics first
native/src/sim_core.rs           radar_contacts (the radar's contacts from the rows); select answers a parked marker from its
                                 tier row (the broadcasts); tier rows carry their ship's selection
native/src/radar_kernel.rs       the radar sphere's plot (RadarModel.plot's maths), engine-free; radar_plot.rs is its shell
                                 (ScsRadarPlot)
native/src/weapon_kernels.rs     a mine's trigger and blast over the sweep's rows, tier rows among them (mine_can_hurt)
src/rendering/far_dots.gd        FarDots: the tier rows a few pixels across as a second source in the same buffer
src/rendering/far_hulls.gd       FarHulls: the tier rows' hulls, one MultiMesh per mesh their bodies draw
src/rendering/far_flashes.gd     FarFlashes: far deaths as point flashes in one MultiMesh (far_flash.gdshader)
src/combat/explosion_lod.gd      ExplosionLod: the level from the distance and the hull's size; the flash's maths
src/targeting/tier_targets.gd    TierTargets: tier ships as targets, by marker id, from their rows
```

- **Drawn.** At demotion the director gives a row the class of the mesh its body draws (`FarHulls.class_of`: a ship's textured
  hull, a capital's `CapitalStandin.drawn_mesh()`; the box look shares one mesh per class) and its paint (`FarDots.asset_paint`).
  Since M7-T26 each frame `FarDots.view_rows` tells the core the camera (`tier_set_view`), and a row whose radius covers fewer than
  `settings.far_ship_dot_px` is a dot instead of its hull (back a tenth inside, a visual-only column `dotted`): a fighter beyond
  the tier radius is a dot, a freighter keeps its shape. Each class's bounds follow its instances, so the importer's levels work
  on the far hulls too.
  Each frame `FarDots` writes its near ships' dots and then asks the core to write the tier dots after them into the same
  buffer (one draw call), and `FarHulls` asks the core for each class's transforms. A promotion takes the row and shows the body
  in the same tick, and a demotion parks the body and adds the row in the same tick, so a ship is drawn by one of the two in
  every frame. The far proxies' CPU update at `battle` 1 000 is about 0.2 ms a frame (580 dots and 97 hull instances), under
  the 0.5 ms that would have called for a compute pass, so none was built.
- **Radar and targeting.** A tier ship's marker is parked, so the player's candidates, a selection, its readout and the nearest
  hostile read the row by the marker's id (`TierTargets`): the selection names the same `Targetable` before, during and after
  the tier. A controller whose own ship is in the tier reads its own position from its row. A tier think that names or drops a
  target hands it to the parked controller (`EVENT_SELECT`, never the nearest-hostile retarget), and the tier rows carry that
  selection, so a promoted ship holds its brain's target. The broadcast scan hears a parked ally from its row. The radar reads
  its contacts in one pass over the core's rows (`radar_contacts`, markers and tier rows) and plots them in the native kernel,
  in the GDScript's steps and precision; with the tier's ships back on it a `battle` 1 000 frame plots about a thousand
  contacts, and the GDScript walk and plot had cost 73 to 52 FPS (a frame's work comes back about 2.5 times through the extra
  ticks a slower frame runs).
- **Promotion inside a rock.** A row collides with nothing, so `tier_take` first moves it clear of every static row it
  overlaps (rocks and mines) by the shortest way out plus 5 m (fix round 1; first along its velocity, which could carry a
  fighter across a 300 m rock): a fighter as a sphere of its bounding radius, a capital as its hull box (`tier_set_box` at
  demotion), so a grazing rock moves a carrier by the graze, not by its 614 m bounding radius. Eight passes for rocks that
  touch; a row still overlapping after them stays where the last pass put it. `cleared` counts them. A release or a death in
  the tier removes the row with `tier_remove` (no clearance, not a promotion).
- **The explosion level of detail** (fix round 1: from pixels, not fixed radii). The level follows the fireball's final radius
  (1.2 bounding radii) on the current 3D picture (`ExplosionLod.picture_lines`: the window's lines times the 3D scale, 1 080
  headless): the full `Explosion` while it is 8 px or more, a reduced one (no light, the gas shell only, no debris) down to
  2 px, then a point flash in `FarFlashes` with no node and no particle. The flash starts as big as the fireball and as bright
  as the explosion's glow (2.4 / 1.7 / 1.0), so at the switch it delivers the reduced effect's light; it shrinks to its 1 px
  floor at twice the switch distance and then keeps the pixel and dims with the square of its real size (the inverse square of
  distance) until it delivers under a quarter of its peak, at four times the switch distance. Its length grows with the cube
  root of the blast's energy. At 1 080 lines and 70 degrees: a fighter (9.3 m) full to 1.1 km, reduced to 4.3 km, its flash
  reading to 17 km; a destroyer (307 m) 36, 142 and 570 km; a carrier (614 m) 71, 284 and 1 140 km; at 2 160 lines all twice
  as far. The first build switched at 250 and 800 bounding radii and sized the flash from the energy alone (3 m for a raider,
  48 m for a carrier), so the flash took over already under its own visibility bar. A tier death flashes where the row flew. A
  capital stand-in's death (`DestructionDirector.watch_capital`) is drawn the same way, takes the capital out of play and out
  of the tier, and emits `capital_destroyed`; the stand-ins' counts leave a dead capital and its weapons out. Every death's
  killing hit carries its blast's energy, radius and point (M12).
- **Mines on the rows.** A mine's trigger, touch (M7-T64) and blast read the sweep's rows (the near hulls, then the tier rows), so
  a tier ship sets a mine off and is hurt by it, in the core's order; `StandinDirector`'s GDScript walk of the hulls is gone (Q68).
- **The default.** `tier_radius_m` is 10 000 again. The far-ship tests read where a tier ship flies and whether it is in play
  (`TierDirector.flying_position`, `flying_velocity`, the pool's in-play list), not its parked node.
- **Console.** Provider `tier` gains `proxy_dots`, `proxy_hulls`, `proxy_us`, `flashes`, `cleared`; `kill target` destroys any
  selected target with a hull.
- **Tests.** `test_tier_proxies` (every tier row drawn and on the radar, one multimesh per capital mesh, the handover frame, the
  selection through promotion and demotion, candidates and broadcasts, the rock for a fighter and for a capital by its hull, a
  release or death not counted as a promotion, a mine's blast on a tier row, the bench counts without a dead capital),
  `test_explosion_lod_maths` (the levels from pixels, the switch moving with the lines, the flash visible at the switch with the
  reduced effect's light for a fighter, a destroyer and a carrier at 1 080 and 2 160 lines, the floor and the inverse square,
  the reach), `test_explosion_lod` (near, reduced, far, a tier death, a carrier at 14 km full, a cruiser past its switch as a
  flash, `kill` on a capital), `test_mine_kernel` (the
  core's order), `test_sim_core` (the guards on the new kernels).

### §17.16 Rocks and mines as static rows (T29)

```
src/world/static_rows.gd            StaticRows: the rows with no node (rocks by RID, mines), registered once, moved by their world's rebase
src/combat/hit_broad_phase.gd       + keep / kept_pairs: hulls that stay put kept in a grid of their own between calls
native/src/hit_sweep.rs             + ScsHitSweep.keep / kept_pairs, the same grid natively
native/src/contact_field.rs         + set_friendly_row; statics(..., faction, ...) hides other sides' mines (Q27)
```

- **What it ends.** T07 gave each rock a bare marker node with a `Damageable`, so the contact scan's members, the hit resolver's
  gather and the ram resolver's gather walked 1 000 rock hulls every tick (the ram resolver built a Dictionary for each), and the
  rocks were contacts that filled turrets' and fighters' lists. Measured on T29's base: about 8.5 ms a tick at `typical` 58 and
  10 ms at `battle` 100. Now no rock and no mine has a node, and no per-tick path walks them.
- **The store.** `StaticRows` (static, like `ContactScan`'s caches) keeps id, position, radius, faction, `BodyKind` and owning
  world per row, in registration order. `register` and `unregister` (or `unregister_many`, one pass) are the only ways in and
  out; `ContactScan.register_static` and its siblings now call them, so T09's API is unchanged. `version` changes with any row;
  `solid_version` only when a solid row (kind `STATIC`) does, so a mine coming and going never rebuilds the rocks' grids. A row
  belongs to the `WorldFrame` it was registered with: `WorldFrame.rebase` calls `ContactScan.shift_statics(shift, self)` (T09's
  line), which moves only that world's rows, once. Ids are unique and never instance ids: a rock's is its body's RID id, a mine's
  comes from `StaticRows.new_id` (`rid_allocate_id`, so no RID shares it either). `registrations` and `solid_builds` are the work
  counts the tests read.
- **Rocks.** `AsteroidField.build(rocks, space, world)` registers each rock (kind `STATIC`, neutral, its radius) as it makes the
  RID body, and `free_bodies` removes the rows with the bodies. The field keeps only its multimesh node; `on_rebased` still moves
  the RID bodies (a node rebase does not reach them), the rows move with the world.
- **Live rocks (M6-T21).** Only the rocks a rigid hull could reach soon are live Jolt bodies (`RockBodies`, shared by the
  stand-ins' field and `AsteroidBelt`): each tick, late (just before `sync_out`), the native `ScsRockStream` sweeps the core's
  rigid rows, seen in the owner's frame and moving against the rocks at the World's rest velocity, over a grid of the rocks
  that no rebase or drift changes. A rock within `0.25 s` of motion plus 20 m of a hull comes to life; one is demoted once no
  hull has been within that reach plus 10 % for 30 ticks (a hull destroyed against a rock leaves the rows before it leaves
  Jolt). A dormant rock keeps its body with layer and mask 0, never moved, so `on_rebased` and every drift place only the live
  ones; a rock that comes back is placed under its owner exactly as one that lived along. The bodies stay in Jolt rather than
  leaving its space so no body is made again: Jolt orders contacts by body id, so the battle's bits hold. The hit sweep, the
  rams and the scan read the rows, never the bodies, so nothing about a hit or a ram on a rock changes.
- **Mines.** `MineStandin` registers every mine in play (kind `MINE`, its layer's faction, the trigger's 50 m as its radius, the
  director's world) when the belts are laid; a mine that goes off is unregistered at once, and laid again 10 s later it is
  registered again with the same id at its place. Leaving the tree (`remove_mines`, the director's `clear`) unregisters the
  rest. Mines are not solid rows: rams pass them, and the row (as big as the trigger) is not what a bolt hits. A touch, a shot
  at the 3 m body (the hit resolver keeps the belts' mines in its rock grid, after the rocks, M7-T64) or a blast sets one off.
- **The scan.** Both paths append the static rows whole after the node rows (`append_array` of `StaticRows`' columns and of
  constant columns cached per `version`), so the GDScript reference does not walk them either; the registry gets
  `set_statics` only when `version` changes. Rows of kind `STATIC` and `MINE` stay out of every contact list (T09); turrets'
  retargeting and the fighters' nearest-k no longer see rocks at all.
- **Mines by faction (Q27).** `statics_for(own, at, faction, k)` keeps a rock for everyone and a mine only when its faction is
  friendly to the asking one (its own included, `Factions.relation` FRIENDLY): a side steers round its own and its friends'
  mines and never knows where an enemy's are until they go off (and then they are gone from the rows). The GDScript path builds
  a per-faction flag row once per scan; the native field gets the same flags per faction (`set_friendly_row`, built from the
  same relations, like T05's hostile rows) and filters inside `statics`, so the two give the same statics bit for bit
  (`test_contact_field`, four sides with one friendly pair).
- **Bolts on rocks.** `HitBroadPhase.keep(mids, reach)` holds hulls that do not move; `kept_pairs(bolt_mids, bolt_reach)` gives
  exactly what `pairs` would with those hulls, in the same `bolt * hulls + hull` order, from the same five-level grid built once
  (on each path when first asked after a `keep`). The hit resolver keeps `StaticRows.solid()` there and calls `keep` again only
  when that changes (a rock added, removed or rebased). Per bolt it takes the earliest of its node-hull hit and its rock hit
  (a node hull on a tie). A rock is a sphere of its radius swept by the bolt's hit radius (`SweepMath.segment_sphere`, which is
  what the old marker's capsule of zero length did); any bolt of another faction stops on it (the marker's `hit_by_anyone`),
  is spent, throws sparks and emits `hit_resolved` with the rock's row id as the target; nothing breaks. The impact flash that
  hung on the marker is gone (there is no node to hang it on). `hulls_last_tick` and `static_pairs_visited` are the work counts.
- **Ships into rocks.** The ram resolver keeps its own kept grid of the solid rows. Each tick every rigid hull asks it for the
  rocks within half its move plus its bounding radius plus `RamResolver.MARGIN_M` (`RamBroadPhase.MARGIN_M` until M4-T42); each candidate goes through the same swept
  test as a prop (any touch rams), with a hull per rock made on first contact and kept (a sphere of the rock's radius,
  invulnerable, `SOLID_MASS_KG`), so the outcome is the old marker's: the ship takes the whole closing speed, the rock nothing.
  Jolt's own bounce off the RID body is unchanged (its contacts never named a rock: the RID body has no object id).
- **Why nothing changes for fighters.** Furball, spread and transit have no rocks and no mines, so the rows are empty, the kept
  grids answer nothing and every contact list is what it was; the seeded outcomes matched the base with `perf_native` on and off (before M4-T37).
### §17.17 Splats against meshes: the render comparison (T27)

History (M4-T31): this subsection records the comparison that led to Q29. T31 removed the point-cloud side and the painted mesh
(`core/paint_mesh.py`, `PaintMeshes`, `PaintMeshLights`, the paint shaders, `settings.ship_render` and `ship_mesh_beyond_m`);
`scripts/render_compare.sh` stays as the scene measurer, without its render argument, and `RenderPiece` draws only the textured mesh.

```
tools/procgen/core/glb.py              a binary glTF writer (and a reader for tests): positions, normals, one UV set, a material a primitive
tools/procgen/core/paint_mesh.py       the painted mesh: a hull's parts as one glb, the paint codes in the UVs, the manifest's paint_mesh
tools/procgen/core/pieces.py           a big piece both ways: splat levels centred on their own centroids, and its painted mesh
tools/procgen/assets/b5_station.py     the Babylon 5 station stand-in (shape only): a turning drum and a stationary frame, 8 km
tools/procgen/assets/capital_hulls.py  the capital stand-ins' boxes as splats and painted meshes
assets/shaders/paint_mesh*.gdshader*   the paint shader: Style.shade_panels and GDGS's relight factor on the GPU
src/rendering/paint_meshes.gd          PaintMeshes: loads a painted mesh and puts one shared paint material on each surface
src/rendering/paint_mesh_lights.gd     PaintMeshLights (under Main): the light rig's 8 lights into every paint material, each frame
src/rendering/render_piece.gd          RenderPiece: a piece's splat levels (by projected spacing) or its painted mesh
src/perf/standins/station_standin.gd   StationStandin: the station's two pieces, the drum turning
src/perf/station_scene.gd              StationScene (under Main): the station, 10 capitals, 80 fighters, the planet; `station_scene near|far|off`
scripts/render_compare.sh              one scene one way, fullscreen, the 3D at 1 080 lines, measured like the fullscreen check
scripts/probe_draw_calls.gd            what one hull costs in Godot's draw calls, by kind
```

- **What it is for.** Q24: whether the big battles are cheaper drawn as Gaussian splats or as polygon meshes at the same shapes and
  detail, measured on the maintainer's GPU, so the maintainer can decide whether splats stay. The simulation does not depend on it.
- **The painted mesh.** The splats are sampled from the parts' meshes and painted by `Style.shade_panels`; the generators now also
  write those meshes (the hull parts the fallback OBJ holds, so the same triangles and bounds) as `<asset>_mesh.glb`, with each
  vertex's part phase and material as whole numbers in its UV (`u = px + 97 py`, `v = pz + 97 material`, the phase in 97ths of a
  panel as `_phase` already quantises it). Vertices are split per material; opaque faces are one primitive and see-through faces
  (canopy glass) a second, so a ship is one opaque surface. The manifest's `paint_mesh` holds the material table (linear albedo,
  paneled, transmittance) and the panel grid. Godot's scene importer builds the mesh's levels of detail; the mesh is drawn with
  the engine's LOD and no instancing of our own (see the cycle log for what the renderer does with many copies).
- **Paint and light like the splats.** `paint_mesh.gdshader` is unshaded and does the splats' sums itself: the panel lines and
  per-panel tint of `shade_panels` on the lattice projected along the normal's dominant axis (a different hash for the tint, the
  same ±jitter; lines faded to their mean once a panel is a few pixels across), then GDGS's relight factor over the same 8 lights
  (`PaintMeshLights` packs the rig's lights in GDGS's layout) with `relight_unlit_level`, `relight_ambient` and
  `relight_light_gain`, applied before the sRGB to linear step as GDGS applies it. Own lights (the cabin glow, the top lamp) are
  not on the mesh.
- **The switch.** `settings.ship_render`: `splat` (as before), `mesh` (every ship draws its painted mesh: a lean AI ship through its
  one hull node, which already drew the fallback mesh, so the node diet holds; the player's ship through its fallback node, the
  depth proxy hidden), or `hybrid` (splats near, the mesh past `settings.ship_mesh_beyond_m`, 400 m, back a tenth inside, decided
  by the `LodSwitcher` beside the far dot). Far dots stay on every path. The cockpit view keeps the OBJ it was built around. It
  applies live.
- **The pieces.** A capital stand-in draws its box (the bench's), or with `set_look` the `capital_hulls` box as splats (1/300 of
  the length apart, so about 60 000 a class, two coarser levels) or as its painted mesh (12 triangles). The station stand-in
  (`b5_station`, from `docs/design-references.md`'s proportions: drum 1/9 of the 8 km length across and 42 % of it long, reactor,
  truss spine, funnel with three pairs of vanes, the top bar with its cargo modules clear of the drum, the command sphere with its
  ring, arms and masts, the forked bow) is two pieces, each four splat levels (4, 8, 16, 32 m; 1.38 million splats at LOD0) and a
  painted mesh (10 000 triangles). A `RenderPiece` shows the coarsest level whose spacing projects to 2 px or less at its nearest
  point. The drum turns at 0.148 rad/s (1 g at its radius) each frame.
- **Levels for the lines drawn.** `LodSwitcherMath.render_height` is the window's height times its 3D scale; the `LodSwitcher` and
  `RenderPiece` pick levels from it, so a 4K window drawing the 3D at 1 080 lines (the fullscreen check) picks for 1 080 lines.
- **What was found** (the milestone's Cycle log, "T27 render comparison"): the painted meshes cost 2 to 3 times less GPU time than the
  splats wherever hulls are on screen, with the same draw calls and render CPU time; neither path binds the big battles today. A splat
  node adds no draw call (GDGS draws in its compositor effect); the depth proxy adds one per ship (its material is per node, so the
  renderer cannot instance it) at full triangles. Godot's Forward+ renderer instances identical painted meshes on its own.
- **Tests**: `test_paint_mesh.py` (the glb round trip, the codes, a vertex split per material, glass apart, the fighters' meshes hold
  their OBJ's triangles and their splats' box, deterministic), `test_render_pieces.py` (the station's two pieces, levels and
  centroids, 8 km and a ninth across, the drum on its axis and clear of everything stationary, the capital boxes), `test_paint_meshes`
  (the imported mesh, its materials from the manifest, the codes survive the import, the lights packed as GDGS packs them, a piece's
  level) and `test_render_path` (the switch live on an AI ship and the player's, hybrid with its hysteresis, dots on the mesh path,
  a capital's three looks, the station both ways with its drum turning).
### §17.18 The textured mesh pipeline (T30a)

History (M4-T31): T30a to T30d built this beside the M3 renderer, so the text below compares with it and names its switches
(`ship_render`, the painted and splat looks of the `sheet` command); T31 removed them. The textured mesh is the only path.

```
tools/procgen/core/geometry.py        Mesh carries a UV per face corner (metres) and a chart id; lathe and box write theirs as they tessellate
tools/procgen/core/uv_atlas.py        charts: the primitives' own, the rest unwrapped by normal regions; the shelf packer at one texel size
tools/procgen/core/raster.py          the atlas buffers: world position, normal, part, material, chart and sharp-edge distance per texel
tools/procgen/core/textures.py        the maps from the buffers: paint, markings (bands, a stroke font, decals, soot), wear, grooves, occlusion
tools/procgen/core/image.py           8-bit PNG writer and reader with zlib alone (no Pillow for the maps)
tools/procgen/core/textured_mesh.py   write_textured_mesh: the glb, the four maps with their .import sidecars, the manifest's mesh section
tools/procgen/core/manifest.py        validate_mesh_section: the contract's keys
tools/procgen/styles/__init__.py      Style.panel_lattice (what shade_panels paints, per point) and the wear, groove and hatch parameters
tools/procgen/assets/starfury_aurora.py  markings_for: the pods' bands and squadron numbers, the flanks' letters, the soot
src/rendering/mesh_assets.gd          MeshAssets: a hull's textured mesh with a StandardMaterial3D per surface (or T27's painted mesh)
src/rendering/paint_meshes.gd         PaintMeshes: the old name, a subclass of MeshAssets until T31
src/rendering/look_scene.gd           LookScene: the `sheet` command that parks one ship for the look sheets
src/environment/space_environment.gd  settings.ambient_level: the environment's ambient light, live
scripts/look_sheet.sh, look_sheet.gd  the look sheet: every shot and the composed sheet, on the real renderer
```

- **What it is for.** Q29: the renderer moves from Gaussian splats to procedurally textured meshes, and this is the pipeline every hull
  goes through from here (T30b converts the other assets, T31 removes the splats). It is also the contract M5's civilian ships are built
  against: the milestone's plan subsection "The contract M5 builds against" lists the files; this section says how they are made.
- **Charts and the atlas.** A `Mesh` now carries a UV per face corner in metres and a chart id per face; `lathe` writes the arc around
  the axis (at each ring's own radius) against the arc along the profile, one chart with its seam at the first vertex, and `tapered_box`
  (so `box`) one planar chart per side. Both ride through `transformed`, `mirrored` (the corner order flips with the winding) and
  `concatenate` (chart ids are offset, so a mirrored part gets charts of its own). Every other face (the hand-built lofts of the fuselage,
  struts and claws) is unwrapped by `uv_atlas.auto_charts`: regions grown over shared edges while a face stays within 40 degrees of the
  region's seed, each projected onto its mean plane. The packer sorts the charts by height onto shelves at the asked texel size with a
  two-texel gutter and grows the texel by 4 % a round until everything fits; the Starfury's 2 048 px atlas lands at 1.8 cm a texel
  (578 m² of hull, 1 705 charts, 76 % filled).
- **The buffers.** `raster.rasterize` draws every triangle in texture space with 0.6 texel of conservative padding (a sliver still marks
  the texels it touches; a triangle smaller than a texel marks the one under its centroid) and interpolates the world position and the
  part's smooth vertex normal, keeping the part, material and chart ids and the distance to the nearest sharp edge (creases over 35
  degrees and open rims, found by vertex position). `dilate` copies the buffers two texels into the gutters so filtering and the mipmaps
  read paint. Every map is then a function of these buffers, so the paint never depends on how a chart was unwrapped.
- **The maps.** Colour: `Style.shade_panels`'s own lattice per part (`panel_lattice`, the same cells, lines and tint the splats and the
  painted mesh had, with the part's phase), an inset hatch in some cells, the markings in world space (a band round an axis, text from a
  4 by 6 stroke font stencilled on the side facing a direction, flat decals, soot round a nozzle's mouth) and seeded wear (chips of bare
  metal along the sharp edges, streaks trailing aft from the panel lines, low-frequency grime; a style's `crease_band_m` adds a darker,
  rougher band of that width along every sharp edge and every join between two parts, from its own `band_distance` buffer, the
  Omega's, Q106), written sRGB. Normal: a height field of
  panel grooves and hatch bevels differentiated in texture space and scaled by the metres each texel spans (from the position buffer), in
  the texel's tangent frame with Godot's +Y up; a flat panel centre is (0.5, 0.5, 1). ORM: occlusion from a disk-to-point sum over
  surface samples of the whole hull (12 cm apart, within 0.7 m, every fourth texel and spread between), roughness from the material (rougher
  on the lines, smoother where chipped), metal from the material (bare where chipped). Emissive: the materials' glow colours (the nozzle
  throats, the canopy glass) scaled to the surface's strongest glow, which the manifest carries as `emissive_strength`, black elsewhere,
  written sRGB because Godot's standard material reads the emission texture as colour.
- **The files.** `<asset>.glb` holds the opaque hull as primitive 0 and the glass as primitive 1 (a glb vertex per mesh vertex and UV,
  the parts' smooth normals, no tangents: the importer makes them with `ensure_tangents`), beside `<asset>_albedo.png`, `_normal.png`,
  `_orm.png`, `_emissive.png`, each with a `.import` sidecar the generator writes (VRAM compressed, mipmaps, the normal map flagged, the
  albedo and emissive packed for colour and the data maps for data, 3D detection off), so a fresh import never lands at the lossless
  default. The manifest's `mesh` section (validated by `validate_mesh_section`) names them. The painted mesh (`_mesh.glb`, `paint_mesh`)
  is still written beside them until T31.
- **Godot.** `MeshAssets.for_asset` gives the textured mesh when the manifest has `mesh` (one `StandardMaterial3D` per surface: the
  albedo, the normal map, the ORM map's three channels, the emission map at the surface's strength, glass alpha-blended and two-sided at
  one minus the transmittance), else T27's painted mesh, cached per file so every copy of a hull shares its materials and the renderer
  instances them (20 textured Starfuries are one draw call per surface per pass; the probe's "painted meshes" phase with `asset=`). The
  hulls are lit by the Forward+ renderer: the rig's lights and `settings.ambient_level` (0.3 of white) on the environment, live. `Ship`
  drew whatever `PaintMeshes.for_asset` returned when `ship_render` was `mesh`; since T31 its `Hull` node always draws
  `MeshAssets.for_asset`.
- **The look sheet.** `sheet <asset> <m> [lit|dark|off] [livery] [view]` (until T31 it also took a look: `splat`, `painted` or `textured`) parks one idle pooled ship ahead of the chase camera
  three-quarters on, hides the player's hull and turns the key star to light the ship from over the camera's shoulder or from behind it;
  `scripts/look_sheet.sh` photographs every look at 8, 30, 150 and 600 m, lit and dark, and the cockpit view, fullscreen with the 3D at
  1 080 lines, and composes `/tmp/m4_t30_<asset>_sheet.png` with each tile's GPU time.
- **Tests**: `test_image.py` (round trips, byte-identical, the filters), `test_uv_atlas.py` (the lathe's and the box's charts, mirrored
  charts, the unwrapper, packing without overlap, texel density within 20 %, the texel growing to fit), `test_textures.py` (the sharp
  edges, the buffers, a sub-texel triangle, the maps' size and depth, the flat normal, the emissive mask, the albedo within the jitter,
  the ORM channels, determinism per seed, the font, a band and a stencil), `test_textured_mesh.py` (the contract's files and section,
  identical bytes per seed, the Starfury's mesh against its painted mesh and OBJ, the maps, the sidecars, the build time printed),
  `test_mesh_assets` (the imported surfaces and materials, the import flags, the painted path for the raider), `test_textured_hull` (the
  player's and a lean ship's hull node, the far dot, `ambient_level` live, the `sheet` command).


#### T30b: the Starfury refined and wing liveries (Q34 to Q37)

```
tools/procgen/core/livery.py          the livery table (Alpha, Beta, Delta, Zeta, the FNV-1a fallback, plain), stripe patterns and number
                                      fields as data, the digit distance-field atlas, the manifest's mesh.livery section
tools/procgen/core/textures.py        Plating per part (rows of varied height, panels of varied length, staggered seams, rivet rows),
                                      weathering from Style.extra, the normal map at twice the atlas, the fine-mesh normal transfer
tools/procgen/core/textured_mesh.py   4-texel gutters, zones in COLOR_0, the paint mask in the albedo's alpha, map_px, fine_mesh
tools/procgen/assets/starfury_aurora.py  render_triangles (a coarse rebuild of the round parts), textured_parts
assets/shaders/hull_livery.gdshader   the textured hull plus the wing's stripes and the ship's number from instance uniforms
assets/shaders/hull_glass.gdshader    the canopy glass: dark, see-through, the cabin's red glow at settings.cabin_glow_level
src/rendering/livery.gd               Livery: a ship's livery from the table (the player is Alpha 01), applied to a hull node
src/rendering/mesh_assets.gd          the livery and glass ShaderMaterials, the table as uniform arrays, the glow setting live
src/ship/ship.gd, src/game/ship_pool.gd  Ship.set_livery; ShipPool.acquire paints a Starfury from its callsign (ALPHA 2: Alpha 02)
src/rendering/look_scene.gd           the `livery` command and provider; the `sheet` command's livery argument
```

- **Why a shader layer.** Every Starfury must stay one material so copies instance (Q35); a texture set per wing would also blow the
  40 MB VRAM bar at 4 096 px. The maps stay livery-free. The glb carries each vertex's zone (fuselage, fittings, upper and lower struts,
  pods, claws, gun mount) in `COLOR_0`'s red, the albedo's alpha marks where paint may go (the hull paint materials, less worn edges and
  markings), and `hull_livery.gdshader` paints a pattern: a short list of stripes, each a band where a linear coordinate of the object-space
  position (`|x|` for a mirror-symmetric one) falls in a range, on some zones, on faces turned one way (the face normal from the position's
  derivatives). The two digits come from a 960 by 128 distance-field atlas of the stroke font, drawn inside number fields (a plane on
  some zones; the centre's y on the point's side, so one field serves an upper and a lower part). The paint is darkened as the base map
  is darker than the hull paint, so panel lines, grime and streaks show through it. The pattern table and the fields are material
  uniforms (from the manifest); a ship sets six instance uniforms: two colours, the number's colour, the pattern's index, the number
  fields' bits and the number. 20 Starfuries of four wings draw in the same 3 extra calls as 20 of one wing.
- **The table.** Alpha: yellow-green and dark blue-grey bands across all four struts; Beta: a blue band round each pod's front and a
  blue nose; Delta: a dark green arrowhead over the back and the upper struts, edged in sand; Zeta: thin red pinstripes and a magenta
  chevron; any other wing a stable pick (FNV-1a of the lower-case name, which `Livery.fnv1a` repeats) of six palette pairs (none red,
  magenta or maroon) and a pattern family no named wing uses (a diagonal sash, solid strut tips, two-tone struts; Q41); no wing the
  plain field grey with no number (enemies, unnamed ships). The base hull carries no colour of its own: T30a's hazard stripes are gone
  (Q41), so any colour is the livery's. Every wing numbers the dorsal deck large and the upper
  left wing small (Q37). The number is the callsign's: the slot in its wing from 1, two digits. A Starfury is painted when the pool
  hands it out (from its callsign) and again when it takes a place in a wing (`WingDirector`: the leader 01, slot n as n + 1), so a
  scenario wing's unnamed members fly their wing's livery. Hulls without a livery table (raiders) get no livery values.
- **The seam for a paint scheme.** A livery is data a ship is handed (`Ship.set_livery`); the player's is `Livery.player` (Alpha 01)
  until a setting or a front-end pick hands it another.
- **Plating and weathering (Q34, Q37).** The uniform world grid is gone from the textured mesh: each part gets a `Plating` from its name
  (mirror images share it) with rows along its longest side; rows vary in height, panels in length, and each row's seams are staggered.
  The grid is still projected along the axis nearest the normal, but measured on the surface with the chart's mean slope, so a slope keeps
  its panel size and a curved chart stays smooth. Rivet rows run beside every seam. Weathering comes from `Style.extra`: streaks trailing
  aft from the seams, smudges stretched fore and aft, speckle, worn edges that show dark primer (`bare_metal` 0: no metal), matte paint.
  The Earthforce hull is a medium weathered blue-grey (sRGB about 90, 97, 111, Q41) so it renders a medium grey under the key star.
- **The shader's derivatives.** Only per-instance values (the pattern, the fields, the number) choose the paths in
  `hull_livery.gdshader`; the zone, the facing and the paint mask are multiplied in, and the digits are sampled with explicit
  gradients, so no derivative or mip choice is taken inside a per-pixel branch.
- **The maps.** The normal map is baked at twice the atlas (4 096 px for the Starfury: the grooves, hatches and rivets at 1 cm a texel),
  from positions interpolated inside each chart; the albedo (RGBA, the paint mask), ORM and emissive stay at 2 048. Gutters are four
  texels of the 2 048 maps. The Starfury's textures take 32.0 MB of VRAM (bar 40 MB): albedo 5.6, normal 22.4, ORM 2.8, emissive 2.8,
  digits 0.02.
- **render_triangles.** The option rebuilds the Starfury's round parts with fewer segments (a binary search on a segment scale) and
  bakes the fine hull's smooth normals into the coarse mesh's normal map (inverse-distance weights of the fine vertices within 12 cm,
  same side of a plate), in the texel's tangent frame. The strut plates and fittings have no segments, so the Starfury floors at about
  18 000 triangles; T30d decides whether the coarse build becomes the default.
- **The cabin (Q36, Q37).** The canopy glass is dark and neutral; its emissive is a dark red cabin glow whose energy is the manifest's at
  `settings.cabin_glow_level` 0.3 and scales with it, fading out by `settings.cabin_glow_view_m`. The cockpit interior's surfaces are grey,
  lit by `MeshMaterials.COCKPIT_GLOW`'s subtle red and the red cabin lamp (`cockpit_light_energy` 1.0).
- **Tests**: `test_livery.py`, `test_textures.py` (plating, rivets, a tilted plate, the groove's handedness decoded with +Y up,
  weathering), `test_uv_atlas.py` (the 4-texel gutter), `test_textured_mesh.py` (zones, the paint mask, the digit atlas, the livery
  section's validation, the real Starfury atlas without overlaps and with even texel density, render_triangles), `test_cockpit.py`
  (Q36); GUT `test_livery`, `test_livery_hull` (Alpha 02 from a callsign, the player Alpha 01, plain without a wing, four wings on one
  material, the command and provider, the glass glow live, the grey cockpit lit red), `test_mesh_assets`.
#### T30d: every other hull textured, the mesh path the default

```
tools/procgen/assets/raider_fighter.py  the raider's textured mesh: its own darker paint, soot, the two engine glows, render_triangles
tools/procgen/assets/nav_buoy.py      the buoy's textured mesh and the beacon's lens (an amber glass collar under the beacon)
tools/procgen/assets/capital_hulls.py the capital boxes textured: plating sized to the hull, window rows on both flanks
tools/procgen/assets/b5_station.py    the station's drum and frame textured: bands, cargo modules, the command sphere's window rings
tools/procgen/core/textures.py        window markings (rows on a face, rings round an axis) that glow; wear_scale for big hulls
tools/procgen/core/textured_mesh.py   chunk cuts (a chunk's faces on the parent's atlas), the normal map's scale
tools/procgen/core/chunks.py          ChunkCut and the chunks' mesh entry; core/pieces.py the pieces' textured meshes
tools/procgen/build.py, __main__.py   one checked build, importable, so build --jobs N runs assets in worker processes
src/rendering/mesh_assets.gd          chunk_mesh: a chunk's glb drawn with its parent's materials
src/rendering/render_piece.gd         a piece's textured mesh, and pieces built without splat levels
src/props/nav_buoy.gd, src/combat/debris_chunk.gd   the textured body on the mesh path, the splats on the splat path
src/rendering/far_dots.gd             the dot's paint from the manifest's mean_albedo
src/rendering/look_scene.gd           the sheet parks the props too: the buoy, a ship's chunks, the capitals, the station
```

- **The mesh path is the default.** `settings.ship_render` defaults to `mesh`; `splat` and `hybrid` stay for comparison until T31. Every
  hull the game draws has a textured mesh: the Starfury and its liveries (T30a, T30b), the raider, the nav buoy, both ships' break-up
  chunks, the capital stand-ins' boxes and the station's two pieces.
- **Chunks share their parent's maps.** A chunk's glb is the parent's faces of the chunk's parts, cut after the atlas is packed, so its
  UVs are a subset of the parent's and its surfaces carry the parent's surface names; `MeshAssets.chunk_mesh` gives them the parent's
  materials, so chunks and hulls instance together. Each chunk is moved by its offset (for the Starfury, the LOD1 frame's chunk centroid
  plus the shift between LOD1's centring and LOD0's) so it sits where its OBJ sits. `hardpoints.json` `chunks[]` gain `mesh`. A Starfury's
  chunks wear the dying ship's livery (`DebrisPool.stage_wreck` and `burst` take it); raiders' chunks take none.
- **Big hulls.** The fighters' fine detail (rivet pitch, noise scales, edge softness) is sized for a texel of about a centimetre; a capital
  or the station is texelled at tens of centimetres to two metres, where that detail turns to speckle. `Style.extra["wear_scale"]` scales
  it, `extra["rivets"]` 0 drops the rivets, and the styles scale the grooves, hatches and edge wear themselves. Pieces bake the normal map
  at the atlas's size and without occlusion. Window rows are markings (`Marking.windows`, `Marking.window_rings`): dark glass in the
  albedo, a lit share of them in the emissive map at their own strength, which the surface's `emissive_strength` covers.
- **Paint for PBR.** The raider's splat hull (sRGB #A89F96) was chosen bright so the splats read; lit by the renderer it reads near
  white, so its maps take a darker worn grey-brown of their own (`styles/raider.py` `TEXTURED_ALBEDO`), and the station's and capitals'
  tones were darkened into the Starfury's range. The two engine glows are the main nozzles' throats; the nose intakes, which share the
  throat material on the splats, get a dark one of their own.
- **The stand-ins.** `CapitalStandin.set_look` takes the box or the textured hull, and `StationStandin` draws its pieces textured; both
  build their pieces without splat levels, so no splat node is made for them. The station scene's fighters still follow
  `settings.ship_render`.
- **Far dots.** A dot's colour is the asset's manifest `mesh.mean_albedo` (linear) lit as a hull's lit side, read once per asset; the
  splats' mean paint only for an asset without a textured mesh.
- **Levels of detail (Q45).** The fine Starfury stays the render mesh and `mesh.lods` stays empty: the coarse build (17 892 triangles,
  its floor) cut the triangles drawn at the 500 battle by 15 % and not the GPU time, and showed facets at 8 m; the importer's levels hold
  the battle at about 2 ms (the milestone's Cycle log, M4-T30d).
- **Building.** `build all` with every textured hull takes about 110 s one asset at a time; `scripts/gen_assets.sh` builds several at once
  (`--jobs`: `PROCGEN_JOBS`, else `nproc` capped at four; about 63 s with four on a 20-thread machine). The bytes are the same either
  way (tested). When a worker dies (an out-of-memory kill, say), the assets it left unfinished are built again in workers of their own,
  so only the one that kills its worker is reported failed, and the exit is nonzero.
- **Tests**: `test_textured_hulls.py` (window rows and rings, the normal map's scale, wear_scale, a chunk on its parent's atlas, the raider,
  the buoy, the station and the capitals, the Starfury's chunk meshes), GUT `test_textured_hulls` (the default, the buoy, a raider chunk,
  a capital and the station drawn textured with no splat node shown, the far dot's colour), `test_render_path` (the capital and station
  looks), `test_debris_pool` (a chunk on the mesh path).

### §17.19 The sky without splats (T30c)

History (M4-T31): T31 removed the sky's point-cloud file, `environment_fallback.tres` and the `fallback` command; the star file and
the panorama are written byte for byte as before.

```
tools/procgen/core/panorama.py        equirectangular helpers: pixel directions, Gaussians composited on the sphere, sRGB, the PNG and its .import
tools/procgen/assets/sky_default.py   the star file (sky_default_stars.f32) and the nebula panorama; the PLY stays until T31
src/environment/star_point_math.gd    StarPointMath: a star's footprint and dimming, the running lights' rule with the radius an angle
src/environment/star_field.gd         StarField: one MultiMeshInstance3D, one instance per star, under SpaceEnvironment
src/environment/sky_manifest.gd       SkyManifest: the star file's name, count, layout, disc radius and floor, and the panorama's name
src/environment/sky_follower.gd       SkyFollower: keeps the star field on the camera (no centroid offset any more)
src/environment/space_environment.gd  the panorama on the environment's sky; the `sky` command and provider
assets/shaders/star_point.gdshader    a star as a camera-facing point with a 1 px floor
```

- **What it is for.** Q29: the sky was the last splat node in the scene (12 000 star splats and 4 000 nebula splats). The stars are now
  points, crisp at any resolution, and the nebula is a picture on the environment's sky, so the sky costs one draw call plus the sky pass.
- **The star file.** `sky_default_stars.f32` holds one record of seven little-endian float32 per star: the unit direction in the Godot
  frame, the colour tint (largest channel 1) and the brightness. The manifest's `star_field` names the file, the count, the layout, the
  disc's angular radius (`radius_mrad`, 0.5) and the floor (`floor_px`, 1). The stars are the splat sky's own, drawn from the same seed.
  GDGS decodes a splat's colour from sRGB before it composites (`gaussian_composite.glsl`), so the tint and the brightness come from
  the decoded colour `c = srgb_to_linear(rgb)`: the tint is `c / max(c)` and the brightness is chosen so a point delivers the light its
  splat did at the reference height (1 080 lines at 70 degrees, GDGS's 0.3 px² dilation included):
  `L * pi/3 * rho^2 = max(c) * 2 pi (sigma^2 + 0.3 / f^2)`. Measured on the GPU (a bare scene, linear tone map, 2 621 stars in view)
  the points deliver 0.85 of the splats' light; the rest is GDGS's halo beyond the model.
- **Drawing a star.** Each instance's basis Z is its star's direction and its origin is the node's, so the shader reads only rotations
  (`mat3(MODELVIEW_MATRIX) * Z`): the camera turns inside a fixed sky and no camera offset can shift a star. (`NODE_POSITION_WORLD` and
  `MODEL_MATRIX` include the instance transform in a multimesh, so a position-based direction comes out zero.) The point is placed just
  in front of the far plane (reversed depth 1e-9), unshaded and additive, depth-tested so a hull hides it, writing no depth so the lens
  flare (open where the depth is still 0) and the motion blur still read the pixel as sky. Its footprint is the disc's, never under the
  floor; under the floor it is dimmed by (disc / floor)^2, so its light is the same at every render height (`StarPointMath`, the running
  lights' rule of Q26). It is drawn as a soft round point, a Gaussian 0.7 of its footprint wide cut at three widths (2.1 px for a
  floor-sized star), so its summed light holds within 2 % and its brightest pixel varies under 2x as it crosses pixel centres and
  corners (a 2 by 2 px square's varied 4x, and shimmered). The nebula dims the stars behind it (Q42): the vertex shader samples the
  panorama's alpha in the star's direction (`StarPointMath.panorama_uv`, mip 3) and multiplies the star's light by one minus it. The node carries a `custom_aabb` round the camera so it is never culled, and its material draws first among the
  transparent surfaces.
- **The panorama.** The nebula's Gaussians are composited far to near at half size (2 048 by 1 024, each projected to its angular
  covariance on the tangent plane) and enlarged to 4 096 by 2 048, in Godot's `PanoramaSkyMaterial` convention (the centre looks
  toward +Z, +u turns toward -X; checked on a GPU by rolling the image half a turn). Its RGB is the gas as GDGS showed it: the raw
  colours composited, then decoded from sRGB per texel (`decode(C / a) * a`), with no gain and no tone curve. Its alpha is the gas's
  opacity over the stars: 0.8 (`NEBULA_STAR_OPACITY`) times the gas's brightness over its 99.9th percentile, so the densest-looking gas
  passes a fifth of a star's light and only the brighter stars shine through. Both are dithered by one level (seeded, empty sky left
  black) so the dark gradients do not band. The stars are not painted into it. It is written by `core/image.py` (no Pillow) with a
  `.import` sidecar: VRAM compressed as BPTC with mipmaps, 11.2 MB.
- **Godot.** `SpaceEnvironment` reads the manifest, loads the star file into `StarField` and puts the panorama on the default environment
  (`background_mode` sky, a `PanoramaSkyMaterial`, radiance 32 px). Reflections from the sky are off, so the hulls keep the look they were
  approved with on the black sky; the ambient is still `settings.ambient_level`. Without the generated asset it warns and the sky stays
  black with no stars. `use_fallback_sky` keeps its group and flag for `SplatStatus`, but the sky is the same either way; T31 removes it
  with `environment_fallback.tres`. `sky <stars|nebula> [on|off]` hides a part for measures (a hidden nebula dims no stars; with no panorama, `sky nebula` answers
  "missing"); the `sky` provider says what is loaded.
- **Tests**: `test_panorama.py` (directions, compositing, the seam, resize, the dither, the PNG and sidecar), `test_sky_default.py` (the
  star file's layout and records, the same stars as the splats, each star's decoded colour and light against an independent decode,
  blue and orange stars kept, a lone gas splat shown as GDGS shows it, the panorama's size, its alpha rising with the gas, its light
  centred within 10 degrees of the splat sky's centroid, no star pixels in it, no Pillow), `test_star_point_math` (the floor, the dimming,
  equal light at 1 080 and 2 160 lines, the soft point's light and flicker across pixel offsets, the panorama mapping, parity with
  `RunningLightDimming` and the shader's constants), `test_sky_manifest`, `test_environment` (one instance per star, the material, the
  nebula's occlusion wired and switched, no splat node, the panorama, no generated asset, the follower, the command), `test_post_effects`
  (the flare's open-sky rule against the star shader's depth modes). That a hull hides a star, and that the flare and blur see open sky
  through the stars, is (H): no pixel test runs headless.

### §17.20 Removing Gaussian splats (T31)

History (M4-T31, Q29, Q30): the last splat code went. Every hull, chunk, buoy, capital and the station is the textured mesh of
§7 and §9, and the sky is §17.19's.

```
removed  addons/gdgs_scs/ (the fork, its LICENSE and PATCHES.md; the plugin line and the [gdgs] section of project.godot)
         src/rendering/{splat_budget_math,splat_lighting_loader,splat_pose_sync,paint_mesh_lights,paint_meshes}.gd
         src/ship/{splat_lod,hull_depth_proxy}.gd, assets/shaders/{hull_depth_proxy,paint_mesh,paint_mesh_glass}.gdshader*
         assets/environment/environment_fallback.tres, scripts/sync_gdgs_fork.sh, the F4 action debug_toggle_fallback_mesh
         tools/procgen/core/{ply,lighting,frames,paint_mesh}.py; the splat halves of sampling.py, chunks.py and pieces.py
renamed  splat_status.gd -> render_status.gd (RenderStatus); splat_light_rig.gd -> light_rig.gd (LightRig)
added    tools/procgen/core/rotations.py (the sky's quaternions); MeshAssets.read_manifest
```

- **One hull node.** `ship.tscn` has one `Hull` `MeshInstance3D`: the asset's shared textured mesh, or, while the cockpit interior is
  shown, the hull's OBJ with its canopy glass and window frames cleared (the cockpit view the maintainer approved). `NavBuoy` has one
  `Body`, a `DebrisChunk` one mesh node. A lean AI ship has 11 nodes of its own besides its guns (was 16).
- **`LodSwitcher`** keeps only the far dot; `LodSwitcherMath` keeps `far_dot`. `RenderPiece` draws its piece's textured mesh.
- **Console.** `lod`, `fallback` and `relight` and the `lod` provider are gone. `render` is `RenderStatus`: `renderer`
  (`forward_plus`, or `headless`), `fps`, `frame_ms`, `draw_calls`, `triangles`, `vram_mb`, `far_dots`, `gpu`, `gpu_ms`. The `sheet`
  command lost its look argument.
- **Settings removed:** `splat_lod_bias`, `splat_relight`, `relight_ambient`, `relight_unlit_level`, `relight_light_gain`,
  `splat_hero`, `splat_budget`, `own_lights`, `top_lamp_energy` (the top lamp's glow is the lens's emissive texels now),
  `hull_splat_sync`, `hull_depth_proxy`, `ship_render`, `ship_mesh_beyond_m`. A saved settings file that still names one is read
  as before; the key is ignored.
- **Generators.** The manifest lost `lods`, `hero`, `paint_mesh`, `sampling` and `counts`; `files.fallback_mesh` is `files.obj`;
  `kind` defaults to `asset`; the top-level box bounds the hull mesh. Surface samples stay: they centre each hull, keep the markers
  clear of it, place the chunks (now on the full-detail samples, millimetres from where M3's coarser level put them) and feed the
  occlusion and normal bakes. The sample streams are named `surface` (by sampling noise the hull centroids move 1.5 to 4 mm and
  the chunk centres up to 27 mm, each a pure translation).
  `--spacing` left the CLI (`--option spacing=...` still works). The sky's star file and panorama are byte-identical to T30c's.
- **What stays history:** the milestone files, the Cycle log, the handoff docs, `docs/research-notes.md` under its "Gaussian splats
  (historical)" heading, and the History lines of §17.10, §17.17 to §17.20 here.

### §17.21 The frame's per-ship work in one pass per subsystem (T36)

As built (M4-T36, Q56, refactor findings 2, 3, 7, 9, 12 and 13). The frame's own work (`_process` and the canvas, the engine's
`TIME_PROCESS`) grew with the ship count while the tick's budget never looked at it: at `battle` 500 its worst second was 25.7 ms
(in-callback timers: the HUD 11 ms, the LOD switchers 0.84, the far dots 0.80, the plumes 0.70, the engine sounds 0.64, the muzzle
flashes 0.45, the hit flashes 0.15). Each subsystem is now one pass over its ships a frame:

- **`FramePasses`** (`src/rendering/frame_passes.gd`): one node for the game, the autoload `FramePassesNode`, run before the
  default priority, so tests and scenes without `Main` animate from their first frame and the light rig still picks from this
  frame's levels. It walks four lists: the plumes of ships in play and shown (`ThrusterVisuals.frame_update`; an instanced ship leaves the list while
  hidden, and once every level is within `SETTLE_LEVEL` of its target the levels are set to the targets and the plumes are left
  alone until the flight output changes), the muzzle flashes that are showing (`trigger` adds one, it leaves when idle), the hit
  flashes that are showing, and every `LodSwitcher` with the camera and the view's scale read once (`decide`). A node takes part
  only while `can_process()`, as its own `_process` did. No node of a lean ship processes each frame (`test_frame_passes`).
  Console provider `frame` (`plumes_us`, `flashes_us`, `impacts_us`, `lod_us` and the lists' sizes).
- **Hit flashes** (`ImpactFlash`): one `MeshInstance3D` per hit, the flash quad (the 6 to 10 mesh sparks are gone; the `FxPool` hit
  burst is the spark effect). When over it leaves the ship for a pool kept under `FramePasses` (up to 256), from which
  `ImpactFlash.create` hands it out again, so a hit builds no node once the pool has filled.
- **Far dots** (`FarDots`): a ship's paint and hull radius are read when it turns into a dot and the identity rotations once per
  slot; a frame writes each dot's place, paint and size; `add` and `remove` queue one refresh at the frame's end, so ships turning
  together cost one and a ship that turns is drawn as a dot the same frame.
- **Engine sounds** stay as they were (two players on every watched ship, `_update_engines` walking them all, 0.64 ms a frame at
  500): refactor finding 7 is M5-T19's engine voices (`EngineVoices`, a cap with the player's ship first and the nearest next),
  taken at M5's rebase onto M4; T37 checks the per-ship audio node count after it.
- **The HUD radar**: `Main` gathers the radar's contacts straight from the targetables (`RadarContacts`, the same set as
  `TargetingController.candidates()`, without a `TargetInfo` each or the range sort), `RadarModel.plot` places them on the sphere
  into packed arrays (`RadarPlot`) ordered by a native int64 sort key (bit for bit the old GDScript `RadarModel.dots`, removed in M6-T18, but for two
  ranges equal to a millimetre), and `HudPainter` draws every stalk in one `draw_multiline_colors` and every plain dot in one canvas multimesh (the
  cockpit octagon's dark backings in another); rim and selected dots are drawn one by one. `HudFrame.radar_dots` is built from
  the plot when read. The player's candidate list is built only when something cycles it (M4-T34's refresh on read).
- **The debug overlay** text is rebuilt every `Main.OVERLAY_INTERVAL_S` (0.1 s) while it shows.
- **`RenderScale` is gone**: the splat sorter's tile cap rendered a 6K window's 3D at 0.86; the 3D is now at the window's full
  resolution (a manual scale stays T26's).
- **Motion blur** (checked, unchanged): hulls write depth (`depth_draw_opaque`) and blur by the velocity buffer; the sky, the star
  points and the additive markers write none (`depth_draw_never`) and blur by the camera's turn. Nothing depended on the removed
  hull depth proxy; `motion_blur.glsl`'s header comment no longer names it (fix round 1, so T37's doc-drift item is done).

The worst second's process work at `battle` 500 fell from 25.7 to about 10.5 ms, at 300 from 20.2 to 11.3 ms (the M4 Cycle log, M4-T36).

### §17.22 Anti-aliasing and motion vectors (T38)

T38 adds the anti-aliasing setting and the motion vectors TAA needs (§7.6). For the performance side: SMAA is the default as a
look call the costs allow; with the 3D at the 6K window's own size it costs 0.37 ms of GPU over `off` at `battle` 300 (3.20 against
2.83 ms, frozen-scene turns) and about 160 MB, while TAA costs 2.7 ms and MSAA 4x 0.9 ms and 1.1 GB (the full tables, scaled and
native, are in the M4 Cycle log). Under TAA the bolt slot check walks every bolt slot once a frame in
GDScript (measured 0.8 ms a frame at `battle` 500's 2 300 bolts, against 0.09 ms for the bolt pass without it); T37 or a later
native task can move it into the core's `bolt_transforms`, which knows when a slot changes hands. Under TAA the frame also costs
about 1 ms more CPU elsewhere (Godot's own motion-vector bookkeeping). FSR 2.2 (T40) reuses the same motion vectors.

### §17.23 Upscaling (T40)

T40 adds the upscaler and preset settings (§7.7). For the performance side: on this GPU upscaling buys little because the GPU is
not what binds. The frame is CPU-bound at `battle` 300 and 500 at the 6K window's native size (GPU 4.7 ms against a 9.8 and 24 ms
frame), and only `typical` (a 4 ms frame) is close to GPU-bound. FSR 2.2 costs more than native at every preset (its pass at 6K is
about 4 ms of GPU and its motion vectors add 2 to 3 ms to the frame), so it is offered for its anti-aliasing and for heavier future
scenes, not as a saving. FSR 1.0 and bilinear save 1.4 to 3.8 ms of GPU at 6K. The default stays native; a weaker GPU or a heavier
scene would change that, and the setting is ready for it.

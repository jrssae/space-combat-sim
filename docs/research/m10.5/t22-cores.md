# M10.5-T22: the idle cores (oscar)

2026-12-06, **oscar** (Xeon E5-1680 v2, 8C/16T; 2 x R9 280X). Every number is oscar's; thesius numbers are `(H)`. The code
under test is `f6dd146b` (branch `m10`), stock Godot 4.7.2 editor binary, the stock native library unless a row says "proto"
(the T22 prototype, `t22-sweep.patch`). The patches apply cleanly to m10.5 `8ad66f8d`.

How it was measured:
- Headless: `bench battle 200|500 10 seed=1`, giving ticks/s, tick median and p99, and the stage means.
- Windowed: 960x540, x11, no vsync, battle 500 and the capital scene. Frame times come from the wall clock (`t22_probe.gd`).
- Each configuration ran twice, with load under 2 and an exclusive `write --gpu` lock, and the table shows the mean.

The scripts are in `experiments/t22/`.

**Correction to T01 and T19's windowed battle-500 numbers.** Their probe timed frames from `_process`'s `delta`. Godot clamps
`delta` to the catch-up cap (3 ticks = 50 ms), so a saturated battle reads exactly 50.00 ms a frame, or 20 fps. Measured on
the wall clock, battle 500 on oscar actually runs at **12.4 fps** (frame median 79 ms) and **37 ticks/s**. The capital scene,
whose frames stay under 50 ms, is barely affected.

## Existing tools

| Tool | What it is | Used? |
|---|---|---|
| `rendering/driver/threads/thread_model` = Separate | Godot built-in. 4.7.2 warns at startup that it is experimental ("can lead to project crashes"). | Measured. See the render thread section: errors, and no gain on this build. |
| `physics/3d/run_on_separate_thread` | Godot built-in. | Measured. No gain: battle-500 tick median went from 16.1 to 17.7 ms. No errors, so the `_physics_process` design tolerates it, but it buys nothing because the main thread still waits for the step. Not adopted. |
| Jolt module | 4.7.2 exposes no thread or job setting (all `physics/jolt_physics_3d/*` keys are limits and solver settings). Its jobs run on Godot's `WorkerThreadPool`, and `threading/worker_pool/max_threads` (-1 = all) is the only knob. At 500 bodies the Jolt step is 0.67 ms a tick. | Nothing to change. |
| rayon (MIT/Apache-2.0, already a dependency) | Pool size, `par_chunks_mut` and the core's own `CHUNKS_PER_THREAD`. `rayon::join`/`scope` could overlap two kernels. | Used by the prototype through `threads.rs`'s `run`, so it needs no new code path. |
| `perf_step_threads`, `perf_threads`, `core.flight_parallel_min` | The game's own switches (M4-T18, M4-T24). `flight_parallel_min` can already be set live from the console (`set core.flight_parallel_min 128`), so no rebuild was needed. | Measured. |
| Other gdext projects | The common pattern: copy into plain Rust data, run rayon over it, write back on the main thread. That is architecture §17's design already. gdext's `experimental-threads` (sharing `Gd` across threads) breaks the "no engine call off the main thread" rule. No GDExtension was found that moves per-entity GDScript off the main thread. | Nothing to take. |

## Switches against the baseline

Headless, means of 2 runs:

| config (oscar) | b200 ticks/s, med / p99 ms | b500 ticks/s | b500 tick med / p99 ms | b500 flight / hit / physics ms |
|---|---|---|---|---|
| baseline (`perf_step_threads` 1, flight min 1024) | 59.2, 7.21 / 17.8 | 45.7 | 16.09 / 31.5 | 7.52 / 3.52 / 2.51 |
| `perf_step_threads` 0 (the core's pool) | 59.3, 7.07 / 17.5 | 50.4 | 12.23 / 28.7 | 6.54 / 3.15 / 2.14 |
| `perf_step_threads` 4 | 59.6, 6.85 / 17.6 | **51.9** | **11.97** / 28.9 | 6.40 / 3.00 / 2.13 |
| `perf_step_threads` 8 | 59.2, 6.97 / 19.1 | 49.5 | 12.12 / 30.5 | 6.65 / 3.14 / 2.25 |
| flight min 256 | 59.4, 6.85 / 18.1 | 47.9 | 14.95 / 31.0 | 7.04 / 3.41 / 2.38 |
| flight min 128 | 59.8, 6.79 / 17.5 | 48.9 | 14.47 / 28.4 | 6.77 / 3.42 / 2.26 |
| physics thread on | 58.6, 6.91 / 17.5 | 44.4 | 17.70 / 31.7 | 7.61 / 3.74 / 2.41 |
| proto: threaded hit sweep only | 59.9, 6.68 / 16.5 | 50.0 | 14.05 / 27.1 | 6.91 / **2.65** / 2.26 |
| proto, sweep off + step 4 + flight 128 | 59.7, 6.78 / 16.7 | 52.6 | 11.62 / 28.9 | 6.14 / 2.93 / 2.05 |
| **proto: sweep + step 4 + flight 128** | 59.6, 6.74 / 17.0 (1 run) | **54.1 (+18 %)** | **11.80 (-27 %)** / 27.9 | 6.18 / **2.40** / 2.15 |

Windowed, means of 2 runs (frame times on the wall clock; the sweep is off in the first two rows):

| config (oscar) | battle 500: fps, ticks/s, frame med / p95 ms | capital: fps, frame med / p95 ms | VRAM | errors per run |
|---|---|---|---|---|
| baseline | 12.4, 37.1, 78.6 / 112.6 | **47.7**, 15.7 / 45.0 | 884 / 1 162 MB | 0 / 2 |
| render thread Separate | 12.4, 37.2, 78.6 / 111.4 | 44.7, 18.6 / 46.8 | +128 MB | **1 794 / 375** |
| **proto: Separate + sweep + step 4 + flight 128** | **15.8 (+28 %), 46.7 (+26 %)**, 58.1 / 100.2 | 44.4, 18.8 / 46.7 | +128 MB | 1 796 / 377 |

At 200 ships the battle already runs at the full 60 ticks/s, so only the tick median moves (-0.4 ms, about the noise).

**Why the step threads also speed up the main thread.** With `perf_step_threads` at 0, 4 or 8, *every* main-thread stage
gets about 15 % faster, not only the AI stage. The brains' pass doesn't run on the main thread, so the likely cause is that
oscar's hyperthreads share each core. One step thread busy for 5 to 7 ms a tick slows whichever main-thread work shares its
core; four threads finish in about a quarter of the time. This is an untested guess: thread pinning would confirm it. The
gain itself held in both runs of every configuration.

**Brain headroom (for T18).** The `after` capture puts the brains' pass on the step job at about 1.6 ms a tick with 4 threads,
against 5.1 ms on one (T13), out of a main-thread tick of about 20 ms (Tracy-inflated). The job never made the main thread
wait in either capture. So more brain threads buy **AI headroom** (about 3x the thinks per tick before the job becomes the
long pole), and frame time only indirectly, through the hyperthread effect above. 8 threads were no better than 4 on oscar.

**The render thread (Separate).**
- On this build it gains nothing at battle 500 (the main thread is bound by the tick) and **loses about 6 % in the capital
  scene** (47.7 to 44.7 fps). T01 measured +27 % there on `59836bc6` with the clamped probe.
- Every Separate run logs errors: `buffer_update` and `free_rid` "can only be called from the render thread", about 13 a
  second in battle 500. They come from two places:
  - `free_rid` in the `_notification` cleanup of `sky_velocity_effect.gd`, `motion_blur_effect.gd` and
    `velocity_probe_effect.gd` (lines 31, 40, 37 and 99 to 101), which runs on the main thread;
  - `buffer_update` with no GDScript backtrace (engine-side, source not found).
- The approved "on by default" decision should wait until both are fixed (`call_on_render_thread` for the frees) and the
  capital scene is measured again, on oscar and on thesius `(H)`.

## The main thread, by cost

The cost list comes from T13's capture (`battle500.tracy`: windowed battle 500, 33 ticks/s, Tracy-inflated) and is shown per
tick. `after.tracy` (the mix's runtime switches, T13's Tracy library without the threaded sweep, 46 ticks/s) has the same
order.

GDScript zones are inflated about 1.5 to 2x by Tracy's per-call zones; native zones are not. In real time the headless
500-ship tick of 12 to 16 ms splits roughly into native kernels 5 ms, engine physics 2 ms and GDScript 6 to 8 ms.

| Work (main thread) | ms/tick (T13) | Can it move to workers? | Verdict |
|---|---|---|---|
| Per-entity GDScript, all together | ~21 (inflated) | No. GDScript threads are banned, and the work makes engine calls. | **The biggest lever, and not a thread job.** The work has to move into native rows first, and then it can go parallel. Top files: `standin_director` 1.6 (`_in_play` called 3 000 times a tick: a per-tick cache would be a plain GDScript fix), `hit_resolver` 1.6 (the narrow phase: `_earliest_hit`, `segment_box`, a natural next native kernel after the sweep), `projectile` and `missile_standin` 1.8 together (1 300 calls a tick each: missiles as core rows, like the bolts), `sim_core.gd` 0.9, `tier_director` 0.7, `damageable.of` 0.65. Estimate: 3 to 5 ms a tick at 500 ships for missiles, projectiles and the narrow phase in native. A T18-sized task, not a prototype. |
| Hit sweep (`pairs_core`, `kept_pairs_core`) | 1.9 | **Yes**: pure kernel, each bolt independent, output kept in bolt order. | **Prototyped** (`t22-sweep.patch`): the hit stage at 500 ships drops from 3.52 to 2.65 ms on its own and to 2.40 ms in the mix. Parity holds (below). |
| Flight `step_core` | 0.95 | Already threaded, but behind a 1 024-ship threshold. | **Lower the threshold to 128**: flight stage -0.75 ms and tick median -1.6 ms at 500 ships. The parity tests already fly it at a threshold of 2. |
| `sync_in`, `bolt_sync::read`, `resync_touched_now` | 1.4 | No: they read engine body state. | Stay on the main thread. Bulk reads could only shrink them. |
| Jolt step, `physics_process`, `PhysicsServer3D::sync` | 2.0 | Engine work. The physics thread was measured with no gain, and Jolt has no setting. | Stay as they are. |
| `weapon_rows::step` | 0.47 | Partly: aiming per row is independent, but spawning bolts must stay in order. | Small (~0.3 ms). Later, if the bolts grow. |
| The draw (`render viewport`, `draw_graph`, scene update) | ~3 a frame | Separate moves it off the main thread. | Blocked by the errors above. No measured gain on this build. |

## Parity

Run in the scratch copy with the prototype library and `seeded_battle.gd` forcing the sweep's threshold to 2, `GUT_SLOW=1`. The
files were `test_core_threads.gd` (1 vs 6 threads byte for byte: rows, hits, bolts, commands, events), `test_core_snapshot.gd`
(which includes `perf_step_threads`), `test_wing_gaps.gd`, `test_capital_gun_threads.gd` and `test_beam_threads.gd`.

**26 of 26 passed, 479 asserts.** The step-thread and flight-threshold switches change no test, since the parity battle already
runs with the core's pool, the brains' pass threaded and the flight threshold at 2. Not run: the prototype's `cargo test`, and
the full suite.

## Recommended defaults

The same for both presets: the thread settings don't depend on detail. Thesius numbers are `(H)`.
1. `perf_step_threads` = **4** (`t22-defaults.patch`). On thesius (6P+8E, 20 threads), 4 is still at most the P-cores' share
   `(H)`.
2. Flight `DEFAULT_MIN_ITEMS[1]` = **128** (`t22-defaults.patch`).
3. **Adopt the threaded hit sweep** as a task (`t22-sweep.patch`, default threshold 32 items of 8 bolts):
   - Before merging: Rust unit tests for `sweep_threaded` against `sweep`.
   - The patch also makes `ScsSimCore.threads` `pub(crate)`, adds `Pass::Sweep`, and adds `core.sweep_parallel_min` and
     `core.sweep_parallel_passes` to the console.
   - If both patches are taken, the threads line becomes `[48, 128, 32]`.
4. Physics thread: **off**. Jolt: unchanged.
5. Render thread Separate: **hold the default-on decision** until the RenderingDevice calls are on the render thread and the
   capital scene gains again (oscar, thesius `(H)`).
6. Next for the main thread (T16/T18): missiles and projectiles as core rows, the hit narrow phase in native, and a per-tick
   count cache in `standin_director`.

## Files

- Report: this file. Patches: `t22-defaults.patch` (2 defaults) and `t22-sweep.patch` (the threaded sweep and its console keys
  and test hook). Both `git apply --check` clean on m10.5.
- Code (`experiments/t22/`):
  - `run.sh`, `batch_headless.sh`, `batch_windowed.sh`: the runs;
  - `parse.py`: the table;
  - `t22_probe.gd`: T19's probe with wall-clock frames and ticks/s;
  - `tracy_capture.sh`, `zones.py`: the after capture and the grouping.
- Kept on oscar, not committed: `reports/scratch/t22-results/` (logs, probe JSON, `after.tracy`, `after_self.csv`,
  `t13_self.csv`). The scratch copy and the Cargo target directory were deleted.

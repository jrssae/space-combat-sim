# M10.5-T06 and T13: optimised builds and Tracy (oscar)

Every number is from **oscar** (Xeon E5-1680 v2, 16 threads; R9 280X, RADV), Godot 4.7.2-stable built from source with GCC 14.2,
the native library from HEAD's sources (rustc 1.99.1). The exact build lines, scripts and the Godot patch are in
`experiments/t06-t13/`; the repo changes are `t06-t13-native-lto.patch` and `t06-t13-native-tracy.patch`.

## Existing tools

| tool | licence, activity | used? |
|---|---|---|
| Godot `profiler=tracy` scons option (in 4.7.2's `SConstruct`, with `profiler_record_on_demand`, `profiler_sample_callstack`, `profiler_track_memory`; also `perfetto`, `instruments`) | MIT, part of Godot | **used**. Godot bundles no Tracy: `profiler_path` points at a Tracy checkout, any version |
| Tracy 0.15.0 (wolfpld/tracy): client, `tracy-capture`, `tracy-csvexport` | BSD-3, active (0.15.0 current) | **used**: the shared client, the headless capture and the CSV export, built with CMake + Ninja from pip |
| `tracy-client` 0.19.1 / `tracy-client-sys` 0.31.0 | MIT/Apache-2.0, active | **used**. It bundles Tracy 0.15.0, matching the engine. Its `TRACY_CLIENT_LIB` variable links an external client instead of building its own |
| Godot official build scripts (`godot-build-scripts`, `build-linux/build.sh`) | MIT | checked: official editors and templates are `production=yes`, which is **already full LTO** with GCC |
| Godot build profiles (`build_profile=` JSON), `disable_3d`-style flags | MIT | not used: the module flags (`modules_enabled_by_default=no` + a list) did the trimming; a class-level profile would hit the gdext problem below even harder |
| gdext `lazy-function-tables` feature | MPL-2.0, gdext 0.5.5 | **used**, and required for any trimmed engine (see §6) |
| `cargo-pgo` 0.3.0 + `llvm-tools-preview` | MIT, maintained (Kobzol) | **used** for the PGO build |

## §6 Optimised builds (T06)

**What was built.** Godot `template_release` with `production=yes lto=full`. Two findings:
- **A release template can run a project folder with `--path`, but only when built with `disable_path_overrides=no`.** The
  official template refuses `--path` ("compiled without support for path overrides"). That flag is a global define, so it means
  a full rebuild. No editor build was needed.
- **Trimming modules breaks gdext.** At start, gdext 0.5.5 (`api-4-7`) loads the method binds of every class in the 4.7 API, and
  panics on the first missing one (`OpenXRExtensionWrapper`, `AudioStreamInteractive`). The library then fails to load and the
  game refuses to start. The fix is the `lazy-function-tables` feature: pointers load on first use, at a small cost on each
  FFI call. The other option, `api-custom`, regenerates bindings from the trimmed engine's API dump, which needs a trimmed
  *editor* build.

Modules kept (from grepping `src/`, `project.godot`, the addons and every `.import`): gdscript, jolt_physics, godot_physics_2d,
text_server_adv, freetype, msdfgen, glslang, regex, svg, webp, bcdec. Everything else is off: OpenXR, navigation, CSG, the
network modules, gltf/fbx, theora, the image compressors and others. Imported textures are VRAM-compressed `.ctex` (core),
scenes and meshes are imported `.scn`/`.mesh`, and audio is WAV, so the game runs without the dropped modules.

The native library variants were all built from the same sources: stock (`codegen-units = 1`, as today), `lto = "fat"`, fat
LTO + `lazy-function-tables`, and fat LTO + PGO. PGO was trained on `bench battle` 500 and 200 with seed 2; the runs below use
seed 1.

**Method.** T01's scenes: `bench battle` 200 and 500, headless, 10 s, seed 1; and **cap** windowed at 960x540 on x11 with V-Sync
off (`combat_sandbox`, an Omega 2.5 km and a Nova 1.2 km ahead, 20 s settle). Cap's fps is the mean of `--print-fps` over the
last 15 s, and its tick is the median of 5 `state perf` samples, which is noisy. Each run held an exclusive `write --gpu` lock
and started with load < 2. Configs were interleaved; the table gives the mean of 2 runs. Noise: about ±5 % on the headless
tick, ±10 % on cap fps (T01).

| config (oscar) | b200 ticks/s, tick med / p99 ms | b500 ticks/s, tick med / p99 ms, flight ms | cap fps (frame ms), tick ms | Godot / native size MB |
|---|---|---|---|---|
| **stock**: official editor + stock lib | 58.8, 6.93 / 18.3 | 46.3, 16.15 / 30.0, 7.31 | 41.8 (24.0), 8.7 | 146.4 / 8.60 |
| template (all modules, LTO) + stock lib | 60.1, 6.43 / 15.8 | **51.4, 14.09 / 28.7**, 6.39 | **50.7 (19.8)**, 4.6 | 78.9 / 8.60 |
| template + LTO lib | 59.9, 6.21 / 16.1 | 52.5, 14.19 / 27.8, 6.32 | 46.7 (21.4), 5.1 | 78.9 / 7.94 |
| template + LTO+PGO lib | 60.0, 6.41 / 14.4 | 49.9, 15.28 / 30.9, 6.65 | 50.0 (20.1), 6.9 | 78.9 / 7.22 |
| template + LTO+lazy lib | 59.4, 6.92 / 19.7 | 50.0, 15.04 / 27.8, 6.68 | 45.5 (22.0), 5.2 | 78.9 / 5.52 |
| **trimmed template** + LTO+lazy lib | 59.9, 6.54 / 16.1 | 51.0, 14.28 / 28.4, 6.57 | 50.3 (20.0), 4.2 | **64.8** / 5.52 |
| (official `template_release`, for size) | can't run `--path` | | | 73.5 |

What it shows:
- **The only clear gain is template vs editor**: at battle 500 the tick drops 13 % (16.2 to 14.1 ms) and the rate rises 11 %
  (46 to 51 ticks/s); cap gains about 20 % fps (42 to 51). The editor binary carries `TOOLS_ENABLED` and `DEBUG_ENABLED`, and
  GDScript runs its debug checks. The LTO adds nothing here, because the official binaries are already full LTO, so the
  **official export templates get this gain without a custom build**, through an exported game.
- **Native LTO**: within noise on the tick (b200 -3 %, b500 +1 %); the library is 8 % smaller; the build takes about 1.5 min
  longer.
- **Native PGO**: no measurable gain (b500 runs 16.8 and 13.7 ms: noise wider than any effect). The core's hot paths are tight
  numeric loops that `codegen-units = 1` already optimises well.
- **Trimming**: 14 MB off the binary (-18 %), no speed change (trimmed + lazy is the same as untrimmed + LTO). It costs the
  lazy tables (+0 to 6 % on the tick in the untrimmed pair, within noise) and gives up gdext's guarantee that every call it can
  make exists at boot.

**Verdict (T06).** Godot: **don't build our own engine for speed.** Take the free 11-13 % by *running exported builds* with
the official templates when measuring or playing: an export preset plus `godot --export-release` (or `--export-pack`) in a
script. Bench reports then go to `user://reports/perf/`. Custom templates (`disable_path_overrides=no`, trimmed) cost a 12 to
14 min build per change on oscar, a source checkout and a toolchain in CI, two templates per platform once Windows joins (M9),
and a gdext rebuild with lazy tables, for 14 MB. Native: **LTO optional** (the patch is one line; take it for the size if
desired); **PGO not worth it** (a training run in CI, `cargo-pgo` and `llvm-tools`, profiles going stale with every change).

## §13 Tracy (T13)

**Build.** Godot `trim_lto_tracy`: the trimmed template plus `profiler=tracy profiler_path=<tracy 0.15.0>
profiler_record_on_demand=yes cppdefines=TRACY_ON_DEMAND`, plus a 9-line patch (`profiler_tracy_shared_lib=<dir>`). The patch
links one **shared `libTracyClient.so`** (built with `-DTRACY_ENABLE -DTRACY_ON_DEMAND`; rpath `$ORIGIN`) instead of compiling
the client into the binary. Native: `--features tracy,godot/lazy-function-tables` with `TRACY_CLIENT_LIB=TracyClient
TRACY_CLIENT_LIB_PATH=<dir>`, so the core uses the engine's client and both land on **one timeline**. Two clients in one
process would listen on two ports and make two captures.

The patch (`t06-t13-native-tracy.patch`): an optional `tracy-client` dependency behind the `tracy` feature (off by default). A
`zone!`/`zone_dyn!` macro expands to nothing without the feature. Zones cover `sync_in`/`sync_out`/`sync_bolts`/
`resync_touched_now`, the flight `step`/`step_core`, the three hit-sweep cores, the brain `launch`/`join`/`think`, `weapon_rows::step`,
`bolt_sync::read`, `ram_phase::pairs`, the parallel pass (`threads::run brains|flight`, `threads::chunk` per rayon chunk) and
the step thread's job. The client starts in `on_stage_init(Scene)`.

**Overhead** (the same table's runs; on-demand client, nothing connected):

| config (oscar) | b200 tick med ms | b500 ticks/s, tick med ms | cap fps |
|---|---|---|---|
| trimmed template + LTO+lazy lib (no Tracy) | 6.54 | 51.0, 14.28 | 50.3 |
| Tracy engine + same lib | 7.01 (+7 %) | 47.0, 15.38 (+8 %) | 43.6 (-13 %) |
| Tracy engine + Tracy lib | 6.95 (+6 %) | 47.2, 15.35 (+7 %) | 44.0 (-13 %) |

The cost comes from the engine side: Godot zones **every GDScript function call** (`intern_source_location`), and with on-demand
each one still checks whether a client is connected. The core's zones cost nothing measurable. **With the capture connected**
the windowed battle-500 fell to about 11 fps and 33 ticks/s, against about 20 fps and 42-44 ticks/s windowed in T01: 6.4 M
zones in 10 s, nearly all GDScript. So the timeline's absolute times are inflated about 1.5-2x on the main thread, and
proportions are the usable signal. **Not one build**: Tracy stays a separate profiling binary.

**The capture**: battle 500, windowed, 10 s, 28 MB (`reports/scratch/godot-src/bin/battle500.tracy`; open it in the Tracy 0.15
GUI on any machine). Top self-time zones (ms per second of wall time; 33 ticks and 11 frames in each second):

| zone | thread | self ms/s | per call |
|---|---|---|---|
| `threads::run brains` (the AI's brain pass) | step thread | 167.7 | 5.1 ms/tick |
| `threads::step job` (rest of the AI job) | step thread | 52.2 | 1.6 ms |
| `hit_sweep::pairs_core` | main | 41.1 | 1.25 ms |
| `flight_step::step_core` | main | 31.3 | 0.95 ms |
| `physics_process` (engine, own) | main | 25.4 | 0.77 ms |
| `sim_core::sync_in` | main | 24.2 | 0.73 ms |
| `3D physics` (Jolt step) | main | 22.1 | 0.67 ms |
| `hit_sweep::kept_pairs_core` | main | 21.9 | 0.66 ms |
| `hit_bolts` (`hit_resolver.gd`) | main | 21.0 | 0.64 ms |
| `step_turrets` (`turret_rows.gd`) | main | 17.8 | 0.54 ms |
| `bolt_sync::read` | main | 17.6 | 0.27 ms (x2/tick) |
| `PhysicsServer3D::sync` | main | 17.2 | 0.52 ms |
| `missile_standin.gd` `step` (4 315 calls/s) | main | 15.6 | 3.6 us |
| `standin_director.gd` `_count` + `_in_play` (9 900 calls/s) | main | 24.4 | |
| `mine_field.gd` `step` | main | 12.0 | 0.36 ms |

**What the timeline shows that `state perf` and the bench timers don't:**
1. **Main thread vs worker split.** Only two threads carry zones. The main thread is busy 100 % of the wall time (frame 92 ms:
   physics 72 ms for 3 ticks catching up, `process` 15 ms, `RenderingServer::draw` 4.3 ms). The AI step thread is busy 22 %
   (6.7 ms a tick), and it finishes inside the main thread's tick, so the join (`brain::join_step` 18 us) never waits.
2. **Idle cores: 14 of the 16 hardware threads do nothing.** The rayon pool never runs in a 500-ship battle: the step job's
   brain pass runs on 1 thread by default (`step_threads` = 1, M4-T24), and the flight pass's threshold is 1 024 items
   (`DEFAULT_MIN_ITEMS`). No `threads::chunk` zone was recorded. The bench timers can't show this; they only time stages.
3. **No render-thread stalls, because there is no render thread**: the default thread model is single-safe, so the draw (4.3
   ms/frame, including the GPU wait) is on the main thread. T01's Separate model would move it off.
4. **Per-call GDScript costs that the stage timers lump together**: thousands of per-entity GDScript calls per second
   (`missile_standin.step`, `projectile._physics_process`, `damageable.of`, `standin_director._in_play`). The per-ship
   `_physics_process` calls alone take about 1.9 ms per tick.

**Verdict (T13).** Adopt as a **tool, not a shipped build**: the native `tracy` feature can merge (zero cost when off,
`docs/third-party.md` gets `tracy-client` MIT/Apache-2.0). The profiling engine is a separate local build. Costs: a script
for Godot source + Tracy 0.15.0 + the 9-line patch + the shared client (about 12 min on oscar), the capture tools (about 3 min,
CMake/Ninja via pip), and `lazy-function-tables` only when the engine is trimmed. An untrimmed Tracy build needs no lazy tables.
Pin Tracy to the version `tracy-client-sys` bundles. The capture already points at T16/T18-type work: the core's 14 idle threads
(a threaded brain pass and a lower flight threshold) and the main thread's GDScript per-entity calls.

## Files

- Report: this file. Patches: `t06-t13-native-lto.patch` (one line, `lto = "fat"`), `t06-t13-native-tracy.patch` (feature +
  zones + `Cargo.lock`); both `git apply --check` clean on m10.5.
- Code: `experiments/t06-t13/` (scons lines, module list, Godot patch, native and PGO scripts, timing runs, capture and export).
- Kept on oscar: `reports/scratch/godot-src/bin/` holds the Godot binaries `full_lto`, `trim_lto` and `trim_lto_tracy` +
  `libTracyClient.so`; the native variants in `native/`; `tracy-capture`, `tracy-csvexport`; and `battle500.tracy`.

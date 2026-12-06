# M10.5-T20: the thruster-plume pass (report §20)

Experiment, 2026-12-06, on **oscar** (2 x R9 280X, Xeon E5-1680 v2), scratch copy `m105_t20` (now cleaned). Every number
here is **oscar, R9 280X**, Godot 4.7.2 editor build (debug GDScript), windowed 960x540 (X11), one run per exclusive lock.
The prototype is in `t20-plumes.patch` beside this file (timing hooks included: `T20Prof`, `SCS_T20_NATIVE`).

## Existing tools (proven code first)

- **One buffer write per ship already exists.** `ThrusterVisuals` (instanced, every AI ship) fills a `PackedFloat32Array`
  and uploads it with `MultiMeshUpload.set_buffer` (`RenderingServer.multimesh_set_buffer`), one call per ship. Per-instance
  `multimesh_set_instance_*` calls were never the cost (the upload is 4 % of the pass).
- **The settle skip already exists** (M4-T36: a ship holding one command stops working). In combat it almost never fires:
  26.3 of 28.3 sets worked every frame in the capital scene, 18.3 of 18.7 in battle 200 (AI commands change every tick).
- **Native passes that fill multimesh buffers**: `bolt_rows.rs` `bolt_transforms` (kernel `bolt_kernels::instance_transforms`
  writes a `Vec<f32>`, the shell returns it packed) and `tier_fill_dots` for the far dots. The prototype copies that shape:
  an engine-free kernel writes each ship's buffer, a thin `#[godot_api]` shell does the upload.
- **GPU-side animation in the shader**: rejected. A plume's level is a first-order lag over a target that changes every
  tick, so it has no closed form a shader can evaluate from a start time, and the nozzle lights need the level on the
  CPU anyway.
- No plugin or crate does this; it is 200 lines of arithmetic.

## The cause

Profile (timers per phase inside `ThrusterVisuals.advance`, mean per frame):

| scene | pass ms | sets | plumes worked a frame | targets | apply | smooth | output read | lights | upload | other |
|---|---|---|---|---|---|---|---|---|---|---|
| capital (Omega + Nova + fighters) | **10.79** | 28.3 | 604 | 5.35 | 2.45 | 0.78 | 0.74 | 0.41 | 0.45 | 0.61 |
| battle 200 | **6.40** | 18.7 | 339 | 2.97 | 1.38 | 0.50 | 0.50 | 0.26 | 0.30 | 0.49 |
| battle 500 | **3.86** | 12.4 | 247 | 1.79 | 0.80 | 0.27 | 0.27 | 0.15 | 0.18 | 0.40 |

The capital-scene number reproduces T01's 10.1 ms. **The cost is GDScript per plume, about 18 us a plume** on this CPU:

1. `ThrusterGlowLevels.targets` (half of it): for every RCS port every frame, Dictionary lookups (`port["tags"]`,
   `port["retro_pod"]`), a string `match` per tag, a fresh `PackedFloat64Array`.
2. `_apply` (a quarter): a `Basis` product and 16 indexed writes per plume.
3. The smoothing's `exp` per plume, filling a whole `FlightOutput` from the batch per ship, the lights.

Capitals are not the cause: a capital has 4 to 8 plumes (its `engines[]`). The 28 sets are mostly fighters at ~21 plumes
each (a Starfury 24, a Thunderbolt 20). The scene is "capital" only because it has more fighters in view.

## The fix (prototype)

The plume pass moves into the Rust core, like the bolt pass:

- `native/src/plume_kernel.rs` (engine-free: plain numbers, no statics): per ship a `PlumeSet` built once at setup. Each
  plume holds a **channel bit mask** (which of the four group levels and the ten signed RCS axis halves it reads, the
  strongest wins; a `retro`-tagged port reads its pod's retro group) instead of tag strings. Each frame `advance` takes 12
  floats per ship (four group levels, RCS force and torque levels, glow floor, has-output), smooths, settles, swings the
  vectored plumes and writes the same 16-float instances `_apply` wrote. Same rules, same constants.
- `native/src/plume_pass.rs` (`ScsPlumePass`, shell): sets by handle; one `step(handles, inputs, delta)` call a frame for
  every shown ship; uploads each changed buffer through one reused `PackedFloat32Array`; returns the lit plumes' levels of
  the changed ships so GDScript sets their `LightEmitter` energies.
- GDScript: `ThrusterVisuals` registers its set when it builds its multimesh; `FramePasses` gathers 12 floats per ship
  (`Ship.plume_inputs`, straight from the batch's arrays, no `FlightOutput` fill) and makes the one call. The player's own
  node plumes keep the GDScript path (one ship).

**Same look.** A parity script ran both paths on the same layouts and outputs for 600 frames (held and changing commands,
the glow floor, 30 Hz frames): worst buffer difference **9.5e-7** (float rounding) over the Starfury, Raider, Thunderbolt,
Saturn 4, Bokmai, Sentri, Frazi, Sky Serpent and a Starfury with six vectored and one retro-tagged port (no generated hull has
one yet). Kernel unit tests: 3 pass. Screenshots, same scene and frames:
`references/screenshots/M10.5 T20 plumes/look_{base,native}_{a,b}.png` and `compare_small.png`: by eye the raider's plumes
match in size and glow. The pixel differences are spread over the whole frame (timing from run to run), not on the plumes.
Final judgement of the look is (H).

## Before and after

| scene | before ms | after ms | native step | GDScript gather (of which `plume_inputs`) | lights | x |
|---|---|---|---|---|---|---|
| capital, 28.3 sets / 604 plumes | 10.79 | **0.98** | 0.29 | 0.39 (0.25) | 0.28 | 11 |
| battle 200, 18.7 / 339 | 6.40 | **0.68 to 0.75** | 0.20 | 0.35 (0.24) | 0.18 | 9 |
| battle 500, 12.4 / 247 | 3.86 | **0.79** | 0.14 | ~0.4 | 0.12 | 5 |

(battle: `bench battle N 20 warmup=5 arrive=placed`, seed 1; the pass is averaged over the same 254 frames in both runs.)
Frame rate is not given: the windowed X11 bench ran under 1/10 of real time in **both** variants (the bench aborted itself,
tick median 15 to 22 ms either way, `render.fps` read 1), so it could not show the gain. The battle 200 baseline ran at
load 7 (T19's asset build); the others ran at load 1.7 to 3. The pass costs are per frame and moved by the same ~10x in
each.

**What is left** (~0.7 to 1 ms) is GDScript, not the kernel: about 13 us per ship in `Ship.plume_inputs`, 5 us of loop and
checks, and 10 us per changed ship moving its lights. The kernel and uploads take 0.5 us a plume, mostly the
`RenderingServer` calls.

## Risks

- **Debug-build numbers.** The game runs the editor build; an exported release runs GDScript faster, so the "before" is
  smaller there. The gap stays: the work per plume leaves GDScript entirely.
- **State that GDScript reads.** In the prototype `glow_level`, `glow_shown`, `instance_transform` and `is_settled` on an
  instanced ship go stale (the kernel holds the levels and the buffer). Tests and the console read them, so the real task
  must read them from the pass (`levels(h)`, `buffer(h)`, `is_settled(h)` exist in the shell).
- **Lifecycle.** Sets are added on `_build_multimesh` and removed on `_clear`; `reset` resets the set. Pool reuse,
  `set_glow_color` (material only, buffer unaffected), hiding and a rebuilt ship need tests. A stale handle is ignored.
- **Vectored plumes** were checked only on a synthetic layout: no generated hull has a `vector` port yet.
- The prototype keeps the GDScript pass behind `SCS_T20_NATIVE`. The real task must not (M4-T37: no fallback).

## What the real task would change

1. **Add** `native/src/plume_kernel.rs` and `native/src/plume_pass.rs`, register them in `lib.rs`. Add the kernel to
   `test_the_kernels_hold_no_engine_type` (no `use` beyond `std`). Cargo tests: settle, fade, glow floor, swing, and the
   mask mapping for every tag.
2. **Read the inputs natively** (the next ~0.25 to 0.4 ms): give `step` the `ScsFlightStep` and each set its batch slot, so
   the kernel reads the four group levels and RCS levels from the step's own outputs (`slot_rows`, `out_scalars`,
   `out_vectors`), and GDScript gathers nothing. A ship not in the batch this tick (clamped, or not stepped) passes its 12
   floats as the prototype does.
3. **Event-driven membership**: a set joins and leaves the pass on visibility, `can_process` and tree changes (the hooks
   `ThrusterVisuals._notification` has today), so `FramePasses` makes one call with no per-ship GDScript loop.
4. **Lights**: return each lit plume's energy, not its level (the kernel computes `EmitterCurves.nozzle_energy` with its
   constants mirrored in `constants.rs` and checked by `test_native_constants.gd`). Only changed ships pay.
5. **`src/ship/thruster_visuals.gd`**: the instanced path hands its layout to the pass (masks, mains, drawn, lengths,
   radii, poses, swing limits, lit plumes) and drops `advance`/`_apply`/`_upload` for instanced ships. The node path for the
   player stays on `ThrusterGlowLevels`. **`src/rendering/frame_passes.gd`**: the plumes pass becomes the one native call,
   and `frame.plumes_us` keeps reading it. **`src/ship/ship.gd`**: `plume_inputs` only if item 2 is not done.
6. **Tests**: a GUT parity test (the prototype's `t20_parity` script, made a unit test) comparing the kernel's buffers with
   `ThrusterGlowLevels.targets` + `_apply` on the generated layouts, plus a vectored and retro-tagged synthetic one. The
   existing `ThrusterVisuals` tests are pointed at the pass's levels and buffers.
7. **Expected**: the capital scene's 10.8 ms becomes ~0.3 to 0.5 ms with items 2 to 4 (the kernel and uploads alone measured
   0.29 ms). No setting, nothing merged, nothing cut.

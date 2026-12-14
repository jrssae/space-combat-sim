# M10: the first launch's shader build on a Mac (T119, T120)

Why a Mac's first launch took over two minutes and could hang on quitting, what was tried, and what each step gained. Measured
on the M1 (MacBook Pro, 8 cores, 16 GB) with Godot 4.8.stable release builds, each cold run in a copy of the app with a bundle
id never used before: Apple keeps compiled shaders per bundle id, and deleting its folder does not always empty it.

## Results

| | v0.5.1 | T120 |
|---|---|---|
| cold: engine start to the menu | 46 to 55 s | 11.1 to 11.4 s |
| cold: Play to the first frame in flight | 102 to 107 s | 21.3 to 21.8 s |
| cold: longest time without a frame, menu and Play | all of it | 3.7 s and 2.1 s |
| warm: menu, Play | 1.74 s, 0.8 to 1.6 s | 1.8 to 2.0 s, 0.6 to 0.7 s |
| pipelines compiled in flight after the load | 0 | 0 |

Quitting during a cold build: 0.8 to 3.8 s, none stuck; v0.5.1 hung 3 of 3.

macOS reads a newly installed app's whole bundle before any of its code runs (about 14 s for 2.5 GB, once). No window exists yet,
so nothing can be shown for it.

## What each step gained

| Step | Effect (cold) |
|---|---|
| Lazy loading (`GODOT_MTL_SHADER_LOAD_STRATEGY=lazy`) | compiles the variants a pipeline needs, not all of every shader |
| 6 threads for the variants, not 2 (`low_priority_thread_ratio` 0.75, the editor's own value) | Play's variants 30 s, then 19 s for the whole warm-up |
| The shader baker with lazy loading | engine start 8.6 to 0.9 s, menu 24 to 11.2 s, Play 24.6 to 21.5 s |
| The shader baker without lazy loading (M9-T31) | nothing: Apple's back end is the cost, for every variant |

The processor is at 500 to 780 % of 800 % during the build, so more threads have nothing left to win. Compiling less is what is
left: fewer distinct materials and light setups.

## Engine findings (4.8 source)

- **The hang, [GH-126038](https://github.com/godotengine/godot/issues/126038):** `WorkerThreadPool::exit_languages_threads()`
  waits for ever when low-priority tasks are still queued, which is where the shader variants wait. A ten-line fix was proposed
  in [PR 125099](https://github.com/godotengine/godot/pull/125099) (closed, not merged). It needs export templates of our own for
  three systems, so the game drains the queue before it quits instead.
- **Two queues:** `WorkerThreadPool` keeps high-priority work (the shader a surface cannot be drawn without) and low-priority work
  (its variants), each first in, first out. Low-priority work gets 30 % of the threads by default. A task of our own in a
  queue shows how far it has got (`WorkerMarker`); the engine has no other readout.
- **Lazy mode loses "preserve invariance":** the vertex and fragment stage share one `MTLCompileOptions`, read only when the compile
  starts, and the fragment stage clears the flag. Depth and color pass then disagree, and models show black holes.
- **Baked for macOS 13**, the scene shader, FSR2 and the fog do not parse, print errors on every launch and compile at run time.
  Baked for 14 they load. A headless export bakes nothing and does not say so.
- **The first 3D frame** queues the shaders of every model that exists, hidden ones too, and waits for all of them. Taking the
  base off each `RenderingServer` instance is what keeps them out (`WarmupHold`).
- **`render_loop_enabled = false`** does not stop all drawing: a frame is still drawn when new resources are pending. Views with
  `disable_3d` then ask for no shaders.

## What others do

- [GH-106757](https://github.com/godotengine/godot/issues/106757): slow first launches on Metal; the lazy variable, set from the
  app's `LSEnvironment` (which only Finder and `open` read), and scenes that draw materials in batches behind a progress bar.
- [Godot's page on pipeline compilations](https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html):
  show everything once behind a loading screen.
- [GH-117064](https://github.com/godotengine/godot/issues/117064): the same hang seen on Windows (4.6.1, Direct3D 12) with the
  renderer on its own thread, which this game does not use; its fix (PR 117144) is open. So the hang is not a Mac's alone.

## Measuring again

`docs/research-notes.md` "Load stalls on the M1" has the launch command. Copy the app, give the copy a new bundle id and sign it ad
hoc; the same copy's second run is the warm one. `state warmup`, `state load` and `state app_quit` hold the numbers, and the log has
them as `[load]`, `[warmup]` and `[quit]` lines.

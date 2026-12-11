# Wicked Engine vs Godot 4.8 for B5 Space Combat Sim

Research only, 2026-12-11, branch `m9.6` at `26b5db5f`. Nothing in the repo was changed, built or run. Wicked facts come from
its repository and release pages as fetched today (version 0.72.157 in `wiVersion.cpp`, release 0.72.156 of 2026-12-02).
Anything I could not check is marked **(unverified)**. Nobody ran Wicked for this report: every statement about how it would
perform with our content is a reading of its source, docs and issue tracker, not a measurement.

**The maintainer's answer (2026-12-11):** stay on Godot. Hardware ray tracing is not wanted on the machines we have, so the
ray-tracing rows, the path tracer and the RT go criteria in §7 no longer count. Volumetric fog (`FogVolume`) is kept for
hyperspace (M28), not for nebulae or explosions. The rest of §8 became M10.5-T24 to T28 (`docs/milestones/m10.5-performance.md`).

## 1. Executive verdict

**Do not move. Stay on Godot 4.8, and borrow from Wicked instead of adopting it.** Wicked has the better renderer on paper
(hardware ray-traced shadows, reflections and AO, DDGI, a GPU path tracer, volumetric clouds, a visibility buffer with
meshlets and, since this month, cluster LOD), and its ECS has none of the per-node cost that is our measured CPU wall. But
three facts decide it. First, our frames are CPU-bound, not GPU-bound: the RX 6950 XT spends 0.8 to 0.9 ms of GPU time a frame
at 1080p (`docs/research/godot-4-8-evaluation.md:54-59`), and the R9 280X machine "breaks on the main thread, not the GPU"
(`origin/m10.5:docs/research/m10.5/experiments.md`, §1 and §5), so a faster renderer buys little until we want effects we do
not draw today. Second, the move rewrites about 120 000 lines of GDScript, 131 000 lines of GUT tests, the shaders, the UI,
the CI and the export pipeline into C++ and Lua on an engine with no headless mode, no test framework, a nine-widget GUI and
one main developer; the repo's own estimate is 200 to 400 PR-sized tasks. Third, the platforms we ship are Wicked's weak
side: open Linux/AMD bugs on the exact driver we develop on (RADV), a Metal 4 backend that is eleven months old and needs
macOS 26, and ray tracing that two of our four known machines cannot run at all. The one case that would reopen the question
is the M30 goal (hundreds of capitals, 1 000+ fighters) hitting Godot's own draw submission as the wall after instancing and
impostors. If the maintainer wants evidence rather than argument, section 7 has a cheap one-day look test before any real
spike.

## 2. Feature comparison

Godot 4.8 shipped on 2026-12-10, after my training data ends. Godot rows rest on the repo's own 4.8 evaluation where one
exists; where they rest on my knowledge of 4.4 to 4.6 they are marked (unverified for 4.8).

| Area | Wicked Engine 0.72.x | Godot 4.8 | Matters for us? |
|---|---|---|---|
| Graphics APIs | DX12 (Windows default), Vulkan 1.3 (Linux default, optional on Windows), Metal 4 (Apple) | Vulkan, D3D12, Metal, plus GL Compatibility | Yes. We ship Vulkan on Linux and Windows with a D3D12 fallback (`project.godot:395-396`) and Metal on the M1 |
| Hardware ray tracing | Shadows, AO, reflections on DXR and Vulkan RT; flagged on Metal when `supportsRaytracing()` | None in the stock renderer (unverified for 4.8; the repo's 4.8 evaluation lists none) | High for motivation 1. But only the RX 6950 XT and the RTX 3060 have RT hardware; the R9 280X and the M1 do not |
| Path tracer | GPU compute path tracer (`RenderPath3D_PathTracing`), restarts on scene change, optional OpenImageDenoise; also bakes lightmaps | None in the engine | Medium: stills and cinematic beauty shots, not gameplay. On Apple "path tracing becoming extremely slow" (issue #1479) |
| Dynamic GI | DDGI, surfel GI, voxel GI, SSGI | SDFGI, VoxelGI, SSIL, LightmapGI | Low. Space has one key star and almost no bounce. We use none today (0 hits for sdfgi/ssao/ssr in `src`). DDGI is reported broken on Linux (issue #1635, open) |
| Volumetrics | Volumetric clouds (also sampled in RT effects since 0.72.55), volumetric light scattering, light shafts | Volumetric fog with `FogVolume` and fog shaders | Medium: nebulae and explosions. Wicked's clouds are a planetary sky layer, not free-form nebula volumes (unverified that they can be used as such). We use no `FogVolume` today (0 hits) |
| Ocean, terrain, hair, vegetation | Yes, a large share of 2026's releases | Partial or add-ons | No |
| Particles | GPU particles (emit from mesh), soft particles, depth collisions, GPU force fields, SPH | `GPUParticles3D` with collision and attractors | Medium. We use `GPUParticles3D` in 3 files; most effects are our own multimesh pools |
| Emissive, bloom, HDR | Bloom, eye adaptation, color grading, HDR10 and scRGB swap chains; HDR on macOS since 0.72.156 | Glow, tonemappers, auto exposure; HDR display output (unverified for 4.8) | Medium. Our look leans on emission and modest glow (`docs/architecture/rendering.md:27`) |
| Upscalers | FSR 1 and FSR 2 (`wiRenderPath3D.h`); no DLSS or XeSS found (unverified) | FSR 1, FSR 2.2, MetalFX on Apple; no DLSS or XeSS | No gain. We already ship FSR 1 and FSR 2.2 (`docs/architecture/rendering.md:207`) |
| Geometry at scale | Visibility buffer, meshlets and mesh shaders, cluster LOD (0.72.156), impostors, GPU occlusion culling | Importer LODs, visibility ranges, MultiMesh, occlusion culling; no virtual geometry | High for M30. But mesh shaders crash or glitch on AMD (issue #1803, open, 2026-12-02), and the R9 280X has none |
| Scene model | Data-oriented ECS (`ComponentManager<T>`), no node tree | Node tree; servers underneath | High. A Starfury was 108 nodes (`docs/history/research/scaling-to-500-ships.md:78-81`) |
| Job system | `wi::jobsystem` Execute, Dispatch, Wait; three priorities; all cores minus one | `WorkerThreadPool`; our own rayon pool in `native/` | Low. Our per-tick work already runs on rayon inside the Rust core |
| Render threading | Multithreaded command recording | Separate render thread, +10 to +27 % fps where the main thread is busy (m10.5 `experiments.md` §2) | Medium, and we are about to turn it on |
| Physics | Jolt 5.6.0 (since 0.72.106), own fixed 60 Hz accumulator, `JobSystemThreadPool` | Jolt 5.6 built in | Same library. No determinism flag found in Wicked's top-level CMake (unverified for the Jolt sub-build) |
| Large worlds | float32; nothing documented on floating origin or doubles | float32 official builds; double build possible | Same. Our `WorldFrame` and `UniversePos` layer would be rewritten, not removed |
| Scripting | C++17 and Lua 5.4 with hand-written bindings | GDScript, C#, GDExtension (our Rust) | High. No static typing story in Lua; our convention is typed GDScript |
| Editor | Standalone editor, Windows first; Wayland scaling and resize-freeze issues open since 2025-04 (#1073, #1074, #1081) | Full editor on all three OSes | Low. We have 22 `.tscn` files and build everything from code |
| Asset pipeline | glTF/GLB, OBJ, FBX, VRM import; own `.wiscene`; texture streaming, virtual textures | Import cache, `.import` sidecars, streamed textures in 4.8 | Medium. Procgen's writers and sidecars are Godot-shaped |
| Shaders | HLSL compiled to DXIL, SPIR-V and Metal by an offline compiler, embeddable; custom material shaders are hand-built pipeline state sets per pass | Godot shading language, `ShaderMaterial`, compositor effects | High. 30 shader files (1 847 lines), `ShaderMaterial` in 22 files |
| UI and text | `wi::gui`: Button, Label, TextInputField, Slider, CheckBox, ComboBox, Window, ColorPicker, TreeList; sprite and TrueType font; an ImGui sample | Full `Control` system, containers, themes, rich text | High. HUD, UI, front end and console are 11 800 lines of GDScript |
| Input | Keyboard, mouse, controller (RawInput, XInput, SDL, GameController), touch; no action map or rebinding in the docs | `InputMap`, actions, remapping | High. Our input map is 335 lines of `project.godot`; `Input` in 29 files; every pad action has a keyboard twin |
| Audio | XAudio2 (Windows), FAudio (Linux), miniaudio (Apple, "some features are missing", #1479); 3D sound, submixes, reverb presets | Bus graph with effects, 3D audio | Medium. `AudioStreamPlayer`/`AudioServer` in 5 files plus a bus layout |
| Networking | Raw UDP sockets | ENet, WebSocket, high-level multiplayer | Not today |
| Headless and tests | No headless mode documented; `Samples/Tests` is an interactive demo app; three Lua runtime scripts; CI builds only | `--headless`, GUT, import and compile checks in CI | Decisive. 5 836 GUT tests, 451 Rust tests, 2 108 Python tests run per push |
| Export and packaging | You compile your own executable per OS (VS or CMake, CMake, Xcode); packaging is yours | Export templates, cross-export from Linux, `.pck` | High. Today one Linux machine builds the Windows zip and runs it under Proton |
| License | MIT; console extensions private | MIT | Both fit GPL-3.0. One flag: the tree holds `libmetalirconverter.dylib`, Apple's Metal Shader Converter, which is not open source (redistribution terms unverified) |
| Project health | 7 413 stars, 820 forks, 113 open issues; 4 681 of the commits by one person, next 202; of the last 100 commits, 51 by the author and 39 by one contributor; Patreon-funded; monthly rolling releases | 121 937 stars, foundation-backed, hundreds of contributors | High. Bus factor of one to two |
| API stability | Version 0.x; the minor number is defined as "breaking compatibility changes"; no migration guides | Semantic-ish releases, migration notes | High. Our Godot upgrade cost one milestone of 13 tasks |
| Docs | One long Markdown file, a Lua API file, an editor PDF | Full manual and class reference | High for an agent-run project: agents know Godot and GDScript far better |

Sources: [README](https://github.com/turanszkij/WickedEngine), [features.txt](https://github.com/turanszkij/WickedEngine/blob/master/features.txt),
[releases](https://github.com/turanszkij/WickedEngine/releases), [devlog index](https://turanszkij.itch.io/wicked-engine/devlog),
[documentation](https://github.com/turanszkij/WickedEngine/blob/master/Content/Documentation/WickedEngine-Documentation.md),
[Apple status, issue #1479](https://github.com/turanszkij/WickedEngine/issues/1479), [wickedengine.net](https://wickedengine.net/).

## 3. What Wicked would give us

### Proven (the feature exists and is documented; none of it measured on our content)

- **Ray-traced shadows, reflections and AO on the two RT-capable machines.** Capital hulls with deep self-shadowing and
  explosions reflected in hull plating are the visible win for a space game. Godot's stock renderer has no equivalent.
- **A path tracer for stills.** Reference-quality shots of a hull without leaving the engine, and it runs on any GPU with
  compute. It restarts when the scene changes, so it is for stills and slow cinematic frames, not play.
- **No node tree.** Ships would be ECS rows with a transform, a mesh and a body. That removes the cost the 500-ship study
  called "a Godot cost that no native code reaches" (`docs/history/research/scaling-to-500-ships.md:80-81`).
- **C++ instead of GDScript for the glue.** The remaining per-tick GDScript ("late" 0.8 ms, "other" 0.9 to 1.3 ms at 48 ships,
  `docs/history/research/m9-perf-analysis.md:54`) would be native by default.
- **Shaders compiled offline and embedded** on Windows and Linux, so no runtime shader source compile.
- **Engine source in our tree.** Jolt is compiled with the game, so its build flags are ours.

### Speculative (plausible, unproven for us)

- **Drawing M30.** Visibility buffer plus meshlets plus the new cluster LOD is the closest any GPL-compatible engine comes to
  virtual geometry, which the M10.5 engine survey named as the only thing that solves hundreds of 200 k to 450 k triangle hulls
  without our own LOD work. It is three weeks old, mesh shaders misbehave on AMD, and nobody has shown it with a fleet.
- **Lower render CPU per ship.** We measured about 30 us and 27 draw calls a ship in Godot at the time of the M4 study. Wicked
  batches instances, but its per-instance CPU cost at 500 to 1 000 objects is unknown.
- **Nebulae from the volumetric cloud system.** It is built as a sky layer around a planet. Whether it can render free-floating
  volumes is unverified.
- **Fewer Metal load stalls.** Wicked precompiles to Metal IR, but the M1's 81 to 89 s cold start was Apple's backend compile
  (`docs/research-notes.md:709-712`), which any engine pays unless it ships or warms pipeline state.
- **HDR output** on all three OSes. Wicked has it; whether Godot 4.8 does is unverified here.

## 4. Losses and risks

- **macOS.** The Metal backend is written against Metal 4 (`MTL4::` types throughout `wiGraphicsDevice_Metal.cpp`), which
  means macOS 26 or later on Apple silicon; our preset's floor is macOS 11 (`export_presets.cfg:113`). The backend first
  shipped on 2026-01-18. Still open in the author's status table: sparse resources crash, geometry and tessellation shaders,
  multi draw indirect, per-draw VRS, some audio features. Wicked's own CI only builds on `macos-15`; it does not run anything.
- **Linux on AMD.** Open issues: freeze and crash on startup on RADV (#1559, an RX 6750 XT, still failing after a fix
  attempt), MSAA crash on Vulkan (#1557), DDGI broken (#1635), video decode on AMD (#1808), three Wayland editor issues. Our
  main machine is an RX 6950 XT on RADV.
- **Old hardware.** The R9 280X machine has no ray tracing and no mesh shaders. Whether Wicked's Vulkan 1.3 backend starts on
  it at all is unverified.
- **Tests and CI.** There is no headless mode, no unit-test harness and no equivalent of GUT. GitHub's runners have no GPU, so
  every test that touches the engine would need a software Vulkan device (lavapipe) or a rewrite as pure logic. Our rules (CI
  green on three OSes every push, no skipped tests, local CI before push) assume a headless engine.
- **UI, input, console, settings.** `wi::gui` covers an editor's panels, not a game HUD with a campaign front end. The input
  map, rebinding, the debug console with its 296-line command list (`info.md`) and `SettingsSchema` would be rebuilt on thinner
  parts, or on ImGui.
- **Two-language rule breaks.** Today it is Rust for per-tick work and typed GDScript for the rest. Wicked makes it Rust plus
  C++ plus possibly Lua, with a hand-written C ABI between Rust and C++ in place of gdext.
- **Windows builds from Linux.** Godot cross-exports the Windows zip here and Proton smoke-tests it. Wicked's Windows build
  is a Visual Studio solution or MSVC CMake with DX12; cross-compiling it from Linux is unverified.
- **One maintainer.** 88 % of all commits are one person's. The 2026 releases follow his interests (terrain, grass, ocean,
  iOS), none of which we need. A fork we maintain alone is the realistic fallback.
- **No stability promise.** 0.x versioning, monthly rolling releases, a major Vulkan rewrite in February 2026 followed by a
  "critical Vulkan renderer fixes" release six days later.
- **GPL.** MIT is compatible. Check the bundled third-party pieces before shipping: Apple's `libmetalirconverter.dylib` must
  stay a build-time tool, never part of the DMG (terms unverified).
- **Agent productivity.** This project is written by agents. Godot's API is in every model's training data in depth; Wicked's
  is one Markdown file and the source.

## 5. Our recorded Godot pains, mapped

| Pain | Where recorded | Wicked | Inside Godot |
|---|---|---|---|
| Per-ship node cost: 108 nodes a Starfury, rebase and body sync walk them all | `docs/history/research/scaling-to-500-ships.md:78-84` | **Fixed** (ECS) | Fixable and largely done: node diet, pools, far dots in one multimesh (`docs/architecture/rendering.md:17`) |
| Spawning builds nodes and hitches (0.46 to 1.87 s launch tick) | `docs/history/research/m9-perf-analysis.md:42`; `docs/architecture/combat.md:14` | Mostly fixed (entity creation is cheap; mesh and body creation still cost) | Fixed by pooling at load (decision D22) |
| Main thread is the wall; plume pass 10.1 ms for 25 sets | m10.5 `experiments.md` §1 | Not fixed by the engine: it is our code | Being fixed: the plume kernel task in M9.6 (T09, moves the per-plume pass into Rust) |
| GDScript glue slow under CPU contention | `docs/history/research/m9-perf-analysis.md:28-30,54` | **Fixed** (C++), at the price of the rewrite | Fixable: move the stage native, as done before |
| Render thread crashed on 4.7.2 on the M1 (`free_rid` errors, SIGSEGV) | `docs/research-notes.md:712-713` | Not applicable (different design); own Metal risks instead | 4.8: no crash in any oscar run, +10 to +27 % (m10.5 `experiments.md` §2); the render thread task in M9.6 (T07, adds the setting and measures) |
| Cold Metal shader cache: first frame 89 s, Play 81 s on the M1; no way to compile pipelines while frames continue | `docs/research-notes.md:687-716` | **Not fixed** with any confidence (Apple's backend compile; unverified) | Partly: warm-up at load; the cache persists after first launch |
| Forward+ always builds SDFGI compute pipelines; D3D12 crash under Proton 10 | `docs/research-notes.md:353-361` | Fixed in the sense that the bug is Godot's; Wicked under Proton is untested | Worked around: Vulkan default on Windows, pinned Proton build |
| Headless import caches an empty shader when includes are engine built-ins | `docs/research-notes.md:142-143`; `docs/architecture/rendering.md:132` | Fixed (no import cache) but there is no headless at all | Worked around (`RuntimeShader`) |
| Import cache: slow first import (8 min 27 s on the M1), a shared resource agents must lock | `docs/research-notes.md:81,646` | Fixed (no import step; we would write our own loaders) | Tolerable with the lock script and CI caches |
| Jolt is not cross-platform deterministic in Godot's build | `docs/architecture/platforms.md:17`; `docs/history/research/m9-parity-libm.md:126` | **Fixable** (Jolt compiled in-tree; the flag is ours; not on by default, unverified) | Fixable only with our own Godot build, which M9.6 ruled out of scope |
| Jolt upgrade inside an engine bump shifts contacts; 9 parity recordings re-recorded | `docs/research/m9.6-jolt-drift.md:70`; `docs/milestones/m9.6-godot-4-8.md:31` | **Not fixed**: Wicked moved to Jolt 5.6.0 in August 2026 the same way | Inherent to any Jolt bump |
| gdext lags the engine: no `api-4-8`, a start-up panic on 4.8 | `docs/research/godot-4-8-evaluation.md:123,139`; `native/Cargo.toml:15-17` | Fixed (no binding layer), replaced by a C ABI we write and keep in step ourselves | Worked around (`api-custom`) |
| Upgrade churn: exit-time `PREDELETE` crashes, a menu test, the shuttle's LOD chain, Alt+Enter | `docs/milestones/m9.6-godot-4-8.md:43-46`; `docs/research/godot-4-8-evaluation.md:17,124` | **Worse**: breaking changes monthly with no migration notes | One 13-task milestone a year or so |
| Engine bug: a multimesh's uniform set left pointing at a freed buffer with motion vectors on | `docs/milestones/m7-babylon-5-station.md:2832` | Different bugs, fewer eyes on them | Worked around |
| Jolt's 500 m/s default cap and float32 force a floating origin | `docs/architecture/foundations.md:44`; `docs/research-notes.md:103` | **Not fixed** (same Jolt, same float32) | Already solved by `WorldFrame` |
| No virtual geometry for M30's hull counts | m10.5 `engines.md`, section (a) | **Maybe** (cluster LOD, new, AMD mesh shader bug) | LODs, impostors, compute-filled MultiMesh (planned M10.5 work) |
| CI asset bakes need 6 to 7 GB each on a 16 GB runner | `.github/workflows/ci.yml:31,49` | Not fixed: this is procgen, not the engine | Already managed by the build scheduler |

Count: of 17 recorded pains, Wicked clearly fixes 4, fixes 3 more by replacing them with a comparable burden of its own,
leaves 6 untouched or worse, and 4 are uncertain. Twelve of the 17 are already fixed or worked around inside Godot.

## 6. Migration cost

Sizes measured today from `git ls-files`, vendored add-ons excluded.

| Part | Size | Fate |
|---|---|---|
| Rust core (`native/`) | 151 files, 53 700 lines, 451 tests. 31 files (7 800 lines) import nothing from `godot`; per the M10.5 survey about 37 300 lines use only `godot::builtin` maths types and about 15 900 are engine-facing shells | Kernels **port**: swap `Vector3`/`Basis` for a maths crate and prove bit-identical results against `tests/fixtures/` (197 files). Shells **rewritten** as a C ABI plus C++ callers |
| Procgen (`tools/procgen`) | 372 files, 86 900 lines of Python; 2 108 Python tests repo-wide | Generators **stay**. Writers change: Godot `.tres` materials (142 in `assets/`), `.import` sidecars and streamed-texture settings become Wicked materials and DDS or KTX output |
| Data | 51 files, 46 of them JSON (missions, capitals, dialog, factions) | **Stays** |
| Game GDScript (`src/`) | 729 files, about 120 000 lines; `get_tree`/`add_child` in 164 files, `DebugConsole` in 115, `RigidBody3D` in 34, `MultiMesh` in 25, `Input` in 29 | **Rewritten** in C++ (or Lua) |
| HUD, UI, front end, console | 11 800 lines inside the above; 24 `Control` scripts | **Rewritten** on `wi::gui` or ImGui, including a layout system we do not have to own today |
| GUT tests | 749 files, 131 000 lines, 5 836 test functions | **Rewritten** on a harness we would first have to build, including a headless path |
| Shaders | 30 files, 1 847 lines of Godot shading language; the vendored `lens_effects` compositor add-on | **Rewritten** in HLSL as per-pass pipeline state sets |
| Scenes | 22 `.tscn` | Rewritten as code (small) |
| CI, scripts, export | 2 workflows (7 jobs), 152 files in `scripts/`, 3 export presets, the `scs_export` add-on, AppImage, zip and DMG packaging, Proton and distro smokes | **Redone** |
| Docs | 403 files under `docs/`, architecture written in Godot terms | Rewritten where they name engine types |

**Effort.** The M10.5 survey put a full engine switch at 200 to 400 PR-sized tasks before the game is back where it is today
(`origin/m10.5:docs/research/m10.5/engines.md`, confidence 50 % on the range). Wicked sits in the upper half of that range:
unlike Bevy the kernels do not drop in, and unlike any mainstream engine we would first build the test harness, the headless
mode, the input map and much of the UI toolkit. At 30 to 50 tasks a milestone that is **6 to 12 milestone-equivalents** with
no new gameplay, against 13 tasks for the whole Godot 4.8 move. My confidence in the range is low; my confidence that it is
more than five milestones is high.

## 7. Spike plan (no code now)

**Step 0, one day, look only.** Download the prebuilt Wicked editor, import one capital (an Omega) and a Starfury as GLB,
and capture the same three framings as the 4.8 evaluation with raster, RT shadows and reflections, and the path tracer. Run
it on the RX 6950 XT (RADV) and the M1. The maintainer judges the pictures `(H)`. If the RT picture is not clearly better
than Godot's, or the editor does not start cleanly on RADV, stop here.

**Steps 1 to 5, five working days in a scratch directory outside the repo, only if step 0 passes.**

1. **Starts everywhere (0.5 day).** Build the Linux template and run it on the RX 6950 XT, the R9 280X and under Proton;
   the Windows template on the RTX 3060; the macOS template on the M1. Record start-up errors and cold and warm load times.
2. **Fleet scene (2 days).** Our procgen meshes and maps: one Omega, one Nova, then 100, 300 and 1 000 fighters as instances
   and 2 000 bolts, camera matched to Godot's capital scene and the battle 100 and 300 layouts. Measure frame time median and
   p95, GPU ms, main-thread ms, draw calls and VRAM, with RT off (like for like) and on, against Godot 4.8 with the render
   thread and the plume kernel in.
3. **Kernels through a C ABI (1 day).** Export one kernel (the flight step) from `scs_native` without gdext, call it from a
   Wicked application, and replay a parity recording. It must match bit for bit, with 1 and 6 threads.
4. **Headless on CI (1 day).** Run a Wicked application with lavapipe on a GitHub Linux runner and on Windows and macOS
   runners, with a test that loads a scene, steps 600 ticks and asserts a value. Check which macOS image can run Metal 4.
5. **One screen (0.5 day).** The target readout and three console commands in `wi::gui`, with pad and keyboard, to price the
   UI.

**Go only if all hold:**

- Starts and runs the fleet scene without errors on all four machines and under Proton.
- With RT off, main-thread frame time at 300 and 1 000 ships is at least 2x better than Godot 4.8's, or the scene shows that
  cluster LOD draws M30-scale hull counts that Godot cannot.
- With RT on, 60 fps at 1080p on the RX 6950 XT in the capital scene, and the maintainer judges the look clearly better `(H)`.
- The kernel replay is bit-identical on Linux and Windows.
- A headless test passes on all three CI operating systems.
- The M1 cold start is no worse than Godot 4.8's.

**No-go if any one fails.** In that case keep the measurements, and port the ideas instead (section 8).

## 8. Cheaper alternatives inside Godot

Ordered by gain for cost. Most of the look gain is available without leaving the engine, because the GPU has room: under 1 ms
of a 16.7 ms frame on the RX 6950 XT.

1. **Finish what M9.6 already holds.** The plume kernel (10 ms in the capital scene), the separate render thread (+10 to
   +27 %), texture streaming (VRAM down 12 to 48 %), idle cores and LTO. This addresses motivation 2 directly.
2. **Custom passes with `CompositorEffect` and `RenderingDevice`.** We already run two (lens flare, motion blur). Add a
   ray-marched nebula pass, better bloom and a volumetric explosion pass. Wicked's shaders are MIT, so its volumetric cloud
   and light-scattering HLSL can be read and ported with attribution in `docs/third-party.md`.
3. **Godot's volumetric fog and `FogVolume` with fog shaders** for nebulae and blast clouds. Zero uses today; cheap to try.
4. **Screen-space contact shadows from 4.8**, already prototyped as the one feature that visibly changes our hulls at
   +0.17 ms (`docs/research/godot-4-8-evaluation.md:18`), plus a reflection probe or SSR for hull reflections.
5. **Drive the servers directly.** Far and mid-range ships as `RenderingServer` instances and MultiMesh rows written from
   the Rust core, with no node per ship. This captures most of what an ECS would give, inside the engine.
6. **Offline path tracing for stills and trailers.** Procgen already writes the meshes; render them in an external path
   tracer for box art and cinematic plates. No engine change.
7. **A headless simulator on the Rust core** (the M10.5 survey's top-ranked supplement) for large-battle and balance work.
8. **Watch upstream for hardware ray tracing in Godot's renderer** (status in 4.8 unverified). If it lands, the main reason
   to look at Wicked goes away.
9. **A Godot fork or custom build** only for one thing no setting reaches: Jolt's cross-platform determinism flag. M9.6
   ruled a custom build out of scope, and nothing here argues for reversing that.
10. **Redot or another Godot fork:** no gain; it trails upstream.

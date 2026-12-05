# M10.5-T12: other engines, and supplements beside Godot

Survey, 2026-12-05. Research only. This updates `docs/research/scaling-to-500-ships.md` §3 and §4 (written 2026-11-03, M4) for
M30's load (hundreds of capital ships and 1 000+ fighters in one battle) and does not repeat what is unchanged there: the GPL
analysis of §3.2, the per-engine notes on id Tech, Torque3D, Cocos and Banshee (all still out), and §3.5's "the brains and
the honest physics are ours".

## What changed since the M4 study

| Fact | M4 study (2026-11-03) | Today | Effect on a switch |
|---|---|---|---|
| Gaussian splats | GDGS fork, 12 400 lines, the strongest lock-in | removed (M4-T31, Q29); every hull is a textured mesh | the lock-in is gone: every engine renders our meshes |
| Native core | 408 lines of Rust | 53 100 lines, 442 Rust tests; 37 300 lines in files that use only `godot::builtin` maths types (`Vector3`, `Basis`), 15 900 in the engine-facing shells | most of the sim is engine-free Rust: reusable by a Rust engine, and by a headless simulator (S1) |
| GDScript game | 178 files, 27 300 lines | 565 files, 108 900 lines | four times the rewrite |
| GUT tests | 175 files, 39 000 lines | 672 files, 128 200 lines | four times the rewrite |
| Python procgen | 14 200 lines | 93 000 lines (generators, refview, fidelity harness) | stays in any engine; only importers change |
| Goal | 500 ships, 100 to 150 at full fidelity | M30: hundreds of capitals, 1 000+ fighters; capital budgets 2 to 3x | the render side (triangles, instances) matters more than in M4 |

Switch cost, re-estimated: M4 said 60 to 120 PR-sized tasks at 27 300 lines of GDScript. The game layer is now four times
larger (missions framework, campaign screens, HUD, cockpit, capital systems, console with every command in `info.md`), so
**200 to 400 tasks** before a new engine is back where Godot is today (confidence 50 % on the range; the direction is not in
doubt). The Rust core cuts this only for a Rust engine, and only for the sim.

## (a) A full switch, re-examined

What would actually move M30: the sim is already data rows in Rust (any engine runs it at the same speed); fighters in physics
are T07's question in any engine; **the open problem is drawing** several hundred 200 k to 450 k triangle hulls plus 1 000+
fighters. Only an engine with shipped virtual geometry solves that without LOD and impostor work of our own.

| # | Engine (today) | Licence, GPL-3.0 | Linux | What it would buy for M30 | What the switch costs us | Verdict (M4 confidence → now) |
|---|---|---|---|---|---|---|
| G | **Godot 4.7.2**; 4.8 beta 5 on 2026-11-24, rc1 out, stable "Q4 2026" ([beta 5](https://www.linuxcompatible.org/story/godot-48-beta-5-releases-as-likely-final-beta-before-stable/), [release policy](https://docs.godotengine.org/en/latest/about/release_policy.html)) | MIT, fine | yes | mesh LOD, visibility ranges, MultiMesh with a GPU-writable buffer, compute, 4.8 texture streaming (T02); no virtual geometry in the engine | nothing | **stay** (85 % → 90 %) |
| E1 | **Bevy 0.20** (2026-10-08; 227 contributors, 817 PRs; Solari path tracer, BSN scenes, WESL shaders) ([0.20](https://bevy.org/news/bevy-0-20/), [migration guide](https://bevy.org/learn/migration-guides/0-19-to-0-20/)) | MIT or Apache-2.0, fine | yes, no editor | ECS and parallel systems (we have this in `native/`); virtual geometry exists but is an experimental `meshlet` feature, opaque materials only ([docs](https://docs.rs/bevy/latest/bevy/pbr/experimental/meshlet/struct.MeshletMesh.html)); mesh-shader pipelines aimed at 0.21 with meshlet rendering left to later PRs ([PR #25627](https://github.com/bevyengine/bevy/pull/25627)) | the only engine where the 37 k lines of kernels port almost unchanged (swap `godot::builtin` for `glam`); 109 k lines of GDScript and 128 k of tests rewritten in Rust; hull shader to WGSL/WESL; API breaks every release | **watch** (25 % → 20 %: reuse up, rewrite up more) |
| E2 | **Unreal 5.8** (2026-06-17; "the last planned major UE5 release", UE6 in work) ([announcement](https://forums.unrealengine.com/t/unreal-engine-5-8-released/2729274)) | EULA forbids GPL code with the engine: **incompatible** (§3.2) | yes | Nanite (and Nanite foliage, 5.7) and Mass Entity are exactly M30's two problems | relicense the game; full C++ rewrite; UE6 migration ahead | **skip** (5 % → 5 %) |
| E3 | **Unity 6.x**: ECS packages became core packages from 6.4; 6.6 aligns `EntityId` across GameObjects and Entities ([ECS status for 6.6](https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480)) | proprietary runtime: **incompatible** | yes | DOTS + Entities Graphics: built for thousands of agents | relicense; full C# rewrite | **skip** (5 % → 5 %) |
| E4 | **Flax** | source-available EULA with royalty (§3.2; not re-checked today) | yes | job system, C++/C# | relicense; full rewrite | **skip** |
| E5 | **Stride 4.4.3** (4.4.0 on 2026-10-09, 4.4.3 on 2026-11-17) ([release notes](https://doc.stride3d.net/latest/en/releasenotes/)) | MIT, fine | runtime yes; Game Studio still Windows (Proton "not as solid"); only the launcher has moved to Avalonia | Bepu v2 physics, `Dispatcher` loops; no virtual geometry | full C# rewrite; editor rule bent | **skip** (20 % → 10 %) |
| E6 | **O3DE 26.10** (2026-11-20: Qt 6 editor, initial Wayland, PhysX 4 removed for PhysX 5) ([linuxiac](https://linuxiac.com/?p=223973), [notes](https://docs.o3de.org/docs/release-notes/)) | Apache-2.0 or MIT, fine | yes, improving | jobs, Atom with custom passes; no virtual geometry | heaviest engine to build and learn; full C++/Lua rewrite | **skip** (15 % → 10 %) |
| E13 | **Fyrox 1.0** (Rust, late March 2026; 1.0.1 since; editor FyroxEd) ([1.0 post](https://fyrox.rs/blog/post/fyrox-game-engine-1-0-0/)) | MIT, fine | yes | a Rust engine with an editor and a stable API from 1.0; renderer back end and its scale for M30 not verified | kernels reuse as in Bevy; everything else rewritten; one main developer, "new major features on hold for a few months" | **skip** (new; Bevy is the better Rust bet) |
| E14 | **Wicked Engine** 0.72.x (C++, MIT; DX12 and Vulkan; GPU-driven visibility buffer with meshlets since 2024) ([2024 graphics post](https://wickedengine.net/2024/12/wicked-engines-graphics-in-2024), [releases](https://github.com/turanszkij/WickedEngine/releases)) | MIT, fine | yes, "less mature than Windows" | the most modern open renderer on the list for many meshes | C++ rewrite of everything; essentially one developer; Linux second-class | **skip** (new; read its renderer for ideas) |
| E15 | **Redot** 26.1 LTS (MIT Godot fork, Jan 2026) ([repo](https://github.com/Redot-Engine/redot-engine)) | MIT, fine | yes | nothing Godot lacks | a cheap switch with no gain; trails upstream | **skip** |
| E12 | **Own engine** (Rust, wgpu or ash) | MIT/Apache parts, fine | yes | a renderer shaped for M30 (GPU-driven, instanced impostors, our hull shader) | Bevy's cost plus scene, UI, audio, input, console | **skip** (10 % → 10 %) |

**Reading it.** The licence wall is unchanged: the two engines that ship M30's answers (Unreal's Nanite and Mass, Unity's
DOTS) cannot carry a GPL-3.0 game. Losing the splat lock-in helps every engine a little; quadrupling the GDScript game and
tests hurts every engine a lot. Bevy remains the only credible alternative and now has the strongest reuse story (the core is
already Rust), but its virtual geometry is experimental and opaque-only, so it would not draw M30 for free either: we would
still build LODs, impostors and instancing, in a younger engine. Nothing in the table changes the 2026-11-03 conclusion.

## (b) Supplements beside Godot

| # | Supplement | What it does | Effort | Risk | Payoff | Licence |
|---|---|---|---|---|---|---|
| S1 | **Headless Rust simulator** from `native/`'s kernels | A binary (`scs_sim`) that loads a scenario, runs the rows, brains, bolts, tier and capital guns with no engine, and writes a stream (poses, beams, hits, deaths) or a balance summary | medium: 4 to 7 tasks | medium: drift from the in-game result | **high**: T08's recorded far battle, balance runs, faster tests | ours (GPL-3.0); crates already in `third-party.md` |
| S2 | **Offline mesh tool in Rust** (`meshopt` crate, meshoptimizer's `clusterlod.h`, gltfpack) called by `tools/procgen` | Faster decimation for 2 to 3x budgets, vertex-cache order, meshlets and cluster bounds | low to medium: 1 to 3 tasks | low | medium; high if `core/decimate.py` is too slow at 450 k | MIT |
| S3 | **Impostor baker** | Octahedral atlases (albedo, normal, depth) per hull for mid-range capitals (T09) | low to medium | low | high for M30's mid range | ours |
| S4 | **Separate renderer or process** for the distant battle | Another process draws the far fleets and Godot composites its image | high | high | low | - |
| S5 | **Reduced-rate far layer** inside Godot | Far ships drawn into a layer refreshed at 10 to 30 Hz and composited behind the near scene | medium | medium (parallax, depth) | medium | ours |
| S6 | **Blender headless** as the baker or LOD tool | `blender -b --python` scripts | medium | medium | low (S2 and S3 cover it) | GPL-2.0-or-later app; its output is ours |

### S1: the headless simulator, in detail

Why it is cheap now: the kernels (`kernels.rs`, `brain*.rs`, `bolt_kernels.rs`, `tier.rs`, `capital_gun_kernels.rs`,
`turret_kernels.rs`, `mine_kernels.rs` and their rows) already run without the engine: the 442 `cargo test`s run them so,
and `test_the_kernels_hold_no_engine_type` keeps it that way. They import only gdext's `Vector3` and `Basis`, which are
plain Rust structs.

Shape (a proposal for T05, not a design):
1. Split `native/` into a Cargo workspace: `scs_core` (the kernels and rows, no gdext dependency; the two maths types behind a
   small alias module, gdext's own or `glam`'s, chosen so results stay bit-identical), `scs_native` (today's cdylib, the
   shells), and `scs_sim` (the binary). The kernel guard test moves to `scs_core` and becomes a compile-time fact.
2. Scenario input as JSON written by the GDScript side (a `sim export` console command dumping the rows at a tick), so the
   headless run starts from a real game state; output as a compact binary stream for T08 and a JSON summary for balance.
3. Parity: the same seeded scenario run in Godot and in `scs_sim` agrees within the tolerances already used for the native
   parity fixtures (`tests/fixtures/`); a mismatch fails CI.

What it cannot do alone: near bodies use Jolt, so near fights (rams, docking, bays) are not reproduced headless until T07
moves fighters out of Jolt (with `parry3d`, `plugins.md` P14). The far tier, capital gunnery, bolts and brains are enough for
T08's recorded far battle and for most balance questions. GDScript rules that resolve events (damage, deaths, mission
triggers) must either move into Rust or be mirrored, which is the drift risk; start with the far battle, where the rules
are already statistical.

Payoff: `--balance` long fights run in seconds instead of minutes, many seeds in parallel; T08 records a 500-ship (or 2 000)
battle once and Godot replays it; later, the "battle director" can be tuned offline against recorded runs.

### S3: where to bake impostors

Ranked: (1) Godot itself on the GPU, driven by `--console-exec` (a SubViewport rendering each hull from octahedral directions
through the real hull shader): exact look, needs a window, runs on the maintainer's machine as an asset step; (2)
`tools/procgen` with `core/raster.py` and the far mesh: CI-friendly and deterministic, approximate shading; (3) Blender
headless (S6): no maintained command-line impostor add-on exists, so it is (2)'s work in a heavier tool. `plugins.md` P3
gives the shader.

### S4: why a separate renderer loses

A second process (wgpu, Bevy, or a custom Vulkan renderer) drawing the far battle needs the image and its depth shared into
Godot every frame. Godot's `RenderingDevice` wraps native textures of its own device, not memory imported from another
process, so this needs an engine patch; it costs a frame of latency, a second GPU context on oscar's 3 GB, and a second
renderer to maintain. Everything it would draw, T09's compute-filled MultiMesh and impostors draw inside Godot. Skip.

### S5: a reduced-rate far layer

Ships beyond a range (say 20 km) move a fraction of a pixel per frame; drawing them every second or third frame into a
layer composited behind the near scene halves their cost. Godot can do this with a second camera and a SubViewport updated
on demand; the hard parts are parallax when the player turns fast and depth against near objects. An experiment for T05's
list, after T09 shows what the far layer costs once instanced.

## Ranked recommendation

1. **Stay in Godot** (90 %). The switch now costs 200 to 400 tasks, the engines that solve M30's drawing are licence-blocked,
   and the one viable alternative (Bevy) would draw M30 with the same LOD and impostor work we must do anyway.
2. **S1, the headless simulator**, as the engine of T08's recorded battle and of faster balance runs. Highest payoff per task
   on either list.
3. **S3, an impostor baker in Godot on the GPU** (or in procgen, maintainer's choice), feeding T09.
4. **S2, a Rust mesh tool** only if `core/decimate.py` cannot meet 2 to 3x budgets in reasonable build time.
5. **S5** as a later experiment. **Skip** S4 and S6.

What would reopen a switch: T01, T06 and T09 showing Godot's own per-instance cost (scene culling, draw submission, the
renderer's CPU side) as the wall at M30 counts after instancing and impostors. Then Bevy (or an own renderer, E12) is the
candidate, the core ports nearly as is, and the decision is about the 109 k lines of GDScript.

## Questions for the maintainer

1. M30: may far fleets be recorded or resolved statistically (T08, the battle director), with full simulation only near the
   player? This sets how much of S1 is needed.
2. May `native/` become a Cargo workspace (`scs_core`, `scs_native`, `scs_sim`)? It changes `docs/architecture.md` §17.13's
   layout and adds a binary to CI.
3. May balance tests run in `scs_sim` instead of Godot, with a parity check against a Godot run per scenario?
4. Impostors baked in Godot on the GPU (exact, needs a window, not CI) or in `tools/procgen` (CI, approximate)?
5. Is an engine switch off the table unless T01 to T10 show Godot's renderer as the wall?

## Sources

- Godot: [4.8 beta 5](https://www.linuxcompatible.org/story/godot-48-beta-5-releases-as-likely-final-beta-before-stable/), [4.8 rc1](https://www.warp2search.net/story/godot-48-rc-1-ships-with-editor-rework-and-new-features-stable-release-expected-q4-2026/), [release policy](https://docs.godotengine.org/en/latest/about/release_policy.html), [Texture2DRD](https://docs.godotengine.org/en/stable/classes/class_texture2drd.html)
- Bevy: [0.20](https://bevy.org/news/bevy-0-20/), [0.19](https://bevy.org/news/bevy-0-19/), [meshlet docs](https://docs.rs/bevy/latest/bevy/pbr/experimental/meshlet/struct.MeshletMesh.html), [mesh shader PR](https://github.com/bevyengine/bevy/pull/25627)
- Unreal: [5.8](https://forums.unrealengine.com/t/unreal-engine-5-8-released/2729274), [5.7](https://www.unrealengine.com/news/unreal-engine-5-7-is-now-available)
- Unity: [ECS status for 6.6](https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480), [ECS status Dec 2025](https://discussions.unity.com/t/ecs-development-status-december-2025/1699284/1)
- Stride: [release notes](https://doc.stride3d.net/latest/en/releasenotes/), [Avalonia rewrite](https://opencollective.com/editor-rewrite-avalonia)
- O3DE: [26.10 coverage](https://linuxiac.com/?p=223973), [release notes](https://docs.o3de.org/docs/release-notes/), [26.05](https://docs.o3de.org/docs/release-notes/2605-0-release-notes/)
- Fyrox: [1.0.0](https://fyrox.rs/blog/post/fyrox-game-engine-1-0-0/); Wicked Engine: [graphics 2024](https://wickedengine.net/2024/12/wicked-engines-graphics-in-2024); Redot: [repo](https://github.com/Redot-Engine/redot-engine)
- Tools: [meshoptimizer](https://github.com/zeux/meshoptimizer), [`meshopt` crate](https://docs.rs/crate/meshopt/latest), [`parry3d`](https://docs.rs/crate/parry3d/latest), [Blender command line](https://docs.blender.org/manual/en/4.5/advanced/command_line/arguments.html), [Impostor Baker add-on thread](https://blenderartists.org/t/impostor-baker-add-on/1209475)

# M10.5-T11: Godot plugins and GDExtensions that could help

Survey, 2026-12-05. Research only: nothing was installed or run (T03 does Godotite hands-on, T02 does 4.8). Facts are from the
projects' own pages on the date above; "not stated" means the project's pages do not say. Fit is judged against how the game
works today: hulls are textured polygon meshes that move and spin, capitals are built from many small boxes (which is why
`tools/procgen/core/far_mesh.py` exists: Godot's importer LODs cannot thin them), one custom hull shader, a Rust/gdext core
that owns flight, brains, bolts and the far tier as rows, and Jolt for near bodies.

Licence rule (`docs/third-party.md`): MIT, Apache-2.0, BSD, Zlib and MPL-2.0 combine with GPL-3.0. "Proprietary" or
"custom, free with credit" does not.

## Summary table

| # | Tool | What it does | Licence | Godot | Last activity | Fit with our code | Effort | Verdict |
|---|---|---|---|---|---|---|---|---|
| P1 | [Godotite](https://github.com/Arkaein/godotite) (Arkaein) | Nanite-style cluster hierarchy baked from a mesh; a `GodotiteLOD` node picks the cut on the CPU each frame and shows or hides one RenderingServer instance per cluster | MIT | 4.5+, tested 4.5.1 and 4.7.2 | v0.9.0, first public release, Oct 2026 ([release](https://github.com/Arkaein/godotite/releases/tag/v0.9.0)) | Built for one huge **static** mesh (cliffs, caves). Moving hulls mean moving every cluster instance; hundreds of capitals mean tens of thousands of cluster draws. Building needs the .NET editor | T03 measures it | **watch** (T03 decides; hero capital only) |
| P2 | [lodcells](https://github.com/Guilhem-Bonnet/lodcells) | Rust core + gdext 0.5 + GDScript: discrete LOD per spatial cell, one MultiMesh per mesh, level and cell | MIT or Apache-2.0 | 4.7 | 13 commits, last 2026-10-29, 0 stars | Same stack as ours (gdext 0.5); but cells are for static scatter, not ships | low to read | **watch** (read its MultiMesh-per-level code for T09) |
| P3 | [godot-imposter](https://github.com/zhangjt93/godot-imposter) (zhangjt93) | Port of wojtekpil's octahedral impostors to Godot 4: editor bake button, impostor shader | MIT | verified on 4.5-beta5 only | 23 commits, no releases | Editor-only bake; resets a rotated node's transform. Useful as the **shader reference** for T09's atlases, not as our baker | low | **try** (shader only, in T09) |
| P4 | [Octahedral Impostor LOD](https://godotengine.org/asset-library/asset/5528) (hdrsniped) | Viewport "Bake Selected" for impostors | listed as proprietary / custom | 4.0 | Asset Library | Licence not GPL-compatible | - | **skip** |
| P5 | [wojtekpil/Godot-Octahedral-Impostors](https://github.com/wojtekpil/Godot-Octahedral-Impostors), [SIsilicon's](https://github.com/SIsilicon/Godot-Octahedral-Impostors) | The original (Godot 3.2) and a WIP rewrite | MIT | 3.x / not stated | old | Reference reading for the maths only | - | **skip** (P3 supersedes) |
| P6 | Godot built-ins: [mesh LOD](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html), [visibility ranges (HLOD)](https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html), [occlusion culling](https://docs.godotengine.org/en/stable/tutorials/3d/occlusion_culling.html) | Importer LODs (meshoptimizer), fade/hide by distance, CPU raster occluders (Embree) | MIT | 4.7 | engine | LOD fails on box-built capitals (far_mesh.py's reason). Visibility ranges work today. Occluders are static, and space has few big static occluders; the station and a docked capital are the only candidates | none | **use** (already; occluders: skip) |
| P7 | Engine API for GPU-driven work: `RenderingServer.multimesh_get_buffer_rd_rid`, [`Texture2DRD`](https://docs.godotengine.org/en/stable/classes/class_texture2drd.html), [Compositor effects](https://docs.godotengine.org/en/stable/tutorials/rendering/compositor.html), `RenderingDevice.draw_list_draw_indirect` | Lets a compute shader write a MultiMesh's instance buffer in place; share textures between compute and materials; insert passes | MIT | 4.3+ (verify each in the 4.7 class reference) | engine | Exactly T09's path: the core's far rows uploaded once, a compute pass culls, interpolates and writes the far MultiMesh. No plugin needed; reduz's GPU-driven renderer is only a [design gist](https://gist.github.com/reduz/c5769d0e705d8ab7ac187d63be0099b5), not shipped | medium (T09) | **use** in T09 |
| P8 | Compute boids samples: [Multarix/boids-compute-shader](https://github.com/multarix/boids-compute-shader) (MIT), [DevPoodle/godot-boids](https://github.com/DevPoodle/godot-boids) (40k boids before slowdown; may break on 4.3+ RD changes), [compute-shader-plus](https://github.com/DevPoodle/compute-shader-plus) helper, [Shmupo/GodotBoids](https://github.com/Shmupo/GodotBoids) (MultiMesh, 4.2) | GPU flocking examples | MIT (Multarix; others check) | 4.2 to 4.x | hobby repos | Good starting code for the "distant battle as visual-only GPU particles" idea kept for T05; none is a library to depend on | low to read | **watch** (copy ideas, not code, unless MIT-confirmed) |
| P9 | Godot's [Tracy](https://docs.godotengine.org/en/4.7/engine_details/development/profiling/tracy.html) and [Perfetto](https://docs.godotengine.org/en/stable/engine_details/development/profiling/perfetto.html) builds | `scons profiler=tracy profiler_path=...`; engine zones in a self-built template. Perfetto is aimed at Android; official Perfetto templates from 4.7 | Tracy BSD-3, Godot MIT | 4.6+ (docs pages from 4.6) | engine | Pairs with T06's from-source template: build it once with Tracy on, and the engine's frame, render and physics zones appear next to ours | low inside T06 | **try** (in T06) |
| P10 | [`tracy-client`](https://docs.rs/crate/tracy-client/0.18.4) / `tracing-tracy` in the native crate | Zones from Rust (per kernel, per rayon job) into the same Tracy capture | MIT or Apache-2.0 | n/a | 0.18.4 | Works with gdext only behind a cargo feature or cfg flag: unconditional init broke gdext's Linux hot-reload guard ([gdext #1230](https://github.com/godot-rust/gdext/issues/1230), closed with that workaround). [godot-bevy](https://docs.rs/crate/godot-bevy/0.10.0/source/src/profiling.rs) shows the pattern (`trace_tracy` feature, no-op macros when off) | low | **try** (feature `profiling`, off in release; a `docs/third-party.md` row) |
| P11 | [godot-bevy](https://docs.rs/crate/godot-bevy/latest) (bytemeadow) | Bevy ECS inside Godot through gdext; transform sync to nodes | MIT or Apache-2.0 | 0.11.0 (2026-03-08) on Bevy 0.18 and `godot` 0.4 | active in 2026 | We pin gdext 0.5.5; it lags a gdext minor. Our rows are already data-oriented; Bevy's scheduler would replace rayon and §17.13's one-tick-behind contract for no gain | high | **skip** |
| P12 | ECS GDExtensions: [Glecs](https://github.com/GsLogiMaker/godot-glecs) (Flecs bindings), [Vortaris ECS](https://store.godotengine.org/asset/asdf-studio/vortaris-ecs/) (4.7+, 0.1.3, 2026-08-11), [GECS](https://godotengine.org/asset-library/asset/3481) (GDScript) | ECS layers | MIT (Glecs, GECS; Vortaris not checked) | 4.x | early / small | Same as P11: the native core already is our ECS. GECS runs in GDScript, the opposite of the two-language rule | - | **skip** |
| P13 | [Rapier Physics for Godot](https://github.com/appsinacup/godot-rapier-physics) (appsinacup), [godot-rapier-3d](https://github.com/deltasiege/godot-rapier-3d) | Drop-in PhysicsServer3D on Rapier; SIMD/parallel build or a slower cross-platform deterministic build; 3D 0.8.34 (2026-06-15) | MIT (plugin), Apache-2.0 (Rapier) | 4.x | active mid-2026 | Replaces Jolt everywhere; our parity fixtures are Jolt recordings. T07 takes fighters out of physics altogether, which this does not do | high | **skip** as a server; see P14 |
| P14 | [`parry3d`](https://docs.rs/crate/parry3d/latest) (dimforge; Rapier's collision layer) | Pure-Rust shape queries: ray, sphere/convex/trimesh casts, contacts, BVH | Apache-2.0 | n/a (crate) | 0.30.2 | The missing piece for **T07** ("sphere and hull tests in Rust"): hull-vs-sphere and swept tests without writing a narrow phase. Engine-free, so it sits inside the kernel guard. Check its determinism across 1 and 6 threads (it is, given fixed inputs and no internal threading) | low to medium | **try** (T07) |
| P15 | [`meshopt`](https://docs.rs/crate/meshopt/latest) crate / meshoptimizer ([C library](https://github.com/zeux/meshoptimizer), now v1.x, with `clusterlod.h`) | Simplify, clusterize (meshlets), vertex cache and fetch order; `clusterlod.h` builds a Nanite-style DAG | MIT | n/a | active | Godot already runs meshoptimizer at import. For us the gain is **offline**: a second mesh set (high/low), vertex-cache ordering, cluster bounds for impostor or GPU culling. No maintained Python binding exposes simplify-with-attributes or clusterlod ([PyPI `meshoptimizer`](https://pypi.org/project/meshoptimizer/) covers cache/overdraw/fetch only); call it from a small Rust tool (engines.md S2) or keep `core/decimate.py` | low to medium | **try** offline (with S2 of engines.md) |
| P16 | [Debug Draw 3D](https://github.com/DmitriySalnikov/godot_debug_draw_3d) | Fast C++ immediate-mode lines, boxes, text | MIT | 4.4.1+ (1.7.3; 4.7 not stated) | 2025 | Handy for LOD and cull debugging in experiments; we have our own console overlays | low | **watch** |
| P17 | Large-world helpers: Godot [`precision=double` builds](https://docs.godotengine.org/en/stable/tutorials/physics/large_world_coordinates.html) | 64-bit positions in the engine | MIT | 4.x | engine | We already have a floating origin (`docs/research/m6-moving-frame.md`) and `UniversePos`. A double build doubles transform sizes everywhere and needs a matching gdext build | high | **skip** |
| P18 | Texture compression and streaming | BC/BPTC VRAM compression, Basis Universal, 4.8's `StreamedTexture2D` | MIT | 4.7 / 4.8 | engine | No plugin fills a gap here; 4.8 streaming is T02's subject. Tahiti (GCN 1) reads BC1 to BC7, so the low set should be BC-compressed, not lossless | none | **use** built-ins |

## Notes

**P1, Godotite, in more detail.** The README says: runtime LOD is CPU GDScript every frame, incremental, "usually free"; one
RenderingServer instance per cluster, shown or hidden; static meshes only (no skinning, no animation; whole-mesh transforms are
not addressed); no collision; "not in scope: virtual texturing, streaming, GPU-driven rendering"; meshes under about 130 000
triangles are "usually cheaper drawn as it is". Its demo: 13.8 M source triangles into 6 958 clusters over 13 levels, drawn as
0.53 to 0.63 M triangles in 70 to 97 draw calls. Consequences for us:
- Our capitals at 2x to 3x (200 k to 450 k) are just above its break-even, so the gain per hull is real but modest.
- Draw calls scale with hulls: 80 calls per capital times 200 capitals is 16 000 draws, worse than one mesh LOD per hull.
  Godotite fits **one or a few hero hulls** near the player (the station, a capital you fly along), not a fleet.
- A moving hull means a transform per visible cluster per frame; the error metric is screen-space, so a spinning hull also
  re-selects. T03 is measuring exactly this; this survey only adds the scale argument.
- Box-built capitals: cluster simplification locks cluster borders, and many small disconnected boxes simplify poorly (the
  same reason importer LODs failed, `far_mesh.py`). Expect the coarse levels to stall above their target. T03 should report
  triangles per level, not only frame time.
- The project's store page says most of the code was written with an AI model; MIT either way. Building needs the .NET
  editor (our toolchain pins the standard build), so a Godotite bake would run once in a scratch .NET editor, or be ported
  into `tools/procgen`.

**Impostors (P3 to P5) and who should bake them.** No Godot impostor plugin bakes from the command line, and none uses our
hull shader. Two bakers fit the project better than any plugin:
1. **In Godot, on the GPU, from the console** (`--console-exec`, the real renderer, a SubViewport aimed from the octahedral
   directions; albedo, normal and depth into an atlas). It renders through our real hull shader and lighting, so the
   impostor matches the near hull. It needs a window, so it is an asset step run on the maintainer's machine, not in CI.
2. **In `tools/procgen`** with the existing atlas rasteriser (`core/raster.py`) and the far mesh, writing albedo, normal and
   depth per view. Deterministic and CI-friendly, but its shading is an approximation of the hull shader.
P3's shader (MIT) is the reference for sampling and blending between views in either case. T09 chooses.

**GPU-driven far ships (P7).** Godot has no plugin for indirect or GPU-culled drawing, and does not need one for T09: a
compute shader can write a MultiMesh's own buffer (`multimesh_get_buffer_rd_rid`) and the CPU only sets the visible count.
Draw indirect exists on `RenderingDevice` for a fully custom pass but would bypass Godot's lighting and our material; keep it
for a later step only if the MultiMesh route stalls.

**Profiling (P9, P10).** The cheapest high-value item on this list: one Tracy timeline with the engine's zones (from a
`profiler=tracy` template, which T06 builds from source anyway) and the native core's zones (from `tracy-client` behind a
cargo feature). It answers T01's and T06's questions (is a frame lost in our core, in Jolt, in the scene tree, or in the
renderer) without guessing. Godot's docs do not say whether GDExtension zones appear automatically; the Rust client emits its
own, so they do. The Tracy server on Linux comes from a package manager or a source build; on Wayland it needs no flag (X11
needs `-DLEGACY=1`).

**What no plugin covers.** Nothing on the list simulates or culls ships; the low-attention tier, the battle director and
the recorded far battle (T08) stay ours. No plugin offers virtual textures; 4.8's streaming is the engine's answer.

## Recommendation

1. **Try now, small:** P10 + P9 (Tracy from the native core and a Tracy template in T06), P14 (`parry3d` in T07).
2. **Use in T09:** P7's engine API for the GPU-filled MultiMesh, P3's shader as the impostor reference, a baker of our own.
3. **Decide after T03:** P1 Godotite for hero hulls only, if T03's moving-hull numbers hold.
4. **Offline mesh work:** P15 meshoptimizer through a small Rust tool if `core/decimate.py` is too slow at 2x to 3x budgets.
5. **Skip:** ECS layers (P11, P12), Rapier as a server (P13), double precision (P17), the proprietary impostor baker (P4).

Questions for the maintainer:
- May the native crate gain a `profiling` cargo feature pulling in `tracy-client` (MIT or Apache-2.0), off in release builds?
- Impostors: baked in Godot on the GPU (exact look, needs a window, not CI), or in `tools/procgen` (CI, approximate)?
- If T03 favours Godotite: may one scratch .NET editor be installed to bake, or must the bake be ported into `tools/procgen`?

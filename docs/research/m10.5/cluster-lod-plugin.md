# M10.5-T17: a cluster LOD plugin in Rust (search and design)

Research and design, 2026-12-05. Nothing was installed, built or run. Facts come from each project's own pages and source,
checked through `gh` and crates.io on this date, and from the local Godotite clone
(`reports/scratch/godot48/godotite_src/godotite`, v0.9.0). "Not verified" means only a search result says it.

**Headline.** We found no Rust or GDExtension port of Godotite, and no cluster LOD plugin for Godot. The build half is solved
upstream: meshoptimizer's `clusterlod.h` (MIT, by meshoptimizer's author) builds a crack-free cluster DAG, and two Rust crates
expose it. So we **reuse** the build, **port** Godotite's runtime rules and tools, and **write** one new piece: a Godot node that
merges the chosen cut into **one index buffer per surface**. That gives one or two draws per hull instead of one per cluster,
it moves and spins like any `MeshInstance3D`, and the hull shader is untouched. The prototype would be about 2,500 to 3,000
lines of Rust; Godotite is about 11,600 lines of C# and GDScript.

## 1. Existing tools

| Project | Covers | Licence | Maturity (2026-12-05) | Fit | Verdict |
|---|---|---|---|---|---|
| [Godotite](https://github.com/Arkaein/godotite) (Arkaein / Matt Heinzen) | Build (C#, own simplifier, about 6,000 lines) + runtime (GDScript, one RenderingServer instance per cluster) + editor tools | MIT | v0.9.0 (2026-10-19), 19 stars, one author, LLM-assisted (its README says so) | The reference. Built for huge static meshes; clusters are 4,096 triangles or more; it says meshes under about 130k triangles are "usually cheaper drawn as is". Building needs the .NET editor | **Port the runtime rules and tools**; don't port its build |
| [meshoptimizer `clusterlod.h`](https://github.com/zeux/meshoptimizer/blob/v1.3/demo/clusterlod.h) (zeux) | Build only: `clodBuild` (clusters, groups, simplification with locked borders, errors and bounds), `clodBuildHierarchy` (a BVH per level for culling) | MIT | Part of meshoptimizer v1.3 (2026-09-25; 9,100 stars; very widely used). About 960 lines of C++ in `demo/`, "use as is or as a reference" | The proven algorithm. Clusters are GPU meshlets of **at most 256 triangles** (`clodDefaultConfig` asserts it). Clusters index the **original vertex buffer**, so every attribute carries over unchanged | **Reuse** (through one of the two crates below) |
| [`meshopt`](https://crates.io/crates/meshopt) 0.7.0 ([gwihlidal/meshopt-rs](https://github.com/gwihlidal/meshopt-rs)) | FFI to upstream C++; since [PR #86](https://github.com/gwihlidal/meshopt-rs/pull/86) (merged 2026-10-13, released in 0.7.0 on 2026-10-17) `clod_build`, `clod_build_hierarchy`, `clod_default_config` | MIT OR Apache-2.0 | 1.15 M downloads, 34 dependent crates including Bevy's `bevy_pbr` | Upstream code exactly. Needs a C++ compiler when it is built (the `cc` crate; fine on Linux and on Windows with MSVC). Its wrapper leaves out `simplify_dilate_borders` (we do not need it) | **First choice for v0** |
| [`meshoptimizer-rs`](https://crates.io/crates/meshoptimizer-rs) ([Tavrin](https://github.com/Tavrin/meshoptimizer-rs)) | Pure safe Rust port of meshoptimizer 1.3 with a `clusterlod` feature (`build_dag_into`, parallel group builds), plus extras not upstream: `clusterlod::cut` (reference cut selection, monotonicity checker) and `dag_format` (paged DAG files) | MIT | v0.2.20 (2026-11-21), created 2026-10-02, one author (490 commits), 3 stars, 1 dependent crate; claims byte-identical output to C++ 1.3 on its differential corpus, cluster LOD about 1.2x upstream's instruction count | No C++ toolchain; the cut module is a ready **test oracle**. But it is two months old, has one author, and pins `rayon = "=1.11.0"` under `parallel` (we pin `=1.12.0`) | **Watch, and use as a test oracle**. Swap it in for `meshopt` only if the prototype shows identical DAGs |
| [farthing](https://github.com/Azazel-Labs/farthing) (Azazel-Labs) | Pure-Rust asset optimiser: LOD chains, impostors, HLOD, and `build_cluster_dag` with `dag.select`; a CLI (`farthing clusters model.glb -o dag.json`) | MIT-0 | v0.23.0 (2026-11-30), created 2026-11-13, 23 releases in 3 weeks, 0 stars, one author | Claims 1.7 to 4x fewer triangles than `clusterlod.h` at equal on-screen error on a 135k dragon, but results are "mixed" on small assets; clusters are 128 triangles. Too young to build on | **Watch**; benchmark once against `clusterlod.h` in the prototype if cheap |
| [Bevy meshlets](https://github.com/bevyengine/bevy/tree/main/crates/bevy_pbr/src/meshlet) (`bevy_pbr`, feature `meshlet_processor`) | Build (`from_mesh.rs`: `meshopt` 0.7 + `metis`) and a GPU-driven runtime (visibility buffer, software raster) | MIT OR Apache-2.0 | Experimental feature of a major engine | Tied to Bevy's renderer; not usable in Godot | **Reference only**, for the later GPU path |
| [lodcells](https://github.com/Guilhem-Bonnet/lodcells) | Rust core + gdext 0.5 + addon: discrete LOD per spatial cell, MultiMesh per level | Apache-2.0 (per GitHub) | 13 commits, last pushed 2026-10-30, 0 stars | No cluster DAG. Useful only as a model of a gdext 0.5 addon's layout | **Skip** for T17 |
| [NaniteGodot](https://github.com/HammerVala/NaniteGodot) (HammerVala) | C++ Godot module, README claims a full GPU pipeline | **No licence** | 2 commits, both 2025-07-19, 16 stars | We cannot use code with no licence; it looks abandoned | **Skip** |
| [Godot_Meshlet_Rendering_Experimental](https://github.com/NeoCry/Godot_Meshlet_Rendering_Experimental) | An engine fork with mesh shaders | MIT | Created 2026-10-29, no README | An engine fork, not a plugin | **Skip** |
| Ackustik1990/godot PR #1 (GPU virtual geometry) | - | - | GitHub cannot find `Ackustik1990/godot` (deleted or private) | Not verifiable | **Drop the lead** |

Searches on GitHub (`godotite`, `nanite godot`, `virtual geometry godot`, `cluster lod rust`, `meshlet rust`, `godot meshlet`,
`gdextension lod`), on crates.io and on the web found no other candidates. Upstream Godot has no cluster or virtual geometry
support.

## 2. Recommended architecture

### What is reused, ported and written

- **Reused:** the DAG build (`clusterlod.h` through `meshopt` 0.7): clustering, grouping, simplification with locked borders
  (permissive mode with `attribute_protect_mask` keeps UV and normal seams; the sloppy fallback for stuck groups), monotonic
  errors and bounds. `meshoptimizer-rs`'s `cut::check_monotonic` and `select_cut` serve as test oracles.
- **Ported from Godotite** (GDScript to Rust, with credit): the cut rule (projected error with the shell distance,
  `projected_error`, `_shell_distance`), **incremental selection with slack** (`select_cut_incremental`, `_decision_slack`: a
  still or slowly moving view does almost no work), the global pixel threshold and the per-hull draw budget, the DAG validator
  (every cut covers the mesh exactly once), Measure Error, the cluster debug shader, and the import option and export plugin
  ideas.
- **Written new:** a self-contained DAG file format, the merged-index runtime node, the CLI, and the handover.

### Build side

- A Rust library `clod-core` (engine-free: no gdext types) with three parts: build (wraps `clod_build`), the file format, and
  cut selection. Over it sit a CLI `clod-build` (glTF in, `.clod` out; `--max-triangles`, `--threshold-px`, `--json` report)
  and the Godot extension.
- **Python** (`tools/procgen`) calls the CLI with `subprocess` after `write_textured_mesh` writes the `.glb`. The CLI is built
  once by `scripts/build_native.sh`. Its output is deterministic (the same input gives the same bytes), so the `.clod` file is
  regenerated asset data, like the `.glb`, and is not committed (`assets/generated/`). A thin wrapper
  `tools/procgen/core/cluster_lod.py` adds a manifest entry beside `mesh.lods`, such as
  `"cluster_lod": {"file", "clusters", "levels", "near_m", "handover_m"}`.
- **The file is self-contained.** It holds its own vertex buffer (position, normal, tangent, UV, the custom channels the hull
  shaders read), the index lists of every cluster, and the group and cluster tables (bounds, error, parent error, refined
  group), little-endian and versioned. Godot's glTF importer may reorder or split vertices (`ensure_tangents`), so the runtime
  must not index into the imported mesh. Size: about 2x the source indices plus one vertex copy, roughly 6 to 10 MB for a
  150k hull. Reusing `meshoptimizer-rs`'s `dag_format` (MDAG) instead is possible, but it ties the plugin to a one-author format;
  decide in the prototype.
- **Surfaces:** our hull `.glb` has primitive 0 (the opaque hull) and primitive 1 (the glass). We build one DAG per surface,
  with the vertices on the border between them locked (`vertex_lock`), so the hull and the glass never crack apart. Other
  projects get the same rule for N materials.
- **Box-built capitals** (why `far_mesh.py` exists): disconnected boxes simplify poorly and groups get stuck. That is acceptable
  here: the DAG only has to reduce triangles **within the near range** (about 4 to 8x along a long hull), and it never has to
  reach one root, because the importer's LODs and the far mesh take over beyond the near range.

### Runtime side (gdext, the same `godot = "=0.5.5"` pin as `native/`)

- **`ClusterLodMesh` extends `MeshInstance3D`.** Its mesh is an `ArrayMesh` built from the `.clod` vertex buffer, with one
  surface per material and an index buffer sized to the full-detail count. Each frame, `_process` runs the incremental cut
  in the hull's **local space** (the camera position goes through the inverse transform). Only when the cut changes, it
  concatenates the chosen clusters' indices and writes them with `RenderingServer.mesh_surface_update_index_region` (present
  in the 4.7 API, `gdextension-api` 0.5.1); the unused tail is filled with degenerate triangles.
- **Why merge instead of one instance per cluster:** clusters can stay small (128 to 256 triangles, which gives finer LOD
  than Godotite's 4,096) and the draws stay at 1 or 2 per hull. Because the node *is* a `MeshInstance3D`, everything else
  comes free: the body's interpolated pose, one transform per hull (Godotite sets every cluster instance's transform when
  the node moves), layers, shadows, `visibility_range`, and **our hull materials and shaders unchanged** (the vertices are the
  source vertices with every attribute).
- **Moving and spinning:** a spinning hull (the B5 station) moves the camera in local space along a circle, so the cut is
  re-selected. Slack keeps most frames free, and rebuilding the index buffer can be rate-limited per hull (for example at
  most 10 Hz, or only when a cluster group crosses the threshold by a margin). Cost estimate: 150k triangles at 128 per
  cluster is about 1,200 leaf clusters and about 2,400 in the DAG. A full cut in Rust takes microseconds; a rebuild copies at
  most about 1.8 MB of indices. Both are measured in the prototype.
- **Settings and console:** `settings.cluster_lod_px` (a `SettingsSchema` entry; Godotite's default is 2 px). A `clod` debug
  provider reports clusters drawn, triangles drawn, rebuilds per second and select time.
- **Not in v0:** per-cluster frustum or backface culling (with merged indices it would force a rebuild whenever the camera
  rotates, and shadows need off-screen clusters), streaming, and collision (Jolt keeps its own shapes).
- **GPU-driven later:** the same file can feed a compute shader that selects the cut and writes the index list plus the
  draw's index count, through `multimesh_get_command_buffer_rd_rid` (indirect MultiMesh, in the 4.7 API). That also removes
  the degenerate tail. It sits with T09's GPU work; Bevy's meshlet runtime is the reference.

### Handover to the importer's LODs

The hero hull is a parent with two children: the `ClusterLodMesh` (near) and the ordinary imported `MeshInstance3D` with the
importer's LODs (far). Godot's `visibility_range_begin/end` with a margin hands one over to the other. Default handover:
**1 km**, or where the importer's LOD0 projects under the same pixel threshold, whichever is nearer. If `visibility_range_fade_mode
= SELF` cross-fades with our custom hull shaders, use it; otherwise switch hard at a distance where both copies are under 1 to 2 px of
error, with `LodSwitcher`-style hysteresis. Beyond about 1.5 km the near copy's mesh is freed and loaded again on approach.
Only the few hero hulls ever hold both copies, which answers T03's memory question.

## 3. Repository and licence plan

- **Its own repository**, created by the maintainer (working name `godot-cluster-lod`; the name is the maintainer's). Layout:
  a Cargo workspace with `crates/clod-core` (engine-free), `crates/clod-cli`, `crates/clod-godot` (the gdext cdylib), plus
  `addons/cluster_lod/` (`.gdextension`, prebuilt Linux and Windows libraries in releases, the debug shader, docs). Godotite's
  layout (`README`, `ALGORITHM.md`, `CHANGELOG.md`) is a good model for the docs.
- **MIT licence.** `LICENSE` names the plugin's copyright holder. `NOTICE` (and the README's "Credits") says: *"The runtime
  cut selection, its incremental update and the validation tools are derived from Godotite by Matt Heinzen
  (https://github.com/Arkaein/godotite), Copyright (c) 2026 Matt Heinzen, MIT License"*, with Godotite's full licence text; the
  same for meshoptimizer (Copyright (c) 2016-2026 Arseny Kapoulkine, MIT), which ships compiled into the binaries.
  `cargo-about` (or a hand-kept list) gathers the licences of the crates compiled into a release.
- **The plugin is written fresh**, not copied from this GPL game, so it can be MIT. If any of our game code is to go in, the
  maintainer, as its copyright holder, would have to release that part under MIT too.
- **How the game depends on it:** a git dependency pinned to a commit in `native/Cargo.toml`
  (`clod-godot = { git = ..., rev = ... }`), built by `scripts/build_native.sh` into the same cdylib as `scs_native`. That keeps
  one native library (M4-T37) and one gdext pin. If gdext does not register classes from a dependency crate (to verify), the
  fallback is a second GDExtension under `addons/cluster_lod/`, vendored by `scripts/vendor_addons.sh` like GUT, with the same
  gdext pin. Until the repository exists, the prototype lives in a local folder outside the game's repository.
- **`docs/third-party.md` rows** (in the PR that adds the dependency): the plugin (version or commit, location, MIT,
  upstream), with the "derived from Godotite (MIT, Matt Heinzen)" note; `meshopt` 0.7.0 (MIT OR Apache-2.0) and meshoptimizer
  v1.3 (MIT) under the native core's dependencies. Godotite itself is not vendored, so it gets no row of its own, only the
  credit.

## 4. Prototype plan (the next step of T17, after T03)

**Build:**
1. `clod-core`: `meshopt` 0.7 `clod_build` on a `.glb` (read with the `gltf` crate), one DAG per surface with locked borders.
   Then the `.clod` writer and reader, and the cut (full and incremental, ported from `godotite_lod.gd`).
2. `clod-cli`, called once from a throwaway Python script on T03's capital hull at 2x and 3x triangles.
3. `clod-godot`: `ClusterLodMesh` (merged index buffer, local-space cut, rate-limited rebuilds), the debug cluster colours,
   and console state.
4. Tests: a crack and coverage check against `meshoptimizer-rs`'s `check_monotonic` and `select_cut` as oracles, so the cut
   covers every region exactly once from many viewpoints; determinism (same bytes twice); a GUT smoke that the node draws
   and follows a spinning parent.

**Size:** about 2,500 to 3,000 lines of Rust with tests, roughly one Opus agent task. No changes to procgen or the game
beyond a scratch scene.

**Measure, against T03's Godotite numbers on the same hull, camera paths and machine (thesius):**
- build time and peak memory per hull (Godotite: about 5 to 10 s per million triangles plus about 1.5 GB);
- triangles and draw calls per frame on T03's paths (near pass along the hull, orbit, the spinning station);
- CPU time per frame per hull (select plus index upload), still, moving and spinning, with 1, 3 and 5 hero hulls;
- GPU frame time and VRAM (`state render`, `mem_info_vram_used`);
- file size and both copies' memory at the handover;
- the pop at the handover and at the 2 px threshold (H);
- optional, one run each: `meshoptimizer-rs` against `meshopt` (identical DAG?), and farthing's DAG triangle count at equal error.

Also run **the plain baseline T03 should include**: the same hull cut into 4 to 8 chunks, each with the importer's LODs (only
proven Godot code). If it gets within about 20 % of the cluster LOD's triangles on the near paths with no visible cracks,
the plugin may not be worth its upkeep for us.

## 5. Risks

- **Small gain at our sizes.** Godotite says meshes under about 130k triangles are cheaper drawn whole, and our heroes are
  100k to 150k. The merged buffer removes Godotite's draw-call cost, but the gain still rests on long hulls seen close (a far
  end that drops detail). T03 and the prototype must show a clear frame-time win, not only a triangle win.
- **Box-built hulls** may get stuck early (disconnected boxes, many locked borders). The sloppy fallback helps but loses
  seams, and it is drawn only near. Measure how far a 3x Omega reduces before giving up.
- **`mesh_surface_update_index_region`**: does the surface need a dynamic flag, how fast is it, and how do the degenerate
  tails behave in Forward+'s depth prepass and shadows? Verify first.
- **Spinning churn:** a station that turns all the time can rebuild the buffer every frame. Rate limits and slack must hold
  the rebuilds per second down without visible lag.
- **Tangents:** the `.clod` vertex buffer must match the importer's tangents (mikktspace, `ensure_tangents`), or the normal
  maps shade differently across the handover. Either procgen writes tangents into the `.glb`, or the CLI uses the `mikktspace`
  crate.
- **Young dependencies:** `meshoptimizer-rs` and farthing have one author each and are weeks to months old; the plan relies on
  them only as oracles or optional comparisons. The `rayon` pins conflict if `meshoptimizer-rs`'s `parallel` feature ever
  enters our cargo graph.
- **gdext class registration from a dependency crate** (one cdylib) is unverified; there is a fallback.
- **Upkeep:** a standalone public plugin brings issues, releases, and Godot and gdext version bumps. Keeping the scope small
  (no streaming, no collision) keeps that small.

## 6. Questions for the maintainer

1. **Repository:** name and owner (your account or an organisation)? Should the prototype live in a local folder outside
   this repository until you create it, for example `/media/bonnet/Code/godot-cluster-lod`?
2. **Copyright line** for the plugin's `LICENSE`: your name, or "the godot-cluster-lod contributors"?
3. **C++ at build time:** is `meshopt` (upstream C++, needs a compiler for the build tool and the library) acceptable, or do
   you want pure Rust (`meshoptimizer-rs`, younger) from the start?
4. **Gate:** if the chunked importer LOD baseline (§4) comes within about 20 % on the near paths, do we stop at the prototype,
   or keep going because other projects would use the plugin?
5. **Handover range:** keep 100 m to 1 km for the hero hulls, or let a hull keep cluster LOD as long as it is one of the N
   nearest (N = 3?) whatever its distance?
6. **Scope for other projects:** is an editor import option ("Build cluster LOD" on `.glb`, no .NET) needed in v1, or is the
   CLI enough at first?

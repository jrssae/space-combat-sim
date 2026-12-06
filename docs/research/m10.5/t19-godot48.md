# M10.5-T19: a fully working Godot 4.8 run, with texture streaming

Experiment, 2026-12-06, on **oscar** (2 x R9 280X / Tahiti, RADV; Xeon E5-1680 v2). Every number here is **oscar, R9 280X**;
thesius is `(H)`. Code under test: HEAD `64563e05` (branch `m10`) in staged scratch copies: `t19-47` (Godot 4.7.2), `t19-48`
(4.8-rc2, no streaming) and `t19-48s` (4.8-rc2, streaming on). Every asset rebuilt from HEAD (46 ids; the main checkout's set
was stale: no Omega, Nova, Centauri shuttle, Minbari flyer, organic hull or mines, old sounds). No tracked file edited, nothing
committed. The patch a real move would apply: `t19-godot48.patch` (22 files). Screenshots: `references/screenshots/M10.5 T19 4.8/`.

## Existing tools (proven code first)

- **Godot 4.8-rc2** is still the newest build (`godotengine/godot-builds`, 2026-12-04); kept in `reports/scratch/godot48/`.
- **gdext**: no release has `api-4-8` (0.5.6 is the newest; its `godot-bindings` stops at `api-4-7`). Issue #1699 (the
  `GDScriptTextDocument::foldingRange` panic) is closed upstream but unreleased. gdext's own route for an unreleased engine,
  `api-custom` (bindings generated from `GODOT4_BIN`), works: 0.5.5 kept, a 7 min 20 s build here.
- **Jolt**: Godot 4.7.2 ships Jolt 5.5.0, 4.8-rc2 Jolt 5.6.0 (`thirdparty/README.md`). 5.6.0's notes: a **new friction model**
  (one averaged friction point instead of one per contact point) and **forces added with `AddForce` are now cancelled along the
  contact normal** when a body starts in contact. Godot's module also made `JoltContactListener3D` lockless (2026-08-16).
- **Texture streaming**: the 4.8 importer `streamed_texture_2d` (`StreamedTexture2D`), project setting
  `rendering/textures/streaming/enabled`, monitor `RENDER_STREAMING_TEXTURE_MEM_USED`. Its params are `compress/high_quality`,
  `hdr_compression`, `normal_map`, `channel_pack`, `roughness/*`, `streaming/{min,max}_lod_override`: always VRAM compressed with
  mipmaps, no lossless mode.
- **Control growth**: Godot PR #120418 (merged 2026-06-22, "Fix growth directions not being respected when resizing `Control`
  nodes") is behind the one UI test change.
- **meshoptimizer** went 1.1.1 -> 1.3 (Godot's importer LODs); behind the one open item.

## The Jolt drift is Jolt's (shown before re-recording)

A game-free probe (24 rigid bodies, zero gravity and damping, a force re-applied every tick, 600 ticks, `--headless -s`):

| engine | 4.7.2 vs 4.7.2 | 4.8 vs 4.8 | 4.7.2 vs 4.8 |
|---|---|---|---|
| GodotPhysics3D, pile-up | identical | identical | **bit-identical** (digests, 16 049 contacts) |
| Jolt, pile-up | identical | identical | **diverges**: body 0 off by metres; contacts 16 701 -> 13 383 (-20 %) |
| Jolt, no contacts (free flight) | identical | identical | positions bit-identical; rotations off by <= 1.7e-6 after 600 ticks |

So each build is deterministic, the engine glue around physics is unchanged (GodotPhysics matches bit for bit), and Jolt 5.6
changes contacts (the game's own melee: 2 959 -> 1 394 contact points) plus the last bits of rotation in free flight. Every
4.8 parity failure is in a recording whose ships Jolt steps; the kernel-only files pass; **the 442 Rust kernel tests pass on
the 4.8 build**.

## What it took (the patch list)

1. `native/Cargo.toml` `features = ["api-custom"]` (+ `regex`, `aho-corasick`, `memchr`, `which` in `Cargo.lock`), built with
   `GODOT4_BIN` set; `bin/scs_native.gdextension` `compatibility_minimum = 4.8`. Loads clean, no panic.
2. **Exit error** (`HullHealth`, 18 per quit with capitals in play; 4.7.2: none): 4.8 clears a class's static vars before late
   RefCounted objects die, so `DamageStore.store != null` itself errors. The guard reads the static without erroring:
   `(DamageStore as Script).get(&"store") != null`, in all six `PREDELETE` handlers that free store rows (`hull_health`,
   `capital_damage`, `damageable`, `grid_mount_health`, `station_damage`, `station_sections`). Quit is clean after it.
3. **Streaming on every procgen map**: `project.godot` `[rendering] textures/streaming/enabled=true`; every sidecar with
   `compress/mode=2` rewritten to `importer="streamed_texture_2d"`, `type="StreamedTexture2D"` with the keys above (uid kept):
   **486 of 499 maps**, sky panorama and planets included. The 13 left are lossless lettering atlases (Starfury, Thunderbolt,
   shuttle digits; Nova and Hyperion marks and emblems), which the streamed importer would block-compress. A real move puts
   this in `tools/procgen/core/textured_mesh.py` `import_sidecar` and `core/panorama.py` (done here by a converter script on
   the built sidecars). `MeshAssets` loads them as `Texture2D` and `get_image()` still works, so no game code changed.
4. **Fixtures re-recorded** (scratch only) for the 9 Jolt-touched files: `beam_landing`, `bolt_rows`, `brain_tolerance`,
   `core_state`, `driver_step`, `flight_parity_fight`, `pilot_kernels_in_play`, `row_commands`, `sim_core`. Six re-record with
   `SCS_RECORD_FIXTURES=1`; three cases are `stored` GDScript references from `0586e3e` with no recorder (`melee_rams`,
   `fight_without_kernels`, `flight_step_from_the_server`), recorded by switching them to `rerecorded` for one run, then put
   back; `test_core_state`'s `MELEE_CONTACTS` 2959 -> 1394. A real move: its own commit, provenance in the parity README.
5. Tests: `test_menu_compact` sets `position = Vector2.ZERO` after sizing a frame whose scene grows both ways (PR #120418);
   `test_mesh_assets` checks the streamed importer instead of `compress/mode` and `mipmaps/generate`.
6. Not changed, still needed for a move: `scripts/setup_godot.sh` (version, URL, SHA), CI cache key, `setup_export_templates.sh`,
   `build_release.sh`, `config/features` "4.8", `docs/third-party.md` (Godot 4.8, Jolt 5.6.0), `docs/research-notes.md`.

## Test results (4.8-rc2, streaming copy, `GUT_SLOW=1`, 6 shards)

- **Before**: 5 688 tests, 120 failing in 49 files, most from a bad Omega build copied from T20's half-finished one (rebuilt).
- **After the patch**: **5 688 tests, 7 failing in 4 files**; compile check 1 275 scripts clean; Rust 442/442.

| still failing | on 4.7.2 at HEAD (same oscar run) | cause |
|---|---|---|
| `test_blast_landing_parity` (4) | fails the same | pre-existing on oscar (T02 saw it too) |
| `test_free_fall` (1) | fails | pre-existing: the frame's residual pull off its expected gradient |
| `test_rebase_in_play` (1) | fails | a 500 us gate on a busy machine (692-993 us with 3 GUT shards running) |
| `test_ship_lod_at_range` (1) | **passes** | **4.8 only**: Shuttle's coarsest LOD 9 874 > 8 000 triangles |

The one open 4.8 item: meshoptimizer 1.3 stops the Shuttle's chain early (4.7.2 `[23891, 11165, 5112]`, 4.8 `[23891, 9874]`);
every other hull matches within a few triangles. `lods/normal_merge_angle` 90 or 179 changes nothing. Fix belongs to the
Shuttle's generator (or a hand-made coarse level), not the test. `test_bench` failed once on 4.7.2 only (17 vs 18 placed).

## The numbers (oscar, R9 280X)

Windowed 960x540, x11, no vsync, default settings, one exclusive `write --gpu` lock per run, load < 2. A scratch probe autoload
records every frame for 12 to 15 s after a settle. Means of 2 runs (cap: 3). Noise about +-10 % fps (T01).

| scene | build | fps | frame ms med / p95 / p99 | frames > 33 ms | GPU ms | VRAM MB (textures) |
|---|---|---|---|---|---|---|
| tut | 4.7.2 | 111 | 6.5 / 19.1 / 23.0 | 1 of 1 330 | 2.66 | 1 121 (912) |
| tut | 4.8 | 96 | 8.2 / 19.3 / 22.1 | 0 | 2.67 | 1 122 (912) |
| tut | **4.8 streamed** | 104 | 6.8 / 19.0 / 22.7 | 0 | 2.68 | **583 (245)** |
| bay | 4.7.2 | 89 | 8.2 / 21.9 / 23.9 | 0 | 2.34 | 824 (645) |
| bay | 4.8 | 98 | 8.3 / 19.2 / 22.8 | 0 | 2.30 | 825 (645) |
| bay | **4.8 streamed** | 98 | 7.3 / 19.3 / 22.0 | 0 | 2.30 | **548 (240)** |
| cap | 4.7.2 | 45 | 18.8 / 41.8 / 51.5 | 66 | 4.02 | 1 162 (966) |
| cap | 4.8 | **54** | 15.2 / 36.2 / 43.5 | 46 | 4.02 | 1 166 (966) |
| cap | **4.8 streamed** | 51 (47-55) | 16.7 / 38.1 / 44.6 | 58 | 4.09 | **1 006 (678)** |
| battle 200 | 4.7.2 / 4.8 / streamed | 23.0 / 22.8 / 23.3 | 44 / 60 / 64 (all) | nearly all | 12.6-12.7 | 883 / 883 / **772** (699 / 699 / **460**) |
| battle 500 | 4.7.2 / 4.8 / streamed | 20.0 (all) | 50 / 61 / 66 (all) | all | 13.1-13.4 | 884 / 884 / **779** (699 / 699 / **466**) |

Streamed pool: 43 MB (tut), 38 (bay), 327 (cap), 258-264 (battles). Hitches while the scene settles (first 20 to 60 s):
the same in every build (tut 1.5 to 2.5, cap 40 to 75, worst frame 51 to 67 ms in all).

**Load**, engine start to the first flight frame (boot, menu, loading screen): **4.7.2 19.5 to 21.3 s, 4.8 14.5 to 15.1 s
(-28 %)**, streaming no different. A bench battle's own load: 2.2-2.4 -> 1.7-1.9 s (200 ships), 5.4 -> 4.5-4.9 s (500).
Import of all assets: 4.7.2 403 s, 4.8 452 s (first), 4.8 streamed reimport 307 s. Cause of the faster boot not isolated.

**Headless sim** (`bench battle`, 10 s, seed 1, 2 runs each):

| N | build | ticks/s | tick med / p99 ms | flight / hit / Jolt stage ms |
|---|---|---|---|---|
| 200 | 4.7.2 | 59.0 | 7.5 / 18.0 | 4.3 / 1.5 / 1.5 |
| 200 | 4.8 | 59.8 | 6.6 / 16.7 | 3.7 / 1.4 / 1.5 |
| 500 | 4.7.2 | 47.0 | 15.2 / 30.4 | 7.2 / 3.5 / 2.4 |
| 500 | 4.8 | 48.2 | 15.5 / 30.3 | 6.9 / 3.4 / 2.5 |

Jolt 5.6's advertised speed-up does not show here: the Jolt stage is the same.

**Pop-in** (a Nova spawned 400 m ahead, overlay off, plain vs streamed 4.8, the same seed): at +2 frames the streamed hull
panels are a little lighter and softer (luminance 26.5 vs 23.9; 7 % of pixels off by > 16/255, part of it the moving scene), by
+30 frames close, by +300 frames the same (1.8 %, the moving fighters). No hitch from streaming in any window.

## Verdict

- **Texture streaming does not change performance on oscar.** Frame times, hitches and GPU time match 4.8 without it within noise,
  in small scenes and in fleets; oscar is CPU-bound and textures are not on its critical path. What it does is **cut VRAM**:
  -48 % in the tutorial (1 121 -> 583 MB), -33 % in the bay, -14 % with capitals near, -12 % in battles; texture memory -52 to
  -73 % in small scenes. The cost is a half-second of soft hull maps when a big hull first appears close.
- **4.8 itself**: boots and loads ~28 % faster, the capital scene runs ~20 % faster (3 runs, outside noise; cause not
  isolated), the rest ties 4.7.2. No gain where oscar breaks (the sim tick at 200 to 500 ships).
- **A real move costs**: the patch above (22 files, of which 9 fixture JSONs in their own reviewed commit), the procgen sidecar
  change and a 5 min reimport, the setup and CI scripts, the Shuttle's LOD chain, gdext on `api-custom` until a release has
  `api-4-8` (a 7 to 9 min native build in CI, Godot needed before it), and waiting for 4.8 stable. Not tried: export templates,
  Windows (M9), CI from a fresh clone, thesius `(H)`.
- Recommendation: move once 4.8 is stable and gdext has `api-4-8`, for the VRAM, the load time and the capital scene; streaming
  on by default. Not urgent for oscar's frame rate.

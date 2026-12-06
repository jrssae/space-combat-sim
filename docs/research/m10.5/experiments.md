# M10.5-T01 to T03: experiments on oscar

Experiments, 2026-12-05, on **oscar** (2 x R9 280X / Tahiti, 6 GB each as the driver reports it, RADV; Xeon E5-1680 v2, 8C/16T
at 3.0 GHz). Every number here is **oscar, R9 280X**; thesius numbers are `(H)`. Code under test: `59836bc6` (branch `m10`),
in scratch copies staged from HEAD (native library and assets rebuilt, except Asimov, Hyperion and the organic test hull), probed
by a scratch-only autoload via `override.cfg`; no tracked file edited. Screenshots: `references/screenshots/M10.5 experiments/`.

How measured: windowed 960x540 unless noted (x11, no vsync), 12 s windows after the scene settled; frame times from every
frame's delta, GPU ms from `viewport_get_measured_render_time_gpu`, VRAM from Godot's `RENDERING_INFO_VIDEO_MEM_USED` (Godot
renders on card1; **the game's `render.vram_used_gb` reads card0**, the idle card: `VramReading` matches cards by vendor, and
both are AMD). Noise is about +-10 % fps.

## §1 oscar baseline (T01)

Scenes: **tut** = `play tutorial 1`, 8 km off Babylon 5; **bay** = `play station_launch 1`, just out of Cobra bay Alpha 3 with
the arm filling the view; **cap** = `combat_sandbox` with an Omega (1.8 km) and a Nova (0.9 km) ahead, 4 fighters near.
**Low** = texture detail low, AA off, FSR 1 at `performance` (0.5 scale), lens flare, motion blur and particles off, the key
star's shadow atlas 8192 -> 2048 and 4 -> 2 splits. `lod N` = `mesh_lod_threshold` N.

| scene, variant | fps | frame ms med / p95 | GPU ms | draw calls | tris (k) | VRAM MB (tex) |
|---|---|---|---|---|---|---|
| tut default | 77-86 | 9.7-11.9 / 23.3 | 2.65 | 190 | 275 | 1121 (912) |
| tut Low | 82 | 11.1 / 21.0 | 1.79 | 120 | 186 | 844 (639) |
| tut Low + lod 4 | 107 | 8.0 / 17.6 | 1.00 | 120 | 159 | 844 |
| tut Low + lod 16 | 116 | 6.8 / 17.5 | 0.96 | 120 | 126 | 844 |
| tut no key-star shadow | 101 | 7.6 / 18.7 | 1.51 | 65 | 101 | 1121 |
| tut default 1920x1080 | 96 | 8.3 / 18.7 | 5.13 | 191 | 304 | 1253 |
| bay default | 85 | 10.0 / 21.4 | 2.42 | 98 | 152 | 824 (645) |
| bay Low | 97 | 8.3 / 18.8 | 1.14 | 94 | 139 | 667 (492) |
| bay default 1920x1080 | 90 | 9.0 / 21.1 | 4.94 | 98 | 158 | 956 |
| cap default | 37 | 24.9 / 48.4 | 3.99 | 349 | 535 | 1163 (966) |
| cap Low | 43 | 18.1 / 47.6 | 2.00 | 306 | 480 | 893 |
| cap Low + lod 4 / 16 | 44 / 40 | 18.8 / 21.4 | 1.9 / 2.9 | 304 / 300 | 438 / 360 | 893 |
| cap default 1920x1080 | 39 | 22.0 / 50.0 | 7.91 | 358 | 628 | 1294 |

**oscar is CPU-bound in every small scene, not GPU-bound.** The R9 280X spends 1 to 5 ms a frame (8 ms at 1080p in the
capital scene); resolution barely moves fps (tut 960x540 vs 1080p: same within noise). The frame is the main thread:
Godot's physics process takes 6 to 8 ms a tick in tut and bay and 14 to 16 ms in cap, and the frame passes add the rest. The
game's own tick (`perf on`) is only 2.3 ms in tut (flight 1.3 ms of it); in cap it is 11.7 ms (flight 4.1, AI 3.7 of which scan
2.5, physics 1.6), and **the thruster-plume pass costs 10.1 ms a frame for 25 plume sets** (`frame.plumes_us`; 20 us in tut):
the single biggest CPU item in a scene with capitals. Graphics settings therefore buy little: Low helps 0 to 15 %,
`mesh_lod_threshold` 4 to 16 helps tut (fewer triangles and draws to cull and submit) and is neutral in cap.

VRAM saved: low textures ~150 MB (tut); the 2048 shadow atlas ~125 MB; Low as a whole 1121 -> 844 MB (tut), 824 -> 667 (bay),
1163 -> 893 (cap). The Separate thread model adds ~130 MB (§2).

**Recommended Low preset** (for T05): texture detail low; AA off or FXAA; FSR 1 `performance` or native (the GPU has room);
lens flare and motion blur off; particles 0.5; the key star's atlas 2048 with 2 splits (new settings: constants in `LightRig`
today); `mesh_lod_threshold` 4; **plus the CPU items that actually limit oscar**: a plume quality, fewer LOD switcher updates,
the Separate render thread. Nothing in today's Video menu fixes the capital scene; the plume pass does.

## §1b Large fleets (T01, maintainer's addition)

Headless `scripts/bench_quick.sh` from the T01 copy (no CPU pinning; 2 s warm-up + 6 to 8 s measured; one seed). Budget: tick
median 8 ms, p99 12 ms, real time kept. "ticks/s" is simulation ticks per wall second (60 = real time).

| layout | N | ticks/s | tick med / p99 ms | verdict | dominant stages (mean ms) |
|---|---|---|---|---|---|
| furball | 100 | 57.6 | 5.0 / 12.7 | p99 over | |
| furball | 200 | 42.3 | 8.1 / 18.9 | fail | |
| furball | 300 | 27.4 | 16.0 / 26.3 | fail | flight 5.8, hit 3.4, Jolt 3.7 |
| furball | 500 | 19.0 | 21.2 / 40.4 | fail | |
| spread | 1000 | 60.1 | 5.5 / 13.1 | p99 over | (barely fights: 51 bolts; passes at 400) |
| battle | 100 | 60.1 | 4.6 / 11.1 | pass | |
| battle | 200 | 59.3 | 7.9 / 18.5 | p99 over | |
| battle | 500 | 46.9 | 15.4 / 31.5 | fail | flight 7.4 (44 %), hit 3.5, stand-ins 2.0, Jolt 2.4 |
| battle | 1000 (851 alive) | 31.8 | 22.2 / 42.8 | fail | flight 11.9 (49 %), hit 4.2, stand-ins 2.6, Jolt 3.3 |

Windowed `battle`, rendered fps (oscar), default / Low / Low + Separate thread model:

| N | default fps (GPU ms) | Low fps (GPU ms) | Low + Separate fps | sim ticks/s |
|---|---|---|---|---|
| 100 | 53.6 (12.3) | 60.6 (8.2) | 68.4 | 60 |
| 300 | 22.0 (12.7) | 21.5 (8.4) | 28.3 | 49-56 |
| 500 | 20.1 (13.2) | 20.3 (8.8) | 20.2 | 42-44 |

A windowed battle-300 frame (diagnostic run with the frame-pass sampler) is ~45 ms: ~26 ms of physics process (2 to 3 sim
ticks run per frame to catch up), plumes 2.5 to 4 ms, LOD switchers 1 to 2 ms, the GPU's 12.7 ms in parallel. **Where oscar
breaks: the CPU tick, at ~150 ships in a furball and ~200 in a battle; never the GPU or VRAM** (battle VRAM stays at
760 to 930 MB of 3 GB). Past ~300 ships the render rate is set by how many sim ticks a frame must run, so graphics settings
do nothing; at 500 every variant sits at 20 fps. The dominant stage at the break is **flight** (44 to 49 %), then the hit
sweep (17 to 22 %), then Jolt (14 to 24 %).

**Far tier push** (headless `battle`, `arrive=placed`, `tier_radius_m` 500 so almost every ship is a tier row):

| N | tier fighters / capitals | ticks/s | tick med / p99 ms | flight stage ms |
|---|---|---|---|---|
| 500 | 425 / 75 | 60.1 | 4.9 / 11.8 | 3.2 |
| 1000 | 850 / 149 | 58.9 | 8.9 / 20.5 | 6.1 |
| 2000 | 1700 / 300 | 49.1 | 13.9 / 29.5 | 10.4 |

The core carries **about 1 000 tier rows inside the 8 ms median** on oscar (~6 us a row, mostly the tier integrator, which
runs on the main thread inside `sync_in`: `native/src/tier.rs` has no rayon; only `threads.rs` does). `bench` refuses
n > 2000, so 2000 is the ceiling tested. Into the Fire's 1 000+ fighters and hundreds of capitals need the tier step threaded
(it is per-row independent) and the near flight stage threaded or moved to a sim thread (`scaling-to-500-ships.md` §2.5).

## §2 The render thread model (T01)

`rendering/driver/threads/thread_model` = 2 (Separate) through `override.cfg`; same scenes, oscar:

| scene | Single fps, frame med / p95 | Separate fps, frame med / p95 | VRAM |
|---|---|---|---|
| tut default | 77-86, 9.7-11.9 / 23.3 | 94.6, 9.4 / 18.1 | +128 MB |
| bay default | 85.3, 10.0 / 21.4 | 94.7, 9.7 / 18.1 | +128 MB |
| cap default | 37.1, 24.9 / 48.4 | 47.2, 16.7 / 44.9 | +128 MB |
| battle 100 windowed, Low | 60.6 | 68.4 | +134 MB |
| battle 300 windowed, Low | 21.5 | 28.3 | +134 MB |

Separate gives **+10 to +27 % fps where the main thread is busy** (cap, battle 100 to 300), steadier p95 (18 vs 21 to 23 ms),
costs ~130 MB of VRAM, and does nothing once the sim tick saturates (battle 500). No crash or new error in any run.
Recommendation: Separate in Low (oscar), worth trying as the default; thesius `(H)`.

## §3 Godot 4.8 (T02)

Godot **4.8-rc2** (the newest build on 2026-12-05; `godotengine/godot-builds` release `4.8-rc2`, SHA-512 checked against its
`SHA512-SUMS.txt`) in a scratch copy (removed); the binary is kept in `reports/scratch/godot48/`. oscar, R9 280X.

**What ran.** The editor imports the project (39 s with old assets, ~5 min with all of HEAD's) and rewrites **no tracked
file** (checked against a git baseline inside the copy). `combat_sandbox` with capitals plays windowed with no new script error
but the exit one below. Jolt's project settings are the same keys as in 4.7.2.

**The native library.** gdext 0.5.5 (pinned) and 0.5.6 (newest) have no `api-4-8`. The 4.7 build loads and plays, but gdext
panics at load ("Failed to load class method GDScriptTextDocument::foldingRange", an editor class whose hash changed): not
shippable. `features = ["api-custom"]` (API generated from the Godot in `GODOT4_BIN` at build time) loads clean; it adds `regex`,
`aho-corasick`, `memchr` and `which` to `Cargo.lock`; a fresh build took 8 min 41 s.

**GUT parity and core files** (34 files: `tests/integration` parity set plus `tests/core`; HEAD assets; headless):

| run | files passing | failing |
|---|---|---|
| 4.7.2 | 33 / 34 (`GUT_SLOW` on for the 2 slow fights below) | `test_blast_landing_parity` (4 asserts; fails at HEAD on oscar, not 4.8's) |
| 4.8-rc2, api-custom library | 24 / 34 (`GUT_SLOW` on) | the one above, and 9 new ones below |

New 4.8 failures, **all digests of flights or fights stepped through Jolt**: `test_beam_landing_parity`,
`test_pilot_kernels_in_play`, `test_bolt_rows`, `test_core_state` (melee contact points 1394 vs the recorded 2959; ram and
battle-row digests), `test_driver_step`, `test_row_commands`, `test_sim_core`, and the slow `test_flight_parity_fight` (raiders
1 to 2 cm off) and `test_brain_tolerance` (hits 379 vs 368: the test compares exactly). The kernels did not change and the pure
kernel files (`test_flight_step`, `test_tier`, `test_core_threads`, `test_turret_kernel`) pass: Jolt 5.6.0 solves contacts
differently, so every recording whose ships Jolt touches drifts.

**Breakage found.** At quit, `HullHealth._notification` (`src/combat/hull_health.gd:41`) errors on every hull ("Invalid access
to property or key 'store' on a base object of type 'GDScript'": `DamageStore`'s statics are gone at `PREDELETE`); a null
guard fixes it. No deprecation warning otherwise.

**Texture streaming** (`rendering/textures/streaming/enabled=true`; the Nova's 9 PNG sidecars reimported as
`importer="streamed_texture_2d"`, type `StreamedTexture2D`; tex = Godot's texture memory, MB; oscar, R9 280X):

| build | Nova spawned 900 m ahead | Nova 6 km ahead | no Nova |
|---|---|---|---|
| 4.7.2 | 777 | 777 | 645 |
| 4.8, not streamed | 777 | 777 | 645 |
| 4.8, streamed | 701 (pool 56 MB) | 647 (pool 1.7 MB) | 645 |

The Nova's maps cost 132 MB today; streamed **56 MB near (-58 %), 1.7 MB far (-99 %)**; screenshot luminance difference
0.0001 near, 0 far. The biggest VRAM lever found, for the price of a sidecar change.

**Switching would take** (oscar's findings; thesius `(H)`):
1. `scripts/setup_godot.sh`: version, URL (pre-releases are in `godotengine/godot-builds`), `GODOT_SHA256` (rc2 zip:
   `5789eb2899e6b3a2e12a84ce4c7b7d176e5bdff079c2f20df028cb32c6ed4cbd`); CI's cache key follows it;
   `setup_export_templates.sh` and `build_release.sh` also pin 4.7.2.
2. `native/Cargo.toml`: `api-custom` with `GODOT4_BIN` set (CI already installs Godot before `build_native.sh`), or wait for a
   gdext release with `api-4-8`; `bin/scs_native.gdextension`'s `compatibility_minimum` to 4.8.
3. Re-record the 9 Jolt-touched parity recordings above in `tests/fixtures/` (the README's record steps), in their own commit,
   after a review that the drift is Jolt's alone (the native-only files passing says so).
4. `tools/procgen/core/textured_mesh.py` `import_sidecar`: `importer="streamed_texture_2d"`, `type="StreamedTexture2D"`, the
   same compress keys plus `streaming/*` LOD overrides; the project setting on; a reimport (5 min on oscar).
5. The `HullHealth` exit guard; `docs/third-party.md` (Godot 4.8, Jolt 5.6.0); `docs/research-notes.md`. 6. Not tried: 4.8 export templates and Windows (M9), CI from a fresh clone, thesius, and a quiet fps comparison 4.7.2 vs 4.8.

## §4 Godotite (T03)

Godotite 0.9.0 (MIT) in a scratch copy; bake in a scratch 4.7.2 **.NET** editor (`reports/scratch/godot48/mono47`,
.NET SDK 8), runtime GDScript in the standard 4.7.2. Hull: the Nova (1 502 m, 24 079 triangles, one surface), densified to 2x
and 3x of the 100 k capital budget by splitting its largest triangles (a scratch script; real 2x hulls would carry real detail).

| copy | triangles per level | build | file |
|---|---|---|---|
| importer 200 k (`generate_lods`) | 99 999 / 49 999 / 24 999 / 12 323 / 2 925 / 727 / 52 / 24 (LOD0 = 200 k) | 0.5 s | 3.1 MB |
| importer 300 k | 149 999 / 74 999 / 37 499 / 18 749 / 8 875 / 2 899 / 1 037 / 423 / 24 (LOD0 = 300 k) | 0.9 s | 4.6 MB |
| Godotite 200 k | 200 001 / 46 050 / 8 872 / 74 (51 / 16 / 4 / 1 clusters) | 5.6 s (21 s with the editor) | 3.6 MB |
| Godotite 300 k | 300 001 / 86 141 / 26 780 / 6 388 / 42 (78 / 25 / 10 / 3 / 1 clusters) | 6.5 s | 5.8 MB |

Windowed, `combat_sandbox`, Novas spawned 900 m to 4.3 km ahead, flying (helm 15 m/s, 20 deg/s) and spinning 5 deg/s, the
hull shader on Godotite's clusters, default 2 px error threshold; oscar, R9 280X:

| run | fps | frame med / p95 | GPU ms | draws | scene tris (k) | Godotite clusters / tris (k) | select / node us a frame |
|---|---|---|---|---|---|---|---|
| 1 Nova, today's mesh | 57.8 | 14.6 / 35.8 | 3.37 | 287 | 406 | | |
| 1 Nova 300 k, importer | 60.1 | 13.9 / 31.1 | 3.59 | 287 | 536 | | |
| 1 Nova 300 k, Godotite | 62.1 | 12.5 / 30.2 | 4.25 | 362 | 680 | 78 / 298 | 3 / 13 |
| 3 Novas 300 k, importer / Godotite | 45.3 / 38.3 | 19.6 / 21.3 | 3.84 / 5.29 | 339 / 425 | 619 / 1 046 | 234 / 893 | 13 / 23 |
| 5 Novas 300 k, importer / Godotite | 39.1 / 35.0 | 24.3 / 25.0 | 4.04 / 6.15 | 358 / 503 | 639 / 1 335 | 390 / 1 489 | 35 / 34 |
| 5 Novas, Godotite at 8 px / 32 px | 31.7 / 34.0 | 29.2 / 26.2 | 5.03 / 3.94 | 449 / 391 | 897 / 578 | 240 / 74 | 50 / 32 |

**At 1 to 4 km Godotite never leaves its full level 0** at the default threshold: the Nova's cluster errors are **70, 86, 118
and 140 m** for levels 1 to 4 (the box-built hull's parts simplify badly, as the survey predicted). Level 1 appears only at 8 px
and the cut reaches the importer's triangle count only at 32 px, which is a visible error. So at range it draws 1.9x (one Nova
at 900 m) to 6x (five out to 4.3 km) the importer's hull triangles and +18 to +52 % GPU time, in 51 to 78 draws a hull, not 1.

**Claims checked.** Draw calls per mesh: **51 to 78 per hull here** (one per visible cluster; the survey's 70 to 97 was the
demo's whole scene), so confirmed in kind. GDScript-side selection: **confirmed**, and cheap: 3 to 35 us selection plus 9 to 46 us
of the node's own work per frame, 1 to 5 hulls, moving and spinning. The moving, spinning hull caused no fault.

## §4b Near-range only (T03, maintainer's addition)

Godotite shown only when the camera is within `near_m` of the hull's box, the importer's LODs beyond (scratch hook, 1 000 m):

| run | fps | frame med / p95 | GPU ms | draws | scene tris (k) | Godotite shown / tris (k) | node us a frame |
|---|---|---|---|---|---|---|---|
| 1 Nova at 250 m, today's mesh | 58.6 | 13.3 / 33.3 | 2.84 | 71 | 104 | | |
| 1 Nova at 250 m, importer 300 k | 61.6 | 12.6 / 35.2 | 3.32 | 71 | 380 | | |
| 1 Nova at 250 m, Godotite 300 k | 60.2 | 11.7 / 35.3 | 3.02 | 89 | 157 | 1 / 298 (78 clusters) | 9 |
| 1 Nova 900 m, near 1 km | 58.4 | 15.2 / 32.0 | 4.25 | 363 | 684 | 1 / 298 | 18 |
| 3 Novas, near 1 km | 38.6 | 22.2 / 49.0 | 4.49 | 415 | 767 | 2 / 596 | 33 |
| 5 Novas, near 1 km | 35.7 | 25.0 / 50.0 | 4.55 | 435 | 787 | 2 / 596 | 46 |

- **Up close the gain is real but small on oscar**: alongside the hull (250 m), per-cluster frustum culling draws 157 k scene
  triangles against the importer's 380 k (its LOD0 is the whole 300 k hull) and the GPU saves 0.3 ms (-9 %); fps does not move
  because oscar is CPU-bound (§1). At 900 m with the whole hull in view there is no gain (it draws all of level 0).
- **Per-frame CPU** with 1, 3, 5 hulls near: 9 to 18, 33, 46 us, plus culling 78 instances a hull (lost in the +-10 % noise).
- **Memory**: the importer copy +10 MB of buffers over today's mesh, Godotite +11 MB more (VRAM 970 vs 981 MB); files 4.6 and
  5.8 MB. Build: 0.9 s importer, 6.5 s Godotite (needs the .NET editor).
- **Handover pop** (one Nova 1.7 km ahead, still camera, Godotite vs importer in the same frame; `t03_pop_gt.png`,
  `t03_pop_imp.png` in the screenshot folder): luminance diff 0.0001, 0.02 % of pixels over 0.1: invisible at 960x540.

Verdict: on our box-built capitals Godotite saves triangles only alongside a hull (-60 %), for 50 to 80 draws a hull, a .NET
bake and a second copy; nothing at range. On oscar the CPU, not triangles, limits every scene. T17's 20 % gate looks likely
to trigger: per-cluster culling gave the gain here, and chunked importer LODs would get it too.

## §5 Recommendations and questions

Existing tools used: Godot 4.8-rc2, gdext `api-custom`, Godotite 0.9.0, `ImporterMesh.generate_lods`, texture streaming,
`thread_model`; custom code only in the scratch probes. All on oscar, R9 280X:
1. **CPU first.** oscar breaks on the main thread, not the GPU or VRAM. In order of gain: the plume pass (10 ms in the capital
   scene: a budget, fewer sets updated per frame, or merged capital plumes); the near flight stage and hit sweep threaded or on a
   sim thread (44 to 49 % and 17 to 22 % of the tick at the break, ~200 ships); the far tier step threaded (~1 000 rows today).
2. **Separate render thread** in Low (+10 to +27 % fps where the main thread is busy, steadier p95, +130 MB VRAM).
3. **Low preset** as in §1, with `mesh_lod_threshold` 4 and new shadow atlas and split settings.
4. **Godot 4.8**: adopt for texture streaming (the biggest VRAM saving found: -58 % near, -99 % far on a capital's maps),
   accepting 9 re-recorded parity files and `api-custom` until gdext ships `api-4-8`. Wait for 4.8 stable.
5. **Godotite**: not as it is; prefer chunked importer LODs (T17's gate). 6. Fix on the way: `VramReading`'s card0 reading;
   `test_blast_landing_parity` failing at HEAD on oscar (4.7.2 too); `HullHealth`'s exit error on 4.8.

**Questions for the maintainer:**
1. Move to 4.8 now (rc, `api-custom`) or at 4.8 stable? Re-record the 9 Jolt parity files in that move?
2. Texture streaming for every procgen map, or only capitals and stations?
3. Separate render thread on by default, or only in Low until thesius confirms?
4. A plume quality setting (fewer or merged plumes on Low), and may capitals' nozzle plumes be merged on every preset?
5. Godotite: drop it, or keep it for a thesius trial on a real 3x hull? Should T17's prototype test chunked LODs first?
6. Are 2 000 ships a fair cap for oscar's far-tier tests, or should `bench` allow more for T16?

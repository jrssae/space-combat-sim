# Research notes (verified 2026-10-19)

Facts the architecture relies on, with how each was checked. Re-verify anything older than a few months before
bumping versions. "Container" means the Claude cloud Linux container used for implementation sessions.

## Engine

| Item | Verified value | How |
|---|---|---|
| Latest stable Godot | **4.7.2-stable** (4.7 stable 2026-06-19; 4.7.2 is a maintenance release). **4.8-rc1** exists (2026-11-28); 4.8-stable does not yet | GitHub release asset exists and runs; `4.7.3-stable` and `4.8-stable` assets return 404 (rechecked 2026-11-28); `4.8-rc1` is at `github.com/godotengine/godot-builds/releases` and was evaluated in M10-T83 (`docs/research/godot-4-8-evaluation.md`) |
| Linux editor binary | `https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip` (77,860,424 bytes) | Downloaded in the container in 3.4 s |
| SHA-256 of that zip | `cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4` | `sha256sum` after download |
| Windows editor binary | `Godot_v4.7.2-stable_win64.exe.zip` (86,013,866 bytes), SHA-256 `731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953` (pinned in `scripts/setup_godot.sh`) | M9-T02; the section "Godot editor and export templates on Windows" below has the SHA-512, the wrapper and the template file names |
| `--version` output | `4.7.2.stable.official.ed1daf0bf` | Ran `--headless --version` in the container (no GPU, no X) |
| Default renderer | `forward_plus` | `ProjectSettings.get_setting("rendering/renderer/rendering_method")` headless |
| 3D physics default | Jolt is the default for **new** projects since 4.6; a hand-written `project.godot` reports `physics/3d/physics_engine = "DEFAULT"`, so **set `"Jolt Physics"` explicitly** | 4.6 release coverage; headless probe |
| Headless physics | RigidBody3D forces/torques integrate normally under `--headless` with both Jolt and GodotPhysics3D | Scratch SceneTree script: 50 kN on 10 t for 60 ticks gave 4.76 m/s |
| Damping gotcha | With `linear_damp = 0` on the body, velocity still decayed 4.76 -> 4.32 m/s over 1 s: project defaults `physics/3d/default_linear_damp = 0.1` / `default_angular_damp = 0.1` are *combined* with the body value | Same probe; `exp(-0.1)` matches |
| Gamepad backend | Godot 4.5+ uses **SDL3** for controllers on Windows/macOS/Linux; Xbox pads map to the standard `JOY_AXIS_*` / `JOY_BUTTON_*` enums | Godot docs "Controllers, gamepads, and joysticks" (4.5/4.7) |
| Enum values | LX=0 LY=1 RX=2 RY=3 LT=4 RT=5; A=0 B=1 X=2 Y=3 BACK=4 GUIDE=5 START=6 LS=7 RS=8 LB=9 RB=10 DPAD U/D/L/R=11/12/13/14 | Printed from the 4.7.2 binary |
| Useful CLI flags | `--headless` (= `--display-driver headless --audio-driver Dummy`), `--path`, `-s/--script`, `--import` (editor-only: imports all resources and quits), `--quit-after <n>`, `--check-only`, `--log-file`, `--fixed-fps` | `--help` of the 4.7.2 binary |

## Gaussian splats (historical: removed in M4-T31, 2026-11-04)

The findings below shaped M1 to M3, when the hulls were Gaussian splats drawn by GDGS. M4 replaced them with textured meshes (Q29)
and T31 removed the addon and every splat path; they are kept as a record.

### Gaussian splat rendering in Godot

| Candidate | Status (2026-10) | License | Notes |
|---|---|---|---|
| **GDGS** `ReconWorldLab/godot-gaussian-splatting` | v3.3.0 (2026-07-30), active, 1 open issue | MIT | Pure GDScript + GLSL/gdshader (55 .gd, 8 .glsl, 2 .gdshader, no GDExtension), 692 KB. Godot 4.3+, 4.7 fix landed in 3.1.0. Two backends: **Compute** (Forward+, per-tile radix sort, composites via `CompositorEffect` at `EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT` against resolved depth) and **Raster** (any renderer, `MultiMeshInstance3D` quads, threaded CPU sort that can lag 1-2 frames). Multiple `GaussianSplatNode`s, instancing, per-node transforms re-uploaded on `NOTIFICATION_TRANSFORM_CHANGED`. Imports `.ply`, `.compressed.ply`, `.splat`, `.sog` (v2), `.glb` (KHR_gaussian_splatting), `.usdz`. Headless CI in its own repo runs `--import` + script tests. |
| `haztro/godot-gaussian-splatting` | standalone viewer for 4.6 | MIT | Not an addon; single `.ply`; no compositing story |
| `4321ba/GodotGaussianSplattingNodes` | thesis WIP built on GDGS layout | - | Not production |
| `klausi3D/godotGS` | engine fork, alpha | - | Requires a custom engine build |

Since 2026-11-01 the project runs its own fork of GDGS, `addons/gdgs_scs/` (`docs/third-party.md`).

GDGS behaviours that shape our pipeline (read from the v3.3.0 source):

- `GaussianSplatNode._enter_tree()` applies a one-time **180 deg rotation about Z** when the node's basis is identity (`get_model_orientation_correction()`), to turn COLMAP-style Y-down data into Y-up. Our generators therefore write PLY data pre-rotated by Rz(180 deg) (negate x and y) so the node can stay at identity.
- `GaussianResourceBuilder.build()` **unconditionally subtracts the mean position** from all splats (`_get_import_options()` returns `[]`). Our generators re-centre every output (splats, fallback mesh, hardpoints) on the splat centroid so this is a no-op.
- `standard_ply_decoder.gd` reads properties with defaults, so `f_rest_*` may be omitted (SH degree 0 files import). `opacity` is passed through sigmoid and `scale_*` through `exp`, i.e. the standard 3DGS PLY encoding (store logit opacity and log scale).
- `GaussianResource` exposes `point_count`, `aabb`, `xyz` -> usable for headless assertions.
- Node `@export`s: `gaussian: GaussianResource`, relighting group (`lighting`, `relight_enabled`, `relight_cast_shadows`, ...). Used since M3-T21 (`docs/architecture.md` §7.3), without GDGS's editor bake: procgen writes the 4-byte records itself and `SplatLightingLoader` wraps them.
- Relighting as read in the code (GDGS 3.3.0): the factor is computed once per splat in the projection pass (`relight_factor()` in `gsplat_projection.glsl`, the same maths in `gaussian_raster.gdshader`) and multiplies the SH colour **before** the composite's `srgb_to_linear`, so it acts on PLY colours as the old baked rig did. The rig (`gaussian_light_rig.gd`) rescans the tree every 30 frames, re-reads the lights it holds every frame, skips invisible or zero-energy lights and stops its walk after 20 000 nodes. `_set_lighting` on a node in the tree marks the scene's resources dirty (a full re-merge), and `relight_cast_shadows` defaults to true. The importer keeps PLY order, so a `.light` file lines up with its PLY; `test_relight` checks each record's normal against the thin axis of the covariance GDGS imported.
- Project setting `gdgs/rendering/backend` = `Auto` | `Compute` | `Raster`, read at startup, falls back to the other backend on init failure.

### Splat asset production (historical)

| Tool | Version | License | Headless/CPU? | Verdict for M1 |
|---|---|---|---|---|
| Direct mesh-to-splat sampling (own Python) | n/a | GPL-3.0 (ours) | Yes, numpy only, seconds | **Primary**: deterministic, no GPU, no training |
| Brush `ArthurBrussee/brush` | v0.3.0 (2026-09) | Apache-2.0 | GPU via wgpu (Vulkan/Metal/DX12); CLI with `--export-path`, `--export-every`; no documented CPU path | Optional M2+ polish path on a GPU machine |
| OpenSplat `pierotofy/OpenSplat` | active | AGPL-3.0 | CPU possible but "~100x slower" | Usable as an external tool (AGPL only covers the tool); too slow for CI |
| gsplat / nerfstudio | active | Apache-2.0 | CUDA | GPU machine only |
| `nianticlabs/spz` format | - | MIT | - | Not needed; GDGS has no `.spz` import |

## Testing frameworks

| Framework | Version | License | Headless CLI |
|---|---|---|---|
| **GUT** `bitwes/Gut` | **v9.7.1** (branch `godot_4_7`, targets Godot 4.7.x) | MIT | `godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit -gjunit_xml_file=reports/gut.xml`; exits 1 on failure. Options verified in `addons/gut/cli/gut_cli.gd` |
| gdUnit4 `godot-gdunit-labs/gdUnit4` | v6.2.2 (2026-10-07) | MIT | `gdUnit4-action@v1`; has had headless input-handling caveats (historically needed xvfb) |

## The maintainer's machine (local sessions, 2026-11-01)

- Bazzite (Fedora Atomic), Wayland, AMD Radeon RX 6950 XT on RADV (Mesa); Vulkan 1.4. `/dev/dri/renderD128` is open to the
  session, so Claude Code running there reaches the GPU directly, no extra permissions needed.
- Verified (Linux; a Windows path would be `user://` or a relative one, since `/tmp/x.png` is `\tmp\x.png` on the current drive): `.tools/godot/godot --path . --resolution 960x540 -- --console-exec="wait 180; state render; screenshot /tmp/x.png;
  quit"` draws on the GPU (`Vulkan 1.4.354 - Forward+ - Using Device #0: AMD Radeon RX 6950 XT (RADV NAVI21)`), GDGS picks its
  **Compute** backend, 59 fps in the sandbox at 960x540. The window opens on the desktop for the length of the run.
- VRAM in use: `/sys/class/drm/card1/device/mem_info_vram_used` (bytes); total in `mem_info_vram_total`.
- Headless runs (`--headless`) still have no GDGS backend and a 64 x 64 px viewport; tests that need screen sizes set the
  root window size themselves.
- **A locked screen stops the window drawing** (M10-T100, 2026-12-03). While the GNOME session is locked
  (`loginctl show-session <id> -p LockedHint` says yes) the compositor sends the game window no frame events: on Wayland Godot's
  backend stops drawing for stretches while the game runs on at full rate (`Engine.get_frames_drawn()` stands still, so
  `screenshot` saves the same stale frame again and again, during cinematics and in plain flight alike), and on X11 (XWayland)
  every frame waits out vsync and the game crawls at 1 fps. Check the lock before reading a frozen or slow window as a bug.

## Sharing one machine between agents (2026-11-13, M7)

Parallel agents used one exclusive lock for every Godot command, so a 15-minute import-plus-GUT wrapper made two others wait 10
minutes each on a 20-core machine. Only two things really conflict: writes to the import cache (`godot --import` into `.godot/`)
and builds into `assets/generated/`; tests, the compile check, smokes and renders only read them. `scripts/godot_lock.sh` is a
read/write lock (shared for readers, exclusive for writers, a gate so a waiting writer is not starved) with one fixed order
(Godot, then GPU, then bench), and `scripts/scratch_project.sh` gives an agent a private `.godot/` and `assets/generated/`
(btrfs reflink copies) when it must swap or rebuild assets for a comparison.

## Container findings (implementation sessions)

- `github.com/<org>/<repo>/releases/download/...` **works** through the proxy (Godot 4.7.2 zip and export templates both 200).
- `git clone --depth 1 --branch <tag> https://github.com/...` **works** (GUT v9.7.1 and GDGS v3.3.0 cloned in ~1.4 s each).
- `github.com/<org>/<repo>/archive/refs/tags/*.zip` (codeload) returns **403**. Do not use archive zips.
- `api.github.com` REST and `gh` GraphQL are blocked unless the repo is attached with `add_repo`. Not needed for setup.
- `docs.godotengine.org`, `godotengine.org`, `*.readthedocs.io`, `*.github.io` are **not reachable** from the container (403/ENOTFOUND). Read docs via `raw.githubusercontent.com` (e.g. `godotengine/godot-docs`) or rely on these notes.
- Tools present: `python3` 3.13 with `numpy` 2.5 and `Pillow` 12.3, `curl`, `wget`, `unzip`, `git`, `git-lfs`, `xvfb-run`/`Xvfb`, `libvulkan.so.1`, `libGL.so.1`, X11 client libs. No GPU, so **no splat rendering can be verified in the container**. 4 CPUs, 15 GB RAM.
- Godot export templates (`Godot_v4.7.2-stable_export_templates.tpz`) are downloadable but not required for M1 (we run from the editor binary).

## Long-term design research (verified 2026-10-19, Godot 4.7.2 source and GDGS v3.3.0 source; the GDGS rows are historical since M4-T31)

| Question | Finding | How |
|---|---|---|
| Official double-precision builds? | **None.** `…/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.double.zip` and variants return 404. A double build needs `scons precision=double` (SConstruct adds `REAL_T_IS_DOUBLE`, binaries get a `.double` suffix) for the editor *and* export templates | HEAD requests; `SConstruct` lines 192, 596, 1043 at tag `4.7.2-stable` |
| Jolt in a double build | Supported: `modules/jolt_physics/SCsub` appends `JPH_DOUBLE_PRECISION` when `precision == "double"` | sparse clone of `godotengine/godot` at `4.7.2-stable` |
| Jolt limits | `physics/jolt_physics_3d/limits/max_linear_velocity` default 500 m/s (range hint allows greater); `max_angular_velocity` default 2700 °/s; `max_bodies` 10240 | `modules/jolt_physics/jolt_project_settings.cpp` |
| GDGS at large coordinates | Not safe in any build: the compute registry packs model matrices (`PackedFloat32Array`) and the camera view matrix as float32 separately, so world-space precision is lost far from the origin. Floating origin is required regardless | `runtime/render/compute/gaussian_scene_registry.gd`, `gaussian_renderer.gd` |
| GDGS LOD / streaming | No LOD (upstream proposal: issue #32). Changing a node's `gaussian` calls `_sync_scene_resources()`, which re-merges and re-uploads all nodes' point data. Hidden nodes early-out in `gsplat_projection.glsl` (`if (is_visible < 0.5) return;`) but are still dispatched; the visibility flag lives in the per-node transform upload | GDGS v3.3.0 source |
| GDScript precision | GDScript `float` is 64-bit in every build; `Vector3` is float32 in official builds. Universe coordinates in script therefore cost nothing if stored as `float`s, not `Vector3` | Godot GDScript reference (known behaviour) |

## Offline TTS candidates (verified 2026-10-19, not dependencies yet)

| Candidate | Licence | Notes |
|---|---|---|
| Piper, `rhasspy/piper` | MIT | Archived: README says "Development has moved: https://github.com/OHF-Voice/piper1-gpl" |
| Piper, `OHF-Voice/piper1-gpl` (current) | **GPL-3.0** (`COPYING`) | "A fast and local neural text-to-speech engine that embeds espeak-ng for phonemization". GPL-3.0 matches this project. Voice models are separate downloads, each with its own `MODEL_CARD` licence ("Some voices may have restrictive licenses"); pick voices per card. `huggingface.co` (voice hosting) is **not reachable** from the container (CONNECT 403), so voice licences must be checked from a workstation |
| Kokoro, `hexgrad/kokoro` | Apache-2.0 (code; README: "Apache-licensed weights") | 82M-parameter model; uses espeak-ng for fallback phonemes |
| espeak-ng | GPL-3.0 | Rule-based formant synthesis; robotic, but fully code-generated with no model weights (a fit for radio chatter) |

## Debug console facts (verified 2026-10-19, Godot 4.7.2 source)

| Item | Finding | Source |
|---|---|---|
| Console key | `Key.KEY_QUOTELEFT = 0x0060` (96), the ` key; match on `physical_keycode` so it stays the same key on non-US layouts | `core/os/keyboard.h` |
| Engine messages into the console | `Logger` class ("Custom logger to receive messages from the internal error/warning stream") registered with `OS.add_logger()` / `OS.remove_logger()`. `_log_error` and `_log_message` "will be called from threads other than the main thread, possibly at the same time", so guard with a `Mutex` | `doc/classes/Logger.xml`, `doc/classes/OS.xml` |
| Command-line arguments | Pass custom arguments after `--` and read them with `OS.get_cmdline_user_args()`; the engine ignores them by design | `doc/classes/OS.xml` |
| Device polling | `Input.get_joy_axis`, `Input.is_joy_button_pressed`, `Input.is_physical_key_pressed`, `Input.is_mouse_button_pressed` exist, so actions can be evaluated per device class (needed to mask the keyboard while the console is open, because `Input` action state ignores GUI focus) | `doc/classes/Input.xml` |
| Slow motion | `Engine.time_scale` scales the `delta` of `_process` and `_physics_process`; above 1.0 each physics tick stretches (less precise), so the console caps it at 1.0 | `doc/classes/Engine.xml` |

## Software rendering in the container (verified 2026-10-20; the GDGS backend notes are historical since M4-T31)

- `apt-get install mesa-vulkan-drivers xvfb` works through the proxy and provides llvmpipe (Vulkan 1.4, CPU).
  `glslang-tools` gives `glslangValidator` for offline GLSL checks (strip Godot's `#[compute]` first line).
- `scripts/capture.sh "<console commands>"` runs the real game under `xvfb-run` with `--rendering-driver vulkan`;
  the console's `screenshot <path>` command saves frames. About 1 FPS at 1280x720.
- llvmpipe runs compute with 8-wide subgroups. GDGS's radix sort needs 32+, so the Compute backend declines
  (local patch) and GDGS renders through its Raster backend: good for geometry, layout, cockpit framing and
  compositing; Compute-only artifacts still need the human tester's GPU.

## Shaders that use Godot's built-in includes (verified 2026-11-01, Godot 4.7.2, M3-T25)

- A compute `.glsl` that does `#include "godot/scene_data_inc.glsl"` (the scene data UBO, as the lens flare add-on's and our motion
  blur's do) imports to an empty `RDShaderFile` under `godot --headless --path . --import`: the `godot/...` includes are only
  registered once a real renderer is up (`base_error` = "#include failed for file 'godot/scene_data_inc.glsl'", no versions). A
  non-headless `--import` compiles it. The import cache is not rebuilt unless the source changes, so a headless import leaves the
  broken one in `.godot/imported/`. We compile such shaders when the game starts instead (`RuntimeShader`); compiling at run time finds the includes.
- The export ships an imported `.glsl` as its `RDShaderFile` only, never the source, and `include_filter` does not add a file that
  has an importer (M4-T25, M4-T44). So the files `RuntimeShader` reads are imported with `importer="keep"` (Godot's "Keep File
  (exported as is)"), which copies the raw file to the same `res://` path; the vendored lens flare's shader is added by our export
  plugin (`addons/scs_export`), since its folder is not ours to edit. `test_runtime_glsl_export` checks both.
- Forward+ velocity buffer (`needs_motion_vectors`): a render-thread RG16F texture, `prev_uv - current_uv` per pixel (uv units), written
  by meshes (the hull depth proxies); it stays zero for the sky and for splats. Disabled compositor effects do not request it
  (`compositor_get_compositor_effects(..., true)` returns enabled ones only).
- The colour buffer lacks `TEXTURE_USAGE_CAN_COPY_FROM_BIT`, so `texture_copy` out of it fails; an effect that needs the frame as it was
  samples it and writes to its own scratch image.
- `RenderSceneBuffersRD.create_texture` takes 10 arguments in 4.7 (a trailing `discardable`).
- A `CompositorEffect` script cannot call its own methods from `NOTIFICATION_PREDELETE` ("null instance"); free RIDs inline.

## Linux export templates and the release build (M8-T15, Q9; verified 2026-11-19)

- Templates: `Godot_v4.7.2-stable_export_templates.tpz` (1.28 GB, from the 4.7.2-stable GitHub release), SHA-512
  `ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079`
  (checked by `scripts/setup_export_templates.sh`, which keeps only `linux_release.x86_64` and `linux_debug.x86_64` on Linux, and the
  four Windows files under Git Bash: "Godot editor and export templates on Windows" below).
- `scripts/build_release.sh` puts the templates where Godot's self-contained mode looks (`.tools/godot/._sc_` beside the editor,
  copies under `.tools/godot/editor_data/export_templates/4.7.2.stable/`; M9-T02; it was an `XDG_DATA_HOME` link before), so nothing
  under `~/.local` or `%APPDATA%` is touched, and on Linux `XDG_DATA_HOME=.tools/xdg` keeps the game's own data. It builds the native library, the assets, imports,
  exports the committed `export_presets.cfg` preset "Linux release" (excludes `reports/*`, `tests/*`, `docs/*`, `tools/*`,
  `scripts/*`, `addons/gut/*`, `references/*`, `native/*`; `embed_pck`) to `build/release/` and runs `scripts/release_smoke.sh`.
- Godot copies `libscs_native.so` beside the binary (the `.gdextension` is packed); ship both files together.
- A release binary rejects `--path`; `--headless -- --console-exec=...` works. A headless export's `state render` shows `gpu = none`.

## Godot editor and export templates on Windows (M9-T02; verified 2026-11-27)

- Editor: `Godot_v4.7.2-stable_win64.exe.zip` (86,013,866 bytes) from the 4.7.2-stable GitHub release. Upstream publishes only
  SHA-512 (`SHA512-SUMS.txt` in the release assets): `83decd58fdf67b9d657958a1ae6bf1929c20785315a81effe245874cdc57acb709bf868e00778a96984338c1b29dafdb453c6847747694621c6ecf5da2259993`.
  The download matched it, and its SHA-256, which `scripts/setup_godot.sh` pins, is
  `731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953`. The zip holds `Godot_v4.7.2-stable_win64.exe` (the editor)
  and `Godot_v4.7.2-stable_win64_console.exe` (a 198 KB wrapper). `--version` prints `4.7.2.stable.official.ed1daf0bf`.
- The console wrapper only runs as `<name>_console.exe` beside `<name>.exe` (renamed to `godot.exe` alone it exits with "Invalid
  wrapper executable name"). The script therefore installs `.tools/godot/godot.exe` (the editor; it prints to a pipe and passes
  the script's exit code through, so `GODOT` points at it) and `.tools/godot/godot_console.exe` (the wrapper, for a plain console).
- Templates come from the same `.tpz` and SHA-512 as Linux (that hash is the `export_templates.tpz` line of `SHA512-SUMS.txt`).
  The Windows files are `templates/windows_release_x86_64.exe` (109 MB), `windows_debug_x86_64.exe` (103 MB) and the matching
  `windows_release_x86_64_console.exe` and `windows_debug_x86_64_console.exe` (189 KB wrappers); `setup_export_templates.sh` keeps
  those four under `.tools/godot/templates/`.
- Both OSes export in self-contained mode: `build_release.sh` creates `.tools/godot/._sc_` and copies the templates to
  `.tools/godot/editor_data/export_templates/4.7.2.stable/` (with `version.txt`). Checked on Windows: an export from a scratch
  project found the release template there. `XDG_DATA_HOME` is ignored by Godot on Windows.
- Git Bash on a stock Git for Windows has no `unzip`; `unzip_member` (`scripts/lib_platform.sh`) falls back to Windows' bsdtar
  (`System32\tar.exe`), which reads zips (the GNU `tar` first on PATH does not).

## Windows export: PE resources and the D3D12 fallback (M9-T07; verified 2026-11-27, Godot 4.7.2, RTX 3060)

- **No `rcedit` needed.** Godot 4.7.2 edits the exe's PE resources itself (`application/modify_resources=true`; the editor binary
  has no `rcedit` setting any more). A scratch export and the real one both show, through PowerShell's `(Get-Item exe).VersionInfo`,
  `FileVersion` and `ProductVersion` `0.9.0.0` then, `0.5.0.0` from v0.5.0 on (from `application/config/version`, left empty in the preset's own fields),
  `ProductName`, `FileDescription` and `LegalCopyright` from the preset, on the game exe and on the console wrapper alike (the
  template itself says `4.7.2` and "Godot Engine"). The icon resources were read back out of the exe with a small PE resource
  walker: the 16, 32, 48, 64, 128 and 256 px entries are byte-identical to those in our `icon.ico`; Godot drops the 24 px entry.
  `ExtractAssociatedIcon` returns the icon as Windows reads it.
- **The console wrapper needs `debug/export_console_wrapper=2`** ("Debug and Release"). The value 1 ("Debug Only", Godot's default)
  writes no `space-combat-sim.console.exe` in a release export.
- **Icon:** the preset points at `res://assets/generated/app_icon/icon.ico`, built by `tools/procgen/assets/app_icon.py` (so
  `scripts/gen_assets.sh` must run before an export; `build_release.sh` stops with a message when the file is missing). The
  preset excludes that folder from the pack.
- **The D3D12 fallback needs nothing extra in the zip.** The template links Mesa's NIR to DXIL translation statically and loads the
  system `d3d12.dll` and `dxgi.dll`; the Agility SDK files (`D3D12Core.dll`, `d3d12SDKLayers.dll`, `WinPixEventRuntime.dll`) are
  optional and only copied by the export plugin when the project's Windows driver is `d3d12`. Proof: the unzipped release (the
  four files only: exe, console exe, pck, `scs_native.dll`) run with `--rendering-driver d3d12` printed `D3D12 12_0 - Forward+ -
  Using Device #0: NVIDIA GeForce RTX 3060`, `render.driver = d3d12`, 60 fps, and drew the tutorial's opening; the default run
  printed `Vulkan 1.4.341 - Forward+`, `render.driver = vulkan`. `application/export_d3d12` and `application/export_angle` stay
  at `0`; the three values 0, 1 and 2 of `export_d3d12` produced the same files here.
- **Size:** the pack is 1.37 GB (`space-combat-sim.pck`), the zip 282 MB with the game exe (109 MB), the console wrapper (113 KB)
  and `scs_native.dll` (7.8 MB). `tar.exe` (bsdtar) writes the zip; there is no `zip` in a stock Git Bash.

## Parity recordings across platforms (M9-T05, D9.5; verified on Linux 2026-12-05, Windows in M9-T10)

- **Jolt is not cross-platform deterministic** (decision D9.5, `docs/architecture.md` §23) in Godot 4.7.2 (`modules/jolt_physics/SCsub` never defines
  `JPH_CROSS_PLATFORM_DETERMINISTIC`), so a recording that passes through Jolt's step is Linux-only bit-exact. Same-machine
  determinism holds: a second run in one process, one thread against six, and the threaded step against the delayed one all
  gave the same bits on Linux for every Jolt case.
- **The engine's trig is the host's libm.** `Basis.from_euler` takes 32-bit `sinf`/`cosf` from glibc, which are not correctly
  rounded: 1.3 % of 200 000 seeded angles in [-30, 30] give a value one ULP from the 64-bit `sin` rounded to 32 bits. Windows'
  runtime will differ elsewhere, so seeded turned inputs use `PortableBasis` with glibc's values stored where they differ
  (`tests/fixtures/parity/README.md`, "M9-T05"). This assumes the 64-bit `sin`/`cos` of Windows' runtime round to the same
  32-bit values as glibc's (both are within an ULP in 64 bits); T10 confirmed it ("The Windows runner's answers" below).
- **The switch:** `ParityFixture.exact()` is true on Linux only; `SCS_PARITY_WINDOWS_MODE=1` forces the Windows mode on Linux
  to exercise it. Recording refuses in the Windows mode.

## The Windows runner's answers (M9-T10; verified 2026-12-06, `windows-2025`, commits `ced5a9af` and `1f9eee48`)

Evidence: the Windows full run 47600699810 (`ced5a9af`, manual trigger, `GUT_SLOW=1`) and the push runs 47599169247 and
47602795761 (quick tier and release zip). Nothing differed from Linux where the plan expected bit-exact results.

- **Parity:** `maths_golden` passes in the DLL's cargo tests (443 of 443), so `libm` gives Linux's bits under MSVC. The
  exact-everywhere class (`contact_field`, `sweep_cells`, `damage_rules_parity`, `bolt_sync`, `hit_broad_phase`, `hit_scale`),
  `pilot_kernels` and the portable-input class (`capital_helm_parity`, `ram_sweep_cull`, `body_registry`) all matched Linux's
  recordings bit for bit. The Windows-mode files passed (`bolt_rows`, `core_state`, `driver_step`, `row_commands`, `sim_core`,
  `turret_kernel`, `beam_landing_parity`, `blast_landing_parity`, `brain_tolerance`, `flight_parity_fight`,
  `pilot_kernels_in_play`, `targeting_on_read`, `weapon_rows_battle`), as did the six live comparisons (`test_flight_step`,
  `test_flight_batch`, `test_brain_parity`, `test_brain_think_parity`, `test_turret_kernel`) and the C-runtime guard.
- **Engine arithmetic** (`hit_scale`, `bolt_sync`, `body_registry`): equal. Godot's `/fp:strict` build gives Linux's bits, and
  `body_registry`'s Jolt round trip on stored inputs too.
- **`PortableBasis`'s assumption** holds: with glibc's stored values, `capital_helm_parity` and `ram_sweep_cull` are bit-exact,
  so the Windows runtime's 64-bit `sin`/`cos` round to the same 32-bit values wherever the table has no entry.
- **`JSON.stringify` text:** the same. The digests (SHA-256 of the stored text) in `damage_rules_parity`, `contact_field` and the
  rest matched Linux's.
- **CRLF:** harmless. T06's `\r` stripping covers it: every console smoke's `expect_line` and `test_flight_parity_fight.gd:47`'s
  parse passed.
- **`.exe`:** moot. T02 installs `godot.exe`, and every Godot call on the runner went through it.
- **`timeout` and the console wrapper:** not exercised. The game always quit by itself, so `release_smoke.sh`'s timeout never
  fired. Whether killing the wrapper leaves the game running stays open for M9-T12 (Proton: the wrapper does not return,
  M9-T16).
- **gdext 0.5.5 on MSVC:** builds (`scs_native.dll`, 98 s cold, statically linked C runtime) and loads in the editor (the whole
  GUT suite) and in the export (the zip smoke). The quit: no hang. The zip smoke, unpacking included, took 24 s.
- **GUT duration** (AC2): 5 710 tests, 5 670 passing, 43 pending or risky, 0 failing, in 7 shards of 28 to 42 minutes each
  (249 runner-minutes; Linux's GUT shards take 28 to 35). The whole run took 56 minutes, under the job's 120-minute limit.
- **Release zip** (AC3): `space-combat-sim.exe`, `space-combat-sim.console.exe`, `space-combat-sim.pck` and `scs_native.dll`.
  Unzipped with Windows' `tar.exe`, it ran the tutorial's opening, exit 0, no `ERROR:` line. The runner has Visual Studio, so
  this run alone cannot show that no VC++ redistributable is needed; the statically linked C runtime (M9-T03) is what ensures
  it. The icon and version info were checked in M9-T07.

## Distroboxes for Arch, CachyOS and Linux Mint (M9-T14; verified 2026-12-04, distrobox 1.8.2.5, podman 6.2.0, Bazzite, RX 6950 XT)

`scripts/distrobox_setup.sh create|status|remove [arch|cachyos|mint|all]` makes the boxes below from digest-pinned images (the
digest is the manifest-list digest `podman images --digests` shows). Each box has its own home under
`~/.local/share/scs-distrobox/<box>` and the packages of its list in the script, installed on first entry (`--additional-packages`;
`create` enters each box once so a failure shows there). A box shares the host's kernel, `amdgpu`, `/dev/dri`, `/dev/input`
and the Wayland, X11 and PipeWire sockets.

| Box | Image and digest | glibc | Mesa | `vulkaninfo --summary` |
|---|---|---|---|---|
| `scs-arch` | `docker.io/library/archlinux@sha256:2c5ac1ad1892a11f26b77c0de62d15556ab4b11e97c166db9706f13e35ab77a7` (pulled 2026-12-04) | 2.44 | 26.3.1 (`mesa 1:26.3.1-3`) | RX 6950 XT (RADV NAVI21), radv, Vulkan 1.4.363 |
| `scs-cachyos` | `docker.io/cachyos/cachyos-v3@sha256:b5fce51e717e49c17cf45bbe615bd740239921e891ab6fa9661cbfcac0d8165f` | 2.44 | 26.3.1 (`mesa 3:26.3.1-5`) | RX 6950 XT (RADV NAVI21), radv |
| `scs-mint` | `docker.io/linuxmintd/mint22.3-amd64@sha256:304bbf7ec2a61252962c5210467d231a141661490e8962f52fd4df7688370369` | 2.39 (Ubuntu 24.04) | 25.2.8 (`25.2.8-0ubuntu0.24.04.5`) | RX 6950 XT (RADV NAVI21), radv, plus an `llvmpipe` device |

- **Images:** the host CPU has avx2, bmi2, fma and movbe, so CachyOS is the `-v3` image (`cachyos/cachyos-v3`; repositories
  `cachyos`, `cachyos-v4` and `distrobox` also exist on the Hub, unused). Mint is 22.3 "Zena": the Hub also lists `mint23-amd64`
  ("23 Alfa") and `mint27-amd64`, both pre-release tags, so 22.3 is the current Mint. Mint's image is the base layer, not the
  Cinnamon desktop: `/etc/os-release` and `lsb-release` say Ubuntu 24.04.5, and `ldd --version` says "Ubuntu GLIBC 2.39".
- **Pad:** `/dev/input/by-id/usb-Microsoft_Microsoft(R)_2.4GHz_Transceiver_v9.0-if02-event-joystick` is visible in all three.
- **Audio:** `pactl info` in each reports `PulseAudio (on PipeWire 1.6.11)` over `/run/user/1000/pulse/native`, the host's server.
- **Display:** in the boxes `WAYLAND_DISPLAY=wayland-0` and `DISPLAY=:0` (XWayland) are set, so both the Wayland run and the
  XWayland run Mint needs (D9.6) are reachable from them.
- **Quirks:** Mint lists `llvmpipe` as a second Vulkan device because Mesa's software ICD is in its `mesa-vulkan-drivers`; a game
  run must pick the RADV one (T15). Arch and CachyOS list only RADV. `distrobox rm --rm-home` leaves the home directory behind,
  so `remove` deletes it itself. `create` takes about 20 s per box once the image is local; the Mint image is 2.1 GB, CachyOS
  1.2 GB, Arch 0.4 GB.
- **Checked:** `create` on an existing box does nothing; `remove` declines on `n`, removes container and home with `--yes`, and
  was proved on `scs-mint`, which was then recreated from the same digest (same results). `dev-box` was not touched.

## The Linux release in the distroboxes (M9-T15; verified 2026-12-05, commit `06e4d0df`, after T04)

The release was built with `scripts/build_release.sh` (smoke ok) inside a `scripts/scratch_project.sh <name> --staged` copy of
`06e4d0df`, so nothing uncommitted is in it; `libscs_native.so` is `1d4d5d1a...e02894`, the executable `a93a8667...2aca2`.
`scripts/distro_smoke.sh all` stages it in `reports/distro/release/` (a read-only copy; the boxes see the host's home at the same
path, so a true read-only `--volume` waits for a box recreation the maintainer must approve) and runs on the RX 6950 XT. Logs in
`reports/distro/<box>/`, screenshots in `references/screenshots/M9-T15 distros/<box>/` (both gitignored). Image digests are
given in full in the T14 section above.

**glibc floor** (`objdump -T`, highest `GLIBC_` version imported): `space-combat-sim.x86_64` 2.28, `libscs_native.so` **2.34**,
so the release's floor is 2.34, below Mint's 2.39. The early run before T04 (`cb168a31`) had a floor of 2.43 from one symbol,
`atan2f@GLIBC_2.43`, and Mint could not load the library; T04's `libm` removed the import, so no new build task is needed.

| Box | Image digest | glibc | Mesa | Driver / GPU | Smoke | Wayland / X11 (XWayland) | fps, pad on (Wayland, X11) | fps, locked (Wayland, X11) | Pad | Findings |
|---|---|---|---|---|---|---|---|---|---|---|
| `scs-arch` | `sha256:2c5ac1ad...77a7` | 2.44 | 26.3.1 | `forward_plus`, `vulkan`, RX 6950 XT (RADV) | ok | ok / ok | 59, 541 | 145, 358 | seen, mapping known | `libgtk-3.so.0` plugin warning |
| `scs-cachyos` | `sha256:b5fce51e...165f` | 2.44 | 26.3.1 | same | ok | ok / ok | 60, 469 | 145, 245 | seen, mapping known | same warning |
| `scs-mint` | `sha256:304bbf7e...0369` | 2.39 | 25.2.8 | same (also lists `llvmpipe`; the game picks RADV) | ok | ok / ok | 59, 506 | 145, 113 | seen, mapping known | none |

- **Two runs, both with T04's library.** "Pad on" is the overseer's run of 2026-12-05 01:13 (screen unlocked, the wireless
  Nintendo Switch Pro Controller on): `joypads.count = 1` in all three boxes under both display drivers, guid
  `0500d71f7e0500000920000000006803`. "Locked" is the final run at 10:12 on the release above: the session was locked, the
  outputs asleep and the pad powered off, so `joypads.count = 0` in the boxes (the host sees no pad either). The pad was
  therefore not re-seen on the final build.
- **fps.** Wayland is vsync-bound, so it reads the live output's refresh (59 to 60 at 01:13, 145 with the session locked).
  The X11 runs have vsync off and vary with the session's state; neither column is a benchmark. The first `state render`
  (10 ticks in) is a start-up reading; the table quotes the second, at 310 ticks.
- **Screenshots** of the final run, read by eye: all six show the same correct free-flight scene (Starfury, Babylon 5, planet,
  HUD, nebula) with `RENDER FORWARD_PLUS` and `GPU AMD Radeon RX 6950 XT (RADV NAVI21)` on the HUD; not black or garbled.
- **X11 under XWayland is held to about 1 fps with vsync on**, in every box and on the host itself (measured in the early run),
  so the script's X11 run passes `--disable-vsync`. It is a compositor throttle of a vsynced Vulkan XWayland window, not a
  distribution fault. The release defaults to Wayland (`display_server/driver.linuxbsd`). A native X server (Mint's default
  Cinnamon session) was not tested.
- **Warnings.** In the Arch-based boxes the Wayland run logs `Failed to load plugin: 'libgtk-3.so.0: cannot open shared object
  file'` (libdecor's GTK plugin, absent from the boxes' minimal package set; harmless, the window is drawn). The XDG decoration
  and `xdg-toplevel-icon` warnings come from the compositor, and the `SimCore: bodies in a tree with no world` warning shows on
  the host too. No `ERROR:` line in any run.
- **Audio** (final build, all three boxes): with the default audio driver the game's stream is an uncorked sink input of
  `space-combat-sim` on the host's PipeWire (`pactl list sink-inputs`). Hearing it is AC12's (H).
- **Headless smoke:** `release_smoke.sh` ok (tutorial, exit 0, no `ERROR:` line) in all three boxes.

## Windows under Proton (M9-T16, D9.7; verified 2026-12-05, umu-launcher 1.4.4, RADV Mesa 26.3.1, RX 6950 XT)

`scripts/proton_smoke.sh [<run id>] [--keep-prefix]` runs CI's `windows-release` zip under `umu-run`. Result on run
**47533277271** (commit `7ec8d1af`, zip `space-combat-sim-0.9.0-windows-x86_64.zip`, 295,591,704 bytes): every check ok.
Logs in `reports/proton/<run id>/`, screenshots in `references/screenshots/M9-T16 proton/<run id>/` (both gitignored).

| Check | Result |
|---|---|
| Headless tutorial smoke (`release_smoke.sh`) | ok: exit 0, no `ERROR:` line, `scs_native.dll` loaded |
| Vulkan window | `forward_plus`, `vulkan`, RX 6950 XT (RADV NAVI21), 60 fps at 310 ticks, screenshot correct |
| D3D12 window (`--rendering-driver d3d12`) | `forward_plus`, `d3d12`, same GPU, 60 fps, screenshot correct; the expected "vulkan is configured" warning |
| Pad | seen in both windows: `XInput Controller`, guid `0300fa677e0500000920000000007801`, mapping known |
| Audio | default driver, no `ERROR:` line and no fallback to the dummy driver (hearing it is not checked) |
| `user://` | `drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/space-combat-sim` in the prefix (`settings.cfg`, `logs/godot.log`) |
| Quit | no process of the prefix left after any game run (the script's detector sees `wineserver` and its helpers mid-run) |

- **Proton pinned: `GE-Proton11-7-x86_64`** (vkd3d-proton 3.1, `af89350c`), a version-named directory under
  `compatibilitytools.d`, run with `PROTONFIXES_DISABLE=1`, `UMU_RUNTIME_UPDATE=0` in the prefix `reports/proton/prefix/`. The
  Proton 10 builds the plan preferred fail the D3D12 window (below).
- **D3D12 crash on Proton 10:** `UMU-Proton-10.0-4` (vkd3d-proton `21a49c97`) and `GE-Proton10-34` (`bd3f5e3d`) abort about 3 s
  in with `Assertion failed: !status && "vkCreateComputePipelines"`; under it is a segfault (`c0000005`) in the host's
  `libvulkan_radeon.so`. It is not the project's content: the same release exe with an **empty project** (a camera and a box,
  no autoloads, no GDExtension, none of our shaders) crashes the same way, also with no harness variables in a fresh prefix.
  - Forward+ builds Godot's SDFGI compute pipelines at start-up whether a project uses global illumination or not
    (`RendererSceneRenderRD::is_dynamic_gi_supported` returns true, `init` calls `gi.init`, tag `4.7.2-stable`); no project
    setting skips it. With `threading/worker_pool/max_threads=1`, two runs both died right after compiling
    `SdfgiIntegrateShaderRD`. The same empty project with `--rendering-method mobile` (no SDFGI) runs on D3D12.
  - vkd3d-proton is the part that decides: Proton 10 with Proton 11's two `d3d12*.dll` files passes, Proton 11 with Proton 10's
    crashes. `VKD3D_CONFIG=nodxr` and disabling `VK_EXT_descriptor_buffer` change nothing.
  - Other Direct3D 12 games running on the same build do not contradict this: they ship their own shaders, not Godot's.
  - Players are little affected: the game asks for Vulkan on Windows (the release runs on it under `GE-Proton11-7`, the empty
    project under `UMU-Proton-10.0-4`; `GE-Proton10-34`'s Vulkan was not tried), and D3D12 passed on real Windows (M9-T07,
    RTX 3060).
- **Launching under Proton:** name the exe by its `Z:\` path. Given a Unix path, Proton starts it with `/unix` and the game's
  output never reaches a redirect. The **console wrapper** (`space-combat-sim.console.exe`) prints under a `Z:` path but does not
  return after the game has quit, so the script runs the game exe (which prints to a redirect itself under Wine) and only notes
  the wrapper's behaviour; Windows CI smokes the wrapper.
- **Harmless lines:** `WARNING: Failed to get SDR white level` (Wine), umu's `Executable not found: Z:\...` and GE-Proton's
  `unable to use parent for game drive`. `vram_total_gb` is -1 and the HUD says `total unknown`, as on Windows.
- **What this cannot prove** (D9.7): bit-exact parity with Windows (Wine supplies its own C runtime maths to the engine),
  Defender, file locks, the console wrapper, NVIDIA. Those stay with M9-T10 and M9-T12.
- **Not done:** the optional parity GUT files under the win64 editor.

## GitHub Releases from a tag (M9-T17, D9.8; measured 2026-12-05 on the merged base, `ced5a9af`)

- **Workflow:** `.github/workflows/release.yml`, run by a pushed `v*` tag or by hand (a dry run by default). `ci.yml` and it
  share four composite actions under `.github/actions/` (Godot and templates, the native library, the assets artifact, the
  Windows zip), so neither copies the other's steps. The tag must be `v` plus `config/version` (`scripts/check_release_tag.sh`).
- **Linux on `ubuntu-22.04`:** the oldest runner sets the glibc floor (`check_glibc_floor.sh` limit 2.35). The local build needs
  2.28 (executable) and 2.34 (`libscs_native.so`). GitHub retires that runner in April 2027.
- **Sizes:** the tarball `space-combat-sim-0.9.0-linux-x86_64.tar.gz` is 487 268 546 bytes (465 MB; the executable unpacks to
  2.8 GB with the pack embedded), made locally in 39 s. The Windows zip from CI is 465 660 643 bytes. Both are well under GitHub's
  2 GB per-file limit, which `release_checksums.sh` enforces.
- **Not yet proven on GitHub:** the manual run is offered only once `release.yml` is on the default branch, and a tag needs a
  push, so the first end-to-end run (a throwaway tag, its draft deleted after) waits for the maintainer's go-ahead.

## The Linux AppImage on the release (M9-T18, D9.8, AC15; measured 2026-12-05 on the merged base, HEAD `1f9eee48`)

- **Tooling, pinned and checked by SHA-256** (`scripts/setup_appimagetool.sh`, into `.tools/appimage/`; `docs/third-party.md`):
  appimagetool `1.9.1` (`ed4ce84f...`, 15 MB; the release's own digest agrees) and the type-2 runtime `20251108` (`2fca8b44...`,
  944 632 bytes, static-pie). The tool is unpacked once (`--appimage-extract`), so it needs no FUSE and no `mksquashfs`; it needs
  the `file` command. `scripts/build_appimage.sh` passes `--runtime-file` so the pinned runtime, not the one inside the tool, is
  embedded, `--comp zstd` (the default) and `--no-appstream`. A clean `ubuntu:22.04` container (curl, `file`, no `squashfs-tools`)
  built the same 453 093 880-byte file as the host.
- **Contents:** `AppRun`, `space-combat-sim.desktop` (`desktop-file-validate` clean), the icon (the existing `app_icon` asset's 256 px
  `icon.png` from T07, shared with the Windows `.exe`: a second icon was not needed), `usr/bin/space-combat-sim.x86_64` and
  `usr/bin/libscs_native.so` side by side. No system library is bundled (a test lists the files). 453 093 880 bytes against the
  tarball's 487 268 546; built in 12 s.
- **Needs `fusermount3`, not `libfuse2`:** the runtime mounts through its own static libfuse3 and calls the host's `fusermount3`
  (or `fusermount`). The Mint box has no `libfuse.so.2` and mounts fine. The bare Arch and CachyOS boxes had no `fusermount` at all
  (the AppImage printed "You might still be able to extract the contents..." and exited 127): `fuse3` was added to their package
  lists in `distrobox_setup.sh` and installed in the two boxes, as a default Arch desktop carries it. In the bare box
  `APPIMAGE_EXTRACT_AND_RUN=1` passed the release smoke; it leaves a 2.7 GB `appimage_extracted_<hash>` under `$TMPDIR`.
- **Smoke** (`scripts/distro_smoke.sh <box> --appimage`, the staged file read-only; the release smoke is exit 0 and no `ERROR:`
  line; the windowed runs print `state render` at 10 and at 310 ticks, the second is the steady fps):

| Where | glibc | Mesa | Release smoke | Wayland window | X11 window (vsync off) |
|---|---|---|---|---|---|
| host (Bazzite) | 2.44 | 26.3.1 | ok | `forward_plus`, `vulkan`, 60 fps | 520 fps |
| `scs-arch` (with `fuse3`) | 2.44 | 26.3.1 | ok | `forward_plus`, `vulkan`, 60 fps | 522 fps |
| `scs-cachyos` (with `fuse3`) | 2.44 | 26.3.1 | ok | `forward_plus`, `vulkan`, 60 fps | 543 fps |
| `scs-mint` (no `libfuse2`) | 2.39 | 25.2.8 | ok | `forward_plus`, `vulkan`, 60 fps | 512 fps |

  The release's glibc floor is 2.34 (the executable 2.28, `libscs_native.so` 2.34). Screenshots:
  `references/screenshots/M9-T18 appimage/<box>/`. The first run had `joypads.count` 0 everywhere (the wireless pad was off).
- **Pad run (2026-12-06, pad on, `distro_smoke.sh all --appimage --no-stage` then `host`, HEAD `8f055ea8`):** every box and the host
  ran ok (release smoke, Wayland and X11) with `Joypads: 1 at start`, `joypads.count = 1`, `Nintendo Switch Pro Controller`, guid
  `0500d71f7e0500000920000000006803`, mapping known. Steady fps at 310 ticks (Wayland / X11 vsync off): Arch 60 / 541, CachyOS
  58 / 36, Mint 60 / 250, host 145 / 18. The low X11 and CachyOS numbers are not a distribution fault: other agents were using the
  GPU during the runs and XWayland throttles a window (the same host window gave 520 fps on the earlier, quiet run).
- **Quiet-GPU rerun (2026-12-06, pad on):** `godot_lock.sh status` showed no holder and `gpu_busy_percent` read 5 4 5 0 0 1 1 1 0 0
  over 30 s before the run (4 after it). Every run ok with `joypads.count` 1; steady fps at 310 ticks, Wayland / X11 vsync off:
  host 60 / 473, Arch 60 / 539, CachyOS 60 / 562, Mint 60 / 528. So the low numbers above were load from other agents, not the
  AppImage or a distribution.
- **Lock leak found:** a box first started by `distrobox enter` inside `godot_lock.sh` keeps the lock's file descriptor while it runs
  (conmon holds it), so every writer queues behind it until the box stops. `distro_smoke.sh` now starts each box before taking any
  lock; a stuck writer queue with a `conmon` holder in `godot_lock.sh status` means `podman stop scs-<box>`.
- **Read-only:** the AppImage mounts as read-only squashfs and the staged copy and its folder are `a-w`; every run ended with no
  `ERROR:` line, no file beside the AppImage and nothing new under `build/linux/`. The game's files (settings, logs) go to `user://`.
- **Workflow:** `release.yml`'s Linux job packs the AppImage from the export after the tarball, smokes a copy of it from the runner's
  temp folder, and uploads it in `release-linux` beside the tarball, so `SHA256SUMS` covers it. Like the rest of `release.yml`, it
  is not proven on GitHub until the manual run or the throwaway tag.

## Shader pipelines and the warm-up on Metal (M9-T22; verified 2026-12-06, Godot 4.7.2, M1 MacBook Pro 2020, macOS)

Measured with the `pipelines` command and provider (`src/rendering/pipeline_watch.gd`): Godot's `PIPELINE_COMPILATIONS_*`
monitors and wall-clock frame times from the end of the scenario's build. 1920x1080, vsync off, started from the front end through
`user://autoexec.cfg` (a `--console-exec` run boots Main directly first, which pollutes the counts). "Worst" is the worst frame
after the first in space. These runs used the M1's saved settings, `upscaler fsr1` at `quality`
(0.67), `fxaa` and `texture_detail low`, not the defaults.

| Run (Godot shader cache warm) | Pipelines after load | First frame | Worst after | Loading screen added |
|---|---|---|---|---|
| Tutorial, warm-up off | 117 (surface 82, specialisation 31, canvas 4) | 50-58 ms | 47-48 ms | - |
| Tutorial, warm-up on | 0 | 30-32 ms | 22-26 ms | 338-347 ms (325 items, 231 pipelines) |
| Free flight `narn_frazi` bay launch, off | 91 (surface 62, specialisation 25, canvas 4) | 14-30 ms | 31-36 ms | - |
| Free flight `narn_frazi` bay launch, on | 0 | 24-25 ms | 16-17 ms | 170-173 ms (183 items, 177 pipelines) |

On a cold cache (`user://shader_cache` moved away), the tutorial with the warm-up off shows a 1212 ms first frame, then 393 ms and
122 ms. With it on: 213 ms first frame, worst after it 30 ms, and the loading screen 1.7-1.8 s longer. Free flight cold: 807 ms
then 344 ms off; with it on, 14-25 ms first frame, worst 21-43 ms, and 1.4 s added. Main's own build (`_ready`) also takes 0.5-1.1 s
of CPU behind the frozen loading screen. That build, not the shaders, was most of the spike's 725 ms frame.

- **`rendering/shader_compiler/shader_cache/*`** works on Metal: it fills `user://shader_cache/`, and clearing it makes the first
  run far worse (above). It caches the compiled shader code, not the pipelines.
- **Pipeline cache:** Metal has none in 4.7 (`user://vulkan/` stays empty). That is why the freeze came back every run.
- **Ubershaders** are always on in 4.7 Forward+, with no setting. Surface pipelines still compile synchronously the first time
  a surface is drawn, and the specialisations land a frame or two later.
- **Shader baker** is export-only, and for a metallib it needs Xcode's toolchain. It does not help development runs.
- **MoltenVK** (`--rendering-driver vulkan`) is no fix. Its first run took a 15 s first frame. Later runs, using its own pipeline
  cache, were still worse than Metal (first frame 276-287 ms, worst 77-92 ms).
- **Warm-up pitfalls:** a `BaseMaterial3D` changed during the build updates its shader at the end of the frame, after a warm-up
  draw would have used the old one, so calling `get_rid()` forces the update first. Empty multimeshes and idle particles draw
  nothing and need one-instance stand-ins. A mirrored transform or a `transparency` above 0 is its own pipeline. Canvas pipelines
  need each RS 2D primitive kind. `_process` delta is clamped by the physics step limit, so time frames by the wall clock.
- **Open:** the same numbers on the reference machine (Vulkan, RX 6950 XT): measured, "Shader pipelines and the warm-up on Vulkan" below.

## Shader pipelines and the warm-up on Vulkan (M9-T22, AC18; measured 2026-12-06, HEAD `c67cf3c2`, Godot 4.7.2, RX 6950 XT on RADV, Wayland)

Same method as the Metal section above (the `pipelines` and `warmup` providers, started from the front end through
`user://autoexec.cfg`, 1920x1080, "worst" = the worst frame after the first in space, 900 ticks of play), with the machine's own
data left alone: every run had a throwaway user dir and cache dir (`XDG_DATA_HOME`, `XDG_CACHE_HOME`, `MESA_SHADER_CACHE_DIR` on
Linux; the prefix's `%APPDATA%` and a cache dir of its own under Proton), default settings, `--audio-driver Dummy`, `read --gpu`
locks and a quiet GPU (no lock holder, `gpu_busy_percent` at most 6 for four readings 2 s apart) before each run. Per case the first
run starts with every cache empty (**cold**: Godot's `shader_cache/` and `vulkan/` pipeline cache, Mesa's cache), the next ones
reuse what it wrote (**warm**). The warm-up is switched with `set settings.shader_warmup false|true`. "Added" is the warm-up's own
`warmup.ms`. After a tutorial start with the warm-up on the caches hold about 17 MB (`shader_cache`), 3.0 MB (`vulkan`) and
6 MB (Mesa's). Free flight is `play free_flight 0 narn_frazi` (the bay launch).

- **Vsync:** on Wayland the host cannot turn it off (`The requested V-Sync mode Disabled is not available`), so those runs are held to
  60 fps and the frame times are wall-clock frames as they are (a hitch still shows in full). Under Proton vsync off works (475-760 fps).
- **Adaptive resolution (T23)** is on by default and ran its course in every run: the render scale at the end was 0.50-1.00 on the
  Wayland host (the window is 2400x1350 there, the compositor scales by 1.25) and 1.00 under Proton. It does not change a pipeline
  count, but it is T23's "should stay at 1.0" check: it did not, on this host with vsync held (about 0.5-0.9 in most runs).
  Fixed in T23 (the GPU's time judges it): "Adaptive resolution on Vulkan under Wayland".

**Host, editor build (`.tools/godot/godot --path .`), tutorial and free-flight bay launch:**

| Run | Pipelines after load | First frame | Worst after | Loading screen added |
|---|---|---|---|---|
| Tutorial, off, warm (2 runs) | 117 (surface 82, specialisation 31, canvas 4) | 195 ms | 55 ms (frame 1, +9 pipelines) | - |
| Tutorial, on, warm (2 runs) | 0 | 63-64 ms | 34-39 ms | 311-312 ms (334 items, 229 pipelines) |
| Free flight, off, warm (2 runs) | 91 (62, 25, 4) | 12 ms | 50-51 ms (frame 1, +10) | - |
| Free flight, on, warm (2 runs) | 0 | 7 ms | 26-35 ms | 140 ms (189 items, 177 pipelines) |
| Tutorial, off, cold | 117 | 2443 ms | 119 ms (frame 1, +9), 87 ms (+7) | - |
| Tutorial, on, cold | 0 | 132 ms | 36 ms | 4547 ms |
| Free flight, off, cold | 91 | 1698 ms | 135 ms (frame 1, +10) | - |
| Free flight, on, cold | 0 | 14 ms | 41 ms | 3571 ms |

**Host, release build (`build_release.sh` at the same HEAD; one warm run each, cold with repeats):**

| Run | Pipelines after load | First frame | Worst after | Loading screen added |
|---|---|---|---|---|
| Tutorial, off, warm | 115 (80, 31, 4) | 193 ms | 55 ms (+9) | - |
| Tutorial, on, warm | 0 | 61 ms | 43 ms | 304 ms |
| Free flight, off, warm | 91 (62, 25, 4) | 12 ms | 49.8 ms (+10) | - |
| Free flight, on, warm | 0 | 7 ms | 34 ms | 134 ms |
| Tutorial, off, cold | 115 | 2319 ms | 128 ms (+9), 96 ms (+7) | - |
| Tutorial, on, cold (5 runs) | 0 | 126-171 ms | 24-43 ms | 4.36-4.54 s |
| Free flight, off, cold | 91 | 1541 ms | 178 ms (+10) | - |
| Free flight, on, cold (4 runs) | 0 | 5-8 ms | 35-40 ms | 3.34-3.61 s |

**Distroboxes, release build, tutorial, Wayland (`--display-driver wayland`):**

| Box | Off, warm: after load, worst | On, warm: first, worst, added | Off, cold: first, worst | On, cold: first, worst, added |
|---|---|---|---|---|
| Arch | 115, 54 ms (+9) | 61 ms, 40 ms, 306 ms | 2330 ms, 127 ms | 4 runs: 144-160 ms; 31, 33, 33 and **51 ms** (frame 45, +0 pipelines); 4.50-4.54 s |
| CachyOS | 115, 55 ms (+9) | 61 ms, 44 ms, 313 ms | 2354 ms, 129 ms | 1 run: 95 ms; 28 ms; 4.58 s |
| Mint | 115, 54 ms (+9) | 62 ms, 22 ms, 311 ms | 2506 ms, 134 ms | 4 runs: 105-166 ms; 36, 48, **52** and **55 ms** (the 52 and 55 at frame 1, +0 pipelines); 3.47-3.85 s |

**Windows zip under Proton (CI run 47639489695, `c67cf3c2`; GE-Proton11-7, throwaway prefix, `scripts/proton_smoke.sh`'s launcher).**
Godot picked **`vulkan`** (`render.display = Windows`, `render.gpu` the RX 6950 XT; no D3D12 fallback was needed).

| Run | Pipelines after load | First frame | Worst after | Loading screen added |
|---|---|---|---|---|
| Tutorial, off, warm | 115 (80, 31, 4) | 270 ms | 82 ms (+9) | - |
| Tutorial, on, warm | 0 | 84 ms | 14.5 ms | 383 ms |
| Free flight, off, warm | 91 (62, 25, 4) | 15 ms | 71 ms (+10) | - |
| Free flight, on, warm | 0 | 7 ms | 14.4 ms | 163 ms |
| Tutorial, off, cold (3 runs) | 115 | 2.39-2.70 s | 152 and 174 ms (+9); one run 1023 ms (see below) | - |
| Tutorial, on, cold (3 runs, +1 watched) | 0 | 124-200 ms | 15, 16 and **63 ms** (frame 1, +0); one run 1021 ms (see below) | 4.6-5.0 s |
| Free flight, off, cold | 91 | 1674 ms | 1021 ms (see below) | - |
| Free flight, on, cold | 0 | 12 ms | 13.9 ms | 3.41 s |

- **1 s stalls under Proton, cold runs:** in the first batch, three of the four cold runs (tutorial off and on, free flight off) had
  20-23 frames of about 1020 ms, every 384 frames from frame 3, 0 pipelines in each, fps 19-38 for the run. Five later cold runs
  (one with the cache directories watched, which grew steadily and stalled nowhere) had none. Later runs showed the cause: the XWayland
  throttle (1 fps spells), see "Load stalls (M9-T31), Linux and Proton" at the end of this section.
- **Stray frames just over 50 ms on cold caches:** with the warm-up on, a cold run sometimes has one frame of 51-63 ms, always
  with 0 pipelines compiled in it and mostly the frame right after the first (Mint 2 of 4 runs, Arch 1 of 4, Proton 1 of 5; host 0 of 11,
  CachyOS 0 of 1). Every warm run is at most 44 ms. What the frame is was not looked into.
- **Result against AC18** (at most a handful of pipelines, no frame after the first over 50 ms): **pipelines: met everywhere**
  (117/115/91 to 0, in both scenarios, warm and cold, on the host, in the three boxes and under Proton). **Frames, warm cache: met
  everywhere** (host 26-43 ms, boxes 22-44 ms, Proton 14-15 ms; with the warm-up off the frame after the first is 50-82 ms with 9-10
  pipelines compiled in it). **Frames, cold cache: met on the host; not on every run on Arch, Mint and Proton**, the strays above.
  The loading screen is 0.13-0.38 s longer on a warm cache and 3.3-5.0 s on a cold one (the cold run without the warm-up pays 1.5-2.7 s
  for its first frame instead).
- **Maintainer's ruling, 2026-12-06:** the stray cold-cache frames of 51-63 ms (0 pipelines in them) are not a fail; AC18's Vulkan
  half is met on the warm-cache runs, and the cold numbers stay recorded as measured.

**Load stalls (M9-T31), Linux and Proton** (measured 2026-12-06 with the same builds, `c67cf3c2`; no fixes). Each run starts from the
front end through `user://autoexec.cfg` (`wait 60; play <scenario>; wait 300; quit`), 1920x1080, warm-up on unless noted, with a
throwaway user and cache dir. A **first launch** has every cache empty (Godot's `shader_cache` and `vulkan`, Mesa's) and the
executable's pages dropped from the page cache (`posix_fadvise`); a **later launch** reuses what the first wrote. On the Wayland host
every frame the window presents is counted (`WAYLAND_DEBUG=1`, the main surface's `commit` calls, stamped as they arrive on a pty):
"frozen" is a gap between presented frames over 100 ms. Times are seconds from the process start.

| Run (host, Wayland) | Window first shown | Main menu ready | Frozen at start | `play` to first flying frame | Frozen then |
|---|---|---|---|---|---|
| Release, tutorial, first launch | 0.67 | 4.68 | 3.44 s (from 1.25) | 7.4 s | 7.35 s (5.57 to 12.92) |
| Release, tutorial, later launch (2 runs) | 0.40-0.45 | 2.26-2.32 | 1.70 s (from 0.56-0.61) | 1.7 s | 1.66-1.67 s |
| Release, tutorial, warm-up off, first / later | 0.53 / 0.52 | 4.24 / 2.39 | 3.16 s / 1.68 s | 4.8 s / 1.5 s | 4.72 s / 1.49 s |
| Release, free flight bay launch, first launch | 0.46 | 4.29 | 3.21 s | 9.4 s | 9.33 s |
| Release, free flight bay launch, later launch | 0.46 | 2.30 | 1.67 s | 4.8 s | 4.76 s |
| Editor (`--path`), tutorial, first launch | 0.71 | 5.73 | 4.48 s | 7.9 s | 7.92 s |
| Editor, tutorial, later launch (2 runs) | 0.49-0.63 | 3.54-3.89 | 2.87-3.08 s | 1.8 s | 1.76-1.79 s |
| Editor, tutorial, warm-up off, later | 0.52 | 3.61 | 2.90 s | 1.6 s | 1.60 s |
| Editor, free flight, first / later launch | 0.64 / 0.53 | 5.69 / 3.63 | 4.43 s / 2.92 s | 9.5 s / 4.9 s | 9.46 s / 4.90 s |

- **The window does freeze, twice, and on every platform the same code runs.** After the first presented frame (0.4-0.7 s, before the
  front end exists) nothing is presented until the main menu is ready, and after `play` nothing is presented until the flying scene
  and the warm-up are done: 0 frames in those gaps, so the loading screen does not animate. First launch, release: 3.4 s then 7.4 s.
  Later launches: 1.7 s then 1.7 s (tutorial) or 4.8 s (free flight bay launch). The editor adds about 1.2 s to the start.
- **What the mission gap holds** (release, tutorial): the scene build is about 1.3-2.5 s (`play` to the `[mission]` line); the warm-up
  is 0.31 s warm and 4.7 s on a first launch (cold shader and Mesa caches); with the warm-up off the first launch's gap is 4.7 s
  instead of 7.4 s, a later one 1.5 s instead of 1.7 s. Free flight's build alone is about 4.6 s, its warm-up 0.13 s warm.
- **Not responding:** no `xdg_wm_base.ping` came from the compositor during any run (KDE, Wayland), so there was no prompt or greying to
  see, and Godot's Wayland thread would have answered anyway. A frozen 7.4 s window under X11 (XWayland, or Proton) is the case where
  a desktop's ping timeout (often 5 s) could fire; not observed here.
- **Proton** (the zip of CI run 47639489695, GE-Proton11-7, XWayland; Wine does not speak Wayland, so no per-frame trace: the game's own
  lines give the times, and the freeze is inferred from the same main-thread code): the Vulkan device line comes at 3.2-3.9 s (Wine's
  start, 0.5 s on Linux). Tutorial, warm-up on: main menu 8.4-9.0 s on a first launch (3 runs) and 6.8-7.2 s on a later one (2 runs);
  `play` to the warm-up's end 8.1-8.4 s first, 2.4 s later. Warm-up off: 3.3 s first, 1.9 s later. Free flight bay launch: 11.5 s first,
  6.7 s later (menu 8.6 s and 6.6 s).
- **Proton 1 fps spells (answers the 1 s stalls above):** 3 of the 15 later Proton runs ran at 1 fps for 7 to 100 s (Godot's `Project FPS`
  lines read 1; `wait 300` took 90 s), in the menu or in play, with 0 pipelines compiled, on a first launch and on a later one. That is the
  XWayland throttle `distro_smoke.sh` already records (a vsynced or not Vulkan window held to about 1 frame a second when the compositor
  stops sending frame callbacks), not the game: the same builds on Wayland never did it. The first batch's 1020 ms stalls (every 384
  frames) are the same thing. A Proton run that read 1 fps was thrown out of the numbers above.

## Adaptive resolution on Metal (M9-T23; verified 2026-12-06, Godot 4.7.2, M1 MacBook Pro 2020, macOS)

- **Vsync does not hold frames on Metal here.** With vsync on (`window_get_vsync_mode` 1) and the built-in display at 60 Hz
  (`screen_get_refresh_rate` 60), an empty window ran at 66-75 fps and the game at up to 141 fps. Frame times are not quantised to
  the interval, so `AdaptiveScale` sees headroom directly. Its probe-up path is for drivers that do hold frames (Vulkan FIFO).
- **GPU time:** `viewport_get_measured_render_time_gpu` is 0 on Metal, so the signal is the wall-clock frame time.
- **Numbers.** 1920x1080 with the default graphics settings (`upscaler native`, `smaa`, `texture_detail high`), vsync on, started
  from the front end through `user://autoexec.cfg`. "Inside" means frames within 1.1 x 16.67 ms since the scene started; the
  first 30 frames and stalls are left out.

| Run | Inside at 5 s | at 10 s | at 20 s | Scale |
|---|---|---|---|---|
| Free flight `narn_frazi` bay launch, off | 79.7 % | 60.4 % | 75.8 % | 1.0 throughout |
| Free flight bay launch, on (2 runs) | 96.4-97.3 % | 97.5-97.7 % | 98.6-98.7 % | 0.9, then 0.8 at 10 s, 1.0 by 20 s; 4 changes |
| Tutorial, off | - | 72.6 % | 85.3 % (at 30 s) | 1.0 |
| Tutorial, on | - | 97.4 % | 99.0 % (at 30 s) | 0.8 at 10 s, 1.0 by 30 s; 5 changes |

- **Open:** the reference machine (Vulkan, RX 6950 XT) should stay at 1.0 through the tutorial. That is the maintainer's check.

## Adaptive resolution on Vulkan under Wayland (M9-T23; verified 2026-12-06, Godot 4.7.2, RX 6950 XT, RADV, Wayland)

- **Setup:** the editor build, windowed, default settings, `--audio-driver Dummy`, a throwaway user and cache dir, `read --gpu`
  locks, a quiet GPU. `window_get_vsync_mode` 1, `screen_get_refresh_rate` 60, window 2400x1350 (the compositor scales by 1.25).
  A temporary per-frame trace in `Upscaler` logged the wall-clock frame, `viewport_get_measured_render_time_gpu` and the scale.
- **Vsync holds, the wall clock jitters.** Over 36 s the mean frame was 16.68-16.69 ms and only 4 frames reached 25 ms, so no
  vblank was lost; yet the time between `_process` calls lands either side of the interval: 5 % (bay launch) to 17 % (tutorial)
  of frames read 18-21 ms (over 1.1 x 16.67), each followed by one of about 15 ms (the pair sums to about 34 ms).
- **The GPU has room to spare:** 1.4-2.7 ms at native, 0.6 ms at 0.5. Fewer pixels changed nothing: the jitter was the same at 0.5.
- **Why it dropped:** judged by the frame time, "3 misses in 20" fired in 216 (bay launch) and 1579 (tutorial) of the 20-frame
  windows; the scale stepped down to 0.5 (6 changes) and the probe back up needs 180 frames with no miss, which the jitter
  almost never allows. Judged by the GPU's time, no window had a miss.
- **Fix:** the GPU's time judges where the driver reports one (any reading above 0, latched); a miss is a GPU time over the
  interval. Metal reports none, so the frame time still judges there.

| Run (about 40-60 s) | Before: scale at the end, changes | After: scale, changes | `inside_pct` (wall clock) |
|---|---|---|---|
| Free flight `narn_frazi` bay launch | 0.50, 6 | 1.00, 0 | 94.9 % before, 94.5 % after |
| Tutorial | 0.50, 6 | 1.00, 0 | 85.8 % before, 85.1 % after |

- **Still drops when GPU-bound:** with the target forced to 1.5 ms (a temporary build), the bay launch (GPU 1.75 ms at native)
  went to 0.5 in 1.2 s (5 changes) and, as the GPU's time fell outside the bay, back to 1.0 over the next 21 s (11 changes).
- **`inside_pct` under Wayland vsync** counts the jitter, not lost frames: 85-95 % with none lost. It stays the wall-clock
  share (the M1 numbers above use it).
- One run of five ran at 142-145 fps (vsync not holding; the scale stayed at 1.0); a re-run held 60 fps. Not investigated.

## The macOS release DMG (M9-T28, Q13; verified 2026-12-06, Godot 4.7.2, M1 MacBook Pro 2020, macOS 27, Xcode)

- **Template:** the pinned `.tpz` holds `templates/macos.zip` (124 MB), a `macos_template.app` with universal binaries only
  (`godot_macos_release.universal` 170 MB, `_debug` 186 MB). An `arm64` preset asks for `godot_macos_release.arm64` and fails
  without it, so `setup_export_templates.sh` adds the arm64 slices (`lipo -thin arm64`, 83 MB and 89 MB) to the verified zip.
  The slice keeps Godot's own signature until `sign_macos.sh` replaces it.
- **ETC2/ASTC:** Godot refuses an `arm64` or `universal` macOS export unless the project imports ETC2/ASTC, so `project.godot`
  sets `rendering/textures/vram_compression/import_etc2_astc.macos=true`: only an editor on macOS imports them; Linux and Windows
  import and export as before. The first import after the change took 8 min 27 s on the M1 and `.godot/imported` grew from
  2.4 GB to 4.7 GB. The export then packs both formats whatever the preset's `texture_format/*` say (520 `.s3tc.ctex` and 520
  `.etc2.ctex`); the game picks the S3TC/BPTC files first, which the M1 reads, so the ETC2 copies are unused weight. Since T31 the
  export plugin leaves them out ("Load stalls on the M1").
- **Bundle:** `Contents/MacOS/space-combat-sim` (arm64, 83 MB), `Contents/Frameworks/libscs_native.dylib` (7 MB; Godot moves a
  macOS `.gdextension` library there and the export finds it: `perf.native_loaded = true`), `Contents/Resources/space-combat-sim.pck`
  (4.9 GB), the icon converted by Godot from the generated 256 px `app_icon/icon.png`. The app is 4.7 GB; the export takes 20 s
  after the import. A DMG of it (`hdiutil` ULFO, HFS+, with the Applications link) is 745 MB, made in 36 s.
- **Unsigned export (2026-12-06):** `release_smoke.sh` on `Contents/MacOS/space-combat-sim` passed (tutorial, exit 0, no `ERROR:`,
  47 s); a windowed run showed `forward_plus`, `metal`, `Apple M1 (Apple7)`, 120 fps at 960x540, and wrote its screenshot and data
  under `~/Library/Application Support/Godot/app_userdata/space-combat-sim/`. No pad was connected (`joypads.count = 0`), so
  whether SDL needs the Input Monitoring permission under the hardened runtime is still open.
- **Names after T30 (Q14):** Godot names the bundle's executable, its `.pck` and `CFBundleName`/`CFBundleDisplayName` after
  `application/config/name`, not after the `.app` file name, and the preset has no name option; `build_release.sh` therefore sets the two
  plist keys to "B5 Space Combat Sim" with `plutil` before signing, and the executable and pack inside keep `space-combat-sim`. The
  other platforms' file names changed with their export paths (`B5-Space-Combat-Sim.x86_64`, `.exe`, `.console.exe`, `.pck`);
  the older notes above keep the names they were measured under.
- **Entitlements: none.** Godot's GDScript needs no JIT. Library validation stays on: the dylib and the app carry the same
  team's signature. Signed ad hoc under the hardened runtime, the app cannot load the dylib ("mapping process and mapped file
  (non-platform) have different Team IDs"), which is library validation working, not an entitlement to add.
- **Identity:** three "Developer ID Application" identities share one name on this Mac (issued 2026-07-13, 07-19 and 09-02), so
  `sign_macos.sh` signs by SHA-1 hash, picking the newest certificate start date at run time (today the 2026-09-02 one), or
  `SCS_SIGN_IDENTITY`. All three expire 2027-02-01: a stapled DMG keeps opening after that; a new build needs a renewed certificate.
- **Keychain access:** the first `codesign` with the key waits on a keychain dialog ("codesign wants to access key ...") that only
  the maintainer can answer (Always Allow). `sign_macos.sh` signs a throwaway copy of `/usr/bin/true` first and stops with exit 4
  after 90 s instead of hanging. Notarization goes through the notarytool keychain profile `scs-notary` (`SCS_NOTARY_PROFILE`);
  without it the script stops before submitting, exit 3.
- **Signed build (2026-12-06):** sign 56 s, DMG 726 MB in 69 s, notarization Accepted in 481 s, staple and `spctl` ok ("Notarized
  Developer ID"), smoke of the copied-out app ok. notarytool answers "A required agreement is missing or has expired" until a newly
  accepted Apple Developer agreement reaches it (minutes). The pad works under the hardened runtime with no Input Monitoring prompt.
  A window behind another app is throttled to 1 fps by macOS, so frame rates need the game window in front.

## The display name and the release file names (M9-T30, Q14; 2026-12-06)

The name players see is **"B5 Space Combat Sim"** (window title through `AppIdentity`, Windows product name and file description,
Linux `.desktop` `Name`). `application/config/name` stays `space-combat-sim`, so `user://` is still `.../app_userdata/space-combat-sim/`
on every OS. Current file names: `B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz`, `-x86_64.AppImage`, `-windows-x86_64.zip`;
inside them `B5-Space-Combat-Sim.x86_64`, `B5-Space-Combat-Sim.exe`, `.console.exe` and `.pck`. Godot names the `.pck` and the console
wrapper after the export path, so the preset's `export_path` is the one place the executable's name lives. The measurements above
this section keep the names the files had when they were taken (`space-combat-sim.*`).

## Load stalls on the M1 (M9-T31; verified 2026-12-06, Godot 4.7.2 release template, M1 MacBook Pro 2020, macOS 27)

- **Measuring:** the `LoadWatch` autoload writes `[load] start ...` (process start to the menu, or to space for a scripted start)
  and `[load] play ...` (Play to the first frame in flight) to the log, each with the longest gap between frames, and the `load`
  provider holds them (`beach_balls`: gaps of 2 s or more). `--front-end` keeps a console script at the menu, so
  `open -n -a <app> --args -- --front-end --console-exec="wait 120; play free_flight 0 narn_frazi; wait 300; state load; quit"`
  times both. `open` brings the window to the front; stdout through `open --stdout` is block-buffered, so time from the game's lines.
- **Warm Metal cache (every launch after the first):** no beach ball. Release, 4.9 GB pack: menu 1.85 s (longest stall 1.78 s,
  the engine's start before the first frame), Play 0.81 s (Main's build 0.54 s, warm-up 0.18 s). Without the ETC2 copies: menu
  1.76 s (1.71 s), Play 0.68 s (0.66 s). Editor (`.tools/godot/godot --path .`): menu 3.2 to 3.5 s, all of it before the first
  frame (the debug editor binary loading the project), Play 0.78 to 1.19 s.
- **Cold Metal cache (the first time the app draws something on a Mac):** Apple keeps compiled shaders per app in
  `$(getconf DARWIN_USER_CACHE_DIR)<bundle id>/com.apple.metal/` (the editor binary, unbundled, uses `.../C/com.apple.metal/`).
  Godot's release template writes nothing to `user://shader_cache` and its `user://vulkan` pipeline cache stays empty on Metal,
  so Apple's cache is the only one. Cold: engine start to the first scene 10 s, the front end's build 7 to 8 s and its first frame
  10 to 26 s (menu after 28 to 45 s, stalls 18 to 26 s); Play 75 to 81 s, all of it one stall (Main's build 26 to 39 s, the warm-up's
  single frame 36 to 53 s). The maintainer's first play of `civilian_escort` in the installed app: warm-up 52.9 s, 181 pipelines.
  `sample` puts the time in `newRenderPipelineStateWithDescriptor` (AGX's backend compile) on Godot's worker threads while the
  main thread waits; `newLibraryWithSource` is negligible. With Apple's `32024/libraries` cache kept and only `functions` cleared,
  the first frame took 2.3 s and the warm-up 1.2 s. Deleting the cache folder while `MTLCompilerService` runs can leave later
  runs cold too (entries written to unlinked files). A rebuilt app, or one copied to a new path, kept the cache (T31's rebuilt
  `build/macos` app started warm).
- **What does not help (tried):** the shader baker (`shader_baker/enabled`) needs the Metal Toolchain (`xcodebuild
  -downloadComponent MetalToolchain`, 839 MB, installed on the M1 2026-12-06), a windowed export (a headless export bakes nothing)
  and a macOS 14 floor (MSL 3.1; at 11.0 `SceneForwardClusteredShaderRD` falls back to run time); baked, the cold run was as slow
  (first frame 89 s, menu 29 s, Play 81 s): it skips the MSL front end, not AGX's backend. The separate render thread
  (`rendering/driver/threads/thread_model=2`): `free_rid` errors and a SIGSEGV on a worker thread; dropped. Hidden instances, or
  instances behind the camera, still compile in the frame that first renders their scenario, and that frame waits for them; with
  no camera nothing compiles. Godot 4.7.2 has no way to compile pipelines while frames keep coming, so a cold first frame is one stall.
- **First launch of a new app (or one moved to a new path):** the process waits at `_dyld_start` with no CPU while macOS reads the
  bundle: 32.5 s with the 4.9 GB pack, 13.9 s with 2.6 GB, 0.9 s with a 1 MB pack. No window yet, so no beach ball, but the wait.
- **ETC2/ASTC out of the macOS pack:** the export plugin `scs_macos_textures` (`addons/scs_export/`) writes each texture with only
  its S3TC/BPTC file and an `.import` naming that alone: pack 4.90 GB to 2.59 GB, export 15 s, textures as before (menu and flight
  screenshots under `references/screenshots/M9-T31 load stalls/`).

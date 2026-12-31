# Architecture: Platforms

## 23. Platforms: Windows and other Linux distributions (M9)

The cross-platform contract: M9 as it is built (`docs/milestones/m9-windows-build.md`, the checks in `docs/research-notes.md`) and
the rules every later milestone keeps (§23.6, which `CLAUDE.md`'s "Platforms" section points to). The decisions keep their
milestone numbers D9.1 to D9.8, since D9 is already taken above; D13 carries the target change.

### §23.1 Decisions

| # | Decision | Why |
|---|---|---|
| D9.1 | **Assets are built once, on Linux.** The `assets` job builds `assets/generated/` and hands it to the Windows job as a CI artifact; the generator never runs on Windows in CI. It builds in parts, only what changed (§9.5). The asset cache key names `Linux` literally, so no other OS fills its own | One build, the same bytes on both platforms; the Linux cache keeps hitting |
| D9.2 | **The Windows runner builds the Windows release:** `scs_native.dll` with MSVC, the export with the Windows editor and templates. No cross-export from Linux for CI or a release; the zip run under Proton before a push is cross-built here (`build_release.sh --windows`, §23.4) | The DLL and the export tool chain are Windows binaries |
| D9.3 | **Windows is verified on CI.** No agent machine runs Windows, so a task's Windows half is proven on the runner after a push, which the maintainer does or authorises | The `windows` job per push (the quick tier, the release zip and its smoke) and `windows-full` (the whole GUT suite with `GUT_SLOW=1`; `workflow_dispatch`, and nightly from `main`, live since the work-in-progress merge `835d223c` of 2026-12-06) |
| D9.4 | **Linux does not change.** The Linux jobs, the "Linux release" preset (embedded pack) and `build_release.sh`'s Linux output are as before; per-OS code exists only where a path or a name differs, each behind one helper | The helpers: `native_lib_name` (`scripts/native_lib_name.sh`) and `NativeLib.library_file`, `is_windows` and `find_python` (`scripts/lib_platform.sh`), `ParityFixture.exact` (below). The renderer driver is Vulkan on both; Windows sets `rendering/rendering_device/driver.windows="vulkan"` with `fallback_to_d3d12=true`, `state render` names the `driver`, and the log warns when the fallback is in use (M9-T08) |
| D9.5 | **Jolt is not cross-platform deterministic.** Godot's `modules/jolt_physics/SCsub` (4.7.2 and 4.8) never defines `JPH_CROSS_PLATFORM_DETERMINISTIC`, so a recording that passes through Jolt is bit-exact on Linux only; same-machine determinism (§17.9) is all the repo claims | Windows mode below |
| D9.6 | **Other Linux distributions are checked in distroboxes** (Arch, CachyOS, Linux Mint) on the maintainer's Linux machine: `scripts/distrobox_setup.sh`, images pinned by digest, each box with its own home so its `user://` stays apart. A box shares the host's kernel, `amdgpu`, `/dev/dri`, `/dev/input` and the Wayland, X11 and PipeWire sockets | It tests a distribution's user space (glibc, Mesa's Vulkan driver, SDL's dependencies, the audio client libraries), not its kernel; each box holds only a default desktop's packages, so a missing dependency shows |
| D9.7 | **The Windows release also runs under Proton** (`scripts/proton_smoke.sh`, `umu-run`, one pinned build, its own prefix) on the Linux machine: the headless smoke, a Vulkan window, a D3D12 window, the pad | It proves the zip, the DLL's load, both renderers' start, `%APPDATA%` and the pad minutes after a push. It does not prove bit-exact parity (Wine has its own C runtime maths) nor Windows-only behaviour (Defender, file locks, the console wrapper) |
| D9.8 | **Releases are hosted on GitHub only:** a tag `v<version>` builds the Linux tarball and the Windows zip (an AppImage joins in M9-T18) and attaches them with `SHA256SUMS` to a **draft** release the maintainer publishes (§21.6). No `.deb`, no Flatpak, no store | Hosting, not wide distribution |

### §23.2 Parity across platforms (T04, T05, D9.5)

- **The native maths are the `libm` crate's** (`libm = "=0.2.16"`): the same bits on Linux and Windows, never the C runtime's. The
  guard `test_the_native_maths_never_reach_the_c_runtime` refuses the std transcendentals, `mul_add` and the trig builtins of
  gdext and glam in `native/src/**/*.rs` (tests excepted); `maths_golden` (a cargo test) hashes about 1 000 seeded results per
  function against Linux's recording. GDScript still calls the host's libm, so the six live native-against-GDScript comparisons
  hold to a measured ULP tolerance (§17.9) and stay exact elsewhere.
- **Recordings** (`tests/fixtures/parity/`) are made on Linux only. `ParityFixture.exact()` is true on Linux unless the variable
  `SCS_PARITY_WINDOWS_MODE=1` is set, which forces the Windows mode there, so the Windows mode is exercised on both platforms and recording refuses in it.
  Each parity file has a class: exact everywhere (stepped by hand, no Jolt), on
  `libm`, turned inputs made portable (`PortableBasis`, which stores the 1.3 % of angles where glibc's `sinf`/`cosf` is an ULP off
  the rounded 64-bit value), or Linux-exact with a Windows mode that compares what one run can show (one thread against six,
  threaded against delayed, two equal runs) with its existing tolerances. The classes are in `tests/fixtures/parity/README.md`.
- **Windows runner results** (M9-T10): `maths_golden` and the exact classes bit-exact against Linux's recordings, the Windows-mode
  files and the six live comparisons green, the whole GUT suite green (`docs/research-notes.md`, "The Windows runner's answers").

### §23.3 What each check proves

| Check | Proves | Does not prove |
|---|---|---|
| CI `windows` (per push) and `windows-full` | The DLL builds with MSVC and loads, the quick tier and the whole suite pass, the zip runs the tutorial's opening headless | How it looks or feels; the GPU; the gamepad |
| `scripts/proton_smoke.sh` | The zip starts under Wine on both renderers, `%APPDATA%`, the pad through Wine's input | Bit-exact parity; Defender; file locks; the console wrapper |
| `scripts/distro_smoke.sh` (boxes) | The Linux release runs on each distribution's glibc, Mesa and audio libraries; the release's glibc floor | Another kernel or another GPU driver |
| The guard and `maths_golden` | The native maths are `libm`'s, the same bits on both platforms | Anything GDScript or Jolt computes |
| A parity file forced into its Windows mode on Linux (`SCS_PARITY_WINDOWS_MODE=1`) | The Windows-mode path runs and holds its tolerances | Windows' own results (only the runner shows those) |
| `scripts/check_glibc_floor.sh` (release workflow) | No Linux binary needs a glibc symbol newer than the limit | That a distribution carries the other libraries (the boxes do) |
| (H) RTX 3060 PC, playtest checklist | Feel, the pad, sound, settings kept in `%APPDATA%`, fps | - |

### §23.4 Per-OS code and the scripts (T01, T03, T06)

- **The native library** is `bin/libscs_native.so` on Linux and `bin/scs_native.dll` on Windows (cargo gives the DLL no `lib`
  prefix). `bin/scs_native.gdextension` lists `linux.{debug,release}.x86_64` and `windows.{debug,release}.x86_64`; without an
  entry no `Scs*` class registers and `NativeLib.refusal` stops the game. Nothing else spells the file name: scripts call
  `native_lib_name` (`scripts/native_lib_name.sh`), GDScript `NativeLib.library_file()`.
- **Windows build:** MSVC with the C runtime linked statically (`native/.cargo/config.toml`, `+crt-static`), so the DLL needs no
  VC++ runtime DLL. A new crate must build that way; the Windows job proves it. Linux cross-builds the same DLL with cargo-xwin
  for the zip run under Proton before a push (`build_native.sh --target windows`, `build_release.sh --windows`; M9.6-T13); the
  api-custom bindings come from the Linux editor of the same version (one API dump for every platform). Windows locks a loaded DLL, so
  `build_native.sh` refuses while a Godot has it open.
- **Game files** go through `user://` and `res://` only: `user://` is `~/.local/share/godot/app_userdata/space-combat-sim/` on Linux
  and `%APPDATA%\Godot\app_userdata\space-combat-sim\` on Windows. No absolute or Unix path in game code, and nothing written beside
  the executable (the AppImage mounts read-only). Names the player types refuse Windows device names (`con`, `nul`, `com1` ...;
  `ControlProfile.is_valid_name`).
- **Scripts run under Git Bash** on Windows, never PowerShell or cmd. OS checks through `is_windows`, Python through `find_python`
  (`scripts/lib_platform.sh`: `.venv/Scripts/python.exe`, `.venv/bin/python`, `python3`, `python`). Python output and logs read
  back are stripped of `\r` (`tr -d '\r'`, `strip_edges`). `godot_lock.sh` runs unlocked without `flock` (`SCS_NO_LOCK=1` in CI).
  `timeout` stops only the console wrapper, so the smoke kills the game by name (`taskkill`); the settings path comes from
  `APPDATA` (`lib_tests.sh`). A Python test that needs `fork` skips where it is missing.

### §23.5 Release layouts (T07, T17, T18)

| Package | Contents | Made by |
|---|---|---|
| Linux export | `build/release/`: `B5-Space-Combat-Sim.x86_64` (pack embedded) and `libscs_native.so` | `build_release.sh` |
| Linux tarball | `B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz`: the two files and the icon (`space-combat-sim.png`) in one folder | `pack_linux_release.sh` |
| Linux AppImage (T18) | `B5-Space-Combat-Sim-<version>-x86_64.AppImage`: the two files, `AppRun`, the `.desktop` file and the icon; no system library | `build_appimage.sh` |
| Windows zip | `B5-Space-Combat-Sim-<version>-windows-x86_64.zip`, flat: `.exe`, `.console.exe`, `.pck`, `scs_native.dll` | `build_release.sh` under Git Bash |
| Windows installer (T329, releases only) | `B5-Space-Combat-Sim-<version>-windows-x86_64-setup.exe` (Inno Setup): the zip's four files, `LICENSE.txt`, `DISCLAIMER.txt` and `installed-files.txt`; per user into `%LOCALAPPDATA%\Programs` or the folder the player picks, no administrator rights; the Start menu and desktop shortcuts are the player's choice; an upgrade deletes what the old list names and the new one does not; `user://` is never touched | `build_windows_installer.sh` |
| macOS DMG (T28, T30) | `B5-Space-Combat-Sim-<version>-macos-arm64.dmg`, volume "B5 Space Combat Sim": `B5 Space Combat Sim.app` and an Applications link | `build_release.sh`, `sign_macos.sh` on the M1 |

The name shown on every OS is "B5 Space Combat Sim" (`AppIdentity.DISPLAY_NAME`, the window title; the export presets' product name and bundle name; the `.desktop` `Name`). `application/config/name` stays `space-combat-sim`, so `user://` keeps its folder (Q14).

The release workflow and `SHA256SUMS` are in §21.6. The Linux binaries' glibc floor is 2.34 (measured in M9-T15; Mint 22 has
2.39) and `check_glibc_floor.sh` fails the release above 2.35.

The macOS app's floor is 14.0 (`application/min_macos_version_arm64` in `export_presets.cfg`): the version is also what the shaders
are baked for, and baked for 13 the largest fail to load, print errors on every launch and compile at run time. Godot 4.8 itself
needs 13.0 (`vtool -show-build` on the template shows `minos 13.0`). Every Apple Silicon Mac can update to 14. An engine move reads
the new template's value, and a change here sets the preset, its test and the README's macOS line together.

A Mac's first launch compiles every shader (M10-T120; measured in `docs/research/m10-metal-shader-build.md`). Four things shorten it:

- **Baked shaders:** the preset's shader baker does the first half at export. It needs the editor in a window and Apple's Metal
  toolchain, so `build_release.sh` bakes on a Mac outside CI that has the toolchain (`xcodebuild -downloadComponent
  MetalToolchain`) and exports without it elsewhere.
- **Lazy loading:** `native/src/metal_shaders.rs` sets Godot's `GODOT_MTL_SHADER_LOAD_STRATEGY=lazy` before the renderer starts and
  repairs that mode's lost "preserve invariance" flag, without which models show holes. The variable set by hand wins.
- **Threads:** `threading/worker_pool/low_priority_thread_ratio.macos=0.75` lets 6 of 8 threads compile variants, not 2.
- **The queue** (§18.3) draws only what the game uses.

Linux and Windows keep the engine's defaults; the queue, its screen and the quit (§18.3) are the same there.

**The icon** is one asset, `app_icon` (`icon.ico`, `icon.png`), everywhere (T329). An exe, its console wrapper, the shortcuts and the
installer: the preset's `application/icon` and `SetupIconFile`. The running window and its taskbar entry: `config/icon` and, on
Windows, `config/windows_native_icon` in `project.godot`; without them Godot shows its own icon and prints nothing. The export packs
`config/icon` whatever the filters say, but the `.ico` only by the Windows preset's include filter. On Linux the AppImage's `.desktop`
entry names the window's class (`StartupWMClass`), so a desktop that ignores a window's own icon finds it once the AppImage is
integrated; a bare executable cannot hold one. On macOS the bundle's `icon.icns` serves Finder and the Dock, and the DMG's volume.

### §23.6 Keeping both platforms green (M9-T19)

The rules behind `CLAUDE.md`'s "Platforms" section:

- **CI:** every supported platform's job passes on every push (today the Linux jobs and `windows`). Linux is the reference: its
  recordings are the truth, and `tests/windows_quick_exclude.txt` stays empty. A test that fails on one OS only is fixed (or gets
  a task that fixes it before the milestone merges), never skipped there and never loosened on Linux.
- **Native maths** only through fully qualified `libm::` calls on every OS (§23.2); the guard lists every file under `native/src/`, so a new
  kernel is covered without touching the test. A new function or constant the kernels pass joins `maths_golden`.
- **Parity files:** a new one gets its class in `tests/fixtures/parity/README.md` and a non-Linux mode (today's Windows mode) when Jolt or
  engine trig is in its run (`PortableBasis` for turned inputs); recordings are made on Linux only, and `ParityFixture` refuses
  elsewhere.
- **Per-OS differences** stay behind the helpers of §23.4; a new one gets a helper, not an inline `uname` or `OS.get_name()` check.
- **New native dependencies** build on every platform's toolchain (Windows: MSVC and the static C runtime), and enter `docs/third-party.md` in the same commit.
- **The glibc floor** stays at or below `check_glibc_floor.sh`'s limit; a dependency or toolchain that raises it is a decision for
  the maintainer, not a limit change.
- **Milestone close-out** (`docs/agent-workflow.md`, "Milestone files"): before a milestone merges to `main`, each platform's full run
  (Windows: `windows-full` by `workflow_dispatch`) on the merge candidate, `scripts/distro_smoke.sh all` and `scripts/proton_smoke.sh` on that candidate's
  CI zip, all green.

### §21.6 The release builds (T15, AC10; M9-T07, T17)

- `scripts/build_release.sh` fetches the pinned export templates by SHA-512 (`setup_export_templates.sh`), builds the native
  library and the assets, imports and exports `Linux release` from the committed `export_presets.cfg` (reports, tests, docs,
  tools, scripts, GUT, references and `native/` left out) into `build/release/` (gitignored): one binary with the pack embedded
  plus `libscs_native.so`. Nearly all of its 15 minutes is the asset build.
- `scripts/release_smoke.sh` runs the binary headless with `--console-strict`, plays the tutorial's opening (`SMOKE_SCENARIO` for another scenario) for 600 ticks and quits: exit 0,
  no `ERROR:` lines. It is not part of `run_tests.sh` (it needs the build). The bench writes to `user://reports` in an export
  (T14, `BenchPaths`).
- **Windows (M9-T07, Q3):** under Git Bash the same script exports the `Windows release` preset into `build/windows/`: `B5-Space-Combat-Sim.exe`,
  `B5-Space-Combat-Sim.console.exe` (the wrapper the smoke runs, since the game exe prints nothing to a pipe), `B5-Space-Combat-Sim.pck` (the pack
  is not embedded) and `scs_native.dll`, then zips those four, flat, as `B5-Space-Combat-Sim-<version>-windows-x86_64.zip` (version from
  `application/config/version`). Godot edits the exe's icon and version info itself (no `rcedit`; `docs/research-notes.md`); the icon
  is the generated `app_icon` asset. `build_release.sh --no-gen` skips the asset build when `assets/generated/` is current.
- **The Windows installer (T329):** `scripts/build_windows_installer.sh` packs the same export with Inno Setup
  (`packaging/windows/installer.iss`, pinned by `scripts/setup_innosetup.sh`), and `scripts/installer_smoke.sh` installs,
  smokes, installs over and removes it (§23.5). Only `release.yml` builds it; CI's pushes keep to the zip.
- **Releases from a tag (M9-T17, D9.8):** `scripts/pack_linux_release.sh` packs the Linux export as
  `B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz` (the executable, `libscs_native.so` and the icon side by side in one folder).
  A pushed tag `v<version>` runs `.github/workflows/release.yml`: `scripts/check_release_tag.sh` insists the tag is `v` plus
  `application/config/version`, both packages are built and smoked, `scripts/check_glibc_floor.sh` holds the Linux binaries to
  glibc 2.35 (the build runner's), `scripts/release_checksums.sh` refuses a file of 2 GB or more and writes `SHA256SUMS`, and a
  **draft** release collects the files for the maintainer to publish (`docs/playtest.md`, "Making a release"). A normal push
  never runs it.

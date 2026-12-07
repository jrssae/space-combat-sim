# Milestone 9: Windows build and Linux distributions

> "A second platform." (`docs/roadmap.md`)

**Status:** **in progress** (2026-11-27). Branch `m9` was first cut from `m10` at `af5492c9`; on 2026-11-27 the maintainer
rebased it onto `main` (`02aeec99`, M8 accepted) and dropped M10's work (Q7, revised): M9's purpose is a Windows build of `main`,
and M10's changes are out of scope. M9 merges to `main` when accepted; `m10` picks up M9 from `main` afterwards.
**Re-based on `main` (2026-12-05, maintainer):** on 2026-12-04 M10's work in progress was merged into `main` (`d776625b`), so `m9`
(still on `02aeec99`) lacked 459 of `main`'s commits, and the local runs since had also used M10's generated assets with M9's
code. The maintainer paused M9: T20 merges `main` into `m9` and adopts M10's code (`libm`, parity classes), T21 retests every
earlier result on that base, and no earlier pass counts until T21 repeats it. Tasks T01 to T09 and T14 are reopened for that
retest; T17 is parked (its work in `stash@{0}`) until T21 restores it. Planned from two read-only reviews of `af5492c9`: a Windows
portability review and a parity and `libm` study (the controller's scratchpad, not in the repo; their findings are cited below
by file and line, checked against `af5492c9`). The maintainer answered their questions on 2026-11-25 and 2026-11-26 (Q1 to Q8).

**Windows session (2026-11-27, maintainer):** work continues on the RTX 3060 PC (Windows 11, Ryzen 9 5900X), which overrides
D9.3 for this session: agents build and verify the Windows side locally, with CI as the later confirmation (T09, T10). Rust
(MSVC), the VS Build Tools, Godot 4.7.2 and `gh` may be installed there; assets are generated on that PC for local use only (D9.1
stands for CI). The Linux-side tasks (T04, T05, T13, T14, T15) wait for the Linux machine. Agents commit on `m9` and ask before every push.

**Linux distributions (2026-12-03, maintainer):** M9 also checks the Linux release on Arch, CachyOS and Linux Mint, in
distroboxes on the maintainer's Linux machine (Bazzite 45, glibc 2.44, the RX 6950 XT reference machine; D9.6). T14 creates the
boxes and T15 runs the release in each. Both run on that machine, not on CI.

**Windows under Proton (2026-12-05, maintainer):** the Windows release zip from CI also runs under Proton (`umu-run`) on the
maintainer's Linux machine (D9.7, T16), an early check between a push and T10. It does not replace the Windows runner or the
RTX 3060 PC.

**GitHub Releases (2026-12-05, maintainer):** a pushed version tag builds a draft GitHub Release with the Linux tarball, a Linux
AppImage, the Windows zip and their checksums (D9.8, T17, T18). It is for hosting on GitHub, not wide distribution: no `.deb`,
no Flatpak, no store.

**macOS for development and play (2026-12-06, maintainer, Q9, Q10):** a local-only spike on the maintainer's 2020 MacBook Pro
(M1, 16 GB) proved the game runs on Apple Silicon: Godot 4.7.2's universal build, Forward+ on Metal, the native library built for
`aarch64-apple-darwin`, `maths_golden` green, the tutorial with no `ERROR:` line, `battle` 500 at a median tick of 5.7 ms (p99 8.8).
Two costs showed: the first cinematic shot of every run freezes 250 to 770 ms while about 110 shader pipelines compile, and the
docking-bay launch shots are GPU pixel-bound (16 to 23 ms a frame at 1080p, 5 to 7 at 960x540; `upscaler fsr1` brings them to 11).
M9 now makes macOS a supported platform for development and play (D9.9; T24 to T27) and adds two fixes that help every platform:
a shader warm-up behind the loading screen (T22) and adaptive resolution (T23). macOS CI, a macOS release and signing stay out.

Read `CLAUDE.md` first, then only the files a task names. Grep the big docs (`docs/architecture.md`, the M4 and M10 milestone
files); never read them whole. No agent machine runs Windows: everything Windows-only is proven on GitHub's Windows runner
(D9.3), so those tasks say so. Each task is one PR-sized unit and names a recommended agent model.

## Goal

The game runs on Windows x86_64 as it does on Linux: the native library built for Windows, the tutorial playable from a
release zip with the gamepad and the keyboard, Forward+ on Vulkan, `user://` under `%APPDATA%`. CI proves it on every push.
Linux stays the main platform and does not change: its CI, its release and its recordings stay green, and every later
milestone keeps both builds green.

The Linux release also runs on the distributions players are likely to use: Arch, CachyOS and Linux Mint, besides the
Fedora-based machine it is built on. The likely break is the C library: the native library is built on Bazzite against glibc
2.44, Mint's glibc is older, and a library that needs newer symbols than the system has will not load.

The hard part is parity. The fixtures in `tests/fixtures/parity/` are bit for bit and many are SHA-256 digests of whole
seeded battles (`ParityFixture.digest`). Rust's `f64::sin` and its kin call the platform C runtime (glibc on Linux, the
UCRT under MSVC), which differ in the last bit, and the engine's own trig and Jolt do the same on their side. Q1 settles it:
the native maths moves to the pure-Rust `libm` crate, and the tests that also depend on engine maths get a Windows mode.

## Planning questions (asked 2026-11-25, answered 2026-11-25 and 2026-11-26)

| Q | Question | Proposed answer (the reviews' recommendation) | Answer |
|---|---|---|---|
| Q1 | Parity on Windows: gate the bit-exact tests to Linux, switch the kernels to `libm`, or keep a second recording? | `libm` for the native half, a Windows mode for the rest | Maintainer: **the native kernels' transcendentals move to `libm` `=0.2.16` (MIT)**, bit-identical on Linux and Windows; the moved fixtures are re-recorded once on Linux. The six live comparisons of native against GDScript (`test_flight_step`, `test_flight_batch`, `test_brain_parity` (two tests), `test_brain_think_parity`, `test_turret_kernel`'s aim check) get a tight ULP tolerance instead. The 12 fixture files that depend on Jolt or engine maths stay bit-exact on Linux and get a Windows mode (1 against 6 threads and threaded against delayed in one run, run to run, the existing tolerances); the 3 fixable ones (`capital_helm`, `ram_sweep_cull`, `body_registry`) get trig-free or stored inputs; a `maths_golden` cargo test checks the DLL's maths on Windows without Godot. The finding that Godot 4.7.2's Jolt is not built with `JPH_CROSS_PLATFORM_DETERMINISTIC` is recorded |
| Q2 | Rust toolchain for Windows | MSVC on the Windows runner, or MinGW cross-compiled on Linux | Maintainer: **MSVC** (`x86_64-pc-windows-msvc`) on the GitHub Windows runner, static C runtime (`+crt-static`) so players need no VC++ redistributable. No MinGW |
| Q3 | Packaging | Embedded pack as on Linux, or `.exe` + `.pck` + DLL | Maintainer: **a zip folder** with the game `.exe`, the console wrapper `.exe`, the `.pck` and `scs_native.dll` (pack not embedded); an icon and version info; no code signing |
| Q4 | How much runs on Windows CI per push | All six GUT shards with `GUT_SLOW=1`, or a subset with the full run less often | Maintainer: **every push** runs Python, Rust, the import, the fast GUT files, the Windows export and a smoke run; **the full GUT run** (`GUT_SLOW=1`) runs on the milestone branch on manual trigger (`workflow_dispatch`) or nightly. Linux CI unchanged |
| Q5 | Renderer policy | Pin Vulkan, or allow Godot's D3D12 fallback | Maintainer: **Forward+ on Vulkan by default**; the D3D12 fallback stays allowed but is never silent: `state render` and the log name the driver in use |
| Q6 | The (H) play-test machine | | Maintainer: **another PC with an NVIDIA RTX 3060** (not the RX 6950 XT reference machine); results are labelled with that machine; the (H) checks are the tutorial with the gamepad and with the keyboard |
| Q7 | Base branch | `m9` from `main` once M10 merges | Maintainer: **`m9` from `m10`** (`af5492c9`). **Revised 2026-11-27: `m9` rebased onto `main` (`02aeec99`), M10's work dropped; see the status line** |
| Q8 | Where the plan is committed | | Maintainer: on `m9`, not pushed |
| Q9 | macOS after the M1 spike (2026-12-06): only platform-neutral perf fixes, macOS for development and play, or a full macOS platform (CI, release)? | macOS for development and play | Maintainer: **macOS development support in M9**: the plumbing, the scripts and the docs; no macOS CI job, release or signing (D9.9) |
| Q10 | The general fix for the M1's launch costs: shader warm-up, adaptive resolution, or both? | both, warm-up first | Maintainer: **both, the warm-up first** (T22, then T23) |
| Q11 | Adaptive resolution (T23): default, upscaler, floor; Windows checks of the warm-up? | on for weak GPUs only; FSR 1, floor 0.5; yes | Maintainer (2026-12-06): **on by default everywhere** (a strong GPU stays at native for lack of need); **FSR 1, render scale between 0.5 and 1.0**; the warm-up checked on Windows in T10 and T12 |
| Q12 | The scripts on macOS (T25): stock macOS has bash 3.2 and BSD tools, the scripts use bash 4+ and GNU options. Bash 3.2-safe scripts, or Homebrew `bash` and `coreutils`? | require Homebrew `bash` and `coreutils` | Maintainer (2026-12-06): **require Homebrew `bash` and `coreutils` on macOS**; the scripts pick bash 5 and the GNU tools through `lib_platform.sh` helpers; Linux scripts unchanged |
| Q13 | A macOS download (2026-12-06): which Macs, signed or not, where it is signed, what file? | Apple Silicon; notarized DMG; signed on this Mac first | Maintainer: **Apple Silicon only** (no Intel); **signed with the maintainer's Developer ID and notarized** (the name on the signature accepted); **signed and notarized on the M1 first, by a script**, reusing the App Store Connect API key from another of the maintainer's projects (its `.p8` stays outside this repo); CI builds and smokes an unsigned app, signing on CI decided later; **a DMG, notarized and stapled** |
| Q14 | The game's name on screen and on the downloads (2026-12-06)? | Display name changes; settings folder stays; file names change | Maintainer: the name shown everywhere is **"B5 Space Combat Sim"** on every OS (window title, macOS app and menu name, Windows product name, Linux `.desktop` name); the **settings and log folder stays** `.../app_userdata/space-combat-sim/` (no settings lost); **the download files are renamed** to match (`B5-Space-Combat-Sim-<version>-<platform>`, the executables and the macOS bundle with them) |

## Decisions

Labelled D9.x until T11 (docs) carries them into `docs/architecture.md`.

- **D9.1 Assets are built once, on Linux.** The `assets` job builds `assets/generated/` as today and hands it to the Windows
  job as a CI artifact; the generator never runs on Windows. The asset cache key's `${{ runner.os }}`
  (`.github/workflows/ci.yml:75,109,187`) becomes the literal `Linux`, so no other OS ever looks up or fills its own asset
  cache (the key string on Linux is unchanged, so its cache keeps hitting).
- **D9.2 The Windows runner builds the Windows release.** It builds `scs_native.dll` with MSVC and exports with the Windows
  editor and the Windows templates; there is no cross-export from Linux.
- **D9.3 Windows is verified on CI.** No agent machine runs Windows, so a task's Windows half is proven on the runner; CI only
  runs after a push, which the maintainer does or authorises (`CLAUDE.md`: agents do not push).
- **D9.4 Linux does not change.** The Linux jobs, the "Linux release" preset (embedded pack) and `scripts/build_release.sh`'s
  Linux output stay as they are; per-OS code exists only where a path or a name differs, each behind one helper.
- **D9.5 Jolt is not cross-platform deterministic.** Godot 4.7.2's `modules/jolt_physics/SCsub` defines `JPH_ENABLE_ASSERTS`,
  `JPH_DEBUG_RENDERER` and `JPH_DOUBLE_PRECISION`, never `JPH_CROSS_PLATFORM_DETERMINISTIC`; the repo already claims only
  same-machine determinism (`docs/milestones/m4-performance-and-scale.md:1264`, architecture §17.9). A recording that passes
  through Jolt is therefore Linux-only bit-exact.
- **D9.6 Other Linux distributions are checked in distroboxes.** Arch, CachyOS and Linux Mint run as distrobox containers
  (podman) on the maintainer's Linux machine, created by one script from images pinned by digest, each with its own home
  directory so its `user://` and dotfiles stay apart from the host's. A box shares the host's kernel, its `amdgpu` driver,
  `/dev/dri`, `/dev/input` and the Wayland, X11 and PipeWire sockets, so it tests the distribution's user space (glibc, Mesa's
  Vulkan driver, SDL's dependencies, the audio client libraries), not its kernel. Each box holds only what a default desktop
  install of that distribution has, so a missing dependency shows.
- **D9.7 The Windows release also runs under Proton on the Linux machine.** `umu-run` with one pinned Proton build runs
  CI's `windows-release` zip in a prefix of its own: the headless smoke, a Vulkan window, a D3D12 window (vkd3d-proton) and
  the pad. It proves the zip, the DLL's load, both renderers' start, `%APPDATA%` and the pad through Wine's input, minutes
  after a push. It does not prove bit-exact parity with Windows: Wine supplies its own C runtime maths, which the engine
  still calls (the native kernels do not since T04), nor Windows-only behaviour (Defender, file locks, the console wrapper).
  Those stay with T10 and T12.
- **D9.8 Releases are hosted on GitHub only, as a tarball and an AppImage for Linux and the zip for Windows.** A tag
  `v<version>` matching `application/config/version` runs a release workflow that builds and smokes all three and attaches them
  with `SHA256SUMS` to a **draft** release the maintainer publishes by hand. The AppImage uses the static type-2 runtime (no
  `libfuse2` needed on Mint 22 or Ubuntu 24.04), carries a `.desktop` file and a generated icon, and bundles nothing the system
  must supply (glibc, Mesa, the Vulkan loader, the audio and display client libraries). Each file must stay under GitHub's 2 GB
  per-asset limit.
- **D9.9 macOS is a development and play platform (Q9), and from Q13 a release platform for Apple Silicon.** Apple Silicon
  (`aarch64-apple-darwin`) only, with Godot 4.7.2's universal editor pinned by SHA-256, Forward+ on Metal, `libscs_native.dylib`
  built with rustup. The setup, asset, native and quick test scripts work on macOS with Homebrew; the parity files that are
  Linux-only bit-exact run in their non-Linux mode (T05's Windows mode) there. The release is a DMG holding the `.app` (arm64,
  the dylib in `Contents/Frameworks`), signed with the maintainer's Developer ID under the hardened runtime, notarized and stapled
  on the M1 by a script (T28); CI builds and smokes an unsigned app per push and the signed DMG is added to the draft release
  from the M1 (T29). No Intel Macs, no Mac App Store. Linux stays the reference platform and its outputs do not change (D9.4).

## Scope

- **Plumbing:** the `.gdextension`'s Windows entries, one per-OS library-name helper, `.gitignore`, reserved Windows file
  names refused as profile names.
- **Tools:** the Windows editor and templates pinned by hash; the DLL built with MSVC and a static CRT.
- **Parity:** `libm` in the kernels with a guard, `maths_golden`, the re-record on Linux; the Windows mode for the mixed tests.
- **Scripts:** the test and build scripts under Git Bash on the runner.
- **Release:** the "Windows release" preset and the zip folder; the renderer driver named in `state render` and the log.
- **CI:** a Windows job per Q4; the confirmation run.
- **Linux distributions:** the distroboxes (T14) and the Linux release run in each, with its glibc floor measured (T15).
- **Docs, the (H) play-test, the close-out.**

## Out of scope

- Generating assets on Windows (D9.1): the generator's CRLF writers (`core/panorama.py:158`, `core/manifest.py:328`,
  `assets/asteroids.py:314`) and its `/proc/meminfo` budget stay as they are.
- Linux-only tools: the bench, capture, sheet and VRAM scripts (`bench.sh`, `bench_quick.sh`, `capture*.sh`, `*_sheet.sh`,
  `scratch_project.sh`, ...). T11 marks them Linux only.
- Card-wide VRAM and the load average on Windows (`src/rendering/vram_reading.gd:10`, `src/perf/bench_report.gd:362,367,406`):
  they degrade cleanly ("total unknown"); documented, not ported.
- A Windows `performance_cores()` (`native/src/threads.rs:352`): on Windows it falls back to logical cores; results do not
  change (1 against 6 threads), only the default thread count. Documented, not ported.
- Code signing of the Linux and Windows builds, an installer, Windows on ARM; Intel Macs, the Mac App Store and signing on CI (macOS
  was listed here until it joined M9 on 2026-12-06, D9.9, Q13).
- Distribution kernels (CachyOS's kernels, Mint's HWE kernel), NVIDIA's proprietary driver and bare-metal installs: a distrobox
  shares the host's kernel and GPU (D9.6). Building from source on the other distributions (the setup, asset and test scripts):
  only the release is checked. Distribution packages (AUR, Flatpak, `.deb`, `.rpm`) and store listings: releases are a tarball
  and an AppImage on GitHub only (D9.8). Signing the release files (beyond `SHA256SUMS`) and AppImage self-update.

## Design: parity after the switch

The 22 fixture files under `tests/fixtures/parity/` (the portability review counts 23 `ParityFixture` users; T04 recounts)
fall into four classes:

| Class | Files | Linux | Windows |
|---|---|---|---|
| Exact everywhere already (no transcendental on the path) | `contact_field`, `sweep_cells`, `damage_rules_parity`, `bolt_sync`, `hit_broad_phase`, `hit_scale` | bit-exact, unchanged | bit-exact (`hit_scale`, `bolt_sync` rest on engine arithmetic under `/fp:strict`: T10 confirms) |
| Pure native, exact with `libm` | `pilot_kernels` | re-recorded (T04) | bit-exact |
| Native path exact, inputs built with engine trig | `capital_helm_parity`, `ram_sweep_cull`, `body_registry` | stored or trig-free inputs (T05) | bit-exact (`body_registry` makes a Jolt round trip: T10 confirms) |
| Jolt, GDScript gameplay or engine trig in the run | `bolt_rows`, `core_state`, `driver_step`, `row_commands`, `sim_core`, `turret_kernel`, `beam_landing_parity`, `brain_tolerance`, `flight_parity_fight`, `pilot_kernels_in_play`, `targeting_on_read`, `weapon_rows_battle` | bit-exact against the recording | Windows mode (T05): no recording read; 1 against 6 threads and threaded against delayed live in one run, two runs equal, the existing tolerances (hits within 10 to 20 %, behaviour mix within 5 points) and the structural counts |

Digests stay comparable across platforms once the bits are: `JSON.stringify(..., full_precision)` formats with Godot's own
`grisu2::to_chars`, and native digests are FNV-1a over `to_bits`. One switch decides the mode (`ParityFixture`, by
`OS.get_name()`); on Linux it can never take the Windows mode (a test holds that).

## Acceptance criteria

| # | Criterion | Kind | Done |
|---|---|---|---|
| AC1 | Windows CI per push: Python, Rust (with `maths_golden`), import, the fast GUT files, the Windows export and its smoke, all green on `m9` | A | |
| AC2 | Windows full run: the whole GUT suite with `GUT_SLOW=1` green once on the runner (manual trigger), its duration recorded | A | |
| AC3 | Release zip: the Windows export as a zip folder (game `.exe`, console `.exe`, `.pck`, `scs_native.dll`, icon and version info, no VC++ redistributable needed) runs the tutorial's opening headless on the runner, exit 0, no `ERROR:` line | A | |
| AC4 | Linux unchanged: the Linux CI jobs green, the Linux release built and smoked as at M8, its preset unchanged | A | |
| AC5 | Parity per Q1: the native maths never reach the C runtime (a guard test); `maths_golden` equal on Linux and Windows; the cross-platform classes bit-exact on both; the Linux-only class bit-exact on Linux and green in its Windows mode; the six live comparisons within their ULP tolerance | A | |
| AC6 | Cost of `libm`: `battle` 500 and 1 000 on the reference machine within 2 % (or the run-to-run noise) of the same commit without it; M4's line (median at most 8.0 ms, p99 at most 12.0 ms at 500; 7.42 ms and 9.22 ms after M4-T44) quoted beside the numbers | A | |
| AC7 | Renderer: `state render` names the driver (`vulkan` or `d3d12`) and the log warns when the fallback is in use (tests); Vulkan in use on the RTX 3060 PC | A | |
| AC8 | Docs: `CLAUDE.md`, `docs/architecture.md`, `docs/research-notes.md`, `docs/playtest.md` "M9 acceptance checklist", `docs/third-party.md`, `info.md` and the roadmap row as built | A | |
| AC9 | (H) On the RTX 3060 PC from the release zip: the tutorial start to finish with the gamepad and again with the keyboard; Vulkan in use; settings persist in `%APPDATA%`; no error in the log; fps noted | H | |
| AC10 | Distroboxes: `scripts/distrobox_setup.sh` creates `scs-arch`, `scs-cachyos` and `scs-mint` from digest-pinned images, does nothing for a box that exists, and removes them again; the digests, glibc and Mesa versions in `docs/research-notes.md` | A | |
| AC11 | The Linux release in each box: `release_smoke.sh` exit 0 with no `ERROR:` line; a windowed run under Wayland and one under X11 (XWayland), each with `state render` showing `forward_plus` and `vulkan` on the RX 6950 XT and a screenshot; the release's glibc floor (the highest `GLIBC_` version its binaries need) at or below Mint's | A | |
| AC12 | (H) In each box: the tutorial's opening with the gamepad, sound heard, a changed setting kept after a restart | H | |
| AC13 | Under Proton on the Linux machine (D9.7): CI's `windows-release` zip passes the headless smoke (exit 0, no `ERROR:` line), opens a Vulkan window and a D3D12 window, each with `state render` naming its driver and a screenshot, `state joypads` sees the pad, and `user://` lands in the prefix's `%APPDATA%`; the Proton build and the run id in `docs/research-notes.md` | A | |
| AC14 | Release workflow: a pushed tag `v<version>` (equal to `application/config/version`, or the run fails) builds the Linux tarball and the Windows zip, smokes both, and attaches them with `SHA256SUMS` to a draft GitHub Release; each file under 2 GB; a normal push does not run it | A | |
| AC15 | The AppImage on that release: runs from a `chmod +x` download with no `libfuse2` installed, passes the release smoke (exit 0, no `ERROR:` line) and a windowed Wayland run with `state render` (`forward_plus`, `vulkan`) and the pad in each distrobox and on the host, and writes nothing beside itself | A | |
| AC17 | macOS development (D9.9): on the M1 MacBook Pro, from a fresh clone, `setup_godot.sh`, `gen_assets.sh`, `build_native.sh`, the import and `run_tests.sh --quick` run unmodified and green; the tutorial and a free-flight docking-bay launch start with Forward+ on Metal and no `ERROR:` line; Linux outputs unchanged | A |  T25 met 2026-12-06: `run_tests.sh --quick` on the M1 (bash 5, GNU tools, no `PROCGEN_*`): Rust 443, Python 419 (33 skipped), GUT 2319/2319 in 177 scripts, both console smokes, exit 0 in 255 s; a staged scratch copy built native, imported and ran GUT; fresh clone of `5714f42b` (2026-12-06): `setup_godot.sh` 8 s, `gen_assets.sh` 37 min (peak 6.1 GB, memory budget from `vm_stat`), `build_native.sh` 138 s, import 288 s, `run_tests.sh --quick` 2319/2319 in 258 s, the tutorial and a `narn_frazi` free-flight launch headless (native loaded, no `ERROR:` line) and windowed (`forward_plus`, `metal`, 60 fps): **met** |
| AC18 | Shader warm-up (T22): after the loading screen, the tutorial launch and a free-flight docking-bay launch compile at most a handful of pipelines (Godot's `PIPELINE_COMPILATIONS_*` monitors), and no frame after the first in space takes over 50 ms, on the M1 (Metal), on the reference machine (Vulkan) and on Windows (T10's runner, T12's RTX 3060 PC); the loading screen's added time recorded | A | M1 met 2026-12-06 (117/91 to 0 pipelines, worst 26/17 ms, +0.35/0.17 s load); Vulkan measured 2026-12-06 (host, 3 boxes, Proton): 0 pipelines and worst 14-44 ms on a warm cache, but a stray 51-63 ms frame on some cold-cache runs (Arch, Mint, Proton), see `docs/research-notes.md`; maintainer 2026-12-06: cold-cache stray frames are not a fail, so the Vulkan half is met; RTX 3060 PC pending |
| AC19 | Adaptive resolution (T23, on by default, Q11): with it on, the free-flight docking-bay launch at 1080p on the M1 keeps at least 95 % of frames inside the display's frame time and the render scale returns to native where there is headroom; off, nothing changes; the reference machine stays at native scale through the tutorial | A || M1 met 2026-12-06 (bay launch 97.5 % inside vs 60.4 % off, back to 1.0 by 20 s; off unchanged); reference machine pending |
| AC21 | macOS DMG (T28): `scripts/build_release.sh` on the M1 writes an arm64 `.app` (the dylib in `Contents/Frameworks`) in a DMG, signed with the Developer ID under the hardened runtime, notarized (`notarytool` status Accepted) and stapled; `spctl --assess` and `stapler validate` pass; the app copied from the DMG passes the release smoke (exit 0, no `ERROR:` line) and a windowed Metal run; `user://` under `~/Library/Application Support`; the DMG under 2 GB | A | Met 2026-12-06: signed with the Developer ID (hardened runtime, no entitlements), notarytool Accepted in 481 s, stapled; `stapler validate` and `spctl` (DMG and the app inside: "Notarized Developer ID") pass; the release smoke of the app copied out of the DMG ok; windowed Metal runs from the DMG and from `/Applications` (`forward_plus`, `metal`); the pad works (maintainer, no Input Monitoring prompt); `user://` under `~/Library/Application Support`; DMG 726 MB |
| AC22 | macOS on CI and the release (T29): every push builds the dylib on a GitHub Apple Silicon runner, exports an unsigned `.app` from the Linux-built assets and smokes it; a script on the M1 adds the signed DMG to a tag's draft release and its line to `SHA256SUMS` | A | |
| AC23 | Display name (T30, Q14): the window title, the macOS menu bar and Finder name, the Windows file properties and taskbar, and the Linux launcher show "B5 Space Combat Sim"; the release files are `B5-Space-Combat-Sim-<version>-...` (tarball, AppImage, zip, DMG) with the executables named to match; settings and logs still under `.../app_userdata/space-combat-sim/`; every platform's release smoke green | A | macOS met 2026-12-06 (DMG, app name, title, user://); Linux and Windows open |
| AC24 | Load stalls (T31): from the installed signed app on the M1, the main menu shows and a mission starts without a spinning beach ball (the main thread answers the window server at least every 2 s while loading); the times to the menu and to flight are recorded before and after, first launch and later launches | A | |
| AC25 | Shorter test times (T32, from M10.5-T04's review): `scripts/run_tests.sh --jobs N` runs the GUT shards and the Python tests in parallel on one machine; the CI shard weights match a current green run; the review's removals and merges the maintainer approves are applied, each keeping the coverage the review names; the standard suite's wall time before and after recorded | A | S1/S2: serial over 2 h (maintainer); `--jobs 3` 70 min (4,197 s) on the maintainer's machine; CI's slowest GUT shard 1,846 to 1,422 s predicted (8 shards), Python 2,155 to 1,124 s. After R11 to R13 and S3: `--jobs 3` 68 min (4,079 s), exit 0 |
| AC20 | (H) On the M1 MacBook Pro: the tutorial and a free-flight launch in a non-Starfury hull with the gamepad, no visible freeze or judder at the first shots, settings kept after a restart | H | |
| AC16 | Both platforms stay green after M9: `CLAUDE.md` has a short "Platforms" section of rules every agent follows; `docs/architecture.md` a cross-platform section they point to; every new milestone file has a "Platforms" acceptance criterion and a close-out step that runs the full Windows run, `distro_smoke.sh all` and `proton_smoke.sh` before its merge to `main`; M10's "adopt M9" task is written | A | |

## Verified fine

The planning review found nothing to port here (details and evidence in `docs/research/m9-windows-review.md` §6; the parity
study behind Q1 is `docs/research/m9-parity-libm.md`):

- No per-OS branches in `src/`; `res://` and `user://` paths use `path_join` or `/`, and timestamps in file names strip `:`.
- No `res://` path whose case differs from the file on disk, no names differing only by case, no names illegal on Windows, no
  symlinks; the longest path is 59 characters.
- No CRLF files, and `.gitattributes` forces LF; the console tokenizer, the joypad mappings, JSON loading and `run_tests.sh`'s
  shard paths already tolerate `\r`.
- The native core has no `cfg(unix)`, `libc`, `std::os`, SIMD, `asm` or `build.rs`; threads are rayon and `std::thread`; the
  sysfs and `/proc` reads fall back quietly (the VRAM overlay shows "total unknown").
- 1 vs 6 threads and threaded vs delayed hold nothing platform-specific (no float reductions across threads; default-hasher maps
  are lookups only).
- Keyboard bindings use physical keys; `display_server/driver.linuxbsd` only affects Linux; `addons/scs_export` and the GLSL
  compute shaders are platform-neutral.
- Wall-clock limits in tests are reported on CI, not asserted, so a slower Windows runner does not fail them.

## Risks and open checks

Only a Windows machine settles these; T10 (confirm on the runner) or T12 (the play-test) records each answer.

- **CRLF in Godot's redirected output** on Windows, which every `expect_line` (`grep -qxF`) and the parse in
  `test_flight_parity_fight.gd:47` depend on (T06 strips `\r` either way).
- **A PE file without `.exe` under Git Bash** (`.tools/godot/godot`); T02 installs `godot.exe` so it does not matter.
- **`timeout` and the console wrapper:** killing the wrapper may leave the game running (`release_smoke.sh:14`).
- **The pad under SDL3 on Windows:** name, GUID vendor bytes, trigger rest values, the guide button (`PadLayout.detect`).
- **Vulkan or D3D12 on the RTX 3060**, and whether the D3D12 fallback needs files in the zip (the Agility SDK) to work at all.
- **GUT duration on the runner** (about 75 runner-minutes on Linux in six shards; Windows is usually slower: Defender, NTFS,
  process start) and the import of several GB of assets.
- **Engine arithmetic equality** for `hit_scale`, `bolt_sync` and `body_registry` (Godot builds with `/fp:strict` and
  `-ffp-contract=off`, `platform/windows/detect.py:408,739`, so they should match; unproven).
- **gdext 0.5.5 on MSVC** and the DLL's load in the editor and the export; a 5 s hang at quit from `Threads::drop`
  (`native/src/threads.rs:130-158`) would show in the smoke.
- **Nightly runs use `main`'s workflow and code:** GitHub schedules run on the default branch, so until M9 merges the full run on
  `m9` is the manual trigger. (Live on `main` since the work-in-progress merge `835d223c`, 2026-12-06.)
- **M10 after M9:** new kernels on `m10` written with std trig will fail T04's guard once `m10` takes M9 from `main`, and fixtures
  re-recorded on `m10` collide with T04's re-record; `m10` resolves both when it merges `main` after M9. (Resolved in M9: T20
  took `main`'s M10 work and adopted it; T19.)
- **The glibc floor on Mint:** `libscs_native.so` built on Bazzite (glibc 2.44) may need symbols newer than Mint's glibc (2.39 on
  Mint 22, Ubuntu 24.04); the game then refuses the library at start. Godot's own templates are built against an old glibc. If
  T15 finds the floor too high, a new task builds the release's native library against the oldest box's glibc (inside the Mint
  box, or with `cargo-zigbuild`); the dev build stays on the host.
- **The images:** CachyOS publishes `x86-64` and `x86-64-v3` images, and Mint's come from the `linuxmintd` account on Docker Hub;
  T14 confirms each works under distrobox 1.8 and records the choice.
- **X11 on Mint:** Mint's default Cinnamon session is X11 and the host runs Wayland, so the X11 run goes through XWayland, close
  to a native X server but not the same. `project.godot` asks for the Wayland driver, so the X11 run is the fallback path.
- **The plan's counts were taken on `af5492c9` (M10):** T04's call-site list and the Design table name M10-only files
  (`capital_helm_parity`, `beam_landing_parity`, the capital, beam and mine kernels). T04 and T05 recount them on `main` first.

## Play-test results

None yet. Results from the RTX 3060 PC are labelled with that machine (Q6).

## Working rules for M9

- **Order.** The table's order is the priority. T01 to T08 are built and verified on Linux (Linux green, the Windows paths
  written and read through); what only Windows can prove is T10's to confirm, and a Windows failure found there is fixed in T10
  (or a new task added to the table), not by reopening an earlier row. T09 may start once T03 lands, so a first build-only run
  gives early feedback.
- **Windows needs a push (D9.3).** A task that needs the runner says so and stops for the maintainer to push `m9` or authorise a
  push. Doc-only commits skip CI (`ci.yml:9-14`).
- **Linux does not change (D9.4).** Every Linux script keeps its output and exit codes; a per-OS branch is one helper, tested on
  Linux.
- **Native changes** keep the parity recordings green on Linux; T04's re-record is the only one, with its README section. No
  GDScript fallback, no switch back to the C runtime's maths.
- **Merges (Q7, revised).** `m9` is based on `main`; no `m10` merges. M9 merges to `main` once accepted.
- **Distroboxes (T14, T15)** run on the maintainer's Linux machine only. Godot in a box is locked from the host:
  `SCS_LOCK_LABEL=M9-T15 scripts/godot_lock.sh read --gpu distrobox enter scs-arch -- ...`. Screenshots go to
  `references/screenshots/M9-T15 distros/`, logs to `reports/distro/`. A box is never removed or recreated without asking.
- **Models.** Sonnet for mechanical script and doc work; Opus for the `libm` and parity work (T04, T05), the CI job and the
  Windows diagnosis. High effort, never max.
- **One working copy** on branch `m9` in its worktree (`/media/bonnet/Code/space-combat-sim-m9`), no task branches; locks as
  `CLAUDE.md` and `scripts/godot_lock.sh` say, with `SCS_LOCK_LABEL=<task id>`.
- **Tests.** Each task runs the files it touched and its new tests; the standard suite runs on Linux once, in T13, and the full
  Windows run once, in T10.
- **Done notes** stay under ten lines; what a task learned about Windows goes into `docs/research-notes.md`.

## Task breakdown (ordered)

| Task | Title | Depends on | Model | Verified on | Done when | Status |
|---|---|---|---|---|---|---|
| T01 | Repo plumbing: the `.gdextension`'s Windows entries, `.gitignore`, one per-OS library-name helper, reserved Windows names refused as profile names | - | Sonnet | Linux | Linux green; no `libscs_native.so` literal outside the helper and its tests | in progress |
| T02 | Godot editor and export templates on Windows: the win64 editor pinned by SHA-256, the Windows templates kept, self-contained mode for exports | - | Sonnet | Linux (Windows in T09) | Linux release byte-identical in layout; hashes in `docs/research-notes.md` | in progress |
| T03 | The native DLL with MSVC: `+crt-static`, `build_native.sh` and `lib_tests.sh` on Windows, cargo tests | T01 | Sonnet | Linux (Windows in T09) | Linux build unchanged; the Windows path written per Q2 | in progress |
| T04 | `libm` in the native kernels, on Linux: the dependency, the call sites, the guard, `maths_golden`, the ULP tolerances, the re-record, the benchmark (Q1) | - | Opus | Linux | Suite green twice; AC6 numbers; README section | in progress |
| T05 | Windows mode for the mixed parity tests: the 3 fixable files, the 12 Linux-exact ones, the Jolt finding (Q1, D9.5) | T04 | Opus | Linux (Windows in T10) | Linux bit-exact as before; the Windows mode runs on Linux by a test switch and passes | in progress |
| T06 | The scripts under Git Bash: no `flock`, Python's name and venv, CRLF, the settings path, the `fork` test, the smoke's kill | T01 | Sonnet | Linux (Windows in T09) | Linux output and exit codes unchanged | in progress |
| T07 | Windows export preset and release zip: "Windows release" preset, `build_release.sh` Windows mode, the icon and version info, `release_smoke.sh` on Windows (Q3) | T02, T03, T06 | Sonnet | Linux (Windows in T09) | Linux preset unchanged; the Windows preset reviewed against Godot 4.7.2's options | in progress |
| T08 | Renderer driver reporting: `state render` names the driver, the log warns on the D3D12 fallback, the setting explicit (Q5) | - | Sonnet | Linux | Tests green; `info.md` current | in progress |
| T09 | Windows CI job: `shell: bash`, assets as an artifact, the MSVC build, the per-push subset and the full-run triggers, the zip as an artifact (Q4, D9.1) | T01 to T03, T06, T07 | Opus | Windows runner | AC1 green on a pushed `m9`; Linux jobs untouched | in progress |
| T10 | Confirm on the Windows runner: `maths_golden`, the exact classes, the Windows mode, the full GUT run once | T04, T05, T09 | Opus | Windows runner | AC2, AC3, AC5; the open checks answered in `docs/research-notes.md` | done |
| T11 | Docs: `CLAUDE.md`, architecture, research notes, the playtest checklist, third-party, `info.md` | T10 | Sonnet | - | AC8 except the roadmap row | done |
| T12 | (H) Play-test on the RTX 3060 PC: the tutorial with the gamepad and the keyboard (Q6) | T10, T11 | maintainer | RTX 3060 PC | AC9 | not started |
| T14 | Distroboxes for Arch, CachyOS and Linux Mint on the maintainer's Linux machine: `scripts/distrobox_setup.sh` (create, status, remove), digest-pinned images, own homes, default desktop packages only (D9.6) | - | Sonnet | maintainer's Linux machine | AC10 | in progress |
| T15 | The Linux release on Arch, CachyOS and Mint: `scripts/distro_smoke.sh`, the headless smoke and the windowed runs per box, the glibc floor, the results in the research notes | T04, T14 | Sonnet | maintainer's Linux machine | AC11; AC12 asked of the maintainer | in progress |
| T16 | The Windows release under Proton on the Linux machine: `scripts/proton_smoke.sh`, CI's zip, the headless smoke, a Vulkan and a D3D12 window, the pad; optionally the parity files in their Windows mode under the win64 editor (D9.7) | T09 (T05 for the optional part) | Sonnet | maintainer's Linux machine | AC13 | in progress |
| T17 | GitHub Releases from a tag: `release.yml`, the version check, the Linux tarball and the Windows zip built and smoked, `SHA256SUMS`, a draft release; "Making a release" in `docs/playtest.md` (D9.8) | T07, T09 | Sonnet | Linux and Windows runners | AC14 | in progress |
| T18 | The Linux AppImage on the release: `scripts/build_appimage.sh` (AppDir, static type-2 runtime, `.desktop`, generated icon), added to `release.yml`, smoked in the three distroboxes and on the host (D9.8) | T17, T14 | Sonnet | maintainer's Linux machine | AC15 | done |
| T19 | Keep both platforms green after M9: the "Platforms" rules in `CLAUDE.md`, the cross-platform section in the architecture, the milestone template's Platforms criterion and close-out runs, and M10's "adopt M9" task | T10 | Opus | - | AC16 | done |
| T20 | Merge `main` into `m9` (M10's work in progress, 459 commits) and adopt it: the conflicts, M10's kernels on `libm`, M10's parity files classed with a Windows mode, one re-record, assets and native library rebuilt (maintainer, 2026-12-05) | - | Opus | Linux | Merge committed; the guard and `maths_golden` green; every parity file green in both modes; pushed and both CI builds green | done |
| T21 | Retest everything on the merged base: each earlier task's "Done when" (T01 to T09, T15, T16), the standard suite twice, AC6, the release and its glibc floor, the distroboxes, Proton, the parked T17 work restored | T20 | Opus | Linux and Windows runners | Every earlier result repeated on `m9` after T20, recorded in a table in the T21 section | done |
| T22 | Shader warm-up behind the loading screen: every material a scenario can show compiled under its light rig before play starts, on every platform and renderer (Q10) | - | Opus | M1 (Metal) and Linux | AC18 | done |
| T23 | Adaptive resolution: the 3D render scale follows the frame time between 0.5 and 1.0 with FSR 1, a setting, on by default (Q10, Q11) | T22 | Opus | M1 (Metal) and Linux | AC19 | in progress |
| T24 | macOS plumbing: the `.gdextension`'s macOS entries, `libscs_native.dylib` in the library-name helpers, `.gitignore`, `setup_godot.sh`'s macOS branch with the universal editor pinned by SHA-256 (D9.9) | - | Sonnet | M1 and Linux | Linux unchanged; the native library loads on the M1 | done |
| T25 | The scripts on macOS: the asset builder's memory budget and job count, bash 3.2 or Homebrew bash, `flock`, `scratch_project.sh`, `run_tests.sh --quick`, the parity files in their non-Linux mode (D9.9) | T24 | Sonnet | M1 and Linux | AC17; Linux output and exit codes unchanged | done |
| T26 | Tests that build expected values with the C runtime's maths: `tier_fire`'s `GUN_GATE_RAD.tan()` and any like it move to `libm` (found on macOS, a Windows risk) | - | Sonnet | M1 and Linux | `cargo test` green on both | done |
| T27 | macOS docs and play-test: architecture's platform line, `CLAUDE.md`, the research notes (the M1 numbers), `docs/playtest.md`, `info.md`, the roadmap; the (H) play-test on the M1 | T22 to T26 | Sonnet, maintainer | M1 | AC20; AC8's docs name macOS | in progress |
| T28 | macOS release DMG on the M1: the "macOS release" preset (arm64), the dylib in the bundle, the hardened runtime and entitlements, `build_release.sh`'s macOS mode, `scripts/sign_macos.sh` (sign, DMG, notarize, staple, verify), the smoke from the DMG (Q13, D9.9) | T24, T25 | Opus | M1 | AC21 | done |
| T29 | macOS on CI and the release: a per-push job on GitHub's Apple Silicon runner (dylib, unsigned export, smoke), the M1 script that adds the signed DMG and its checksum to a tag's draft release; README's download line (Q13) | T28, T30, T17 | Opus | M1 and the macOS runner | AC22 | not started |
| T30 | The display name "B5 Space Combat Sim" on every OS and the release files renamed to match; the settings folder unchanged (Q14) | T28 | Sonnet | M1 and Linux (Windows on CI) | AC23 | done |
| T31 | Load stalls: the beach ball at app start and at mission start on the M1, measured, found and fixed on every platform | T28 | Opus | M1 and Linux | AC24 | not started |
| T32 | Shorter test times: M10.5-T04's test-suite review (`docs/research/m10.5/test-review.md`) applied on m9: S1 (`run_tests.sh --jobs N`) and S2 (re-weighted CI shards) first, then the removals and merges the maintainer approves | - | Opus | Linux (CI) | AC25 | in progress |
| T13 | Close-out: the standard suite on Linux, the roadmap row, status lines, acceptance asked, the merge per Q7, then release `v0.5.0` from `main` | all | controller | Linux | AC4; the maintainer accepts; `v0.5.0` published | not started |

### M9-T01 Repo plumbing

- **`bin/scs_native.gdextension:9-10`** lists only `linux.*.x86_64`: add `windows.debug.x86_64` and `windows.release.x86_64` =
  `res://bin/scs_native.dll` (cargo names the DLL without a `lib` prefix). Without them no `Scs*` class registers on Windows and
  `NativeLib.refusal` stops the game.
- **`.gitignore:19`** ignores `/bin/*.so` only: add `/bin/*.dll` and `/bin/*.pdb`.
- **One library-name helper** for the scripts (for example `native_lib_name` in `scripts/lib_tests.sh`, `scs_native.dll` under
  `uname -s` `MINGW*`/`MSYS*`, else `libscs_native.so`), used by `scripts/build_native.sh:12,41`, `scripts/lib_tests.sh:46`,
  `scripts/build_release.sh:38` and `scripts/scratch_project.sh:63,76,89`. In GDScript the refusal (`src/perf/native_lib.gd:34`)
  names the file per `OS.get_name()`; `tests/unit/test_native_required.gd:22` asserts on that name.
- **Reserved names:** `ControlProfile.is_valid_name` (`src/input/control_profile.gd:78`) refuses `con`, `nul`, `aux`, `prn`,
  `com1` to `com9` and `lpt1` to `lpt9` on every OS (`controls save con` would write a device on Windows); a unit test.
- **Done when:** Linux green; no `libscs_native.so` literal left outside the helper, the refusal and their tests.

### M9-T02 Godot editor and templates on Windows

- **`scripts/setup_godot.sh:7,9,14,26,40`** pins only `Godot_v4.7.2-stable_linux.x86_64.zip`. On Windows it fetches
  `Godot_v4.7.2-stable_win64.exe.zip`, checks its SHA-256 (taken once and written into the script and
  `docs/research-notes.md`), and copies `Godot_v4.7.2-stable_win64_console.exe` to `.tools/godot/godot.exe` (no symlink, so Git
  Bash never runs a PE file without `.exe`). `GODOT` in `scripts/lib_tests.sh:5` and `build_release.sh` defaults per OS.
- **`scripts/setup_export_templates.sh:33`** keeps only the Linux templates: on Windows `KEEP` holds
  `windows_release_x86_64.exe`, `windows_debug_x86_64.exe` and their `_console.exe` wrappers. The same `.tpz` and its SHA-512
  cover them; no new archive hash.
- **`scripts/build_release.sh:24-27`** finds templates through `XDG_DATA_HOME`, which Godot ignores on Windows, and links them
  with `ln -sf`. Both OSes move to Godot's self-contained mode (`._sc_` beside the editor, templates under
  `editor_data/export_templates/4.7.2.stable/`, copied, not linked); the Linux export's output must not change.
- **Done when:** the Linux release builds and smokes as before; the Windows editor hash and template names in
  `docs/research-notes.md`. The Windows half runs in T09.

### M9-T03 The native DLL with MSVC

- **`native/.cargo/config.toml`** (new): `[target.x86_64-pc-windows-msvc] rustflags = ["-C", "target-feature=+crt-static"]`, so
  the DLL does not need `vcruntime140.dll`. Target-specific, so the Linux build's flags do not change. `rust-toolchain.toml` needs
  no `targets` entry (the runner builds natively).
- **`scripts/build_native.sh:41-46`:** cargo writes `release/scs_native.dll`; the `cp` then `mv -f` swap fails on Windows while
  any Godot has the DLL loaded (Windows locks mapped DLLs). On Windows the script checks for that and fails with a message naming
  the running Godot, instead of a half-written swap.
- **`scripts/lib_tests.sh`** runs `cargo test --release --lib` (`:82`) on Windows as on Linux; the Rust tests use no file system or
  Unix API (the review checked).
- **Done when:** the Linux build and its Rust tests unchanged; the Windows path written; T09's first run builds the DLL and
  `dumpbin /dependents` (or an equivalent) shows no VC++ runtime DLL.

### M9-T04 `libm` in the native kernels (Linux)

- **Dependency:** `libm = "=0.2.16"` in `native/Cargo.toml`, default features (no `unstable-intrinsics`, no
  `force-soft-floats`); `docs/third-party.md` row `| libm | 0.2.16 | MIT | Linked: the native kernels' transcendental maths, the
  same bits on every platform |`.
- **Call sites:** 97 calls on 82 production lines in 21 files (`v3.rs:184,188`, `kernels.rs:1259,1335`, `brain_maths.rs`,
  `brain_behaviours.rs`, the turret, intercept, grid, capital, beam, mine, tier, surface, ephemeris and radar kernels) become
  fully qualified `libm::` calls with no `use` line, so the engine-free guard's allow-lists do not change. Mind the six f32 sites
  (`libm::cosf`, `sinf`, `atan2f`: `v3.rs:184,188`, `weapon_kernels.rs:400,441,445`, `capital_brain/attitude.rs:143`) and
  `y.atan2(x)` becoming `libm::atan2(y, x)`. This also removes the build host's libm from LLVM's constant folding
  (`radar_kernel.rs:67-68`, `brain_behaviours.rs:2379,2566,3805,4050`).
- **Guard:** `test_the_native_maths_never_reach_the_c_runtime` beside `test_the_kernels_hold_no_engine_type` in
  `tests/unit/test_sim_core.gd`: every `res://native/src/**/*.rs` except `tests.rs` and `*/tests.rs`, comment lines skipped,
  refuses the std transcendental methods and their `f32::`/`f64::` path forms, `.mul_add(`, and the trig builtins of gdext and
  glam (`from_euler(`, `from_axis_angle(`, `.angle_to(`, `.signed_angle_to(`, `.slerp(`, `.rotated(`, `Quaternion`,
  `.get_euler(`). The free `v3::rotated(` passes. glam's `libm` feature is not needed while the guard holds.
- **`maths_golden`:** a cargo test with about 1 000 seeded inputs per function used, plus the constants the kernels pass,
  FNV-hashing the result bits against hashes recorded on Linux.
- **The six live comparisons** (`tests/unit/test_flight_step.gd`, its `TOLERATED`/`REL_TOL` hooks at `:15-17`;
  `tests/integration/test_flight_batch.gd:146-147`; `tests/unit/test_brain_parity.gd:145,327`;
  `tests/unit/test_brain_think_parity.gd`; `tests/unit/test_turret_kernel.gd:64-69`) get a tolerance in ULP on the fields
  downstream of a transcendental, measured and written in the test; everything else stays exact. A comparison that integrates
  over many ticks is compared per step from the same state rather than loosened, and the Done notes say so.
- **Re-record:** run the suite once and list the parity failures; add `ParityFixture.rerecorded` hooks where a moved entry is read
  with `stored` only (`test_pilot_kernels` 3, `test_pilot_kernels_in_play` 2, `test_sim_core`'s `flight_step_from_the_server`,
  `test_core_state` 2, `test_targeting_on_read` if it moves); re-record with `tests/fixtures/parity/README.md`'s command, its
  list extended; run the suite twice; a README section "M9-T04 re-recorded" with old and new counts, and the entries whose
  GDScript provenance ends (`pilot_kernels`, `capital_helm`, `beam_landing`, `pilot_kernels_in_play`, `core_state`'s old paths,
  `sim_core.flight_step_from_the_server`): native self-recordings from here on.
- **Docs:** architecture §17.9 (`docs/architecture.md:2464`) and the brains section say both paths call "the host's libm";
  restate them.
- **Benchmark (AC6):** `scripts/bench.sh` for `battle` 500 and 1 000 on the reference machine, on this commit with and without the
  switch (the M10 work on `m9` has moved the numbers since M4-T44's 7.42 ms and 9.22 ms, so those are quoted, not compared).
  The study's estimate is at most 0.15 ms a tick at 500.
- **Done when:** the guard and `maths_golden` green; the suite green twice on Linux; AC6's numbers in the Done notes.
- **Done (2026-12-05, in progress until the maintainer's OK):** `libm =0.2.16`; 80 `libm::` calls on 68 lines in 13 files (m9 has no
  `capital_brain`; the spec's 97 counted M10 files), `powi` too. Guard and `maths_golden` (15 functions) green. ULP tolerances,
  measured worst in brackets: flight step pod yaw 2 (1), flight batch 2 (0), brain face 4 (3), manoeuvres 4 (0), thinks 4 (0),
  turret turn and angle 2 (1); the flight step and batch now step each sample from the same assist state instead of loosening.
  Re-recorded `brain_tolerance`, `pilot_kernels`, `turret_kernel` only (README "M9-T04 re-recorded"). AC6, `battle` 3 seeds,
  same commit without and with `libm`: 500 6.28 → 6.36 ms, 1 000 7.05 → 7.14 ms (+1.3 %; M4-T44: 7.42 and 9.22 ms). The
  library imports no libm symbol; highest `GLIBC_2.34` (was 2.43 through `atan2f`): Mint's 2.39 loads it, and the Arch,
  CachyOS and Mint smokes and windowed runs passed with it. Suite green twice (4 shards each; a serial first try hit the 2 h
  background limit at GUT file 175, no failures): Python 1270, Rust 269, GUT 4853 with 0 failing (38 pending), smokes passed.

### M9-T05 Windows mode for the mixed parity tests

- **The switch:** `ParityFixture` answers whether this platform reads the recordings bit for bit (`OS.get_name() == "Linux"`); an
  environment variable forces the Windows mode so it is exercised on Linux; a test holds that Linux without it is exact.
- **The 3 fixable files:** `test_capital_helm_parity` (`Basis(axis.normalized(), angle)` at `:67`, `Basis.from_euler` at `:110`),
  `test_ram_sweep_cull` (`Basis.from_euler` at `:17,85,87`) and `test_body_registry` (`Basis.from_euler` at `:34`). Stored
  inputs (the Linux-built bases written into the fixture) keep the recorded outputs and their provenance; trig-free inputs (rng
  quaternions, `Basis(Quaternion)`) where the recording is native anyway. Whichever is chosen, no output re-record beyond T04's.
- **The 12 Linux-exact files** (Design table): in the Windows mode each compares what it can live in one run (1 against 6
  threads, threaded against delayed, two equal runs) and keeps its existing tolerances and counts, never the Linux digest.
  `test_weapon_rows_battle` already has a 10 % tolerance and may need nothing. Slow files stay slow (`GUT_SLOW`).
- **Docs:** the classes in `tests/fixtures/parity/README.md`; D9.5 in `docs/research-notes.md`.
- **Done when:** Linux bit-exact as before; every file passes its Windows mode on Linux when forced.
- **Done (2026-12-05, in progress until the maintainer's OK):** `ParityFixture.exact()` (Linux unless `SCS_PARITY_WINDOWS_MODE=1`;
  recording refuses off it). `m9` has 20 `ParityFixture` test files (no `capital_helm_parity`, `beam_landing_parity`,
  `damage_rules_parity`): exact everywhere 6 (`targeting_on_read` joins them: stepped by hand, no Jolt step), `libm` 1, turned
  inputs made portable 2 (`ram_sweep_cull`, `body_registry`, plus `sim_core`'s crowds), Windows mode 8, mixed per case 3
  (`sim_core`, `mine_kernel`, `pilot_kernels_in_play`); classes in the parity README. Stored inputs: glibc's `sinf`/`cosf` are an
  ULP off the rounded 64-bit value for 1.3 % of angles, so `PortableBasis` stores those (2 228 angles, `engine_trig.json`, 83 KB);
  no output re-recorded. Windows mode: battles again on 6 threads, other runs a second time, the Q16 fights threaded against
  delayed live, all bit for bit; tolerances and counts kept. All 20 files pass in both modes (`GUT_SLOW=1`).

### M9-T06 The scripts under Git Bash

- **Locks:** `scripts/godot_lock.sh` needs `flock`, `/proc` and `lslocks` (`:15,115,160`); the Windows CI job sets
  `SCS_NO_LOCK=1`, and the wrapper falls back to no lock when `flock` is missing.
- **Python:** `scripts/lib_tests.sh:34-38` and `scripts/gen_assets.sh` look for `.venv/bin/python` then `python3`; one helper
  tries `.venv/Scripts/python.exe`, `.venv/bin/python`, `python3`, `python`.
- **CRLF:** strip `\r` in `run_logged`, `console_run` and `main_run`'s logs (so `expect_line`, `lib_tests.sh:119`, keeps its
  exact match), in every `mapfile` and `$(...)` over Python output in `scripts/run_tests.sh` and the CI shard steps (only
  `test_paths`, `:53`, strips it today), and in `tests/integration/test_flight_parity_fight.gd:47` (`strip_edges` before the
  regex).
- **Settings path:** `SETTINGS_CFG` (`lib_tests.sh:89`) is built from `XDG_DATA_HOME`; on Windows use
  `${APPDATA}/Godot/app_userdata/space-combat-sim/settings.cfg`, or the smoke "`set` must not write settings.cfg" passes
  vacuously.
- **`fork`:** `tools/procgen/tests/test_parallel_build.py:65` skips its class unless `"fork"` is in
  `multiprocessing.get_all_start_methods()`.
- **Smoke:** `scripts/release_smoke.sh:14` kills the game process (`taskkill //F //IM space-combat-sim.exe`) after a timeout on
  Windows, since `timeout` stops only the console wrapper.
- **`performance_cores()`:** the logical-core fallback documented in `docs/architecture.md` §17 (no code).
- **Done when:** Linux output and exit codes unchanged; the Windows paths run in T09.

### M9-T07 Windows export preset and release zip

- **Preset** `preset.1` "Windows release" in `export_presets.cfg`, `platform="Windows Desktop"`: the Linux preset's include and
  exclude filters (with `reports/*`) plus `build/*`; `export_path="build/windows/space-combat-sim.exe"`; x86_64; `s3tc_bptc`;
  `embed_pck=false`; `debug/export_console_wrapper=1` (gives `space-combat-sim.console.exe`); `codesign/enable=false`;
  `application/modify_resources=true` with the icon and version info (product name, description, version from a new
  `application/config/version`, GPL-3.0 copyright). **Check:** whether Godot 4.7.2 edits the PE resources itself or still needs
  `rcedit` set in the editor settings; write the answer in `docs/research-notes.md`.
- **Icon:** the repo has none. An original icon generated by code (a `tools/procgen` item writing a multi-size `.ico` and a
  `.png`), no franchise logo; the maintainer sees it before it ships.
- **`scripts/build_release.sh`, Windows mode:** templates via T02's self-contained mode, `--export-release "Windows release"`,
  checks the four files, writes `build/windows/space-combat-sim-<version>-windows-x86_64.zip`; the Linux mode unchanged.
- **Smoke:** `scripts/release_smoke.sh build/windows/space-combat-sim.console.exe`: the tutorial's opening, exit 0, no `ERROR:`.
- **Check:** what the D3D12 fallback (Q5) needs in the zip, if anything; ship it only if the fallback cannot work without it.
- **Done when:** the Linux preset and release unchanged; the Windows preset complete; the zip and smoke run in T09.

### M9-T08 Renderer driver reporting

- **`src/rendering/render_status.gd:25-28`** reports only the rendering method: add `render.driver`
  (`RenderingServer.get_current_rendering_driver_name()`) to the whitelisted provider, with its doc string.
- **The log:** at start, one line naming the method and the driver, and a warning when the driver is not the one configured
  (Vulkan configured, D3D12 in use). A pure function decides the warning, unit-tested.
- **`project.godot`:** `rendering/rendering_device/driver.windows="vulkan"` and `rendering/rendering_device/fallback_to_d3d12=true`
  written explicitly.
- **Done when:** tests green on Linux (`render.driver = vulkan`); `info.md` current if `state render`'s listing changes.

### M9-T09 Windows CI job

- **Job** `windows` in `.github/workflows/ci.yml`, `runs-on: windows-2025` (pinned), `defaults: run: shell: bash`,
  `SCS_NO_LOCK=1`, the MSVC toolchain, caches for the Godot editor, the templates and cargo keyed on `runner.os`.
- **Assets (D9.1):** the `assets` job uploads `assets/generated/` as an artifact (from its cache on a hit) and the Windows job
  downloads it; the asset cache key's `runner.os` becomes `Linux`. If the artifact's transfer costs too much, a fixed key with
  `enableCrossOsArchive: true` on both sides is the fallback.
- **Per push (Q4):** `tests/quick_python.txt`'s Python tests (the whole-asset builds need the Linux job's 12 GB budget and are
  not run on Windows), `cargo test` with `maths_golden`, the import, `run_tests.sh --quick`'s GUT files, the Windows export and
  its smoke; the zip uploaded as an artifact.
- **Full run (Q4):** on `workflow_dispatch` and a nightly `schedule`, the GUT suite with `GUT_SLOW=1`, sharded like Linux.
- **Linux jobs** unchanged but for the key literal and the artifact upload.
- **Needs a push (D9.3).** **Done when:** AC1 on a pushed `m9`; one full run started.

### M9-T10 Confirm on the Windows runner

- `maths_golden` equal to Linux; the exact classes (Design) bit-exact; the 12 green in their Windows mode; the six live comparisons
  within tolerance; the full GUT run green once (AC2) with its duration; the zip's smoke (AC3).
- The shader warm-up (T22, AC18): the `pipelines` provider after the zip's tutorial start on the runner (compiles after load, the
  loading screen's added time; the runner has no GPU worth timing, so frame times are T12's).
- Answer each open check above that the runner can (CRLF, `.exe`, `timeout`, gdext on MSVC, the quit, `hit_scale`, `bolt_sync`,
  `body_registry`, `JSON.stringify`'s text against Linux's) in `docs/research-notes.md`; what differed, and why.
- A Windows failure is fixed here (or as a new task in the table), never by loosening a Linux check.
- **Needs a push (D9.3).** **Done when:** AC2, AC3, AC5.
- **Done (2026-12-06, in progress until the maintainer's OK):** evidence: the full run 47600699810 (`ced5a9af`) and the push runs
  47599169247 and 47602795761. AC2: 5 710 GUT tests, 0 failing, 7 shards of 28 to 42 min (249 runner-minutes). AC3: the zip
  smoke passed (exit 0, no `ERROR:`). AC5: `maths_golden` and 443 Rust tests green; the 10 exact files bit-exact against Linux's
  recordings, the 13 Windows-mode files and the six live comparisons green, the guard green. Every open check the runner can
  settle is answered in `docs/research-notes.md` ("The Windows runner's answers"); nothing differed. The wrapper's kill path is
  left for T12.

### M9-T11 Docs

- **`CLAUDE.md`:** the platform line ("Linux x86_64 + Vulkan ... Windows ... not planned"), the Windows commands, the GPU-check
  and `/tmp/x.png` examples marked Linux.
- **`docs/architecture.md`:** D13 (`:44`, "Linux x86_64 + Vulkan is the only target"), §17.5 (the library name), §21.6 (the
  release build), the baseline-x86-64 maths line, D9.1 to D9.5.
- **`docs/research-notes.md`:** the Windows editor hash, the template names, the runner's answers (T10), D9.5.
- **`docs/playtest.md`:** "M9 acceptance checklist" with a Windows section (the zip, `%APPDATA%`, `platform:Windows` lines in
  `user://gamecontrollerdb.txt`, `user://` screenshot paths, the driver in `state render`) and a Linux distributions section (AC12:
  entering each box, the release path inside it); the Linux-only tools marked.
- **`CLAUDE.md`'s commands:** `scripts/distrobox_setup.sh` and `scripts/distro_smoke.sh`.
- **`docs/third-party.md`:** `libm` (T04), the Windows templates (`:45` says Linux only). **`info.md`:** `state render`.
- **Done when:** AC8 but the roadmap row (T13).
- **Done (2026-12-06, in progress until the maintainer's OK):** `CLAUDE.md`: the platform line, the GPU bullet and the lock bullet
  marked Linux, the build, distrobox, distro-smoke and Proton commands, and a paragraph for Windows under Git Bash. `docs/architecture.md`:
  the §1 row, D13, §17.5 (the library's names per OS, the baseline-x86-64 line with `libm` and the static C runtime), §21.6 (the
  release builds, with the tag workflow) and a new §23 (D9.1 to D9.8, the parity classes, what each check proves). `docs/research-notes.md`:
  the Windows editor row, the template link line (self-contained mode, T02), D9.5's pointer and T10's confirmation; the runner's
  answers (T10) are not repeated. `docs/playtest.md`: a Windows section and the Linux-only list in "M9 acceptance checklist",
  the distributions section marked Linux only. `docs/third-party.md`: the Windows editor and templates, the DLL's name, the MSVC
  build tools. `info.md` already carried `state render`'s `driver` (T08). Left for T19: the "Platforms" rules in `CLAUDE.md`.

### M9-T12 (H) Play-test on the RTX 3060 PC

- **The maintainer**, from the release zip of a green run: the tutorial start to finish with the gamepad, then with the keyboard;
  `state render` shows `forward_plus` and `vulkan`; a changed setting survives a restart (`%APPDATA%\Godot\app_userdata\
  space-combat-sim\settings.cfg`); no `ERROR:` in the log; fps noted. The shader warm-up (T22, AC18): on a first run after a driver
  or game update, no freeze at the launch's first shots; `state pipelines` after load; the loading time noted. Results labelled "RTX 3060 PC" in "Play-test results".
- **Done when:** AC9.

### M9-T13 Close-out

- **Steps:** the standard suite on Linux once (AC4) and the Linux release built and smoked, also in the three boxes
  (`distro_smoke.sh all`, AC11 on the merge candidate); the roadmap row as built; this file's
  status line and every row; acceptance asked of the maintainer; then, per Q7 (revised), `m9` merges to `main`.
- **Release (maintainer, 2026-12-05), the last step of M9:** `application/config/version` in `project.godot` goes from `0.9.0`
  to `0.5.0` on `m9` before the merge (the release's version; it also sets the Windows `.exe`'s `FileVersion`, so
  `docs/research-notes.md`'s `0.9.0.0` is updated with it). After the merge, tag `main` as `v0.5.0` and push the tag on the
  maintainer's go-ahead; T17's workflow builds the draft release (tarball, AppImage, Windows zip, `SHA256SUMS`); check its files
  (sizes, checksums, the AppImage and tarball run once on the host) and the maintainer publishes it.
- **README (maintainer, 2026-12-05):** before the tag, `README.md` gains a short "Download and play" section for players, an
  exception the maintainer granted for this step only (`README.md` is otherwise the maintainer's; the rest of it stays as it is): where the releases are; **Windows:** unzip,
  run `space-combat-sim.exe`, the SmartScreen "More info, Run anyway" prompt (the build is unsigned); **Linux:** the AppImage
  (`chmod +x`, run) or the tarball (unpack, run `space-combat-sim.x86_64`), glibc 2.34 or newer (Ubuntu 22.04, Mint 21, Debian 12
  and later); a Vulkan GPU and driver on both; a gamepad or keyboard and mouse; where saves and settings live on each; how to
  check `SHA256SUMS`. Brief, plain words for a typical player, no developer detail; the maintainer reviews the text before the
  tag.
- **Done when:** AC4; the maintainer accepts; the README section is in; the `v0.5.0` release is published.

### M9-T14 Distroboxes for Arch, CachyOS and Linux Mint

- **Script** `scripts/distrobox_setup.sh create|status|remove [arch|cachyos|mint|all]`: makes `scs-arch`, `scs-cachyos` and
  `scs-mint` with `distrobox create --image <image>@sha256:<digest> --home ~/.local/share/scs-distrobox/<box> --yes`. `create`
  leaves an existing box alone; `remove` asks unless given `--yes`. Linux only; it refuses with a message when `distrobox` or
  `podman` is missing.
- **Images:** `docker.io/library/archlinux`; CachyOS's own image on Docker Hub (`cachyos/cachyos`, or its `-v3` variant if the
  host CPU supports x86-64-v3, as most CachyOS installs do); the current Linux Mint from `docker.io/linuxmintd` (22.x on Ubuntu
  24.04, or newer if released). Digests taken once and written into the script and `docs/research-notes.md`, with each image's
  glibc and Mesa versions.
- **Packages:** only what the distribution's default desktop install carries for a game: Mesa's Vulkan driver for AMD and the
  Vulkan loader, the X11 and Wayland client libraries, the PipeWire or PulseAudio client; plus `vulkan-tools` and `binutils`
  (for `objdump`) as test tools. One list per box in the script, each package with a short reason.
- **Checks:** in each box `vulkaninfo --summary` names the RX 6950 XT on RADV; the pad shows under `/dev/input`; `pactl info`
  reaches the host's audio server.
- **Done when:** AC10; the checks recorded in `docs/research-notes.md`.
- **As built (done; the maintainer OK'd it 2026-12-05):** images are `archlinux`, `cachyos/cachyos-v3` (the CPU has avx2, bmi2,
  fma and movbe) and `linuxmintd/mint22.3-amd64` (the Hub's `mint23` and `mint27` tags are pre-release), each pinned by its
  manifest-list digest in the script. glibc is 2.44 on Arch and CachyOS, 2.39 on Mint; Mesa is 26.3.1, 26.3.1 and 25.2.8. In all
  three `vulkaninfo --summary` names the RX 6950 XT on RADV, the Microsoft pad's `event-joystick` is under `/dev/input/by-id`,
  and `pactl info` reaches the host's PipeWire. `create` also enters each new box once so its packages install and any failure
  shows at once; `remove` deletes the container and its home (distrobox's `--rm-home` leaves the directory). Mint's image is the
  Ubuntu 24.04 base, not the Cinnamon desktop, and its `vulkaninfo` also lists `llvmpipe`. Details in
  `docs/research-notes.md`.

### M9-T15 The Linux release on Arch, CachyOS and Linux Mint

- **Build:** the Linux release from `scripts/build_release.sh` on the host, from a commit with T04's library. The boxes read
  it from a read-only `--volume` mount, never from the shared checkout's `bin/`.
- **Script** `scripts/distro_smoke.sh [arch|cachyos|mint|all]`, run on the host: per box, `release_smoke.sh` inside it; a
  windowed run with `--display-driver wayland` and one with `--display-driver x11`, each with `--console-exec="wait 10; state
  render; state joypads; screenshot ...; quit"`; output kept under `reports/distro/<box>/`. One Godot lock per run, taken on
  the host.
- **glibc floor:** `objdump -T` over the release's binaries (the game executable and `libscs_native.so`) for the highest
  `GLIBC_` symbol version, against each box's `ldd --version`. Above Mint's, the run stops there and a new task joins the table
  (Risks).
- **Results:** a table in `docs/research-notes.md` (box, image digest, glibc, Mesa, driver, fps from `state render`, smoke
  result, pad, findings), and the boxes in `docs/playtest.md`'s M9 checklist for AC12.
- **Done when:** AC11; AC12 asked of the maintainer.
- **As built (final run 2026-12-05; AC12 (H) open):** the release of `06e4d0df`, built in a `--staged` copy, passes
  `scripts/distro_smoke.sh all` in Arch, CachyOS and Mint: headless smoke ok, Wayland and X11 (XWayland, vsync off) on
  `forward_plus`, `vulkan`, RX 6950 XT, screenshots correct, audio stream on the host's PipeWire. The floor is 2.34 (Mint has
  2.39), so T04 cleared the early run's Mint failure. The release is copied read-only by permissions, not a `--volume` mount
  (that needs the boxes recreated). The pad (Switch Pro Controller) was seen in all three on the 01:13 run with T04's library;
  the final run had it powered off and the session locked, so it was not re-seen. Table in `docs/research-notes.md`; AC12 is
  asked in `docs/playtest.md`'s M9 checklist.

### M9-T16 The Windows release under Proton on the Linux machine

- **Script** `scripts/proton_smoke.sh [<run id>] [--keep-prefix]`, Linux only: downloads the `windows-release` artifact of a CI
  run (default: the latest green run on `m9`) with `gh run download` into `reports/proton/<run id>/`, unzips it, and runs it with
  `umu-run` under one Proton build pinned in the script (`PROTONPATH`), in its own prefix `reports/proton/prefix/` (`WINEPREFIX`),
  so the maintainer's Steam prefixes are never touched. Refuses with a message when `umu-run` or `gh` is missing.
- **Runs:** the console `.exe` headless with the tutorial smoke's checks (`release_smoke.sh`'s, reused, not copied); a windowed run
  with `--rendering-driver vulkan` and one with `--rendering-driver d3d12`, each with `--console-exec="wait 10; state render; state
  joypads; screenshot ...; quit"`; output under `reports/proton/<run id>/`, screenshots under
  `references/screenshots/M9-T16 proton/`. Each run takes the host's Godot lock (`read --gpu` for the windows).
- **Checks:** `state render` names `vulkan` and `d3d12` on the RX 6950 XT; the pad is seen; `user://` (settings, logs) is under
  the prefix's `users/steamuser/AppData/Roaming/`; the quit leaves no `wine` process behind (the `Threads::drop` risk).
- **Optional, after T05:** the win64 editor (T02's pinned build) under the same Proton runs the parity GUT files in their Windows
  mode against a copy of the project with the Windows DLL from the zip. Its results are a hint for T10, never a gate.
- **Docs:** a "Windows under Proton" section in `docs/research-notes.md` (Proton build, run id, results, what Proton cannot
  prove: D9.7); the script in `info.md` only if it adds console commands (it should not).
- **Done when:** AC13; the results in `docs/research-notes.md`.
- **Done (2026-12-05; awaiting the maintainer's OK):** `scripts/proton_smoke.sh` passes on run 47533277271: headless smoke,
  Vulkan and D3D12 windows on the RX 6950 XT, pad seen, `user://` in the prefix's `%APPDATA%`, no process left.
- Pinned `GE-Proton11-7-x86_64`: on both Proton 10 builds D3D12 start-up segfaults in RADV, for an empty Godot Forward+
  project too (vkd3d-proton 3.0 with the engine's SDFGI pipelines; details in "Windows under Proton").
- The runs use the game exe by its `Z:` path: under Wine the console wrapper does not return after the game quits (noted by
  the script, not failed).
- Optional win64-editor parity run not done.

### M9-T17 GitHub Releases from a tag

- **Workflow** `.github/workflows/release.yml`, on `push: tags: ['v*']` only: the tag must equal `v` plus
  `application/config/version` in `project.godot`, or the run fails before building. It reuses CI's steps (generated assets,
  native build, Godot and templates, `build_release.sh`) rather than copying them where a reusable workflow or composite action
  keeps one copy; `ci.yml`'s jobs and triggers do not change.
- **Linux:** `build_release.sh` exports; the workflow packs `space-combat-sim-<version>-linux-x86_64.tar.gz` (the executable and
  `libscs_native.so` in a folder of the same name) and runs `release_smoke.sh` on the unpacked copy. **Windows:** the zip
  `build_release.sh` already makes (T07), smoked as in `ci.yml`. A packing helper in `scripts/` keeps the tarball's layout in one
  place, so a local `build_release.sh` run can make the same tarball.
- **Release:** `SHA256SUMS` over the files, then a **draft** release named for the tag with the files attached (`gh release
  create --draft`, the workflow's `GITHUB_TOKEN` with `contents: write`); the maintainer reviews and publishes it. A file at or
  over 2 GB fails the run with its size.
- **Docs:** "Making a release" in `docs/playtest.md` (bump the version, tag, push the tag, check the draft, publish); the
  workflow in `docs/research-notes.md` with the measured sizes. The first real release is the maintainer's call (after T10).
- **Testing:** the version check and the packing helper get tests that run on Linux; the workflow itself is proven once with a
  throwaway tag on the maintainer's go-ahead (its draft deleted after), since tags need a push.
- **Done when:** AC14.
- **Progress (2026-12-05, in progress until the throwaway tag and the maintainer's OK):** the parked work restored onto the
  merged base (no conflicts; `release.yml` gained `ci.yml`'s `PROCGEN_MEM_MB` and 90-minute assets limit). Four composite
  actions shared by both workflows; `check_release_tag.sh`, `check_glibc_floor.sh`, `pack_linux_release.sh`,
  `release_checksums.sh` with `lib_release.sh`, 17 tests. Local tarball 465 MB, its unpacked copy smoked; "Making a release"
  in `docs/playtest.md`, sizes in `docs/research-notes.md`. Waits on: the tag run (maintainer's go-ahead).

### M9-T18 The Linux AppImage on the release

- **Script** `scripts/build_appimage.sh <release dir> <out>`: an AppDir with the executable, `libscs_native.so`, an `AppRun`,
  `space-combat-sim.desktop` and the icon; `appimagetool` (pinned by version and SHA-256 under `.tools/`, recorded in
  `docs/third-party.md`) with the static type-2 runtime; output `space-combat-sim-<version>-x86_64.AppImage`. Bundles no system
  library (D9.8).
- **Icon:** generated by `tools/procgen` (a new small asset, 256 px PNG at least), never a franchise logo; the same icon can serve
  the Windows `.exe` later.
- **Read-only:** the AppImage mounts read-only, so check the game writes nothing beside its executable (logs, settings,
  screenshots all under `user://`); a write that fails there is fixed in the game.
- **Release:** `release.yml` (T17) builds the AppImage from the Linux export and attaches it beside the tarball, included in
  `SHA256SUMS`.
- **Smoke:** `scripts/distro_smoke.sh` gains an AppImage mode (or a sibling script) that runs it in `scs-arch`, `scs-cachyos` and
  `scs-mint` (Mint without `libfuse2`) and on the host: the release smoke and one windowed Wayland run with `state render`,
  `state joypads` and a screenshot under `references/screenshots/M9-T18 appimage/`.
- **Done when:** AC15; the results in `docs/research-notes.md`.
- **Progress (2026-12-05, in progress until the pad run and the maintainer's OK):** `setup_appimagetool.sh` (appimagetool 1.9.1 and
  the 20251108 runtime pinned by SHA-256, `docs/third-party.md`), `build_appimage.sh` (453 MB, no system library, checked by a test),
  the icon is T07's `app_icon` (no new asset needed), `release.yml` packs and smokes it beside the tarball, `distro_smoke.sh
  <box|host> --appimage`. Smoked ok on the host, Arch, CachyOS and Mint (no `libfuse2`): release smoke, Wayland 60 fps and X11, all
  `forward_plus` on `vulkan`. Finding: it needs `fusermount3`; the bare Arch and CachyOS boxes lacked it, so `fuse3` joined their
  package lists (and `APPIMAGE_EXTRACT_AND_RUN=1` is the fallback). Pad run (2026-12-06, pad on): `joypads.count` 1, `Nintendo Switch Pro Controller`, on the host, Arch,
  CachyOS and Mint, Wayland and X11, release smoke ok (`docs/research-notes.md`). Waits on: the tag run (T17's, the maintainer's
  go-ahead) and the maintainer's OK.

### M9-T19 Keep both platforms green after M9

- **Why (maintainer, 2026-12-05):** later milestones must not break Windows or the other Linux distributions; M10 starts right
  after M9. Written after T10, so the rules carry what the Windows runner taught.
- **`CLAUDE.md`, a short "Platforms" section** (rules, not a manual; each points to the architecture section): both CI builds
  (Linux and Windows) green on every push; native maths only through `libm::` (the guard test); a new parity file gets its class
  (`tests/fixtures/parity/README.md`) and is recorded on Linux only; game code reaches files through `user://` and the per-OS
  helpers (library name, Python, settings path), never a Unix path; scripts CI runs on Windows work under Git Bash; a new native
  dependency builds with MSVC and the static C runtime; the release's glibc floor stays at or below the limit
  `check_glibc_floor.sh` enforces (T17); a Windows-only failure is fixed, never skipped on Windows.
- **`docs/architecture.md`, a cross-platform section:** the parity classes and the Windows mode (T05), `libm` and the guard
  (T04), the library naming and the `.gdextension` entries (T01), the Git Bash rules (T06), the release layouts (T07, T17, T18),
  the distroboxes and Proton (T14 to T16), what each check proves and what it does not.
- **Milestone template:** `CLAUDE.md`'s "Milestone documents" gains the rule that every new milestone file has a "Platforms"
  acceptance criterion (Linux and Windows CI green; the Windows full run green once on the merge candidate) and that its
  close-out runs the full Windows run (`workflow_dispatch`), `scripts/distro_smoke.sh all` and `scripts/proton_smoke.sh` before
  the merge to `main`.
- **M10's "adopt M9" task:** written for `m10`'s milestone file (applied when `m10` next takes `main`, or by T13 if `m10`'s file
  is reachable then): port M10's kernels to `libm::` (the guard lists them), re-record M10's moved fixtures once with a README
  section, give M10's parity files their classes and Windows mode, and get both CI builds green before any other M10 work.
  If `main`'s M10 work is merged into `m9` first, that work happens in M9 instead and this bullet records it as done.
- **Done when:** AC16.
- **Done (2026-12-06, in progress until the maintainer's OK):** `CLAUDE.md` has a "Platforms" section (seven rules, each pointing to
  `docs/architecture.md` §23, worded for every supported OS since macOS joined M9 in a separate session) and, in "Milestone documents", the rule for every new milestone file: a Platforms criterion and the
  close-out runs (the Windows full run by `workflow_dispatch`, `distro_smoke.sh all`, `proton_smoke.sh`) before the merge to `main`.
  §23 became the cross-platform section: renamed "Platforms", new §23.4 (per-OS code, the library's names and `.gdextension`
  entries, MSVC and the static C runtime, `user://`, Git Bash), §23.5 (release layouts and the glibc floor), §23.6 (the rules), and
  three rows in "what each check proves" (the guard, the forced Windows mode, the glibc check). Stale items from T11:
  `tests/windows_quick_exclude.txt` is empty (`test_pilot_kernels` and `test_core_state` pass on Windows, full run 47600699810),
  its header and `ci.yml`'s comments no longer say T04 and T05 are pending, and the nightly `windows-full` wording in `CLAUDE.md`,
  §23's D9.3 and `ci.yml` says it runs from `main` (live since `835d223c`). **M10's "adopt M9" task is done in M9** (T20): `main`'s
  M10 work is in `m9` (`d776625b`), its kernels call `libm::` and pass the guard, `maths_golden` has 18 entries, its moved
  fixtures were re-recorded once ("M9-T20 re-recorded"), and its four parity files have classes and both modes. `origin/m10` is
  ahead of `m9` only by M10.5 planning docs (no `native/` or test change), so `m10`'s own file needs no adopt task: when `m10`
  takes `main` after M9, CLAUDE.md's Platforms rules cover any new kernel or parity file.

### M9-T20 Merge `main` into `m9` and adopt M10's code

- **Why (maintainer, 2026-12-05):** `main` took M10's work in progress on 2026-12-04 (`d776625b`), after `m9` was cut from
  `02aeec99`. M9 must prove the code `main` ships, so `m9` takes `main` now, before T10.
- **Merge:** `git merge origin/main` on `m9`, a merge commit (never a rebase or a rewrite). `git merge-tree` found 9 files in
  conflict: `docs/architecture.md`, `docs/playtest.md`, `docs/roadmap.md`, `native/src/grid_kernels.rs`,
  `tests/fixtures/parity/README.md`, `brain_tolerance.json`, `turret_kernel.json`, `tests/unit/test_mine_kernel.gd`,
  `tools/procgen/assets/__init__.py`. Code conflicts keep both sides' intent; recordings in conflict are not hand-merged but
  re-recorded below.
- **`libm`:** every std transcendental in M10's native code (capital, beam, blast, mine, damage and the rest; 76 native files
  changed since `02aeec99`) becomes a fully qualified `libm::` call until T04's guard passes; `maths_golden` covers any new function
  or constant.
- **Parity:** M10's parity files (`capital_helm`, `beam_landing`, `blast_landing`, `damage_rules`, and the ones both sides
  changed) get T05's classes and Windows mode, with `PortableBasis` for engine-trig inputs; then one re-record of the moved
  fixtures with a README section "M9-T20 re-recorded" (old and new counts, why each moved).
- **Rebuild:** the native library, `scripts/gen_assets.sh` (the generators now match `main`'s), the import; focused tests on the
  touched files in both modes.
- **Push** on the maintainer's go-ahead; both CI builds green.
- **Done when:** the merge committed; the guard and `maths_golden` green; every parity file green in both modes; both CI builds
  green.
- **Done (2026-12-05, in progress until pushed, CI green and the maintainer's OK):** merge `460d01a0` (9 conflicts: docs kept both
  sides, `grid_kernels.rs` took `main`'s move of the battery code, `test_mine_kernel` deleted as on `main`, recordings `main`'s
  until the re-record). `libm`: 35 calls on 29 lines in 11 M10 files; `maths_golden` 18 entries. `pd_share`'s `powi` became
  `libm::pow` (`capital_far_fire.rs:442`), a last-bit change, pinned for exponents 1 to 16 in `maths_golden`'s `far_fire`. 23 parity
  files: `damage_rules` exact, `capital_helm` portable (`PortableBasis.from_axis_angle`), `beam_landing` and `blast_landing` Windows
  mode; all green in both modes. Re-recorded `brain_tolerance`, `turret_kernel` (last bits) and `weapon_rows_battle` (966 → 967, not
  bit for bit run to run). Standard suite (4 shards; shards over the 40-minute limit finished in a second run): green but
  `test_wing_gaps` seed 2 (1 loss where 2 are wanted, from M9-T04's `libm` in `v3::rotated`; seed 8 replaced it in T21).

### M9-T21 Retest everything on the merged base

- **Rule (maintainer, 2026-12-05):** no result from before T20 counts. Each is repeated on `m9` after T20, with assets built from
  `m9`'s own generators, and recorded in a table here (task, check, before, after).
- **Checks:** T14's box checks (`distrobox_setup.sh status`, `vulkaninfo`, the pad, `pactl`); T01 to T03 and T06 to T09 through CI (Linux and Windows) and their local checks; T04's guard, `maths_golden` and AC6
  (`battle` 500 and 1 000, with and without `libm` on the same commit); T05's parity files in both modes; the standard suite twice
  (sharded); T15's `distro_smoke.sh all` with the pad on; T16's `proton_smoke.sh` on the merged base's CI zip; the release's glibc
  floor.
- **The parked T17 work:** saved as `stash@{0}` ("M9-T17 WIP ...") and in `reports/tmp/m9-t17-wip/`; restored after T20, its
  `ci.yml` edits merged with `main`'s (`PROCGEN_MEM_MB`), then T17 continues.
- **Done when:** every row of the retest table passes, or its failure has a task.

**Retest table** (filled as checks run; "before" is the pre-T20 result, "after" the merged base's):

| Task | Check | Before (pre-T20) | After (merged base) |
|---|---|---|---|
| T04 | guard, `maths_golden` | green (15 functions) | green (18 entries, T20) |
| T05 | parity files in both modes | 20 files green | 23 files green, 154/154 each mode (T20) |
| T04 | standard suite (T20's run) | green twice | one failure: `test_wing_gaps` seed 2, 1 loss where 2 are wanted |
| T21 | `test_wing_gaps` seed 2 | passed (4 lost) | chaos from M9-T04's `libm` `sinf`/`cosf` in `v3::rotated` (bisected to `v3.rs`, no semantic change); seed 8 replaced it (`70b410fc`): 4 lost by 91 s with and without `libm`; file 6/6 |
| T21 | local sharded suite fits its limit | 40-minute shard limit (CI's) | `GUT_SHARD_TIMEOUT` override (`96012b04`), 0 refused; CI keeps 2400 s |
| T21 | `test_rebase_in_play` rebase budget (asserts off CI only) | passed (500 µs) | medians at the edge on HEAD and `origin/main` alike (interleaved 502/488/496 against 500/493/501 µs), not `libm`; budget raised to 550 µs (maintainer) |
| T21 | `scripts/distro_smoke.sh` | passed | passes, follow-up for T18/T19: line 22 hard-codes `libscs_native.so`; the AppImage work keeps both platforms green |
| T04 | AC6, `battle` 500 and 1 000, with and without `libm` (2 alternated sweeps of 3 seeds; without = `origin/main`'s library, whose `native/` differs only by the `libm` calls) | 500 6.28 → 6.36 ms, 1 000 7.05 → 7.14 ms (+1.3 %) | 500 5.47 → 5.56 ms (+1.6 %), 1 000 6.75 → 6.88 ms (+1.9 %), medians of the run medians; worst p99 9.01 and 10.13 ms with `libm` (one run without it 12.08 ms, noise); M4: 8.0 / 12.0 ms, 7.42 / 9.22 ms after M4-T44 |
| T14, T15 | `distro_smoke.sh all`, the release rebuilt on the merged base, pad on | passed, pad rows waiting | all three `RESULT: ok`; glibc Arch 2.44, CachyOS 2.44, Mint 2.39 against the floor 2.34; Wayland 60 fps, X11 523 / 570 / 505 fps; `joypads.count = 1` (Switch Pro Controller, mapping known) under Wayland and X11 in every box |
| T16 | `proton_smoke.sh` on CI run 47599169247's zip (`ced5a9af`), GE-Proton11-7, pad on | passed | `RESULT: ok`: headless smoke ok; Vulkan and D3D12 windows 60 fps, `joypads.count = 1` (XInput Controller) in both; `user://` in the prefix's `AppData/Roaming`; no Wine process left after any run; the console wrapper printed and was killed after 60 s (a note, as before) |

**`test_wing_gaps` seed survey (council round 1):** the wing's losses within 240 s (the fight stops at 4), at HEAD and with HEAD's
code on `main`'s native library (no `libm`). 36 against 39 losses; 7 of 10 seeds alike, seeds 4 and 7 one apart each way, only
seed 2 falls below the two the test wants (the swap above). No trend toward fewer losses with `libm`.

| Seed | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
|---|---|---|---|---|---|---|---|---|---|---|
| HEAD (`libm`) | 4 | 1 | 4 | 3 | 4 | 4 | 4 | 4 | 4 | 4 |
| no `libm` | 4 | 4 | 4 | 4 | 4 | 4 | 3 | 4 | 4 | 4 |

### M9-T22 Shader warm-up behind the loading screen

- **Why (M1 spike, 2026-12-06):** the first cinematic shot of every run freezes 250 to 770 ms on Metal (tutorial bay shot: 112
  surface and 28 specialisation pipelines compiled in one frame; free-flight docking-bay launch: 110 and 28). The freeze comes back
  every run, so Metal keeps no usable pipeline cache between runs; Vulkan's cache hides most of it on Linux after the first run, but
  a first run, a driver update or a cleared cache shows it there too.
- **Goal:** the pipelines the scenario will need are compiled while the loading screen is up, not when a ship first comes into
  view: every material of the scenario's ships (their LOD levels, liveries, damage states), its pools (encounters, traffic, wings,
  the player's ship choice), the station and props, the effects (plumes, bolts, explosions, beams, shields) and the sky, drawn once
  under the scenario's own light rig (key star with its shadows, the omni slots) so the Forward+ specialisations match play.
- **Measure first:** a probe of `Performance.PIPELINE_COMPILATIONS_*` and per-frame times from the first frame in space (the spike's
  probe, rebuilt as a real tool or test); the before numbers on the M1 and on the reference machine, then the after numbers and the
  loading screen's added time.
- **Check Godot's own options first** (`rendering/shader_compiler/shader_cache/*`, the pipeline cache, ubershaders in 4.7) and
  record what each does on Metal and Vulkan in `docs/research-notes.md`.
- **Done when:** AC18; GUT tests for the pure parts (what the warm-up gathers); the loading screen's added time recorded.
- **Done (M1 half, 2026-12-06):** Main runs `ShaderWarmup` once its build is done, while the loading screen is still on screen
  (setting `shader_warmup`, on by default). Every distinct mesh and material set in the viewport (`WarmupGather`) is drawn by the
  renderer under the scenario's sky and light rig, plain, faded and mirrored, with an omni light on and then off, plus the HUD's 2D
  shapes (`WarmupCanvas`). Each light state is drawn until the frames compile nothing. Lazy builders expose `prepare_warmup()`.
  Measured with the `pipelines` command and provider. On the M1 with a warm shader cache, pipelines after load went from 117 to 0
  (tutorial) and from 91 to 0 (Frazi bay launch). The worst frame after the first went from 48 to 26 ms and from 36 to 17 ms.
  The loading screen takes 0.35 s and 0.17 s longer (1.4-1.8 s on a cold cache). Numbers and Godot's options are in
  `docs/research-notes.md`. **Open:** AC18 on the reference machine (Vulkan), the maintainer's check.
- **Done (Vulkan half, 2026-12-06):** measured on the host (editor and release build), in the Arch, CachyOS and Mint boxes and with the
  Windows zip of CI run 47639489695 under Proton (Godot picked `vulkan`), tutorial and free flight, warm-up off and on, warm and cold
  cache, every run in a throwaway user and cache dir (`docs/research-notes.md`, "Shader pipelines and the warm-up on Vulkan").
  Pipelines after load: 117/115 (tutorial) and 91 (bay launch) to 0 everywhere. Worst frame after the first with a warm cache:
  host 26-43 ms, boxes 22-44 ms, Proton 14-15 ms (warm-up off: 50-82 ms, 9-10 pipelines in it). Loading screen: +0.13-0.38 s warm,
  3.3-5.0 s cold. **Not clean on a cold cache:** one stray frame of 51-63 ms with 0 pipelines in it on Mint (2 of 4 runs), Arch (1 of 4)
  and Proton (1 of 5), none on the host. **Maintainer 2026-12-06: the cold-cache stray frames are not a fail**; the Vulkan half is met on
  the warm-cache runs. The Proton 1 s stalls were XWayland's 1 fps throttle, not the game (T31's "Linux and Proton" bullet). Not
  fixed here. T12's RTX 3060 PC remains the real Windows check.

### M9-T23 Adaptive resolution

- **Why:** the docking-bay launch shots are GPU pixel-bound on the M1 (16 to 23 ms a frame at 1080p, about 40 % of frames over a
  60 Hz frame); a fixed `upscaler fsr1` fixes them (median 10.9 ms, none over) but costs sharpness everywhere else.
- **Goal:** the 3D view's render scale drops when frames miss the display's frame time and rises again with headroom, inside the
  upscaler's bounds, with hysteresis so it never pumps; the HUD stays at the window's size. A setting (`SettingsSchema`), with its
  state in `state render`.
- **Answered (Q11):** on by default on every machine; FSR 1; render scale between 0.5 and 1.0 of the window height. Metal reports
  no GPU time (`viewport_get_measured_render_time_gpu` is 0 on the M1), so the signal is the frame time.
- **Done when:** AC19; unit tests for the controller (`RefCounted`, fed frame times).
- **Done (M1 half, 2026-12-06):** setting `adaptive_resolution`, on by default. `Upscaler` feeds wall-clock frame times to
  `AdaptiveScale` (pure) and applies its scale through `Upscaling.adaptive_plan`. The target is the display's frame time, at
  most 60 Hz's. The scale runs from 1.0 to 0.5 in about 10 % steps. It drops on 3 misses in 20 frames, rises on headroom or a
  probe after 3 s, and a failed probe backs off, so it never pumps. Under `native` it upscales with FSR 1.0; under a bilinear or
  fsr1 preset, the preset is the ceiling; it is held under fsr2. On the M1 at 1080p with default settings, frames inside 60 Hz
  rose from 60.4 to 97.5 % over the first 10 s of the Frazi bay launch, and from 72.6 to 97.4 % in the tutorial. The scale is
  back at 1.0 by 20-30 s. Vsync does not hold frames on Metal here (`docs/research-notes.md`). **Open:** the reference machine
  stays at native through the tutorial (maintainer).
- **Linux/Wayland (2026-12-06):** on the reference machine (2400x1350, vsync held at 60 Hz) the scale fell to 0.5 in the
  tutorial and the bay launch. No frame was lost (mean 16.68 ms over 36 s), but the vsync-held wall clock jitters: 5-17 % of
  frames read 18-21 ms, each followed by a short one, so "3 misses in 20" kept firing, at 0.5 as at 1.0, and a probe never got
  its 180 clean frames. The GPU took 1.4-2.7 ms at native. Fix: `AdaptiveScale` takes the viewport's GPU time from `Upscaler`
  and judges by it where the driver reports one (Vulkan, D3D12; a miss is over the interval, no jitter allowance); Metal keeps the
  frame time and the M1 tests. Now both runs stay at 1.0 with no change; with the target forced to 1.5 ms the bay launch still
  drops to 0.5 and comes back to 1.0. `state render.adaptive_signal` says which signal judges (`gpu`, `frame`). Numbers in
  `docs/research-notes.md`, "Adaptive resolution on Vulkan under Wayland".

### M9-T24 macOS plumbing

- **`bin/scs_native.gdextension`:** `macos.debug` and `macos.release` = `res://bin/libscs_native.dylib`.
- **Library name:** `scripts/native_lib_name.sh` (and an `is_macos` in `scripts/lib_platform.sh`), `src/perf/native_lib.gd`'s
  `library_file()`, `tests/unit/test_native_required.gd`; `.gitignore` gains `/bin/*.dylib`.
- **`scripts/setup_godot.sh`:** a macOS branch installing `Godot_v4.7.2-stable_macos.universal.zip` (SHA-256
  `c58a24e31d720be9d62f60cb5627c4e695fb72f21b0cfe1bc9ccaa9a3b3ba63e`, its SHA-512 matched the release's `SHA512-SUMS.txt` on
  2026-12-05) as `.tools/godot/Godot.app`, `.tools/godot/godot` a link to `Godot.app/Contents/MacOS/Godot`, the quarantine flag
  cleared; `shasum -a 256` where `sha256sum` is missing.
- **Done when:** Linux unchanged; on the M1 the library builds and loads and `godot --headless --version` prints 4.7.2.
- **Done:** the entries, `is_macos` (the one Darwin test, in `lib_platform.sh`), `native_lib_name`, `library_file()` and its test, and
  `/bin/*.dylib` in `.gitignore`. `setup_godot.sh` has the macOS branch (tested fresh and idempotent on the M1; `LINK_TARGET` keeps the
  Linux link unchanged). On the M1: `build_native.sh` builds the `.dylib`, `test_native_required.gd` 3/3, tutorial smoke `native_loaded =
  true`, no `ERROR:`. Left Linux-only on purpose: `build_appimage.sh`, `distro_smoke.sh`, `pack_linux_release.sh`, `release.yml`, `test_release_scripts.py`.

### M9-T25 The scripts on macOS

- **Asset builder:** `tools/procgen/__main__.py`'s `memory_budget_mb` reads only `/proc/meminfo` and falls back to no limit (two
  station-sized bakes could exhaust 16 GB); `gen_assets.sh`'s `nproc`. The spike needed `PROCGEN_JOBS=4 PROCGEN_MEM_MB=9500`
  (35 min, peak 7.2 GB).
- **Shell:** macOS ships bash 3.2: `bench_quick.sh`'s `mapfile` fails; decide bash 3.2-safe scripts or Homebrew bash, and say so in
  `CLAUDE.md`'s Start here. `godot_lock.sh` without `flock`, `scratch_project.sh`, `run_tests.sh --quick`.
- **Parity:** `ParityFixture`'s mode switch takes the non-Linux mode on macOS, as on Windows.
- **Done when:** AC17; Linux output and exit codes unchanged.
- **Done (Q12, maintainer: require Homebrew `bash` and `coreutils`):** `lib_platform.sh` runs `scs_macos_env` when sourced: on macOS it
  re-executes the script under Homebrew's bash 5 and puts `coreutils`' gnubin first on PATH (Homebrew's bin last, for the optional `flock`
  formula), or exits 1 naming `brew install bash coreutils`; a no-op elsewhere. `godot_lock.sh`, `bench*.sh`, `measure_m3.sh` source it
  (the others already did). `godot_lock.sh` really locks with Homebrew's `flock` (checked: a writer waits out a reader, exit 75 on
  `--timeout`) and runs unlocked without it. New helpers `scs_clone_tree` (APFS clones, so a 7 GB scratch copy is instant), `scs_load_average`,
  `scs_process_command`. `memory_budget_mb` reads `vm_stat` (free, inactive, speculative, purgeable pages, 80 %; tested on sample text).
  `ParityFixture` was already Linux-only exact, so macOS took the Windows mode with no change. `--staged --build-native`, plain and
  `--clean` work on the M1; `bench_quick.sh` starts. Open: none; the `/sys` readers are Linux-only sheet scripts, not in `--quick`.

### M9-T26 Tests that use the C runtime's maths

- `native/src/tier_fire/tests.rs:16` computes its expected value with `GUN_GATE_RAD.tan()` (the C runtime) while the kernel uses
  `libm`: 1 ULP apart on macOS (`left: 4589305875297800839`, `right: ...840`), so `cargo test` fails there; Windows' UCRT may
  differ the same way. Grep every test for std transcendentals building an expected value and move them to `libm`.
- **Done when:** `cargo test` green on Linux and the M1.
- **Done:** `tier_fire/tests.rs` builds its gun gate with `libm::tan`, the kernel's own. A sweep of every Rust test (the `tests.rs`
  files and the inline test modules) found no other bit-exact use of std transcendentals: the rest build loose inputs or compare with
  a tolerance, so they stay. The guard test (`test_the_kernels_hold_no_engine_type`, `test_sim_core.gd`) scans kernel files only and
  is not extended, as tests use std maths for inputs on purpose. `cargo test --release --locked` on the M1: 443 passed, 0 failed
  (was 442 and 1 failed). Linux and Windows are checked by CI's `cargo test` after the push.

### M9-T27 macOS docs and play-test

- `docs/architecture.md`'s platform line and cross-platform section, `CLAUDE.md`, `docs/research-notes.md` (the spike's numbers:
  asset build, import, `battle` 100 and 500, the launch frame times before and after T22 and T23), `docs/playtest.md` (an M1 block in
  the M9 checklist), `info.md`, the roadmap's "Not planned" line.
- **(H):** AC20 on the M1.

### M9-T28 macOS release DMG on the M1

- **Export:** a "macOS release" preset (`architecture` arm64, pack embedded or beside the binary inside the bundle, the icon from
  the generated `app_icon`), Godot's macOS template from the pinned `.tpz` (check it holds `macos.zip`); `libscs_native.dylib` in
  `Contents/Frameworks` and the `.gdextension`'s macOS entries resolving there. `scripts/build_release.sh` gains a macOS mode
  (Linux and Windows output unchanged).
- **Signing (Q13):** `scripts/sign_macos.sh`: the newest valid "Developer ID Application" identity (or `SCS_SIGN_IDENTITY`),
  `codesign --options runtime --timestamp` on the dylib, then the app, with the fewest entitlements that run (no JIT; library
  validation kept: the dylib is signed by the same team); `hdiutil` DMG with an Applications link; `notarytool submit --wait`
  through a keychain profile (`SCS_NOTARY_PROFILE`, made once from the reused API key; the key never enters the repo); `stapler
  staple`; `spctl --assess --type open --context context:primary-signature` and `stapler validate`. No credential in a log or a file
  in the repo.
- **Smoke:** mount the DMG, copy the app out, the release smoke headless and a windowed Metal run (`state render`, the pad, a
  screenshot under `references/screenshots/M9-T28 macOS DMG/`). The pad: whether SDL needs the Input Monitoring permission under
  the hardened runtime.
- **Record** in `docs/research-notes.md`: sizes, times (export, notarization), the identity's expiry (all three on this Mac end
  2027-02-01: a stapled DMG keeps working after; new builds need the renewed certificate).
- **Done when:** AC21.
- **Done so far (2026-12-06):** the "macOS release" preset (`preset.2`, arm64, `io.github.jrssae.space-combat-sim`, Godot's codesign
  and notarization off); `setup_export_templates.sh` keeps `macos.zip` and adds its arm64 slices (the template is universal only);
  `import_etc2_astc.macos=true` in `project.godot` (Godot refuses an arm64 export without it; Linux and Windows unaffected);
  `build_release.sh`'s macOS mode (export, `sign_macos.sh`, the smoke of the app copied out of the DMG; exit 3 not notarized,
  4 key not allowed); `sign_macos.sh` (newest Developer ID by hash, hardened runtime, no entitlements, DMG, notarize, staple,
  `spctl`). The unsigned export: the dylib in `Contents/Frameworks` loads, release smoke ok, Metal windowed run ok, `user://`
  under `~/Library/Application Support`, a 745 MB DMG (`docs/research-notes.md`, "The macOS release DMG").
- **Done (2026-12-06):** the maintainer allowed `codesign` the key and made the `scs-notary` profile (the agreement error
  "A required agreement is missing or has expired" cleared some minutes after accepting the updated agreement);
  `scripts/build_release.sh --no-gen` signed the app (56 s), made the DMG (726 MB, 69 s), notarized it (Accepted, 481 s), stapled
  and verified it, and the smoke of the app copied out of the DMG passed. The maintainer installed it to `/Applications` and
  played: no Gatekeeper warning, the pad works under the hardened runtime. Found: long beach-ball pauses at app start and at
  mission start (T31). The 1 fps an agent sees is macOS throttling a window behind another app, not the build (the editor
  shows the same).

### M9-T29 macOS on CI and the release

- **CI:** a job on GitHub's Apple Silicon runner (`macos-14` or newer, pinned): the Linux-built assets as the artifact (D9.1), the
  dylib with the pinned toolchain, the unsigned export, the release smoke; the quick GUT files only if cheap. Linux and Windows
  jobs untouched.
- **Release:** `release.yml` leaves macOS out (no credentials on CI); `scripts/release_macos.sh` on the M1 builds T28's DMG for a
  tag, checks the tag equals `config/version`, uploads it to the tag's draft release (`gh release upload`) and adds its line to
  `SHA256SUMS`. README's macOS download line.
- **Done when:** AC22.

### M9-T30 The display name and the release file names (Q14)

- **On screen:** "B5 Space Combat Sim" as the window title on every OS, the macOS bundle's name and display name (menu bar, Finder,
  Dock), the Windows executable's product name and file description, the Linux `.desktop` `Name`. `application/config/name` stays
  `space-combat-sim`, so `user://` stays `.../app_userdata/space-combat-sim/` on every OS; the title is set where the game starts,
  through one helper, not in each scene. The macOS bundle id stays `io.github.jrssae.space-combat-sim`.
- **Files:** release files `B5-Space-Combat-Sim-<version>-linux-x86_64.tar.gz`, `-x86_64.AppImage`, `-windows-x86_64.zip`,
  `-macos-arm64.dmg`; inside them `B5-Space-Combat-Sim.x86_64`, `B5-Space-Combat-Sim.exe` and `.console.exe`, and
  `B5 Space Combat Sim.app` (the DMG's volume name the same). Every script, workflow and test that names them follows
  (`build_release.sh`, `sign_macos.sh`, `release_smoke.sh`, `build_appimage.sh`, `distro_smoke.sh`, `proton_smoke.sh`,
  `release.yml`, `ci.yml`), and the docs that name them (`CLAUDE.md`, `docs/playtest.md`, research notes). README's download file
  names change with them (the maintainer's Q14 answer covers that edit; nothing else in README).
- **Done when:** AC23; Linux standard suite green; the macOS DMG rebuilt, signed and notarized under the new names; the Windows
  zip from CI's run.
- **Done (Linux, Windows and shared half, 2026-12-06):** `AppIdentity` (`src/game/app_identity.gd`, `DISPLAY_NAME`) sets the root
  window's title in `Game.boot`, once, on every OS; `Main`'s native-library refusal alert uses it. The `Linux release` and
  `Windows release` presets export to `B5-Space-Combat-Sim.x86_64` and `.exe` (Godot names the `.pck` and `.console.exe` after the
  export path); the Windows product name and file description say "B5 Space Combat Sim"; the AppImage's `.desktop` `Name` does too.
  `build_release.sh`, `pack_linux_release.sh`, `build_appimage.sh`, `release_smoke.sh`, `distro_smoke.sh`, `proton_smoke.sh`, `ci.yml`,
  `release.yml` and the `windows-release` action follow; `docs/architecture.md` §23, `docs/playtest.md`, `CLAUDE.md` and README's
  Linux and Windows download names too, and `docs/research-notes.md` has a new section (its dated measurements keep the old names).
  Kept as they were: `application/config/name` (`user://`), the `.desktop` id and icon name `space-combat-sim`, the bundle id.
  Tests: `test_app_identity.gd` (title, project name pinned), `DisplayNameTests` and the renamed tarball and AppImage checks in
  `test_release_scripts.py`. Checked in a staged scratch copy: a real `build_release.sh --no-gen` and its smoke, the tarball and the
  AppImage (`Name=B5 Space Combat Sim`), and the exported binary's window titled "B5 Space Combat Sim" (`wmctrl`, X11).
- **Done (macOS half, 2026-12-06, M1):** the `macOS release` preset exports `build/macos/B5 Space Combat Sim.app`. Godot names the
  bundle executable, the `.pck` and `CFBundleName`/`CFBundleDisplayName` after the project name whatever the `.app` is called, and the
  preset has no name option, so `build_release.sh` sets the two plist keys with `plutil` before signing; the executable and pack inside
  keep `space-combat-sim`. `sign_macos.sh` names the DMG volume "B5 Space Combat Sim"; `MacPresetTests` follows. Staged copy: Python 424
  ok, Rust 443, `--quick` GUT 2319 of 2319. `build_release.sh --no-gen`: `B5-Space-Combat-Sim-0.9.0-macos-arm64.dmg` (726 MB) holding
  `B5 Space Combat Sim.app`, signed, notarized (Accepted), stapled, `spctl` accepted (DMG and app), release smoke ok; a windowed run
  from the mounted DMG shows owner and title "B5 Space Combat Sim"; the log stays under `app_userdata/space-combat-sim/`. (The Mac
  session first wrote its own title helper in parallel; it was dropped for `AppIdentity` when the two were joined.)
- **Still to do:** Windows on CI: the zip holds `B5-Space-Combat-Sim.exe`, `.console.exe`, `.pck`, `scs_native.dll`, the file
  properties show the new product name, `proton_smoke.sh` on that zip. Then this row becomes `done`.

### M9-T31 Load stalls at app start and mission start

- **Found (2026-12-06):** the signed app installed in `/Applications` shows a spinning beach ball for a long time at start and again
  when a mission launches; after that it plays well. A 6 s sample at start had the main thread busy in Godot's own code (the release
  template is stripped), not in file reads or a system call. A window behind another app runs at 1 fps on macOS, so timing runs
  keep the game window in front (`open -a`).
- **Measure first:** time to the main menu and to the first flying frame, first launch after install and later launches, for the
  installed app, the app in `build/macos/` and the editor (`--path .`); what runs on the main thread in each gap (Godot's
  `--verbose`, the loading screen's own timings, a debug-template export with symbols if needed). Candidates: resources loaded on
  the main thread without yielding, the T22 warm-up, Metal shader compilation (Godot's shader cache under `user://`), the 4.6 GB
  pack with both texture formats (T28), Gatekeeper's first-launch check of the bundle.
- **Linux and Proton (measured 2026-12-06, `c67cf3c2`, measure only; numbers in `docs/research-notes.md`, "Load stalls (M9-T31), Linux and Proton"):**
  the stalls are there on Linux too. Release build on the Wayland host, tutorial: the window shows its first frame at 0.4-0.7 s, then
  presents nothing until the main menu is ready (1.7 s on a later launch, 3.4 s on a first launch with empty caches) and nothing again
  from `play` until the flying scene is up (1.7 s later, 7.4 s first: the build 1.3-2.5 s plus the warm-up 0.3 s warm or 4.7 s cold).
  The free-flight bay launch takes 4.8 s later and 9.4 s first. The editor adds about 1.2 s at the start. The loading screen does not
  animate (0 frames in either gap). With the warm-up off the first launch's mission gap is 4.7 s instead of 7.4 s. Under Proton (XWayland)
  the times are the same shape and longer: menu 6.8-7.2 s later and 8.4-9.0 s first, `play` to flying 2.4 s later and 8.1-8.4 s first
  (Wine itself takes 3.2-3.9 s to reach Godot's device line). No compositor ping or "not responding" prompt was seen on Wayland; XWayland's
  throttle (1 fps spells of 7-100 s in 3 of 15 Proton runs) is a separate thing, not the game.
- **Fix:** whatever the measurement shows, for every platform (the same loading code runs on Linux and Windows): load on a thread
  with the loading screen animating, or split the work across frames. The ETC2 copies the game never reads come out of the macOS
  pack if they are the cause.
- **Done when:** AC24; Linux unchanged or faster (the same timings there); tests green.

### M9-T32 Shorter test times (M10.5-T04 review, pulled into M9)

- **Why (maintainer, 2026-12-06):** the standard suite takes over 2 h on the maintainer's machine and about 3 h of CI runner time for
  GUT alone. M10.5-T04 reviewed every test (`docs/research/m10.5/test-review.md`, copied from `m10.5` at `aac1ea50`; reviewed at
  `59836bc6`, which is `d776625b` plus one planning commit, so its file list matches m9's apart from M9's own tests). The maintainer
  pulled it into M9 as an improvement.
- **First, no coverage change:** S1, `scripts/run_tests.sh --jobs N` (the GUT shards as parallel processes, the Python tests as one
  more, readers overlapping under the lock scripts); S2, `scripts/gut_shards.py` and `scripts/python_shards.py` weights from a
  current green run.
- **Then, one at a time, only those the maintainer approves:** R1 to R13 and S3 to S6 from the review's tables. PLAUSIBLE entries are
  read on both sides before acting. Every kept guard stays (parity recordings, the damping guard, the kernel guard, 1-vs-6 and
  threaded-vs-delayed).
- **Approved (maintainer, 2026-12-06):** R4, R5, R6, R7, R8, R10 (scenario merges and trims, each read on both sides first), R11, R12,
  R13 and S3 (Python), S5 (faster sim for the long flights) and S6 (the least-changed slow scenario files move from the gate to
  `--full`). R1, R2, R3 and R9 wait for the maintainer.
- **Decisions (maintainer, 2026-12-06):** `--jobs` is opt-in, the default stays serial (N=1, today's run). S6's file list is proposed
  by the agent and approved by the maintainer before any file moves. Order: S1 and S2, then the Python items (R11 to R13, S3), then
  the scenario items (R4 to R8, R10, S5), then S6.
- **S1/S2 (as built):** `scripts/run_tests.sh --jobs N` (standard and full): after the shared native build, Rust tests, import and compile
  check, N GUT shards (`gut_shards.py files k N --no-wall-clock`, each Godot with a `user://` of its own), N Python shards
  (`python_shards.py modules k N`) and the console smokes run at once, each logging to `reports/jobs/<name>.log`; then the nine
  files that assert the wall clock (`WallClockBudget` users and `test_bench.gd`, `gut_shards.py wall-clock`) run alone: in a first
  run beside the shards, `test_rebase_in_play` (557 us against 550) and `test_bench` (a chain count) failed, both pass alone. A
  per-process pass/fail and wall time ends the run; a failure names the process and its log. S2: weights from CI run
  `47686498745` (`8ff815b6`), GUT 184 min and Python 110 min of runner time (`test_cargo_bay` 380 s added, `test_civilian_escort`
  777, `test_ea_asimov` 1,124). GUT shards 7 to 8: seven came out at 1,626 s each, past the planner test's 60 % of the 2,400 s
  timeout. Slowest shard, old split against new: GUT 1,846 s (shard 2, measured 1,843) to 1,422 s predicted; Python 2,155 s
  (shard 5, measured 2,128) to 1,124 s (`test_ea_asimov` alone). Measured on the maintainer's machine: serial, over 2 h
  (maintainer); `--jobs 3`, 4,197 s (70 min) on a `--staged` scratch copy: GUT 3,525 / 3,865 / 3,732 s, Python 1,923 / 2,243 /
  2,314 s, smokes 230 s, the wall-clock files 242 s. One process peaked at 5.0 GB (a Python build), the GUT ones at 1.7 to 2.6 GB;
  13 GB stayed free, so N=3 with other agents on the machine. The one failure there, `test_refview_compare`'s `python3 -I` run,
  came from the scratch copy having no `.venv`: the shard rerun with the venv passed (1,311 s, quiet machine), as it did in the run from the checkout.
- **Python items (as built):** times are local, one module per process, four lanes at once, before and after. R11: the full
  3 x 3 x 3 offset grid and its corners gave the same least gaps on all four collars (lock 1.90 m, hull 29.40 and 29.46 m, each
  minimum on a corner), so the test sweeps the left collars on the centred pose and the 8 corners. The sweep itself takes about
  4 s locally, so the review's 380 s was the class's build, not this test: `test_ea_asimov` went from 800 to 749 s, mostly noise.
  Its real cost is `test_both_shuttles_fly_their_lanes_through_the_mouth_into_their_berths`, 514 s on CI, which the review does not
  name. R12: the seed-7 build is gone from 8 files, 811 to 600 s. `test_jumpgate` keeps its check, which also asserts the mesh and
  hardpoints byte for byte apart from the seed, more than the two kept files assert, and costs one small build. R13: 386 to 324 s.
  S3 (`tools/procgen/tests/build_cache.py`): the 6 Starfury and station modules in one process went from 1,235 to 859 s, and
  `test_starfury_aurora` alone from 253 to 166 s. No test writes into a shared build, and the same-seed determinism checks still
  make their second build themselves. `python_shards.py` weights scaled by each module's ratio.
- **`--jobs 3` after the Python items (HEAD `5bc3f50f`, staged scratch copy, venv linked):** exit 0 in 4,079 s. Each process's
  predicted time (the planner's CI seconds, N=3) against its actual time (local s) and the ratio:

  | Process | f80d31c8 predicted | f80d31c8 actual | ratio | HEAD predicted | HEAD actual | ratio |
  | --- | --- | --- | --- | --- | --- | --- |
  | gut_1 | 3,402 | 3,525 | 1.04 | 3,402 | 3,427 | 1.01 |
  | gut_2 | 3,712 | 3,865 | 1.04 | 3,712 | 3,746 | 1.01 |
  | gut_3 | 3,712 | 3,732 | 1.01 | 3,712 | 3,653 | 0.98 |
  | gut_clock | 243 | 242 | 1.00 | 243 | 242 | 1.00 |
  | python_1 | 2,217 | 1,923 | 0.87 | 2,056 | 1,957 | 0.95 |
  | python_2 | 2,216 | 2,243 | 1.01 | 2,056 | 1,912 | 0.93 |
  | python_3 | 2,215 | 2,314 | 1.04 | 2,057 | 2,114 | 1.03 |

  Overall, local over CI: 1.01 (f80d31c8) and 0.99 (HEAD). With three of each kind at once, a process on this machine runs at
  about a CI runner's speed, so the CI weights predict `--jobs 3` within 5 % per GUT shard and 13 % per Python shard.
- **R10 (as built, 2026-12-07):** `scripts/run_tests.sh` no longer runs the `rebase`, `damage` or `destruction` console smokes;
  their GUT tests (`test_rebase_in_play`, `test_damage`, `test_destruction`) remain. The review estimated 25 s of CI time saved.
  The 4,079 s `--jobs 3` run above predates this change and does not measure that saving.
- **Done when:** AC25; CI green on every platform.

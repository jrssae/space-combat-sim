# Milestone 9: Windows build and Linux distributions

> "A second platform." (`docs/roadmap.md`)

**Status:** **accepted 2026-12-08 by the maintainer** and merged into `main` (started 2026-11-27); every task is `done`, and
T13 cut the `v0.5.0` release from `main` (T13 has the close-out's runs). Branch `m9` was first cut from `m10` at `af5492c9`; on 2026-11-27 the maintainer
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
| AC22 | macOS on CI and the release (T29): every push builds the dylib on a GitHub Apple Silicon runner, exports an unsigned `.app` from the Linux-built assets and smokes it; a script on the M1 adds the signed DMG to a tag's draft release and its line to `SHA256SUMS` | A | Met 2026-12-08. Release half: `scripts/release_macos.sh v0.5.0 --reuse` added the signed DMG and its `SHA256SUMS` line to the v0.5.0 draft (digest checked back). CI half met the same day: the `macos` job in `ci.yml` green on its first run (48179861624, about 20 min) |
| AC23 | Display name (T30, Q14): the window title, the macOS menu bar and Finder name, the Windows file properties and taskbar, and the Linux launcher show "B5 Space Combat Sim"; the release files are `B5-Space-Combat-Sim-<version>-...` (tarball, AppImage, zip, DMG) with the executables named to match; settings and logs still under `.../app_userdata/space-combat-sim/`; every platform's release smoke green | A | macOS met 2026-12-06 (DMG, app name, title, user://); Linux and Windows open |
| AC24 | Load stalls (T31): from the installed signed app on the M1, the main menu shows and a mission starts without a spinning beach ball (the main thread answers the window server at least every 2 s while loading); the times to the menu and to flight are recorded before and after, first launch and later launches | A || Met 2026-12-07 (maintainer closed T31): later launches menu 1.76 s, Play to flight 0.68 s, no beach ball; the first launch of a new app waits 13.9 s (was 32.5 s); the cold Metal cache stall (18 to 78 s, once per machine and content) accepted as an engine limit |
| AC25 | Shorter test times (T32, from M10.5-T04's review): `scripts/run_tests.sh --jobs N` runs the GUT shards and the Python tests in parallel on one machine; the CI shard weights match a current green run; the review's removals and merges the maintainer approves are applied, each keeping the coverage the review names; the standard suite's wall time before and after recorded | A | S1/S2: serial over 2 h (maintainer); `--jobs 3` 70 min (4,197 s) on the maintainer's machine; CI's slowest GUT shard 1,846 to 1,422 s predicted (8 shards), Python 2,155 to 1,124 s. After R11 to R13 and S3: `--jobs 3` 68 min (4,079 s), exit 0. **Met as a partial improvement:** the rest of T32 is saved for M10 as M10-T113 (maintainer, 2026-12-07): R4 to R8, S5 and S6, and R1 to R3 and R9 still waiting for the maintainer |
| AC20 | (H) On the M1 MacBook Pro: the tutorial and a free-flight launch in a non-Starfury hull with the gamepad, no visible freeze or judder at the first shots, settings kept after a restart | H | Met 2026-12-07 (maintainer play-test on the M1) |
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
| T01 | Repo plumbing: the `.gdextension`'s Windows entries, `.gitignore`, one per-OS library-name helper, reserved Windows names refused as profile names | - | Sonnet | Linux | Linux green; no `libscs_native.so` literal outside the helper and its tests | done |
| T02 | Godot editor and export templates on Windows: the win64 editor pinned by SHA-256, the Windows templates kept, self-contained mode for exports | - | Sonnet | Linux (Windows in T09) | Linux release byte-identical in layout; hashes in `docs/research-notes.md` | done |
| T03 | The native DLL with MSVC: `+crt-static`, `build_native.sh` and `lib_tests.sh` on Windows, cargo tests | T01 | Sonnet | Linux (Windows in T09) | Linux build unchanged; the Windows path written per Q2 | done |
| T04 | `libm` in the native kernels, on Linux: the dependency, the call sites, the guard, `maths_golden`, the ULP tolerances, the re-record, the benchmark (Q1) | - | Opus | Linux | Suite green twice; AC6 numbers; README section | done |
| T05 | Windows mode for the mixed parity tests: the 3 fixable files, the 12 Linux-exact ones, the Jolt finding (Q1, D9.5) | T04 | Opus | Linux (Windows in T10) | Linux bit-exact as before; the Windows mode runs on Linux by a test switch and passes | done |
| T06 | The scripts under Git Bash: no `flock`, Python's name and venv, CRLF, the settings path, the `fork` test, the smoke's kill | T01 | Sonnet | Linux (Windows in T09) | Linux output and exit codes unchanged | done |
| T07 | Windows export preset and release zip: "Windows release" preset, `build_release.sh` Windows mode, the icon and version info, `release_smoke.sh` on Windows (Q3) | T02, T03, T06 | Sonnet | Linux (Windows in T09) | Linux preset unchanged; the Windows preset reviewed against Godot 4.7.2's options | done |
| T08 | Renderer driver reporting: `state render` names the driver, the log warns on the D3D12 fallback, the setting explicit (Q5) | - | Sonnet | Linux | Tests green; `info.md` current | done |
| T09 | Windows CI job: `shell: bash`, assets as an artifact, the MSVC build, the per-push subset and the full-run triggers, the zip as an artifact (Q4, D9.1) | T01 to T03, T06, T07 | Opus | Windows runner | AC1 green on a pushed `m9`; Linux jobs untouched | done |
| T10 | Confirm on the Windows runner: `maths_golden`, the exact classes, the Windows mode, the full GUT run once | T04, T05, T09 | Opus | Windows runner | AC2, AC3, AC5; the open checks answered in `docs/research-notes.md` | done |
| T11 | Docs: `CLAUDE.md`, architecture, research notes, the playtest checklist, third-party, `info.md` | T10 | Sonnet | - | AC8 except the roadmap row | done |
| T12 | (H) Play-test on the RTX 3060 PC: the tutorial with the gamepad and the keyboard (Q6) | T10, T11 | maintainer | RTX 3060 PC | AC9 | done |
| T14 | Distroboxes for Arch, CachyOS and Linux Mint on the maintainer's Linux machine: `scripts/distrobox_setup.sh` (create, status, remove), digest-pinned images, own homes, default desktop packages only (D9.6) | - | Sonnet | maintainer's Linux machine | AC10 | done |
| T15 | The Linux release on Arch, CachyOS and Mint: `scripts/distro_smoke.sh`, the headless smoke and the windowed runs per box, the glibc floor, the results in the research notes | T04, T14 | Sonnet | maintainer's Linux machine | AC11; AC12 asked of the maintainer | done |
| T16 | The Windows release under Proton on the Linux machine: `scripts/proton_smoke.sh`, CI's zip, the headless smoke, a Vulkan and a D3D12 window, the pad; optionally the parity files in their Windows mode under the win64 editor (D9.7) | T09 (T05 for the optional part) | Sonnet | maintainer's Linux machine | AC13 | done |
| T17 | GitHub Releases from a tag: `release.yml`, the version check, the Linux tarball and the Windows zip built and smoked, `SHA256SUMS`, a draft release; "Making a release" in `docs/playtest.md` (D9.8) | T07, T09 | Sonnet | Linux and Windows runners | AC14 | done |
| T18 | The Linux AppImage on the release: `scripts/build_appimage.sh` (AppDir, static type-2 runtime, `.desktop`, generated icon), added to `release.yml`, smoked in the three distroboxes and on the host (D9.8) | T17, T14 | Sonnet | maintainer's Linux machine | AC15 | done |
| T19 | Keep both platforms green after M9: the "Platforms" rules in `CLAUDE.md`, the cross-platform section in the architecture, the milestone template's Platforms criterion and close-out runs, and M10's "adopt M9" task | T10 | Opus | - | AC16 | done |
| T20 | Merge `main` into `m9` (M10's work in progress, 459 commits) and adopt it: the conflicts, M10's kernels on `libm`, M10's parity files classed with a Windows mode, one re-record, assets and native library rebuilt (maintainer, 2026-12-05) | - | Opus | Linux | Merge committed; the guard and `maths_golden` green; every parity file green in both modes; pushed and both CI builds green | done |
| T21 | Retest everything on the merged base: each earlier task's "Done when" (T01 to T09, T15, T16), the standard suite twice, AC6, the release and its glibc floor, the distroboxes, Proton, the parked T17 work restored | T20 | Opus | Linux and Windows runners | Every earlier result repeated on `m9` after T20, recorded in a table in the T21 section | done |
| T22 | Shader warm-up behind the loading screen: every material a scenario can show compiled under its light rig before play starts, on every platform and renderer (Q10) | - | Opus | M1 (Metal) and Linux | AC18 | done |
| T23 | Adaptive resolution: the 3D render scale follows the frame time between 0.5 and 1.0 with FSR 1, a setting, on by default (Q10, Q11) | T22 | Opus | M1 (Metal) and Linux | AC19 | done |
| T24 | macOS plumbing: the `.gdextension`'s macOS entries, `libscs_native.dylib` in the library-name helpers, `.gitignore`, `setup_godot.sh`'s macOS branch with the universal editor pinned by SHA-256 (D9.9) | - | Sonnet | M1 and Linux | Linux unchanged; the native library loads on the M1 | done |
| T25 | The scripts on macOS: the asset builder's memory budget and job count, bash 3.2 or Homebrew bash, `flock`, `scratch_project.sh`, `run_tests.sh --quick`, the parity files in their non-Linux mode (D9.9) | T24 | Sonnet | M1 and Linux | AC17; Linux output and exit codes unchanged | done |
| T26 | Tests that build expected values with the C runtime's maths: `tier_fire`'s `GUN_GATE_RAD.tan()` and any like it move to `libm` (found on macOS, a Windows risk) | - | Sonnet | M1 and Linux | `cargo test` green on both | done |
| T27 | macOS docs and play-test: architecture's platform line, `CLAUDE.md`, the research notes (the M1 numbers), `docs/playtest.md`, `info.md`, the roadmap; the (H) play-test on the M1 | T22 to T26 | Sonnet, maintainer | M1 | AC20; AC8's docs name macOS | done |
| T28 | macOS release DMG on the M1: the "macOS release" preset (arm64), the dylib in the bundle, the hardened runtime and entitlements, `build_release.sh`'s macOS mode, `scripts/sign_macos.sh` (sign, DMG, notarize, staple, verify), the smoke from the DMG (Q13, D9.9) | T24, T25 | Opus | M1 | AC21 | done |
| T29 | macOS on CI and the release: a per-push job on GitHub's Apple Silicon runner (dylib, unsigned export, smoke), the M1 script that adds the signed DMG and its checksum to a tag's draft release; README's download line (Q13) | T28, T30, T17 | Opus | M1 and the macOS runner | AC22 | done |
| T30 | The display name "B5 Space Combat Sim" on every OS and the release files renamed to match; the settings folder unchanged (Q14) | T28 | Sonnet | M1 and Linux (Windows on CI) | AC23 | done |
| T31 | Load stalls: the beach ball at app start and at mission start on the M1, measured, found and fixed on every platform | T28 | Opus | M1 and Linux | AC24 | done |
| T32 | Shorter test times, a partial improvement (maintainer, 2026-12-07): from M10.5-T04's test-suite review (`docs/research/m10.5/test-review.md`), S1 (`run_tests.sh --jobs N`), S2 (re-weighted CI shards), S3 (shared Python builds) and R10 to R13 built here; the rest (R4 to R8, S5, S6, and R1 to R3 and R9 if approved) saved for M10 as M10-T113 | - | Opus | Linux (CI) | AC25 | done |
| T13 | Close-out: the standard suite on Linux, the roadmap row, status lines, acceptance asked, the merge per Q7, then release `v0.5.0` from `main` | all | controller | Linux | AC4; the maintainer accepts; `v0.5.0` published | done (the `v0.5.0` draft from the tag; the maintainer publishes it) |

### M9-T01 Repo plumbing

Read the [task file](m9/T01.md).

### M9-T02 Godot editor and templates on Windows

Read the [task file](m9/T02.md).

### M9-T03 The native DLL with MSVC

Read the [task file](m9/T03.md).

### M9-T04 `libm` in the native kernels (Linux)

Read the [task file](m9/T04.md).

### M9-T05 Windows mode for the mixed parity tests

Read the [task file](m9/T05.md).

### M9-T06 The scripts under Git Bash

Read the [task file](m9/T06.md).

### M9-T07 Windows export preset and release zip

Read the [task file](m9/T07.md).

### M9-T08 Renderer driver reporting

Read the [task file](m9/T08.md).

### M9-T09 Windows CI job

Read the [task file](m9/T09.md).

### M9-T10 Confirm on the Windows runner

Read the [task file](m9/T10.md).

### M9-T11 Docs

Read the [task file](m9/T11.md).

### M9-T12 (H) Play-test on the RTX 3060 PC

Read the [task file](m9/T12.md).

### M9-T13 Close-out

Read the [task file](m9/T13.md).

### M9-T14 Distroboxes for Arch, CachyOS and Linux Mint

Read the [task file](m9/T14.md).

### M9-T15 The Linux release on Arch, CachyOS and Linux Mint

Read the [task file](m9/T15.md).

### M9-T16 The Windows release under Proton on the Linux machine

Read the [task file](m9/T16.md).

### M9-T17 GitHub Releases from a tag

Read the [task file](m9/T17.md).

### M9-T18 The Linux AppImage on the release

Read the [task file](m9/T18.md).

### M9-T19 Keep both platforms green after M9

Read the [task file](m9/T19.md).

### M9-T20 Merge `main` into `m9` and adopt M10's code

Read the [task file](m9/T20.md).

### M9-T21 Retest everything on the merged base

Read the [task file](m9/T21.md).

### M9-T22 Shader warm-up behind the loading screen

Read the [task file](m9/T22.md).

### M9-T23 Adaptive resolution

Read the [task file](m9/T23.md).

### M9-T24 macOS plumbing

Read the [task file](m9/T24.md).

### M9-T25 The scripts on macOS

Read the [task file](m9/T25.md).

### M9-T26 Tests that use the C runtime's maths

Read the [task file](m9/T26.md).

### M9-T27 macOS docs and play-test

Read the [task file](m9/T27.md).

### M9-T28 macOS release DMG on the M1

Read the [task file](m9/T28.md).

### M9-T29 macOS on CI and the release

Read the [task file](m9/T29.md).

### M9-T30 The display name and the release file names (Q14)

Read the [task file](m9/T30.md).

### M9-T31 Load stalls at app start and mission start

Read the [task file](m9/T31.md).

### M9-T32 Shorter test times (M10.5-T04 review, pulled into M9)

Read the [task file](m9/T32.md).

## Task files

- [M9-T01 Repo plumbing](m9/T01.md)
- [M9-T02 Godot editor and templates on Windows](m9/T02.md)
- [M9-T03 The native DLL with MSVC](m9/T03.md)
- [M9-T04 `libm` in the native kernels (Linux)](m9/T04.md)
- [M9-T05 Windows mode for the mixed parity tests](m9/T05.md)
- [M9-T06 The scripts under Git Bash](m9/T06.md)
- [M9-T07 Windows export preset and release zip](m9/T07.md)
- [M9-T08 Renderer driver reporting](m9/T08.md)
- [M9-T09 Windows CI job](m9/T09.md)
- [M9-T10 Confirm on the Windows runner](m9/T10.md)
- [M9-T11 Docs](m9/T11.md)
- [M9-T12 (H) Play-test on the RTX 3060 PC](m9/T12.md)
- [M9-T13 Close-out](m9/T13.md)
- [M9-T14 Distroboxes for Arch, CachyOS and Linux Mint](m9/T14.md)
- [M9-T15 The Linux release on Arch, CachyOS and Linux Mint](m9/T15.md)
- [M9-T16 The Windows release under Proton on the Linux machine](m9/T16.md)
- [M9-T17 GitHub Releases from a tag](m9/T17.md)
- [M9-T18 The Linux AppImage on the release](m9/T18.md)
- [M9-T19 Keep both platforms green after M9](m9/T19.md)
- [M9-T20 Merge `main` into `m9` and adopt M10's code](m9/T20.md)
- [M9-T21 Retest everything on the merged base](m9/T21.md)
- [M9-T22 Shader warm-up behind the loading screen](m9/T22.md)
- [M9-T23 Adaptive resolution](m9/T23.md)
- [M9-T24 macOS plumbing](m9/T24.md)
- [M9-T25 The scripts on macOS](m9/T25.md)
- [M9-T26 Tests that use the C runtime's maths](m9/T26.md)
- [M9-T27 macOS docs and play-test](m9/T27.md)
- [M9-T28 macOS release DMG on the M1](m9/T28.md)
- [M9-T29 macOS on CI and the release](m9/T29.md)
- [M9-T30 The display name and the release file names (Q14)](m9/T30.md)
- [M9-T31 Load stalls at app start and mission start](m9/T31.md)
- [M9-T32 Shorter test times (M10.5-T04 review, pulled into M9)](m9/T32.md)

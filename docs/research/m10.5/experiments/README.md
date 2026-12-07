# M10.5 experiment code

Scratch-only code the M10.5 experiments ran (milestone rule "keep the experiment code"). Not part of the game: probes are
autoloads or `-s` scripts dropped into a scratch copy (`scripts/scratch_project.sh`), and the shell scripts hold the exact runs.
Paths inside them point at the scratch copies and session folders they ran in; adjust before reuse. Changes to tracked files
are patches next to each report (`../tNN-*.patch`).

- `t01-t03/`: T01 baseline and large fleets (`t01_run.sh`, `tier_bench.sh`, `win_bench.sh`), T02 4.8-rc2 trial (`t02_vram.sh`,
  `streamify.py`, `gut_set.sh`), T03 Godotite 0.9.0 (`t03_run.sh`, `t03_pop.sh`; `godotite/`: the near-range hook
  `t105_godotite.gd`, the hull densifier `t105_dense.gd`, the render tweaks and frame-time sampler `t105_tweaks.gd`, the streaming probe
  `t105_stream.gd`); `thumbs/`: the screenshot diff helper. Report: `../experiments.md`.
- `t19/`: Godot 4.8-rc2 with texture streaming: the sidecar converters (`stream_sidecars.py`, `keep_stream_sidecars.py`), the
  frame probe `t19_probe.gd`, the runs (`build.sh`, `timing.sh`, `hbench.sh`, `gut.sh`, `gutlist.sh`, `summ.py`), the LOD check
  (`lods.gd`, `test_t19_lods.gd`) and `jolt-probe/` (the game-free Jolt 5.5 vs 5.6 probe). Report and patch: `../t19-godot48.*`.
- `t06-t13/`: optimised builds and Tracy: the exact scons lines and module list (`scons-lines.sh`, `modules.txt`, `build.sh`),
  Godot's one-shared-Tracy-client patch (`godot-4.7.2-tracy-shared-client.patch`, against Godot's source, not this repo), the
  native variants and PGO (`native_builds.sh`, `native2.sh`, `pgo.sh`), the timing runs (`run.sh`, `matrix.sh`, `matrix_cap.sh`,
  `parse.py`) and the capture (`tracy_capture.sh`, `tracy_export.sh`). Report and patches: `../t06-t13-*`.
- `t22/`: the idle cores: the switch runs (`run.sh`, `batch_headless.sh`, `batch_windowed.sh`, `parse.py`), T19's probe with
  wall-clock frames (`t22_probe.gd`) and the after capture (`tracy_capture.sh`, `zones.py`). Report and patches: `../t22-*`.
- `t21/`: the 4.8 move kit: `make_patches.sh` (splits the kit's worktree into the five ordered patches and checks each file is in
  one), `apply_kit.sh` (applies them to a `--staged` copy and streams the older assets' sidecars with T19's converter), the
  test runs (`gut.sh`, `pytests.sh`), and the Shuttle's LOD probes (`borders.py`, `glb_variant.py`, `glb_split_probe.py`,
  `probe_lods.gd`, run in a tiny project holding one glb). Report and patches: `../t21-*`.
- T20's prototype is entirely in `../t20-plumes.patch`. T04, T11, T12 and T17 were reports only.


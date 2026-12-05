# Godot 4.8 evaluation (M10-T83, on 4.8-rc1)

Measured 2026-11-28 on the maintainer's RX 6950 XT (RADV, Forward+), HEAD `fbfa0a37`, against the pinned 4.7.2. Everything ran
in scratch copies (`reports/scratch/t83-base` on 4.7.2, `reports/scratch/t83-48m` on rc1, the same sources, assets and native
library); nothing in the repo changed, and `scripts/setup_godot.sh` still pins 4.7.2. Raw data, logs and the scripts used are in
`reports/t83/` (gitignored): `install.md`, `port_log.md`, `suite_compare.md`, `features.md`, `measure.sh`, one folder per label.

## Summary and recommendation

**Move at 4.8-stable, not on the rc, as its own task after the maintainer's OK.** On rc1 the game renders the same frame at the
same cost (same draws, triangles and VRAM, GPU time within 0.01 ms, screenshots pixel-identical within run-to-run noise), and
the CPU bench is no worse. The move costs about one medium task, most of it re-recording 9 Jolt parity fixtures.

| Order | What | Why |
|---|---|---|
| 1, now on 4.7.2 | gdext feature `lazy-function-tables` in `native/Cargo.toml` | removes the 4.8 start-up panic that fails 13 smokes; tested clean on both versions |
| 2, at the move | `display/window/size/enable_toggle_fullscreen_shortcut=false` (or keep it on purpose, (H)) | 4.8 turns Alt+Enter into a fullscreen toggle by default |
| 3, after the move | contact shadows as a `SettingsSchema` option, default off until (H) | the only prototype that visibly changes our hulls; +0.17 ms GPU at 1080p |
| 4, after the move | texture streaming, only if VRAM becomes a limit | fleet scene: -566 MB (Godot's count), -765 MB on the card; no visible pop-in after frame 5 |
| Later, a visuals task | `Trail3D` for missile or fighter contrails | works, cheap, but needs a custom shader for glow and a fix for floating-origin rebases |
| Skip | multi-bounce AO | no effect on our baked material AO; we use no SSAO |

## What 4.8 brings (relevant to us)

Full inventory with PR numbers: `reports/t83/features.md`. "Setting" = a project setting or node property, no code of ours.

| Feature | Setting or API | Kind |
|---|---|---|
| Screen-space contact shadows | `rendering/lights_and_shadows/contact_shadow/enabled` (+ `shadow_length`, `surface_thickness`); per light `Light3D.shadow_contact_shadows_allow` (default true), `shadow_contact_shadows_blur`. Directional lights with shadows only, Forward+ only | setting |
| Multi-bounce AO | `rendering/lights_and_shadows/multi_bounce_occlusion/enabled` | setting |
| Mip-level texture streaming | `rendering/textures/streaming/enabled` (+ `min_lod`, `max_lod`, budget keys); importer `streamed_texture_2d` ("Texture2D Streamed") giving `StreamedTexture2D`; singleton `TextureStreaming` | setting + importer change in `tools/procgen`'s `.import` writer |
| `Trail3D` ribbon node | `lifetime`, `width`, `width_curve`, `color_gradient` (no overbright), `material_mode` MIX/ADD/CUSTOM | code |
| Fullscreen shortcut | `display/window/size/enable_toggle_fullscreen_shortcut` (default **true**), action `ui_toggle_fullscreen` (Alt+Enter) | setting |
| Allocation-free physics queries | `PhysicsDirectSpaceState3D.intersect_ray_into` and the other `*_into` calls | code |
| Point velocity helpers | `RigidBody3D.get_velocity_at_position()` / `get_velocity_at_local_position()` | code |
| Jolt 5.6, SDL 3.4.16, faster property access, ~12 MB less RAM | automatic | - |
| Texture importer keys `compress/high_quality_mode`, `mipmaps/preserve_alpha_test_coverage`, `mipmaps/alpha_test_threshold` | written into every texture `.import` on the first 4.8 import | automatic |

## Measured on the RX 6950 XT

Method: `reports/t83/measure.sh`, three scenes (B5 close-up on the tour's Cobra-arm shot, the showcase fleet with three far
capitals, the Starfury cockpit), frozen at `timescale 0.05`, five `state render` samples a run, VRAM from Godot and from sysfs.
Plain 4.7.2 and rc1 ran interleaved (base, rc1, base, rc1, base, rc1; load average 1.8 to 2.5) so machine load hit both alike;
prototypes ran two runs each on rc1 (load 2.0 to 7.4).

Reading the numbers: draws, triangles and Godot VRAM repeat exactly. GPU ms repeats to 0.01 ms in fleet and cockpit; the B5
close-up is bimodal (about 0.87 or 1.2 ms on every build, 4.7.2 included), so its deltas are not reliable. **fps is noise**
(spread up to +-330 on identical frames, other agents share the CPU) and is shown only for completeness.

### 4.7.2 against rc1 (no prototype), 3 runs each

| Scene | Res | Build | GPU ms | Draws | Triangles | VRAM MB (Godot) | Card VRAM MB | fps (spread) |
|---|---|---|---|---|---|---|---|---|
| b5_closeup | 1080p | 4.7.2 | 0.87 | 174 | 301 036 | 934 | 3064 | 384 (259) |
| b5_closeup | 1080p | rc1 | 0.87 | 174 | 301 036 | 934 | 3067 | 384 (161) |
| fleet | 1080p | 4.7.2 | 0.93 | 442 | 697 583 | 1722 | 3835 | 148 (255) |
| fleet | 1080p | rc1 | 0.93 | 442 | 697 583 | 1722 | 3835 | 180 (198) |
| cockpit | 1080p | 4.7.2 | 0.81 | 236 | 298 272 | 935 | 3065 | 103 (60) |
| cockpit | 1080p | rc1 | 0.81 | 236 | 298 272 | 935 | 3067 | 104 (262) |
| b5_closeup / fleet / cockpit | 540p | both | 0.49 / 0.47 / 0.34-0.35 | 177 / 441 / 236 | same | 822 / 1606 / 823 | 3034-3037 / 3804 | noise |

Screenshots: mean pixel difference 4.7.2 against rc1 is 0.00 to 0.30 (of 255), the same as between two 4.7.2 runs.

CPU, `bench_quick.sh` (headless, furball and spread, seed 1), one run each, rc1 then 4.7.2 straight after (load 3.0 to 3.7):

| Layout | rc1 | 4.7.2 |
|---|---|---|
| furball | budget held to 500 ships (500: tick median 6.35 ms, p99 9.06 ms) | held to 300; 400 and 500 over (43 and 42 FPS, p99 23 and 28 ms) |
| spread | held to 500 (1.60 / 2.74 ms) | held to 500 (1.43 / 2.19 ms) |

One short run per count is indicative only (agent B's earlier 4.7.2 run, at load 7, held furball to 400). Read it as "rc1 is no
slower"; a real claim needs `scripts/bench.sh` on an idle machine.

### Prototypes on rc1, 1080p (against rc1 plain)

| Prototype | GPU ms fleet / cockpit / b5 | Draws | VRAM (Godot) | Visual change (one line) |
|---|---|---|---|---|
| Plain | 0.93 / 0.81 / 0.87 | 442 / 236 / 174 | 1722 / 935 / 934 | - |
| Contact shadows (setting + `shadow_contact_shadows_allow` on the key star) | **1.10 / 0.98** / 1.16 best run | same | +11 MB | small self-shadows on the Starfury's pods, struts and greebles and on the far capitals (1% of pixels change in fleet and cockpit); nothing visible on Babylon 5's arm |
| Multi-bounce AO alone | 0.94 / 0.81 / (bimodal) | same | 0 | none: pixel-identical; it does not act on our baked material AO |
| SSAO alone | 1.12 / 0.97 / 1.12 best | same | +22 MB | faint darkening in B5's drum and arm recesses (0.4 to 1% of pixels) |
| SSAO + multi-bounce | 1.12 best / 0.98 / 1.13 best | same | +22 MB | against SSAO alone: B5's recesses a touch lighter (0.4 to 1% of pixels); same cost as SSAO alone |
| Texture streaming (all 492 hull textures, default limits) | 0.94 / 0.83 / 0.93 best | same | **fleet -566 MB** (1722 to 1156); b5 -17; cockpit +67 | none in the measured frames (mean diff 0.16 to 0.52) |
| `Trail3D` on every main nozzle (lifetime 1.5 s, ADD) | 0.96 / 0.81 / 0.83 best | +64 / +5 / +5 | +13 MB fleet | parked ships draw no trail; in flight short pale-blue streaks behind the pods, dimmer than our HDR plumes |

Texture streaming in detail:

| Scene | Res | VRAM MB (Godot) plain / streamed | Card VRAM MB plain / streamed |
|---|---|---|---|
| fleet | 1080p | 1722 / 1156 | 3835 / 3070 |
| fleet | 540p | 1606 / 857 | 3804 / 2781 |
| b5_closeup | 1080p / 540p | 934 / 917, 822 / 762 | 3067 / 3066, 3036 / 2781 |
| cockpit | 1080p / 540p | 935 / 1002, 823 / 731 | 3067 / 3069, 3036 / 2781 |

- With streaming the card's total sits at the same value in every scene (3070 MB at 1080p, 2781 at 540p; the desktop and other
  apps hold about 2100 MB of that), so streamed textures settle at a size that does not depend on the scene.
- Import: 492 textures took 54 s as `streamed_texture_2d` and 45 s back as `texture` (rc1, load 3 to 7): about 20% slower.
- Pop-in, B5 close-up, frames 1 to 360 after the cut (`sheet_popin_b5_closeup.png`): frames 5 to 360 match plain (0.01 to 1.3% of
  pixels). Frame 1 on the streamed build is smeared by motion blur and plain's is not, which points to a hitch on the cut, not
  missing mips. One sample only, (H).

Not prototyped: the allocation-free physics queries and `get_velocity_at_position()`. Our GDScript has five per-event query
sites (`gate_shot_director.gd`, `docking_director.gd`, `vortex_hazard.gd`) and five one-line lever-arm sums; the per-tick work
is native. No hot path, so no measurable gain to look for.

Fullscreen shortcut (probe on both builds, `reports/t83/fs_probe.gd`): on rc1, Alt+Enter fires `ui_toggle_fullscreen` and also
`radial_select`, `ui_accept` and `ui_text_submit` (actions match with extra modifiers held), so Alt+Enter in the comms menu
selects an entry and toggles fullscreen at once. The game has no fullscreen setting of its own and `ControlProfile` cannot bind
a modified key, so there is no binding to rebind around. 4.7.2 has neither the action nor the setting.

Screenshots, all in `references/screenshots/T83 Godot 4.8 evaluation/`: one folder per label (`base-4.7.2-b`, `rc1-plain`,
`rc1-contact`, `rc1-mbao`, `rc1-ssao`, `rc1-ssao_mbao`, `rc1-stream`, `rc1-trail`), files `<scene>_<res>_r<run>.png`;
contact sheets `sheet_b5_closeup_1920x1080.png`, `sheet_fleet_1920x1080.png`, `sheet_cockpit_1920x1080.png`,
`sheet_popin_b5_closeup.png`, `sheet_trail_flying.png`; 8x difference images `diff8_<label>_vs_plain_<scene>.png`.

## Migration cost

From the standard suite run on both versions at once (`reports/t83/suite_compare.md`): rc1 adds 14 GUT failures and 17 smoke
failures; the 12 failures common to both are stale assets in that scratch, not 4.8.

| Group | Cause | Fix | Size |
|---|---|---|---|
| 13 smokes | gdext 0.5.5 (`api-4-7`) loads every class's methods at start-up; 4.8 removed three editor-only `GDScriptTextDocument` methods, so it panics and prints `ERROR:` (caught; the game runs) | `features = ["api-4-7", "lazy-function-tables"]` | 1 line, can land on 4.7.2 now |
| 4 smokes | `HullHealth._notification` (`src/combat/hull_health.gd:41`) reads the static `DamageStore.store` in `PREDELETE`; 4.8 shuts GDScript down earlier at quit | guard the static read at exit, grep other `_notification` handlers for the same | small |
| 5 GUT (`test_menu_compact.gd`) | the headless window is 64x64 on 4.8 (0x0 on 4.7.2) and the compact-menu layout follows it | size the root window in the test, or fix `MenuFrame`'s size source; check once in a real window | small |
| 9 GUT (parity) | Jolt 5.6 moves seeded fights by 0.01 to 0.02 m; melee contact points 2959 to 1394 | re-record the fixtures on 4.8 (below), and check ram damage in play | medium |
| 1 GUT (`test_gate_jumps_back_to_back.gd`) | 10 of 11 followers come out of jump 3, deterministic; likely the same drift | look at the gate trigger margins | small to medium |

**Re-recording the Jolt fixtures.** The affected recordings are `flight_parity_fight`, `brain_tolerance`, `pilot_kernels_in_play`,
`bolt_rows`, `core_state`, `driver_step`, `row_commands` and `sim_core` in `tests/fixtures/parity/`; re-record with
`SCS_RECORD_FIXTURES=1` (never on CI). CLAUDE.md requires every native change to stay green against these recordings, and they
were taken from the GDScript reference (`m4-gdscript-reference`); a 4.8 recording records the native path instead, so it stops
being an independent reference. Do it in this order: confirm on 4.7.2 that native matches the recordings (it does today), move
nothing else in the same commit, re-record on 4.8, and say so in the commit. The 1-and-6-thread and threaded-against-`delayed`
checks compare two runs inside one engine, so they do not depend on Jolt's version; none of them failed on rc1.

| Item | Change at the move | Size |
|---|---|---|
| gdext | now: `lazy-function-tables` (keeps the 4.7 API, works on both). No released gdext has `api-4-8` yet (crates.io 0.5.6 stops at `api-4-7`). `api-custom-json` with a JSON dumped from the pinned binary also works but adds two crates, needs CI to dump the JSON and stops loading on 4.7. Move to `api-4-8` when gdext ships it (a 0.x bump: re-run the parity tests) | trivial now, small later |
| GUT | 9.7.1 runs unchanged on rc1 | none |
| Export templates | only `scripts/setup_export_templates.sh` (opt-in, M9 Windows); bump its version and SHA-512 (the 4.8 tpz is 1.34 GB) | trivial |
| `scripts/setup_godot.sh` | `GODOT_VERSION="4.8-stable"` and the new zip's `GODOT_SHA256`; stable lives at `github.com/godotengine/godot/releases`, the rc at `godotengine/godot-builds` | trivial |
| CI | reads the version from `setup_godot.sh`; its Godot cache key follows. The first 4.8 import rewrites every texture `.import` (gitignored); optionally add the three new keys to the procgen `.import` writer | none to trivial |
| `project.godot` | the editor sets `config/features` to `"4.8"` on its first save; add the fullscreen-shortcut line | trivial |
| Docs | `docs/research-notes.md` engine rows (version, URL, size, SHA-256); `docs/third-party.md` rows for Godot, export templates, Jolt ("bundled in Godot 4.8", 5.6) and SDL3 (3.4.16) | trivial |

## Upgrade plan (a future task, gated on the maintainer's OK)

1. On 4.7.2: add `lazy-function-tables` to `native/Cargo.toml`, rebuild, full suite green. Separate commit.
2. On 4.7.2: fix the `HullHealth` exit read (and any like it) and the `test_menu_compact.gd` window sizing so both pass on either
   version. Separate commit.
3. When 4.8-stable is out: install it beside 4.7.2 in a scratch, confirm it matches rc1 (`reports/t83/measure.sh`, the suite).
4. Switch: `setup_godot.sh` version and SHA-256, `config/features`, `enable_toggle_fullscreen_shortcut`, research-notes and
   third-party rows, in one commit.
5. Re-record the 8 parity fixtures on 4.8 with `SCS_RECORD_FIXTURES=1`, in a commit of their own that says why; look at the
   gate-jump wing and at ram damage after the contact-count change.
6. Full suite plus `scripts/bench.sh` on an idle machine; the maintainer's play-test.
7. Later tasks: contact shadows as a setting, texture streaming if VRAM needs it, `Trail3D` contrails with a custom shader;
   `api-4-8` when gdext ships it.

## (H) checks for the maintainer

- Contact shadows: `sheet_fleet_1920x1080.png`, `sheet_cockpit_1920x1080.png` and `diff8_rc1-contact_vs_plain_*.png`. Worth
  0.17 ms? In flight, watch for shimmer on hulls at a distance.
- SSAO (with and without multi-bounce) on B5's arm: `sheet_b5_closeup_1920x1080.png`. Is the faint recess darkening worth it?
- Texture streaming pop-in: `sheet_popin_b5_closeup.png` (frame 1 smear) and a few camera cuts in play with streaming on.
- `Trail3D`: `sheet_trail_flying.png`. Whether contrails suit the look at all, before anyone builds them properly.
- Alt+Enter: keep 4.8's fullscreen toggle (players get one for free) or turn it off.
- Play-test on 4.8-stable before the switch: flight feel after Jolt 5.6, pad behaviour after SDL 3.4.16.

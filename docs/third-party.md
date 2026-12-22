# Third-party software and licences

This project is GPL-3.0 (see `LICENSE`). Everything listed here is GPL-3.0-compatible. When you add a
dependency, add a row here in the same PR and keep its licence file next to the vendored code.

## Vendored in this repository (`addons/`)

| Component | Version | Location | Licence | Upstream |
|---|---|---|---|---|
| GUT (Godot Unit Test) | v9.7.1 | `addons/gut/` (+ `addons/gut/LICENSE.md`; its `*.import` files carry the engine's own importer keys, the code is upstream's) | MIT | https://github.com/bitwes/Gut |
| Compositor Lens Effects (lens flare and god rays) | commit `0ce061271f672f05fbb9aed08a61e019a875c1ad` (2026-07-05; the repo has no tags) | `addons/lens_effects/` (+ `addons/lens_effects/LICENSE`) | MIT (copyright 2025 ARez) | https://github.com/ARez2/compositor-effect-lens-effects |

`scripts/vendor_addons.sh` pins an add-on by tag, or by full commit when the repo has no tags (the lens effects). The `.uid` and `.import` files next to vendored code are written by the engine, not upstream, so run `--import` after re-vendoring. The add-on's files are unedited; `SceneLensFlareEffect` patches a few lines of its shader in memory, so the flare takes the star's colour (Q30) and shows no haze or god rays (Q31). The lens
effects add-on is used as vendored: only its `LensFlareEffect` class and shader are used (not its `plugin.gd`, which is not
enabled, nor `world_environment.gd`, whose job `src/rendering/post_effects.gd` does). `src/rendering/lens_flare_effect.gd` is a
thin subclass of ours that compiles the add-on's shader when the game starts: a headless import has no renderer, so it cannot
resolve the shader's `#include "godot/scene_data_inc.glsl"` and caches an empty shader (see `docs/research-notes.md`).

Vendored addons are upstream code: do not edit them in place. If a patch is unavoidable, put it in
`addons/<name>/PATCHES.md`, keep it minimal, and upstream it.

## Fonts (`assets/fonts/`, M8-T21)

Third-party data, not generated and not GPL: two freeware fonts the maintainer supplied (2026-11-18, D87). The files carry no
licence text and their source page refuses automated fetches, so the terms rest on the maintainer's word; they are committed
unchanged (no table edited: both already map Unicode) and are the only font files in the game (`tests/unit/test_font_guard.gd`).

| Font | File | Made by | Source | Licence | Role |
|---|---|---|---|---|---|
| Babylon5 | `assets/fonts/babylon5.ttf` (the maintainer's `B5______.ttf`; SHA-256 `ef2fc09b554ca7b9e3610601314b90aeb9ae2d130a13ca92367e2e2dbb7a61ef`) | "Fantazia Fonts and Sounds" (its name table) | https://fonts2u.com/babylon5.font | Freeware (the maintainer, 2026-11-18); no licence text in the file | Titles and headlines |
| Babylon5Credits | `assets/fonts/babylon5_credits.ttf` (the maintainer's `Bac_____.ttf`; SHA-256 `004332f046417bb2db9f445a32882198e5b7711fe2c1202a8b9354896b74c2bf`) | Unnamed; made with Fontographer 3.5, 1994 (its name table) | fonts2u.com (the maintainer) | Freeware (the maintainer, 2026-11-18); no licence text in the file | Body text and the whole HUD |

## Reference-derived data

Not GPL (maintainer, 2026-12-02, Q118). The project's code is GPL-3.0, but a table of numbers measured from a third-party
reference model is adapted from that model, so it keeps the model's licence, and so do the hull assets generated from it
(`assets/generated/`, built locally, never committed). For the Thingiverse models that is CC BY-NC-SA 4.0: its ShareAlike term
keeps adapted material under the same licence, and it cannot be relicensed under the GPL. The Agamemnon FBX is CC0 (Q118,
2026-12-04): the Omega's tables measured from it carry no licence of their own, so they are GPL-3.0 like the code. `LICENSE` says so above the GPL text,
and each table names its licence in its top-level `"_licence"` key (written by its measure script; the generators ignore it). The
reference files themselves are gitignored, on the maintainer's machine and never committed. A new measured table gets its row here
in the same commit (`docs/howto-faction-fighter.md`, step 2).

| Table | Reference file | Made by | Source | Licence | What is taken | Changes |
|---|---|---|---|---|---|---|
| `tools/procgen/parts/ea_omega_data/*.json` (11 files; written by `tools/refview/omega_measure.py`; M10-T68, Q103, Q104) | `references/Agamemnon_B5_FBX/` | Chris Kuhn | The maintainer's Dropbox share of `Babylon5FBX.zip` (the FBX and its textures): https://www.dropbox.com/scl/fi/55nn6ugdvb294rddulebn/Babylon5FBX.zip?rlkey=h3bt5rzlbppgcovbrf4hrsn3x&dl=0 | CC0 1.0 Universal (https://creativecommons.org/publicdomain/zero/1.0/) | The Omega's measured shell tables and piece boxes; built into `ea_omega` | Measured and rebuilt procedurally; no mesh, texture or other part of the model is copied |
| The asset `babylon5_station_ref` (built by `tools/procgen/assets/babylon5_station_ref.py`; M10-T126, M10-T139), which ships in the game; its source is in the repository under Git LFS | `assets/source/babylon5_classic/` (`Babylon5FBX.fbx` and `Textures/`, as downloaded) | Chris Kuhn | "Babylon 5 Classic": https://www.facebook.com/100063622114904/posts/2433942860027157/ (needs a login); the maintainer's Dropbox share of `Babylon5FBX.zip`: https://www.dropbox.com/scl/fi/55nn6ugdvb294rddulebn/Babylon5FBX.zip?rlkey=h3bt5rzlbppgcovbrf4hrsn3x&dl=0 | CC0 1.0 Universal (https://creativecommons.org/publicdomain/zero/1.0/), confirmed by the maintainer (2026-12-14); no file in the download states it | The model's mesh and textures themselves: the files are in git as downloaded, and every build converts them | Scaled, cut into sections, its maps packed into atlases, far meshes added |
| The asset `raider_strike_carrier` (built by `tools/procgen/assets/raider_strike_carrier.py`; M10-T148, the carrier the game flies since M10-T122), and its measured table `tools/procgen/parts/raider_carrier_data/shells.json` (written by `tools/refview/raider_carrier_measure.py`; M10-T122); its source is in the repository under Git LFS | `assets/source/raider_strike_carrier/Rader_strike_carrier.stl` (as downloaded) | "Badhaircut55" | Thingiverse thing:4262544: https://www.thingiverse.com/thing:4262544 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/); the built asset keeps it | The model's mesh itself: the file is in git as downloaded, and every build converts it | Scaled to 293.2 m, cleaned (faces without area, repeated and back-to-back faces dropped, dense shells thinned), cut into sections, and edited for the game: the docking bay widened and deepened, the bridge gallery, the landing deck and the 18 docking cradles added, the rail across the bay's back wall removed; far meshes added |
| The asset `brakiri_avioki` (built by `tools/procgen/assets/brakiri_avioki.py`; M10-T31), and its measured table `tools/procgen/parts/brakiri_avioki_data/shells.json` (written by `tools/refview/brakiri_avioki_measure.py`); its source is in the repository under Git LFS | `assets/source/brakiri_avioki/Brakiri_Avioki_cruiser.stl` (as downloaded) | "Badhaircut55" | "Brakiri Avioki v3", Thingiverse thing:4266853: https://www.thingiverse.com/thing:4266853 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/); the built asset keeps it | The model's mesh itself: the file is in git as downloaded, and every build converts it | Scaled to 1 000 m, its port half mirrored from the starboard one, its long facets rounded with more faces, cut into sections; an engine mouth opened in each pod's back end and a lamp set in each heavy barrel's muzzle; three small gun fittings moved a hand's breadth; paint, emblem and far mesh are the project's own |
| The assets `centauri_vorchan` and `centauri_vorchan_ii` (built by `tools/procgen/assets/centauri_vorchan.py`; M10-T26), and their measured table `tools/procgen/parts/centauri_vorchan_data/shells.json` (written by `tools/refview/centauri_vorchan_measure.py`); their source is in the repository under Git LFS | `assets/source/centauri_vorchan/Centauri_Vorchan_Cruiser.stl` (as downloaded; only the file's name is changed) | "Badhaircut55" | "Centauri Vorchan", Thingiverse thing:4285571: https://www.thingiverse.com/thing:4285571 | Creative Commons Attribution-NonCommercial-ShareAlike, as the maintainer gave it (2026-12-19; https://creativecommons.org/licenses/by-nc-sa/4.0/; 4.0 assumed, as for the other Thingiverse references); the built assets keep it | The model's mesh itself: the file is in git as downloaded, and every build converts it | Scaled to 304 m and to 608 m, cleaned and cut into sections; the big curved shells (the wing, the fins, the beak, the humps) are the model's own faces, thinned; the pipes, drums, hubs, vents, plates and gun barrels are drawn again from their measures with fewer faces; hidden shells, bolts and hair-thin wires left out, the engines' louvers and the turrets' rings added; paint, emblem and far meshes are the project's own |
| The asset `ea_nova` (built by `tools/procgen/assets/ea_nova.py`; M10-T167, rebuilt from this model), and its measured table `tools/procgen/parts/ea_nova_data/shells.json` (written by `tools/refview/ea_nova_measure.py`); its source is in the repository under Git LFS | `assets/source/ea_nova/EA_Nova_class_destroyer.stl` (as downloaded; only the file's name is changed) | "Badhaircut55" | "EA Nova class destroyer", Thingiverse thing:4439655: https://www.thingiverse.com/thing:4439655 (the maintainer, 2026-12-22) | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (CC BY-NC-SA, as its Thingiverse page states; https://creativecommons.org/licenses/by-nc-sa/4.0/); the built asset and the measured table keep it | The model's mesh itself: the file is in git as downloaded, and every build converts it | Scaled to 1 455 m and cut into sections; its round parts given more sides, a few loose small parts seated, faces in one plane set apart, two hidden shells left out; a plate with nozzle rings set in each chin retro oval; the 18 gun pairs, the hangar pairs' gun and the swivel carriages drawn new; paint, emblem, name, engine glow and far mesh are the project's own |
| `tools/refview/kits/ea_omega.json` (M10-T68, Q63) | `references/EA Omega head_x1.stl`, `middle_x1`, `outerrotate_x2`, `rear_x1` (assembled by `tools/refview/kit.py` into `EA Omega kit assembled`, gitignored) | The author of Thingiverse thing:4267322 | https://www.thingiverse.com/thing:4267322 | Creative Commons Attribution-NonCommercial-ShareAlike (https://creativecommons.org/licenses/by-nc-sa/4.0/; 4.0 assumed, as for the other Thingiverse references) | The kit's assembly: each part's axes, pivot, placement and plug sizes in millimetres, measured off the parts; the assembled kit is a secondary comparison reference in the fidelity tests | No mesh is committed; the kit is assembled locally for comparison only |
| `tools/procgen/parts/sky_serpent_data.json` (written by `tools/refview/sky_serpent_measure.py`; M10-T93) | `references/Drazi_Sky_serpant_fighter_19m.stl` | The author of Thingiverse thing:4238788 | https://www.thingiverse.com/thing:4238788 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Sky Serpent's measured section tables and fitting boxes; built into `drazi_sky_serpent` | Measured and rebuilt procedurally; no mesh, texture or other part of the model is copied |
| `tools/procgen/parts/minbari_flyer_data.json` (written by `tools/refview/minbari_flyer_measure.py`; M10-T97, Q115) | `references/Minbari_Flyer_diplomat_transport_40m.stl` | The author of Thingiverse thing:4238760 | https://www.thingiverse.com/thing:4238760 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Flyer's measured section tables and fitting boxes; built into `minbari_flyer` | Measured and rebuilt procedurally; no mesh, texture or other part of the model is copied |
| `tools/procgen/parts/centauri_shuttle_data.json` (written by `tools/refview/centauri_shuttle_measure.py`; M10-T97, Q115) | `references/Centauri_Shuttle.stl` | The author of Thingiverse thing:4262685 | https://www.thingiverse.com/thing:4262685 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The shuttle's measured hull sections, loft stations, nozzle profiles, counts and fitting boxes; built into `centauri_shuttle` | Measured and rebuilt procedurally; no mesh, texture or other part of the model is copied |
| `tools/procgen/parts/ea_shuttle_data.json` (written by `tools/refview/ea_shuttle_measure.py`; M10-T97, Q115) | `references/EA Shuttle.stl` | The author of Thingiverse thing:4232565 | https://www.thingiverse.com/thing:4232565 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The crew shuttle's 162 measured shells, each a stack of sections (the corners of its outlines at the planes where its shape changes); built into `ea_shuttle` | Measured and rebuilt procedurally: open shells closed, port and starboard made one mirrored half, shells under 0.3 m left out; no triangle, texture or other part of the model is copied |
| `tools/procgen/parts/ea_atmo_shuttle_data.json` (written by `tools/refview/ea_atmo_shuttle_measure.py`; M10-T97, Q115) | `references/EA_Atmospheric_Shuttle.stl` | The author of Thingiverse thing:4387168 | https://www.thingiverse.com/thing:4387168 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Kestrel's 22 measured shells, each a stack of sections (the corners of its outlines at the planes where its shape changes); built into `ea_atmo_shuttle` | Measured and rebuilt procedurally: the canopy's open foot closed, the body, canopy, fin, tailplane and centre nacelle made one mirrored half, the intakes, wings and outer nacelles mirrored pairs, the vanes and their struts centred on their engines and mirrored (the centre engine's set measured and copied), the nozzles' knife-edge rims and shells under 0.3 m left out; no triangle, texture or other part of the model is copied |
| `tools/procgen/parts/ea_panama_data.json` (written by `tools/refview/ea_panama_measure.py`; M10-T97, Q130) | `references/EA Panama class.STL` | The author of Thingiverse thing:4393829 | https://www.thingiverse.com/thing:4393829 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Panama's 96 measured shells, each a stack of sections (the corners of its outlines at the planes where its shape changes); built into `ea_panama` | Measured and rebuilt procedurally: open shells closed, bare planes given 0.1 m of thickness (the crossed vanes through a brace 0.06 m), shells under 0.3 m left out; no triangle, texture or other part of the model is copied |
| `tools/procgen/parts/saturn_lead_data.json` (written by `tools/refview/saturn_measure.py`; M10-T97, Q129) | `references/EA_Saturn_4_transport.stl` | The author of Thingiverse thing:4312194 | https://www.thingiverse.com/thing:4312194 | Creative Commons Attribution (CC BY, as its Thingiverse page states) | The Saturn's shared lead ship (82 shells) and engine (10 shells), each a stack of sections (the corners of its outlines at the planes where its shape changes); built into every `saturn_*` hull | Measured and rebuilt procedurally: each measured about its own mirror plane and made mirrored halves and pairs, bare planes given 0.12 m of thickness, the cargo's dome brackets and shells under 0.3 m left out; no triangle, texture or other part of the model is copied |
| `tools/procgen/parts/skylark_data.json` (written by `tools/refview/skylark_measure.py`; M10-T97) | `references/EA_Skylark_transport.stl` | The author of Thingiverse thing:4269275 | https://www.thingiverse.com/thing:4269275 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Skylark's 174 measured shells, each a stack of sections (the corners of its outlines at the planes where its shape changes); built into `skylark_transport` | Measured and rebuilt procedurally: open shells closed, centre shells made one mirrored half and port twins mirrored from starboard, the reference's doubled copies made one shell, the nacelles split into their parts, a flat disc and shells under 0.3 m left out; no triangle, texture or other part of the model is copied |
| `tools/procgen/parts/centauri_brezebel_data.json` (written by `tools/refview/centauri_brezebel_measure.py`; M10-T97) | `references/Centauri_Brezebel_Transport.stl` | The author of Thingiverse thing:4264727 | https://www.thingiverse.com/thing:4264727 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Brezebel's 298 measured fitting shells, each a stack of slabs (section corners); built into `centauri_brezebel` | Measured and rebuilt procedurally; no mesh is copied. The 24 shells under 0.3 m and the lens hull (built from the generator's own ellipse law) are left out; the reference's lopsided pairs are moved to their mean and the build is mirrored; each shell is thinned or redrawn in fewer slabs to fit the small-craft budget; faces buried in the hull or a bigger part are kept for the cuts but not drawn |
| `tools/procgen/parts/brakiri_bokmai_data.json` (written by `tools/refview/brakiri_bokmai_measure.py`; M10-T97, Q130) | `references/Brakiri_Bokmai_transport_80m.STL` | The author of Thingiverse thing:4289918 | https://www.thingiverse.com/thing:4289918 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Bokmai's 15 frame parts as 681 measured rings (cuts read round at even angles) and 18 measured shells, each a stack of slabs (the insets, fin panels, spindle and cargo pod fittings); built into `brakiri_bokmai` and its pod | Measured and rebuilt procedurally; no mesh is copied. Starboard parts only (the build mirrors them); centre-line rings rebuilt from their starboard half; thinned to the cruiser budget; the pods' rails and couplers, which run across all three pods, are cut to each pod |
| `tools/procgen/parts/narn_transport_data.json` (written by `tools/refview/narn_transport_measure.py`; M10-T97) | `references/Narn_Transport.stl` | The author of Thingiverse thing:4238805 | https://www.thingiverse.com/thing:4238805 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) | The Narn transport's 12 measured shells (six centre shells, the starboard one of each pair), each a stack of sections (the corners of its outlines at the planes where its shape changes); built into `narn_transport` | Measured and rebuilt procedurally: centre shells moved onto the centre plane and made one mirrored half, pairs moved to their mean and mirrored from starboard, shells under 0.3 m left out; no triangle, texture or other part of the model is copied |

## Reference models

Ships built procedurally to match a third-party reference model (gitignored under `references/`, never committed): each build
is compared with its model (`tools/refview`), and no mesh, texture or other part of a model is copied. A ship whose numbers
were measured into a committed table is credited under "Reference-derived data" instead.

| Ship | Reference file | Made by | Source | Licence |
|---|---|---|---|---|
| `starfury_aurora` | `references/EA_STARFURY_fighter.stl` | The author of Thingiverse thing:12730 | https://www.thingiverse.com/thing:12730 | Creative Commons Attribution-ShareAlike (CC BY-SA, as its Thingiverse page states) |
| `ea_thunderbolt` | `references/EA_Thunderbolt_fighter.stl` | The author of Thingiverse thing:3727755 | https://www.thingiverse.com/thing:3727755 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `narn_frazi` | `references/Narn_Fighter 16.8m.stl` | The author of Thingiverse thing:4238801 | https://www.thingiverse.com/thing:4238801 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `minbari_nial` | `references/Minbari_Nial_22m.stl` | The author of Thingiverse thing:4354480 | https://www.thingiverse.com/thing:4354480 | Creative Commons Attribution (CC BY, as its Thingiverse page states) |
| `raider_fighter` | `references/Raider_Fighter_16m.stl` | The author of Thingiverse thing:4134929 | https://www.thingiverse.com/thing:4134929 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `ea_hyperion` | `references/EA Hyperion Class Heavy Cruiser.stl` | The author of Thingiverse thing:917326 | https://www.thingiverse.com/thing:917326 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `ea_nova` (M10-T23 and T67 blended both models; since M10-T167 it is built from the second alone, its row above) | `references/EA_Nova_Dreadnought_(with_guns).stl`, `references/EA Nova class destroyer.STL` | With guns: the author of Thingiverse thing:6820713; without: "Badhaircut55", thing:4439655 | https://www.thingiverse.com/thing:6820713, https://www.thingiverse.com/thing:4439655 | thing:4439655: Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/); thing:6820713: Creative Commons Attribution-NonCommercial (CC BY-NC, as its Thingiverse page states) |
| `ea_asimov` | `references/EA Asimov liner 600m.stl` | The author of Thingiverse thing:4295670 | https://www.thingiverse.com/thing:4295670 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `jumpgate` | `references/EA_Jump_Gate.stl` | The author of Thingiverse thing:6499749 | https://www.thingiverse.com/thing:6499749 | Creative Commons Attribution-ShareAlike (CC BY-SA, as its Thingiverse page states) |
| `cargo_pod_craft` | `references/EA_cargo_pod.stl` | The author of Thingiverse thing:4269354 | https://www.thingiverse.com/thing:4269354 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `saturn_3_freighter` | `references/EA_Saturn_3_Freighter.stl` | The author of Thingiverse thing:4312048 | https://www.thingiverse.com/thing:4312048 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `saturn_8_transport` | `references/EA_Saturn_8_transport.stl` | The author of Thingiverse thing:4312226 | https://www.thingiverse.com/thing:4312226 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| `saturn_8_tanker`, `saturn_4_tanker` | `references/EA_Saturn_Fuel_tanker.stl` | The author of Thingiverse thing:4312414 | https://www.thingiverse.com/thing:4312414 | Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/) |

## Removed (history)

| Component | Removed | Why |
|---|---|---|
| GDGS (Godot Gaussian Splatting plugin, MIT, by ReconWorldLab), the project's fork `addons/gdgs_scs/` (from v3.3.0) | 2026-11-04, M4-T31 | Q29: every hull is a textured polygon mesh now. The GitHub fork `jrssae/godot-gaussian-splatting` was archived on 2026-11-04 (Q30) and the maintainer deletes it; its fork-sync script went with it |
| Pillow | 2026-11-04, M4-T31 (unused since M4-T30c) | `tools/procgen/core/image.py` writes every PNG; CI stopped installing it until M10-T139. It now reads the reference Babylon 5's textures, and M5's `tools/refview` uses it (below) |

## Used but not vendored

| Component | Version | Licence | Role |
|---|---|---|---|
| Godot Engine | 4.8-stable | MIT | Engine (installed locally by `scripts/setup_godot.sh`, never committed) |
| Godot export templates (Linux x86_64 release and debug; on Windows the x86_64 release and debug `.exe` and their `_console.exe` wrappers, M9-T02, also kept on Linux by `--windows` for the zip built there, M9.6-T13; on macOS `macos.zip`) | 4.8-stable | MIT | Release builds: an export is the template plus the project's pack (installed locally by `scripts/setup_export_templates.sh`, one `.tpz` and one SHA-512 for every OS, never committed) |
| Godot editor for Windows (`Godot_v4.8-stable_win64.exe`, its console wrapper) | 4.8-stable | MIT | Engine on Windows (installed locally by `scripts/setup_godot.sh`, SHA-256 checked, never committed or shipped) |
| Godot editor for macOS (`Godot_v4.8-stable_macos.arm64.zip`, Apple Silicon; 4.8 ships no universal editor) | 4.8-stable | MIT | Engine on macOS (installed locally by `scripts/setup_godot.sh`, SHA-256 checked, never committed or shipped) |
| cargo-xwin (M9.6-T13) | 0.24.2 (`scripts/xwin_env.sh`; with it xwin 0.10.0, Apache-2.0 OR MIT) | MIT | Build tool, Linux only: cross-builds `scs_native.dll` for `x86_64-pc-windows-msvc` (`scripts/build_native.sh --target windows`), linking with Rust's own `rust-lld` as `lld-link` (cargo-xwin lists Clang as a prerequisite, needed only to compile C, which nothing in `native/` does; `setup_xwin.sh` warns when it is missing); `cargo install`ed by `scripts/setup_xwin.sh` into `.tools/cargo-xwin/`, never committed or shipped. https://github.com/rust-cross/cargo-xwin, https://github.com/Jake-Shadle/xwin |
| Microsoft C runtime (CRT) and Windows SDK, as xwin repacks them (M9.6-T13) | CRT 14.44.17.14 (Visual Studio 17), SDK 10.0.26100 (`scripts/xwin_env.sh`) | Microsoft's Visual Studio license terms, https://go.microsoft.com/fwlink/?LinkId=2086102 | Build only, Linux: the headers and import and static libraries the cross-build links against; downloaded from Microsoft by `scripts/setup_xwin.sh`, which runs only with `--accept-license` and records the acceptance in `.tools/xwin/LICENSE-ACCEPTED`; about 650 MB under `.tools/xwin/`, never committed or redistributed. The static C runtime ends up in the DLL as with CI's MSVC build (row below) |
| appimagetool (M9-T18) | 1.9.1 (`appimagetool-x86_64.AppImage`, SHA-256 `ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0`) | MIT | Build tool: packs the Linux AppImage (`scripts/build_appimage.sh`); downloaded and checked by `scripts/setup_appimagetool.sh` into `.tools/appimage/`, never committed or shipped. https://github.com/AppImage/appimagetool |
| AppImage type-2 runtime (M9-T18) | 20251108 (`runtime-x86_64`, SHA-256 `2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d`) | MIT (with the static squashfuse and libfuse3 it links under their own licences: LGPL-2.1 and BSD-2-Clause) | The few hundred KB at the head of the AppImage that mounts it through FUSE with no `libfuse2` needed (D9.8); a downloaded file, embedded into each AppImage by `appimagetool --runtime-file`. https://github.com/AppImage/type2-runtime |
| Jolt Physics | 5.6.0, bundled in Godot 4.8 | MIT | 3D physics backend |
| SDL3 | bundled in Godot 4.8 | Zlib | Gamepad input backend |
| Python | 3.11+ | PSF-2.0 | Asset generators in `tools/` |
| NumPy | 2.x | BSD-3-Clause | Asset generators |
| Pillow | 10+ | MIT-CMU | Asset build: reads the reference Babylon 5's textures (`babylon5_station_ref`, skipped without it). Development: `tools/refview` (renders the untracked reference models into the gitignored `reports/refs/`). Every PNG is written by `tools/procgen/core/image.py`; Pillow is not shipped |
| Git LFS | 3.x | MIT | Holds the source model in `assets/source/babylon5_classic/` (`git lfs install` once per machine); https://git-lfs.com |

## Built from source, not vendored (`native/`, M4-T05)

Cargo downloads these crates from crates.io at the exact versions in `native/Cargo.lock` and builds them into
`bin/libscs_native.so`, or `bin/scs_native.dll` on Windows (`scripts/build_native.sh`; never committed). "Linked" crates end up in the library; "build" crates only
run while it compiles (procedural macros, code generation, build scripts).

| Component | Version | Licence | Role |
|---|---|---|---|
| godot-rust gdext: `godot`, `godot-core`, `godot-ffi`, `godot-cell` | 0.5.5 | MPL-2.0 | Linked: the Rust bindings to Godot's GDExtension API |
| godot-rust gdext: `godot-macros`, `godot-codegen`, `godot-bindings` | 0.5.5 | MPL-2.0 | Build: the class macros and the generated API |
| `gdextension-api` (godot-rust) | 0.5.1 | MPL-2.0 | Build: Godot's prebuilt API description for gdext (unused with `api-custom`, still in the lock) |
| regex, regex-automata, regex-syntax (gdext `api-custom`) | 1.13.2, 0.4.19, 0.8.12 | MIT OR Apache-2.0 | Build: reads the engine's own API dump |
| aho-corasick, memchr (through regex) | 1.1.5, 2.8.3 | Unlicense OR MIT | Build: string search for regex |
| which (gdext `api-custom`) | 8.0.6 | MIT | Build: finds the Godot binary that `GODOT4_BIN` names (`native/.cargo/config.toml`) |
| glam | 0.32.1 | MIT OR Apache-2.0 | Linked: vector maths inside gdext |
| libc | 0.2.191 | MIT OR Apache-2.0 | Linked: C types for the FFI |
| Rust toolchain and standard library | 1.99.1 (`native/rust-toolchain.toml`) | MIT OR Apache-2.0 | Compiler (the user's own rustup); std is linked into the library |
| Microsoft Visual C++ build tools (Windows; on Linux the CRT and SDK above, through cargo-xwin) | the runner's or the developer's own install | Microsoft's terms for the build tools | Build: compiler and linker for the Windows DLL (`x86_64-pc-windows-msvc`); the C runtime is linked statically (`+crt-static`, `native/.cargo/config.toml`), so players need no redistributable |
| proc-macro2, quote | 1.0.107, 1.0.47 | MIT OR Apache-2.0 | Build: procedural macro support |
| unicode-ident | 1.0.27 | (MIT OR Apache-2.0) AND Unicode-3.0 | Build: identifier tables for proc-macro2 |
| venial | 0.6.1 | MIT | Build: parses Rust items for gdext's macros |
| heck | 0.5.0 | MIT OR Apache-2.0 | Build: name case conversion in the code generator |
| nanoserde, nanoserde-derive | 0.2.1 | MIT OR Apache-2.0; MIT | Build: reads the API description |
| rayon, rayon-core (M4-T18) | 1.12.0, 1.13.0 | MIT OR Apache-2.0 | Linked: the worker threads that run the native core's per-ship passes |
| crossbeam-deque, crossbeam-epoch, crossbeam-utils (M4-T18, through rayon-core) | 0.8.8, 0.9.21, 0.8.23 | MIT OR Apache-2.0 | Linked: rayon's work-stealing queues |
| either (M4-T18, through rayon) | 1.19.0 | MIT OR Apache-2.0 | Linked: a two-way enum rayon's iterators use |
| libm (M9-T04) | 0.2.16 | MIT | Linked: the native kernels' transcendental maths, the same bits on every platform |

MPL-2.0 combines with GPL-3.0 as a "Secondary License" (MPL-2.0 section 3.3) unless a file carries the "Incompatible With
Secondary Licenses" notice. None of the 325 files in the eight MPL-2.0 crates above carries it (checked with grep on 2026-11-03).
Re-check this table against `cargo metadata` whenever `Cargo.lock` changes.

## Candidates evaluated and not adopted (yet)

| Component | Licence | Why not now |
|---|---|---|
| gdUnit4 | MIT | Fine framework; GUT chosen for its simpler headless CLI |
| Piper TTS (`OHF-Voice/piper1-gpl`; the original `rhasspy/piper` was MIT and is archived) | GPL-3.0 (voice models: per-voice `MODEL_CARD` licence) | Candidate for voiced dialog (roadmap M15), run offline on the user's machine; adopt only voices whose licence permits it |
| Kokoro TTS | Apache-2.0 (code and weights) | Alternative TTS candidate for M15 |
| espeak-ng | GPL-3.0 | Phonemizer used by Piper/Kokoro; also usable alone for synthetic radio voices |

## Content

No official Babylon 5 assets, or data derived from them, are used. Franchise names are used openly (fan
project); the ship is an original parametric model based on the Starfury silhouette. See `DISCLAIMER.md`.

Sound effects: seven sounds are generated with [ElevenLabs](https://elevenlabs.io) Sound Effects (model
`eleven_text_to_sound_v3`, prompt influence 0.5) from prompts describing each sound's use in the show (the maintainer picked the takes), and are the only content not
generated by code in `tools/procgen`: `hit_hull`, `warning_beep`, `target_blip`, `grid_light_pulse` and `mine_detonate`
(`sfx_combat`), and `radio_open` and `radio_close` (`sfx_ui`). The converted source files, each with its prompt and
generation id, are in `tools/procgen/sources/elevenlabs_sfx/`; the build only sets their loudness.

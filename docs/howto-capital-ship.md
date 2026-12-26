# How to build a capital ship

The recipe for building or rebuilding a capital ship (Q117). Read it before any geometry, then read the example files it
names. Every rule says why, most often with what it cost on the Omega (9 patch rounds, 5 skin passes). **Update this file in the same commit as any change to the capital
pipeline.**

**Scope (Q123): every big hull.** Warships, stations (Babylon 5 and others) and big civilian liners such as the Asimov.
Skip a step that does not apply (guns on an unarmed liner, fighter wings, free flight for a station) and say so in one line
in the Done notes.

Steps shared with a fighter are only in `docs/howto-faction-fighter.md` (the fighter recipe): read its sections 1, 2 and 4 once.

Worked examples: `ea_omega` (spec-first, measured off a licensed mesh, the edge-band shader; as-built in
`docs/assets-capital.md`, "`ea_omega`") and `capital_test_cruiser` (one of every framework part). The capital framework, the
class budgets and the far meshes are in `docs/assets-capital.md` ("Capital framework", "Class budgets", "Far meshes").

The fidelity harness is hull-agnostic (M10-T99 stage 2): `tools/refview/hull_measure.py`, `hull_score.py`,
`hull_controls.py`, `hull_gates.py` and `bench_gate.py`, each named in the step that uses it. A hull keeps only its own
paths, tables and exemptions in a thin script (the Omega's `tools/refview/omega_score.py` and `omega_measure.py`).
`tools/procgen/tests/test_howto_capital_ship.py` checks that every repo path named here exists.

## Checklist

1. Setup interview with the maintainer; answers become the hull's decision row (section 1).
2. Lock the source of truth, its licence and credit; rebuild if the reference changed (section 2).
3. One look sheet, approved by the maintainer, before any geometry (section 3).
4. Measure the whole reference once into a spec: tables, component list, budgets and bars per region (section 4).
5. Build one region at a time and self-score each before the next (section 5).
6. Skin by the surface rules, then the **sheen check**, required before any sheet goes out (section 6).
7. Harness green, every negative control failing (section 7).
8. Every gate, every round, from round 1 (section 8), the turrets-on-seats test among them: every turret on a seat of the
   model's own guns, none on a marking or doubled; every moving part keeps all its geometry; and guns that turn have their
   arc, their model and their clearances (section 5, "Guns that turn").
9. Builder stops before committing; independent review; one sheet to the maintainer (section 9).
10. Final flicker pass and open skin check on every LOD, fixed to 0 (section 10).
11. Add the ship to free flight and fly it there (section 11).
12. Every part's sound chosen, recorded and approved by A/B listening (section 12).
13. Commit from a `--staged` copy, catalogue page regenerated, CI green; then refresh the play copy: copy the reviewed build
    into the main checkout, import, native library if stale, the showcase checked in the real renderer, and only then clean
    the scratch copy (section 13).
14. Complete only with the maintainer's OK (section 14).

## 1. Setup interview

Before any code, put these points to the maintainer in one round, each with your reading and a recommended answer. Record
the answers as the hull's decision row in the milestone's decisions table. Why: building on a guess reversed the Sky
Serpent (Q112), and the Omega's fighter count came up mid-build.

1. **Size:** the length you build at, its source, and any disagreement (the reference file, published figures).
2. **Nose orientation:** which end is the bow and how it maps to the reference's axes. The 90 % rule cannot see a hull
   turned end for end (fighter recipe, section 4).
3. **Light sources:** what glows and where (windows, lamps, bays); engines:
   `docs/assets-capital/engine-light.md`.
4. **Thrust behaviour:** where the mains, retros and manoeuvring thrusters sit; how it turns and stops.
5. **Weapons:** the loadout and where each weapon sits, on guns visible on the reference only. No extra mounts; one barrel
   may fire several kinds. A count that does not match goes to the maintainer, never silently changed. **Turrets go only
   where the model has them:** the model's own seats, measured from the reference, are the only source. Never add a turret
   the reference does not show, never put one on a marking, a name board or a plate, never draw two on one seat. When you
   do not know where a turret goes, stop and ask the maintainer with a sheet that marks the candidate seats on the
   reference; never guess. Why: the maintainer's rules from T68 (2026-11-27 and 2026-12-03). A hull whose guns locked ahead
   are to bear in an AI's hands though its turrets outweigh them asks for it with `"fights_bow_on": true` in its loadout.
6. **Fighter complement and docking bay:** how many craft, which bays launch and recover them, and whether the bay takes
   docking (`data/capitals/ship_docks.json`).
7. **Rough balance:** which fights in `docs/assets-capital.md` ("Balance fights (D14)") it joins, and the bar for each.
8. **Class:** the budget row it builds to (`docs/assets-capital.md`, "Class budgets"). Why: the triangle and memory limits
   shape every later choice.
9. **References and paint:** the stills of this ship you have and what you read from them. If they are thin, ask for more
   now. The look sheet (section 3) settles the paint.
10. **Source of truth:** which reference the hull is scored against (section 2): a licensed mesh when its licence allows,
    with the STL as the second reference.
11. **Kind:** warship, station or civilian liner, so the steps that do not apply are named up front.
12. **Slicing:** is this hull enormous enough to slice (section 5, "Slicing an enormous hull")? Where are the cut planes?

## 2. Reference lock and licence

- **One source of truth, named before any geometry:** the licensed mesh model when its licence allows, the STL as the second
  reference (Q123), confirmed in the setup interview and recorded in the decision row (Q103 for the Omega). Why: T68 built on
  the STL, then the maintainer made the Agamemnon the truth, and 9 rounds of patches fought the old shape.
- **When the reference changes, rebuild; do not patch.** Throw away the geometry, keep the tooling, cameras, markings and
  mounts. Why: round 9 still left 30 to 45 % of most regions missing; the spec-first rebuild that followed
  passes all 13 regions.
- **Sampled section tables are the default** when the reference's license allows it (Q117, widening Q104); a model whose
  license allows redistribution is drawn as is (`docs/research/stl-as-the-model.md`). A measure script
  reads the mesh offline and writes numeric tables that the generator lofts; the mesh in `references/` is never
  committed. Why: hand-built shapes never reached the reference's detail.
- **Licence first.** The tables and the hull built from them keep the reference's licence (Q118): the measure script writes
  a top-level `"_licence"` key into every table, and the table gets its row in `docs/third-party.md` ("Reference-derived
  data") in the same commit, and the model's link leaves README's "Reference Sources" list (maintainer, 2026-12-04). Fighter
  recipe, section 2 step 2, has the details.
- **Confirm the maker, the source link and the license variant with the maintainer.** Why: the Agamemnon's author and the
  Omega kit's Thingiverse thing (4225115, really 4267322) were first credited wrong (Q118); an open item stays marked open in
  `docs/third-party.md`.
- **The fidelity checks need `references/`.** A `--staged` scratch copy has none, so run them in the main tree too.

## 3. Look sheet before the build

One sheet goes to the maintainer before the build and is approved once. Why: without one, the Omega's skin took 5 passes.

- **What it holds:** the lit grey value (hex), metallic and roughness, the pattern's scale (plate sizes, value steps between
  them), the edge band (width, shade), every marking (where, painted on the hull or on a raised plate, its colour), and the
  lights. Each is measured from the reference's textures and the show stills; say which.
- **Mock-ups at three ranges:** close-ups at about 50 m, 300 m and 1.5 km beside a show still. Why: the Omega's blur showed
  at 50 m and its tile repeat at 300 m, neither visible on a wide shot.
- **Show over spec:** where the show and the reference differ (the Omega's diagonal strips, the raised boards behind its
  letter and emblem, Q109), list each and ask.
- **Tone is judged by eye with the maintainer, at a matched angle and with the sun fitted to the still,** never behind the
  camera. Compare the spread of brightness, not one patch: a wrong dark end is the light, a missing bright end the
  highlight, both shifted the paint. Every hull has some highlight.
- **The untextured reference beats heavy relief.** Keep the normal-map bump subtle. Why: the maintainer called the
  Omega's bump "far too intense".
- **Approved paint stays approved.** Do not change a confirmed colour on your own; raise it after a GPU check.
- Offer options as side-by-side A/B/C sheets rather than one proposal. Why: it settled colours fastest in M5.

## 4. Measured spec

Measure the whole reference once, into one spec, before building. Why: on T68 each round got the reviewer's notes on a few
regions, and the reviewer found the next set next time.

The spec holds, per region (bow, command section, spine, drum, engines and so on):
- **Section tables** at fixed stations, sampled from the mesh (`hull_measure.slice_segments`, `crossings_h`, `crossings_r`;
  the Omega's `tools/refview/omega_measure.py` writes `tools/procgen/parts/ea_omega_data/*.json`), each written with its
  licence first (`hull_measure.write_table`). Large assets also need per-part section planes at IoU >= 0.90
  (`docs/agent-workflow.md`, "STL fidelity").
- **A component list:** every piece of about 2 m or more, with size, position and count, each marked modelled or painted
  (`hull_measure.component_list`, `region_by_z`). Every item gets built or waived with a reason. Why: whole-ship IoU cannot see
  a 5 m pod on a 1.7 km hull.
- **A triangle budget** against the reference's own spend in that region (`hull_measure.region_spend`). Why: shaping every Omega
  piece cost about 70 k triangles over the build's own, which no budget holds.
- **Self-score bars and cameras** for the region, in the spec's `harness.regions` (as `hull_score.score_regions`
  reads; the Omega's spec is the example).
- **Weapon seats:** every gun the reference shows (turret house, barrel, launcher cell), with its pivot, its up and the way
  it points at rest, measured off the mesh. The generator exports them as `seats` (the `cp.SEAT` hardpoint kind in
  `tools/procgen/parts/capital.py`; the Omega's `ea_omega_guns.seats` groups the measured gun houses). A gun whose place
  the reference leaves unclear goes to the maintainer on a candidate-seat sheet (section 1, item 5).
  A turret's barrel shape must reach back over its pivot, or it never fires (`test_guns_spare_friends`).
- **Mirror symmetry:** where the reference is symmetric, check port against starboard. The Omega's
  port hub truss sat 0.8 m too deep.

## 5. Build order and budgets

**Files of one capital** (copy from the Omega unless noted):

| What | Path |
|---|---|
| Generator, on the framework | `tools/procgen/assets/<id>.py` on `tools/procgen/core/capital.py` (`CapitalSpec`, `build`) |
| Regions, one file each | `tools/procgen/parts/<id>_<region>.py` (the Omega's `ea_omega_bow.py`, `ea_omega_spine.py`, ...) |
| Framework parts | `tools/procgen/parts/capital.py` and the other `capital_*.py` parts (`capital_test_cruiser` uses each) |
| Measured tables, their script | `tools/procgen/parts/<id>_data/*.json`, written by a script in `tools/refview/` |
| Paint and skin | `tools/procgen/styles/<id>.py`, on the shared `tools/procgen/styles/patch_skin.py` |
| Spec, catalogue, loadout | `assets/ships/<id>.tres`; `data/ships/catalogue.json`; `data/capitals/loadouts.json`, `capitals.json` |
| Showcase | `scripts/showcase_layout.py` |
| Tests | `tools/procgen/tests/test_<id>.py`; `tests/integration/test_<id>.gd`; the `test_capital_*.gd` files it joins |
| Docs | a section in `docs/assets-capital.md`; the milestone's Done notes and task row |

**Rules:**
- **One region at a time, self-scored before the next.** Why: a build scored only at review waits a full build, render and
  review cycle for every check.
- **Stay in the class budget** (`tools/procgen/core/budgets.py`, `CLASS_BUDGETS`): a capital may draw **100 000** triangles. LOD0 counts the drawn mesh only; break-up
  chunks are excluded. **Ask the maintainer for more** when the hull needs it and say why: organic hulls (the Vorlons', the
  Shadows') are likely, since their skins are curved everywhere. Why: the GPU test behind the budgets drew twice their
  triangles in under 3 ms (`docs/assets-capital.md`, "Class budgets"); texture memory binds first. Over budget, paint the finest detail first and keep big structure as geometry.
- **Spend triangles where curvature shows.** Dishes, domes, drums, cylinders, rims and round silhouette edges get enough
  sides to read round at the closest view the hull is seen from (a 40-sided dish, smooth-shaded, not a 12-sided measured
  one); flat panels, boxes and plates stay lean. A reduction pass takes triangles from flat and hidden faces first, never
  from a curve the eye reads. Why: the section scores measure outline, not smoothness: the Saturns' 12-sided dish passed
  every score and looked worse than the old round one (M10-T97, 2026-12-04).
- **Shape only what a box cannot pass for.** A piece is shaped when its solid box fails the fill check (section 7); a piece
  whose box passes stays a box, or is trimmed to its panels, and is judged by eye (Q105). Why: shaping everything did not fit
  the budget.
- **Small fittings** where only a sliver of hull grey would show take the darker detail colour.
- **Nozzles, cups and recesses** are painted dark inside. Why: an Omega thruster cup painted hull grey read as a solid oval.
- **Gun muzzles get a modelled bore**, the hardpoint at its mouth (fighter recipe, section 2 step 3).
- **Sections by position stop at a rotor.** A region's measured fittings are filed by where they stand
  (`ea_omega.section_at`); one standing on a rotor's face goes to the rotor and is built with it (the Omega's collars'
  `drum_modules`). Why: the Omega's drum lattice was filed in the fixed magazine and stood still while the drum turned.
- **A turret is the model's own gun.** Its mount stands on the measured seat (the house's middle), and the gun drawn there is
  the measured one: no library turret or second house on top of it, no turret where the reference shows none. Why: T68's
  twelve gun houses were each drawn twice, a generated house 4.6 m low with an invented 23 m barrel inside the measured one,
  and the aft ring faced the wrong way.
- **Keep the collision coarse.** Count the shapes and say the number. Why: 383 collision shapes an Omega made the ram check
  cost 10.6 ms a tick with 100 Omegas, until it moved to native code.
- **The far mesh comes from the finished piece** (`tools/procgen/core/far_mesh.py`); check its triangles and swap distance;
  test it with `assert_far_mesh_holds` (Q145), no fixed floor.
- **Slice an enormous hull** (below).
- **The hull's Python test module builds the hull once** (a cached build or `setUpClass`), runs in about 5 minutes or less,
  and has its CI time (not a local one) in `scripts/python_shards.py`. Why: `test_ea_omega` built the hull per test, 19
  minutes on CI; it is now three files sharing `tools/procgen/tests/omega_fixture.py`.
- **Give the asset its CI seconds and peak memory** (`SECONDS` in `scripts/asset_parts.py`, `PEAK_MB`) from its first CI build's
  log. Why: they balance CI's parts; until then it counts as 300 s.

### Slicing an enormous hull

Godot picks one level of detail per mesh instance from its distance to that instance's bounds, so on one 8 km mesh a fighter
50 m from a bay draws the whole station at full detail, and the mesh is almost never culled. Slicing cuts the piece across
its length into sections, each its own mesh, origin and LOD chain, so the far sections draw at low detail and the ones out of
view are culled (M7-T19, Babylon 5's station sections; D72). The maintainer's rule (2026-12-03): stations and other enormous
models get sliced.

- **When:** required for every station and for any hull over about 1 km long, or whose far end lies past the near range
  (about 1.5 km, where Babylon 5's near props fade) while the camera is at the other end. Optional for a big capital: decide
  in the setup interview, record it in the spec. The Omega (1.7 km) is the capital example: four sections, the drum whole
  (`HULL_SLICES`, `HULL_SLICE_Z` in `tools/procgen/assets/ea_omega.py`, through `PieceSpec.slices` and `slice_z`).
- **How:** copy Babylon 5's (`tools/procgen/parts/station_tiers.py`: `DRUM_SECTIONS`, `FRAME_SECTIONS`; `section_cuts` in
  `tools/procgen/assets/babylon5_station_ref.py`; `tools/procgen/core/sections.py` cuts the packed piece). Put the cut planes on the hull's own joints
  (band edges, rings, module gaps), never through a detail. A cut through a bay's hall (the Omega's bow cut) is drawn
  right only because the capital build keeps the sections' skirts out of the halls (`open_volume`, M10-T68). Each section gets its own LOD chain, a far
  mesh and a triangle budget; finer texel tiers may go to the sections seen close (Babylon 5's `Tier`, `NEAR_TEXEL_M`).
  Neighbours' cut planes agree within `PieceSections.JOIN_TOLERANCE_M` (`src/rendering/piece_sections.gd`). Small repeated
  parts become near-only props (`tools/procgen/core/near_props.py`, shown within `near_m`). On a static station, collision
  follows the same cuts; a moving ship keeps its damage-section collision on its one body (the maintainer, 2026-12-03). A
  station's sections cast the key star's shadow; a capital's draw as its whole hull did, with none
  (`RenderPiece.section_shadows`). A capital's far mesh stays one piece over every section (each section is its visibility
  dependent), and its marks ride the section that holds them, so keep every mark well clear of a cut. A shader that lays a tile
  by position adds the section's `piece_offset`. Details: `docs/assets-station.md`, "Sections and near-only props"; tests in
  `tests/unit/test_piece_sections.gd`, `tools/procgen/tests/test_station_sections.py` and the Omega's
  `test_the_hull_is_drawn_in_its_cut_plan_sections`.
- **Gates** (section 8; `hull_gates.section_joins`, `cut_plane_flicker`): per-section LOD switch distances checked; a bench shot
  with the player at one end showing the far sections drawn at low detail, with draw calls and triangles drawn reported;
  close-ups at the cut planes with no cracks; the flicker scan per section and across each cut plane.
- **Pitfall: a cut plan in mixed frames.** The Omega's plan said "never through a bay", yet its bow cut (authored z 373)
  crosses the hall (z 191 to 413): the plan mixed body and authored z. A cut plan states its coordinate frame, and its sheet
  checks each cut against the interior volumes (`open_volume`, the halls) in that same frame (M10-T68).

### Guns and beams locked ahead

A gun or beam that faces straight ahead, aimed by the ship's helm and more than 1 m off the middle line, must have its shots cross
at the target's range (`docs/architecture/capital-ships/weapons.md` §22.7, "Locked ahead"):

1. In the hull's mounts, wrap the hardpoint: `crossing.locked_ahead(cp.Hardpoint(...))` (`tools/procgen/core/crossing.py`). It
   takes the swing away and writes `crosses_ahead`.
2. Build. The framework sweeps the shots against the drawn hull and writes `nearest_crossing_m`; nothing in the game names the hull.
   A shot that touches the hull even straight ahead stops the build: move the muzzle clear.
3. Hold it in the hull's test with `crossing_checks.check(...)`, and add the hull to `tests/integration/test_capital_crossing.gd`.

A build stops when such a mount does not opt in. A gun that lays itself (the Hyperion's hinged cannons) goes in
`crossing.EXEMPT` with its reason.

### Guns that turn

A pair that turns on its base or swings on a hinge is data on its mount (`rig`, `rig_up`, `arc`); no code names a hull. The steps,
the clearances to sweep and the tests are in `docs/architecture/capital-ships/turning-guns.md`, "Add one to a hull".

## 6. Surface rules

- **Fine pattern in the world detail tile** (centimetres a pixel), only macro paint in the atlas. Report the metres a texel per
  region (`hull_gates.metres_per_texel` on `hull_gates.asset_texels`). Why: the Omega's plate pattern baked into a 4 096 atlas
  at about 1 m a texel read as blurry blocks.
- **The tile's contrast sits in fine features** (lines, grain, chips): its block-mean std falls as block size grows
  (`hull_gates.block_std_curve`, `contrast_ratio`: the Nova's tile 0.49, the Omega's v4 0.77, its approved v5 0.62). Big tonal
  variation goes in the atlas as smooth patches. Why: a tile of soft, metre-sized rectangles reads as magnified pixels at any
  resolution, and shows its repeat at 300 m.
- **Break the repeat:** each 16 m tile cell turned its own way (`patch_skin.py`, `turnable`; the shader's `detail_turns`).
  Measure the weave at 300 m before and after.
- **Mind the tile's alpha:** the shader blends by it, so an alpha of 0.5 halves every plate's depth. Why: the v5.1 plates
  were too faint (contrast 0.023 against the show still's 0.055).
- **A line drawn as faces** (the Primus's prong grooves) breaks into dots once thinner than a pixel. Name its paint in
  `fine_line_materials`, the axis it stands out by in `fine_line_axis`, and set the `edge_band` entry's `line_*` values: the shader fades
  and sinks it. `line_proud_m`: over its height, under half its boxes' depth, else they turn inside out.
- **The edge band is cut by the shader** from a baked distance field (`assets/shaders/hull_edge_band.gdshader`,
  `src/rendering/hull_edge_band_material.gd`, the style's `EDGE_BAND`; the field is `raster.band_distance`, one BC4 map a
  piece). No added geometry. Why: a sharp band in the atlas would have needed an 8 192 px map, +150 MB.
- **Band maps at full size** unless the texels stay under about 1 m. Why: the drum's half-size map, at 1.9 m a texel, left
  lumpy grey islands at the stern. Small grey patches the band leaves are filled with the band's dark (`FILL_M`, Q121).
- **Hard corners are shaded flat** (`tools/procgen/core/bleed.py`, `split_hard_corners`, over 30°). Why: smooth normals
  across box corners made the Omega read as a balloon.
- **Markings are painted flush** unless the reference shows a raised plate, and are checked rendered in game.
- **Before blaming resolution, isolate it** with renders: a flat atlas, a flat tile, a grid tile. Why: the v4 blur was the
  tile's design, not the atlas, and a v4 round went to the wrong fix.
- **Account for every map's memory** against the class row. Why: v5.1 was 17 MB over with no explanation until the
  reviewer found an all-black emissive map still bound (10.7 MB); the manifest's `budget.texture_mb` also left out the band
  maps.
- **The sheen check (required): `docs/howto-sheen-check.md`.** Compare how each part shines with the stills, at their angle and
  light, and fix every miss before any sheet goes out. Why: the Explorer reached the maintainer flat.
- **The shared skin is shared.** An edit to `patch_skin.py` or another shared style runs every hull that uses it (section 13).

## 7. Fidelity harness with negative controls

| Piece | Checks | Module |
|---|---|---|
| Measure | sections, the component list, a region's spend, tables with `"_licence"` | `tools/refview/hull_measure.py` |
| Region score | per camera, the depth lack plus extra under its bar; the strict share (reference vertices within 1 m of the build) | `tools/refview/hull_score.py`, `score_regions` |
| Fill | each shaped piece against the reference's piece inside its box: voxel-shell IoU >= 0.6, a region passes at 80 % | `hull_score.fill_check` |
| Controls | the reference passes; solid box, box stack and slab fail the fill by 0.1; a group moved off is found floating | `tools/refview/hull_controls.py` |
| STL shells | each shell of an STL cut through its middle against the build | `tools/refview/piece_fill.py` |
| 90 % rule | top, side, front IoU >= 0.90, L/W/H within 10 %, per-part sections >= 0.90 | `tools/refview/compare.py`, `tools/refview/sections.py` |
| One hull | the drawn hull is one piece, every part within 5 cm of the rest | `hull_gates.one_hull` (`tools/procgen/core/floating.py`) |
| Bleed-through | pieces 60 to 99.5 % buried in another part; smooth shading across hard corners | `hull_gates.bleed_scan` (`tools/procgen/core/bleed.py`) |
| Flicker | faces of different pieces within 2 cm, parallel and overlapping, per level of detail | `hull_gates.flicker_scan` (`tools/procgen/core/coplanar.py`) |
| Open skin | from 66 directions, the nearest face is turned to the eye: no panel seen through from behind | `hull_gates.see_through`, `python3 -m tools.procgen.core.open_skin <id>` |

A hull's thin script loads its spec, reference, piece labels and built tables, then calls `hull_score.score_regions` (the
Omega's: `python3 -m tools.refview.omega_score`, usage in its header).

**Negative controls ship with every check** and must fail: a solid box in the piece's place, a stack of boxes (three, along
whichever axis scores best), a slab, and a floating group (`hull_controls.fill_controls`, `floating_control`, `report`). The
reference against itself must pass. `tools/procgen/tests/test_hull_controls.py` holds them on a small made-up hull (a ring, an
open frame and a round tube score 0.04 to 0.49 as boxes, stacks and slabs, against a bar of 0.5), and a build of boxes fails
the region score there. Why: a limit calibrated on a box-proxy build let boxes pass, and the camera scores alone could not
tell a box from a shaped piece.

- **Controls must fail by a margin, not by a hair** (`hull_controls.CONTROL_MARGIN`, 0.1 under the 0.6 bar). Why: the best
  Omega box scored 0.599 against a pass mark of 0.6, which proved little; the reviewer then tested the borderline pieces with
  boxes and stacks.
- **A piece whose stand-ins pass is not worth shaping:** leave it a box and judge it by eye (Q105). A wedge or ramp is the
  usual case: a stack of three boxes scores about 0.59 against a wedge, so the fill check cannot tell them apart.
- **Run heavy steps one region at a time**, under a memory limit. Why: a reviewer ran out of memory testing the controls and
  lost its run.

## 8. Gates from round 1

Every round, not just the last, reports each of these with its number. Why: on T68 performance, flicker and marking checks
ran only at the end, and each found work that a geometry round had to redo.

- Triangles and texture memory against the class row (section 5, section 6).
- One connected hull, the bleed-through scan and the flicker scan on LOD0, LOD1 and the far mesh
  (`tools/refview/hull_gates.py`).
- Every harness region and every control (section 7).
- **The bench (a standing rule, Q123):** `bench typical 100 capitals=1 hull=<id>` against `bench typical 100` (the usual mix)
  in the same layout (`info.md`, `bench`), then `python3 -m tools.refview.bench_gate <mix summary.json> <hull summary.json>
  --asset assets/generated/<id>`: fps, frame and GPU time, draw calls, the sim tick and the hull's collision shape count, all
  from the runs' measured window. Worse means at least 15 % lower fps or 2 ms more frame time; then measure the top causes
  (sim tick, draw calls, far-mesh swap, collision, shadows) and propose fixes with gains and costs, changing nothing without
  the maintainer's OK. Report one consistent set of readings. Why: the 100-Omega run read 20 fps in its measured window and 45
  in an earlier phase of the same run, and the builder quoted both.
  Gate runs take the machine alone: `python3 -m tools.refview.bench_gate --run <id> --asset assets/generated/<id>` runs both
  benches under `scripts/godot_lock.sh write --gpu --bench` (no other Godot run, GPU user or bench beside them). A run whose
  load average was above 2 is noisy: the gate gives no verdict (exit 2), so run it again on a quiet machine. The gate reads
  the load inside the locks just before Godot starts, after up to 2 minutes for the last run's own load to fade (the bench's
  report reads it after the run, when its own threads count). Why: the same Omega build read 65, 58 and 31 fps at load
  averages 3, 3.5 and 6.6, and a 74 to 48 fps "drop" was the machine, not the code.
- **Markings rendered in game**, not only in the atlas.
- **Turrets on the model's own seats (required):** `hull_gates.mounts_off_seats` (every turret within 5 cm of an exported
  seat), `hull_gates.doubled_seats` and `hull_gates.mounts_on_marks` (no mount or seat on a name board, emblem or sticker)
  all empty in the hull's test, plus a check that no other part draws faces inside a seat's house (the Omega's
  `test_turrets_only_on_the_models_own_guns` in `tools/procgen/tests/test_ea_omega_build.py`). Close-ups of the top deck, the keel
  and the name board on the standard sheet.
- **Moving parts keep all their geometry (required):** every piece on a rotor (a drum, a turning arm, its face's lattice) is in
  the rotor's sections, so it turns with it and is in the rotor's mesh at every level of detail and in its far mesh.
  `hull_gates.rotor_strays` is empty in the hull's test, and the fixed hull's mesh and far mesh draw nothing in the swept
  volume (the Omega's `test_every_drum_piece_turns_with_the_drum`). A spin clip or before-and-after frames of the rotor
  turning go on the sheet. Nothing to build for its cost: a rotor's body moves in Jolt only within the player's near radius
  (`CapitalRotor.moving`, `ai_think_near_m`); farther out its collision rests on the hull at the rest turn while the picture
  and the core's hit surface keep turning (M10-T68; about 0.3 ms of engine time a tick saved with 16 live Omegas).
- **A bay's hall as drawn (required for a hull with bays):** on the built files, sliced and whole, `hull_gates.hall_strays`
  (no hull face outside the interior layer stands in the hall), `hull_gates.hall_leaks` (rays from inside the hall, back faces
  culled as the game draws, meet a face or leave by the mouth; more points by every cut crossing the hall) and
  `hull_gates.hall_depth` (the spec's depth); the Omega's `test_the_bay_hall_is_clear_closed_and_as_deep_as_the_agamemnons`.
  Frames from inside the bay, looking aft and out, go on the sheet. Why: the Omega's bow cut hung its sections' skirts across
  the hall, a striped frame the maintainer saw as flashing and holes (M10-T68).
- **The standard sheet:** six views in a wide frame, the sheen page, close-ups at 50 m, 300 m and 1.5 km on named parts beside the
  show stills (`scripts/hull_sheet.sh`, `scripts/model_sheet.sh`). Each close-up is framed on its part. Why: v5.1's 50 m
  shots showed a slab edge-on and a red recess, so the maintainer could not judge the skin.
- The hull's test time and shard weight.
- A sliced hull's section gates (section 5, "Slicing an enormous hull").

## 9. Review process

- **The builder stops before committing** and reports. A claim of "fixed" carries before and after numbers. Why: several T68
  "fixed" claims did not hold up when measured.
- **An independent reviewer agent**, always a separate agent and never the overseer alone (Q123), checks every round before
  the maintainer: against the component list, the spec, and the show stills (sheen too), at matched angles.
  It blocks only on what a player would notice or what breaks a rule; anything else goes in
  its notes. Why: reviews that blocked on minor items stretched T68 by rounds.
- **The overseer checks the reference itself** before relaying a sheet.
- **One sheet per round to the maintainer**, with every open item on it. Why: the maintainer found about 12 Omega items one
  at a time.
- **Two agents at a time** (one builder, one reviewer). When the maintainer orders steps ("after the rewrite"), the next
  agent waits for the first to finish. Why: a skin agent started early on T68, and three ran where two were expected.

## 10. Final flicker pass

The last step before the maintainer's final look: run `hull_gates.flicker_scan` on LOD0, LOD1 and the far mesh, and
`open_walls` on a sliced hull's cuts; fix every hit (`coplanar.separate_pieces`, `set_back`, `PieceSpec.walls_inside`)
and report the counts at 0. Keep a guard test (`test_ea_hyperion_flicker.py`). Run it even if an earlier round passed:
later fixes bring overlaps back.

**Then the open skin check (required):** `python3 -m tools.procgen.core.open_skin <id>` on the built asset must list no place, near
or far (there, none two pixels wide from where it comes in). The game draws one side of a face, so an overhang without an underside is
seen through. A generator that leaves out faces shut inside asks `open_skin.in_sight` which of them an eye outside still sees
(`_left_out` in `tools/procgen/parts/skylark.py`), never a face's middle or corners. The check's test (`tools/procgen/tests/test_open_skin.py`) names the hulls with places still open.

What to do about a place, by its cause:

- **A part is missing** (an underside, a hall's outer side, a shell the measuring left out): build it.
- **A face or a whole shell is wound the wrong way:** `shell_close.closed` turns odd plates and inside-out shells round. A part of our own is
  mended where it is made (a left-handed set of axes turns a box inside out).
- **The model has a single sheet there** (a thin fin, a sleeve's open end): `PieceSpec.backs=True`, or `backs=True` of
  `write_textured_mesh` and `civilian.write_hull`. The faces an eye outside sees from behind (`open_skin.seen_behind`) are then drawn on
  their other side too, with the same texels. Maps, shape and mass stay as they are. Mend the first two causes before it: on a hull with
  inside-out parts it would only double them.

## 11. Free flight add-and-test

The maintainer wants every new ship test-flown in free flight (Q116, Q117). Stations are never in the flyable list; say so
in the Done notes and skip this step. For a warship or a liner, follow the fighter recipe, section 2 step 11, and check
these requirements (Q123):

- **Listed:** the hull is in `FreeFlightShips.SHIPS` (`src/game/free_flight_ships.gd`) and in `test_free_flight_ships.gd`;
  the list is scrollable and grouped by faction (Q122).
- **Spawn:** a capital is too big for any bay, so free flight starts with it near Babylon 5's docking sphere, facing the
  docking bay, out of the traffic lanes (Q122). Check the spawn is clear of the station and the lanes.
- **Camera:** the chase camera's distance follows the hull's box; the HUD and the YOU panel show this hull.
- **Flight:** `data/capitals/handling.json` has its row (Q320), written by `scripts/capital_handling.py`.
- **Retros:** a reaction hull with none gets a tenth of its mains' push in `pod_retro_thrust` (Q195), which AI ships use too.
- **Weapons:** what is locked ahead fires on the trigger, a mode at a time (guns, beams, missiles, mines); what turns by itself fires
  on its own (Q195). Add the hull to the tables of `test_flown_weapons`.
  A Vorlon ship's `swinging_beams` (loadout) swing to a target in their arc
  ([§22.18](architecture/capital-ships/flown-capital.md)). With `emitters`: tap fires, hold shields.
- **Fighter wings:** not yet (Q195).
- **Respawn and swap:** as this hull; `Change ship` swaps it in place.

How a flown capital is built: `docs/architecture/capital-ships/flown-capital.md`. `test_flown_capital` and
`test_free_flight_all_ships` walk the list, so a new hull is covered once it is in it.

## 12. Sound selection

As the fighter recipe, section 2 step 12; it lists a capital's slots too.

## 13. Commit and CI

- **Test against HEAD plus your staged changes only:** `scripts/scratch_project.sh <name> --staged`, build the hull there,
  `--import`, run the touched Python and GUT files, `--clean` after (`docs/agent-workflow.md`, "Scratch copies").
- **A shared-core edit runs every hull's tests.** If you touch `capital.py`, `raster.py`, `textures.py`, `normal_map.py` (the shared bake memo), `plating.py` or
  `markings.py` in `tools/procgen/core/`, `patch_skin.py`, the collision code or another shared file, rebuild and test every
  capital and its digest and parity tests in the staged copy. Why: Omega edits to shared code turned other hulls' tests red on CI.
- **A geometry change moves gameplay tests.** Rerun `test_capital_beams.gd`, `test_capital_far_fire.gd`, the balance fights
  and the parity recordings `tests/fixtures/parity/beam_landing.json` and `blast_landing.json`; re-record those only with
  `SCS_RECORD_FIXTURES=1` and say why in the commit (`tests/fixtures/parity/README.md`). Why: the Omega rebuild broke both tests.
- **Regenerate `docs/catalogue/ships.md`** after any change to the catalogue entry, the `.tres` or the generator
  (`scripts/gen_ship_catalog.sh` in the staged copy, then copy the page back).
- **Locks and mute:** wrap Godot and asset builds in `scripts/godot_lock.sh` with `SCS_LOCK_LABEL`; add `--audio-driver
  Dummy` to windowed runs.
- **Stage only your hunks** in shared files, from a private index built from HEAD right before committing. Why: commits in the shared
  checkout have swept in, and reverted, other agents' work.
- **Native changes:** use `--build-native` in the staged copy, and rebuild `bin/libscs_native.so` in the main checkout after
  the push (`scripts/build_native.sh`), since the maintainer plays there.
- **CI green:** the overseer pushes, waits with `scripts/ci_wait.sh <commit>`, and holds further pushes while CI is red.
- **Refresh the play copy after the commit.** A scratch copy builds the hull for its review and tests only; the maintainer
  plays the main checkout, whose `assets/generated/` keeps the old build until it is replaced there.
  1. **Keep the approved scratch copy until after the commit.**
  2. Then, under the write lock, **copy its built models** into the main checkout's `assets/generated/`: the hull, plus any
     other hull whose output the commit's shared-code changes altered. Rebuild in the main checkout
     (`python3 -m tools.procgen build <id> --out assets/generated`) only when no reviewed copy exists.
  3. `--import`; rebuild `bin/libscs_native.so` (`scripts/build_native.sh`) if it is older than the last commit under `native/`.
  4. Look at the ship in `play ship_showcase` in the real renderer and keep the shot under
     `references/screenshots/<task> .../showcase/`.
  5. Only then `--clean` the scratch copy.

  Why: a copy is fast and byte for byte what was reviewed.

## 14. Completion only with the maintainer's OK

Show the maintainer the final sheet, the harness and gate numbers, the bench result, the balance fights and where to see
the ship (`play ship_showcase`, the Free flight list). The task row stays `in progress` after the push and green CI; the
Done notes say "awaiting the maintainer's confirmation". **The ship is complete, and its row `done`, only on the
maintainer's explicit OK**, recorded with its date. Why: rows flipped to done on push needed further rounds (2026-11-24).

## 15. Pitfalls

What went wrong before, each with its evidence (the Omega's T68, Babylon 5, the strike carrier's move onto the framework):
`docs/howto-capital-ship-pitfalls.md`. Read it once before step 5, and add to it, not to this file.

## 16. Game side: the hull on the framework

`CapitalShip.create` builds everything from the manifest and the spec (`CapitalAssembly`); a hull needs no class of its own,
and raid and mission code read `CapitalBody`, never a hull class. Rules the strike carrier paid for (M10-T122; evidence in
the pitfalls page):

- **No retros: give it side thrusters** (`rcs_force_max`), or it cannot weave or line up on a gate; it turns about to brake.
- **Cradles** (`cradles[]`, each naming its damage section) become `ship.pads`; outside a raid `CarrierComplement` fills
  them. `"hangar": false` in a scenario empties bays and cradles.
- **A hulk is a kill** for a raid or a mission; the wreck stays.
- **Healing:** add the hull to `healing.hulls`.
- **Parts that open and close, beams that meet, a second paint:** data only (§22.31).
- **Seed by the display name,** never the node name.
- **Tests:** a capital far from the player waits in the low-attention tier (no child ticks); a new `class_name`
  needs `--import`; let an arrival's turn end first.

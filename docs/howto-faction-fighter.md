# How to build a faction fighter

A map and a checklist for adding one pooled AI fighter (T40, T41, T42 and later). Read it first, then read the example files
it names; you should not need T38's or T39's commits. **Update this file in the same commit as any change to the fighter
pipeline.** `tools/procgen/tests/test_howto_faction_fighter.py` checks that every repo path named here exists.

Three worked examples, all complete: the Frazi `narn_frazi` (the model's own faces, "The STL path" below), the Nial `minbari_nial` (its fan model's own faces, a
cockpit, superior fighter), the Sky Serpent `drazi_sky_serpent` (newest, on par with the Starfury). Copy the one whose shape and role are
nearest. Their as-built records in `docs/assets-fighters.md` are the best reference for what "done" looks like.

## 0. Confirm with the maintainer before building

Before any code, look at the fighter's stills (`references/ship references/<id>/`, sources in its `SOURCES.md`), the STL and
the docs, then put these seven points to the maintainer in one round of questions, each with your reading and a recommended
answer. Record the answers as the fighter's decision row in the milestone's decisions table. Building on a guess cost T39 a
reversed Sky Serpent (Q112).

1. **Size:** the length you will build at, its source, and any disagreement (an STL file name, a published figure).
2. **Nose orientation:** which end is the bow, from the stills and the description (cockpit, guns, engine glow), and how
   that maps onto the STL's axes.
3. **Light sources:** what on the ship glows or lights up (cockpit or ports, engine glow, running lights, gun muzzles) and
   where, from the stills.
4. **Thrust behaviour:** where the main engines, retros and RCS are, and how it should fly against the Starfury (heavier or
   nimbler, retro strength, turn rates).
5. **Rough balance:** what it should do against the Starfury (for example on par, Starfuries win 30 to 70 %; or superior,
   as the Nial), and the hull and gun to start from.
6. **Guns:** where each gun sits and which way it fires (show a top and side silhouette with the muzzles marked, as
   `references/screenshots/M10 fighter review/weapon_mounts.png` does), that each muzzle gets a modelled **bore** (a recessed
   barrel mouth, the hardpoint at its mouth), and the **bolt colour**: from stills of the fighter firing, else the faction's
   weapon colour. List the colours already in `assets/weapons/*.tres` (`bolt_color`) and say whether this gun reuses one or
   adds a new one (each new colour adds a spare hit flash at load, `ImpactFlash.warm`).
7. **References and paint:** which stills of this fighter you have (its own, in `references/ship references/<id>/`; same-faction
   ships do not count) and the paint scheme you read from them: base hull colour, accent colours and where they sit, markings,
   and how light or dark it is overall. If the fighter has no stills of its own, or too few to read its colours, ask the
   maintainer for references now, before building. The Frazi and Sky Serpent were both repainted after review for skipping this.

## 1. The files of one fighter

| What | Path (`<id>` is the asset id) | Copy from |
|---|---|---|
| Generator, on the shared writer | `tools/procgen/assets/<id>.py` on `tools/procgen/assets/faction_fighter.py` | `tools/procgen/assets/drazi_sky_serpent.py` |
| Parts (lofts, plates) | `tools/procgen/parts/` (reuse `tools/procgen/parts/frazi.py`, `tools/procgen/parts/sentri.py` first) | `tools/procgen/parts/sky_serpent.py` |
| Measured table and its script (step 2) | `tools/procgen/parts/<name>_data.json` with its `"_licence"` key, written by `tools/refview/<name>_measure.py`; a row in `docs/third-party.md` ("Reference-derived data") | `tools/procgen/parts/sky_serpent_data.json`, `tools/refview/sky_serpent_measure.py` |
| Texture pack, one per faction | `tools/procgen/styles/` | `tools/procgen/styles/drazi.py` |
| Plating layout | a function in `tools/procgen/parts/layouts.py` | `layouts.sky_serpent()`, `layouts.hex_skin()` |
| Registration | `tools/procgen/assets/__init__.py` | the Sky Serpent's line |
| ShipSpec | `assets/ships/<id>.tres` | `assets/ships/drazi_sky_serpent.tres` |
| Gun | `assets/weapons/<gun>.tres`: damage, `shot_interval_s` (muzzles take turns unless `fire_linked`), `bolt_color` (point 6) | `assets/weapons/sky_serpent_gun.tres` |
| Pilot | `assets/ai/<faction>_fighter.tres`, listed in `src/ai/ai_profile.gd` (`PATHS`) | `assets/ai/drazi_fighter.tres` |
| Catalogue | `data/ships/catalogue.json`, then regenerate `docs/catalogue/ships.md` (again after any generator change, step 4) | the `drazi_sky_serpent` entry |
| Loadout and death effect | `data/capitals/loadouts.json` (gun row, `barrels`), `data/capitals/capitals.json` (the id mapped to `heavy_fighter_death`) | the Sky Serpent's rows |
| Showcase | `data/scenarios/ship_showcase.json`: a `pools` count and three spawns in its faction's row (alphabetical rows, civilians then military), then `python3 scripts/showcase_layout.py` places them | the Sky Serpent's |
| Fight fixture | `tests/fixtures/scenarios/<short>_fight.json` | `tests/fixtures/scenarios/sky_serpent_fight.json` |
| Python tests | `tools/procgen/tests/test_<id>.py` | `tools/procgen/tests/test_drazi_sky_serpent.py` |
| Unit tests | `tests/unit/test_<id>.gd`, plus the pilot in `tests/unit/test_ai_profile.gd` and `tests/unit/test_brain_factory.gd` | `tests/unit/test_drazi_sky_serpent.gd` |
| Fight test | a row in `FIGHTS` of `tests/integration/test_faction_fights.gd` (its gate seed, its balance seeds, its F1 share) | the Sky Serpent's row |
| Docs | a section in `docs/assets-fighters.md`; the milestone's Done notes and task row | the "Sky Serpent" section |

## 2. The steps, in order

1. **Reference.** The STL, its axis mapping and length are in `docs/assets-capital.md` ("Fighters" table and "Axis mappings and
   measurements"); the description is in `docs/design-references.md` (grep the asset id).
2. **Build the model from the STL's parts, detail included,** and hold it to the 90 % rule: `tools/refview/compare.py` (top, side,
   front IoU >= 0.90, sizes within 10 %) **and a section check per part** (fuselage stations, spine, each pod, the wing roots; each
   IoU >= 0.90 with `tools/refview/sections.py`, planes and pixel in the generator, a Python test that runs them; the Sky Serpent's
   `SECTION_PLANES`). Model the STL's surface detail (strakes, housings, collars, gun boxes, bores, rails), not just its
   silhouette: measure its shells into a table (`tools/refview/sky_serpent_measure.py` writes `tools/procgen/parts/sky_serpent_data.json`;
   `tools/procgen/parts/sky_serpent.py` lofts it). The table is not GPL: it keeps the STL's licence (Q118), so its measure script writes
   a top-level `"_licence"` key into it (`LICENCE` in the script; loaders read their keys by name and ignore it), and the table gets its
   row in `docs/third-party.md` ("Reference-derived data": reference file, maker, source link, licence, what is taken) in the same commit, and the model's link leaves README's "Reference Sources" list (maintainer, 2026-12-04). A thin flat shell is read along its chord
   (axis `"xf"`), and `tools/refview/piece_fill.py` checks every shell of the STL, one by one, against the build (T97's Flyer). **Then thin it** (T94, `lean` in
   `tools/procgen/parts/sky_serpent.py`): build the mesh from the stations and ring points the rest cannot stand in for within
   about 1 cm (a station its neighbours predict, a ring point on a flat side), looser on small parts (fin, collars, keel), tighter
   where a section is small; a miss counts nothing where both the table and the lean surface lie buried in another shell, so the
   shells stay closed and their sections still fill. Keep the burial tests, collision boxes and mass on the full table
   (`placed_parts`), so thinning never moves the physics; check the sections stay within 0.01 of the unthinned build's.
   **No open skin (required):** `python3 -m tools.procgen.core.open_skin <id>` on the built asset lists no place where the eye looks
   through a panel from behind; every overhang has its underside and edges (`docs/howto-capital-ship.md`, section 10, also for the
   mend by cause; a single sheet of the model takes `backs=True`).
   **A far mesh** (a small craft or civilian hull that gets one, `civilian.add_far_mesh`) is held by `assert_far_mesh_holds`
   (`tools/procgen/tests/mesh_checks.py`), never a fixed outline number: its floor follows its swap distance (0.95 for a near swap,
   down to 0.80) and its large shapes must hold (Q145, `docs/assets-capital/shared.md`, "Far meshes").
3. **Game side:** ShipSpec, gun, pilot, catalogue, loadout, showcase, death effect, unit and Python tests. Gun muzzles get a
   modelled bore; the hardpoint sits at its mouth (the Nial's `minbari_nial_source.bored`). The catalogue entry sets `"wing": true`
   only for a Starfury or a Thunderbolt (Q120): any other fighter flies in no Starfury wing, and the player in it has no wingmen.
4. **Checkpoint commit** once the model, spec and unit tests pass (T39 did one per fighter). **Every commit that changes the
   catalogue entry, the `.tres` or the hull's generator (a rebuild, a resize, a new part) regenerates `docs/catalogue/ships.md`**
   (`scripts/gen_ship_catalog.sh`, run in the `--staged` copy after building the hull there, then copy the page back and commit it
   with the change): the page lists each hull's size, mass and guns from the built assets, and
   `test_ship_catalog_doc.gd` fails in CI while it is stale (the Flyer's rebuild left it 0.1 m wide of the build and turned three
   runs red, T97).
   **After every commit, refresh the play copy** (as the capital recipe, `docs/howto-capital-ship.md` section 13, "Refresh the
   play copy"): a scratch copy builds the hull for its review and tests only, and the maintainer plays the main checkout.
   **Keep the approved scratch copy until after the commit.** Then, under the write lock, **copy its built models** into the
   main checkout's `assets/generated/`: the hull, plus any other hull whose output the commit's shared-code changes altered;
   rebuild there (`python3 -m tools.procgen build <id> --out assets/generated`) only when no reviewed copy exists. Then
   `--import`, rebuild `bin/libscs_native.so` (`scripts/build_native.sh`) if it is older than the last commit under `native/`,
   and look at the fighter in its faction's row of `play ship_showcase` in the real renderer. Only then `--clean` the scratch
   copy. Why: a copy is fast and byte for byte what was reviewed (the generators are deterministic); scratch builds left the
   play copy stale (the showcase showed the Omega of 2026-11-24 after its v5.3 skin was committed, T68).
5. **Visual comparison sheet** under `references/screenshots/<task> <ship>/compare_visual/`, debug overlay off: the build's
   views (`scripts/model_sheet.sh`) beside show stills and the STL's renders. Keep the stills in `reports/refs/<id>/web/`
   (gitignored), or use the maintainer's in `references/ship references/<id>/`. **Compare colours against stills of that fighter
   first.** Stills of same-faction ships (capitals, other
   fighters) are a fallback only: label them as such on the sheet and say so in your report and the Done notes. If the
   fighter's own stills are thin or missing, ask the maintainer for references before choosing colours.
   **Then the sheen check (required): `docs/howto-sheen-check.md`.** Compare how each part shines with the stills, at their angle
   and light, fix every miss, and put the "sheen" page on the sheet. No sheet goes to the maintainer without it.
6. **Seeded fight** (the fixture and a `FIGHTS` row in `tests/integration/test_faction_fights.gd`, tier off, sped up 6x as the
   T38 and T39 fights; pick a gate seed that loses a ship).
7. **Balance against F1** at time scale 1 with `tools/balance/tune_fight.gd` (below).
8. **Tier term fit** (`tier_hit_scale`) with `tools/balance/tier_fit.gd` (below). A hull far wider or flatter than a Starfury
   also sets how much of its bounding radius a far shot counts (`ShipSpec.tier_target_scale`, the raider's 0.85) and how far
   apart its wing flies (`ShipSpec.formation_spacing_m`, about 2.6 spans).
9. **Budgets and video memory** (Q38: 40 000 triangles; the half-size low set; video memory from `scripts/model_sheet.sh`).
   **Spend triangles where curvature shows** (the maintainer, 2026-12-04): canopies, intakes, nozzles and bells, drums, domes,
   rims and round silhouette edges get enough sides to read round in the cockpit-distance close-up, smooth-shaded; flat
   panels, plates and boxes stay lean. A reduction pass takes triangles from flat and hidden faces first, never from a curve
   the eye reads. Why: the section scores measure outline, not smoothness (the Saturns' 12-sided dish passed every score and
   looked worse than the old round one, M10-T97).
10. **Docs:** the `docs/assets-fighters.md` section and the milestone's Done notes. The row stays `in progress`.
11. **Fly it in free flight** (M10-T98, Q116). Add one line for it to `FreeFlightShips.SHIPS` (`src/game/free_flight_ships.gd`:
    its catalogue type and the menu name, in its faction's place in the ship line-up's order, after that faction's civilians:
    the ship list groups by faction, Q122), then in the game: on the Free flight page press the `Ship` row, highlight the
    fighter under its faction in the list and check the right panel's green wireframe is its hull (the whole of it, turning, no
    stray lines); choose it, Start, fly it
    (the camera, HUD and cockpit sit right, the thrusters answer), fire its guns if it has any (they leave the muzzles, the HUD
    lead sight works), die or press Back to respawn (it comes back as this fighter); then in the pause menu use Change ship (the
    same list) to swap to the Starfury and back (the swap keeps its place, heading and speed, nothing jumps, the target and the camera follow).
    Give it its reviewed text in `data/ships/descriptions.json` (what it is, how it flies), which the list's right panel shows.
    `changeship <type>` and `state ship_choice` do the same from the console, and `throttle`, `stick` and `fire` fly and fire it
    for a capture. Add the type to `test_free_flight_ships.gd`'s `FIGHTERS`; `test_free_flight_all_ships.gd` then checks its
    thrust on every axis, the chase camera (`scripts/chase_views.py` writes its distance) clear of the hull, its guns and its respawn.
12. **Sound selection** (M10-T123). List every sound the hull makes: its engine (`main` for the pods, `rcs` for the jets), each
    gun by weapon id (the loadout's weapons and the `ShipSpec`'s fixed gun), its turrets if its hardpoints list any, and its
    death. Choose each in this order: **first ask the maintainer for sound files for this ship** (kept in
    `tools/procgen/sources/`, their origin in `docs/third-party.md`; never ripped franchise audio); else pick one from the
    library (`sfx_combat`, `sfx_ui`, or a pitched or lengthened variant as `WEAPONS` in `tools/procgen/assets/sfx_gun.py` makes
    the gun family, M10-T87); else generate a new one in `tools/procgen`. No new ElevenLabs sounds from the recipe. Record the
    choice as the hull's `sounds` block in `data/ships/catalogue.json` (the slots are in `src/audio/hull_sounds.gd`; the Frazi's
    entry is an example). `none` takes the maintainer's OK. There is no jump slot: the vortex plays one `jump_in` for every
    hull. A new sound goes into `sfx_combat` with its level in `SoundMix` (`AudioDirector` loads every name a block gives);
    `tests/unit/test_hull_sounds.gd` fails on a missing sound or a part without one. Then send the maintainer the hull's sounds
    as files for **A/B listening** against the sounds they replace or sit beside, and record the OK with its date in the Done
    notes. The fighter is not complete without it.
    **A capital** (the capital recipe's section 12) fills `guns` with every loadout weapon and `interceptors` with every battery,
    by weapon id, plus `launch`, `bay_doors`, `death` and `breakup`. `explosion_capital` is the capitals' blast for `death`.
    `CapitalSounds` plays the launches, bay doors and break-up. Some parts have no event that plays them yet: its
    engines (`CAPITAL_UNWIRED`) and its beams, missiles and torpedoes (`WIRED_GUN_KINDS`).
    They stay `none`; to give one a sound, write its hook in `src/audio/audio_director.gd` and take it off those lists first,
    or the test refuses it (a sound on a part nothing plays is never heard). Skip what the hull lacks and say so in one line.
13. **The maintainer's final confirmation.** Show the maintainer the comparison sheet with its sheen page, the balance numbers, the sounds' A/B OK
    and where to see the fighter in game (`play ship_showcase`, in its faction's row, and the Free flight page). **The fighter is complete, and its row `done`, only when the maintainer has
    confirmed it**; until then the Done notes say "awaiting the maintainer's confirmation". Record the confirmation, with its
    date, in the Done notes.

**The STL path (M10-T148):** a fighter whose model has a redistributable license and fits the fighter budget whole or nearly
(the raider fighter's 8 k triangles, the Frazi's 18 k) may draw the model's own faces instead of rebuilding them, as the Nial,
the Sentri and the strike carrier do (`docs/research/stl-as-the-model.md`, "How to build on the STL path"). The Frazi is the example: the model in
`assets/source/<id>/` (Git LFS, `NEEDS_SOURCE` in `tools/procgen/assets/__init__.py`), its shells named in a measured table,
`tools/procgen/parts/narn_frazi_source.py` reads and mends it, `tools/procgen/parts/narn_frazi_hull.py` names parts, paints and collision. Take the mass
from the skin that shows, not every shell's area. Give such a hull a far mesh (`FighterFiles.far_mesh`) and the style's `clean_edges`.
Where no still shows the ship's cockpit, build one in the faction's manner with windows of its own
(`tools/procgen/parts/centauri_sentri_cockpit.py`): from inside, the game leaves out every hull surface whose material is named
`...canopy...`, so those windows may reach lower than the panes outside. The rest of the hull is in view in its own paint: the build makes that
mesh itself (`<asset>_cockpit.glb`, `tools/procgen/core/cockpit_hull.py`) for any hull that writes a `cockpit_interior.obj`.
**Cockpit list:** `tools/procgen/tests/test_cockpit_views.py` holds every fighter and small civilian in `FreeFlightShips` to the cockpit
list (eye, windows, dash, the uniform screens and lamps, nothing that glows); a new ship is checked as soon as it is in that list.
**Cockpit light:** a cockpit OBJ may carry its light in its vertex colors (`tools/procgen/parts/cabin_light.py`; `COCKPIT_SHADED` in
`src/rendering/mesh_materials.gd` lists the materials' prefix); without it flat, evenly lit panels lose their depth.
Where the model's windows stand nearer the eye than the shared screens, draw the cabin larger about the eye (`SCALE` in
`tools/procgen/parts/drazi_sky_serpent_cockpit.py`): the view is the same. The player's
ships keep their cockpit and gun work either way.

## 3. Where the numbers come from, and when to stop

- **Hull and gun:** T03's fighter table in `docs/assets-capital.md` ("Weapons and loadouts (T03)", "Hull loadouts", grep
  `**Fighters**`) and the gun's row in `data/capitals/loadouts.json`.
- **Flight:** as percentages of the Starfury's (mains, retros, RCS, turn-in, top rates); see the flight tables in
  `docs/assets-fighters.md`. Mass and inertia come from the hull (the shared writer computes them).
- **The design call:** the maintainer's decision row for the fighter in the milestone's decisions table (examples: Q102 for the
  Frazi and Sentri, Q106 to Q108 for the Nial and Sky Serpent). Ask for one before starting if it is missing.
- **F1** (in `docs/assets-capital.md`, "Balance fights"): 4 Starfuries against 4 of the fighter, the Starfuries win 30 to 70 % over
  10 seeds, unless a decision row says otherwise (the Nial wins at least 9 of 10, Q107).
- **When to stop:** if modest changes (flight within the decision's flavour, a hull or damage trim) do not reach F1, report the
  numbers to the maintainer; do not guess bigger changes.

## 4. Known pitfalls

- **The silhouettes cannot see the detail.** A smooth loft through a few sections scores 0.99 top and 0.97 side while dropping
  everything inside the outline (T39's Sky Serpent: 4 536 triangles against the STL's 62 500); only the per-part sections catch
  it. Measure each STL shell: an open sheet (a strake laid over the flank) crosses each row once, so fill it in to the fuselage;
  a mesh of overlapping shells needs its mass from the showing skin (`visible_area`), not every shell's area; give small
  fittings one atlas chart each, or the packer fails on thousands of one-face charts.
- **Sample evenly and the count balloons.** A table read at even steps and fixed heights spends most of its triangles on straight
  runs and flat sides (thin those, not the curves; step 9): T93's Sky Serpent had 34 748, and T94's thinning brought it to 14 658 with the sections within 0.007. Do not
  delete faces buried inside another shell: an open shell leaks through the section fill (a fuselage section fell from 0.92 to
  0.82); thin through the buried part instead. The lean skin is a little smaller (chords cut inside curves), so take the mass from
  the full table, or the 100 kg rounding can flip it.
- **The 90 % rule cannot see a reversed hull.** Turned end for end, a fore-and-aft hull scores the same top, side and front IoU,
  so the mapping's `--aft` sign is the maintainer's call (section 0), not a measurement; a cockpit-looking end on the STL is no
  proof. T39 built the Sky Serpent bulb first; T93 turned it cone first (Q112), which moved its guns, drive, canopy and eye. T39
  also built the Nial fork first; its fix round had to turn it bulb first (Q113).
- **Balance at `Engine.time_scale` 1.** Fights at 6 lean differently, and the tier never fires at 6 (its rates count physics ticks).
- **Tuning runs need `--fixed-fps 60`** (headless), as every T38 and T39 measurement used.
- **Hold a reference to the `ShipSpec`** while overriding it in a script, or the cached resource is freed and the overrides are
  silently lost (the harnesses keep `_keep`).
- **The STL compare is skipped in a `--staged` scratch copy** (it has no `references/`), so run the Python tests in the main tree too.
- **A stale native library breaks live runs:** if `bin/libscs_native.so` is older than the last change under `native/`, rebuild it
  under the write lock (`scripts/build_native.sh`) or use a scratch copy with `--build-native`.
- **A thin, small hull takes far fewer hits than its numbers suggest** (the Nial won with the Starfury's own hull and gun), so
  measure before trusting T03's numbers.

## 5. Commands

Wrap every Godot or asset-building command in the lock, with `SCS_LOCK_LABEL=<task id>` set: `scripts/godot_lock.sh write --` for
asset builds and `--import`, `scripts/godot_lock.sh read --` for tests and harnesses, `read --gpu --` for anything with a window.

```
# build one asset, then the 90 % compare (STL, axes and length from docs/assets-capital.md)
scripts/godot_lock.sh write -- python3 -m tools.procgen build drazi_sky_serpent --out assets/generated
.venv/bin/python3 -I tools/refview/compare.py references/Drazi_Sky_serpant_fighter_19m.stl drazi_sky_serpent \
    --length 19.12 --right=-x --up=+z --aft=+y
# shots for the visual sheet and video memory (usage in the script's header)
scripts/godot_lock.sh read --gpu -- scripts/model_sheet.sh <out_dir> <shot> ...
# regenerate docs/catalogue/ships.md after a catalogue, .tres or generator change (step 4)
scripts/gen_ship_catalog.sh
# verify a commit against HEAD plus staged changes only
scripts/scratch_project.sh t40 --staged      # then --import and test with --path reports/scratch/t40; --clean t40 after
# after the commit, refresh the play copy in the main checkout (step 4): copy the reviewed build, import, check the showcase
scripts/godot_lock.sh write -- cp -a reports/scratch/t40/assets/generated/drazi_sky_serpent/. assets/generated/drazi_sky_serpent/
scripts/godot_lock.sh write -- scripts/build_native.sh       # only if bin/libscs_native.so is older than the last native/ commit
scripts/godot_lock.sh write -- .tools/godot/godot --headless --path . --import
```

**The balance harnesses** (`tools/balance/`) are GUT scripts outside `res://tests`, so the normal suite never runs them. Each
reads a JSON config named by `BALANCE_CONFIG`; copy `tools/balance/example_tune.json` or `tools/balance/example_tier.json` and
set the fighter, fixture or faction, pilot, seeds and parameter sets or terms. `foe` picks the Starfuries it meets (`starfury_renegade` for an EarthForce fighter). Results print as `TUNE` or `TIER` lines and append
to `reports/balance/<id>_tune_results.txt` or `<id>_tier_results.txt` (or the config's `results`).

```
BALANCE_CONFIG=tools/balance/example_tune.json scripts/godot_lock.sh read -- .tools/godot/godot --headless --fixed-fps 60 \
    --path . -s addons/gut/gut_cmdln.gd -gtest=res://tools/balance/tune_fight.gd -gexit
BALANCE_CONFIG=tools/balance/example_tier.json scripts/godot_lock.sh read -- .tools/godot/godot --headless --fixed-fps 60 \
    --path . -s addons/gut/gut_cmdln.gd -gtest=res://tools/balance/tier_fit.gd -gexit
```

A `tune_fight` set scales the fighter's flight (`accel`, `turn`, `rate`, `retro`) and sets `hull`, `damage` and `linked` (its guns together or in turn); an empty set is the
spec as committed. A fight lasts at most `limit_s` sim seconds (300 for F1, 10 seeds). `tier_fit` runs six a side for 60 s (the
fits so far used seeds 101 to 106); pick the term whose wins and hit share are nearest full fidelity's. One 300 s F1 fight takes a few
minutes of wall time, so sweep a few sets at a time.

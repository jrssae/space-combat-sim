# M10 hull-task checklist

Milestone index: [M10](../m10-factions-and-capital-ships.md).

- The generator, from T01's description, registered through T61's catalogue.
- The faction style with low and high texture sets, after an A/B/C option sheet for the maintainer.
- The 90 % compare (Q10), scores in `docs/assets-capital.md`; big hulls also per-part sections, measured with T62's fix.
- Within its class budget (Q38); VRAM recorded.
- Python tests (AC6's list).
- A look sheet to `references/screenshots/M10-Txx <hull>/` in the main checkout; judging the look is (H).
- Guns and beams locked ahead off the middle line cross at the target's range (`docs/howto-capital-ship.md` section 5).
- Every open interior (bays, halls, hangars, docks) on the interior layer (Q68, T72): no sunlight inside, lit only by the
  interior's own lights, nothing visible through closed doors.
- The HUD's damage wireframe (Q74, T78): found at run time from the hull's mesh (a capital's far mesh, so a capital needs
  one); `tests/integration/test_hud_wires.gd` checks every catalogue hull has lines. Look at it at the panel's
  size, at 1920x1080 and 960x540: a hull whose far mesh gives a tangle brings a wire mesh of its large shapes
  (`tools/procgen/core/wire_mesh.py`, as the Primus does).
- The seam and plating defaults (Q69, T73): the hull's style and skin keep `Style`'s and `PanelMosaic`'s defaults (the
  Hyperion's seams, its near tile and its patches); a seam value is set only to differ on purpose. A new hull on an older,
  pinned style (`LEGACY_SEAMS`, `LEGACY_SKIN`, `styles/capital.pinned`) takes it at the default shares, never the pin.
- **Done when:** AC6 for the task's hulls and the maintainer has seen the look sheet.
- Once the hull is finalized (look approved, committed), it joins the ship line-up (T64): parked in its faction's row beside
  Babylon 5 in the ship comparison mission, set not to move, so the player can fly past it for scale and look.

On top of it:

- **Capital hulls (T21 to T37, T59, T60), one task each:** built on T05 (and T06 where organic); sections, hardpoints
  (T03's loadout), collision and chunks; its `ShipSpec` and weapon data; the look sheet from 50 m, 1 km, 10 km and
  100 km; a headless test that it spawns, flies, fights and dies by its plan. T21's rotating section is an
  `AnimatableBody3D` as the station's drum. T21 to T24 carry the renegades' marking (T02). T34 and T60 are among the largest (T52, the Explorer, at 6.1 km is the
  largest of all): check their jump points and far representations.
  T60 is built on T36's parts, with T04's Vorlon mechanics.
  T27: two variants (Q41). T28, T33, T34: hexagonal skin (Q45). T35: no jump points or gates, it shimmers (Q44).

## Task-family criteria

- **Faction fighters (T38 to T42):** the fighter pipeline (the generator as `raider_fighter`, not the capital framework),
  with T06's parts where organic; its `ShipSpec`, thruster layout, guns per T03, a pilot profile, break-up chunks. Done
  when a seeded fight against Starfuries also runs headless; its carriers launch it in T17.
  The Nial: hexagonal skin (Q45). **How to build one: `docs/howto-faction-fighter.md` (T91).**

- **Thunderbolt (T50):** the model only, as a fighter (generator, hardpoints, break-up chunks), on the Starfury's
  generator and style where they fit (`docs/assets-starfury.md`).

- **Big civilians (T51 to T56):** as the capital hulls, on T05: sections (cargo, fuel, habitat, engine, bridge),
  hardpoints for engines and lights and, where a mission needs them, docking and berths (set when it is planned: M24 for
  the mining transport, M45 for the Asimov liner). No weapons unless T01's notes say otherwise.
  T56's doors move (Q43).
- **Small craft (T57, T58):** M5's civilian pipeline (`docs/assets-civilian.md`), as the cargo pod (M7-T33): generator
  and style, hardpoints, `ShipSpec` (the Flyer's skin: Q45). The missions that need them wire them.
- **T57 done (2026-11-20).** `ea_shuttle` (18.64 m, 1 456 triangles) and `ea_atmo_shuttle` (25.59 m, 45.5 m across,
  3 074 triangles): `tools/procgen/assets/ea_shuttles.py`, `parts/ea_shuttle.py`, `parts/ea_atmo_shuttle.py`,
  `styles/ea_shuttle.py`; as built in `docs/assets-civilian.md`, "`ea_shuttle` and `ea_atmo_shuttle`". The 90 % compare
  (top, side, front IoU): 0.984, 0.984, 0.971 and 0.973, 0.974, 0.932, sizes within 1.2 %. The maintainer chose option C
  for both from the A/B/C sheets: the shuttle a worn dark grey with a green band and the number 03, the atmospheric
  shuttle the fleet's grey with one red band. Small craft by Q38's budgets: one 2 048 px atlas, 13.3 MB high and 3.3 MB
  low (a mip level down); about 13 and 14 MB of video memory measured. Hardpoints as the civilians', no turrets, plus
  `docking_ports[]` (the shuttle's stern hatch; none stands out on the atmospheric shuttle). `ShipSpec`s
  `assets/ships/ea_shuttle.tres` and `ea_atmo_shuttle.tres` (first numbers; M45 tunes the shuttle as a player ship) and
  one catalogue entry each.
  **A catalogue flag was added**: `random_pool: false` keeps a civilian out of the hulls random traffic, encounters and
  `random_civilian` spawns draw from (`ShipCatalog.civilian_types`), so older scenarios' seeded picks stay as they were
  and only a mission that names a shuttle places it; T58's craft should carry it too. `test_ship_catalog_recorded.gd`
  now holds the old types and look-sheet list as the leading part of today's (new hulls come after).
  Tests: `test_ea_shuttles.py` (56) and `tests/integration/test_ea_shuttles.gd` (3: import with the low set, flight,
  in play and break-up). Look sheets, option sheets and compare overlays: `references/screenshots/M10-T57 EA shuttles/`;
  judging the look is (H).
- **T58 stage 1 (2026-11-25), in progress.** `centauri_shuttle` (36 m, 52 m across, 1 794 triangles) and `minbari_flyer`
  (40 m by Q67, 18.5 m across, 7 596 triangles): `tools/procgen/assets/centauri_shuttle.py`, `assets/minbari_flyer.py`,
  `parts/centauri_shuttle.py`, `parts/minbari_flyer.py`, `styles/centauri_shuttle.py`, `styles/minbari_flyer.py`, through the
  shuttles' `build_craft`; option `look` (a, b, c) picks the surface. The 90 % compare (top, side, front IoU): 0.957, 0.959,
  0.925 and 0.941, 0.973, 0.913, sizes within 0.3 %. Small craft (Q38): one 2 048 px atlas, 13.3 / 3.3 MB; about 13 to 14 MB
  of video memory a look measured. The shuttle's skin is Q83's patches, the Flyer's the hexagonal grid (Q45) under long
  streaks. **The reference differs from T01's description**: the shuttle has no tail fin (the "fin" is the upswept wing tip
  seen from the side) and one large nozzle either side of the keel. Tests: `test_centauri_minbari_craft.py` (43). Option
  sheets, look sheets and compare overlays: `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/`. Stage 2
  (the chosen looks, collision checked against the surface, docking, `ShipSpec`s, catalogue entries with
  `random_pool: false`, the GUT test) follows the maintainer's choice.
- **T58 stage 2 (2026-11-25), in progress until the maintainer closes it.** The looks are the chosen ones (Q89 D2, Q90 P1).
  **Centauri shuttle (Q93):** reaction drive, plumes from its two main nozzles sized to them (`ShipSpec.main_plume_scale`, new:
  3.2), retros at the nose, no weapons, no `docking_ports`; the wing-tip RCS is gone and the side thrust sits on the outer face
  of each wing's root, the same on the Kestrel (`atmo_ports`). **Minbari Flyer (Q91, Q92):** `propulsion` gravitic, which on a
  small craft now means its main nozzles draw no plume (`ThrusterVisuals.main_plumes`; their lights still follow the thrust and
  the spindles' tails glow on the hull); its only thrusters that plume are on the bow blades, one firing forward from each
  blade's nose (the braking pair) and two firing inward from its intake pods; two forward plasma guns on the fuselage's lower
  bow (`assets/weapons/minbari_flyer_plasma.tres`, the Starfury's numbers, `minbari_flyer_plasma` in `loadouts.json`); 17.8 m/s²
  and 40/40/55 deg/s against a Starfury's 30 and 60/60/90. Collision checked against the surface and its gaps closed (28 and 35
  boxes). `ShipSpec`s `assets/ships/centauri_shuttle.tres` (87 t) and `minbari_flyer.tres` (73 t), first numbers (Q93 (7));
  catalogue civilians of `centauri` and `minbari` with `random_pool: false`, not yet `finalized`. As built:
  `docs/assets-civilian.md`, "`centauri_shuttle` and `minbari_flyer`". Tests on a staged copy with the native library built
  from it: Python `test_centauri_minbari_craft` 69 (with `test_ea_shuttles`, `test_capital_loadouts`, `test_faction_data`,
  `test_ea_craft_bay_clearance`, `test_seam_defaults`, `test_ea_work_ships`, `test_cli`, `test_budgets` 233 of 233;
  `test_ea_hyperion` 29); GUT `test_centauri_minbari_craft` 5 of 5, `test_ea_shuttles` 3, `test_ship_showcase` 4, the thruster
  files 61, the four `test_ship_catalog*` 29, and the weapon, faction, civilian, wing-fold and carrier-launch neighbours, 222 of
  222; compile check clean.
  In flight: `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/stage2/`. **For the maintainer:** whether the
  Flyer should fight (it is a `civilian` with the fleeing profile; its guns serve a mission's pilot or the player), whether its
  guns get modelled barrels, whether roll and heave want ports back on the shuttles (only side-thrust ports remain aft), and
  `finalized` with a place in the ship line-up.
- **T58 follow-up (2026-11-26, Q97), in progress until the maintainer closes it.** Stage 2's four questions are answered.
  **The Flyer fights back:** profile `civilian_armed` (`assets/ai/civilian_armed.tres`: the civilian's flight and flee range,
  `fires`, an attack weight, `fight_odds` 1, aggression 0.25). In the native brain (`brain_behaviours.rs`, `RetreatState::stands`)
  it runs first; after 8 s with an armed hostile inside its flee range that is still within half of it or hitting it, it turns on
  them when they are no more than `fight_odds`, none a capital or over three times its size, and its hull is above half; shaken
  off, the next chase starts with a run again. `fight_odds` is the profile's 20th packed number; 0 (every other profile) thinks
  as before, so the recordings in `tests/fixtures/` hold unchanged. **The Flyer's bow:** forward holes with dark insides in the
  gun pods, the blades' thruster pods and the inner pods (a rounded rectangle); 8 284 triangles; compare 0.941, 0.972, 0.912
  (the shuttle 0.958, 0.959, 0.926). The four blade pods fire forward and draw their side's braking thrust (an `rcs[]` port tagged
  `retro`; the pod's own retro nozzle then draws none); the inner pod is a vectored port (`"vector"`: 85° up and down, 80° inboard,
  20° outboard, where the blade stands) whose plume swings against the side and vertical thrust asked
  (`ThrusterGlowLevels.swing`, `ThrusterVisuals`). The guns sit in the gun pods' holes. Sideways thrust is now 0.433 MN.
  **Shuttles:** a port up and a port down on each wing root of the Centauri shuttle and the Kestrel, the root ports larger
  (`radius`). **In the game:** both `finalized` and parked in `ship_showcase` (row 1); a new catalogue flag `traffic_only`
  replaces their `random_pool: false`: they stay out of `ShipCatalog.civilian_types` (so older scenarios' seeded civilians and
  `test_ship_catalog_recorded.gd` are unchanged) and join `traffic_types(pools)` for a scenario whose encounter pools list them;
  `data/encounters/free_flight.json` pools two of each (79 pooled ships, was 75), so free flight's own seeded traffic draws do
  change, as asked. Not docking at Babylon 5, on the station's run they fly out to the gate as themselves
  (`StationTraffic.lane_event`). Neither is a player ship (there is no entry for them in any player line-up).
  Tests on a staged copy with the native library built from it: Python `test_centauri_minbari_craft` and `test_ea_shuttles` 129;
  cargo 417; GUT 299 of 299 in 31 files (the craft's 6, the thruster files 66, the four `test_ship_catalog*` 31, `test_ai_profile`,
  `test_brain_factory`, `test_encounter_plan`, `test_encounters`, `test_station_run` 10, `test_station_traffic`, the civilian
  files, and the parity files `test_brain_parity`, `test_brain_think_parity`, `test_flight_parity_fight`, `test_parity_fixture`,
  `test_weapon_rows_battle`, all against the committed recordings); compile check clean. Shots (GPU):
  `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/followup/`; how they look and how the Flyer fights is (H).
- **T58 bay docking (2026-11-26, Q99), in progress until the maintainer closes it.** Both craft land in Babylon 5's main
  docking bay. Catalogue: `docking: tunnel` beside `traffic_only`; `DockingPlan.tunnel_types()` leaves a `traffic_only` hull
  out unless the scenario's encounter pools list it (`tunnel_types(pools)`, `ShipCatalogData.docking_pool`), so the recorded
  lists and every older scenario's seeded docking hulls hold; `fits_tunnel` lets a named one dock anywhere. The console's
  `traffic dock` and `undock` take a hull's name, and `dock <type> show` starts it on the lane and puts the player beside
  the mouth (`info.md`). **Draws that change:** free flight only (it pools two of each): the run's docking and
  undocking hulls (`"traffic hull"`, now one of seven, was five) and a convoy's shuttle or Flyer, which flies in to the bay as
  itself instead of out to the gate; a convoy's other hulls and stand-ins draw from the catalogue's five as before.
  **Fold:** the shuttle's `fold_deg` 110 (was 72) with `station_bay`; `StationTraffic._fold_step` folds it from 400 m short of
  the mouth (`FOLD_IN_M`; the fold takes 4 s, the lane flies 20 m/s there), keeps it folded in the void, starts an undocking one
  folded and spreads it 120 m out (`FOLD_OUT_M`); a ship going back to its pool is spread. Collision follows the fold
  (`WingFoldNode`, T53). **Clearance** (`test_ea_craft_bay_clearance.py`, the wings' boxes turned by the data's angle): shuttle
  5.69 m level and centred, 3.59 m off by 2 m and 2 degrees (spread: 0.88 m and touching); Flyer 10.92 and 8.61 m. Folded, the
  wings' boxes are 1.40 m apart over the spine (the meshes' tips 1.5 m), 3.9 m above it; the wing meshes meet the hull only at
  their roots, as spread (the fat boxes of spans 2 and 3 overlap the louvres' box by 0.75 m, harmless inside one body). At
  115 degrees the wings would touch each other. **Other bays:** the Hyperion's shuttle bay (28 x 24 m mouth) never took it: the
  body alone is 30.0 m wide. The Asimov's hexagonal mouth passes the folded shuttle (30.5 x 15.3 m) with 3.2 m to spare
  (1.4 m at 72 degrees), but its two berths are the crew shuttle's and the Kestrel's (Q96). Tests on a staged copy:
  `tests/integration/test_station_visitors.gd` (4: each docks untouched and reaches the inside state, the shuttle folded at
  the mouth and all the way in; one coming out stays folded until its tail is out and spreads soon after; `dock show`) and
  `test_station_run.gd` (11: a convoy's visitors fly in as themselves; the run draws them only where pooled), with the
  station traffic, docking, liner, encounter, wing fold, craft and `test_ship_catalog*` files; Python
  `test_ea_craft_bay_clearance` 2. Shots (GPU, `forward_plus`, 140 fps):
  `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/b5bay/` (the shuttle folded on its approach and entering
  the bay, the Flyer likewise); how it looks is (H). **Found on the way:** `set settings.show_hud false` freezes the frame the
  console's `screenshot` saves (the shots keep the HUD); not T58's, for the maintainer to place.
- **Beams (2026-12-03, Q122), in progress until the maintainer closes it.** The Flyer (`minbari_flyer_plasma`) and the Nial
  (`nial_fusion`) fire green beam pulses instead of bolts: each shot an instant lance 1.5 km long, drawn for 0.1 s, at the
  bolts' rate, damage a shot and capacitor cost (the Flyer 10 every 0.125 s, the Nial 14 every 0.1 s converging at 800 m), so
  each hull's damage per second is unchanged. Both `.tres` gained `beam_kind` pulsed, `beam_range_m` 1500, `beam_on_s` 0.1,
  `beam_width_m` 0.12; the Flyer's colour is now the Nial's green and it carries `weapon_id` and `role` fighter. Not the capitals'
  emitter rows (they turn, charge and pick targets themselves): a lance reuses the hit resolver's hitscan projectile
  (`KIND_BEAM`, M4-T12), the player's as a `Projectile.fire_beam`, an AI ship's as a lance row from the cannon kernel
  (`ScsCannons.set_lance`), so it lands on the first hull along it through the bolts' damage rules; `BeamDraw` (the capitals'
  pulse batch) draws it riding with the ship and cut where it struck. The AI and the HUD lead with the lance's reach crossed in
  one tick (next to no lead) and a pilot never opens fire from beyond 1.5 km (its tactics say 1 800 m); the low-attention tier
  rolls with the same numbers. Other fighters, the brains and every parity recording are untouched. Architecture §22 ("Fighter
  lances"), `docs/assets-fighters.md`, `docs/assets-civilian.md`. Tests on a staged copy with its own native library:
  Rust 442 of 442 (two new in `bolt_kernels`), clippy clean in the touched files; compile check 1 231 scripts; GUT (`GUT_SLOW`) 792 tests over 87 weapon, bolt, hit, beam, AI, tier, parity and catalogue files: 787 passed (new: `test_weapon_lance` 7, `test_lance_fire` 6, the last with a Nial flown by its pilot: it fired from 1 445 m at most and landed 20 of 27 pulses on a still drone), 4 pending (GPU- or balance-gated), 2 failed and neither from this change: `test_beam_landing_parity` fails the same way (982 hits against 1 171) on a copy of HEAD alone, and `test_ship_catalog_doc` on the Omega's row, both reading the shared `assets/generated`, whose Omega is another session's uncommitted rebuild; on the final copy 380 tests over 38 of those files, 378 passed, 1 pending (balance-gated), the catalogue page's Omega row again. Shots (GPU): `references/screenshots/M10-T58 Minbari green beams/`. **(H):** how the pulses look and sound
  (the shot sound and the muzzle flash are still the pulse cannon's) and how the two hulls fight with them.

## Read first, for any M10 task

By grep: `docs/architecture.md` §14.7, §14.8 (capital ships, assets), §15.4, §15.7 (hull, destruction), §17.6, §17.11,
§17.13, §17.14 (native core, tier, hulks), §17.18 (meshes), §18.10 (turret rows), §18.11 (big hulls for the AI), §18.19 (target
menu), §18.30 (textures), §19.9, §19.10, §19.16, §19.18 (far ships, jump points, strike carrier) and §20 (collision, section
damage); `docs/roadmap.md` (L10, L11); `docs/design-references.md`, `docs/assets-capital.md`, `docs/assets-civilian.md`.

# Architecture: Factions and capital ships

## 22. Factions and capital ships (M10)

M10 as it is built (tasks in `docs/milestones/m10-factions-and-capital-ships.md`, design D12.1 to D12.11 there). Each part goes in
here when its task lands; until then the milestone file's design section is the plan.

### §22.1 The capital asset framework (D12.1; T05)

```
tools/procgen/parts/capital.py           Module: a part, its convex collision shapes and its hardpoints in one frame; twins, mounts
tools/procgen/parts/capital_*.py         the library: hull, weapons, bays, engines, fittings (rotating sections, antennae, lamps)
tools/procgen/styles/capital.py          CapitalStyle: a faction's paint and its skin (PanelMosaic, HexGrid for Q45, Seamless for Q46)
tools/procgen/core/capital.py            Section, PieceSpec, CapitalSpec; problems (the checks); build (the writer)
tools/procgen/core/budgets.py            the class budgets (Q38): triangles, and a texture set's memory at high and at low
tools/procgen/assets/capital_test_cruiser.py   the test hull, for T07 and as the worked example
scripts/class_budget_probe.sh            the GPU test behind the budgets (a fleet of stand-in hulls at their ceilings)
```

- **One generator per hull, composed of modules.** A library part returns a `Module`, so a turret's mesh, its collision and its
  mount move together and cannot disagree; the generator places modules, names each one's damage section and hands a
  `CapitalSpec` to `capital.build`. Starboard modules and `..._r` sections get their port twins. Organic bodies (T06) join as
  modules through `capital.module`.
- **Sections are whole modules** (`manifest.sections[]`: kind, hull share, hardpoints held, blast energy for a reactor, magazine or
  fuel section). So a section's break-up chunk is cut on its modules' boundaries from its piece's mesh, and its collision is one
  entry of `manifest.collision.pieces` from M7's builder (§20.7): a chunk keeps its collision, and a hit names its section.
- **Pieces** as the station's (§20.7): the hull, and one piece per rotating section with a pivot, an axis and a spin, its mesh and
  collision in its own frame (the game turns it as an `AnimatableBody3D`, T07). `manifest.mesh` is the hull piece's, so
  `MeshAssets.for_asset` and `RenderPiece` draw a capital with no new code.
- **Two texel tiers** (M7's D72): a piece's own atlas for paint, frames and plating, and one shared 16 m tile laid triplanar in
  the mesh's space (`world_detail`, `MeshAssets.apply_world_detail`), so a 1 to 3 km hull reads from 50 m.
- **Two texture sets** (Q38): high at the atlas's size; low one mip level down (every map half as wide, the glow map too, and the
  major seams alone), about a quarter of the memory. A set names the maps it replaces and `MeshAssets.map_file` picks by
  `settings.texture_detail`; the standard hull material now takes the glow map from the set as well.
- **Hardpoints** (`hardpoints.json`): the ships' contract, plus `weapons` (turret, beam, interceptor, missile, mine), `bays` (a
  craft's start pose and way out), `engines` (thrust direction and share), `rotors` and `lights`, each naming its section, so a
  section lost takes what it holds (D12.5).
- **Budgets by class** (fighter, small craft, cruiser, capital, dreadnought): triangles and both texture sets' memory, in
  `docs/assets-capital/shared.md` ("Class budgets"), which the Python tests read. On the RX 6950 XT a fleet of 96 hulls at their ceilings
  drew in 0.6 to 0.8 ms of GPU time at 1920x1080 (1.9 ms with no level of detail, 4.5 million triangles) and held 1.1 GB of
  textures at high: texture memory binds, not triangles.
- The contract in full, the test hull and the GPU test's numbers are in `docs/assets-capital.md` ("Capital framework", "Class
  budgets"). Tests: `test_capital_parts`, `test_capital_style`, `test_capital_framework`, `test_budgets`,
  `test_capital_test_cruiser` (Python); `test_capital_framework_asset.gd` (the hull loads, both sets).

### §22.2 Capital ships in the game (D12.4; T07)

```
src/capital/capital_body.gd        CapitalBody (RigidBody3D): what every capital shares (no damping, Targetable, Damageable, side,
                                   jump drive, tier hand-over); CapitalStandin (bench, until T45) and CapitalShip extend it
src/capital/capital_ship.gd        CapitalShip: a catalogue capital built from its spec and manifest (T05's framework)
src/capital/capital_rotor.gd       CapitalRotor (AnimatableBody3D): one rotating section, turned about its pivot each tick
src/capital/capital_flight.gd      CapitalFlight (World child, priority -1): every capital through ScsFlightStep in one call
native/src/capital_helm.rs         the helm (M10-T16, Q70; T07's GDScript CapitalHelm before): heading, velocity and top to a command (§22.10)
src/capital/capital_propulsion.gd  CapitalPropulsion, pure: the engines as the step's nozzles; the gravitic flight spec (Q51)
src/capital/capital_sections.gd    CapitalSections, pure: the collision pieces as sections per body; a point named by its section
src/capital/capital_damage.gd      CapitalDamage, pure: damage by section (T08, D12.5): states, mounts, engines, bays, power
src/capital/capital_section.gd     CapitalSection, pure: one section's points, state and what it holds
src/capital/capital_mount.gd       CapitalMount, pure: one weapon mount's own points and reach
src/capital/capital_console.gd     the `capital` provider and command
src/capital/hulk_stages.gd         HulkStages, pure: a disabled hull's wind-down (T10, §22.5)
src/capital/hulk_roster.gd         HulkRoster, pure: the hulks kept, oldest first, and the cap (T10)
src/capital/capital_hulk_lights.gd CapitalHulkLights: one disabled ship's own glow materials, dimmed (T10)
```

- **The body.** `CapitalShip.create(type, faction, name, velocity)` reads the catalogue entry (`role: capital`, its
  `capital_class`), the `ShipSpec` and the manifest: mass and inertia from the spec, the centre of mass from the hardpoints, no
  damping (`DAMP_MODE_REPLACE`), the hull piece's sections as `CollisionShape3D`s on the one body (Jolt's compound), drawn as
  the hull piece (`RenderPiece`). `Targetable` of kind capital, heard as far as its class broadcasts (`CapitalData`,
  Q51: cruiser 200 km, capital 500 km, dreadnought 1 000 km); its hull points are its sections' (T08, below).
- **Flight.** The hardpoints' `engines[]` become the step's mains with a stand-in retro at each main's place, pointing the other
  way (`CapitalPropulsion.layout`; an engine on the centre line counts on both sides). A `reaction` spec flies as written: its
  `pod_retro_thrust` is its retros (0: none, and the helm flips it: it turns toward the change, burns, turns back once it
  is met; under 3 m/s it coasts rather than turning). A `gravitic` spec flies a copy whose retros and RCS give
  `gravitic_fraction` of the forward thrust, so the helm pushes along every axis with the bow held. `CapitalFlight` packs each
  ship's helm command and calls `step_core` once a tick on its own `ScsFlightStep` (the fighters' slots and parity recordings
  untouched); forces are re-applied every tick, the core adds the frame's pull. The helm's turns are paced to what the torque can
  stop. Its `capital` brain steers the helm (M10-T16, §22.10) until `set_course` gives it orders; every helm is worked out
  natively in one call a tick (`ScsSimCore.capital_helm_commands`) and `CapitalFlight` shapes only a disabled hull's command.
- **Rotating sections.** Each rotating piece is a `CapitalRotor`: a kinematic body under the capital but placed by script
  (`top_level`), aimed one tick ahead of the hull (its velocity and spin) so the two move together through Jolt's step, its
  collision the piece's sections in its own frame, no collision with its own hull. Its picture turns on a pivot under the hull,
  interpolated each frame. A rebase or the tier's return puts it beside the hull as a teleport (static, placed, kinematic again),
  as the station's drum. Its `Damageable` shares the capital's hull points and passes its signals on. Its break-up chunk draws
  with its own piece's maps (`MeshAssets.chunk_mesh`'s `piece`).
- **Hit volumes in the core.** The hull's and each rotor's section volumes, with the convex hulls they are fitted to, are the
  bodies' surfaces (`ScsSimCore.set_surface`, §20.1; the rotor named by its hull): the hit sweep lands bolts on the shape Jolt
  collides with, the fire lane and avoidance go round it, the brains range to it. A bolt's hit is named by the section of the
  volume the core's sweep entered first (`hit_bolts` returns it per pair, T08; `HitInfo.volume`), a ram's by its point
  (`CapitalSections.section_at`); `section_hit` says which.
- **Damage by what is hit (T08, D12.5, Q53; T65, Q72).** No armour: each section holds its `hull_share` of the hull's points,
  and the `Damageable`'s `hit_router` (the hull's and each rotor's) sends every hit to `CapitalDamage`. Only the part hit takes
  it: a live weapon mount within reach (10 m, or its barrel's length), an engine's nozzle or a bay's mouth (`CapitalPart`, their
  own points: `mount_hit_points`, `engine_hit_points`, `bay_hit_points`), or the bridge or reactor section itself, takes the full
  damage and the hull's total `subsystem_hull_share` (half) of it; any other hit lowers the section it lands in and the total; a
  lost section's hits go to the total alone. A section at 0 is lost (`disabled`) with what its hardpoints name. A magazine, fuel
  or reactor section at 0 blows (`destroyed`, a hulk or not), and the hull goes with it, so the destruction director takes
  the death; below half its points a reactor gives half power. The bridge at 0, a reactor at or below `reactor_shutdown_at`
  (10 %, Q78: its shut-down) or the total below `hulk_below` (10 %) makes a hulk with no power (`has_power`: nothing fires,
  launches or docks, and a docking under way aborts: `CarrierDock` lets a returning fighter go; its lights and bay lamps go out;
  §22.5), and a Vorlon or Shadow hull explodes instead (`CapitalData.never_hulk`). The rules are `section_damage` in the same file; a station takes
  the same (`StationDamage`, §20.1 "Babylon 5's damage"). Effects: an engine lost or a power stage refits the drive
  (`CapitalPropulsion.live_layout`: the live engines' nozzles at their thrust as built, an engine left alone on one side listed
  on both, scaled by the power); `mount_works`, `bay_works`, `damage.fire_rate()`, `damage.is_disabled` (the one source of
  disabled status) and the signals `section_changed`, `mount_lost`, `part_lost`, `disabled`, `blew` are what T09 to T18 build
  on. All of it runs per event in GDScript (about 6 us a hit); the native change is the sweep's volume column.
- **The tier.** A capital beyond the radius is a capital row (§17.14) holding `cruise_velocity`, the velocity its helm holds;
  parked, hull and rotors leave Jolt and the flight step; promoted, it comes back where its row is with the rotors placed.
- **Jump points.** `can_open_jump_point` per hull type (Q22; the test cruiser can, as a test hull); `open_own_point(pool)` opens
  a point at its `jump_point` anchor, sized for its anchor's mouth, held by it (hold range a length past the anchor) and
  collapsing as M6-T23 says; its drive recharges by class (`CapitalData`).
- **Per tick and per event.** Native: the helm (M10-T16), the flight step, the surfaces, the rams. GDScript per tick and per
  capital: the rotors' placing, the wind-down and the flight's packing.
- **Console.** Command `capital [info|list|spawn|helm|jump|focus|sections|damage]`, provider `capital` (`info.md`).
- **Tests.** `test_capital_propulsion`, `test_capital_helm`, `test_capital_sections` (unit); `test_capital_ship` (the main
  scene: the body and damping, both drives flown natively, a flip, a rebase, the tier hand-over, a ram on the bow, a held point,
  the console); `test_capital_damage` (unit, per section kind; and on the Omega: bolts named by the swept volume, engines and
  reactor lost, a drifting hulk, the magazine blowing, the console).
- **Known gaps.** A rotor is kinematic, so as heavy as the world to Jolt: a capital ramming another's rotor is stopped as by a
  wall, and a ram on a rotor takes the rotor's motion but not its skin's own turn (a few m/s at the test hull). The tier's
  capital law caps at 2 m/s^2 whatever the hull. Engines with unequal shares fly as equal until the step takes a thrust per
  nozzle. The raider strike carrier still rides `CapitalStandin`.

### §22.3 Organic hulls and the sheen layer (D12.2; T06)

```
tools/procgen/core/sdf.py, isosurface.py, decimate.py   fields, their mesher (marching cubes, sparse) and the thinning to a budget
tools/procgen/core/sweep.py                             paths with frames; limbs written directly along them
tools/procgen/core/organic.py                           one body cut into a module per section; convex collision for organic shapes
tools/procgen/parts/organic.py, organic_petal.py        lobes, pods, limb roots, claws, legs, tendrils, ribs; petals that morph
tools/procgen/core/sheen.py, styles/organic.py          the sheen layer's numbers; the Vorlon, Shadow and hexagonal looks
assets/shaders/hull_sheen_layer.gdshaderinc             the layer; hull_organic.gdshader includes it
src/rendering/hull_sheen_material.gd                    HullSheenMaterial
```

- **Bodies are fields.** An organic hull's body is a signed distance field melted from parts, meshed once (watertight by
  construction, deterministic) and thinned to its class's triangles; limbs are swept directly. It then goes through T05's
  framework unchanged: `organic.sectioned` cuts the one mesh into a module per damage section, so sections, chunks,
  collision per section and hardpoints are the capital contract's (§22.1). No generic model builder (Q40): a hull is still a
  hand-written generator, now with organic parts.
- **One skin across the cuts.** `Mesh` may carry its builder's normals (`vertex_normal`, the field's); the sections share
  their cut's vertices and normals, so the hull draws seamless (Q46) and only shows a cut when a section breaks away.
- **Collision** stays M7's convex pieces (§20.7): fitted per body part, with points inside the body, cut further only where
  a hull would bridge a hollow. The test hull: 94 shapes, the skin and the collision within about 3 m of each other.
- **The sheen is a layer, not a bake.** A surface whose manifest entry has a `sheen` draws with `HullSheenMaterial`: the
  four maps and the detail tile as the standard material draws them, and one shader include over them (iridescence from nine
  spherical-harmonic coefficients, a mottling or cell pattern in the hull's own space, ridges and liquid pools, a glow). Its
  numbers are a style's (`core/sheen.Sheen`), one uniform each. `MeshAssets.paint_material` picks the material, so every
  loader (ships, pieces, chunks) gets it; `settings.texture_detail` and `settings.hull_sheen` work as on any hull.
- **Time in the shader is a visual only.** The Vorlons' swelling mottling and the Shadows' rippling pools read the shader's
  `TIME`; nothing in gameplay does.
- **A second colouring per ship** (the red-based Vorlons, a fifth of them): an instance uniform (`skin_variant`) on the
  ship's drawn pieces, chosen by `HullSheenMaterial.variant_for` from a seeded hash of the ship's own name, never a shared
  generator, so it is the same in every run and with any thread count. `CapitalShip.skin_variant` holds it; chunks and
  pooled fighters take it when their tasks land.
- **Looks per hull.** Vorlon and Shadow are one sheen each; the hexagonal hulls (Minbari, Interstellar Alliance) share a
  sheen and differ by a colour set a hull (`HexColours`, handed by the hull task). The contract, the numbers and the looks
  are in `docs/assets-capital.md` ("Organic hulls and the sheen layer"). Tests: `test_sdf`, `test_organic_parts`,
  `test_sheen`, `test_organic_test_hull` (Python); `test_organic_test_hull_asset.gd`.

### §22.4 The blast model (D12.6; T09)

```
native/src/blast_kernels.rs   the reach, engine-free: the hulls a blast touches and each one's nearest hit volume
native/src/blast_rows.rs      ScsSimCore.blast_reach, its shell on the core (the rows of the tick's sync, the sweep's order)
native/src/damage_store/blasts.rs  the landing's maths, engine-free (M10-T76): falloff, damage, push, a fighter's nearest
                              hit volume, each ship once by its nearest piece
native/src/blast_batch.rs     ScsBlastBatch (M10-T76): the queue of blasts and the minefields' landings, landed in one batch
                              on the damage store with the pushes; GDScript gets the events once each
src/combat/blast_spec.gd      BlastSpec, pure: one blast's d0, radius and impulse; the falloff, the damage, the push, the energy
src/combat/blast_table.gd     BlastTable: the rows of data/capitals/capitals.json `blasts`; a death's blast by class and cargo
src/combat/blast_resolver.gd  BlastResolver: queues blasts, drives the batch, answers its events (kills, mines), readouts
```

- **One curve for every explosion.** A blast has a centre damage `d0`, a radius `R` and an impulse `I0`. A hull whose
  nearest hit volume lies `d` from the centre takes `d0 x f(d)` and gains `dv = I0 x f(d) x A / m` away from the centre (`A`
  the mean face area of its box, `m` its mass; capped at 50 m/s), with `f(d) = (1 - (d/R)^2)^2`: 1 at the centre or inside
  the hull, 0 at the radius and beyond, smooth at the rim. A blast's energy, what the far flashes read, is `5e6 J x d0`;
  `ExplosionLod.FLASH_S_PER_CBRT_J` was refitted so a Starfury's flash lasts as long as before.
- **The table** (T03, Q53; `docs/assets-capital.md`, "Sections, mounts and blasts") is `blasts` in
  `data/capitals/capitals.json`: `sources` (the deaths of raiders, fighters, heavy fighters, small craft and civilians;
  missiles, torpedoes, the three mines), and `sections`, a `[d0, R]` per explosive kind (magazine, fuel, reactor) and an
  impulse per blast class (cruiser, capital, dreadnought, and the ancients' T04 placeholder). A capital's class is its
  side's own row (`factions`: Shadows and Vorlons), else its loadout's class (`data/capitals/loadouts.json`), else its
  catalogue class (`classes` maps destroyer and carrier to capital, the strike carrier to cruiser). A pooled hull's death is
  `hulls` (the raider, the Thunderbolt as a heavy fighter), else a small craft's when the loadouts say so, else `by_role`; a
  hull in `cargo` (the Saturn tankers: fuel) is scaled by `cargo_scale`. The manifests' `sections[].blast_energy_j` is no
  longer read.
- **A capital's blast scales with its size and its power** (maintainer, after T09). The class rows are the blasts of a
  reference hull (cruiser: the test cruiser, 20000 hull points; capital: the Omega, 30000; dreadnought: 45000). A hull's death
  is its class row times `k = (hull / reference)^2 x damage_scale^0.5` (`hull` and `damage_scale`, the power ladder of Q54, from
  `data/capitals/loadouts.json`), its radius and impulse times `sqrt(k)` (`blasts.scaling`; `BlastTable.hull_scale`). A stand-in
  with no type id scales as the hull `blasts.stand_ins` names; a faction row (the ancients) is not scaled, and fighter, small
  craft and civilian rows, the Thunderbolt's heavy-fighter row and the tankers' fuel multipliers stay as they are. Reactor blasts
  that result (a launched raider dies within the "kills a raider" range; a Starfury, 300 hull points, within its own):

  | hull | hull pts | power | k | d0 | radius | kills a raider to | kills a Starfury to |
  |---|---|---|---|---|---|---|---|
  | raider_strike_carrier | 10000 | 1.0 | 0.25 | 450 | 500 m | 400 m | 210 m |
  | capital_test_cruiser | 20000 | 1.0 | 1.0 | 1800 | 1000 m | 900 m | 770 m |
  | ea_hyperion | 17000 | 0.71 | 0.27 | 1220 | 1300 m | 1150 m | 920 m |
  | ea_omega | 30000 | 1.0 | 1.0 | 4500 | 2500 m | 2350 m | 2150 m |
  | ea_nova | 36000 | 1.0 | 0.64 | 4800 | 2800 m | 2640 m | 2430 m |
  | ea_warlock (for scale) | 45000 | 1.48 | 1.22 | 9120 | 3860 m | 3700 m | 3490 m |

  Civilians keep `civilian_death` (400 at the centre, 300 m; the tankers 600 at 375 m).
- **Who blows.** Every death through `DestructionDirector`: a pooled hull's (and the player's) from where its explosion
  starts; a capital's with the row of the section that blew (its first reactor's for a console kill or a stand-in), from that
  section's centre. A missile's warhead (`HitResolver`, `MissileStandin`'s projectiles) blasts where it struck, on top of the
  impact, with the missile's shooter on its hits. The mines keep their flat damage until M10-T15 moves them onto this model
  (their flash already reads the table's `mine_prox` energy). The console's `blast` sets one off ahead of the player.
- **Landing (native since M10-T76, Q70).** `BlastResolver.set_off(spec, centre, faction, shooter)` queues the blast on the
  native batch (`ScsBlastBatch`, one a process, on `DamageStore.store`) and, unless a landing is under way, drives it. For each
  blast in order the batch first sets off the mines it reaches (each field's `in_blast`; they wait in their rows for the
  field's landing), then takes the core's reach (`blast_kernels::reach`: near hulls then tier rows, skipping hulls out of play
  and ships sheltered in a station; a big hull measured to its surface's nearest volume, which names the volume, any other
  hull to its bounding sphere), keeps the hulls a blast can hurt (in play or a tier row, not destroyed), measures a hull without
  a surface to its own hit volumes (`damage_store::blasts::nearest_on`, `HitShape.nearest_point` op for op), keeps one piece per
  owner (a rotor answers for its ship), and lands each hull in that order: `d0 x f(d)` through the store (`landing::land_more`
  with `Ctx.blast`: cause `blast`, the nearest volume naming a capital's section, the station by section and grid mount, a
  fighter's silhouette zone; god mode as for any hit), then the push on the body (`linear_velocity`; a rotor's on its capital;
  a frozen or kinematic body is not pushed) or on the tier row. Friend and foe alike. A death's blast has no shooter (no kill
  credit, no one for a brain to answer). Each damaged ship hears of a batch's blast hits once, as a `HitSummary` (cause
  `blast`, Q94); a `hit_taken` and a `damaged` a hit are gone for blasts.
- **Chains in the tick.** A hit that kills, or raises a damage event, ends a batch: GDScript takes the writes, replays the
  events, emits the summaries and the kill's `destroyed` (a `HitInfo` as before), the director sets off the dead hull's blast
  (queued behind the ones being landed), and the next `run` pushes the killed hull and lands the rest, so a chain is never
  recursive and lands in the order set off, as the GDScript landing did. A minefield's landing at the end of its step
  (`BlastResolver.land_field`) runs in the batch too: each mine waiting goes off, its blast lands with every death it causes
  before the next mine, and a mine a blast reaches joins the same loop, so a field goes off as one chain; each mine that went
  off comes back to its field once (`MineField.went_off`: counted, drawn, out of the rows, `detonated`). A hull the batch has no
  landing for, or a capital volume with no section, is landed in GDScript through `apply_hit` (the old path, 0 in the
  recordings). Tests read the batch's native hit log (`BlastResolver.set_hit_log`, `hit_log`) or `BlastHits` (the summaries).
- **Threads.** Everything runs on the main thread from the rows of the tick's sync, so 1 and 6 threads land the same blasts
  bit for bit (`test_blast_threads`, `test_blast_landing_parity` with one thread, six and the `delayed` step). Nothing runs
  per tick: the cost is per blast. Before T76 (T09, the seeded battle, debug build): 170 to 220 us a blast with two to three
  hulls hurt and mostly killed, of which the core's walk 8 to 13 us; the rest GDScript. After T76 the batch's own share is
  about 5 us a hull hurt; what stays GDScript is per damaged ship (its summary's listeners, about 9 us, and its copy's write)
  and per event (a death's effects, a mine's drawing): numbers in the T76 Done notes.
- **Console.** Command `blast [source] [ahead_m]`, provider `blasts` (`info.md`).
- **Tests.** `test_blast_model` (unit: the curve pinned, the push and its cap, the energy, the table's rows, classes, roles
  and cargo, D12.6's three checks, the nearest point); `test_blasts` (the main scene: a death's falloff and push and nothing past
  its radius, a chain in the same tick, an Omega's magazine from its section, a blast on a capital's nearest section, a tier
  row hurt and pushed, a missile's warhead, the console); `test_blast_threads` (1 vs 6 threads); Rust `blast_kernels::tests`
  (spheres, surfaces, a turned hull, flags and order). M10-T76: `test_blast_landing_parity` (the recording from the GDScript
  landing, bit for bit: fighters, an Omega by section, Babylon 5, a 100-mine chain; 1 and 6 threads, `delayed`),
  `test_blast_batch` (unit: the shapes' numbers, a blast with no core) and Rust `damage_store::blasts::tests`.
- **Known gaps.** Blasts do not see through or around hulls: a hull behind another takes the same blast. (A dead capital's
  unblown magazines, fuel and reactor blow in its staged break-up since M10-T11, §22.13.)

### §22.5 Disabled hulks (D12.7; T10)

```
src/capital/hulk_stages.gd          HulkStages, pure: the stages, the drive's and the lights' share, the command shaped by stage
src/capital/hulk_roster.gd          HulkRoster, pure: the hulks kept, oldest first; the ones past the cap
src/capital/capital_hulk_lights.gd  CapitalHulkLights: a disabled ship's glowing surfaces on materials of its own, dimmed
src/capital/capital_ship.gd         the wind-down wired in: flight_command, flight_assist, advance_hulk, is_hulk, settle_as_hulk, scuttle
src/capital/capital_flight.gd       advances each disabled ship's wind-down before its command; keeps the roster of hulks
src/ai/tier_director.gd             a disabled capital demoted as a hulk row; mark_hulk for one disabled in the tier
```

- **Staged loss** (`HulkStages`, numbers in `data/capitals/capitals.json` `hulks`). A capital is disabled when its power or its
  control is gone (D12.5, §22.2). From that tick: **power** goes at once (`mount_works` and `bay_works` false, so it stops
  fighting; its lights die over `lights_fade_s`, 3 s, stuttering); the helm still steers on its last orders with what the drive has
  left. **Control** goes at `control_loss_s` (2 s): no steering, no thrusters, the assist off; the mains hold the setting the helm
  last gave. **Thrust**: the drive's share falls evenly from 1 at the loss to 0 at `cold_s` (6 s), scaling the command (the drive
  keeps the power it had before the loss until then, `_power_for_drive`); cold, the drive is refitted to no thrust and the hull
  drifts on its last motion and tumble with no force, the pull aside (it stays in the flight step with an empty command, so the
  core's pull still acts; zero damping as every body). Its brain is released: `set_course` is ignored from the loss.
- **Still in play.** It stays `Targetable` (kind capital) and its sections take hits as before, so a magazine or fuel section at
  0, or its reactor at 0, blows it up later through the destruction director (D12.8's break-up is T11's). A jump point it
  held collapses (`JumpCapability.is_disabled` reads `CapitalBody.is_hulk`; M6-T23's rule).
- **The lights.** On the loss its hull's and rotors' glowing surfaces (a `StandardMaterial3D` with emission, a shader with
  `emission_energy` or the sheen's `glow_energy`) get copies of their materials as surface overrides, and `_process` sets their
  strength to the stage's lights level while it changes; whole again (`Damageable.restore`), the shared materials come back. The
  copies do not follow a later `texture_detail` change, and a hulk drawn as a far hull in the tier (`FarHulls`) shares the lit mesh.
- **Rows.** In the low-attention tier it is a `FLAG_HULK` row (§17.14): no force, no brain, never removed for being idle, its cruise
  ignored, the pull still on it. A hulk demoted goes cold at once (`settle_as_hulk`); one disabled while in the tier has its row
  marked (`TierDirector.mark_hulk`) and goes cold; promoted, its own damage keeps it a hulk. The drift is native already (Jolt near,
  the tier's integrator far); T10 adds no native code, only a Rust test that a capital hulk row ignores its cruise.
- **No cap, scuttling, ancients (maintainer, 2026-11-21).** Hulks are not capped: one stays until it is destroyed
  (`CapitalFlight.hulks`, `HulkRoster`, only a list). `CapitalShip.scuttle()` (console `capital scuttle`) is the crew's order for
  the AI and the missions: silent, no blast and no explosion, the ship disabled with every section whole (`CapitalDamage.scuttle`),
  so it stops firing and winds down into a hulk. A hulk destroyed later blasts as any ship of its kind does (§22.4's table; no
  special scuttle blast). Vorlon and Shadow ships never become hulks (`data/capitals/capitals.json` `hulks.never_hulk`, factions
  and hulls; `CapitalData.never_hulk`): disabled, or ordered to scuttle, they explode at once (cause `no_hulk`, deferred a frame
  out of the hit that disabled them).
- **Threads and cost.** All of it is per event or per disabled ship on the main thread; the rows it changes are the ones a body
  or a tier row already gives, so 1 and 6 threads give the same rows (`test_hulk_threads`). Per capital per tick in GDScript (debug
  build): about 0.9 us more while live (two calls beside the helm's 2.7 us), about 2 us more while winding down, and less than
  before once cold (no helm).
- **Console.** `capital disable` (shuts the focused ship's reactors down), `capital scuttle`, `capital hulks`; provider fields `hulk` and
  `hulks` (`info.md`).
- **Tests.** `test_hulk_stages` (unit: the file's numbers, the stages in order, the drive's even wind-down and steering only with
  control, the lights' stutter and fade, finish and reset, the roster, the ancients' flag, the Omega's turn rate); `test_capital_hulks` (the main scene, on the Omega:
  the stages and the cold drift, still a target that blows on its magazine, the lights out beside a lit sister and back whole, a
  held point collapsing, a hulk row ignoring its cruise and coming back a hulk, one disabled in the tier, a silent scuttle with
  no cap, a destroyed hulk's class blast, a Vorlon exploding instead, the console); `test_hulk_threads` (1 vs 6 threads beside the seeded battle); `test_capital_damage` (the reactor's loss now winds
  down before it drifts); Rust `tier::tests` (a capital hulk row drifts and falls, its cruise ignored).
- **Known gaps.** Fighters have no sections, so nothing disables one yet (a `Ship.hulk` row and promotion exist since M4). A near
  hulk's body row carries no `FLAG_HULK` (only tier rows do), so a near brain still sees it as a ship. A hulk demoted mid-wind-down
  skips the rest of its few seconds of thrust.

### §22.6 Beams (D12.9; T12)

```
native/src/beam_kernels.rs   the emitters, engine-free: cycle (charge, fire, cool), target pick, the turn, the line to the first hull
native/src/beam_rows.rs      ScsBeamRows, the shell: emitters added and removed per ship, works and rate, orders, one step a tick
src/capital/beam_mounts.gd   BeamMounts, pure: a hull's beam mounts with their WeaponSpec, arc and damage scale, packed for the rows
src/capital/capital_beams.gd CapitalBeams: joins each CapitalShip's emitters, steps the rows, lands the hits, hands the lines over
src/capital/beam_console.gd  the `beam` command and the `beams` provider
src/weapons/beam_draw.gd     BeamDraw: one multimesh per kind (pulsed, sustained), visual only
assets/shaders/beam.gdshader the tube: additive, bright where it faces the eye
assets/weapons/<id>.tres     a WeaponSpec per capital beam weapon of data/capitals/loadouts.json (20; fighter beams wait for T04)
```

- **Kinds** (T03, Q53; `docs/assets-capital.md`, "Kinds and base numbers"). A **pulsed** beam lands `damage` once on the first hull
  on its line (a twin array's barrels as one pulse); a **sustained** beam stays on for `beam_on_s` and lands `beam_dps x delta` each
  tick on the first hull under its line. Each emitter charges (`beam_charge_s`: 0.5 s pulsed, 1 s sustained, placeholders), fires,
  and is ready again `shot_interval_s` (the cycle) after a pulse, or the cycle less its time on after a sustained beam ends; a lower
  rate of fire (`CapitalDamage.fire_rate()`, half with the bridge lost) stretches the cooldown. The `WeaponSpec`'s new groups:
  `weapon_id`, `role`, `weapon_trait` (Capital) and `beam_kind`, `beam_dps`, `beam_on_s`, `beam_charge_s`, `beam_range_m`,
  `beam_width_m` (Beam); the turn is `turret_traverse_deg_s` (4 deg/s pulsed, 3 deg/s sustained), the colour `bolt_color`.
- **Mounts.** `BeamMounts` reads the hull's `hardpoints.json` `weapons[]` of kind `beam`: the place and `forward` in the body frame
  (rotating pieces at rest), the arc's half angle from the mount's `arc_deg`, else half the weapon's `arc_deg` in the loadouts, else a
  hemisphere. An anti-capital weapon's damage is multiplied by the hull's `damage_scale` (Q54). The Omega's six `ea_sweep_beam`s: two
  fore and four aft hemispheres.
- **Aim and pick.** An emitter's aim is a unit vector in its ship's frame, turned toward its target at its turn rate (resting forward
  with none; a sustained beam that loses its target holds its line for the rest of its time on), so a beam sweeps after a crossing
  target. It fires once its aim is within half a degree of the target's centre (or the angle half the target's size subtends). It
  holds its ship's order (`CapitalBeams.set_order`, the `capital` brain's target from T16) when that bears, else picks the nearest
  hostile capital, else the nearest hostile ship, in range and inside the mount's arc, every 15 ticks while it has none (staggered by
  emitter). Hostility is by what its ship perceives (`rows::seen_ix`, so a disguised renegade is left alone until it is revealed),
  from a table by the core's faction indices kept in step with `Factions`. Only a row with a target marker is a target: a hull-only
  piece (a capital's rotor) still stops a line.
- **The line.** From the emitter along its aim to its range, over the core's hulls in the sweep's order (near hulls, then tier rows):
  a big hull is met on its surface volumes (`surface::sweep` on the part of the line inside its bounding sphere; the volume names the
  section, as a bolt's does), any other on 0.7 of its bounding sphere; its own ship's bodies (hull and rotors) never stop it; mines
  and sheltered ships do not. `surface::sweep` now skips a volume the segment cannot reach before the best entry so far (same answers,
  about a third less work on a long line along a hull).
- **Landing** (`CapitalBeams`, main thread, priority 195: after the flight, before the hit resolver). The step's hits land in one
  native batch on the damage store (M10-T75, §15.4 "The beams' batch"): in the step's order, cause `beam`, a capital's on its
  surface volume's section; friend or foe stops the line, but only a hull a bolt of the shooter's side could hurt takes damage
  (friendly fire); the turrets' attacker memory and the disguise (a renegade's beam on Earth Alliance gives it away) as for a
  bolt. Each damaged ship gets one `HitSummary` a tick (`Damageable.hits_landed`), not a `hit_taken` a hit; events end a batch.
- **Works.** A lost mount, a lost section, a disabled (hulk) or destroyed ship stops its beams: `mount_lost`, `section_changed`,
  `ship_disabled`, `restored` and `destroyed` push each emitter's `works` and the rate to the rows. `CapitalBeams.hold(ship, held)`
  holds a ship's fire (an order for the AI and the missions). A ship out of the rows (parked in a pool) holds its state; a far ship in
  the tier keeps firing from its tier row, against the rows around it.
- **Drawing** (`BeamDraw`, a child of `World`, `_process`). One `MultiMeshInstance3D` per kind, so every beam of a kind is one draw
  call: each beam two tubes (the colour's glow, and a core a third as wide, whiter), never thinner than 2 px on screen. A sustained
  beam is drawn as the last tick left it; a pulse, one tick in the game, is drawn for 0.4 s, fading. A rebase moves the lines held.
- **Fighter lances (M10-T58, Q122).** The Minbari Nial and Flyer fire green beam pulses, not bolts: a `WeaponSpec` with `role`
  fighter and `beam_kind` pulsed is a lance (`is_lance`), and `PulseCannon` fires it with the bolt's gate, capacitor, damage and
  muzzle lines (convergence too), so the rate and the damage a shot are the bolt's. They do not use the emitters above (those turn,
  charge and pick their own targets); a lance is the hit resolver's hitscan projectile (`KIND_BEAM`, M4-T12, §15.5): the whole line
  from the muzzle to `beam_range_m` (1.5 km) is one tick of flight, so the resolver's sweep lands it on the first hull, rock or mine
  along it in the tick it fires, through `Damageable.apply_hit` like a bolt (zones, sections, friend or foe, kill credit),
  and retires it. The player's is a `Projectile.fire_beam` node; every other cannon's is a lance row the core's cannon kernel adds
  (`ScsCannons.set_lance`, `Bolts::insert_owned_lance`: `last_step` is the whole line, no look, so nothing is drawn or stepped as a
  bolt; interceptors and the mines' own sweep already leave beams alone). `BeamDraw.add_lance` shows each pulse for `beam_on_s`
  (0.1 s) in the pulse batch, riding with its ship, and the resolver cuts it where it struck (`stop_lance`). Aim: the pilot's and
  the HUD's lead use `aim_speed_mps` and `aim_lifetime_s` (the reach crossed in one tick: next to no lead, no solution past it),
  the tier's rolls the same numbers, and a pilot's tactics never open fire from beyond `fire_reach_m`
  (`AiPilot.native_tactics`). No brain or kernel maths changed, so the recordings hold. Tests: `test_weapon_lance.gd`,
  `test_lance_fire.gd`, Rust `bolt_kernels` (two).
- **Threads.** All of it on the main thread from the rows of the tick's sync, in emitter order, with no randomness: 1 and 6 threads
  land the same hits byte for byte (`test_beam_threads`, two Omegas beaming each other across the seeded battle, a third of the
  hits on fighters crossing the lines). The parity recordings are untouched.
- **Cost** (release library, debug Godot, beside the seeded battle's 106 rows, Omega pairs 3.2 km apart beaming each other): the
  native step about 4 us per firing beam (12 emitters, 4 firing: 18 us; 96 emitters, 32 firing: 127 us), mostly the line through
  the target's surface volumes; an idle emitter well under 1 us. Landing in GDScript about 6 to 9 us per hit (a sustained beam lands
  every tick): 93 us with 4 beams on, 302 us with 32. On the maintainer's GPU (Forward+) beams add two draw calls. **T75**
  (`test_beam_cost`: 16 Omegas in pairs bow to bow beside the seeded battle, 32 sustained beams on capitals, debug Godot,
  release library, the same machine and load): the landing with the drawing 833 to 870 us a tick before the batch (26 to 27 us a
  hit, Q72's rules in GDScript), 261 to 283 us after (8.2 to 8.8 us a hit); of it the native batch about 48 us (1.5 us a hit), the copies' writes
  about 70 us, the 16 summaries and their listeners about 105 us, the drawing about 30 us.
- **Console.** Command `beam [info|fire [player|selection|<capital name>]|clear]` on the `capital` command's focus; provider `beams`;
  `capital spawn <type>:<faction>` spawns a capital for another side (`info.md`).
- **Tests.** Rust `beam_kernels::tests` (a pulse charges, lands once, cools; a sustained beam's ticks and dps; the first hull on the
  line, friend or foe; arcs and the turn; a lost mount; half rate; the disguise; capitals before fighters and an order before both; a
  hull-only piece; its own hull; a ship out of the rows; determinism); GUT `test_beam_mounts` (every capital beam's spec against the
  loadouts, the Omega's mounts, the damage scale, arcs); `test_capital_beams` (the main scene on the Omega: fore emitters beam a
  hull dead ahead by section; a lost mount stops while its sister fires; a disabled ship is silent; a disguised renegade left alone
  until its beam gives it away; the console); `test_beam_threads`; `test_sim_core`'s guard holds the kernel to the kernels' rules.
- **Known gaps.** The `capital` brain (T16) names a ship's target and the point to sweep (`set_order_at`), and when it bears the
  beams take it; else they pick their own; a renegade capital is not disguised
  at spawn (T02 disguises fighters; T14 does capitals); mounts on a rotating piece would aim from the piece at rest; the
  `push` trait is gone (Q56: no push beams; the Brakiri carry pulse lasers); charging draws nothing and a hit draws no impact flash; the far tier's own beam
  rolls (`tier_fire`, the stand-ins) stay until T45; interceptors never stop beams (D12.9), so T13 has nothing to do here.

### §22.7 Capital guns and missiles (D12.9; T14)

```
native/src/capital_gun_kernels.rs   the mounts' pick, aim, gate and shots, the missiles' guidance; engine-free, under test_sim_core's
                                    guard; Rust tests in capital_gun_kernels/tests.rs
native/src/capital_gun_rows.rs      ScsCapitalGuns: the mounts as rows, stepped from SimCore.step_now; shots become the core's own bolts
src/capital/capital_gun_mounts.gd   CapitalGunMounts (pure): a hull's turret, fixed gun and launcher mounts with their WeaponSpecs
src/capital/capital_guns.gd         CapitalGuns (a child of World): ships join and leave, works and rate pushed, the step and the reveal
src/capital/gun_console.gd          the `gun` command and the `capital_guns` provider
src/capital/native_hostility.gd     the hostility table by the core's faction indices, kept in step with Factions (beams and guns)
```

- **Mounts.** Every `turret` and `missile` mount of a capital's hardpoints whose weapon has a bolt or launcher `WeaponSpec`
  (`assets/weapons/<id>.tres`, T03's numbers; `barrels` bolts a shot, `burst_shots` a burst; the hull's `damage_scale` on an
  anti-capital weapon, Q54). Three shapes: a **turret** covers the cone round its base's up down to its lowest elevation (the
  usual 10 deg below the base) and slews at its traverse and elevation rates; a **fixed gun** (traverse under 90 deg: the
  Hyperion's bow heavies, the Nova's 12 fixed pulse cannons, Q71) aims only within its gimbal round its `forward` and holds targets in a
  cone 25 deg wider, so the helm can bring one onto its line; a **launcher** covers 120 deg round its cells' axis (its rounds climb
  out and turn; a torpedo tube 45 deg). Interceptor mounts are rows of the same table (§22.8), beams T12's.
- **Pick.** On a staggered beat every 15 ticks: its ship's order (`CapitalGuns.set_order`, for T16) for an anti-capital or
  dual weapon, else the nearest hostile by rank (`rank`: a live hull of its own class first, anti-fighter guns fighters,
  anti-capital guns capitals, dual either; then a live hull of the other class; last a disabled hull or hulk; a torpedo
  capitals only), within 1.1 x its reach and its cone. A mount holding a target weighs it on the same beat and trades it only
  for its order or a better-ranked hostile (review round: an anti-fighter gun left a capital for no fighter). A disabled ship
  is `FLAG_DISABLED` on its row (`SimCore.set_disabled`, from `CapitalShip` on `CapitalDamage.disabled`, the one source; T65's
  extra hulk rules come through it too), so it draws fire only from mounts with nothing live in reach (the beams rank it last
  too); destroyed, it still blasts (Q57). Picks reuse scratch buffers (`Scratch`). Hostility is what its ship perceives
  (`rows::seen_ix`), so a renegade broadcasting Earth Alliance is passed by, launchers included (Q55). A gun's own hull (hull
  and rotors) must not hide the target: it aims at the centre when that shows, else at the first of a big hull's six surface
  volume centres lying highest over its base that does (`aim_local`, in the target's frame); a mount whose every candidate is
  hidden waits 60 ticks. A launcher is never hidden.
- **Fire.** A gun leads its aim point (the turret kernels' `aim`, `gate`, `spread`, `shot`) and fires when its miss is within the
  target's radius (a capital: a tenth of it, at least 20 m); a fixed gun fires when its barrel's line, against the target's
  motion over the flight, meets the target's surface or one of its rotating sections (its sphere for a small hull). The line
  from the trunnion to the lead point (a fixed gun's barrel line, from its muzzle, so the pod round the barrel never hides the
  target) must clear its own hull, else it drops the target and picks again. A launcher fires a salvo of its
  barrels between its cells' axis and the target's lead, guided by proportional navigation at its gain and turn rate until its
  bolt is spent; it launches only at a target its round reaches in 0.9 of its flight (`GunSpec::reach_m`: speed x lifetime,
  under its range; a torpedo's range was its whole flight). Every shot is an owned bolt row (a missile's of the missile kind): the hit sweep lands it like any bolt, a
  capital's by the section its volume names (T08); a missile's or torpedo's warhead blasts there too (`BlastTable` rows `missile`
  and `torpedo`, `CapitalGuns.warhead_blast`). A ship's own bolts and missiles pass through its own rotating sections as through
  its hull (`Rows::is_part_of`: the sweep's shooter test takes the bodies `named_by` it). Interceptors (the grid's and the capitals', §22.8) see missiles as missile-kind bolts, each shot carrying its weapon's toughness.
- **Works and the disguise.** `mount_lost`, `section_changed`, `ship_disabled`, `restored` and `destroyed` push each mount's
  `works` and the rate of fire (`fire_rate()`) to the rows; `CapitalGuns.hold` holds a ship's guns. A renegade capital broadcasts
  its faction's transponder from its spawn (Q55; `CapitalShip` calls `disguise_as`), and a disguised shooter's shot at the
  player or a friend of its transponder gives it away (`Transponder.note_shot_at`), as a hit does.
- **Threads.** All on the main thread, from `SimCore.step_now` after the station turrets and before the bolts move, over the
  rows of the tick's sync, in mount order, the spread from a hash of the mount and the tick: 1 and 6 threads fire and land the
  same byte for byte (`test_capital_gun_threads`). The parity recordings are untouched.
- **Cost** (release library, debug Godot): about 0.6 us per mount holding a target a tick (its lead and slew), well under that
  idle; 8 Omegas (144 mounts) firing broadside 3 km apart, median 41 to 55 us a tick, mean 58 to 70 (p99 about 280 to 300 us, on
  pick ticks with hulls hidden), alike with 1 and 6 threads; held, 5 to 10 us.
- **Console.** `gun [info|fire [player|selection|<capital name>]|clear|hold|free]` on the `capital` command's focus; provider
  `capital_guns` (`info.md`).
- **Tests.** Rust `capital_gun_kernels::tests` (review round: a held capital traded for a fighter, an order taken while
  holding, disabled hulls last, launcher reach, `remove_owner` keeping each missile on its own mount, picks on the beat alike;
  `rows::tests` the own drum), lead and cycle, friends and range, arcs, roles, orders, lost mounts and half rate,
  the disguise, its own hull, a hidden centre aimed past, fixed guns on their line, across a big hull, on its rotating section
  and past their own pods, bursts, barrels,
  salvos, torpedoes, guidance, determinism); GUT `test_capital_gun_mounts` (every gun and launcher spec against the loadouts, no
  `push`, the Brakiri's pulse lasers, the Omega's, Nova's and Hyperion's mounts), `test_capital_guns` (the main scene: Omegas
  side by side hit by section and the missiles blast; a lost mount and a disabled ship; the renegade's disguise; the Nova's fixed
  guns; the Nova's swivelling hangar pods abeam; two renegades, only the one that fires revealed and engaged; a disabled capital
  engaged only with nothing live in reach; a ship's own bolt through its drum; the console), `test_capital_gun_threads`.
- **Known gaps.** The `capital` brain (T16, §22.10) orders the anti-capital and dual mounts onto its target (the heavy ones at a
  subsystem when it names one, `set_order_at`) and turns the hull to bring its mounts to bear; mounts on a rotating piece would aim from the piece at rest; no muzzle flash or
  sound per shot; the far tier's own fire (`tier_fire`, the stand-ins) stays until T45; a real capital that is a tier row
  (beyond `tier_radius_m`) fires its guns and launchers as seeded rolls from these mounts (T85, §22.14); renegade capitals show the red X marks
  but not yet red engines (capitals are not on the livery shader).

### §22.8 Interceptors (D12.9; T13, Q81)

```
native/src/intercept_kernels.rs     the battery model the grid and the capitals share: incoming fire, the choice, the barrels and
                                    the lay, cover with toughness, the pulse sweep; engine-free (guard test); intercept_kernels/tests.rs
native/src/capital_intercepts.rs    the capitals' batteries: guarded sets by side, perceived hostility, the tick, counts and shares;
                                    engine-free (guard test); capital_intercepts/tests.rs
native/src/capital_gun_rows.rs      + ROLE_PD mounts on ScsCapitalGuns, toughness on every shot, intercept_readouts, intercept_share
native/src/rows.rs                  + Bolts.hits_left (pulses a shot still takes); bolt_rows.rs set_bolt_hits, bolt_hits
src/capital/capital_gun_mounts.gd   + interceptors_of: a hull's interceptor mounts; the packed spec carries the toughness
src/capital/capital_guns.gd         + the batteries' flashes, sparks, sound (pulse_fired, pulse_met), counts, hold_interceptors
src/capital/intercept_console.gd    the `intercept` command and the `interceptors` provider
assets/weapons/*_interceptor*.tres  ea_interceptor (4 barrels, 0.25 s), ea_interceptor_pod (2, 0.5 s), drazi_ (2, 0.5 s), brakiri_, isa_
```

- **One kernel.** The grid's battery logic (§20.3) moved into `intercept_kernels` unchanged: `gather` (the shots in reach
  whose path meets a guarded hull, a hull time cached per bolt a tick), `choose_by` (a missile first, then the caller's class,
  then the soonest; the grid passes one class), `fire_battery` (the next ready barrel laid on the lead from its muzzle, the
  seeded spread, cover and this tick's takes), `pulse_hits_by` (each pulse the first hostile shot its swept sphere touches,
  found through the hit broad phase's cells; who owns a pulse and who is hostile are the caller's). `grid_kernels` keeps thin
  wrappers with the grid's true-faction relations and its "every big hull" guarded set, so its tests and recordings stand.
- **Toughness (Q81).** `Bolts.hits_left` per row, 1 by default (a node's row is read again each tick), set at fire time from the
  weapon's `toughness` for a capital gun's shot (`GunSpec.toughness`, packed spec index 18): pulse and medium bolts and missiles
  1, heavy, fixed and kinetic bolts 2, torpedoes 3. A pulse that meets a shot takes one off; the shot is spent at 0. Cover lets
  as many pulses fly at a shot as it has hits left (`PulseCover` keeps the earliest four meetings); a battery takes a shot again
  in the same tick only while it needs more. The grid takes toughness too (its meetings report `downed`; `TurretRows` spends
  only a downed shot).
- **The guarded set.** Per side (the battery's ship's faction) and tick: every live big hull (a row with a surface: capitals,
  their rotating sections, the station's frame and drum) its ship perceives as its own side or friendly (`rows::seen_ix`; the
  relations table carries 2 for friendly). Fighters are never guarded. A bolt's first guarded hull and time are cached per side
  (`Side::times`), so it is swept once a tick per side; a capital's guided missile or torpedo is judged by its target (guarded:
  the gap over its speed), not its straight path.
- **The pick.** A battery (a `ROLE_PD` mount: its base's up the axis, the hemisphere over it) takes, from the shots near its
  pivot (the cell grid of the tick's shots, sorted to row order), those hostile to what its ship perceives of the shooter
  (`hostile_to`: a still-disguised shooter's shots and friendly fire are left), within its reach (1 500 m), whose path meets a
  guarded hull within 6 s; then a missile or torpedo first, then its own hull's shots before its friends', the soonest first;
  inside its arc, not covered, one its pulse can catch, its line clear of its own hull (`own_hull_blocks`). It fires every
  `cycle_s / rate` (Q81: 4 a second, the Nova's pods and the Drazi 2) from its barrels in turn (`Battery::row`: side by side at
  `radius_m`, each recharging in the time all fire once). No pulses without power: a lost mount or section, a hulk, a wreck, or
  `intercept hold` (`works` false, rate 0). Beams, blasts, rams and mines are never candidates; pulses never hurt a hull.
- **Order and threads.** `ScsCapitalGuns.step`: the batteries' pulses meet (their own only: `PulseBook.owns`), the batteries fire,
  the missiles are steered, the guns fire; then the pulses and the shots join the bolt rows. Main thread, mount order, the
  spread hashed from the mount's id, its pulse count and the tick: 1 and 6 threads fire and meet alike
  (`test_capital_interceptor_threads`). The grid's batteries step first (in `step_turrets`), each owner sweeping its own pulses.
- **Counts.** Pulses, pulses that met, shots down by kind (bolt, heavy bolt, missile, torpedo) and each ship's share (hostile
  shots its batteries saw headed for its own hull, and those shot down); in the guns' digest. Console `intercept
  [info|hold|free]`, provider `interceptors` (`info.md`).
- **Looks and sound.** The grid battery's: a blue-white muzzle flash at the pulse's start, a small flash and the `intercept`
  sparks in the shot's colour where they meet, the turret shot pitched 1.6 (`AudioDirector.watch_capital_guns`).
- **Known gaps.** Far capitals (tier rows) intercept nothing yet (T85); the grid's and a capital's pulses do not share cover; a
  capital's battery model has no muzzles of its own (barrels side by side); no retune (Q78, Q81): B1 and B10 report only.

### §22.9 Mines and minefields (D12.9; T15, Q20)

```
native/src/mine_kernels.rs      the mines: slots in a field's frame, triggers, touches, flights, arming, the guided mine's homing,
                                blast reach, the radar's short range; engine-free (guard test); mine_kernels/tests.rs
native/src/mine_layers.rs       the hulls that lay mines in battle: what a mount sees, when it lays, where an energy mine
                                stops; engine-free (guard test); mine_layers/tests.rs
native/src/mine_rows.rs         ScsMineRows: one a field, the core's shell (step, lay, detonate, in_blast, radar, layers, digest)
native/src/weapon_kernels.rs    - the M4 stand-in's mine kernels (mine_hits, mine_touches, blast, ...); weapon_rows.rs - set_mines,
                                mine_step, blast, mines_in_blast
src/combat/mines/mine_field.gd  MineField (Node3D): a field's draw (a MultiMesh a kind), its static rows, what a step names landed
src/combat/mines/mine_kinds.gd  MineKinds: data/capitals/mines.json as the rows take it, the blast of each kind
src/combat/mines/mine_field_plan.gd  MineFieldPlan: where a field's mines lie, from one data entry (pure, seeded)
src/combat/mines/mine_layers.gd MineLayers: a ship's `mine` mounts joined to the battle's field
src/combat/mines/mine_console.gd the `mines` command and provider
tools/procgen/assets/space_mines.py  the three kinds' textured meshes (assets/generated/space_mines)
data/capitals/mines.json        each kind's numbers (T03's) and how a mount lays it
```

- **Three kinds, one table.** A field's mines are slots of one native table in the field's frame (offsets from its node, which
  rides the anchor: a rebase moves the node, the frame's drift carries the mines). A kind is data (`mines.json`; the blast is
  `BlastTable`'s row of the same name): `mine_prox` (60 m from the hull's surface, hostile only, 3 m body, blast 300 / 120 m),
  `mine_energy` (flies at 900 m/s to a lead point, arms there, goes off on a hostile capital within 200 m or 5 s after arriving,
  toughness 3, blast 250 / 300 m) and `mine_guided` (dormant 60 s, then homes at 150 m/s on a hostile within 800 m, 30 m trigger,
  blast 400 / 60 m).
- **What sets one off.** A hull **hostile to the layer by its true faction** (a transponder's disguise does not fool a mine, Q55)
  within the trigger of its **surface** (a big hull's nearest hit volume, a fighter's sphere), one tick in three by slot (the
  cadence `CHECK_TICKS`); any hull of any side whose body touches a mine's 3 m body, every tick along its move (a fast hull
  cannot pass through; a big hull by its volumes; a laid mine ignores its own ship's touch for 6 s); a shot (the hit resolver
  stops any side's bolt on a placed mine, `MineField.strike`, M7-T64); a blast of any source reaching its body (the blast
  batch's `in_blast` on every field, so a death's blast sets mines off and a mine's sets its neighbours off: a field goes off as
  a chain); a fuse; a flight that ended. The core names the mines (`ScsMineRows.step`); the mines set off wait in the rows
  (`queue`, `is_queued`) for the field's landing at the end of its step, which the native blast batch runs (M10-T76, §22.4:
  one blast each, falloff damage and push on every hull in reach, friend or foe), and the field draws each one that went off
  (`MineField.went_off`, `DestructionDirector.watch_mines`).
- **In flight a mine is a bolt row.** An energy mine and a homing guided mine are owned bolt rows of the missile kind (no
  damage, no look, `hits_left` from the kind's toughness): the capitals' interceptors shoot them down like any missile (three
  pulses for an energy mine), and so do the guns of any hostile ship, the player's and the fighters' included: each tick
  `mine_kernels::shots_on_flights` takes every hostile bolt or missile whose swept sphere touched a flying mine's body on its last
  move (`intercept_kernels::first_touch`, bolt rows in row order, never a beam or a pulse) and spends it against one of the mine's
  hits (`ScsMineRows.shots_on_flight`; main thread, no randomness: 1 and 6 threads alike, `test_mine_flight_threads`); the field draws the mine itself from its row's place. A row spent by the pulses takes the mine out
  of play with no blast; a row that vanished (a hull struck it, its time ran out) sets it off where it was. A mine on the ground
  is no bolt: only touches, shots (placed fields) and blasts reach it. Batteries cover the hemispheres over their decks, so an
  Omega's side batteries engage a mine coming in from the flank, not one level along its axis.
- **Laying in battle.** `MineLayers` joins a hull's `mine` mounts (hardpoints `weapons[]` of kind `mine`; the weapon id's kind in
  `loadouts.json` decides it) to the battle's own `MineField` (`MineField.battle`, 256 slots, made on demand). The core's
  `mine_layers::decide` runs each mount on its cycle: the G'Quan's energy launchers (`narn_energy_mine`, 2) pick the nearest
  hostile capital (as the ship perceives it, so a disguised renegade is passed by) 4 to 12 km away inside a 60 deg cone and send a
  mine at where it will be, stopping 100 m short of its surface (`surface::path_entry`); the Vorchan's mount (`centauri_guided_mine`)
  drops 4 guided mines side by side every 30 s while a hostile hull is within 3 km astern, at most 12 in play from the ship. A
  lost section, a hulk or a wreck stops a mount (`MineLayers.refresh`). No hull has these mounts yet (T25, T26): the tests drive
  the layers with the test cruiser's.
- **Placing fields (data).** A scenario's `minefields[]` and a mission's `MissionApi.lay_minefield` take one entry
  (`MineFieldPlan`: `faction`, `kind`, `pattern` box, sphere, shell, ring, line or points, its numbers, `seed`, `min_gap_m`;
  `centre` the field's anchor in a scenario, `at` and `anchor` in a mission). The mines of a placed field are `StaticRows` of
  kind `MINE` (its own side and its friends' steer round them, an enemy's stay hidden, Q27) and shootable; the battle's field is
  neither (its mines move).
- **Radar (Q20).** `RadarContacts.gather` adds the mines the player's side may see from `ScsMineRows.radar`: its own and its
  friends' (any not hostile to it) always, a hostile one only within 1 km, in flight too; ids below `MineField.RADAR_ID_BASE`
  (never a body). The AI's perception keeps its rule (an enemy's mine is hidden until it goes off).
- **Cost and threads.** The step is on the main thread after the capital guns (so the interceptors' pulses have met the mines in
  flight) and before the bolts move (`SimCore.step_now` calls `MineField.step_all`); no randomness, slot and hull order, a
  cadence counted per field: 1 and 6 threads go off alike (`test_mine_field_threads`). 500 mines through the seeded furball
  (102 rows): median 40 us a tick, p99 70 us, with one thread and six (`test_mine_cost`); a blast's landing is T09's
  170 to 220 us each.
- **Console and state.** `mines [view|set_off|list|spawn|clear]`, provider `mines` (`info.md`); `MineConsole` is registered by
  `Main`. Tests: `mine_kernels` and `mine_layers` in cargo; `test_mine_kinds`, `test_mine_field_plan`, `test_mine_field`
  (the scene: trigger, falloff, chain, a death's blast, the hull touch, the energy mine arriving and shot down, guided drops,
  radar, scenario and mission data, console), `test_mine_field_threads`, `test_mine_cost`, and the M7-T64 files ported
  (`test_standins`, `test_rocks_and_mines`, `test_mine_blast`, `test_bench`).
- **Known gaps.** A mine on the ground laid in battle is reached only by touches and blasts (a placed field's mines are shot by the hit resolver's rock grid, any side's bolt, one hit each); a guided mine does not
  home on a hull with no hit volumes beyond its sphere's gap; an energy mine's stand-off is read from the surface at launch (a
  target that turns after launch may be missed); the bench's counters and `StandinDirector.add_mines` stay until T45.

### §22.10 The capital brain and helm (D12.10; T16, Q70)

```
native/src/capital_helm.rs                 the helm, engine-free: heading, velocity and top to a command; flips a hull with no retros
native/src/capital_brain.rs                the brain, engine-free: states, the course, the stagger (5 Hz), `CapitalJob` in the AI job
native/src/capital_brain/targets.rs        the target (threat x value / time to kill, doctrine weights)
native/src/capital_brain/aim.rs            the part to aim at: a vital spot in arc with a clear line, else the nearest standing part
native/src/capital_brain/attitude.rs       the attitude that bears the most mount dps, and the heading and top that take it
native/src/capital_brain_rows.rs           ScsSimCore's shell: the table, the helm every tick, the launch's copy, the join's answers
native/src/brain_behaviours/capital_run.rs a fighter's attack runs on a capital (set up, inbound, break, open, regroup)
src/capital/capital_brains.gd              CapitalBrains (World child, priority -5): ships join, works and status pushed, orders handed on
src/capital/capital_brain_spec.gd          CapitalBrainSpec, pure: a ship's helm, worth, doctrine, mounts and subsystems as numbers
src/capital/capital_withdraw.gd            CapitalWithdraw: a withdraw's exit (its own point, a friendly one, a gate, none) booked
src/capital/capital_brain_console.gd       the `capbrain` command and the `capital_brain` provider
data/capitals/capitals.json                `capital_brain`: the brain's numbers, class worth, doctrine per faction, the fighters' runs
```

- **The helm** (Q70). One per capital in the core's table (`ScsSimCore.capital_add`, from `CapitalBrainSpec`): a heading, a
  velocity and, for an attitude off the bow, the top to roll onto; a reaction hull with retros or a gravitic one pushes along every
  axis with its bow held, one with none flips to burn against its motion (T07's rules, op for op). It keeps the hull level (its
  top rolled back onto the World's up square to the bow) unless told a top, and flies a half turn about the hull's own up, not as
  a loop (fix round 2: T07's helm left a hull told 180 degrees rolled 90; only the parity probe flies without levelling). `CapitalFlight` hands every
  ship's basis and velocity to `capital_helm_commands` once a tick and flies the commands it gives (`cruise_velocity` mirrors the
  helm's velocity for the tier); a disabled hull's is shaped by its wind-down in GDScript. `set_course` is orders: the helm holds
  them and the brain stops steering (Hold) until `release_helm`. A velocity rebase boosts the helms with the rows.
  **Far capitals** (the maintainer, 2026-11-26): a capital that is a low-attention tier row (§17.14) is steered live too. At its
  demotion `TierDirector` registers its drive as a tier type (`CapitalShip.tier_type`, its flight spec and nozzles) and marks
  the row helmed (`capital_tier_helm`); each tick, before the tier's step, its helm's command is worked out from the row's
  pose (`capital_tier_helms`) and the tier flies it through the flight kernel as it flies a fighter's row, instead of the
  stand-ins' cruise law; its brain keeps its beat on its row. Back in play, `cruise_velocity` takes the helm's course. Cost:
  24 far Omegas add about 0.2 us a capital to the tier's step and 0.7 us a tick a capital of brain (`test_capital_far_fleet`,
  1 and 6 threads byte for byte).
- **The brain.** It thinks in the AI job (`brain_step::think_capitals`, after the fighters' pass) on the job's frozen rows, at 5 Hz:
  each capital on its own beat (its age in flown ticks plus its place at joining, never the core's clock), once a tick at most. Its
  answer (state, target, aim, attitude, course, events) is applied at the join to the entry whose stamp it was thought for (a ship
  that left or joined again meanwhile drops it, `stale`); the helm flies the course from the next tick. No randomness.
  States: **hold** on orders; **withdraw** at hull under 30 %, reactor under 50 % or every main engine lost, once its exit is
  found (asked for once, `EVENT_WITHDRAW`; none found and it fights on); **screen** with a charge (the `capital_charge` meta, a
  body id): 0.8 to 1.2 km off it on the threat's side, matching its motion, bearing on the target; **approach** a target beyond
  1.15 x the hold (1.3 once engaged), bow on at `approach_mps`; **engage** at `engage_share` (0.7) of the main weapon's range (the
  range whose guns and beams give the most dps, launchers and anti-fighter guns left out: the Omega's pulse cannons, 4 km), the
  range met over `arrive_s`, in the attitude below; **idle** with no target: the course it had before the fight, taken up again.
  **launch** (M10-T17, §22.11): a carrier whose hangar is launching holds its course and bow (over approach, engage and idle).
- **Targets** (`targets.rs`). Hostile warships (capitals and stations' own hulls, as the ship perceives them) within `sensor_m`
  (30 km): `(threat + 1)^threat_w x value^value_w / time_to_kill`, the time to kill its hull points at its own dps plus the time
  to close to its main range; a disabled hull at 5 %, the held target 1.25 x. No capital in reach: no order, and the guns pick
  their own (fighters too, Q77). The **aim** (Q17, `aim.rs`; the maintainer, 2026-11-25): the first available vital spot, else
  the nearest standing section of the hull. Vital, in order: under a cripple doctrine (`centauri`, `drazi`) a withdrawing
  target's engines; outgunned (its dps over 1.5 x its own) its mounts whose arcs cover the ship, strongest first; then its
  reactor, magazine and bridge, nearest first. Available: standing, inside the cone of one of the ship's heavy weapons, on a line
  its own hull does not cross that first meets the target within 5 m of the part's box (at most 8 weapons tried a part). The
  parts are `CapitalBrainSpec.points` (every section by the box round its largest collision volume, since a section's own box
  can be open space, the Omega's two fuel tanks; the engines, the bays), re-picked at each think. The
  anti-capital and dual mounts take the order (`CapitalGuns.set_order_id`), the heavy ones at the aim when their own hull does not
  hide it; the beams sweep at it (`CapitalBeams.set_order_id`). Orders are handed on per change (`capital_take_changes`).
- **Attitude** (`attitude.rs`). Each mount bears along those of 26 directions (faces, edges, corners of its frame) inside its cone
  whose line its own hull does not cross (worked out once against the hull's own surface volumes); the attitude is the
  direction to hold the target on that bears the most dps (mounts out of reach at a quarter), the held one kept within 10 %; of
  near-equal ones (a flank and its mirror) the one the hull reaches soonest. The heading and top turn the hull's chosen axis
  onto the target by the shortest turn; bow-on and stern-on leave the roll alone. The Omega holds its target on its aft quarter.
- **Fighters' runs** (`capital_run.rs`, D12.10). A fighter whose attack target is a capital with a brain sets up `open_m` (3 km)
  off its skin along the direction its arcs cover least (beams weigh 3, anti-fighter guns 1.5, dual 1, the rest 0.5; plus a share
  for the way round and a seeded share per run, so a squadron spreads), re-planned every `replan_s`; runs in on a subsystem (a
  working mount covering the way in, else an interceptor on that side, an engine, a bay; torpedo craft would take the reactor:
  none fly yet) with the attack's own gun run, firing from `fire_from_m` (1.5 km) to `fire_to_m` (400 m); breaks across the line
  of sight away from the nearest working beam; opens to `open_m`; sets up again. A squadron (its flights, or the wing alone)
  that has lost `abort_share` (half) of the most ships it had (`WingDirector.capital_abort_of`) regroups `regroup_m` (5 km) off
  with its fire held, unless its scenario wing says `press` (B10). **Raiders never attack warships** (D12.10): a raider's attack
  passes over a capital with a brain, and over one firing at it; the bench's stand-ins until T45 are not covered.
- **Withdraw** (`CapitalWithdraw`, per event). Its own departure point when it can open one and its drive is charged (booked with
  `CarrierJumps.send_departure`), else a friendly ship's open departure point within 20 km, else the nearest jumpgate
  (`Jumpgate.send_departure`); the brain flies for the far end of the point or the gate; through, the ship leaves play
  (`CapitalBrains.withdrew`). None: it fights on.
- **Threads.** The brain on the job's frozen rows, its answers applied at the join; the helm on the main thread from the bodies'
  state: 1 and 6 threads keep every brain, helm and order and every ship's place byte for byte (`test_capital_brain_threads`, four
  Omegas across the seeded battle). The helm matches the recorded GDScript helm (`test_capital_helm_parity`, Q70's recording,
  `tests/fixtures/parity/capital_helm.json`); the fighters' recordings are untouched (no capital there has a brain).
- **Cost** (release library, debug Godot, four Omegas across the seeded battle's 110 rows): the brain 21 us a think, 1.8 us a tick
  a capital at 5 Hz; the helm 0.8 us a capital a tick (packing included); Q70's budget is 8 us. The whole capital flight (rotors,
  wind-down, packing, the native step) for 8 Omegas: median 97 us, 12 us a capital (239 us, 30 us a capital with the GDScript
  helm).
- **Console.** `capbrain [info|list|hold|free|withdraw|charge <name|none>]` on the `capital` command's focus; provider
  `capital_brain` (`info.md`).
- **Tests.** Rust `capital_helm::tests` (retros, a flip and back, a small slowing, gravitic, paced turns, no heading, the top),
  `capital_brain::tests` (approach, broadside and bow-on attitudes, the mirror flank, the hold range, a held attitude and target,
  friends and fighters no targets, the score, the outgunned and cripple aims, withdraw and fight on, reactor and engines, orders,
  a hulk, screening, the stagger, determinism, bearings through the own hull, the top, the cruise taken up again); GUT
  `test_capital_brain` (the main scene: two Omegas approach and engage at range in their attitude, orders held, withdraw through
  its own point, for the gate, or fighting on, a fighter's runs and a raider leaving a warship alone, the console),
  `test_capital_brain_threads`, `test_capital_helm_parity`; `test_sim_core`'s guard holds the kernels to the kernels' rules.
- **Scenario capitals** (for mission authors). A scenario's `capitals[]` entry starts on orders, held where it stands with its
  guns free (the line-up); `"helm": "free"` starts it under its brain instead, which fights it (`ScenarioLoader.CAPITAL_HELMS`,
  `hold` or `free`). From a script, `set_course` gives a capital orders and `release_helm` hands it back.
- **Known gaps.** A far capital's guns and beams fire nothing yet (T85); no Xill belly-on passes yet (no Xill hull); torpedo craft have
  no reactor runs (none fly); the fighters' abort counts a squadron's losses from its peak, not only those to a capital.

### §22.11 Carriers launch and recover (D12.10; T17, Q71, Q73)

```
src/capital/capital_hangar.gd       CapitalHangar (extends CarrierDock, a child of the CapitalShip): stock, wings, bays, recovery
src/capital/hangar_rules.gd         HangarRules, pure: the hull's options, wing sizes, the next wing, calm, hurt, the jump's wait
src/capital/bay_berths.gd           BayBerths, pure: a hull's bays as CarrierCradles (lanes on a lift, at a hall's back, mid-hall)
src/capital/bay_elevator.gd         BayElevator, pure: a bay's hidden lift (up, sinking, down, rising, lowering, returning)
src/capital/bay_elevator_node.gd    BayElevatorNode: the lift's deck plate and the dark well in the floor
src/capital/hangar_console.gd       the `hangar` command and the `hangars` provider
src/ship/wing_fold.gd               WingFold, pure: a shuttle's wing fold (data/ships/wing_folds.json), each wing about its joint
src/ship/wing_fold_node.gd          WingFoldNode: draws the folding wings from the hull's break-up chunks
native/src/dock_kernels.rs          the docking rows (T19's), with bay rows: a run out of the mouth, the lift up, the wait, down
native/src/capital_brain/launch.rs  the brain's count of hostiles within `launch_m` for a carrier's hangar
data/capitals/capitals.json         `carrier_launch`: wings, triggers, gaps, lanes, the wait; `capital_brain.launch_m` (15 km)
```

- **Craft.** A carrier's craft are counts by type (`stock`), filled from its loadout's `launches` up to its bays' capacity when it
  is made (full by default, the maintainer 2026-11-26); once in play the pool gets their worth of ships. A lone capital opts out:
  `CapitalHangar.stocked_on_spawn` off (tests, the balance fights) or `empty` (a scenario capital with `"hangar": false`, the
  showcase's parked line-up, `hangar empty`). A craft exists only while out: it is
  taken from the ship pool to launch (as the carrier's faction, its catalogue pilot, a wing callsign from `carrier_launch.callsigns`
  so a Starfury wears its wing's livery) and given back when it docks; `prepare_pool` builds the stock's worth into the pool.
- **Bays** (`BayBerths`, from `hardpoints.json` `bays`). Each bay gives cradles nose out of its mouth on its floor (a third of the
  mouth under the exit point): a bay with a lift (the Nova, Q71) `elevator_abreast` (3) lanes side by side in `elevator_rows` (2)
  rows 14 m apart on the lift; a big hall
  (the Omega) `lanes` (3) at its back; a bay with `berths` (the Hyperion's shuttle bay) that many mid-hall; any other one
  mid-hall (the Hyperion's single-fury bays, Q58). A bay takes its `craft` and any its `poses` name (the Kestrel).
- **Launch and recovery rows** (`dock_kernels.rs`, native, per tick for every craft under a dock). A bay row runs out along the
  mouth for `run in + clear_m` at the cradle's acceleration (15 m/s²) and is let go with that speed; a lift row first rises
  `elevator_travel_m` over `LIFT_S` (4 s, eased). A recalled craft flies to its lane's approach point outside the mouth (craft
  share a lane's point and wait their turn: a lane is kept only while one is drawn in), is drawn in at a walk (`BAY_ENTRY_MPS`,
  30 m/s at most), and in a lift bay waits on the floor (`EVENT_IN_BAY`) until the lift takes the craft aboard down
  (`begin_lower`). Rows depend on themselves alone. A hangar's rows run `step_bodies` on the main thread: they read the carrier
  and each craft flying home from the physics server and place every other craft's body themselves (transform, velocity, the
  carrier's spin); GDScript hears the events and steers the craft flying home. 1 and 6 threads are identical.
- **Bays at work** (`CapitalHangar`, at 10 Hz; a moving lift every tick). A door (Hyperion, Q73) opens for its own bay's launch, for a craft of its
  bay being drawn in or within `door_lead_m` (1.5 km) of its mouth, and shuts `DOOR_IDLE_S` (3 s) after the bay was last used. A
  lift sinks empty, takes a trip up (its rows start their lift the same tick, `BayElevator` in step with them), frees its lanes once
  the trip is at the floor and sinks for the next 1.5 s later (a wing of 12 in about 22 s); craft drawn in gather on it for `LIFT_GATHER_S` and go down together. Lane bays send a craft
  every `launch_gap_s` (0.8 s) onto a free lane. A bay launches nothing while a craft coming home is within 400 m of its approach
  point. A shuttle that folds its wings (`WingFoldNode`) folds them before it is drawn in and spreads them once let go.
- **Decisions** (`HangarRules`, at 2 Hz). The brain counts the hostile fighters and warships within `launch_m` (15 km) of a
  carrier at each think (`launch.rs`; `EVENT_THREAT` hands changes on, `CapitalBrains` passes them to `on_threat`). The first wing
  goes on any threat; the next (Q73: the Nova's two wings of 12; the Omega's four of 8) once the threat, a warship weighing `warship_weight` fighters,
  grows to `next_wing_threat` (1.5) times what the last met or the wings out lose `next_wing_losses` (a quarter). Recovery as the
  raider carrier's (Q25 to Q30): after a fight, nothing hostile within reach for `calm_s` (30 s) calls everyone home; a craft
  under `fighter_return_hull` (20 %) comes home alone; a withdraw calls them all (`ready_to_jump`) and `CapitalBrains` holds the
  exit search until they are aboard or `wait_s` (90 s) has passed, then leaves the rest. While its hangar launches the brain is in
  **launch** (`capital_set_launching`): it holds its course and bow (not over hold, withdraw or screen). `auto = false` (the
  console, tests) stops the hangar's own launches and recalls; a jump still recalls.
- **Power** (Q72, Q78). No power (a hulk), a lost bay or a dead carrier launches nothing; a recall is refused and a craft on its
  way back is let go (T19's rule); doors without power stay where they are. Craft aboard die with the carrier (Q28).
- **Cost.** Two carriers launching through the seeded battle (debug Godot): 18 to 19 us a carrier a tick (82 us when GDScript
  placed the bodies), the native rows about 1.7 us a craft under the dock; a hangar with nobody out and its bays at rest sleeps.
- **Console.** `hangar [info|list|stock|launch [type|wing] [n]|recall|jump|auto on|off|door <bay> open|shut|fold <ship>]`;
  provider `hangars` (`info.md`).
- **Tests.** Rust `dock_kernels::tests` (a bay launch's run and speed, a lift up then the run, a capture at a walk, the wait and the
  lift down, a pad row unchanged), `capital_brain::tests` (threat counts, no event for an unchanged count, launching holds the
  course); GUT `test_hangar_rules` (options, wing sizes, the next wing, calm, hurt, the jump's wait, callsigns, lanes on a lift, at a
  hall's back and mid-hall, shared lanes, the lift's states, a scenario's `hangar`), `test_wing_fold`, `test_carrier_launch` (the
  Nova's wing up its lift, the Hyperion's doors per craft and a recovery, a Kestrel's fold, a threat and losses and calm, the
  jump's wait, a hulk) and `test_carrier_launch_threads` (a Nova and an Omega launching through the seeded battle, 1 and 6 threads
  byte for byte).
- **Known gaps.** A craft flying home is steered in GDScript (`CarrierDock._steer`). The Nova's lift is drawn over the hall's floor (its plate and a dark well), not cut into it; the Omega's craft
  appear at its hall's back; craft aboard are not drawn; a returning craft may meet the hull on its way round (T19's way round);
  the bench's stand-in launches stay until T45; fighters of factions whose craft are not built yet (Frazi, Nial, ...) are skipped.

### §22.12 Docking at a ship (T53, Q84)

```
src/capital/ship_dock.gd            ShipDock (a child of every CapitalShip whose hull has `docking_ports`): the collars, the
                                    visits, the flying, the hold on a mated craft, the collars' nav point (HOLD X: DOCK)
src/capital/ship_dock_ports.gd      ShipDockPorts (pure): a hull's collars and the mated pose of a craft's own lock on one
src/capital/ship_dock_rules.gd      ShipDockRules (pure): a hull's options, the way round its keep-out boxes, the lane's speeds
src/capital/ship_docks.gd           ShipDocks (Main's child): orders by name, a pooled shuttle sent in, the player's docking;
                                    command `shipdock`, provider `ship_docks`
data/capitals/ship_docks.json       `defaults` and a hull's own entry: speeds, the lane, the gap, the keep-out boxes
data/scenarios/liner_dock.json      the player in a crew shuttle (`player.type`) 1.5 km off an Asimov's bow
```

- **What was generalised.** M8-T06's docking pieces were already pure and frame-free (§21.1): `DockKeepOut` routes round
  boxes to a goal in whatever frame its boxes are in, `DockAutopilot` takes World poses and a velocity against the dock, and
  `DockVisit` is a state. `ShipDock` uses all three in a **hull's** frame: the boxes are the hull's (`ship_docks.json`,
  `hulls.<type>.keep_out`), the velocity is against the capital ship, and the dock is found from the hull's hardpoints, not
  from the station. `DockAutopilot.lane` gained a `nose` direction (a craft that mates by its stern backs down the lane with
  its nose out) and `fine` (`fine_seek`: `PilotSteering.seek` has a 1 m/s dead band, too coarse for the last decimetres).
  The station's `DockingDirector` is unchanged: its bay, doors, repair and Cobra-bay relaunch stay its own.
- **Collars are data.** A capital hull's `docking_ports` (`position`, `out`, `up`; the generator's `dock` hardpoint kind,
  written only by a hull that has collars) and a small craft's own `docking_ports` (the crew shuttle's `stern_hatch`) are the
  same contract. `ShipDockPorts.mate` puts the craft's lock on the collar's, the two `out`s opposed, `gap_m` apart. A craft
  without a port cannot mate: the Kestrel only lands in bays (Q93). Any hull that gets `docking_ports` gets a dock; nothing
  names the liner.
- **A visit.** *Approach:* `DockKeepOut.next_target` to the lane's start, `join_out_m` out on the collar's axis, with
  `brake_share` of the mains planned (a heavy shuttle turns for seconds before it brakes, and the hull lies beyond the
  lane's start). *Lane:* within `join_m` and under `join_max_mps` the craft turns as it will lie mated and only then backs
  in (`nose_tol_deg`): `lane_mps`, `final_mps` over the last `final_m`, easing onto the lock. Within `capture_m` and
  `capture_mps` it is taken. *Inside:* placed on the collar every tick with the ship's velocity, a collision exception with
  the ship from the last `final_m` on. *Launching:* out along the lane, let go `release_m` out. An AI craft's pilot is in
  `in_passage` for the whole visit and the dock sets its command; the player's comes from `ShipDocks.step_player` in
  `Main`'s autopilot chain (after the gate's and the station's), with `controls_locked` for the whole visit.
- **The ship holds station (Q84).** `closed_reason`: no visit starts, and a craft on its way in is let go, while the ship
  moves faster than `hold_max_mps` against the place's rest, is a hulk (Q78) or is lost. `hold_station()` (`shipdock hold`)
  has it hold; `is_busy()` says a craft is on its way, mated or leaving, for whoever wants to move the ship (stage 3's
  traffic). A lost ship lets every craft go.
- **The player.** The collars are one `NavPoint` (kind `dock`, in `NavPoint.DOCKS_GROUP`, `home_id` the ship's name): target
  it and hold X within `range_m`. `AutopilotAbort` offers the same hold as ABORT until the craft is mated (`ship_dock`) and
  as UNDOCK once it is (`undock`), since no interaction is offered while the controls are held. Pad X, Shift and Mouse 4 are
  the one action (`InputAdapter.AUTOTRACK`), so the keyboard has it too.
- **Callers.** `ShipDocks.dock_ship(craft, ship, collar)`, `undock_ship`, `cancel_ship`, `send_craft(dock, type, collar)`;
  missions `m.dock_at(craft, ship, collar)` and `m.undock(craft)` (§21.3's API list); the console's `shipdock`.
- **Cost.** A dock with nobody visiting does not tick. With one visitor 76 us a tick in the debug build (GDScript: one
  `DockKeepOut` lookup or lane command, the hold). At most one craft a collar, so four a liner; if many ships take visitors
  at once this is the loop to move into the dock kernel (as §22.11's rows).
- **The shuttle bay (stage 2, Q96).** A bay whose hardpoint says `visitors` (the Asimov's, `docs/assets-capital.md`) adds
  its berths to the dock's places, after the collars (`ShipDockPorts.add_berths`; `is_berth`, `takes`, `berth_for`). A berth
  is one of the hangar's cradles (`BayBerths`, §22.11): its point on the deck, its own lane out of the mouth, the one craft it
  takes. So one bay serves two kinds of craft and there is one list of berths:
  - *the ship's own* (its loadout's `launches`) are the hangar's: pooled, flown on the dock rows, gone back to their pool
    once docked (§22.11, unchanged);
  - *visitors* (the player, a mission's shuttle, `shipdock send`) are `ShipDock`'s: the same visit as at a collar, except
    that the craft needs no lock, rests on its `rest` point nose out (`ShipDock.points_of`), passes through the hull from
    the lane's start (the lane is flown true; `test_ea_asimov.py` holds its clearance), folds its wings before it moves down
    the lane and spreads them when it is let go `BAY_RELEASE_M` out, and stays in play, seen, in its berth.
  The two share the mouth through three calls on `CapitalHangar`: `free_for_visitor(cradle)` (the cradle is free and the
  ship's own craft that it would take, aboard, queued or out, leave a berth over), `set_visitor(cradle, here, passing)` (the
  cradle is kept; while `passing` the door is open and nothing of the hangar's launches or is drawn in) and
  `mouth_in_use(bay)` (a visitor waits while one of the hangar's craft is in the mouth). One visitor passes at a time.
  A fanned bay (`berth_fan_deg`, `berth_run_m`, `berth_craft` in the hardpoint) gives each berth its own straight lane
  through the middle of the mouth's sill: `BayBerths._fan`; any other bay is read as before. A craft with no lock is sent to
  its berth when no place is named, a craft with one to a collar; `bay` names the berth that takes the craft
  (`ShipDock.place_named`). The player has two targets, the collars and the bay (`ShipDock.nav`, `bay_nav`), with the same
  hold. A docking called off after the craft is among the hull's walls turns it round: it flies out along its lane and is
  let go there. `WingFoldNode` now turns the wings' hit volumes with the wings (`Ship.turn_collision`): a folded Kestrel
  rests beside another craft, which its spread hit volumes would reach.
- Tests: `tests/unit/test_ship_dock_ports.gd`, `test_ship_dock_rules.gd`, `tests/integration/test_ship_dock.gd`; the collars
  and a crew shuttle swept onto each, and both shuttles swept down the bay's lanes, in
  `tools/procgen/tests/test_ea_asimov.py`.

### §22.13 Staged break-up (D12.8; T11)

A `CapitalShip`'s death is a plan played over seconds, not one blast (a stand-in, `CapitalStandin`, keeps the single blast
until T45 replaces it).

- **The plan.** `CapitalBreakup.from_ship` reads the dying ship once: its sections (kind, box, state), each section's break-up
  chunk (`hardpoints.json` `chunks[]`: offset, piece; a rotor's chunk turned as the rotor stopped) and collision piece, and its
  class's row of `breakup` in `data/capitals/capitals.json`. `BreakupPlan.for_sections` (pure, seeded from the ship's name and
  type, so a death plays the same with any thread count) orders the sections: the one that blew first (else the one the
  killing hit named or landed nearest, else, for a death with no point, the reactor, as T09's death blast was), the rest
  outward from it nearest first, each `step_s` after the last, the reactors last after `reactor_after_s`. Each section blows as
  it goes: an explosive kind with its `blasts.sections` row, any other with the class's `structure` row
  (`BlastTable.capital_section`, scaled to the hull as the death is), a section that already blew with none. `one_blast` (the
  ancients) makes the death one blast, the reactor's row, and the rest come apart silently. `StagedWreck` (M3's, now with
  per-chunk poses) holds what has not gone yet on the ship's last motion.
- **Playing it.** `CapitalWrecks` (a `World` child, physics priority 205: after the hit resolver, before the rams) advances
  every plan each tick. A section that lets go releases its `CapitalChunk`, sets off its blast through `BlastResolver` (a D12.6
  blast in the native batch: it hurts, pushes, sets off mines and chains like any other) and draws it at its level of
  detail (`DestructionDirector.draw_explosion`: the pool near, a reduced one farther, a far flash with its energy past that;
  the fireball is the section's size, at least `fireball_share` of the blast's reach). Loose chunks burn for `fire_s`: small
  pooled fireballs at seeded points on their box, drawn only. The first step runs inside the death itself, so the death's
  blast lands in its own tick and its `HitInfo` carries it (`set_blast`), as before.
- **Chunks.** A `CapitalChunk` is a `RigidBody3D` of its section's share of the ship's mass, drawing its chunk's mesh on its
  piece's maps (the ship's skin variant set) with its section's collision shapes (D12.5: one collision piece a section), zero
  damping, the frame's pull read once a second. Held frozen (kinematic, placed by the wreck each tick) until its step, then
  loose on the wreck's motion at its centre, a kick outward and its own tumble. Sister chunks never collide. Ships bounce off
  chunks through Jolt only: no hit volumes, no rows in the core, no ram damage. They stay as wreckage; past `chunks_max` the
  oldest wreck's are freed. A death in the low-attention tier plays its blasts on the wreck's motion with no bodies.
- **Cost.** Building the chunks about 2 to 3 ms a death, the first blast 0.3 to 0.9 ms, a wreck's tick a few microseconds;
  chunk meshes load at spawn (`CapitalShip._build`), once a type. Nine capitals dying at once among 24 fighters: 38 to 44 ms in
  that tick, physics 5.6 ms a tick on average over the next 15 s against 4.9 ms before.
- **Console.** `wrecks [list|clear]`, provider `breakups` (`info.md`).
- **Tests.** `tests/unit/test_capital_breakup_plan.gd` (order, steps, the reactor's pause, blast kinds, one blast, seeds, turned
  chunks), `tests/integration/test_capital_breakup.gd` (an Omega's magazine: the plan outward, the reactor last, a blast a
  section, a later blast hurting a raider out of the first one's reach, chunks with collision drifting apart and staying, a
  death in the tier, a Vorlon ship's one blast, a Hyperion, the console), `test_breakup_threads.gd` (1 vs 6 threads, the blast
  hits byte for byte), `test_blast_landing_parity.gd` (re-recorded with the break-up; a 40 ms frame at a death changes nothing).
- **Test pacing.** A test that scripts events one awaited physics frame at a time holds `physics_max_steps_per_frame` at 1:
  `Main` sets the engine's catch-up from it (8 by default), and after a slow frame two ticks could pass between the script's
  steps while the tier rows flew both. The capital guns' and interceptors' seeded spread is hashed on sim-time ticks
  (`now_s / delta`), not the core's sync count, which also holds the ticks a scene ran before its clock started.

### §22.14 Far capitals fire (T85, Q55, Q72, Q78)

A `CapitalShip` beyond `tier_radius_m` is a tier row (§17.14) with no body in play; its native helm and brain still fly and think
for it (T16). Its guns and launchers fire there as seeded rolls, its beams by their own kernel.

- **Where.** `native/src/capital_far_fire.rs` (engine-free, under the guard) is stepped by `ScsCapitalGuns.step` after the near
  mounts, over the same mounts: a ship whose row is a live tier row (not a hulk, not `FLAG_DISABLED`: no power, no fire, Q72/Q78)
  rolls once a second, staggered by ship (`STAGGER_TICKS`), on the sim clock's ticks and `tier_seed` (fe249a2a).
- **The model.** Each mount keeps or picks its target as near (`capital_gun_kernels::bears`/`choose`: the brain's order for the
  anti-capital and dual mounts, rank by role, what the ship perceives, so a disguised renegade is passed by, Q55; its arc; its own
  hull hiding the target). A fixed gun fires only with the target in its own cone (the helm's job). The shots are those its own
  cycle gives since the last roll (`turret_kernels::next_ready`: bursts, spacing, its ship's rate of fire), never shots it was
  already owed, so a ship crossing the tier's edge either way neither bursts nor pauses: the near step and the rolls share the
  mounts' timers. Each bolt's line is thrown off its aim by a uniform cone (the weapon's spread), a Gaussian of half the gate's
  allowance and the target's unforeseen manoeuvres over the flight (`FIGHTER_DODGE_MPS2`, `CAPITAL_DODGE_MPS2`), then met on the
  target's surface (§22.6's volumes; the point names its section), or a rotating piece's (an Omega's drum, a body of its own whose
  surface goes by the hull's name) when the line reaches that first, or on 0.7 of a fighter's sphere. The aim is the brain's
  subsystem, else where the line to the centre meets the hull, else its largest volume.
  A launcher's salvo is rounds that arrive after their flight (`Round`), with the warhead's blast at its centre added to the hit
  (`set_warheads`, from `BlastTable`): out there no blast row goes off. The target's batteries take a share of what comes at its
  hull: `PD_SHARE` (0.95, fitted to two Omegas broadside in play with their hangars empty) to the power of the shot's toughness, scaled by the batteries
  still working; friendly fire and a disguised shooter's shots are not taken (Q81).
- **Tier rows keep their surface.** A capital's tier row has `ROLE_SURFACE` (`tier_add`), so beams and the far rolls meet its
  volumes and name a section; before, far beam hits met a sphere and fell to the per-hit GDScript path.
- **Landing.** Far hits land on the damage store in one batch (`ScsCapitalGuns.land_far`, T75's `landing::land`, the point in the
  body's frame from its row), with one `HitSummary` (cause `bolt`) a damaged ship a tick, the turrets' attacker memory and the
  disguise given away by a hit; `FarCapitalFire` (GDScript) takes the batches as `CapitalBeams` does, and a far shooter's shot at
  the player or its broadcast faction's side reveals it (`Transponder.note_shot_at`). Near guns take far rows as targets too
  (`GunWorld.tier_targets`), so a fight across the tier's edge is fought from both ends.
- **Readouts.** `ScsCapitalGuns.far_readouts`, `far_us`, `far_land_us`, `set_far_log`/`far_log`; provider `capital_guns` (`far_*`).
- **Tests.** Rust `capital_far_fire::tests` (the line on a surface, on a drum before the hull and on a sphere, the cycle and its
  hits, the hand-over's timers, seeded,
  the disguise, a ship out of the far rows, the brain's order, the batteries' share, a round's flight and warhead, a lost round);
  GUT `test_capital_far_fire` (broadside far against in play, the disguise, a hulk, the hand-over), `test_capital_far_fire_threads`
  (24 far Omegas, 1 against 6 threads byte for byte, the cost); `test_sim_core`'s guard holds the kernel.
- **Known gaps.** Far interceptors take the far rolls' shots only; a far capital's batteries do not shoot near bolts in flight (a
  near ship's shots crossing the edge are rare), and they guard their own hull, not friends. Far beams fire by their kernel, as in
  play. The stand-ins' far rolls (`ScsWeaponRows`, `tier_fire`) stay until T45.

### §22.15 Far meshes for capitals (T89)

Godot's import levels of detail cannot thin a hull made of many small boxes (each box keeps its twelve triangles): an Omega drew
its whole 17.9 k triangles at 1, 3 and 15 km alike. Every capital piece now carries a far mesh of about 3 k triangles for an
Omega-size hull, drawn past a swap distance instead.

```
tools/procgen/core/far_mesh.py      the far mesh of a built piece: shape, paint, outline check, manifest entry (run by core/capital.build)
src/rendering/far_mesh_range.gd     FarMeshRange, pure: the swap distances and fade, the console's modes
src/rendering/render_piece.gd       RenderPiece draws the far mesh and makes everything else on the piece its visibility dependent
scripts/far_mesh_probe.sh           the GPU probe: hulls near and far with and without their far meshes, a far fleet
```

- **Built from the finished piece.** `core/capital.build` runs the full build, then (its working data gone, so memory stays
  under the full build's peak) `far_mesh.add_far_meshes` reads each piece's glb (and its bay halls, `interior_file`) and maps back:
  the triangles sampled at half a cell, a grid of the hull's length over 384, the outside flooded in from the grid's border
  (closed rooms and buried boxes are solid), a distance field signed by the flood and next to the skin by the nearest visible
  sample's facing, plates and masts thinner than a cell taken in at about a cell's thickness, gaps of two cells closed (each hole
  is triangles the thinning cannot remove), the skin extracted (`isosurface.extract`) and thinned (`decimate`). A hull's far
  triangles are `FAR_SHARE` (3 %) of its class's budget (capital 3 000), split over its pieces by their triangles; if the top, side
  or front outline (pixel coverage on a 4K view at the swap) falls under 0.95, it is thinned less, up to twice that.
- **Paint.** One atlas (1 024 px at most, about 2.5 m a texel), each texel the mean of the full maps (the lighter set) near it on
  surfaces seen from outside facing the same way (six bins), colour in linear light; ORM and glow the same; a flat normal map (the
  skin is faceted). The surface entry is the hull's, without the detail tile and texture sets, so the far mesh is drawn by
  `MeshAssets.load_textured` with the hull's own material kinds (sheen, band tints).
- **Manifest.** The piece's `mesh.lods[0]` (the textured mesh's contract): `file`, `triangles`, `from_m` (7.9 hull lengths: an
  Omega at 13.5 km), `margin_m` (a tenth of it), the atlas and surfaces, `outline_iou`.
- **The swap.** `RenderPiece` adds `FarMesh` with `visibility_range_begin` at `from_m` and `VISIBILITY_RANGE_FADE_SELF` over the
  margin; the full mesh and every other child of the piece (bay halls, and the marks and doors `CapitalShip` adds, then
  `hide_when_far`) take it as their `visibility_parent`. Godot draws a dependent while its parent is hidden for being near or is
  fading, so the full hull stays opaque under the far mesh fading in, and stops only once the far mesh is opaque: never a frame
  with neither, no pop, and no flapping on the boundary, since the fade is a function of distance alone (the hysteresis is the band).
  Only the fading far mesh goes through the transparent pass. A rotor's picture builds its own far mesh, turning with its pivot.
  A hulk's lights (`CapitalHulkLights`) dim the far mesh's glow with the rest; the break-up's chunks are cut from the full pieces.
- **Console.** `capital far [auto|full|far]` (every live piece and every one built after: by distance, never, always), provider
  key `capital.far_mesh`.
- **Measured** (RX 6950 XT, 1920x1080, the HEAD hulls of 2026-11-27; `scripts/far_mesh_probe.sh`): see `docs/assets-capital.md`,
  "Far meshes". At 15 km an Omega draws 3.1 k triangles instead of 17.9 k, a Nova 6.2 k instead of 24.1 k, a Hyperion 3.1 k
  instead of 17.8 k; 16 capitals 15 to 30 km off 65 k instead of 223 k, in 13 draw calls instead of 23. Under 1 MB of maps a hull.
- **Tests.** Python `test_far_mesh` (a toy hull: budget, outline, thin parts kept and buried ones gone, a closed skin, paint by
  facing, glow, the manifest entry, determinism; the test cruiser's build); GUT `test_far_mesh_range` (swap distances by mode, the
  fade with no gap, the node's range), `test_far_mesh_asset` (every piece's far mesh and its dependents, children added later,
  the console's modes, a hulk's glow, the chunks).
- **Known gaps.** The Nova keeps its side outline at 0.949 even at twice the budget (6.2 k): the thinning eats its thin side struts
  first. The full hull's window lights show as sharp dots at range (tiny triangles caught at pixel centres); the far atlas spreads
  them into a faint glow of the same light. The raider carrier (112 m, a stand-in until T45) needs none: the importer's levels
  already take it from 10.4 k to 1.3 k at 15 km. No intermediate level yet (the maintainer's call, after T68's Omega).

### §22.16 Orders for an allied capital (T77, Q74, Q100, Q101)

```
src/capital/capital_orders.gd      CapitalOrders (Main's child): the page, the orders, the captain's answers, `capcmd`, `capital_orders`
src/capital/capital_order_rule.gd  CapitalOrderRule, pure: who takes the player's orders (Q100)
src/hud/comms_orders.gd            CommsOrders: the base it shares with StationCommands (the comms panel, data lines, `_say`)
data/capitals/orders.json          the captain's lines and the sitrep's reach
```

- **The menu.** With a capital that takes the player's orders selected, `CommsMenuDirector` opens its page under its name instead
  of the wing orders (as Babylon 5's, §18.22, M8-T34): ATTACK, LAUNCH WING (a ring of its wings by callsign, and ALL) and RECALL
  for carriers, ESCORT, HOLD POSITION, JUMP OUT for hulls that open their own point (Q22, `can_open_jump_point`), SITREP.
- **The rule** (Q100, `CapitalOrderRule`). Renegades (a faction broadcasting another's transponder) never take orders; Earth
  Alliance capitals always do; any other faction by the mission's word (`MissionApi.set_capital_orders`), else the scenario's
  (`capital_orders: {faction: bool}`), else its relation to the player (friendly yes, neutral or hostile no). The menu asks it of
  the faction the player sees, the deed of the true faction (Q101): a disguised renegade's captain answers as an ally would and
  does nothing; once revealed it shows no menu.
- **Attack my target** (Q101). The player's current target, followed live: on each change of the player's hostile target or its
  subsystem kind (Q60) `CapitalOrders` pushes it to every capital told to attack, `ScsSimCore.capital_set_orders(body, target,
  part, attack, out)`, into the entry's `Status`. At each think `targets::ordered` takes it before the brain's own pick (any
  range or kind, while it is in the rows, alive and hostile as the ship sees it), aimed at the kind's nearest reachable part
  (`aim::aim_at_kind`); with no hostile target, the hostile ship or warship nearest the capital. One tick behind, on the frozen
  rows, like every brain answer.
- **Guns on a fighter order** (Q101). The brain hands its target on as its guns' order. An order on a fighter (only the player's
  can be one) is every gun's that bears on it, anti-fighter guns too; a gun it does not bear on takes the nearest hostile,
  class aside (`capital_gun_kernels::choose`). A warship order works as before.
- **The rest.** Launch and recall through `CapitalHangar` (`launch_wing(index)`, its wing's own callsign). After the player's
  recall (`recall_and_hold`) the hangar launches nothing of its own until a **new threat**: more hostile fighters or warships
  within its launch reach (15 km) than the fewest there have been since the recall, so a hostile not counted then has come in
  (`HangarRules.new_threat`); a launch order lifts the hold too. Escort is the brain's charge (the player's ship, followed across
  a respawn). Hold is `set_course` at the World's rest. Jump out sets the order's `out`: the brain withdraws as when hurt
  (`EVENT_WITHDRAW`, `CapitalBrains.withdraw`, a carrier recovering first); refused while its jump drive charges. A hulk answers
  "no power" to all but the sitrep (hull and systems lost, wings out, hostile fighters and warships within 15 km).
- **The captain** speaks on the comms panel (the mission's when one runs) as a speaker made for the ship: its name as the
  callsign, its faction's colour.
- **Console.** `capcmd <attack|launch|recall|escort|hold|jump|sitrep|allow>`; provider `capital_orders` (`info.md`).

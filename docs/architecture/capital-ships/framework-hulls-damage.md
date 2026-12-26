# Architecture: Factions and capital ships, framework, hulls and damage

Part of [Factions and capital ships](../capital-ships.md): the asset framework, capitals in the game, organic hulls, the blast model, hulks and staged break-up (§22.1 to §22.5, §22.13).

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
                                   jump drive, tier hand-over); CapitalShip extends it
src/capital/capital_ship.gd        CapitalShip: a catalogue capital built from its spec and manifest (T05's framework); the build, surfaces
                                   and drive refit are `capital_assembly.gd`, `capital_surfaces.gd`, `capital_propulsion.gd`
src/capital/capital_rotor.gd       CapitalRotor (AnimatableBody3D): one rotating section, put where the core has it
src/capital/capital_rotor_rows.gd  CapitalRotorRows: the turning pieces to and from the core
src/capital/capital_posed_part.gd  CapitalPosedPart: a rotor with an open and a closed pose in place of a spin
src/capital/capital_poses.gd       CapitalPoses: when a ship's posed parts close
src/capital/capital_fight.gd       CapitalFight: whether a ship is in a fight
src/capital/beam_focus.gd          BeamFocus, pure: emitters whose beams meet at one point, read and checked
native/src/rotors.rs               every turning piece's turn, place and nearness; shell: rotor_rows.rs
src/capital/capital_flight.gd      CapitalFlight (World child, priority -1): every capital through ScsFlightStep in one call
native/src/capital_helm.rs         the helm (M10-T16, Q70; T07's GDScript CapitalHelm before): heading, velocity and top to a command (§22.10)
src/capital/capital_propulsion.gd  CapitalPropulsion, pure: the engines as the step's nozzles; the gravitic flight spec (Q51)
src/capital/capital_sections.gd    CapitalSections, pure: the collision pieces as sections per body; a point named by its section
src/capital/capital_damage.gd      CapitalDamage, pure: damage by section (T08, D12.5): states, mounts, engines, bays, power
src/capital/capital_section.gd     CapitalSection, pure: one section's points, state and what it holds
src/capital/capital_mount.gd       CapitalMount, pure: one weapon mount's own points and reach
src/capital/capital_recovery.gd    CapitalRecovery (World child, priority 212): which ships heal, the steps, the shock (D12.11, §22.26)
src/capital/recovery_console.gd    the `recovery` provider and command
native/src/damage_store/healing.rs the healing itself: every quiet wound of every ship in one call
src/capital/capital_console.gd     the `capital` provider and command
src/capital/hulk_stages.gd         HulkStages, pure: a disabled hull's wind-down (T10, §22.5)
src/capital/hulk_roster.gd         HulkRoster, pure: the hulks kept, oldest first, and the cap (T10)
src/capital/capital_hulk_lights.gd CapitalHulkLights: one disabled ship's own glow materials, dimmed (T10)
src/capital/capital_tip_lights.gd  CapitalTipLights: the points at its masts' and aerials' tips, dimmed with them
src/capital/capital_lights.gd      CapitalLights: the switch of its outside lights, and their dying when it is disabled
```

- **The body.** `CapitalShip.create(type, faction, name, velocity)` reads the catalogue entry (`role: capital`, its
  `capital_class`), the `ShipSpec` and the manifest: mass and inertia from the spec, the centre of mass from the hardpoints, no
  damping (`DAMP_MODE_REPLACE`), the hull piece's sections as `CollisionShape3D`s on the one body (Jolt's compound), drawn as
  the hull piece (`RenderPiece`). `Targetable` of kind capital, heard as far as its class broadcasts (`CapitalData`,
  Q51: cruiser 200 km, capital 500 km, dreadnought 1 000 km); its hull points are its sections' (T08, below).
- **Flight.** The hardpoints' `engines[]` become the step's mains with a stand-in retro at each main's place, pointing the other
  way (`CapitalPropulsion.layout`; an engine on the centre line counts on both sides). A `reaction` spec flies as written: its
  `pod_retro_thrust` is its retros (0: none, and the helm flips it: it turns toward the change, burns, turns back; under 3 m/s it
  coasts). A `gravitic` spec flies a copy whose retros and RCS give `gravitic_fraction` of the forward thrust (aside,
  `gravitic_side_fraction`), so the helm pushes along every axis with the bow held. A gravitic hull with no `engines[]` (the Shadows') is
  its own drive (`HULL_DRIVE`), weakened only with its reactors. `CapitalFlight` packs each ship's helm
  command and calls `step_core` once a tick on its own `ScsFlightStep`; forces are re-applied every tick, the core adds the frame's pull.
  The helm's turns are paced to what the torque can stop. Its `capital` brain steers the helm (M10-T16, §22.10) until `set_course` gives
  it orders; every helm is worked out natively in one call a tick (`ScsSimCore.capital_helm_commands`) and `CapitalFlight` shapes only a
  disabled hull's command.
- **Rotating sections.** Each rotating piece is a `CapitalRotor`: a kinematic body under the capital but placed by script
  (`top_level`), aimed one tick ahead of the hull (its velocity and spin) so the two move together through Jolt's step, its
  collision the piece's sections in its own frame, no collision with its own hull. Its picture turns on a pivot under the hull,
  interpolated each frame. A rebase or the tier's return puts it beside the hull as a teleport (static, placed, kinematic again),
  as the station's drum. The core works it out (`rotors.rs`), one row a piece: `CapitalFlight` has every piece in play turned in
  one call before Jolt's step (`CapitalRotorRows.turn_on`: the turn, the place one tick on, and whether its body moves in Jolt, by
  the player's distance) and the bodies take the answer on the main thread. The tier turns the same rows, so a drum has one turn
  near and far, kept when its body comes back or breaks up (`take_turns`). A turning gun (`CapitalGunPair`) is such a row, posed
  by its aim. Its `Damageable` shares the capital's hull points and passes its signals on. Its break-up chunk draws
  with its own piece's maps (`MeshAssets.chunk_mesh`'s `piece`).
- **Parts with two poses, emitters whose beams meet:** [§22.31](posed-parts.md).
- **Hit volumes in the core.** The hull's and each rotor's section volumes, with the convex hulls they are fitted to, are the
  bodies' surfaces (`ScsSimCore.set_surface`, §20.1; the rotor named by its hull): the hit sweep lands bolts on the shape Jolt
  collides with, the fire lane and avoidance go round it, the brains range to it. A bolt's hit is named by the section of the
  volume the core's sweep entered first (`hit_bolts` returns it per pair, T08; `HitInfo.volume`), a ram's by its point
  (`CapitalSections.section_at`); `section_hit` says which.
- **Damage by what is hit (T08, D12.5, Q53; T65, Q72).** No armour: each section holds its `hull_share` of the hull's points,
  times its kind's `section_toughness` (T90: a bridge and a fuel section five times), so the sections' points add up to more than the hull's
  and only a section's own share left says how it stands; and the `Damageable`'s `hit_router` (the hull's and each rotor's) sends every hit to `CapitalDamage`. Only the part hit takes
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
  on both, scaled by the power). The side thrusters and the turning are fed by the engines too: with all of them lost a hull has no push ahead or
  back and a fifth of the rest (`THRUSTERS_ALONE`), with some lost in between, whoever flies it; a far ship's row is told at once
  (`capital_tier_helm`, `test_engines_lost`). A hull that is its own drive keeps it. `mount_works`, `bay_works`, `damage.fire_rate()`, `damage.is_disabled` (the one source of
  disabled status) and the signals `section_changed`, `mount_lost`, `part_lost`, `disabled`, `blew` are what T09 to T18 build
  on. All of it runs per event in GDScript (about 6 us a hit); the native change is the sweep's volume column.
- **Healing, and coming back from a withdrawal** (D12.11, Q307, Q308, Q313): [healing](healing.md) (§22.26).
- **Shock** (D12.11). A ship of a faction in `shock.factions` that loses a section is in shock for `hold_s` (8 s), and another
  section lost starts the time again. It drifts: no thrust, no turning command, flight assist off, near (the helm) and in the tier
  (its row), flown by its brain or by the player (`capital_set_drift`). Its guns, launchers, batteries and beams hold their fire
  (`stun`, apart from a mission's `hold`, which outlives it). Its brain thinks on, so course and target are there when it ends;
  its fighters still launch, and it lays no mines. A repair or the loss of its power ends the shock. A big gun's shot does the same to its
  own ship for a minute ([§22.33](big-gun-and-folding-turrets.md)); a longer shock is never cut short by a shorter one.
- **The tier.** A capital beyond the radius is a capital row (§17.14) holding `cruise_velocity`, the velocity its helm holds;
  parked, hull and rotors leave Jolt and the flight step; promoted, it comes back where its row is with the rotors placed.
- **Jump points.** `can_open_jump_point` per hull type (Q22; the test cruiser can, as a test hull); `open_own_point(pool)` opens
  a point at its `jump_point` anchor, sized for its anchor's mouth, held by it (hold range a length past the anchor) and
  collapsing as M6-T23 says; its drive recharges by class (`CapitalData`).
- **Per tick and per event.** Native: the helm (M10-T16), the flight step, the surfaces, the rams, the
  turning pieces. GDScript per tick and per capital: moving the rotors' bodies, the wind-down and the flight's packing.
- **Console.** Command `capital [info|list|spawn|helm|jump|focus|sections|damage]`, provider `capital` (`info.md`).
- **Tests.** `test_capital_propulsion`, `test_capital_helm`, `test_capital_sections` (unit); `test_capital_ship` (the main
  scene: the body and damping, both drives flown natively, a flip, a rebase, the tier hand-over, a ram on the bow, a held point,
  the console); Rust `rotors::tests` and `test_capital_rotor_parity`, `test_rotor_core`;
  `test_beam_focus` (unit) and `test_capital_poses` (the test cruiser with its ring given two poses, `posed_hull.gd`); `test_capital_damage` (unit, per section kind; and on the Omega: bolts named by the swept volume, engines and
  reactor lost, a drifting hulk, the magazine blowing, the console).
  Healing and shock: Rust `damage_store::tests::healing`, `capital_brain::tests::withdraw`; GUT `test_capital_healing` (the rule on
  the store and its copies, the data), `test_capital_recovery` (in the world: near and far, the limit, a retreat that holds, the
  shock, the console), `test_healing_threads` (1 and 6 threads and `delayed` alike).
- **Known gaps.** A rotor is kinematic, so as heavy as the world to Jolt: a capital ramming another's rotor is stopped as by a
  wall, and a ram on a rotor takes the rotor's motion but not its skin's own turn (a few m/s at the test hull). The tier's
  capital law caps at 2 m/s^2 whatever the hull. Engines with unequal shares fly as equal until the step takes a thrust per
  nozzle. The raider strike carrier is a `CapitalShip` since M10-T122 (Q155): no retros, side thrusters, its cradle dock as
  `ship.pads` (a lost section loses its cradles).

### §22.3 Organic hulls and the sheen layer (D12.2; T06)

```
tools/procgen/core/sdf.py, isosurface.py, decimate.py   fields, their mesher (marching cubes, sparse) and the thinning to a budget
tools/procgen/core/sweep.py                             paths with frames; limbs written directly along them
tools/procgen/core/organic.py                           one body cut into a module per section; convex collision for organic shapes
tools/procgen/parts/organic.py, organic_petal.py        lobes, pods, limb roots, claws, legs, tendrils, ribs; petals that morph
tools/procgen/core/sheen.py, styles/organic.py          the sheen layer's numbers; the Vorlon, Shadow and hexagonal looks
assets/shaders/hull_sheen_layer.gdshaderinc             the layer; hull_organic.gdshaderinc includes it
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
  `data/capitals/loadouts.json`), its radius and impulse times `sqrt(k)` (`blasts.scaling`; `BlastTable.hull_scale`). A faction row (the ancients) is not scaled, and fighter, small
  craft and civilian rows, the Thunderbolt's heavy-fighter row and the tankers' fuel multipliers stay as they are. Reactor blasts
  that result (a launched raider dies within the "kills a raider" range; a Starfury, 300 hull points, within its own):

  | hull | hull pts | power | k | d0 | radius | kills a raider to | kills a Starfury to |
  |---|---|---|---|---|---|---|---|
  | raider_strike_carrier | 10000 | 1.0 | 0.25 | 450 | 500 m | 400 m | 210 m |
  | capital_test_cruiser | 20000 | 1.0 | 1.0 | 1800 | 1000 m | 900 m | 770 m |
  | ea_hyperion | 17000 | 0.71 | 0.27 | 1220 | 1300 m | 1150 m | 920 m |
  | ea_omega | 30000 | 1.0 | 1.0 | 4500 | 2500 m | 2350 m | 2150 m |
  | ea_nova | 45000 | 1.0 | 1.0 | 7500 | 3500 m | 3340 m | 3130 m |
  | ea_warlock (for scale) | 45000 | 1.48 | 1.22 | 9120 | 3860 m | 3700 m | 3490 m |

  Civilians keep `civilian_death` (400 at the centre, 300 m; the tankers 600 at 375 m).
- **Who blows.** Every death through `DestructionDirector`: a pooled hull's (and the player's) from where its explosion
  starts; a capital's with the row of the section that blew (its first reactor's for a console kill), from that
  section's centre. A missile's warhead (`HitResolver`) blasts where it struck, on top of the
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
  copies do not follow a later `texture_detail` change. `CapitalLights` owns them with the switch of the outside lights (Q345, `rendering.md`
  "Lights off"): a disabled ship's stay out whatever the switch says, and whole again it shows what the switch says by then. A hall with no door
  goes out with the switch but for a craft on its way through its mouth (`set_bay_in_use`); behind a door the hall stays lit, unseen. In the tier a hulk has a dark look of its own (`FarHulls.class_of_capital`, §17.14).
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

### §22.13 Staged break-up (D12.8; T11)

A `CapitalShip`'s death is a plan played over seconds, not one blast.

- **The plan.** `CapitalBreakup.from_ship` reads the dying ship once: its sections (kind, box, state), each section's break-up
  chunk (`hardpoints.json` `chunks[]`: offset, piece; a rotor's chunk turned as the rotor stopped) and collision piece, and its
  class's row of `breakup` in `data/capitals/capitals.json`. `BreakupPlan.for_sections` (pure, seeded from the ship's name and
  type) orders the sections: the one that blew first (else the one the
  killing hit named or landed nearest, else, for a death with no point, the reactor), the rest
  outward from it nearest first, each `step_s` after the last, the reactors last after `reactor_after_s`. Each section blows as
  it goes: an explosive kind with its `blasts.sections` row, any other with the class's `structure` row
  (`BlastTable.capital_section`, scaled to the hull as the death is), a section that already blew with none. `one_blast` (the
  ancients) makes the death one blast, the reactor's row, and the rest come apart silently. `breakup.no_pieces`
  hulls leave no chunks. `StagedWreck` holds what has not gone yet on the ship's last motion.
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
- **A chunk's inside.** `core/chunk_walls.py` closes what the cut left open, so a chunk shows from every side: behind each large
  open sheet of the skin an inner wall, 2 m in on a hull of 1000 m or more, 1 m at 500 m and less, in between by length (less
  in a thin part); along each opening a rim from the skin to the wall, with a jagged lip on the ends, the holes, and the longest
  edges; a plate over a narrow opening; and a back on a small or few-faced sheet. Only what an eye outside can see gets any
  (`core/chunk_openings.py` looks from 74 directions), and a new face nobody sees is dropped, so a hull's pieces stay under 1.5
  times their skin's triangles. A face that would lie in the skin's plane is set off it, so nothing flickers. It is one
  surface, `torn`, drawn by `TornMetalMaterial` (`hull_torn.gdshader`, no maps, one material for every hull; UV's u is the
  nearness to the lip). Every capital of the catalogue gets it but the ancients (`chunk_pieces.torn_metal`): the Shadow ships
  leave no wreckage, and the Vorlon transport's pieces stay living skin. The bake closes the chunks as it writes them;
  `python3 -m tools.procgen pieces <hull>... | all` closes those of a built hull again, in about a minute each and with the
  same files. `test_chunk_walls.py` holds every built hull to all this.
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

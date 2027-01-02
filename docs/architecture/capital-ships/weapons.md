# Architecture: Factions and capital ships, weapons

Part of [Factions and capital ships](../capital-ships.md): beams, capital guns and missiles, interceptors, mines and far capitals firing (§22.6 to §22.9, §22.14).

### §22.6 Beams (D12.9; T12)

```
native/src/beam_kernels.rs   the emitters, engine-free: cycle (charge, fire, cool), target pick, the turn, the line to the first hull
native/src/beam_rows.rs      ScsBeamRows, the shell: emitters added and removed per ship, works and rate, orders, one step a tick
src/capital/beam_mounts.gd   BeamMounts, pure: a hull's beam mounts with their WeaponSpec, arc and damage scale, packed for the rows
src/capital/capital_beams.gd CapitalBeams: the emitters' rows: steps them, lands the hits, hands the lines over
src/capital/capital_weapons.gd CapitalWeapons, base of CapitalBeams and CapitalGuns: ships join and leave, works, holds, orders
native/src/capital_targets.rs what a beam or gun may fire at
src/capital/beam_console.gd  the `beam` command and the `beams` provider
src/weapons/beam_draw.gd     BeamDraw: one multimesh per kind (pulsed, sustained); looks
assets/shaders/beam.gdshader the tube: additive, bright where it faces the eye
assets/weapons/<id>.tres     a WeaponSpec per capital beam weapon of data/capitals/loadouts.json (20)
```

- **Kinds** (T03, Q53; `docs/assets-capital.md`, "Kinds and base numbers"). A **pulsed** beam lands `damage` once on the first hull
  on its line (a twin array's barrels as one pulse); a **sustained** beam stays on for `beam_on_s` and lands `beam_dps x delta` each
  tick on the first hull under its line. Each emitter charges (`beam_charge_s`: mostly 0.5 s pulsed, 1 s sustained), fires,
  and is ready again `shot_interval_s` (the cycle) after a pulse, or that less its time on after a sustained beam ends; with no
  power (`CapitalDamage.fire_rate()` 0) it is silent. Held beams: [§22.18](flown-capital.md). The `WeaponSpec` has
  `weapon_id`, `role`, `weapon_trait` and `beam_kind`, `beam_dps`, `beam_on_s`, `beam_charge_s`, `beam_range_m`,
  `beam_width_m`; turn `turret_traverse_deg_s` (deg/s: mostly 4 pulsed, 3 sustained, 45 gathered), color `bolt_color`.
- **Small beams** (`role` af, `Beam::small_craft`) part among the ships in reach first.
- [Beams in turn, on turrets, and the big gun](big-gun-and-folding-turrets.md): §22.33.
- **Mounts.** `BeamMounts` reads the hull's `hardpoints.json` `weapons[]` of kind `beam`: the place and `forward` in the body frame
  (rotating pieces at rest), the arc's half angle from the mount's `arc_deg`, else half the weapon's `arc_deg` in the loadouts, else a
  hemisphere. An anti-capital weapon's damage is multiplied by the hull's `damage_scale` (Q54). The Omega's six `ea_sweep_beam`s: two
  fore, locked ahead in its bow pods ("Locked ahead" in §22.7), and four aft hemispheres.
- **Aim and pick.** An emitter's aim is a unit vector in its ship's frame, turned toward its target at its turn rate (resting forward
  with none; a sustained beam that loses its target holds its line for the rest of its time on), so a beam sweeps after a crossing
  target. It fires once its aim is within half a degree of its order's point, else the target's center (or half its
  size's angle). It holds its order (`CapitalBeams.set_order`, the `capital` brain's target from T16) when that bears, else picks the nearest
  hostile capital, else the nearest hostile ship, in range and inside the mount's arc, every 15 ticks while it has none (staggered by
  emitter). Hostility is by what its ship perceives (`rows::seen_ix`, so a disguised renegade is left alone until it is revealed),
  from a table by the core's faction indices kept in step with `Factions`. Only a row with a target marker is a target: a hull-only
  piece (a capital's rotor) still stops a line.
- **Its own ship in the way.** An emitter that swings past a hemisphere (the battlecrab's; `Beam::past_own_hull`) or has a cone (`aim_cones`) takes no target
  behind its hull, goes off over it, keeping its time, and leaves an ordered part it cannot reach for the middle.
- **The line.** From the emitter along its aim to its range, over the core's hulls in the sweep's order (near hulls, then tier rows):
  a big hull is met on its surface volumes (`surface::sweep` on the part of the line inside its bounding sphere; the volume names the
  section, as a bolt's does), any other on 0.7 of its bounding sphere; its own ship's bodies (hull and rotors) never stop it; mines
  and sheltered ships do not.
- **Landing** (`CapitalBeams`, main thread, priority 195: after the flight, before the hit resolver). The step's hits land in one
  native batch on the damage store (M10-T75, §15.4 "The beams' batch"): in the step's order, cause `beam`, a capital's on its
  surface volume's section; friend or foe stops the line, but only a hull a bolt of the shooter's side could hurt takes damage
  (friendly fire); the turrets' attacker memory and the disguise (a renegade's beam on Earth Alliance gives it away) as for a
  bolt. Each damaged ship gets one `HitSummary` a tick (`Damageable.hits_landed`), not a `hit_taken` a hit; events end a batch.
- **Works.** A lost mount, a lost section, a disabled (hulk) or destroyed ship stops its beams: `mount_lost`, `section_changed`,
  `ship_disabled`, `restored` and `destroyed` push each emitter's `works` and the rate to the rows. `CapitalBeams.hold(ship, held)`
  holds a ship's fire. A ship out of the rows (in a pool) holds its state; a far one keeps firing from its tier row.
- **Drawing** (`BeamDraw`, a child of `World`, `_process`). One `MultiMeshInstance3D` per kind: each beam a glow and
  a core a third as wide, whiter or `beam_core_color`, at least 2 px wide (`beam_least_px`). A pulse fades in 0.4 s.
  Every line rides (`Line.ride`): its start stays on its lens, its end on what it struck (a miss
  swings with the ship). A `twin` mount draws a line from each tip, sharing the width; so does `more_tips`.
  Looks: `beam_flash_m` (lens), `beam_strike_m` (hit), `beam_pulse_m`, `beam_light_m` (`BeamLights`).
- **Fighter lances (M10-T58, Q122).** The Minbari Nial and Flyer fire green beam pulses, not bolts: a `WeaponSpec` with `role`
  fighter and `beam_kind` pulsed is a lance (`is_lance`), and `PulseCannon` fires it with the bolt's gate, capacitor, damage and
  muzzle lines (convergence too), so the rate and the damage a shot are the bolt's. They do not use the emitters above; a lance is the hit resolver's hitscan projectile (`KIND_BEAM`, M4-T12, §15.5): the whole line
  from the muzzle to `beam_range_m` (1.5 km) is one tick of flight, so the resolver's sweep lands it on the first hull, rock or mine
  along it in the tick it fires, through `Damageable.apply_hit` like a bolt (zones, sections, friend or foe, kill credit),
  and retires it. The player's is a `Projectile.fire_beam` node; every other cannon's is a lance row the core's cannon kernel adds
  (`ScsCannons.set_lance`, `Bolts::insert_owned_lance`: `last_step` is the whole line, no look, so nothing is drawn or stepped as a
  bolt; interceptors and the mines' own sweep already leave beams alone). `BeamDraw.add_lance` shows each pulse for `beam_on_s`
  (0.1 s) in the pulse batch, riding with its ship, and the resolver cuts it where it struck (`stop_lance`). Aim: the pilot's and
  the HUD's lead use `aim_speed_mps` and `aim_lifetime_s` (the reach crossed in one tick: next to no lead, no solution past it),
  the tier's rolls the same numbers, and a pilot's tactics never open fire from beyond `fire_reach_m`
  (`AiPilot.native_tactics`). Tests: `test_weapon_lance.gd`,
  `test_lance_fire.gd`, Rust `bolt_kernels` (two).
- **Threads.** All of it on the main thread from the rows of the tick's sync, in emitter order, with no randomness: 1 and 6 threads
  land the same hits byte for byte (`test_beam_threads`, two Omegas beaming each other across the seeded battle, a third of the
  hits on fighters crossing the lines).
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
  at spawn (T02 disguises fighters; T14 does capitals); mounts on a rotating piece would aim from the piece at rest; few weapons flash at the mouth (`beam_flash_m`) or the hit (`beam_strike_m`);
  interceptors never stop beams (D12.9).

### §22.7 Capital guns and missiles (D12.9; T14)

```
native/src/capital_gun_kernels.rs   the mounts' pick, aim, gate and shots, the missiles' guidance; engine-free
native/src/capital_gun_rows.rs      ScsCapitalGuns: the mounts as rows, stepped from SimCore.step_now; shots become the core's own bolts
src/capital/capital_gun_mounts.gd   CapitalGunMounts (pure): a hull's turret, fixed gun and launcher mounts with their WeaponSpecs
src/capital/capital_guns.gd         CapitalGuns (a child of World): the mounts' step and the reveal
src/capital/gun_console.gd          the `gun` command and the `capital_guns` provider
native/src/relations.rs             Relations: how factions regard each other (SimCore.refresh_relations)
```

- **Mounts.** Every `turret` and `missile` mount of a capital's hardpoints whose weapon has a bolt or launcher `WeaponSpec`
  (`assets/weapons/<id>.tres`, T03's numbers; `barrels` bolts a shot, or one after the other, each once a cycle, with `barrels_in_turn`; `burst_shots` a burst; the hull's `damage_scale` on an
  anti-capital weapon, Q54; a hull's own `weapon_damage` in place of a weapon's usual damage, its mines' too, Q185). Three shapes: a **turret** covers the cone round its base's up down to its lowest elevation (the
  usual 10 deg below the base) and slews at its traverse and elevation rates; a **fixed gun** (traverse under 90 deg:
  the Nova's 4 fixed pairs, Q71) aims only within its gimbal round its `forward` and holds targets in a
  cone 25 deg wider, so the helm can bring one onto its line; a **launcher** covers 120 deg round its cells' axis (its rounds climb
  out and turn; a torpedo tube 45 deg). Interceptor mounts are rows of the same table (§22.8), beams T12's.
- **Locked ahead, crossing at the target's range (Q196).** Parallel lines off the ship's middle line would pass either side of a small target. A mount whose hardpoint says
  `crosses_ahead` turns its *shot*, side to side only, about the ship's up axis, to meet the ship's middle plane at the target's
  range; the height never changes and nothing on the model moves. The range is the distance ahead along the bow to where the target
  will be when the shot arrives (a beam: where it is), so both sides cross at one point; with no target they are parallel. It is never nearer than `nearest_crossing_m` (m ahead of the
  body frame's origin), which the build works out against the ship's own drawn hull (`tools/procgen/core/crossing.py`: the shot's
  radius and spread, rotating pieces at every angle; one value a ship, never behind the bow).
  Every barrel has its own line there, and each shot, beam tick and far roll (§22.14) takes the range of that moment. Such a mount fires only when its turned line meets the target's hull (a charged
  beam waits), and it holds targets in a cone 25 deg round the ship's middle line for the helm; the brain sees a gun with no swing.
  The Avioki's heavy pulse lasers, the Nova's fixed pairs, the Omega's bow pods and the Hyperion's beams use it. The Hyperion's roof cannons
  tilt on a hinge instead (§22.17); the Vorchans' stand on the middle line. A hull whose guns stand high over and far under its middle
  (the exile ship's four) says `crosses_at_point` too: its shots turn up and down as well, onto the bow's own
  line, and the brain lays the bow straight on the target. The maths is `native/src/crossing_kernels.rs`.
  **A cone instead** (Q656): a hull's `aim_cones` (`loadouts.json`: the G'Quan's lasers and cannons, 30 deg) has such mounts aim themselves.
  A flown capital's mounts go through one point on the bow's line instead, up and down too ([§22.18](flown-capital.md)). `crossing_lines(ship, target)`
  (`CapitalGuns`, `CapitalBeams`) tells where the lines run.
- **Guns that turn through an arc** to one side of the ship (`rig`, `rig_up` and `arc` on the hardpoint; the Nova's swivel, interceptor
  and hangar pairs) have their own page: §22.17.
- **Pick.** On a staggered beat every 15 ticks: its ship's order (`CapitalGuns.set_order`) for an anti-capital or
  dual weapon, else the nearest hostile by rank (`rank`: a live hull of its own class first, anti-fighter guns fighters,
  anti-capital guns capitals, dual either; then a live hull of the other class; last a disabled hull or hulk; a torpedo
  capitals only), within 1.1 x its reach and its cone. A mount holding a target weighs it on the same beat and trades it only
  for its order or a better-ranked hostile. A disabled ship
  is `FLAG_DISABLED` on its row (`SimCore.set_disabled`, from `CapitalShip` on `CapitalDamage.disabled`, the one source; T65's
  extra hulk rules come through it too), so only mounts with nothing live in reach fire at it (the beams rank it last
  too); destroyed, it still blasts (Q57). Picks reuse scratch buffers (`Scratch`). Hostility is what its ship perceives
  (`rows::seen_ix`), so a renegade broadcasting Earth Alliance is passed by, launchers included (Q55). A gun's own hull (hull
  and rotors) must not hide the target: it aims at the center when that shows, else at the first of a big hull's six surface
  volume centers lying highest over its base that does (`aim_local`, in the target's frame), and looks again on each beat while it
  holds that target, as both ships turn (`aim_again.rs`); a mount whose every candidate is hidden waits 60 ticks. A fixed gun with no gimbal whose own barrel line is free takes a target hidden from it all the same: the
  helm brings that line onto it (the Vorchan's keel gun looks out through a slot under the beak's tip). A launcher is never hidden.
- **Picks a loadout asks for (Q192).** A hull's `spread_targets` lists weapons whose mounts on it spread their fire: each takes
  a target no other spreading mount of its ship holds before one they hold (`note_taken`, below the same target free in
  `rank`), so its guns share a fighter only when none is free, then the one fewest of them hold (Q194: evenly, ties to the
  nearest), and, anti-fighter, still take a capital only with no fighter in
  reach. Its `capitals_only` lists weapons that never take a fighter, not on a fighter order either (`takes`), as a torpedo.
  A spreading heavy weapon (the Primus's big turrets) finds its own capital, not the one the brain picks, but takes a target the
  ship was ordered onto (`Owner::ordered`: an attack order, *on my target*) when it can (Q209).
  Set per mount after `add_mount` (`set_mount_picks`); a hull that lists neither picks as before. The Vorchans' wing guns
  spread; their fixed accelerators keep to capitals, aimed by the brain's bow-on attitude.
- **Fire.** A gun leads its aim point (the turret kernels' `aim`, `gate`, `spread`, `shot`) and fires when its miss is within the
  target's radius (a capital: a tenth of it, at least 20 m); a fixed gun fires when its barrel's line, against the target's
  motion over the flight, meets the target's surface or one of its rotating sections (a small hull's sphere). The line
  from the trunnion to the lead point (a fixed gun's barrel line, from its muzzle) must clear its own hull, or it picks again. A launcher fires a salvo of its
  barrels between its cells' axis and the target's lead, guided by proportional navigation at its gain and turn rate until its
  bolt is spent; it launches only at a target its round reaches in 0.9 of its flight, under its range (`GunSpec::reach_m`). Every shot is an owned bolt row, landed like any bolt, on a
  capital by the section its volume names; a missile's or torpedo's warhead blasts there too (`BlastTable` rows `missile`
  and `torpedo`, `CapitalGuns.warhead_blast`). A ship's own rounds pass through its rotating sections as through
  its hull (`Rows::is_part_of`). Interceptors (§22.8) see missiles as missile-kind bolts of their weapon's toughness.
- **Tubes and stock** (Q486, Q491; `one_by_one.rs`, `CapitalTubes`). A hull's `tubes`: the tubes a launcher has, the rounds for each
  (EA 4, 40; Warlock 12, 48; Drazi 12, 60). A tube reloads by itself, `cycle_s` from the moment it fired. One weapon's launchers fire
  in turn from one stock: a captain's `apart_s` apart (the Warlock's 5 s, `captain_apart_s`), a pilot's one a press. Lost launchers take their tubes, not the rounds. `tube_mouths`, `round_rig`: each tube's round shows. **Nothing fills the
  stock** but a new ship (`Combatant.rearm`). The far tier takes from it too; the brain counts no dry launcher (`BrainMount::dry`).
- **Captains save their rounds for big ships** (Q506; `saving.rs`). A launcher that fires by itself takes no fighter while a hostile
  capital fights on within 15 km, nor one that another gun of its ship meant for fighters can hit. A pilot's order on a fighter counts first.
- **A round that speeds up** (Q216, Q726; the EA torpedo: 50 to 250 m/s in 6 s, its turn 1.2 to 0.15 rad/s; the steered missiles) leaves
  **straight along its tube** for a tenth of the way to its target (0.3 to 1 times `straight_m`), then
  turns onto its lead (`come_about`) and homes (`round_pace.rs`). `test_launch_ways`.
  `Bolts::thrusts` lets interceptors lead it.
- **Works and the disguise.** `mount_lost`, `section_changed`, `ship_disabled`, `restored` and `destroyed` push each mount's
  `works` and the rate of fire (`fire_rate()`) to the rows; `CapitalGuns.hold` holds a ship's guns. A renegade capital broadcasts
  its faction's transponder from its spawn (Q55; `CapitalShip` calls `disguise_as`), and a disguised shooter's shot at the
  player or a friend of its transponder gives it away (`Transponder.note_shot_at`), as a hit does.
- **Threads.** All on the main thread, from `SimCore.step_now` after the station turrets and before the bolts move, over the
  rows of the tick's sync, in mount order, the spread from a hash of the mount and the tick: 1 and 6 threads agree (`test_capital_gun_threads`).
- **Cost** (release library, debug Godot): about 0.6 us per mount holding a target a tick (its lead and slew), well under that
  idle; 8 Omegas (144 mounts) firing 3 km apart, median 41 to 55 us a tick (p99 about 300); held, 5 to 10.
- **Console.** `gun [info|fire [player|selection|<capital name>]|clear|hold|free]` on the `capital` command's focus; provider
  `capital_guns` (`info.md`).
- **Tests.** Rust `capital_gun_kernels::tests` (launcher reach, a round that speeds up, lead and cycle, friends and range, arcs, roles,
  orders, lost mounts and half rate, the disguise, its own hull, a hidden center aimed past, spreading picks and capitals only, fixed guns on their line, across a big hull, on its rotating section
  and past their own pods, bursts, barrels,
  salvos, torpedoes, guidance, determinism); GUT `test_capital_gun_mounts` (every gun and launcher spec against the loadouts, no
  `push`, the Brakiri's pulse lasers, the Omega's, Nova's and Hyperion's mounts), `test_launch_tubes`, `test_capital_guns` (the main scene: Omegas
  side by side hit by section and the missiles blast; a lost mount and a disabled ship; the renegade's disguise; the Nova's fixed
  guns; `test_capital_crossing`: the lines that cross, at each range and on each hull; the Nova's hinged hangar pairs abeam; two renegades, only the one that fires revealed and engaged; a disabled capital
  engaged only with nothing live in reach; a ship's own bolt through its drum; the console), `test_capital_gun_threads`.
- **Known gaps.** The `capital` brain (T16, §22.10) orders the anti-capital and dual mounts onto its target (the heavy ones at a
  subsystem when it names one, `set_order_at`) and turns the hull to bring its mounts to bear; rotating mounts: as §22.6; no muzzle flash per shot; a capital that is a tier row
  (beyond `tier_radius_m`) fires its guns and launchers as seeded rolls from these mounts (T85, §22.14); renegade capitals show the red X marks
  and red engine bells (`BellPaint`), disguised or not.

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
assets/weapons/*_interceptor*.tres  ea_interceptor (4 barrels, 0.25 s), ea_interceptor_pod (2, 0.5 s), drazi_ (2, 0.5 s), brakiri_ (0.25 s), isa_ (2, 0.375 s)
```

- **One kernel.** The grid's battery logic (§20.3) moved into `intercept_kernels` unchanged: `gather` (the shots in reach
  whose path meets a guarded hull, a hull time cached per bolt a tick), `choose_by` (a missile first, then the caller's class,
  then the soonest; the grid passes one class), `fire_battery` (the next ready barrel laid on the lead from its muzzle, the
  seeded spread, cover and this tick's takes), `pulse_hits_by` (each pulse the first hostile shot its swept sphere touches,
  found through the hit broad phase's cells; who owns a pulse and who is hostile are the caller's). `grid_kernels` keeps thin
  wrappers with the grid's true-faction relations and its "every big hull" guarded set, so its tests and recordings stand.
- **Toughness (Q81).** `Bolts.hits_left` per row, 1 by default (a node's row is read again each tick), set at fire time from the
  weapon's `toughness` for a capital gun's shot (`GunSpec.toughness`, packed spec index 18): pulse and medium bolts and missiles
  1, heavy, fixed and kinetic bolts 2, torpedoes 3, the ion cannon 10, the exile's plasma 12. A pulse that meets a shot takes one off; the shot is spent at 0. Cover lets
  as many pulses fly at a shot as it has hits left (`PulseCover` keeps the earliest meetings, at most `MAX_TOUGHNESS`, 16); a battery takes a shot again
  in the same tick only while it needs more. The grid takes toughness too (its meetings report `downed`; `TurretRows` spends
  only a downed shot).
- **The guarded set.** Per side (the battery's ship's faction) and tick: every live big hull (a row with a surface: capitals,
  their rotating sections, the station's frame and drum) its ship perceives as its own side or friendly (`rows::seen_ix`; the
  core's relations table). Fighters are never guarded. A bolt's first guarded hull and time are cached per side
  (`Side::times`), so it is swept once a tick per side; a capital's guided missile or torpedo is judged by its target, not its
  straight path: from 6 s before it enters the target's bounding sphere, by the time to the hull on its line to the mark it flies at
  (`guided_time`), as a time to the sphere is zero well before a long hull and would let no pulse on its way count.
- **The pick.** A battery (a `ROLE_PD` mount: its base's up the axis, the hemisphere over it) takes, from the shots near its
  pivot (the cell grid of the tick's shots, sorted to row order), those hostile to what its ship perceives of the shooter
  (`hostile_to`: a still-disguised shooter's shots and friendly fire are left), within its reach (1 500 m), whose path meets a
  guarded hull within 6 s; then a missile or torpedo first, then its own hull's shots before its friends', the soonest first;
  inside its arc, not covered, one its pulse meets before it hits (`in_time`), its line clear of its own hull (`own_hull_blocks`). It fires every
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
  sparks in the shot's color where they meet, the turret shot pitched 1.6 (`AudioDirector.watch_capital_guns`).
- **Known gaps.** Far capitals intercept only the far rolls' shots (§22.14); the grid's and a capital's pulses do not share cover; a
  capital's battery model has no muzzles of its own (barrels side by side); no retune (Q78, Q81): B1 and B10 report only.

### §22.9 Mines and minefields (D12.9; T15, Q20)

```
native/src/mine_kernels.rs      the mines: slots in a field's frame, triggers, touches, arming,
                                blast reach, the radar's short range; engine-free (guard test); mine_kernels/tests.rs
native/src/mine_layers.rs       the hulls that lay mines in battle: what a mount sees, when it lays;
                                engine-free (guard test); mine_layers/tests.rs
native/src/mine_rows.rs         ScsMineRows: one a field, the core's shell (step, pictures, radar, layers)
src/combat/mines/mine_field.gd  MineField (Node3D): a field's draw (a MultiMesh a kind), its static rows, what a step names landed
src/combat/mines/mine_kinds.gd  MineKinds: data/capitals/mines.json as the rows take it, the blast of each kind
src/combat/mines/mine_field_plan.gd  MineFieldPlan: where a field's mines lie, from one data entry (pure, seeded)
src/combat/mines/mine_layers.gd MineLayers: a ship's `mine` mounts joined to the battle's field
src/combat/mines/mine_console.gd the `mines` command and provider
tools/procgen/assets/space_mines.py  the two kinds' textured meshes (assets/generated/space_mines)
data/capitals/mines.json        each kind's numbers (T03's) and how a mount lays it
```

- **Two kinds, one table.** A field's mines are slots of one native table in the field's frame (offsets from its node; a
  placed field's rides the anchor, the battle's whatever the frame falls with, `world_falling`, and starts afresh when the player is
  carried to another). A laid mine keeps its ship's velocity and drifts on: every place given out is the rows' own, and each frame's
  picture is filled from them (`ScsMineRows.pictures`, only a kind that changed; `test_mine_drift`). A kind is data (`mines.json`; the blast is
  `BlastTable`'s row of the same name): `mine_prox` (60 m from the hull's surface, hostile only, 3 m body, blast 300 / 120 m)
  and `mine_energy` (dropped astern and left lying, live after 5 s, 100 m trigger, goes off by itself 120 s after that,
  blast 250 / 300 m). No mine moves under its own power.
- **What sets one off.** A hull **hostile to the layer by its true faction** (a transponder's disguise does not fool a mine, Q55)
  within the trigger of its **surface** (a big hull's nearest hit volume, a fighter's sphere), one tick in three by slot (the
  cadence `CHECK_TICKS`); any hull of any side whose body touches a mine's 3 m body, every tick along its move (a fast hull
  cannot pass through; a big hull by its volumes; a laid mine ignores its own ship's touch for 6 s); a shot (the hit resolver
  stops any side's bolt on a placed mine at rest, `MineField.strike`); a blast of any source reaching its body (the blast
  batch's `in_blast` on every field, so a death's blast sets mines off and a mine's sets its neighbours off: a field goes off as
  a chain); a fuse. The core names the mines (`ScsMineRows.step`); the mines set off wait in the rows
  for the field's landing at the end of its step, which the native blast batch runs (§22.4:
  one blast each, falloff damage and push on every hull in reach, friend or foe), and the field draws each one that went off
  (`MineField.went_off`, `DestructionDirector.watch_mines`), its fireball drifting on as the mine did.
- **When a laid mine is live**: once its time is over and its layer's hull surface has once been `clear_blasts` (1.5) blast radii away (450 m energy;
  `mine_kernels::clear_of_layers`, for good once met). Until then it is `DORMANT`, and its fuse starts only when it
  is live. A layer destroyed or gone holds nothing back but the time. A placed mine has no layer and is live at once.
- **Safe mines.** `MineLayers.make_safe` stops the trigger and the fuse of every mine a
  ship laid, at any range, and of those it lays later; a touch, a shot or a blast still sets them off. Live again, a fuse burns
  its whole length. `forget_safe` (a respawn) ends it for mines to come. Only the player gives the order (§22.18).
- **Laying in battle.** `MineLayers` joins a hull's `mine` mounts (hardpoints `weapons[]` of kind `mine`; the weapon id's kind in
  `loadouts.json` decides it) to the battle's own `MineField` (`MineField.battle`, 256 slots, made on demand). The core's
  `mine_layers::decide` runs each mount on its cycle, and every mine is dropped: it leaves at 20 m/s along the mount's forward, astern,
  and lies there. Only the G'Quan lays: its two mounts (`narn_energy_mine`, in the tips of its tails) drop one each
  every 20 s, at most 6 in play, for a warship within 4 km that closes on the mine once it is live and is astern or will pass within
  its trigger in the next 60 s (`path_s`; as the ship perceives it, so a disguised renegade is passed by). A pilot's trigger drops with nobody near. A
  layer's blast scale (`set_layer_blast_scale`, the hull's `weapon_damage` over the mine's) stays with each mine it lays. A
  lost section, a hulk or a wreck stops a mount (`MineLayers.refresh`). In a full field a new mine takes the
  place of the oldest one with no hull within its `radar_m` (`mine_kernels::oldest_alone`); with none such, the mount
  keeps its turn. A ship that is gone leaves its layers' places to the next.
- **Placing fields (data).** A scenario's `minefields[]` and a mission's `MissionApi.lay_minefield` take one entry
  (`MineFieldPlan`: `faction`, `kind`, `pattern` box, sphere, shell, ring, line or points, its numbers, `seed`, `min_gap_m`;
  `centre` the field's anchor in a scenario, `at` and `anchor` in a mission). The mines of a placed field are `StaticRows` of
  kind `MINE` (its own side and its friends' steer round them, an enemy's stay hidden, Q27) and shootable; the battle's field is
  neither (its mines move).
- **Radar (Q20).** `RadarContacts.gather` adds the mines the player's side may see from `ScsMineRows.radar`: its own and its
  friends' (any not hostile to it) always, a hostile one only within 1 km; ids below `MineField.RADAR_ID_BASE`
  (never a body). The AI's perception keeps its rule (an enemy's mine is hidden until it goes off).
- **Cost and threads.** The step is on the main thread after the capital guns and before the bolts move (`SimCore.step_now` calls `MineField.step_all`); no randomness, slot and hull order, a
  cadence counted per field: 1 and 6 threads go off alike (`test_mine_field_threads`). 500 mines through the seeded furball
  (102 rows): median 40 us a tick, p99 70 us, with 1 thread and 6 (`test_mine_cost`).
- **Console and state.** `mines [view|set_off|list|spawn|clear]`, provider `mines` (`info.md`). Tests: `mine_kernels` and `mine_layers` in cargo; `test_mine_*`,
  `test_field_mines`, `test_rocks_and_mines`, `test_bench`.
- **Known gaps.** A resting mine laid in battle is reached only by touches and blasts; a chaser's helm that steers round its quarry may pass a mine out of its
  trigger's reach.

### §22.14 Far capitals fire (T85, Q55, Q72, Q78)

A `CapitalShip` beyond `tier_radius_m` is a tier row (§17.14) with no body in play; its native helm and brain still fly and think
for it (T16). Its guns and launchers fire there as seeded rolls, its beams by their own kernel.

- **Where.** `native/src/capital_far_fire.rs` (engine-free, under the guard) is stepped by `ScsCapitalGuns.step` after the near
  mounts, over the same mounts: a ship whose row is a live tier row (not a hulk, not `FLAG_DISABLED`: no power, no fire, Q72/Q78)
  rolls once a second, staggered by ship (`STAGGER_TICKS`), on the sim clock's ticks and `tier_seed` (fe249a2a).
- **The model.** Each mount keeps or picks its target as near (`capital_gun_kernels::bears`/`choose`: the brain's order for the
  anti-capital and dual mounts, rank by role, what the ship perceives, so a disguised renegade is passed by, Q55; its arc; its own
  hull hiding the target). A fixed gun fires only with the target in its own cone (the helm's job). The shots are those its own
  cycle gives since the last roll (`turret_kernels::next_ready`: bursts, spacing, its ship's rate of fire), none owed from before: near step and rolls share the
  mounts' timers. Each bolt's line is thrown off its aim by a uniform cone (the weapon's spread), a Gaussian of half the gate's
  allowance (at a fighter: a turret's a quarter, a fixed gun's anywhere in it) and the target's unforeseen maneuvers over the flight (`FIGHTER_DODGE_MPS2`, `CAPITAL_DODGE_MPS2`), then met on the
  target's surface (§22.6's volumes; the point names its section), or a rotating piece's (an Omega's drum) when the line reaches that first, or on half a fighter's bounding radius. The aim is the brain's
  subsystem, else where the line to the center meets the hull or such a piece, else its largest volume. Raiders note misses (`note_far_shots`).
  A launcher's salvo is rounds that arrive after their flight (`Round`), with the warhead's blast at its center added to the hit
  (`set_warheads`, from `BlastTable`): out there no blast row goes off. The target's working batteries take shots at its hull along the
  part of their last way each can turn to and see past its own hull (`Guard.watch`). Friendly fire and a disguised shooter's shots are not taken (Q81).
- **Rounds and bolts share the batteries' pulses** (`native/src/capital_far_pulses.rs`, engine-free, under the guard). Each battery keeps a book of its spent
  cycles, counted from the moment an idle battery wakes. A shot takes the earliest cycles left free while it was under fire: a pulse for every
  hit it needs, one more for each miss once that is seen (`COVER_SLACK_S`), none that would come after it lands. A pulse's chance to meet comes from its spread, the distance and both radii: no fitted number.
  Rounds are settled as they land, in that order. A roll's bolts are settled together in the order they were fired (`Far.land_bolts`), after the rounds in
  reach have held the cycles they will want (`Pulses.hold`), as near batteries take rounds first. `capital_intercepts::tests::far_share` holds both to
  the near batteries' real pulses, from one shot to waves of 16 at one to six batteries: within 15 % or one bolt of a wave, and 2 % (bolts) or 3 % (rounds) on the mean.
- **A far ship's drum** has no row: each sync keeps where it stands (`Rows::far_parts`). Far lines, bolts in play, beams and blasts
  meet it, by an index past the rows (`Rows::hull_at`), and name its section; it hides a target from its own ship's guns, as near.
  A hit's place on a far ship, which picks the part it wears down, comes from the rows too (`ScsSimCore.far_pose`), not its nodes.
- **Tier rows keep their surface.** A capital's tier row has `ROLE_SURFACE` (`tier_add`), so beams and the far rolls meet its
  volumes and name a section.
- **Landing.** Far hits land on the damage store in one batch (`ScsCapitalGuns.land_far`, T75's `landing::land`, the point in the
  body's frame from its row), with one `HitSummary` (cause `bolt`) a damaged ship a tick, the turrets' attacker memory and the
  disguise given away by a hit; `BatchLanding` (GDScript) takes the batches as the beams', and a far shooter's shot at
  the player or its broadcast faction's side reveals it (`Transponder.note_shot_at`). Near guns take far rows as targets too
  (`GunWorld.tier_targets`).
- **Readouts.** `ScsCapitalGuns.far_readouts`, `far_us`, `far_land_us`, `set_far_log`/`far_log`; provider `capital_guns` (`far_*`).
- **Tests.** Rust `capital_far_fire::tests`, `capital_far_pulses::tests`, `far_share` (above);
  GUT `test_capital_far_fire` (broadside far against in play, the disguise, a hulk, the hand-over), `test_capital_far_fire_threads`
  (24 far Omegas, 1 against 6 threads byte for byte, the cost), `test_far_drum_hits`; `test_sim_core`'s guard holds the kernel.
- **Known gaps.** No shot meets a far capital's turning guns (§22.17). Far interceptors take the far rolls' shots only; a far capital's batteries do not shoot near bolts in flight, and guard their own hull only. Far beams fire by their kernel, as in play.

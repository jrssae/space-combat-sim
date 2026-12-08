# Architecture: Babylon 5 station

## 20. The Babylon 5 station (M7)

M7 as built (tasks T01 to T76 in `docs/milestones/m7-babylon-5-station.md`, decisions D72 to D78 there). Babylon 5 is an 8 km
generated station (§20.7) standing on its rail in the free-falling frame: a fixed frame and a turning drum, both big hulls in Jolt
and the native core (§20.1), with Cobra-bay launches (§20.2), the defense grid on the native turret rows (§20.3), AI, traffic and
wings that fly round it (§20.4), navigation targets (§20.5), the hull's surfaces and lights (§20.6), the hangar behind the menu
(§20.8), maintenance bots and cargo pods (§20.9), the exterior tour (§20.10) and console moves that bring the player to it
(§20.11). §20.12 lists what M7 changed in earlier systems, §20.13 the measurements and §20.14 what is carried on.

### §20.1 The station in the game (D74, T06)

```
src/world/station.gd             Station: the frame and drum bodies, hulls, marker, visuals, the drum's turn; provider and command `station`
src/world/station_spin.gd        StationSpin (pure): the drum's angle from the system's clock
src/world/station_sections.gd    StationSections (pure): the damage sections' health, a hit's section, a loss said once
src/world/station_lights.gd      StationLights: the exterior lights (points and floods, M7-T18, §20.6); provider and command `station_lights`
src/world/station_light_plan.gd  StationLightPlan (pure): the lights from the hardpoints, the floods a section can reach, the blink
native/src/surface.rs            big hulls' surfaces: packed volumes and hull planes, nearest points, the segment sweep, a turning skin's speed
native/src/surface_rows.rs       ScsSimCore.set_surface / set_surface_owner / clear_surface / surface_count / surface_volume_count /
                                 surface_distance
```

- **Placement.** `FarPropHost.place_station` builds a `Station` where the scenario's anchor puts the station (M6-T09) and dresses
  its visuals for the far field (`FarPropHost.dress_station`; the bodies never shrink). The node is shiftable and anchored, so
  rebases and an off-anchor frame's drift move it with the anchor (D65). M4's `StationStandin` stays for the bench's
  `station_scene` and the look tools only.
- **Bodies.** The manifest's `collision.pieces` become two `AnimatableBody3D`s (`sync_to_physics` off) on the rock layer: the frame
  never moves in the station's frame; the drum is set each tick at priority -50 (after the frame's sample, before the core's sync)
  to `StationSpin.angle_at(system_time)` plus a phase kept when `station spin` holds and restarts it, so Jolt moves it kinematically
  and its skin has the drum's speed. The drum's body is a node of the World beside the station, shiftable and tied to the anchor
  itself (a group member never sits inside another), placed at its pose before it joins: a rebase or the frame's drift moves it
  once, and a velocity rebase leaves its motion against the anchor (its turn) as it was. A position rebase teleports both bodies
  in Jolt (`Station._teleport_bodies` on `WorldFrame.rebased`: static for the moment they are placed where their last step left
  them, shifted, then kinematic with their node's pose as the target), so the shift never becomes a one-step velocity (240 km/s at
  4 km) that rams whatever touches them. The visual drum turns each frame to the
  same clock between ticks. Its lights are `StationLights` (M7-T18, §20.6): no light node, no light slot of its own.
- **Big hulls in the core (`ROLE_SURFACE`).** Each piece carries a `Damageable` (the frame's on the `Station` node beside the
  `Targetable`) whose row the core marks with the role `ROLE_SURFACE` once `set_surface` gave its body the hit volumes (16 numbers
  a box or capsule) and the convex hulls they were fitted to (by volume index). `Rows::surface(r)` gives a row's surface. With it:
  - `hit_bolts(hull_keys, rock_keys, rock_count, delta)` sweeps a pair's bolt against the surface in the hull's frame (hull planes
    where given, else the box or capsule, grown by the bolt's hit radius) and keeps the pair only when it hits, with where along
    the tick (a 26th column, `-1` for ordinary hulls); `HitResolver` takes that instead of sweeping the shapes.
  - The ram tracker's swept pairs leave a surface row out (no prop sweep over 4 km); a ship ramming the station is Jolt's contact.
    A contact with a turning surface (spin not 0) rams at once by `|v_ship - (v_rest + w x r)|`, the whole speed between the hull
    and the skin under it (Q9), whatever Jolt's friction made of it; the station takes nothing.
  - Avoidance treats each volume within reach as a threat at its nearest point (so a tunnel's floor and roof push equally); the
    fire lane tests the segment against the volumes; the brains' skin range to a surface is the distance to its nearest volume.
    Every other row's arithmetic is unchanged (parity recordings green); the surfaces travel with the rows into the AI job.
- **Damage (Q5).** A hit's point in its piece's frame picks the damage section whose box holds it (`StationSections.section_at`);
  the section's health falls (`StationSections.SECTION_HEALTH`, 5 000 each since T07's fix round, first 20 000), the `DamageZones` layout `STATION` shows each section's
  own share and `Silhouette.set_station_sections` draws them side on; `Station.section_lost` fires once per section. Only the
  repair crew (`Station.repair_section`, §20.9) and `station heal` give health back.
- **Babylon 5's damage (M10-T65, Q72).** The capitals' rules on the station (`StationDamage`, pure): both pieces' `Damageable`s
  share one hull (`Station.hull`, the sections' points together, 55 000) and route their hits by what they strike. The nearest
  live grid mount within its radius (`GridMountHealth.nearest`) or the `command` (bridge) or `reactor` section takes the full
  damage and the hull half; any other hit lowers its section and the hull; a lost section's hits go to the hull. The reactor at
  0 or the hull at 0 destroys the station (`Station.station_destroyed`; the destruction director draws and sets off its blast,
  `station_damage.babylon5.blast`; the wreck stays, no break-up yet), and a mission that needs it (`MissionApi.needs_station`,
  default true) ends lost ("station destroyed"). The command section at 0, the reactor at or below 10 % (Q78) or the hull below
  10 % leaves a hulk. With no power (`Station.has_power`) its grid stays off (`StationGrid.set_powered`), its lights, bay and grid
  lamps and hull glow go out, and launches, docking and civilian traffic refuse; a docking under way aborts at once (Q78: a ship
  on its way in is its pilot's again, one inside is let out off the bow, a civilian coming in turns away). No mission flag protects it. Section kinds and the blast row are in
  `data/capitals/capitals.json` `station_damage`.
- **Marker.** `BABYLON 5`, `earth_alliance`, kind `PROP`, broadcasting to 1 000 km (the AI hears it, M3-T17).
- **Cost.** Jolt's physics stage with a fighter in the tunnel, along the spine and along the drum: +11 to +31 us a tick on a quiet
  machine (one and six core threads), +43 to +91 us under load (`test_station_jolt_cost`, slow); T05's 192 shapes a piece stand.

### §20.2 Cobra-bay launches (D76, T08)

```
src/mission/launch_sequence.gd   LaunchSequence (pure): one wing's launch in the drum's frame: racks, the clamp's turn, second row,
                                 doors, the ripple, holds, the nose-first ejection, hand-off, clearances
src/mission/launch_profile.gd    LaunchProfile: timings, the stored and launch poses, the camera's phases and pools (data/launch/cobra_launch.json)
src/mission/launch_cut.gd        LaunchCut (pure): one shot variant a phase per launch, seeded shuffle bags kept per scenario run
src/mission/launch_shot_sequencer.gd LaunchShotSequencer (pure): when the cut cuts: 1 s least hold, row shots over three ejections
src/mission/launch_director.gd   LaunchDirector (Main's child, priority -45): carries the fighters, hands them over, the camera, console `launch`
src/world/station_door_leaves.gd StationDoorLeaves: the doors' toothed leaf props slid apart across the arm (M8-T02)
src/mission/squadron_launch.gd   SquadronLaunch: the squadron-launch cinematic's stages, slots, skip and hand-off (M8-T03)
src/mission/form_up_path.gd      FormUpPath (pure): a launched Starfury's scripted way to its slot: out, flip, mains, retros
data/launch/squadron_launch.json the squadron cinematic: flights, the player's door, the formation's place, its exterior shots
data/launch/exterior_launch.json the player's launch filmed from outside (the cinematic's last launch, the relaunch after a repair)
data/launch/cobra_launch.json    door 2 s, clamp turn 0.8 s into it for 1.4 s, ejection 0.3 s after the door is open and 0.75 s long,
                                 ripple 0.25 to 0.5 s, wave gap 10 s, second row 6 s
data/scenarios/station_launch.json  the player on Alpha 3 with three wingmen
```

- **Contract.** A scenario starts in a bay with `player.launch_bay: "cobra_bay_<wing>_<door>"` (or `player.launch: {"wing", "door"}`,
  read as the same name; `player.position` is then optional and only a fallback). A mission calls `await m.launch_from(wing, door)`
  (`MissionApi`, through `MissionStage.launch_from`): it resolves at the player's hand-off; in a skipped step it jumps the player to
  the hand-off and returns at once. A respawn in a `launch_bay` scenario launches again from the same bay, without the wingmen.
  `Main.controls_locked()` holds while the player is on its rack or rail; Main's shot skip (A or Start) also skips the launch.
- **Front first (maintainer, from the show GIFs).** A Starfury is stored on the rack at 90 degrees to its launch: in the door's
  frame (x across the arm, y out of the drum, z aft) its nose points along -z (to the bow) and its top along -y (toward the drum's
  axis), the station's hardpoint `forward` and `up` exactly (`stored_pose_offset_deg` checks it; 0 on every bay). The clamp turns it
  `rotate_s` (an eased quarter pitch, nose down, starting `rotate_after_s` into its door's opening, so it turns while the leaves
  slide) to the launch pose, nose along +y out through the door and top along -z; it is
  ejected nose first. Fit, from `LaunchSequence.clearances` on the Starfury's bounds and the arm as built: 2.3 m each side across the
  20 m door, 3.2 m along the 14 m door, the turn 1.9 m from the hall's ceiling and 3.3 m from the doors' plane, 11 m from the next rack's
  fighter; released `release_extra_m` (6 m) past the station's release point so its tail is 4.6 m past the arm's top.
- **A launch** (`LaunchSequence.create(hardpoints, wing, ids, profile, first_door, drum_angle, spin, seed)`): up to twelve fighters; the
  first six take the arm's racks from `first_door`, then the doors aft of it along the arm, then those forward of it (the player first,
  its wingmen next), the next six the second row behind the same doors. The doors fire in that order with gaps drawn per launch from
  `stagger_min_s` to `stagger_max_s` (0.25 to 0.5 s, a hash of the launch's seed): a ripple along the row. A fighter's door opens at its
  slot, the clamp turns it `rotate_after_s` in, and it is ejected when its slot plus `lead_s()` comes (the door's opening plus
  `eject_after_open_s`, 0.3 s, or the turn's end if later; maintainer: the launch follows the doors briskly), its door is fully open
  and no fighter of its wave started less than `stagger_min_s` ago. The turn stays 3.3 m inside the doors' plane and nothing reaches
  the plane before the leaves are fully back; open, they are out of the well and the whole 20 m door is free, 2.3 m each side of a
  Starfury's wings (`leaf_clearance`). The ejection is from rest at a steady acceleration down `rail_start`, `rail_end` and
  the release point: 23 m in 0.75 s, 61.3 m/s at the release (about 8 g), its tail clear of the door's well 0.67 s in. The second row
  moves along `staging_path` once its rack is empty, turns on the rack and fires `wave_gap_s` after the first wave's last release.
- **Sawtooth doors (M8-T02, roadmap M7-4; the maintainer's option B).** Each door is two leaves meeting on a sawtooth seam along
  the arm (trapezoid teeth as on the main docking bay's inner doors, three a leaf: 4.4 m pitch, 2.2 m deep) that slide apart
  across the arm and back under the deck; open, nothing of them shows in the well. The station says how: each bay's `leaves`
  hardpoints give a leaf's `slide` direction, its `travel_m` (11.3) and how far its teeth reach past the door's middle shut
  (`reach_m`, 1.1). `LaunchSequence.door_share(bay)` is how far a door is open (0 to 1, eased over `door_open_s`), and
  `StationDoorLeaves.set_open(bay, share)` moves the two prop instances by that share of their travel, from the places the
  manifest gives them (so it works headless). The door's states, its 2 s opening, 3 s closing and the ripple are M7's; the
  profile's `door_open_deg` is gone (how far is the station's geometry, not a timing).
- **Hold under the spine.** An ejection starts only when the arm (`cobra_arm.arms[].angle_deg` plus the drum's turn) stays out of every
  `launch_clearance` sector for the whole ejection, checked every 0.5 degrees of its sweep; otherwise the fighter holds, nose out, and
  the rest of the wave goes on in order (on one arm they come clear together and ripple out `stagger_min_s` apart). A skip under the
  spine waits on the rack, door open, and goes the tick the arm is clear. So no fighter is let go inside a blocked sector.
  The fighter's way out is held to the same sectors (M7-T12's finding): let go at the drum's surface velocity it flies straight on while
  the drum turns beneath it, so a drop (and a skip) also waits until its first 5 s of flight, sampled every 0.1 s from the release
  point, stay out of every sector out to the release radius plus `clear_distance_m` (`LaunchSequence._flight_clear`).
- **The hand-off state** is the release point turned with the drum, nose out, moving at the drum's surface velocity there (`w x r`) plus
  the rail's speed along `release_direction`, spinning with the drum; in the World, plus the station's place and
  `WorldFrame.rest_velocity()`. A played launch and a skipped one end in the same state against the drum (`last_handoff`).
- **Thrusters only on the ejection.** While carried a ship is `Ship.clamped`: `get_flight_output` reports idle, so its plumes, RCS
  puffs and engine voices (both read that output) stay cold whatever its flight model or AI asks while the clamp turns or holds it.
  The flag clears at the release; the player's main pods then burn `burn_s` at `burn_throttle` (`step_player`, Main's autopilot slot)
  unless the launch was skipped, the AI wingmen fly on from their brains.
- **Riding the drum.** A fighter on a rack or rail keeps its dynamic body but with `custom_integrator` on (no force moves it), no
  collision layers and `tier_exempt`; each tick the director sets its pose, velocity and spin (the drum's plus the clamp's turn) from
  the drum's angle before Jolt's step, so after the step it stands where the drum's body does. A rebase moves the station and the
  fighter together (nothing is kinematic, so there is no velocity spike). At the release the layers come back and Jolt flies it.
- **The drawn drum.** `Station.visual_angle(fraction)` draws the drum between its body's last two angles, as interpolated ships are
  drawn, so a fighter riding it sits on its rack on screen.
- **Camera: phases and pools (maintainer).** `LaunchProfile.phases`: rack (step `door`), rotate (`rotate`), hold (`hold`), drop
  (`drop`), exit (`release`, optional: left out 35% of launches) and chase (`release`, 1.2 s in); each a pool of `CinematicShot`
  variants with a weight and an optional `fill`. `LaunchCut.pick(seed)` takes one variant a phase from a shuffle bag (weighted draw
  without replacement, refilled when empty, never the variant played last), every draw a hash of the seed, the phase and the draw.
  The director keeps one `LaunchCut` per scenario run and seeds each player launch from the scenario's seed, the bay and the run's
  launch count (`launch seed <n>` pins it). Actors: `bay` (the player's door frame as the drum is drawn) and `fighter`. Every key has an
  `up` (`{actor, direction}`), so a launch from Beta, Delta or Zeta frames as Alpha's does; a `fill` is a `LightEmitter` in the scene's
  `LightRig` (inside the `LightPicker`'s 7 slots), lit only while its shot is on screen. 18 variants after the maintainer's review
  (4 rack, 2 rotate, 2 hold, 5 drop, 2 exit, 3 chase; 10 from the show's GIFs, the profile naming the frame).
- **Holds (maintainer: at least 1 s a camera angle; in a wave, see a few fighters launch before cutting).** `LaunchShotSequencer`
  plays a due shot only once the one on screen has had `min_shot_s` (1.0, refused below 1.0); shots that came due meanwhile are
  superseded by the latest. A row variant (`row`, subject the door row) is held until `row_ejections` (3) fighters were let go
  during it, the wave has none left, or `row_max_s` (4). Every variant's last key is held to its least hold (a row shot's to
  `row_max_s`), so the camera never falls back to the cockpit early. A first wave of `row_wave_min` (3) or more films its drop with a
  row shot (the row variants' own bag) and leaves the exit out. A unit test runs seeded launches (one fighter and a wave of four)
  through the sequencer and requires every shot on screen for at least 1 s, every row shot over three ejections, and each shot's
  subject (the fighter, or the wave's first three doors) in the picture for its whole hold.
- **Wing launches.** `launch wing <wing>` takes up to twelve Starfuries from the ally pool (`Main.ensure_free` tops it up), with the
  `ally_starfury` profile, the station's velocity (`WorldFrame.anchored_velocity`, so a wing launched while the console moved the
  frame still leaves the drum right, M7-T71) and a wing (§20.4, "Station wings"); its ripple is seeded from the wing and the sim
  time. `launch wing all` launches the four (`LaunchDirector.launch_all_wings`, one line a wing; M7-T58).
- **The squadron launch (M8-T03, D81).** `LaunchDirector.launch_squadron` (console `launch squadron [wing]`, `await
  m.launch_squadron(wing, door)`) runs one `LaunchSequence` of the squadron's ships (the player's own wingmen first, then three AI
  flights of three from `launch_wing(..., as_flights)`) while the player waits stowed inside the drum; each fighter let go is held
  out of the flight model on a `FormUpPath` (cylindrical about the drum's axis, so it never dips inside it, and round the side away
  from the spine) to its slot in a formation fixed in the station's frame (`form_up`: 650 m out at 270 degrees, level with the arm;
  the AI flights where their pilots keep them, M8-T19, the player's flight on the next flight's place). Its engines show the burn
  (`Ship.set_clamped_command`). When that launch is over (doors shut) the player launches alone, filmed by `exterior_launch.json`;
  its hand-off lets everyone go at rest on their slots. Camera phases may follow another fighter than the lead (`follows`: lead,
  wave2, last) and use the actors `formation` and `station`; pool shots fill the gaps (M8-T30). The skip puts every squadron ship on
  its slot, ends the launch with its doors shut and skips the player's launch, so it lands in the full run's end state. A skip
  held under the spine still counts as a skip at its release (no burn).
- **Camera variety and the quicker hand-off (M8-T30).** Every launch pool (`cobra_launch.json`, `exterior_launch.json`,
  `squadron_launch.json`) has two or more variants a phase (wider trailing shots, beside the arm, below the bay, the station behind
  the fighter), each with a one-line `move`; `LaunchCut` never repeats a phase's last variant, so no launch plays the set before it.
  A shot that clips the station is kept out of the pools by `test_launch_shot_clearance` (every bay/fighter variant, 54 launches).
  The controls return the tick the launch thrusters cut (`step_player`'s burn ends and calls `cut_shots`); `cut_shots()` is the one
  call that stops a launch's camera while the launch goes on (M8-T32's abort). `launch force <variant>` and
  `scripts/launch_shot_review.sh` render every variant for review. A variant's `until` (a step) ends an inside-the-hall shot once
  its fighter is out of the door; `bay_fixed` is the door where it was as the shot began (a camera fixed in space). While one of
  its shots plays, the director puts M8-T29's `CinematicKeyLight` on the shot's subject.
- **No angle 3 s or longer (maintainer, 2026-11-19).** `CinematicShot.MAX_TAKE_S` (3 s) bounds every camera angle; a shot
  flagged `feature: true` (an interesting one: the drop seen from inside, a flip and ignition, a pan along the arm) may run to
  `MAX_FEATURE_S` (5 s), and the guard lists the flagged ones for review; a shot may be
  several `takes` cut together (`{takes: [{keys}, ...]}`, with `loop` for a shot held until an event); `LaunchProfile` refuses a
  variant or a row hold that long. Between the cut's phases the director fills with other shots of the launch's pool
  (`LaunchDirector._fill`: the latest phase its fighter has reached, unplayed first; a hold shot only while held), replacing a shot
  in the tick it ends so the cockpit never shows between. `test_cinematic_shot_lengths` reads every shot written as data
  (`data/**.json`, the mission fixtures, the launch pools as held, the tour's built stops).

### §20.3 The defense grid (D75, T07)

```
native/src/grid_kernels.rs       the grid's kinds on the turret rows: the latch, the guns' pick through the brains' broad phase,
                                 the interceptors' incoming fire and choice, the batteries' barrels and muzzles, the pulses'
                                 sweep (M7-T41), the big hulls' line of fire; engine-free (guard test)
native/src/turret_rows.rs        + add_grid_mount, set_grid_free, grid_free_sides, grid_readouts, turret_kind, set_turret_out,
                                 turret_out, grid_points, set_battery_barrels, set_turret_lift, set_turret_burst; step_turrets
                                 runs the batteries; note_attackers sets the latch
native/src/surface.rs            + enters_from_outside: a line entering a volume its start is not inside
src/world/station_grid.gd        StationGrid: D75's 23 mounts from the hardpoints, their models, flashes, provider and command `grid`
src/world/station_grid_lights.gd StationGridLights (M7-T57): a flood emitter ahead of and above H1, H2 and I5; provider `grid_lights`
src/combat/turret_mount.gd       + host (the body a mount binds to), grid_kind, the intercepted signal, knocked_out
src/world/grid_mount_health.gd   GridMountHealth: each mount's own health, worn down by hits near it (pure)
assets/weapons/grid_*.tres       the light pulse turret, the heavy cannon and the interceptor battery
```

The batteries' model (incoming fire, choice, barrels, cover, the pulse sweep) is shared with the capitals' interceptors since
M10-T13 (`intercept_kernels.rs`, §22.8); `grid_kernels` wraps it with the grid's relations and guarded set, and the grid takes
the shots' toughness (Q81: a heavy bolt two pulses, a torpedo three).

- **Kinds on the turret rows.** `Mounts.kind` (and `PickMount.kind`) is `grid_kernels::MOUNT_*`: 0 a ship's turret (§18.10,
  unchanged), 1 light pulse, 2 heavy cannon, 3 interceptor battery. `add_turret` mounts kind 0; `add_grid_mount(..., kind)` the
  grid's. A grid mount binds to a big hull's body (the station's frame or drum row: a live hull, not a rigid body); its shot
  inherits the row's velocity plus the turning skin's speed under the pivot (`surface_velocity`), and its lead takes the same.
- **The latch (never first).** `TurretState.latch` holds `(grid faction, enemy faction)` pairs, written only on the main thread:
  by `note_attackers` in the sweep's order (a hit by a hostile ship on a big hull friendly to the grid, or on a friend within a
  grid gun's range of its mount) and by the batteries (a hostile shot within a battery's reach whose path meets the hull), and
  by `set_grid_free` (the console). Nothing clears it but `set_grid_free(grid, side, false)` (`grid hold`), which also drops the
  grid guns' targets. The launch copies it into the job with the surfaces' body ids; `turret_digest` hashes it.
- **The guns' pick** (in the AI job, `pick_all` now takes the brains' `Grid`): for a gun whose people are weapons free, the
  rows within its reach (1.25 times its range) from `contact::contacts_into` on the job's broad phase; candidates are live
  rigid hulls, not tier rows, not big hulls, of a hostile side the latch frees. A light pulse turret ranks fighters (radius
  up to 50 m and not of kind capital) ahead of capitals, a heavy cannon capitals ahead of fighters: each takes the other class
  only when none of its own is in reach (maintainer, after T07). Inside the arc before
  outside it, nearest first; the would-be winner's line from the trunnion is tested against every big hull's surface
  (`enters_from_outside`: a volume the line starts in does not count). Work: one broad-phase query per gun and a line test per
  improving candidate. Interceptors are not in the job.
- **The batteries** (main thread, in `step_turrets` after the guns): per battery, the core's bolt rows that are missiles or
  pulse bolts (never beams or mines), not spent, of a side hostile to it, within its reach, whose straight path over their life
  (at most 6 s), relative to each big hull, meets a surface (`time_to_hull`, swept once per bolt a tick and shared by the
  batteries). Each sets the latch, shootable or not; a ready battery picks one it can shoot (inside its arc, its line from the
  trunnion clear of every big hull, tested only for the would-be winner; M7-T40): a missile before any bolt, then the soonest
  to hit, among equals the earlier row, one a tick per battery and none picked twice.
- **Pulses, not kills at the trigger** (M7-T41, the maintainer after the show's clip). A battery's shot is a pulse: an owned
  bolt row of kind `KIND_INTERCEPT` (9), drawn by `BoltMesh` with the interceptor's look, damage 0. `grid_kernels::Battery` (one
  per battery slot, `set_battery_barrels` from `StationGrid.muzzles_for`, the model's `turret.pitch_muzzles`) holds the
  trunnion, up to four muzzles in the pitch frame and each barrel's recharge (1 s): the barrels fire in turn, the gun's interval
  (0.25 s) apart, so four pulses a second at most. A battery with no barrels set fires one down its axis, recharging as its
  interval. The pulse leaves the firing barrel's muzzle (`muzzle_point`: the mount turned as `TurretMount`'s Yaw and Pitch
  nodes) on the brains' lead (`solve`), led to where the target will be when the pulse starts to move (a row does not move on
  its launch tick), thrown off by `tk::spread` hashed from the battery's id, its shot count and the tick (no shared RNG).
  The muzzle is placed from the angles the mount shows (M8-T10), so the pulse and its flash start at the drawn barrel's tip at
  any range (placed from the trunnion lead's angles it started about 2 m beside the tip at 30 m): `lay_on` gives the azimuth
  and elevation that put the firing barrel's line through a point (a barrel 3.9 m beside the trunnion and 1.4 m over it needs
  a little more or less turn and lift than the trunnion's line), and `battery_shot` lays it through the meeting the lead gives,
  leads again from that muzzle and lays again until the muzzle settles (under 1 mm, at most 6 passes). The pulse's line is
  always the lead from its own start. No turn brings a barrel onto a point nearer the mount's axis than the barrel stands
  beside it (a projectile right overhead): there the mount keeps its azimuth and the pulse leaves the tip a little off the
  barrel's line (under half a degree at 900 m).
  Pick filter beside the arc and the hull line: a target already covered by a pulse that meets it before it reaches the hull is
  skipped until that pulse's lead time plus `COVER_SLACK_S` (0.1 s) passes (then it missed); a target the pulse cannot catch
  within its life is skipped. Numbers (`grid_interceptor.tres`): 2 000 m/s, 1 s life (2 km: the 1.5 km reach plus the target's
  own approach), hit radius 2.5 m, spread 0.22 degrees (a pulse at 1 km scatters over 3.8 m, so it misses a bolt about half the
  time there and seldom inside 600 m).
- **The pulse sweep** (`grid_kernels::pulse_hits`, first thing in the batteries' tick): the live missiles and pulse bolts are
  placed in the hit broad phase's cells (`sweep_cells::CellGrid`, each the sphere round its last move), and each live pulse in
  row order looks up only those near its own last move and takes the first of a side hostile to it that its swept sphere
  touches (`first_touch`, both moving over the tick; among equals the lower row), each projectile once. Both are spent; a pulse
  never meets a pulse, a beam or a mine. `hit_bolts` drops every pulse, so a pulse never lands on a hull or a ship (nor stops on
  the station as a friendly bolt), and the capitals' stand-in interceptors (M4) never shoot at one. The sweep uses the moves of
  the tick before, so a projectile that reached the hull on that move is already spent. `step_turrets` returns the pulses with
  the guns' shots (slots, muzzles, ids, and each shot's barrel, -1 for a gun) and four more arrays (the battery whose pulse met a
  projectile, the projectile's id, where they met, its colour); `TurretRows.step` spends each (`SimCore.spend_bolt` for an
  owned row, `Projectile.spend` for a node) and calls `TurretMount.on_intercepted(point, colour)`. `grid_readouts` gains the
  pulses fired. `turret_digest` hashes each battery's barrels (a battery adds words, other mounts none).
- **Heavy cannons** (M7-T43). Two optional settings on any gun's slot, each a no-op at its default so every other mount is as
  it was: `set_turret_lift(slot, m)` (`Mounts.lift_m`): the trunnion stands that far up the base's axis, and the line of fire
  (the pick's and the gate's, `Mounts::line_lift`, never under `LINE_LIFT_M`) and the shot start there (the heavy cannon's
  9.5 m over its recess floor, so the recess never stops its fire while the deck round it still does: the spine's collision
  leaves the recesses open); and `set_turret_burst(slot, shots, spacing_s)` (`burst_shots`, `burst_spacing_s`, with the burst
  in progress): `turret_kernels::next_ready` spaces a burst's shots `spacing_s` apart and starts the next `interval_s` after the
  last began. `WeaponSpec.burst_shots` and `burst_spacing_s` carry them (`TurretRows.register_grid`); `turret_digest` hashes
  a burst in progress only. `grid_heavy_cannon.tres`: 3 shots 0.35 s apart, a 12 s cycle, 300 a shot; a 40 m by 1.6 m green
  bolt (`heavy_pulse.tres`) and a green flash nine times the usual size (the flash pool's per-flash size).
- **Friendly bolts stop on the station.** `Damageable.stops_friendly_bolts` (the station's two hulls): `HitResolver` keeps a
  big hull's surface pair for a bolt that cannot hurt it, and such a bolt is spent with its flash and nothing else (no damage,
  no attacker note, no `hit_resolved`; `HitResolver.friendly_stops` counts them). Other friendly hulls still let bolts through.
- **Visuals and sound.** The light guns wear the Saturns' turret model (T27) at 2, the heavy cannons their oval gun
  (`grid_heavy_cannon`, M7-T43) and the batteries their own (M7-T42), each from `StationGrid.MODEL_ASSETS`,
  hung from the frame's visual piece or the drum's visual pivot (so the far dress shrinks them with the station and the drum's
  turn carries them); a gun's shot flashes its barrel through the World's `MuzzleFlashPool`. A battery's pulse glows blue-white
  at the muzzle of the barrel that fired (`TurretMount.last_barrel`, the flash pool's per-flash tint), and where a pulse meets a
  projectile a small `ImpactFlash` and a scatter of sparks (`FxSpecs.INTERCEPT`, whose emitters own their process material,
  coloured by `FxPool.tint`) both take the projectile's own colour (M7-T41). `AudioDirector.watch_grid` plays `turret_fire`
  pitched and levelled per kind, for every shot and every meeting. The light pulse turrets fire orange teardrops (`light_battery_bolt.tres`, M7-T52). The
  chase view's bolt enlargement never draws a bolt longer than 40 m (`BoltMesh.drawn_scale`), so the heavy pulse leaves its barrel
  and ends at its target, and a hit's flash grows with its damage past 40 (`ImpactFlash.size_for`, at most 9 times; M7-T51,
  `test_heavy_cannon`). The bow faces away from the sun, so `StationGridLights` (always on) hangs a warm `LightEmitter` 24 m ahead
  of and 16 m above H1, H2 and I5 in the `LightRig`'s competition, as the bays' lamps are (M7-T57, `test_station_grid_lights`).
- **Knocked-out mounts** (maintainer, after T07). Each of the 23 mounts has its own health (`GridMountHealth`: light 300,
  heavy 4 000, interceptor 200). `Station._on_hit` passes every hit to `StationGrid.take_hit` beside the section's share: a
  mount on the hit body within its radius of the hit (30, 45, 25 m) loses the hit's damage. At zero `TurretMount.knocked_out`
  sets `Mounts.out` in the core (`set_turret_out`, which also drops its target): the pick job, the gun step and the batteries
  skip the slot, so it neither picks nor fires; its model wears a dark material; `mount_knocked_out` fires once. Only
  `StationGrid.repair(name | "all")` (a mission, or `grid repair`) brings it back (`mount_repaired`). The wear is per hit, so
  it is GDScript; the per-tick skip is native, and `turret_digest` hashes the flag.
- **Mounts as target points** (for T10's raids). `ScsSimCore.grid_points()` gives `[slots, kinds, World places, alive]` for
  every grid mount in slot order from the rows as they stand (`grid_kernels::mount_points`; alive = bound to a usable row,
  live and not knocked out); `StationGrid.sub_points()` gives the same per mount with its name. T10 reads them; nothing
  aims at them yet.
- **Threads.** Threaded equals `delayed`, one thread equals six, rows, commands and the turret digest byte for byte
  (`test_station_grid_threads`). Every per-tick grid decision is native; GDScript only spends what the core named.
- **Control's orders (M8-T34).** The latch also holds the station's commands from the comms menu (`StationCommands`): `off`
  (grid people whose grid is off: the pick returns nothing and the main-thread gun and interceptor steps skip their mounts; the
  weapons-free pairs are kept) and `cover` (covering fire: a body and a radius; the pick ranks hostiles within the radius of that
  body first, nearest it first, latched or not, ahead of every other candidate; a body no longer in play covers nothing).
  `ScsSimCore.set_grid_off`, `grid_is_off`, `set_grid_cover`, `grid_cover_body`; `StationGrid.set_on`, `set_cover`. With the
  station targeted the comms menu's first ring is its commands (launch wing, recall, defense grid, fire support, shelter
  civilians, sitrep; `StationCommands.page`), and Control answers each on the comms panel.

### §20.4 AI and traffic at the station (D74, D78, T10)

```
native/src/kernels.rs            pilot::avoid at a big hull: slide_along (the wish turned along the skin), the pull-out, swept rings
                                 for a turning hull, two hulls' limits together; T38: skin_points, wall_of, wish_wall;
                                 T76: avoid_keeping_off (a wingman's friends kept off its answer), closing_wall
native/src/surface.rs            + SurfaceVolume.swept and Surface.girth, near_swept, nearest_to_avoid; T38: way_out (the rings
                                 as one solid), path_entry (a stopping path's face: volume_entry, ring_entry)
native/src/brain_behaviours.rs   + big hulls always contacts (SURFACE_SIGHT_M), the attacker first at a hostile hull, the station
                                 as a target, its mounts as aim points (Field.sub_points), detour, docking lanes (Route.precise);
                                 T38: FormationState's trail (lay_crumb, trail) and kept_apart; T76: kept_apart everywhere,
                                 swing (a slot across the leader), clear_of_burn, held_off (a hull's face ahead)
native/src/turret_kernels.rs     + PickJob.points: every working grid mount, for the brains
native/src/brain.rs              + ScsBrains.set_route_lane, restart_route
src/ai/route.gd                  + lane, lane_arrival_m, a waypoint's face and spin (add_lane)
src/targeting/targetable.gd      + SPEAKS_FOR: a body whose shots are answered at another's marker (the drum, for the station)
src/world/docking_plan.gd        DockingPlan (pure): the main docking bay's lane in and out, the freighter's lane
src/world/station_traffic.gd     StationTraffic (Main's child): dock, undock, freighter, raid, scramble, the run (M7-T56);
                                 command and provider `traffic`
src/world/liner_traffic.gd       LinerTraffic (StationTraffic's, M10-T53): the Asimov liners' visits and their shuttles' trips
src/world/liner_visit.gd         LinerVisit: one liner's record (phase, stay, its shuttles' legs and trips) and console line
src/world/liner_schedule.gd      LinerSchedule (pure): the seeded waits, pairs, stays and names of the liners' visits
src/world/station_call.gd        StationCall (pure, M10-T101): how a hull calls (docking bay, cargo bay, standoff); cargo state
src/world/standoff_area.gd       StandoffArea (pure, M10-T101): where oversize hulls hold station (the liners' spots)
src/world/cargo_load_time.gd     CargoLoadTime (pure, M10-T101): a load's time, the cargo pods' own job run off screen
src/world/cargo_bay_host.gd      CargoBayHost (Main's child, M10-T101): the player's cargo visit (start, autopilot, pods, abort); `cargo`
src/world/cargo_visit.gd         CargoVisit (pure, M10-T101 Q127): a cargo visit's stages and work clock, the back-in command
src/world/station_airlock.gd     StationAirlock (M7-T25): the docking bay's inner doors in play, the void's bounds (holds, M7-T62)
src/world/airlock_doors.gd       AirlockDoors (pure): how far open, opening while any ship asks; AirlockLeaves slides the props
src/ship/ship.gd                 + inside_station (M7-T62): SimCore.set_sheltered, native FLAG_SHELTERED
src/mission/launch_director.gd   + launch_wing's station wings and the player-led wing (M7-T58), launch_all_wings
src/ai/wing.gd                   + resize, fill_order (M7-T58, T74); close_gaps, lost_callsign (M8-T13)
src/props/freighter_cargo.gd     FreighterCargo (T30): a Saturn's cargo off its hull for the bots, its hull shown as its other chunks
src/props/cargo_ferry_plan.gd    + CargoFerryPlan.for_freighter (T30, pure): one CargoTrip a pod, from the chunks' boxes
src/props/cargo_trip.gd          CargoTrip (pure): a pod's path, its bots' holds and routes, the tank's turn, the way home
src/props/ferry_pod.gd           FerryPod (pure): a carried pod's place along its trip; waits, moves, dropped, done
src/props/cargo_ferry_job.gd     CargoFerryJob (pure): pod by pod with a crew of two bots
src/props/cargo_pod_motion.gd    CargoPodMotion (T30's BotFerryMotion, T34): a pod flies out, holds the cargo, lets go in a fight, comes back
data/station/traffic.json        the run's ships and spacing, its kinds' weights, the wings scrambled
```

- **A big hull is always a contact.** After the nearest-k pick a think adds every row with a surface whose skin is within
  `SURFACE_SIGHT_M` (2 km) of the ship (`Field.surface_rows`, listed once per rows version), in row order. So the station
  reaches avoidance, the fire lane and the attack in any crowd, and from beyond 5 km of its centre.
- **Avoidance at a big hull** (`pilot::avoid`; every other row's arithmetic is unchanged). For each hull among the contacts:
  - its points to keep off: the volumes as they stand, or for a turning hull the **ring each volume sweeps** about the hull's
    +z (`SurfaceVolume.swept`: from the hull's points where the volume has one, else its box or capsule), so a ship never
    waits where an arm comes round. **The rings are one solid** (T38, `surface::way_out`), each grown by the keep-off so the
    gaps no ship fits are filled: a ship among them is pushed one way only, the shortest way out of the whole (inward only
    into a hole round the axis wide enough to fly, never across the axis), and a ring that would push it back in is left out;
  - **the skin point used** (T38, `skin_points`): of the near points and the face the ship's **stopping path** meets
    (`surface::path_entry`: the path over a quarter turn, a second and the stop, swept against each volume or ring grown by
    the keep-off; a thin plate met face on, whose nearest point is an edge), the one the ship has least room to stop short of
    at its speed; a point its way passes wide of is no fall. The nearest point is a wall as well;
  - **slide**: within `SLIDE_BAND_M` (60 m) of the keep-off distance (radius + 15 m) the part of the wish that heads into
    the skin is turned along it, wholly at the keep-off distance, at the wish's speed; head on, the ship's seeded side
    picks the way;
  - **pull-out** (`Avoided.pull_out`): closing on that point at `c` (the fall `skin_points` found) with less room than
    `c * turn_s + c^2 / (2 a_retro)` (a quarter turn and a second, then the retros), the wish loses all of its way in, may
    change the ship's way along the skin by no more than `c` (T38: the stop comes first), and the brain re-seeks it on every
    thruster with the nose turned to the burn and the trigger off;
  - **the wish's face** (T38, `wish_wall`): a wish whose own path leads at a face with too little room to stop short of it at
    the wish's speed makes that face a wall, so the wish is turned off the skin before the ship falls at it;
  - each near volume (or ring) is a threat at its nearest point, as T06 built;
  - at the end what is left of a way in to any hull within the band is taken out of the sum, the nearest hull last.
- **The detour** (`brain_behaviours::detour`, attacks only). When the straight way to the run's goal, tested to 83 m short
  of it, enters a hull among the contacts, the wish is replaced: out to beyond the girth (`Surface.girth`, the farthest any
  volume reaches from the axis) of every hull in sight plus 83 m, then round the blocking hull's +z the shorter way to the
  goal's side, drifting along the axis toward it. It counts as avoiding. A goal on the hull (a mount) is so reached from
  its own side, and the slot between the spine and the drum is never a way through.
- **The wing at a big hull (T38).** With a big hull among the contacts `FormationState` lays the leader's point every 0.25 s
  (64 kept, relative to the first resting hull's place, so a rebase leaves them; dropped when no hull is in sight). A wingman
  whose slot lies inside or within 55 m of a hull's skin, or whose straight way to it enters a hull grown by its keep-off,
  **trails**: it flies (nose to the way, at the leader's speed plus a closing of 0.4 /s on the error, at most 60 m/s) to the
  newest point it reaches in a straight line that is at least 0.5 s plus `1.5 * (|slot| + max(slot.x, 0)) / speed` old, so the
  wing goes in file; with none, the detour toward the slot; back on the slot once it and the way to it are clear (`describe`:
  `trailing`). Near a big hull, trailing or in formation, a friendly ship it is closing on within the room a stop across the
  nose takes (the urgent turn, then the side thrusters) is a wall its wish may not close on, and one within 50 m is pushed off
  at up to 40 m/s (`kept_apart`). (T76 keeps friends off everywhere, below.)
- **The wing forming up (T76).** Formation flight, anywhere:
  - **friends kept off** (`kept_apart`): T38's wall away from big hulls too (`pilot::closing_wall`: a friendly ship it is
    closing on within 50 m plus the room a stop on the side thrusters takes, after a 1 s settle, or near a big hull after the
    urgent turn as well, is a wall its wish may not close on), and one within 50 m is pushed off at up to 40 m/s; a big hull's
    row is no friend. The avoidance filter keeps the same friends off its answer (`pilot::avoid_keeping_off`, before the
    hulls' walls, which keep the last word; `pilot::avoid` is it with none, bit for bit);
  - **coming round** (`FormationState::swing`): a wingman within three times its slot's distance (plus 50 m) of its leader
    whose slot lies more than a quarter turn round the leader from it (the leader turned about) flies for a point 45
    degrees on round the leader at its own distance, easing toward the slot's, over the leader's top from its left and
    under it from its right (the axis kept until it is within 20 degrees of the slot), so the arms pass on different levels
    and an arm's ships on their own circles;
  - **out of a burning leader's way** (`clear_of_burn`): while the leader burns toward the wingman harder than 8 m/s^2 (turned
    about, it brakes back into the wing faster than a wingman still turning can), the wingman's aim keeps 50 m off the line
    the leader comes along;
  - **a big hull held off** (`held_off`, trailing too): a wish whose stopping path meets a hull's face (`path_entry` grown by
    the keep-off and `SLIDE_BAND_M`, or by the keep-off inside that band) closes on it no faster than the ship could still
    stop short of it (the urgent turn, then the retros); along the face it is left alone. A wing whose leader flies into the
    station holds off instead of following it in and leaving avoidance to pull it out.
  The GDScript reference (`BehaviourFormation`, `AvoidanceMath.filter_seen(keep_friends)`, `ScsPilotKernels.avoid_keeping_off`)
  flies the same away from big hulls (`test_brain_think_parity`); no parity recording holds a formation, so none moved.
- **Raid targeting (maintainer).** `AttackState.score`: with a hostile big hull among the contacts, the last attacker
  inside `KEEP_ATTACKER_S` gets `ATTACK_W_ANSWER` (1.0, above every other term); when that attacker is the hull itself (the
  grid's guns; the drum's shots name the station through `Targetable.SPEAKS_FOR`) the hull is the target though no rigid
  hostile list holds it. `AttackState.hull_aim`: a run on a hull aims at the mount it aimed at last while that works, else
  the nearest working mount on a hostile hull (lower slot on a tie), else the hull's nearest skin; the point's velocity is
  the row's plus the skin's (`Tick::velocity_at`); the run is the gun run (approach, break, extend), never the slash. An
  objective that is a hull is transited to until its skin, not its centre, is within sensor range. The mounts come from
  `PickJob.points` (taken at the launch: taken, live, not knocked out, any grid kind) resolved to rows in the job before the
  pass (`Field.sub_points`).
- **Docking lanes.** `Route.lane` makes `PathState` fly `fly_lane`: velocity along the leg from the last waypoint at the
  route's cruise, the sideways offset pulled in (gain 0.5 /s, at most half the speed), back toward a waypoint it overshot;
  into a waypoint with a hold the speed falls as `sqrt(2 a d)` on 0.4 of the weakest of the retros and side thrusters (never
  under 3 m/s); thrust on every axis. A waypoint's `face` (World) is where the nose points on the way to it and while it
  holds, and no way is made until the nose is within about 25 degrees of it (a freighter turns, then backs in); its `spin`
  (World, rad/s) is matched about the nose (`brain_maths::match_roll`) and the hull's top is brought to the +y of the
  turning hull among the contacts (`align_roll`). A waypoint is reached within `lane_arrival_m` (15 m), or, without a hold,
  when it lies behind along its leg. A lane given in place of another route starts at its first waypoint
  (`restart_route`). On a lane the big hulls are left out of avoidance.
- **`DockingPlan`** reads `main_docking_bay` (points in the drum's frame, on its axis: moved by the drum's pivot) and
  `cargo_bay` (frame). Docking in: the approach's far point, its near point, the mouth, then a hold in the black void behind the
  inner doors 145 m short of its back wall (`main_docking_bay_airlock`), the drum's turn asked from the near point on, 45 m/s to
  the far point and 20 m/s from there (M7-T25: a hull's brakes are weaker than the lane's braking plan assumes). Out: the
  reverse, from the void. Freighter: the approach's far point, a stop 700 m
  short of the hold point, the hold point with the nose away (at most 1800 s: the traffic sends it on when the bots are done),
  the far point again; 20 m/s.
- **`StationTraffic`** starts ships from the pools with the `civilian` profile and a route, marks them `tier_exempt`, and
  steps its own few entries a tick: a transit that ended takes the lane; a docking ship asks the main docking bay's inner
  doors open (`StationAirlock`, M7-T25: `AirlockDoors` stepped each tick, the leaves slid each frame, timing in
  `data/station/airlock.json`) once its nose is 400 m from them, lets go once its tail is 3 m past their plane, and goes back
  to its pool (`docked`) when they have shut; an undocking ship waits in the void until they stand open, turning with the drum
  (M7-T61: a lane's hold that asks for a turn keeps the roll; the brake stopped it, and the Narn transport's 46 m span, left
  25 degrees askew, met the doorway's edge), and lets go once wholly out; a freighter in the hold at the bay has its cargo carried (`FreighterCargo`, `freighter_unloading` or
  `freighter_loading`) and, when the bots are done, flies its lane's last leg (a new lane from where it holds); a lane that
  ended leaves through the gate (`Jumpgate.departure_route`, `send_departure`) or 12 km straight on, then the ship is
  released (`undocked`, `freighter_left`). `raid(n, scramble)` acquires raiders with the station as objective, out of the
  gate when there is one. **The run (M7-T56)** runs while the `EncounterDirector` is on with `station_run` (or `traffic auto
  on`): `lane_ships` (5) civilians on their way between the gate and the station, placed along the line from a lane's first
  point to the gate when it starts (arriving and leaving by turns), then one more (through the gate to the docking bay or a
  Saturn to the cargo bay, or undocking) whenever one has docked or left, at least `lane_spacing_s` (40 s) apart, one freighter
  at the bay at a time, no undocking while a ship is in the bay's void or tunnel. Arrivals keep 600 m to one side of the run's
  line and departures to the other (`RUN_SIDE_M`; out of and into the gate 3 km off it on their own side), so they never meet
  head on; an arrival flies in on a lane-style route (kept to its legs) that slows into an entry point 3 km out on its lane's
  axis before the lane takes over (before M7-T56 a ship from the gate crossed the axis at 120 m/s, overshot the lane's first
  point and rammed the drum beside the mouth, every time). The docking bay takes one ship at a time: arrivals wait at their own
  points along its axis (700 m apart, one past every docking ship still on its way in) and take the lane only when no ship is on
  it, in the tunnel or in the void, docking or undocking. A ship sent on after a lane gets a new route
  that starts at its first waypoint (`BehaviourFollowPath.attach` resets on a different route, `AiPilot` restarts the native
  slot): before M7-T56 a departing ship took its lane's end for its departure route's and was let go 5 km out.
- **Liners (M10-T53, Q85; `LinerTraffic`, numbers in `data/station/traffic.json` `liner`).** An Asimov liner's call is a
  `LinerVisit` (liner_visit.gd) that `StationTraffic` steps with its own ships: phases `gate`, `inbound`, `holding`, `outbound`.
  - **The liner** is a `CapitalShip` built when the gate's arrival vortex is open (`Jumpgate.request_arrival`,
    `bring_through`), out of the low-attention tier for its visit and flown by its helm's orders (`CapitalShip.set_course`),
    which `LinerTraffic` gives twice a second: at traffic cruise (120 m/s) toward its **standoff spot**, slowing by
    `sqrt(2 a d)` with `brake_mps2` 0.2 (the hull's retros give 0.3), its bow turned at the docking bay's waiting points for
    the last 600 m, then holding there. The two spots are 2.5 km to the gate's side of the docking lane, 1.5 km above and below
    its axis and 3 km out from the mouth (station frame `[2500, +-1500, -6500]`): off the sphere, between the run's two sides
    and clear of both lanes. About 11.5 min from the gate to the spot. Leaving, it flies to a point 6 km out on the gate's
    axis and on through (`Jumpgate.send_departure`; the vortex opens for it as for any departure); one the vortex did not
    take (an arrival had the gate) is let go 1.5 km past it. A pair comes out of the gate one at a time (3 km apart) and
    leaves 8 km apart, and no liner comes out while another flies out toward the gate (the two ways share its axis).
  - **The shuttles** are the hangar's own two (`CapitalHangar`, its `auto` off: `launch`, `recall`). Let go ahead of the bay
    a craft gets a `civilian` pilot (`AiPilotDriver.brain`) and joins the docking bay's queue as any docking ship
    (`StationTraffic.adopt_docking`: a waiting point, the lane in its turn, fighters first). Behind the shut inner doors it is
    not released but kept inside (`shuttle_inside`: no collision, clamped, `inside_station`, held 400 m behind the void in the
    hull, where no ship in the void meets it) for `inside_s`, then sent out as an undocking ship (`send_out`) once the bay is
    free; at its lane's end `StationTraffic._leave` hands it back (`take_home`): a route to a point 500 m ahead of the liner's
    bow, where the hangar takes it in (its entry stays on the traffic's list as kind `shuttle` until then). Two trips each
    (unload, load), `aboard_s` between them; no trip starts once the stay is over, while Control shelters the civilians or
    while the station has no power. Both shuttles' two trips take about 19 min, so a stay at the short end of its range
    runs on until they are home.
  - **The schedule** (`LinerSchedule`, pure: hashes of the session seed and the visit's index) runs on the traffic's clock
    while the run is on: the first visit 2 to 15 min in, the next 10 to 30 min (20 on average) after the last liner of a
    visit left its spot, none while a liner is at the station or on its way in; one visit in ten brings two, never more
    (`MAX_AT_ONCE`, the console included), each with its own spot and name (`data/ships/names.json`, so liveries and bar
    counts vary); a stay is 15 to 30 min at the spot.
  - A liner disabled or destroyed ends its visit where it is, and its shuttles out leave through the gate as civilians.
    A liner is placed with its hangar empty and stocked on its first look, each launch taking a free shuttle from the pool
    (`Main.ensure_free`): a hangar placed stocked builds its craft into the pool anew, two more ships every visit.
    Cost: `LinerTraffic`'s own tick is 3 to 6 us with a liner in play (`traffic.liner_mean_us`), nothing with none; the
    liner and its shuttles fly on the native rows as any capital and pooled ship.
  - Console: `traffic liner [near|show] [stay_s]`; state in `traffic.liners`. Tests: `tests/unit/test_liner_schedule.gd`,
    `tests/integration/test_liner_traffic.gd`, `test_liner_visit.gd` (slow: a whole visit, gate to gate).
- **Cargo carried to the cargo bay (T30, maintainer 2026-11-14; the carriers are cargo pods since T34, below).** Any of the five Saturns (`DockingPlan.freighter_types()`;
  the traffic draws hull and unloading or loading from the session seed) holds at the cargo bay while the station's bots carry its
  cargo between it and the bay's back wall; nothing flies by itself.
  - **Cargo** is the break-up chunks named `pod*` and `tank*` (`FreighterCargo.is_cargo`): a Saturn 3's three pods, a Saturn 4's
    two pod blocks or tanks, a Saturn 8's four. The transports' blocks of two pods are carried whole (no generator change). The
    hull is hidden while its cargo is off; the other chunks ride the ship; a pod on the hull is the ship's child, a carried one is
    in the station's frame (with the bots, physics interpolated, stepped after the fleet, `PRIORITY` 50).
  - **`CargoFerryPlan.for_freighter`** (station frame, from the chunks' boxes and the collision shapes not inside a cargo box):
    pods come off nearest the bay first (unloading; loading is the reverse). A pod longer than `LONG_POD_M` (60 m) has two bots,
    at the end toward the bay and the far end, else one; each holds `STANDOFF_M` (8 m) off its end. The pod slides aft clear of
    mounts in its front (a Saturn 3's pylons), lifts outboard (the first of `LIFTS_M` whose aft sweep keeps `SWEEP_CLEAR_M` from
    the boxes and the pods still on), slides aft past the stern, eases onto the bay's middle and goes in until wholly behind the
    back wall; it stops at the corners off the hull. A bot whose end is boxed in on the hull (`GRAB_CLEAR_M`) takes hold after the
    lift. A tank turns 90 degrees onto its side over `ROLL_LENGTH_M`, done `ROLL_DONE_M` before its leading face reaches the
    mouth, so it fits the 26.7 m opening. Empty bots come out of the wall on their lanes, behind the stern, and in from the side
    (stepping outboard until the way clears the boxes by `BOT_CLEAR_M`, the last leg as clear as the hold).
  - **`CargoFerryJob`**: one pod at a time with a crew of two `CargoPodMotion`s in the station's `CargoPodFleet` (T34; one idle for a short
    pod); the next trip starts when the pod is done and the crew is back inside. `FerryPod` moves only while every bot it needs
    there holds it (they hold `GRAB_S` first); bots holding it sit at their fixed offsets. Loading lets go of a bot at its grab
    point and the last on the hull, then the bots fly home empty; the hull mesh comes back when the last pod is on.
  - **Fighting** (the fleet's alarm, `bots hide`): with the pod's leading face more than `DROP_SHORT_M` short of the mouth its bots
    let go and hurry home (the far bot over the pod), it waits where it is, and after the quiet they come back along the same way
    and carry on; nearer the bay they carry it on inside (unloading) or back inside (loading). An empty bot turns back as before.
  - **Clearance** (`test_cargo_carry_clearance`, every pod of the five hulls, against the station frame's and the Saturn's chunk
    meshes): bots 8 m from the hull and 5 m from the Saturn and from a pod they let go of; a carried pod 5 m from the Saturn after
    its lift and 8 m from the hull outside the bay, 4 m in the bay's mouth (17.2 m of pod in a 26.7 m opening).
  - **To watch it** (`traffic freighter <type> show`): the Saturn starts 300 m short of the hold point backing in, the bots leave
    the wall at once (`FreighterCargo.start(early)`: the pods wait, `FerryPod.berthed`), and when it holds `berth` plans the job
    again from exactly where it stopped (`CargoFerryJob.replan`, the bots go on along the same lanes); the player is put beside the
    lane (`StationTraffic.view_cargo_bay`). The first pod is taken about 75 s after the command.
  - Ambient as the bots: no body, target or row; GDScript (a pod and two bots a tick).
- **Cargo pods carry it (T34, maintainer 2026-11-14; accepted live).** The carriers above are cargo pods (T33's 6 m craft), not
  maintenance bots; the bots are the repair crew only (T35). `CargoPodFleet` (the station's child beside `Bots`) holds the
  `CargoPodCraft`s (`CargoPodRig` on a node following its `CargoPodMotion`, T30's `BotFerryMotion` renamed; `CargoPodScene` is T11's
  cargo scene, `pods cargo` or `bots cargo`), on the frame, launching from the cargo bay's back wall and landing there; it reads the
  crew's `BotAlert` log and clock, so fighting stops both alike (`pods hide` holds the pods in). A pod holds an end face at its centre,
  hands on it (`CargoFerryPlan.HOLD_REACH_M` 3.85 m off, `GRIP_BELOW_M` 0.40 m above the middle, turning with a rolling tank; tied to
  the rig's `grip_point()` by `test_cargo_pod_grip`), and comes the last `APPROACH_IN_M` (10 m) straight in, nose first. The arms
  (pure, in the motion): reach and open over the last 20 m, shut over 1.25 s once holding (within `FerryPod.GRAB_S`), held while
  carrying, opened standing still 1.25 s on letting go, then folded flying off (at once in a fight). Clearance is measured over the
  craft's body and hands (5 m from the hull, 2.5 m from the Saturn; least 10.6 m and 3.0 m).
- **Station wings.** `LaunchDirector.launch_wing` makes (once) a `Wing` of the arm's name with eleven slots, engage at
  will, and joins each of the twelve as it is taken from the pool: the first leads. `WingDirector.refresh` briefs them as
  any wing.
  A wing the player leads (Alpha, the player its Alpha 1; M7-T58) is not made again: it grows to eleven slots (`Wing.resize`, which
  never cuts a flown slot) and the launch fills its empty slots in `Wing.fill_order` (M7-T74: the shorter arm of the V first,
  nearest the leader, the centre slot last), each named for its slot, or for the wingman whose loss left it empty
  (`WingDirector.callsign_for`), and briefed with the wing's
  order, so the launched ships take the player's orders (keys 1-4, the comms menu, `wing order`); a launch that fails gives the
  slots back. `traffic scramble` and a raid's scramble take the same path. `launch wing all` launches every arm's wing.
- **Inside the station (M7-T62).** A ship whose origin lies in the docking bay's black void behind the inner doors
  (`StationAirlock.holds`, the one test of that boundary; `StationTraffic` checks it each tick for its docking and undocking
  ships) is `Ship.inside_station`: it flies on, but `SimCore.set_sheltered` gives its row `FLAG_SHELTERED` in place of an active
  hull, so no brain, turret, cannon, radar contact or hit sweep sees it, `Targetable` reports it unavailable and it is never a far
  dot. It comes back once out past the plane; the pool clears the flag on parking. `traffic status` counts those inside.
  Test: `test_station_sheltered`.
- **A start through the gate waits for the vortex (M7-T70).** `traffic dock` without `near` asks the gate for an arrival; the ship
  is taken from its pool only once the vortex has opened (a few seconds), so the reply and `traffic status` say "waiting for the
  gate" (`StationTraffic.waiting_for_gate`) until then (`test_station_traffic`).
- **Threads.** All of the above per tick is in the AI job on the frozen rows; `Field.sub_points` is filled in the job
  before the pass. Threaded equals delayed and one thread equals six (`test_station_threads`, `test_station_grid_threads`,
  and T38's dive among the arms in `test_station_wing_follow`). No recording in `tests/fixtures/` moved.

### §20.5 Navigation targets and the hold-X interaction (T27)

- **Navigation targets.** `Targetable.Role.BEACON` is every navigation target: the nav buoys, the jumpgate (`Jumpgate`
  sets it) and the station's two bays. `TargetCategories` puts them under NAVIGATION before any faction rule, so a gate or a
  bay is never CIVILIAN or ALLIES. The bays are `NavPoint`s (a `Node3D` with a navigation `Targetable`: neutral, kind PROP,
  heard as far as the station's beacon, the anchor's rest velocity as its own) that `Station` puts at the main docking bay's
  mouth (on the drum's axis, plus its pivot, so the turn never moves it) and the cargo bay's entry: `BABYLON 5 DOCKING BAY`,
  `BABYLON 5 CARGO BAY`. A bay is a place, not a thing: `NavPoint` tells the core (`SimCore.set_navigation`, native
  `ROLE_NAV`), and avoidance skips those rows, so a docking ship flies its lane through the mouth (the radar, targeting and
  the brains' other reads still see the row; no existing body takes the role, so no recording moved). The station's own
  marker is unchanged. `TargetReadout.role` carries the role to the HUD: a
  navigation target is drawn as a diamond round its box in the NAVIGATION colour (`HudFrame.target_nav`), not corner brackets;
  the radar's dots keep their faction colours.
- **The interaction.** `Targetable.interaction` holds a `TargetInteraction` (`kind`, `label`, an `offered` and an `action`
  Callable); with no action it is a placeholder whose `run()` answers `not available`. The docking bay's `dock` docks the player
  (M8-T06), the cargo bay's `cargo` starts a cargo vessel's cargo visit (M10-T101, below); an interaction's `hold_s` above 0 replaces
  the settings' 2 s hold (`InteractionHost.hold_s()`, which `Main` gives `HoldInteract` each tick). The gate's is the player's jump: `Main` gives each
  placed gate one offered while it is targeted and no jump runs, whose action is `JumpgateHost.start_jump(gate)`.
- **Reach (maintainer: no button prompt out of range).** Each interaction has a reach (`TargetInteraction.range_m`): the gate's
  request range (`GateJumpRequest.range_m()`, 2 km, M7-T28), each bay `Station.BAY_REACH_M` (2 km). Out of reach nothing is
  offered: no button prompt, no bar, and X is auto-track alone; the prompt line is a plain status (`JUMPGATE: 3.4 km — CLOSE TO
  2.0 km TO JUMP`, `InteractionHost.status_text`). Within reach it is `HOLD X / SHIFT / MOUSE 4: JUMP`.
  The gate's reach is live (`TargetInteraction.reach`, `current_range_m`): farther out closing fast (M8-T18, §19.10).
- **The approach cue (M8-T18, D84).** `ApproachCue` (pure, `src/hud/approach_cue.gd`) reads the ship against the selected
  interaction target's rest (the anchor's velocity), its live reach, the ship's retros (`StoppingDistance`, a second's reaction)
  and, for the docking bay, its lane (`DockingDirector.lane_axis`, a 60-degree cone): closing speed, time to reach, stopping
  distance, the closest approach on the present course and one state, `ON COURSE`, `BRAKE` (the stopping distance is within two
  seconds' flight of the room left), `OVERSHOOT` (it can no longer stop inside the reach) or `ADJUST COURSE` (the course misses the
  reach or the lane). `InteractionHost.cue()` makes it once a frame for the HUD: the prompt or status line gets
  `— +450 m/s  BRAKE: HOLD <brake keys>` while the ship moves; `HudFrame.cue_*` draws the readout and a bar (fill: stopping distance,
  tick: room left) under the navigation diamond and on the cockpit's target panel. Providers: `interact.cue`, `cue_*`, `reach_m`;
  `gate.cue`, `gate.reach_m`.
- **Picking one.** `TargetInfo.interaction_kind` carries the interaction's kind. In the target menu's NAVIGATION ring an entry
  that offers an interaction is a target pick (`ACTION_TARGET`), a plain nav buoy still the waypoint (M5-T25), and the ring
  lists the places that offer an interaction first, then the nearest buoys (`TargetCategories._priority`), so a crowd of
  buoys never pushes the gate 50 km out off its five slices. The wheel, target ahead and the console reach them as any target;
  the target button's tap stays the nearest enemy.
  The menu's preview names what each is: the gate reads `Jumpgate` and draws its own wireframe, a bay reads `Docking bay` or
  `Cargo bay` (`NavPoint.class_text`, the `class` fact) with no hull of its own to draw.
- **Tap and hold.** `HoldInteract` (pure) splits X: a press that starts while nothing is offered toggles auto-track at once,
  as before; a press that starts while the selected target offers its interaction taps on a release within
  `settings.target_hold_s` (0.35 s, the target button's split, so both tap-or-hold buttons feel alike), fires
  `UiCommand.interact` once at `settings.interact_hold_s` (2 s), and is cancelled by a release in between or by the offer going
  away. `UiCommand.interact_progress` (0 inside the tap window, so a tap never flashes the bar) is the bar.
  `InputAdapter.interaction_offered` is set each tick by `Main` from `InteractionHost.offer()`; `ControlLock` drops both.
- **`InteractionHost`** (Main's child): the offer (the selected marker's interaction while it is offered, the player alive and
  the controls free), `run_offered()` on the hold, and the prompt line: `HOLD <buttons>: <label>`, the buttons named from the
  live bindings (`BindingNames.of_action(autotrack)`: `HOLD X / SHIFT / MOUSE 4`, keyboard parity), or for 3 s the answer of one that
  did not run (`BABYLON 5 DOCKING BAY: NOT AVAILABLE`), on the acknowledgement's line. The bar (`HudSurface.INTERACT`) runs
  across the top of the window, 60 % of its width, above the status line, in both views.
- **Keyboard parity (maintainer).** Every action the pad has, the keyboard and mouse have: the hold is the `autotrack` action, so
  Shift and Mouse 4 tap and hold exactly as pad X does. `test_keyboard_parity` checks every built-in layout (an action on the pad
  has a key or mouse button; pitch and yaw are the mouse's motion) and drives Shift through `GodotInputSource`.
- **Console.** Provider and command `interact` (`status`, `run` as a completed hold, `hold [s]`: X held that long through
  `InputAdapter.console_hold_s`, for scripts and captures). Tests: `test_hold_interact`, `test_nav_interaction`,
  `test_nav_targets`, `test_gate_jump`, `test_jumpgate_in_play` (the jump now takes a 2 s hold).
- **How a hull calls at the station (M10-T101, Q122, Q124; `StationCall`, pure).** Cargo vessels (the catalogue's `docking:
  cargo_bay` Saturns plus `StationCall.EXTRA_CARGO_TYPES`, the Brakiri Bokmai) never dock; hulls that fit (`DockingBayFit`) dock
  in the main docking bay; every other oversize hull (the Asimov) holds station in the `StandoffArea` and sends shuttles of its
  faction to the docking bay. The rule is by hull, so it holds for the player in any hull and for the traffic alike.
  - **Cargo (`CargoBayHost`, Main's child; `CargoVisit`, pure; Q127 replaced Q124's hold for the whole load).** It fills the cargo
    bay's `cargo` interaction: offered only while the player flies a cargo vessel (other hulls get no prompt), the bay's 2 km reach
    as any bay, the docking request's short hold (the settings' 2 s). The hold starts a visit, mirroring docking: the controls are
    held (`Main.controls_locked`), assist on, and the autopilot (`Main` takes `step_player`'s command after the docking ones)
    flies the ship round the docking director's keep-out boxes (`DockKeepOut`) toward the freighters' turning point 700 m out on
    the cargo lane (`DockingPlan.TURN_SHORT_M`), and from within 150 m of it, slow, backs it in to the hold point stern first as
    the traffic's Saturns come in (`CargoVisit.back_in`: nose held away from the bay, turned before it moves, the lane speed its
    brakes allow up to the freighters' 20 m/s, a pull onto the lane no faster than its side thrusters can stop it, so a weak
    Saturn does not swing across the lane); a ship already on the lane backs straight in. At the hold point, at rest, the station's
    cargo pods work it as they work a traffic freighter of its hull (`FreighterCargo.attach` and `start`: the same
    `CargoFerryJob`) while the autopilot holds it there; the work's time is `CargoLoadTime` (the pods' job run off screen at 10 Hz,
    within half a percent of 60 Hz; a Saturn 4 about 5 min, a Saturn 8 about 10; the Bokmai, with no blocks of its own, waits the
    Saturn 3's time alone), and the visit ends when the pods are done (`cargo time` makes it a fixed time for drives and tests).
    Done, the ship's cargo state flips (`StationCall.is_loaded` / `set_loaded`, a meta on the ship: empty at first; the hook for
    missions), an unloaded Saturn keeps the hull without its cargo blocks (a traffic freighter's look), and the controls come back
    at rest at the hold point (handed back in place; the pilot leaves). The HUD's status line shows the stage, then the work's
    percent and time left, above `AutopilotAbort`'s prompt; its answer line says how it ended. **Abort:** `AutopilotAbort` offers
    `cargo` at every stage, the same 1 s hold of X / Tab / Mouse 4 as a docking's abort: the pods still out go home, the cargo state
    and the look stay as they came, the controls come back at once with the ship's velocity. Under the autopilot the ship cannot
    leave the reach, so no reach check runs during a visit; a respawn or a change of ship ends it as an abort. The cargo lane is
    one ship's: a visit is refused while a traffic freighter is on the lane or the `pods cargo` scene holds the bay, and while a
    visit runs the run starts no freighter and one arriving waits at its lane's start (`StationTraffic.freighter_at_cargo_bay`,
    `CargoBayHost.holds_bay`).
  - **Standoff (`StandoffArea`).** The AI liners' two spots (`traffic.json` `liner.spots`, 3 km forward of the mouth, 2.5 km to
    the side, 1.5 km above and below the axis), each with `standoff_room_m` (600 m, an Asimov's length) round it; `LinerTraffic`
    takes its spots from it. Tested clear of the docking lane and its queue, the yield slots, the fighters' entry and waiting
    points, the cargo lane and T100's oversize free-flight start. The AI liner's shuttle ferry is T53's; the player's own
    (a flyable capital's hangar ferrying to the bay) waits for flyable capitals.
  - Console: provider and command `cargo` (`park [m]`, `start`, `abort`, `load`, `unload`, `time [s]`). Tests:
    `test_station_call`, `test_cargo_visit`, `test_standoff_area`, `test_cargo_bay`.

### §20.6 The station's surfaces: texel tiers, the hull material and the two texture sets (T24)

```
tools/procgen/core/pieces.py          Tier, write_tiered_piece, clip_mesh: a piece written as runs of its sections, an atlas each
tools/procgen/core/station_tiles.py   fine_tiles (16 m mosaic, high with relief, low without), panel_tiles (128 m): 2 x 2 variants each
assets/shaders/station_hull.gdshader  atlas + both tiles in the piece's space; a hashed variant and orientation per tile cell
src/rendering/station_hull_material.gd StationHullMaterial: a surface whose world_detail says shader: station; swaps both sets
manifest pieces.<p>.mesh.tiers[]      name, sections, texel_m, atlas_px, area_m2; surfaces hull_<tier>; sections in the tier's files
```

- **Tiers.** Each piece's sections run in texel tiers, each a 4 096 px atlas: drum `near_a` (the aperture and the sphere,
  0.43 m a texel), `near_b` (the waist and forward body with the Cobra arms, 0.53 m), `far` (1.28 m); frame `near` (the bow, its
  ring and the spine over the sphere, 0.42 m), `far` (1.62 m). The parts are clipped at a tier's end planes before packing, so a
  section lies in one tier and draws with that tier's surfaces (`hull_<tier>`); `RenderPiece` needs no change. The whole-piece
  glb is written untextured for the tools. The near tiers' colour maps take the better compression (BC7): BC1's colour noise
  showed as green and purple blotches up close.
- **The hull material.** `station_hull.gdshader` draws the atlas and lays two tiles over it, triplanar in the piece's space
  (`instance uniform piece_offset`, set per section by `RenderPiece`, so the tiles run on across section joints): the fine Earth
  Alliance mosaic (16 m: plates, seams, the high set's raised and sunk panels and vents) and the panel tile (128 m: tone, sheen
  and grime per 6 to 32 m panel). Their colour maps are data (red the albedo factor, green the roughness shift, blue the
  cavity). Each tile cell takes one of four variants and one of eight orientations from a hash of the cell, and every variant's
  border is a seam, so nothing repeats visibly and neighbours meet on a seam; `textureGrad` keeps the mip level continuous.
  Texels the bake marks in the ORM map's unused occlusion channel (the Cobra arms' slanted facets, `planar_detail` in the
  style) take the tiles flat in their own facet instead, so the plating is not sheared. The clear coat follows the atlas's
  roughness only, so the sun's glint stays one sheen.
- **Two sets at full resolution.** `settings.texture_detail` swaps the atlas (`detail.low`, the layouts' major seams only) and the
  fine tile (`world_detail.low`, the mosaic without relief); the panel tile is shared. Both sets keep full resolution (the
  maintainer: no blur at low). Only the set in use is loaded: its maps take 308.7 MB as imported, against a budget of 320 MB
  (`babylon5_station.MAP_BUDGET_MB`, tested); the props' atlases come on top.
- **Floods (M7-T18).** The hull shader also sums the station's floodlights: up to 64 a section (`flood_count`, and
  `flood_pos`/`flood_dir`/`flood_col`: the fixture and throw, the beam and the cone's outer cosine, the colour times energy and the
  inner cosine), each a cone with a soft edge, even over most of its throw, lighting the paint by the surface's turn to it, added as
  emission so the night side shows it. `StationLights` gives each section that some flood reaches its own copy of its material
  (`StationHullMaterial.copy_of`, kept on the texture set in use) holding only those floods; a flood on the other piece follows the
  drum's turn each frame. The shared materials carry none, so the halls' and bays' inner faces (separate meshes on them) stay unlit.
  The small lights (beacons, navigation lights, bay lamps) are `station_light_marker.gdshader` points, instanced per piece. They
  follow the running lights' rule (M7-T69): their real size up close, then a 2 px floor whose brightness falls with the inverse
  square of distance (`RunningLightDimming`), and nothing drawn once the peak is under `cull_peak` (0.01; a 4.5 m beacon is gone
  past about 32 km). `StationLights` sets only their brightness (gain 0 when dark or `station_lights off`); the far prop alone owns
  their visibility, so none shows once the station is a dot (`test_running_light_dimming`, `test_station_lights`).
- **Bay lamps and the interior layer (M7-T25, T32).** `BayLights` puts a red `LightEmitter` at each `main_docking_bay_red_*` and
  `cargo_bay_red_*` hardpoint (the docking bay's on the drum's axis, so the turn does not move them) in the `LightRig`'s
  competition; `InteriorZones` (trigger volumes in the docking bay's tunnel and void and the cargo bay) moves a ship onto the
  interior layer the key star leaves out (`InteriorLight`, §7.3) and back as it leaves (`test_bay_lights`).
- **Tests.** `test_babylon5_station` (tiers, both sets, the budget, the light rows), `test_station_tiles`, `test_station_sections`
  (joints across tiers meet on points), GUT `test_station_hull_material`.

### §20.7 The generator and its collision (D72, D73; T03 to T05, T19, T21, T22, T25, T32, T43)

```
tools/procgen/assets/babylon5_station.py   the station (generator 5): frame and drum pieces, sections, collision, hardpoints
tools/procgen/parts/station.py             the shapes: drum, Cobra arms, vanes, reactor, cargo modules
tools/procgen/parts/station_spine.py       the dorsal spine, command section and bow lofted through the STL's sections (T22)
tools/procgen/parts/station_tower.py       the bow's rook tower for I5; station_recess.py the heavy cannons' recesses (T43)
tools/procgen/parts/station_detail.py      the main docking bay (T25), the cargo bay (T05, T21, T32), the grid plinths
tools/procgen/parts/station_layouts.py     seams, paint patterns and windows; styles/earth_alliance_station.py the paint and metal
tools/procgen/parts/station_hardpoints.py  data only: Cobra bays, docking and cargo bays, 23 grid mounts, lights, tour points, sections
tools/procgen/parts/station_props.py       door leaves and near-only props (core/near_props.py); station_collision.py shapes per section
tools/procgen/parts/station_fidelity.py    the per-part section planes against the STL (tools/refview/sections.py)
tools/procgen/core/collision.py            compound collision from parts (T03): Shape, Budget, merge_to_budget, coverage, skin_coverage
tools/procgen/core/sections.py             a piece clipped into sections that tile it (T19); core/detail_layer.py the shared fine tile
src/world/collision_pieces.gd              CollisionPieces (pure): the manifest's collision section; CollisionBodies.build: a piece's body
src/world/station_hardpoints.gd            StationHardpoints: the hardpoints for the game
src/rendering/piece_sections.gd            PieceSections (pure): sections and props, the props' ranges; RenderPiece draws them
```

- **Shape.** 8 km along z, the bow at -z, in two pieces: `frame` (still) and `drum` (turning, its frame on the axis, at least 8 m
  from the frame). Built from the measurements in `docs/assets-station.md`, never from the references. The 90% rule holds: top,
  side and front silhouettes 0.954 to 0.970 against the STL, L/W/H within 0.1%, and every part seen up close (the Cobra arms,
  both bays, the spine, the command section, the bow recesses) passes its section planes at IoU >= 0.90
  (`test_station_fidelity`; scores in `docs/assets-station.md`).
- **Sections (T19).** The drum in 12 and the frame in 16 (`DRUM_PLANES`, `FRAME_PLANES`), cut on the hull's own joints; each is its
  own glb with its origin on the axis, a 6 m skirt in its cut planes hiding cracks between neighbours at different levels of
  detail, and its own atlas tier (§20.6). Props (door leaves, gantries, window frames, the airlock leaves) are instanced per section
  with small atlases of their own and drawn within their kind's range (`PropKind.near_m`).
- **Collision (T03, D73).** Each part names a box, a capsule or the hull of its points; a piece's shapes are merged down to the
  budget (192 a piece for the station, 32 points a hull), written into `collision.pieces` with a hit volume per shape, and checked
  against the render mesh (`coverage`: the largest gap and excess). The station's shapes are cut at the section planes, the bays'
  never merged, so the docking tunnel, the halls under the launch doors and the cargo bay stay open (tested with a Starfury's and a
  pod's boxes). The game builds one body per piece (`CollisionBodies`) and the core's surfaces from the same hulls (§20.1).
  M8-T07 folded M12-T19's second builder into this one: the carrier's makers (`box_around`, `capsule_between`), moves and
  mirrors, `ring_sectors`, `prism_points` and `skin_coverage` (coverage against sampled skin) are here, and the carrier writes
  the same section (§19.18).
- **Hardpoints.** 24 `cobra_bay_<wing>_<door>` (door, its leaves' slide, rail, release, pose, the second row's staging path), `cobra_arm`,
  `launch_clearance`, `main_docking_bay_*` (drum frame), `cargo_bay_*`, D75's 23 mounts, the lights, 8 tour points and 11 damage
  sections; `StationHardpoints` reads them and every M7 system places from it.
- **The bays.** The main docking bay is the STL's, its mouth scaled to 80 m: a stepped cross-shaped mouth, a red-lit tunnel of
  receding frames and the inner airlock's sliding leaves (T25); the cargo bay a roofed box between the bow's forks in grey metal lit
  red (T21, T32).
- **Tests.** Python `test_collision`, `test_babylon5_station`, `test_station_hardpoints`, `test_station_sections`,
  `test_station_fidelity`, `test_station_sealed`, `test_coplanar_overlaps`, `test_station_tower`, `test_grid_heavy_cannon`,
  `test_grid_interceptor_battery`; GUT `test_collision_pieces`, `test_station_hardpoints`, `test_piece_sections`,
  `test_station_sections`.

### §20.8 The hangar behind the menu (D77, Q7; T09, T20)

- `b5_interior` (`parts/cobra_bay.py`, `styles/cobra_bay.py`) is Alpha's Cobra-bay hall read from the station's `hardpoints.cobra_arm`
  (six launch positions at the doors' pitch, the upper hall over the doors and the lower hall of the second row). Each racked
  fighter's `id`, `wing`, `door`, `wave`, release point and staging path match the `cobra_bay_alpha_*` hardpoints, for M8's
  squadron launch.
- `HangarBackdrop` (the front end's backdrop) racks twelve real `starfury_aurora` in Alpha's livery (six over the doors on clamp
  arms, six in the second row on crane trolleys) under six work lamps in the light rig; `HangarCamera` (pure) dollies slowly along
  the upper hall, with fixed views for look sheets (`backdrop <move|wide|close|rack|second>`, provider `backdrop`). Without the
  generated interior the front end keeps M5's sky drift. Tests: `test_b5_interior`, `test_hangar_camera`, `test_hangar_backdrop`,
  M5's `test_front_end` unchanged.

### §20.9 Maintenance bots and cargo pods (Q11, D78; T11, T33 to T36)

```
src/props/bot_fleet.gd           BotFleet: the crew's pool of 12 in the cargo bay, the alarms, command and provider `bots`
src/props/bot_crew.gd            BotCrew (pure): who goes out, where and when; repairs from a working bot's time
src/props/bot_trip_planner.gd    BotTripPlanner, BotTrip, BotCrewMotion, BotFrames, BotRepairAreas, BotAlert (pure)
src/props/maintenance_bot.gd     MaintenanceBot: the generated mesh on a node that follows its mover
src/props/cargo_pod_fleet.gd     CargoPodFleet: the cargo pods (CargoPodCraft, CargoPodRig, CargoPodPose, CargoPodMotion), `pods`
data/station/bot_points.json     the crew's tunables, roads, patrol areas and work spots
```

- **Ambient only.** Bots and pods have no body, `Targetable` or row: nothing targets, shoots or rams them. They hang from the
  station's node in its frame, so rebases and the drift change nothing; crew bots are not drawn past 20 km.
- **Peace.** Three to six bots out, one an area at a time (the spine, the vanes port and starboard, the drum riding its turn, the
  jumpgate out 50 km at 250 m/s), each area's next trip after a wait hashed from the area and its trip number (no shared RNG).
  Every trip leaves the cargo bay down the trunk and takes the high road over the spine or the low road under the drum; its
  return mirrors its way out, so a bot called home turns where it is. The drum is boarded from under it, the bot's turn rate
  ramped to the drum's.
- **Battle (T35).** Fighting near the station (the `BotAlert` log) sends one bot per damaged area, most urgent first (a knocked-out
  mount or a lost section before a worn one); each adds 10 HP/s (`Station.repair_section`, `StationGrid.repair_some`), backing off
  while hits land within 100 m.
- **Cargo pods (T33, T34).** The 6 m craft (`cargo_pod_craft`, built to its STL at the 90% rule) with arms posed from three numbers;
  they launch from the cargo bay's back wall and carry every freighter's cargo (§20.4) and heed the crew's alarm.
- **The bot (T36)** is rebuilt to its reference sheet's top, side and front silhouettes (90% overlap).
- Tests: `test_bot_crew`, `test_bot_routes_clear_of_hull` (clearance from the drawn hull, the drum's over a whole turn),
  `test_cargo_pod_grip`, `test_cargo_carry_clearance`; Python `test_maintenance_bot`, `test_cargo_pod_craft`.

### §20.10 The exterior tour and the station scenarios (T12, T57)

- `data/tour/station_tour.json` (`TourBook`, pure; `TourDirector`, Main's child, command and provider `tour`): eight stops in order,
  `bow`, `main_docking_bay`, `cobra_arm`, `defense_grid`, `heavy_cannons`, `drum`, `vanes`, `cargo_bay`, one shot each on the
  cinematic camera, captioned in the lower letterbox bar, never under 1 s. A stop is a tour hardpoint or a view of its own; its
  move is one of five templates in fractions of the camera-to-subject distance, drawn per stop from a seeded shuffle bag. Shots
  are placed from the station's pose every frame, so they are rebase-proof, and the Cobra arm's stop rides the drum.
- **Defense stops (M7-T57).** `defense_grid` stands 85 m ahead of an arm head and shows L1, L2 and I1 from the front;
  `heavy_cannons` films H1, H2 and I5 from 130 m ahead and above the bow tower, lit by `StationGridLights` (§20.3). Captions say
  "Defense". Tests: `test_tour_book`, `test_tour_defense`, `test_station_tour`.
- **Scenarios.** `station_launch` (the player on Alpha 3 with three wingmen, launched from the bay) and `station_showcase` (the
  same launch, then free flight with the bots, a Saturn at the cargo bay and `tour`; in the New game list).

### §20.11 Moving the player near the station (T63, T67; the frame's part is §19.3)

- **`goto <nav point>` (M7-T67).** `NavGoto` (Main's child, console only) lists the target menu's places (Babylon 5, its two bays,
  the jumpgate, the scenario's NAV buoys, the system's bodies) and takes any case or a unique prefix. Stand-offs: Babylon 5 4 km
  off its bow, a bay 2 km in front of its mouth, the gate 6 km in front, a buoy 1 km off, a body on a circular orbit over its
  atmosphere on its day side. The player rests against the place and faces it, the wing placed in formation beside it; the frame
  goes back on the station's rail first (`WorldFrame.return_home`). Refused in a mission; during a launch the launch is skipped
  and the move waits for the release. Test: `test_nav_goto`.
- **`station goto` during a launch (M7-T63).** It waits for the release (`Station._place_at_tour_point`; the last goto asked wins,
  dropped if the player dies first), and a point on the turning drum takes the drum's velocity there, so no goto point leaves the
  player in the drum's sweep. Test: `test_station_goto` (each of the eight points 30 s after the real launch: no ram, no damage).
- Every move into the station's region (`station goto`, `gate approach`, `respawn`, `launch`, `tour`, `goto`, `mines view`, `far
  view`, `bots goto`, the bench) calls `WorldFrame.return_home` first (M7-T71, §19.3).

### §20.12 What M7 changed in earlier systems

- **Hero hulls (T15 to T17).** The Starfury and the raider have low and high texture sets for `settings.texture_detail` (§18.30); the
  raider is rebuilt to its STL (its hit disc refit, §17.14, and its turrets' spread, §18.10); the Starfury's metal, roughness and normal maps make
  it read metallic.
- **Far models (T26).** An AI ship keeps its mesh until a few pixels across (§14.4, §17.10).
- **The jumpgate (T23, T28).** The GIF's opening sequence, the blue vortex and one shared flash flare (`FlashFlare`, §19.10); the
  player's jump only within 2 km (`GateJumpRequest`), and a second entry opens one vortex.
- **Civilians (T29, T55).** Fleeing that reads and Babylon 5 as a port for every civilian (§18.11, `Surface.port`).
- **Menus and input (T31, T37, T39).** Compact menus and Quit with a `ConfirmScreen` (§18.34); the radial menus on the left stick
  (§6.1); the console key in play (§6.4).
- **One sun (T44, T72).** Close to the star `scaled_star.gdshader`'s disc coordinate keeps growing past 90 degrees off the centre
  (`SunLook.disc_radii`), so the far side of its glow sphere draws no second disc (`test_sun_look`); the flare's core is aimed from
  the camera's turn alone (§19.8).
- **Radar dots under motion vectors (T45, T49).** Godot 4.7.2 swaps a multimesh's GPU buffer the first time it is written with
  motion vectors on and keeps the 2D binding on the freed one (the dots vanished; `uniform_set` is null printed each frame).
  `RadarDotBatch` notes the buffer each draw used and resizes the multimesh once when Godot moved it (`test_radar_dot_batch`).
- **FSR 2.2 and the blur (T46).** Under FSR 2.2 Godot writes motion only for what moved and marks still pixels (-1, -1);
  `motion_blur.glsl` works their vector out from depth as Godot's FSR 2.2 does, so still hulls are no longer smeared
  (`test_motion_blur_upscaled_gpu`).
- **Defaults (T47).** Friendly fire and motion blur on; tests never read the player's settings (§7.5, §12, D31).
- **The bench (T48, T50, T59, T64, T65).** Generated asteroids; the battle flies on after a run with its capitals, rocks and mines,
  every capital and pooled ship then mortal; `Main.ensure_pool` prepares debris and watches every ship it builds, so a bench fighter
  that dies leaves play; mines can be shot and set off by touch, laid in small chained groups (§17.11).
- **Bolts (T51 to T53).** Teardrops whose tail grows out of the muzzle (§7.1, §7.6); the heavy pulse's 40 m cap (§20.3).
  `MultiMeshUpload` clears Godot's multimesh interpolation before every upload of the batched draws that interpolate their own
  instances (bolts, plumes, muzzle flashes, far dots, flashes and hulls, door and airlock leaves, the mine stand-in), so no
  interpolation warning prints (`test_multimesh_upload`).
- **The civilian escort (T54).** A later wave waits for the one before it to be down, a 30 s breather and the civilian's progress
  mark; holding X (Shift, Mouse 4) for 2 s skips the opening to `MissionScript.opening_until()` with a `SkipPrompt` layer above the
  letterbox and the HUD, and runs no target interaction; `MissionApi.show_hull(name)` puts a ship's hull bar under the objectives
  (`test_civilian_escort`, `test_mission_sequencer`, `test_hud_layout`).
- **Encounters (T56).** Events one to three minutes apart, substitutes when one cannot start, station raids and the gate-station
  run (§18.11, §20.4); non-hostile civilians drawn in the civilian colour.
- **The spelling and the overlay (T60).** "Defense" in every identifier, file, data id and doc; `overlay [on|off]` beside `fps`.
- **The REF line (T73).** `HudPainter.readout_lines` splits a REF text wider than `speed_text_width` into its name (wrapped by
  words) and its distance and speed, then ALT, 16 layout px apart, the readouts moved up to make room, so it never covers the
  drift sphere (`test_hud_readout_layout`).
- **Formations (T74).** `Formation.offset` carries the finger-four on as a V: pairs one step further back and out, starting on
  alternate arms (#5 #6 left, #7 #8 right, ...), and a wing of more than three slots with an odd count puts its last slot on the
  centreline 80 m behind the leader. Only that slot depends on the wing's size, so growing a wing moves nobody; wings of up to
  three slots keep their slots. Newcomers take `Wing.fill_order`'s first slot (`test_formation`, `test_wing`, `test_launch_bay`).
- **Closing up after losses (M8-T13, roadmap M7-6).** When `WingDirector.refresh` drops a member that was destroyed, it calls
  `Wing.close_gaps`, and the offsets it sends out that tick are the new slots'. Only a loss closes the wing up (maintainer,
  2026-11-18): a member released, a slot whose ship took the lead of an AI wing and a change of shape leave the slots as they
  are, and a wingman away docking keeps its own (M8-T06, `Wing.set_away`). The rule, for any wing size and shape: first the
  members behind an empty slot move up their own arm, in order, so nobody crosses the V for a hole on its side; then, while a
  ship would be better placed in the slot `fill_order` gives a newcomer (an arm two ships longer than the other, the centre
  slot flown beside an open arm slot), the worst placed one (the centre ship, else the last of the longer arm) moves there.
  Mirror slots count as equal, so a wing that is even stays as it is (a flight of three's last wingman keeps its side). The
  result is the shape that many newcomers would have built, or its mirror. A hole left open earlier (a released member's)
  closes with the next loss.
  - **Flying it.** No native change: a wingman's slot is only the offset in its `AiContext`, so the core flies the new one
    as any slot, with T76's avoidance (`kept_apart`, coming round a slot across the leader). `test_wing_gaps`: Alpha's eleven
    shot at by seeded raiders, and scheduled losses (the first of an arm, several at once, a finger-four's last ship crossing
    to the empty arm): no ram inside the wing, no two centres within 50 m, every survivor on its slot after.
  - **Names.** A pilot keeps its callsign and its painted number when it moves. The callsign of the one that went down goes
    with the hole to the back (`Wing.lost_callsign`, `mark_lost(slot, name)`); the replacement that fills it takes that
    callsign (`callsign_for`) and is painted with its number. The HUD roster (`hud_roster`) stays in slot order (the
    formation's places): the wingmen as they now fly, the lost slot at the back reading the downed pilot's callsign.
- **Transit (T75).** `transit carrier` and `transit arrive` grow the raider pool when too few are free (`Main.ensure_free`), so they
  work in free flight with encounters off (`test_bench`).

### §20.13 Measurements and tests (AC10; T13)

- On the RX 6950 XT, the station in view from a bay, from 10 km and from 1 000 km: `forward_plus` in every view; 1920x1080 with vsync
  off 453 to 830 fps, GPU 0.5 to 1.4 ms, 66 to 237 draw calls, 927 MB in the renderer; 3840x2160 279 to 767 fps, GPU 1.0 to 3.4 ms,
  1 314 MB. With 39 allied Starfuries, the grid firing and 12 raiders the tick ran p50 2.9 ms and p99 6.8 ms at 60 fps; the
  one-off ticks of pools grown by a raid or a wing launch were moved to the scenario's load.
- Threaded equals `delayed` and one thread equals six for the station, its grid and the wing at the station
  (`test_station_threads`, `test_station_grid_threads`, `test_station_wing_follow`); no parity recording moved for the station
  (`weapon_rows_battle` was re-recorded once, for T48's generated rocks).

### §20.14 Known gaps (carried to later milestones)

- The roadmap's "Carried from M7": an interceptor pulse leaves about 1.3 m beside its drawn barrel within about 30 m (M7-2), the
  walls beside the cargo bay flicker (M7-3), sawtooth Cobra-bay doors (M7-4), the audio rework (M7-5); all done in M8 (T10, T11,
  T02, T12; §21).
- A wing following a leader that glances along the drum's flank at 250 m/s or more sits at the edge of a Starfury's stop: one in five
  starts still lost a wingman at 200 m/s (M7-T76).
- The cargo bay's `cargo` interaction is a placeholder that answers "not available" (the docking bay's `dock` runs since M8-T06, §21.1).
- A lone fleeing Saturn rarely beats two raiders and never three; it survives by reaching shelter (accepted, M7-T55).

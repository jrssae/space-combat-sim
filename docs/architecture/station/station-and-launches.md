# Architecture: Babylon 5 station, the station and its launches

Part of [Babylon 5 station](../station.md): the station in the game, Cobra-bay launches, surfaces, generator and hangar (§20.1, §20.2, §20.6 to §20.8).

### §20.1 The station in the game (D74, T06)

```
src/world/station.gd             Station: the frame and drum bodies, hulls, marker, visuals, the drum's turn
src/world/station_console.gd     StationConsole: provider and command `station`
src/world/station_model.gd       StationModel: which generated model the station is built from (`settings.station_model`)
src/world/station_surfaces.gd    StationSurfaces: the hit volumes as the native core's surfaces
src/world/station_hits.gd        StationHits: where a hit on either piece lands
src/world/station_tour_goto.gd   StationTourGoto: the console's `station goto`, and the wait for a launch's release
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
- **Models.** `settings.station_model` picks the asset: `procgen` (`babylon5_station`, 8 km, the default), `procgen_scaled`
  (`babylon5_station_scaled`) or `reference` (`babylon5_station_ref`), both about 20.5 km. `StationModel.current_id()` is the one
  resolver; it warns once and gives `procgen` while the asset picked is not generated. A station keeps the `asset_id` it was built
  with; `station model <name>` reloads the scenario. `scripts/station_ab.sh <dir>` measures and photographs the models side by side.
  `reference` is converted from Chris Kuhn's CC0 model in `assets/source/babylon5_classic/`: the one binary source in git (Git LFS,
  `.gdignore`d, so Godot neither imports nor exports it). CI's asset builds fetch it through `.github/actions/lfs-source`.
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
  own share and the HUD's damage wireframe colours each section's lines by it (`Station.section_boxes`, M10-T78); `Station.section_lost` fires once per section. Only the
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
src/mission/launch_director.gd   LaunchDirector (Main's child, priority -45): runs the launches and hands the fighters over; its parts:
src/mission/launch_camera.gd     LaunchCamera: the shots of the player's launch, their fill light and key light
src/mission/launch_carry.gd      LaunchCarry: the fighters carried with the drum, the ships a cinematic holds
src/mission/launch_console.gd    LaunchConsole: console and provider `launch`
src/mission/launch_fit.gd        LaunchFit: a fighter's room in the arm and whether a drop stays clear (`flight_clear`)
src/mission/launch_wings.gd      LaunchWings: the station's wing launches (`launch wing <wing>`, `launch wing all`)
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
- **The reference model's Cobra bays (M10-T140).** `babylon5_station_ref` keeps the model's seven hatches an arm (40.2 x 24.1 m
  openings, 33.5 m apart) and opens the six aft of the arm's neck (`parts/station_ref_cobra.py`): `open_hatches` removes their
  panels and cuts the red plate round each opening; props of the drum's `waist` section add the rest. The doors sit 1 m under the
  plate, inside the frame (r 657, the frames' tops at 660.1): the sawtooth leaves grown with the door (8 m pitch, 4.4 m teeth,
  `travel_m` 22.5) slide apart into a slot between the deck and the plate (86 m across). Their faces are the model's own hatch
  texture and, not `interior`, are lit by the sun and the floods as the hull round them: shut, a door looks like the model's hatch,
  recessed. Under them one bay an arm (`parts/station_ref_cobra_hall.py`), rebuilt after the maintainer's review (2026-12-15) to the
  show's stills (`references/cobra bay interior references`): cramped, 32 m across (r 656.5 down to the ceiling at 639.5, 17 m), the
  deck the floor (the spin's down) with a well under each door (22 x 24.1 m, 3.3 m beside a Starfury's wings). The first size came
  from the leaves' 22.5 m travel taken as the hall's width (86 m) and a 10 m hang over a store 20 m deeper (42 m). Two I-beam rails
  run down the arm under the ceiling's beams, 5 m outside the wings: the track. From it hang the launch carriages
  (`launch_carriage`), as the 8 km station's bay holds its fighters from above: a trolley on each rail, a bridge between them, a
  truss tower down from each to a bearing beside the fighter, the deck clear; a carriage a track slot 16.75 m apart (half the doors'
  pitch): slot 2k over door k + 1 holds its first-wave fighter, slot 2k + 1 a slot aft its second-wave one. Each carriage's arm
  (`launch_arm`: lattice side arms from the bearings to a clamp bar over the upper pods, pads on the pods' tops at
  `cobra_bay.FURY_POD`; turned, it lies fore of the fighter, clear of its drop) turns its fighter nose down about the hang point (r
  649.5, 7.5 m over the doors) and back up over `ARM_RETURN_S` after the release. Each bay's `conveyor` makes `LaunchSequence` move
  the second wave only when the whole first wave has gone and its arms are up: the track moves every carriage a slot forward
  together over `row_move_s` (`track_share`), bringing the second wave over the doors (`staging_path`: a slot along the arm).
  `StationLaunchHall` moves the carriages and turns each arm with its own fighter (`arm_share(bay, wave)`). Grey metal everywhere;
  the rust red of the stills is the red light. Lamps: red with every other ceiling lamp violet-white while the doors are shut
  (`cobra_hall_white`), red while any door of the bay is open (`cobra_hall_red`); hazard stripes, orange canisters and blue and
  green panel lights as details; nothing lit in the openings. The launch's two `LightEmitter`s (red; violet-white while shut) are
  `interior_only`, so they light the bay and its fighters and never the hull or the shut doors. Fit (Starfury bounds, LaunchFit's >
  1 m): 3.3 m each side across the well, 8.2 m along it; the turn 1.8 m inside the doors' plane, 1.3 m under the bridge, 4.8 m from
  the next fighter on the track; the arm's swing 1.2 m off the deck; the release at r 666.5 keeps the 8 km station's 23 m of rail
  and puts the tail 7 m past the frames. `cobra_arm` adds `well_half_m` and `slot_pitch_m`, which `LaunchFit.clearances` uses, and
  has no `lower_hall`.
- **The reference model's docking bay (M10-T140).** The model's tunnel (mouth z 1291, back wall 1647, turned 45 degrees) has a wall
  frame every 20 m. The inner doors (`parts/station_ref_docking.py`) stand in the fourth frame past the mouth's (z 1373.5,
  82.5 m in), as many frames in as the show's captures count. They are two leaves on a sawtooth seam (the show's wide trapezoids: 20 m pitch, 14 m deep), the
  8 km station's `airlock_leaf_upper`/`_lower` kinds in the drum's `aperture` section. `AirlockLeaves` slides them 48.5 m along
  their own up, the tunnel's short side. The bay behind them is the model's own tunnel, lit red by its floods, with no void mesh:
  261.5 m to the lane's `airlock` end, at least `MIN_BAY_M` (152 m: a 131 m hull with 10 m at each end). It plays the 8 km
  station's black void: a ship is unloaded there once through and the doors have shut, and loaded there only while they are shut
  (`TrafficShips.doors_shut`; the traffic's undock, a liner's shuttle and the player's undock wait for it). No cinematic camera
  stands in it (`BayVoid`). Console: `airlock` (its `depth` and the leaves' `travel`). The leaves wear the panelling the model
  maps flat across the tunnel's back wall (`hull_surface` props; the wall panels between the frames have dark slots) and their
  section's hull material with its floods, tinted dark red by the instance uniform `albedo_tint` (`AirlockLeaves.HULL_TINT`), so
  they read as dark a red as the walls, not pale pink. Relief: each face bevels back to the leaf's middle along the seam, so the shut
  leaves meet in a V groove that shows; a raised lip follows the teeth beside it and chamfered plates in a grid cover the rest
  (`GROOVE_M`, `LIP_W`, `PANEL_*`). The list of ships that dock stays today's (`DockingBayFit.list_bay`). Ships lie square to the opening (the manifest's
  `up` and `across`, 45 degrees from the drum's up): the lane's waypoints carry that turn (`Route.Waypoint.roll`), the void start,
  the player's undock and the autopilot's run-in (`DockingLane.square_ups`) use it, and `DockingBayFit` measures hulls in it.
- **The reference model's cargo bay doors (M10-T146).** The bay is a throat (mouth z 1043 to 1131, 168 x 91 m) then a room (to the
  back wall at 1420.5, x within 145.4 m, y 767.2 to 887.9). Its doors (`parts/station_ref_cargo_doors.py`) stand across the room at
  z 1250: T140's leaves (`LeafSpec`, the docking bay's `DOCKING` at the room's size: teeth, V groove, lip, chamfered plates), each
  wearing its half of the back wall's panelling (mirrored about x = 0), the frame's props `cargo_door_leaf_starboard`/`_port` in
  its `bow_ring` section. Leaves sliding up and down would stand past the roof's skin when open, so they meet on a vertical seam and
  slide sideways 153.4 m into the side walls (`AirlockLeaves.CARGO_KINDS`, `cargo_bay_doors_across`); open, they end inside the
  337 m side hull. Floods `cargo_bay_flood_*` light the room red behind them and their front in the mouth's dimmer red. The pods'
  traffic heeds them (`CargoDoorGate`): a block or a cargo pod crosses their plane only while they stand open, goes into the back
  wall or comes out of it only while they are shut, and one block at a time lies behind them; they open for anything waiting at them
  (a mover within `commit_m` of its stop with them open counts as in the doorway) and shut once the doorway is empty and something
  waits at the wall. The job tells them what waits where (`CargoFerryJob.gate`) and the fleet does for every pod; the station
  steps them (`StationCargoDoors`), and `CargoLoadTime`'s off-screen run steps its own, so the visit's time counts them. Timing in
  `data/station/cargo_doors.json`. Console: `cargodoors`, provider `cargo_doors`. Blocks still in the wall leave it in the order
  they start, else the plan's, never by how deep each sits (a metre's difference deadlocked a load). The build lowers a bulkhead of
  the model under the room whose top stood 6.9 m through its floor 24 m before the back wall (`station_ref_cargo_doors.sunk`).
- **Hold under the spine.** An ejection starts only when the arm (`cobra_arm.arms[].angle_deg` plus the drum's turn) stays out of every
  `launch_clearance` sector for the whole ejection, checked every 0.5 degrees of its sweep; otherwise the fighter holds, nose out, and
  the rest of the wave goes on in order (on one arm they come clear together and ripple out `stagger_min_s` apart). A skip under the
  spine waits on the rack, door open, and goes the tick the arm is clear. So no fighter is let go inside a blocked sector.
  The fighter's way out is held to the same sectors (M7-T12's finding): let go at the drum's surface velocity it flies straight on while
  the drum turns beneath it, so a drop (and a skip) also waits until its first 5 s of flight, sampled every 0.1 s from the release
  point, stay out of every sector out to the release radius plus `clear_distance_m` (`LaunchFit.flight_clear`).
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
  (`LaunchCamera._fill`: the latest phase its fighter has reached, unplayed first; a hold shot only while held), replacing a shot
  in the tick it ends so the cockpit never shows between. `test_cinematic_shot_lengths` reads every shot written as data
  (`data/**.json`, the mission fixtures, the launch pools as held, the tour's built stops).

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

# Architecture: Factions and capital ships, brain, carriers, docking and orders

Part of [Factions and capital ships](../capital-ships.md): the capital brain, carrier launch and recovery, docking, far meshes and allied orders (§22.10 to §22.12, §22.15, §22.16).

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
  `CarrierJumps.send_through_point`), else a friendly ship's open departure point within 20 km, else the nearest jumpgate
  (asked of the gate's traffic control); the brain flies for the far end of the point. Through the gate the control flies it
  on its helm (M10-T116, `CapitalShip.set_course` at the brain's `approach_mps`): round to the gate's axis in front, then in on
  `GateFacing.helm_course` with its bow on the axis (Q14), held short while an arrival has the gate (the jumpgate page);
  through, the ship leaves play (`CapitalBrains.withdrew`). None: it fights on.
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
  guns free (the line-up); `"helm": "free"` starts it under its brain instead, which fights it (`ScenarioWings.CAPITAL_HELMS`,
  `hold` or `free`). From a script, `set_course` gives a capital orders and `release_helm` hands it back.
- **Known gaps.** A far capital's guns and beams fire nothing yet (T85); no Xill belly-on passes yet (no Xill hull); torpedo craft have
  no reactor runs (none fly); the fighters' abort counts a squadron's losses from its peak, not only those to a capital.

### §22.11 Carriers launch and recover (D12.10; T17, Q71, Q73)

```
src/capital/capital_hangar.gd       CapitalHangar (extends HangarBays in `hangar_bays.gd`, which extends CarrierDock; a child of the CapitalShip): stock, wings, bays, recovery
src/capital/hangar_rules.gd         HangarRules, pure: the hull's options, wing sizes, the next wing, calm, hurt, the jump's wait
src/capital/bay_berths.gd           BayBerths, pure: a hull's bays as CarrierCradles (lanes on a lift, at a hall's back, mid-hall)
src/capital/bay_elevator.gd         BayElevator, pure: a bay's hidden lift (up, sinking, down, rising, lowering, returning)
src/capital/bay_elevator_node.gd    BayElevatorNode: the lift's deck plate and the dark well in the floor
src/capital/hangar_console.gd       the `hangar` command and the `hangars` provider
src/capital/carrier_complement.gd   CarrierComplement: a cradle carrier's own fighters outside a raid
src/traffic/hangar_traffic.gd       HangarTraffic: the rules of a carrier's traffic control (its bays' or pads' launches and recoveries)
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
- **Traffic control (M10-T117, Q142).** Every `CarrierDock` (a capital's hangar bays, a raider carrier's pads) owns a
  `TrafficControl` (`traffic`, label `<ship> hangar` or `<ship> pads`, on the `atc` console) with `HangarTraffic` rules; no
  bay keeps a queue of its own. A launch order is one ticket of craft still to be made (`TrafficControl.ask_unmade`): a
  wing's fighters, a `launch(type, count)`, a pads' `launch_all` go as one group in the order asked, nothing cutting in,
  and each bay sends the first of its own queue (`queue_of`). A craft coming home holds a ticket of its own, `hold` while it
  flies in and `cleared` once drawn in; of the craft at one lane's approach point the nearest goes first (`may_capture`).
  A bay launches nothing while a craft coming home is within `RETURN_CLEAR_M` (400 m) of its approach point
  (`returning_near`), and its mouth takes one craft at a time (a visitor's too). The pads keep the same rule scaled to them:
  a launch waits while a craft coming home is within 400 m of its own pad's approach point (`pad_may_launch`), a craft
  coming home holds at its approach point while a launch from a pad within `PAD_NEAR_M` (100 m) of its own is still leaving
  (`pad_clear`), and a `scramble` is one group sent at once. Tests: `test_carrier_launch`
  (`test_two_craft_called_to_one_lane_go_in_one_after_the_other`), `test_strike_carrier`
  (`test_a_fighter_coming_home_holds_for_a_launch_beside_its_pad_and_a_launch_waits_for_one_coming_home`),
  `tests/unit/test_bays_keep_no_queue.gd`.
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
- **A cradle carrier's own fighters** (`CarrierComplement`, M10-T122, Q155). Outside a raid the strike carrier carries a pooled
  fighter on every cradle (18). On `on_threat` it launches one wing a fight: from its loadout's `launches` (6) to all, a hash of
  its display name and the sortie (`launch_count`; 1 and 6 threads agree); the rest stay clamped. `calm_s` calls them home, a
  withdraw waits for them, a hulk launches nothing. Off for a raid's carrier and a scenario's `"hangar": false`.
- **Babylon 5 and the raider strike carrier (T125).** Both have far meshes for the HUD's wireframe (§18.20). The 8 km station's two
  pieces (its generator removed in M10-T141; `babylon5_station_ref` writes its own) took 9 000 triangles on a grid of 768 cells: its frame's thin solar arrays, edge
  on in the front view, hold the 0.95 outline only there (frame 9.5 k, drum 4.4 k, against 31 k and 28 k). Their files end in
  `_distant`, since `far` names the station's own farthest section tier. `RenderPiece` swaps them in at 63 km, beyond the
  camera's far plane, so the station draws as before. The strike carrier's one hull mesh (`far_mesh.add_far_mesh`, a cruiser's
  share, 2.8 k of 10.4 k) is listed in its manifest's `mesh.lods`, swapped in by the framework since it became a `CapitalShip` (M10-T122).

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

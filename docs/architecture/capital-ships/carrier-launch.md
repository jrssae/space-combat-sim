# Architecture: Factions and capital ships, carriers launch and recover

Part of [Factions and capital ships](../capital-ships.md): a carrier's hangar: launch, recovery, the threat it answers (§22.11); its wings are on [A carrier's wings](carrier-wings.md).

### §22.11 Carriers launch and recover (D12.10; T17, Q71, Q73)

```
src/capital/capital_hangar.gd       CapitalHangar (extends HangarBays in `hangar_bays.gd`, which extends CarrierDock; a child of the CapitalShip): stock, wings, bays, recovery
src/capital/hangar_rules.gd         HangarRules, pure: the hull's options, wing sizes, the next wing, calm, hurt, the jump's wait
src/capital/bay_berths.gd           BayBerths, pure: a hull's bays as CarrierCradles (lanes on a lift, at a hall's back, mid-hall)
src/capital/fighter_growth.gd       FighterGrowth: a battlecrab's lost fighters grow again
src/capital/skin_bays.gd            SkinBays, pure: the ways out of a hull whose fighters pass through its skin (the battlecrab's), as bays
src/capital/hangar_stands.gd        HangarStands: craft that wait in sight beside their lanes (the Victory's Starfuries)
src/capital/lane_bend.gd            LaneBend, pure: a lane that turns on its way out; its curve is dock_kernels/lane.rs
src/capital/hangar_fittings.gd      HangarFittings: a bay's lining as a model of its own, and which of its parts the sun reaches
src/capital/bay_elevator.gd         BayElevator, pure: a bay's hidden lift (up, sinking, down, rising, lowering, returning)
src/capital/bay_elevator_node.gd    BayElevatorNode: the lift's deck plate and the dark well in the floor
src/capital/hangar_console.gd       the `hangar` command and the `hangars` provider
src/capital/carrier_complement.gd   CarrierComplement: a cradle carrier's own fighters outside a raid
src/capital/hangar_racks.gd         HangarRacks: flown by the player, its racks are its hangar's: two wings on orders
src/traffic/hangar_traffic.gd       HangarTraffic: the rules of a carrier's traffic control (its bays' or pads' launches and recoveries)
src/traffic/bay_holds.gd            BayHolds, pure: where craft wait beside a bay's lanes, each launch's way out of its lane
src/capital/hangar_motion.gd         HangarMotion: what the carrier's own thrust and turning mean for its craft
src/ship/wing_fold.gd               WingFold, pure: a shuttle's wing fold (data/ships/wing_folds.json), each wing about its joint; or a hull's own named parts (the Vorlon fighter's petals)
src/ship/wing_fold_node.gd          WingFoldNode: draws the folding wings from the hull's break-up chunks; with a `fight_s` they fold in a fight too
src/capital/warship_racks.gd        WarshipRacks: a carrier whose craft are warships on racks (the Drakh carrier): stock, decisions, orders
src/capital/rack_flights.gd         RackFlights: their drop, their way home, their places under the keel; the native docking rows fly them
src/capital/rack_hulls.gd           RackHulls: the small pool of real hulls that go out; rack_look.gd (RackLook) draws those that hang
src/capital/rack_console.gd         RackConsole: the `hangar` command on such a carrier
src/capital/joined_pieces.gd        JoinedPieces (extends WarshipRacks): a ship that comes apart into warships and joins again (the exiles')
src/capital/parted_hull.gd          PartedHull: what the ship is without them: its mesh, shapes, mass, guns, drives; piece_hulls.gd (PieceHulls): the ships they are
src/capital/piece_shares.gd         PieceShares, pure: whose hull points a hit on the joined ship took
native/src/dock_kernels.rs          the docking rows (T19's), with bay rows: a run out of the mouth, the lift up, the wait, down
native/src/dock_kernels/draw.rs     a rack that pulls its warships in: the force, the bent way to the rack, the last of it inside
native/src/dock_kernels/ahead.rs    whether a hull or a wreck lies in a launch's way out or a returning craft's way in; native/src/dock_watch.rs its shell
src/capital/dock_lookout.gd         DockLookout: the launches that wait for a clear lane, the craft coming home steered clear
native/src/capital_brain/launch.rs  the brain's count of hostiles within `launch_m` for a carrier's hangar
data/capitals/capitals.json         `carrier_launch`: wings, triggers, gaps, lanes, the wait; `capital_brain.launch_m` (15 km)
```

- **Craft.** A carrier's craft are counts by type (`stock`), filled from its loadout's `launches` up to its bays' capacity when it
  is made (full by default, the maintainer 2026-11-26); once in play the pool gets their worth of ships. A lone capital opts out:
  `CapitalHangar.stocked_on_spawn` off (tests, the balance fights) or `empty` (a scenario capital with `"hangar": false`, the
  showcase's parked line-up, `hangar empty`). A spawn's data may say how many fighters it has (`keep_fighters`: a fleet file's or a
  scenario capital's `fighters`), or `"chance"`: `HangarRules.chance_fighters` picks one of the loadout's `chance_fighters` by a hash of
  the seed and the ship (a G'Quan's 12 or 24, Q225). A craft exists only while out: it is
  taken from the ship pool to launch (as the carrier's faction, its catalogue pilot, a wing callsign from `carrier_launch.callsigns`
  so a Starfury wears its wing's livery) and given back when it docks.
- **The pool** (`ShipPool`, combat.md §15.6) is shared by all carriers. Whoever has craft aboard or on their way (`hold_for`: a hangar, a
  cradle carrier's complement, a fleet's wings) tells how many by `craft_held()`, and `prepare_pool` (`ready_for_holders`) builds only
  what the parked ships do not cover: the pool grows to the most craft ever in play or aboard at once. A carrier that died or was
  taken back (`FleetRelease`, `stand_down`) leaves its ships to the next. What a scenario, an encounter or the station had built
  (`prepare`, `reserve`, `reserve_more`) stays on top for those that hold none: `free_count`, `make_free` and an `acquire` without a
  holder leave the held ones alone. A ship starts each life with nothing of its last (side, marks, hull, missiles, wing, home, folded wings).
- **Bays** (`BayBerths`, from `hardpoints.json` `bays`). Each bay gives cradles nose out of its mouth on its floor (a third of the
  mouth under the exit point): a bay with a lift (the Nova, Q71) `elevator_abreast` (3) lanes side by side in `elevator_rows` (2)
  rows 14 m apart on the lift; a big hall
  (the Omega) `lanes` (3; the White Star 1, since its Nials leave in line) at its back; a bay with `berths` (the Asimov's) that many mid-hall; any other one
  mid-hall (the Hyperion's single-fury bays, Q58).
  A bay with `break_up` (the G'Quan's halls, whose lanes lie between its lasers: 1 up from the upper, -1 down from the lower, Q243; the Stormfalcon's, down from under its bow)
  sends each launch off to that side at `BayHolds.BREAK_DEG` (40 to 70 degrees) as soon as it is let go, and its craft coming home wait
  on that side and come in from there, so none crosses the beams.
  A bay with a `lane` (the Victory's: `bend_m` ahead of its mouth, `out`, `round_m`) has lanes that turn there: rows, approach points, visitors and
  waiting places all follow the curve (`CarrierCradles.lane_point`, `Row::bend`). A berth in `berth_alone` needs the whole mouth, so no other lane of
  the bay is used with it. A berth with a `berth_run_m` below 0 lies on the open deck ahead of the door and does not wait for it; `berth_stands` are
  the places beside its lane where its craft stand in sight. A launch empties one and comes over into the lane in `LIFT_S` (`Row::stand`), a landing fills
  one; `match_stands` keeps them in step with the stock. A carrier with a big gun sends nobody out and lets nobody in while it takes the
  ship's power (`held_back`). A bay takes its `craft` and any its `poses` name (the Kestrel).
  **Roles.** A bay's `launches` and `recovers` list the types that leave by it and that come home to it; a list left out means every
  craft the bay takes (`BayBerths.launched_by`, `recovered_by`; `CarrierCradles.launches`, `recovers`). The Warlock's bow bay launches
  its Starfuries three abreast and recovers none; the bay in each flank takes them home, both at once, and is where its shuttles leave
  and land. The hangar holds as many craft of a type as the bays it leaves by have room for (`capacity_for`).
  **Through the skin** (`SkinBays`, the battlecrab in its three sizes, Q223). It has no bay: each `fighter_exit` mark of its hardpoints is one berth
  for one of the hull's `skin_craft` out of every wave (6, 12 and 18 Shadow fighters by size: one, two and three waves), which start `skin_run_m` inside the body, nose down, and come out through
  the underside, one after the other. No door, no light and no part to shoot off: a way out is lost with its section (`CapitalDamage.bay_works`). Coming home, a fighter goes in the same way from below the legs' tips.
  The ways out lie so close together that waves in the air at once would meet, so only `home_per_lane` (1) fighter flies home to each at a time:
  the others stay with their pilots until the one before is drawn in (all home in half a minute, a minute, and under two by size).
  Their number stands in the loadout alone: `wave` (6) cuts it into waves, and the ways out share it.
- **Growing again** (`FighterGrowth`, `regrow_s`, 300 s; the battlecrab alone, Q514). While it has fewer than it was given, a new fighter is there every
  five minutes, one at a time, by the game's clock, so also while the ship is out of play; not once the section they leave by is lost. It goes out with the
  next wave, or after the last one into the wave with the fewest; the player's on his next order. (A Drakh carrier's relief, `relief_s`, is another rule:
  that raider hung on its rack already.)
- **Traffic control (M10-T117, Q142).** Every `CarrierDock` (a capital's hangar bays, a raider carrier's pads) owns a
  `TrafficControl` (`traffic`, label `<ship> hangar` or `<ship> pads`, on the `atc` console) with `HangarTraffic` rules; no
  bay keeps a queue of its own. A launch order is one ticket of craft still to be made (`TrafficControl.ask_unmade`): a
  wing's fighters, a `launch(type, count)`, a pads' `launch_all` go as one group in the order asked, nothing cutting in,
  and each bay sends the first of its own queue (`queue_of`). A craft coming home holds a ticket of its own, `hold` while it
  waits at a place of its own beside its lane (`BayHolds.place`) and `cleared` once it may come in: one at a time on each
  lane's axis, the back row of a lift first, none while a launch of the bay is under way (`clear_in`, `sending`). A bay
  launches nothing while a craft coming home is cleared or within `RETURN_CLEAR_M` (400 m) (`returning_near`).
  - **Nobody holds up the line.** A cleared craft that its cradle has not taken within `COME_IN_S` (45 s) breaks off: back to its place,
    behind everybody else (`break_off`). It tries again for as long as it is called.
  - **A launch and a recall on one bay.** Craft coming home go first. A launch order that has waited `LAUNCH_WAIT_S` (60 s) for them has the next
    turn: those cleared come in, no more are cleared until the order is out (`launch_has_turn`). The next order waits anew.
  - The pads keep the same rule scaled to them:
  a launch waits while a craft coming home is within 400 m of its own pad's approach point (`pad_may_launch`), a craft
  coming home holds at its approach point while a launch from a pad within `PAD_NEAR_M` (100 m) of its own is still leaving,
  or another on its last 150 m passes within `PAD_PASS_M` (24 m) of its lane (`pad_clear`), and a `scramble` is one group sent at once. Tests: `test_carrier_launch`
  (two craft called to one lane), `test_strike_carrier` (a launch beside a fighter coming home),
  `tests/unit/test_bays_keep_no_queue.gd`.
- **Nothing is launched into a hull, and nobody comes home through one** (`DockLookout`, `dock_watch.rs` over the kernel `dock_kernels/ahead.rs`).
  A launch's whole way is flown ahead first, lift, push, run out and `PILOT_S` (3 s) more, against every big hull and wreck piece as each flies
  on and turns; its own hull is left out, and a carrier that turns must have it clear whether the turn goes on or ends. A bay tries its next four
  ways out: only when all of them are met does the launch wait, in its queue or on the lift's floor, and it goes the tick one is clear. A hull
  merely near stops nobody. One that comes before a craft already out of the mouth ends its run out: its pilot has it at once and flies it clear.
  The player's wings read "holding, lane blocked", an ally's captain answers `launch_hold`; a scramble leaves such a pad's fighter for its turn.
  - Coming home, a craft whose straight way in is met is not cleared, or breaks off without losing its turn, and asks again. On the way it keeps off
    hulls and wrecks by the pilots' own way out (`way_out.rs`, `Wish::alone`), one that leads into no other craft, and off its own carrier when it is too fast to stop short of where it is
    bound (`Wish::home`) and the carrier does not swing about: the rows take it out of that sweep. One on a bay's lane pushes on every axis with its nose held.
  - Cost: a launch asked about beside ten warships about 15 us, only while one waits or leaves (ten looks a second).
- **Launch and recovery rows** (`dock_kernels.rs`, native, per tick for every craft under a dock). A bay row runs out along the
  mouth for `run in + clear_m` at the cradle's acceleration (15 m/s²), then flies on by itself for `run_out_m` along its own way
  (`BayHolds.way_out`, fanned) before its pilot takes it: one with nobody to fight stops there. Where the hull reaches out over
  the mouth it first flies `straight_m` on along its lane, to turn only once it is past that (the Warlock's upper cannon). A
  lift row first rises `elevator_travel_m` over `LIFT_S` (4 s, eased). A recalled craft flies round the hull to its hold place
  from in front, stops there, joins its lane's axis once cleared and comes to its approach point (`lane_velocity`), is drawn in at a walk (`BAY_ENTRY_MPS`,
  30 m/s at most), and in a lift bay waits on the floor (`EVENT_IN_BAY`) until the lift takes the craft aboard down
  (`begin_lower`). Rows depend on themselves alone, but for the `sidestep` round the
  carrier's other craft and the **line** (`in_line`): a craft flying home behind another that goes its way, within 25 m of its own way, closes on the
  place 60 m behind it only as fast as it can still shed, and steps aside from the rest; so too in a bay's lanes (the Sharlin's lie 13 m apart), but not before a pad. In 2000 modeled recalls of an Omega's 32 through hard
  turns (`tests::recall`) 4.4 % saw two craft touch instead of 8.7 %, all home as soon (375 s); 0.3 us a craft a tick. While the carrier swings, a craft out of
  the lanes also closes on no other faster than it can shed (`slowed_apart`); at all times that jammed the wing (520 s). A hangar's rows run `step_bodies` on the main thread: they read the carrier
  and each craft flying home from the physics server and place every other craft's body themselves (transform, velocity, the
  carrier's spin); GDScript hears the events and steers the craft flying home. 1 and 6 threads are identical.
- **A carrier under way** (`HangarMotion`). A craft coming home is told what the carrier's mains add in a second (`lead`), else it would trail
  behind a carrier under thrust and never reach the bay. It plans its approach with the braking that thrust leaves it (`brake_against`): beside a White
  Star on full mains a Nial has 6 of its 36 m/s². Above 8 m/s² at the approach point (`SWING_MPS2`: 6 degrees a second for an Omega, 10 for a
  White Star) the carrier **swings** too fast to follow: nobody is cleared in or sent out, cleared craft go back to waiting without losing their turn,
  and all stand off without turning with the hull, which does not touch them. Craft in the mouth finish; the hull carries them round with it, so
  they do not touch those outside either ([§22.19](carrier-wings.md) "Coming home through a turn"). Half a second after it steadies the bays work again. A
  carrier that turns hard several times a minute takes few in, but none is stuck.
- **Bays at work** (`CapitalHangar`, at 10 Hz; a moving lift every tick). A door (Hyperion, Q73) opens for its own bay's launch, for a craft of its
  bay being drawn in or within `door_lead_m` (1.5 km) of its mouth, and shuts `door_idle_s` (3 s; the
  Sharlin 10) after the bay was last used, never on a craft in the doorway (`BayLeaves`). A
  lift sinks empty, takes a trip up (its rows start their lift the same tick, `BayElevator` in step with them), frees its lanes once
  the trip is at the floor and sinks for the next 1.5 s later (a wing of 12 in about 22 s); craft drawn in gather for `LIFT_GATHER_S` and go down together. Lane bays send a craft
  every `launch_gap_s` (0.8 s) onto a free lane. A shuttle that folds its wings (`WingFoldNode`) folds them before it is drawn in and spreads them once let go.
- **A door that is hull** (`BayLeaves`, the Sharlin's). A door whose `plates` in `hardpoints.json` have a `hull` (the corners of a convex body)
  stops shots and craft while it is not open, and pilots keep off it. How many leaves there are and how each goes is data alone. They are shapes on the ship's
  body for Jolt, 8 m deeper on the hall's side than they look (a fast craft would step over 2 m), and the last volumes of its surface in the core
  (`set_surface_tail`), hit as the bay's section. They follow a moving door in steps, 25 in the core and 5 in Jolt; the core's rows see
  a step at the next tick's sync. A hit never stops a door. A bay that is lost takes such a door along until the ship is restored; for everyone who waits
  it then counts as open. The other doors (roll-up, skin, the White Star's) are pictures: nothing stops at them.
- **Decisions** (`HangarRules`, at 2 Hz). The brain counts the hostile fighters and warships within `launch_m` (15 km) of a
  carrier at each think (`launch.rs`; `EVENT_THREAT` hands changes on, `CapitalBrains` passes them to `on_threat`). The first wing
  goes on any threat; the next (Q73: the Nova's two wings of 12; the Omega's four of 8) once the threat, a warship weighing `warship_weight` fighters,
  grows to `next_wing_threat` (1.5) times what the last met or the wings out lose `next_wing_losses` (a quarter). The battlecrab's 0.01 sends each
  wave of six as soon as the one before is out, while any enemy is left. Recovery as the
  raider carrier's (Q25 to Q30): after a fight, nothing hostile within reach for `calm_s` (30 s) calls everyone home; a craft
  under `fighter_return_hull` (20 %) comes home alone; a withdraw waits for them, docking or, in a fight, formed up
  ([§22.20](carrier-wings.md)), `wait_s` (90 s) at most (0, the battlecrab: it calls none and waits for none, `LeaveAtOnce`). The ship never waits for its bays: its brain flies
  on while its hangar launches, and a raid's carrier steers while its last fighters leave (`CarrierManeuvers.steer`). `auto = false` (the
  console, tests) stops the hangar's own launches and recalls; a jump still recalls.
- **A cradle carrier's own fighters** (`CarrierComplement`, M10-T122, Q155). Outside a raid the strike carrier carries a pooled
  fighter on every cradle (18). On `on_threat` it launches one wing a fight: from its loadout's `launches` (6) to all, a hash of
  its display name and the sortie (`launch_count`; 1 and 6 threads agree); the rest stay clamped. `calm_s` calls them home
  (after `wait_s` the next fight launches without stragglers), a withdraw waits for them, a hulk launches nothing. Off for a raid's carrier and a scenario's `"hangar": false`.
- **Warships on racks** (`WarshipRacks`, Q264, Q315, Q318, Q732). The Drakh carrier's 40 raiders are capitals, with sections, a beam and a captain's brain, so
  no cradle dock and no ship pool can hold them. Any hull whose loadout `launches` a capital gets racks from its `cradles`.
  - **A pool of its own.** Those that hang are counts, each drawn as one far mesh (`RackLook`). As many real hulls as may be out at once are built
    once the carrier is in play and stowed between sorties, since building a capital in a fight would hitch. They are built one after the other, each in
    two steps four ticks apart (`RackHulls.work`; forty take 5 s), since forty in one tick were a freeze of 0.7 s; what is loaded and worked out once for their
    kind has steps of its own. The joined Exile warship's pieces are built the same way. The core keeps the faces of hulls it has seen
    (`Shapes`, `surface_rows.rs`), so the second raider's surface is a copy and five that drop together cost one frame 17 ms. A wing sent before its hulls are there
    drops, whole, once they are. One that comes home hangs again as new.
    A destroyed one serves again after 30 s (`RackHulls.SPENT_S`), and a launch with no hull ready waits for it. One lost for good (it drifts disabled) is built
    again with nothing hostile near, one every 5 s; in a fight only when a launch has none to wait for.
  - **Wings** (`RackWings`, `RackWing`). `carrier_launch.hulls.<type>.wings` cuts the racks into wings, front row first: the Drakh carrier's eight of
    five are her eight rows. Each has its own order, callsign, count and losses, for the same pages and rows as a hangar's wings.
  - **How many are out.** A pilot's carrier: all of them. A captain's: `out_at_once` (5, one wing), or a fleet's or a scenario's own number. He sends
    whole wings: once the one out is lost or back aboard the next goes after `relief_s` (15 s), the fullest first, so a fight never meets forty.
  - **Out and home.** A raider drops straight down `clear_m` (150 m), its whole wing with it, the next wing `launch_gap_s` (1.5 s) later, and its captain has it. Coming home it
    flies round the hull until it is below the keel, then along one bent way to its rack. Only while it drops and is drawn in do the two pass through each other: at any
    other time the hull is as hard for its own raiders as for anybody.
    A carrier with nothing hostile near holds its course while they come in, unless a pilot or an order flies it.
  - **The racks pull them in** (`draw_mps2` of `carrier_launch`, 40 m/s2; `native/src/dock_kernels/draw.rs`, `RackFlights._pull`). A raider's side thrusters
    alone (13.5 m/s2) need half a minute for the 2 km from its place in formation, and two stops on the way made it 69 to 87 s. From 3.8 km on, in full from
    2.8 km, its rack adds a force to what its engines push, never more than the way asks for, built up over 0.7 s. It gets into the plane of its own row
    first, so wings from port and starboard pass each other in neighboring rows; stays 1.2 m lower for each meter it is beside its rack; and is taken at
    55 m/s, without a stop, to slow down inside the recess. Those on their way in keep apart as boxes (`box_apart`), not as balls: side by side they are
    half as wide as they are long. Each looks at all the others in turn until it closes on none faster than it can still stop, one that comes up
    below another can stop when that one does, one that needs to pass another goes under it, and none rises past the keel before it is cleared in.
    All forty hang on their racks 25 s after the order, one wing after 23 s, one whose carrier swings round meanwhile after 28 s. Far from the carrier
    they fly round stations like anyone (`close_in` only within 3.8 km of the rack). A hull without `draw_mps2` (the joined Exile warship) takes its
    own in at a walk, as before.
  - **Off the hull** (`native/src/off_hull.rs`). The tips of a 7 km hull at 6 degrees a second move at 360 m/s, faster than a raider gets away from
    rest. So a raider's captain keeps out of the ball the hull can sweep, and leaves it by the shortest way that stays clear (`capital_brain/own_carrier.rs`).
    One that forms up or comes home flies inside it, below the keel near the middle, where the hull moves least: the docking rows look 16 s ahead
    along the carrier's turn and pick the velocity that keeps the most room.
  - **In formation** the wings stand in pairs, one on each flank, 800 m below the keel (`RackWings.flank_places`): there no
    turn about a single axis sweeps the hull over them. A carrier with one wing has each under its own recess (`RackFlights.form_place`). To defend the ship or to fly at will with nothing
    hostile near is to stand there.
  - **Decisions and orders** are the cradle carrier's: any threat within `launch_m` launches, `calm_s` calls home, a badly hurt one comes home by
    itself, a withdraw or a jump waits up to `wait_s`.
  - **A jump** (`RackJump`). Those out form up and go through the ship's point beside her, as a hangar's fighters do; nobody is called home. The push that
    her drive gives her into the point they get too, or she would leave them behind. A pilot's
    come out with her, a wing a tier, and take their places again; a captain's are on their racks once they are through. With nothing hostile near a
    captain takes them aboard before he jumps. Who is not in place in time stays behind.
  - **A lost section** takes those that hang on it and those just dropping; whoever is on the way to it gets another rack or is turned away.
- **A ship of three** (`JoinedPieces`). The exiles' warship is an upper half and two lower ships, each a capital with an asset, a row and a loadout of its own.
  The whole's `cradles` say so: `joined`, the `craft`, its `sections`, its place, mass and `hull_share`; its `parted` meshes are the ship without one or both.
  - **Joined they are the ship**: one body, one bar, one captain. Parted, `PartedHull` takes their sections, shapes, guns, drives, mass and drawing off it, and
    `PieceHulls` puts the same ones into play as warships that fly off sideways to `clear_m` and fight. They are a wing with a wing's orders.
  - **What flies by itself is not the ship's** until it is back, and that is told apart from what is destroyed. `CapitalDamage.set_away`
    leaves the away sections, guns, drives and bays out of every list, so no share, wireframe zone or mark, subsystem row, status
    count, captain, repair or lock counts them; the native gun rows leave the away mounts out of their counts, and the wireframe is
    drawn from the mesh of what is left. A lost piece stays listed, destroyed. A gun that goes over with its piece keeps its reload.
  - **Damage goes along**, both ways, and nothing is healed. Sections, guns and drives go over as they are. The hull is one pool while joined: what it lost is shared out by
    where the hits fell (`PieceShares`). The most the ship can have stays the whole ship's, so its bar shows what is missing. A piece destroyed or
    disabled stays gone until the whole ship is repaired. One without a drive, or whose own bridge is gone, or with hardly any hull left cannot leave.
  - **The captain** parts the ship once a fight, against `parts_against` (2) hostile warships or stations or one more than `flank_deg` (60) off the bow, with more than
    `parts_above` (0.4) of the hull left (`carrier_launch.hulls.varn_exile`). After `calm_s` they join again. A pilot does both from the comms menu.
  - **A jump.** Only the upper one opens a point. In peace they join first. With hostiles near they close up for 25 s at most and go through its point as its guests
    (`JumpCalls.bring`); a flown ship takes them along at once and they come out beside it.
  - **The upper one lost**, the others fight on, each by itself, and join nobody.
- **Power** (Q72, Q78). No power (a hulk), a lost bay or a dead carrier launches nothing; a recall is refused and a craft on its
  way back is let go (T19's rule), but one with its nose in a bay's hall already finishes docking; doors without power stay where they are. Craft aboard die with the carrier (Q28).
- **A bay's section is lost** (`BayLoss`). Each bay stands on the `section` its hardpoint names. With it go the craft standing there
  (their share of those aboard: the room gone of the room there was) and any in its hall; the bay launches and takes in nobody until
  the ship is whole again. A craft coming home is turned away (`HangarBays.turned_away`, with the reason) and flies to another bay that
  takes it, if there is one; one past the mouth flies on. The captain answers `no_bay` (`orders.json`), a withdraw waits only for craft
  a bay still takes, a visitor is refused or turned away, and a liner's shuttle leaves as a civilian. A bay shot off by itself turns
  craft away; those aboard live, but cannot launch by it.
- **Cost.** Two carriers launching through the seeded battle (debug Godot): 18 to 19 us a carrier a tick (82 us when GDScript
  placed the bodies), the native rows about 1.7 us a craft under the dock; a hangar with nobody out and its bays at rest sleeps.
- **Console.** `hangar [info|list|stock|launch [type|wing] [n]|recall|jump|auto on|off|door <bay> open|shut|fold <ship>]`;
  provider `hangars` (`info.md`).
- **Tests.** `test_blocked_lanes`; Rust `dock_kernels::ahead`, `dock_kernels::tests::homing` (fighters called home from anywhere, none into its carrier), `tests::recall` (32 called home together, and how many of them touch), `dock_kernels::tests` (a bay launch's run and speed, a lift up then the run, a capture at a walk, the wait and the
  lift down, a pad row unchanged), `capital_brain::tests` (threat counts, no event for an unchanged count); GUT `test_hangar_rules` (options, wing sizes, the next wing, calm, hurt, the jump's wait, callsigns, lanes on a lift, at a
  hall's back and mid-hall, shared lanes, the lift's states, a scenario's `hangar`), `test_wing_fold`, `test_carrier_launch` (wings,
  lift, doors, a fold, threat and calm, the jump's wait, a hulk), `test_carrier_traffic` (three carriers get every craft home
  through a launch, no ram), `test_hangar_motion`, `test_hangar_recall` with `_omega` (slow), `_orders` and `_threads` (all recalled at once and sent out again, three rounds, at rest,
  on the mains and through hard turns), `test_strike_carrier_recall`, `test_hangar_section_loss` with `test_bay_loss` (a lost section on every kind of hangar), `test_warship_racks` with `_threads`, `test_own_ship_racks`, `test_rack_recall` with Rust `dock_kernels::tests::draw` (warships on racks), `test_piece_shares`, `test_joined_pieces` with `_threads`, `test_own_joined_pieces` (a ship of three), `test_bay_holds` and `test_carrier_launch_threads` (a Nova and an Omega launching through the seeded battle, 1 and 6 threads
  byte for byte).
- **Known gaps.** A craft flying home is steered in GDScript (`CarrierPads.steer`). The Nova's lift is drawn over the hall's floor, not cut into it; craft aboard are not drawn.

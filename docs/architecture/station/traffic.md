# Architecture: Babylon 5 station, ai and traffic

Part of [Babylon 5 station](../station.md): the AI, traffic and wings at the station (§20.4).

### §20.4 AI and traffic at the station (D74, D78, T10)

```
native/src/kernels/pilot.rs     pilot::avoid at a big hull: slide_along (the wish turned along the skin), the pull-out, swept rings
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
src/ai/route.gd                  + lane, lane_arrival_m, a waypoint's face, spin and roll (add_lane)
src/targeting/targetable.gd      + SPEAKS_FOR: a body whose shots are answered at another's marker (the drum, for the station)
src/world/docking_plan.gd        DockingPlan (pure): the main docking bay's lane in and out, the freighter's lane
src/world/station_traffic.gd     StationTraffic (Main's child): dock, undock, freighter, raid, scramble, the run (M7-T56); its parts:
src/world/traffic_bay.gd         TrafficBay: the docking bay (`bay_busy`)
src/world/traffic_cargo.gd       TrafficCargo: the freighters at the cargo bay
src/world/traffic_flow.gd        TrafficFlow: how the traffic starts its ships
src/world/traffic_places.gd      TrafficPlaces: the routes, the run's points, `view_cargo_bay`
src/world/traffic_ships.gd       TrafficShips: the ships' entries (`lane_busy`)
src/world/traffic_console.gd     TrafficConsole: command and provider `traffic`
src/world/station_raids.gd       StationRaids: raids with the station as objective
src/world/liner_shuttles.gd      LinerShuttles: the liners' shuttles (`take_home`)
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
src/props/cargo_ferry_conflicts.gd CargoFerryConflicts: which trips of a plan get in each other's way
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
  Away from big hulls the wing flies as recorded from the GDScript pilots (`test_brain_think_parity`).
- **Raid targeting (maintainer).** `AttackState.score`: with a hostile big hull among the contacts, the last attacker
  inside `KEEP_ATTACKER_S` gets `ATTACK_W_ANSWER` (1.0, above every other term); when that attacker is the hull itself (the
  grid's guns; the drum's shots name the station through `Targetable.SPEAKS_FOR`) the hull is the target though no rigid
  hostile list holds it. `AttackState.hull_aim`: a run on a hull aims at the mount it aimed at last while that works, else
  the nearest working mount on a hostile hull (lower slot on a tie), else the hull's nearest skin; the point's velocity is
  the row's plus the skin's (`Tick::velocity_at`); the run is the gun run (approach, break, extend), never the slash. An
  objective that is a hull is transited to until its skin, not its centre, is within sensor range. The mounts come from
  `PickJob.points` (taken at the launch: taken, live, not knocked out, any grid kind) resolved to rows in the job before the
  pass (`Field.sub_points`).
  **With no orders** (Q437): a pilot free to attack, with no ship to fight and no objective, takes a hostile station whose skin is
  within sensor range (`station_near`); any hostile ship it can see comes first. For 30 s after the grid hit it `hull_aim` takes
  the nearest mount that holds it as its target. In the low-attention tier its shot lands where its line meets the hull.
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
  short of the hold point, the hold point with the nose away (at most 2400 s, longer than one pod alone takes over a Saturn 8: the traffic sends it on when the pods are done),
  the far point again; 20 m/s.
- **`StationTraffic`** starts ships from the pools with the `civilian` profile and a route, marks them `tier_exempt`, and
  steps its own few entries a tick: a transit that ended takes the lane; a docking ship asks the main docking bay's inner
  doors open (`StationAirlock`, M7-T25: `AirlockDoors` stepped each tick, the leaves slid each frame, timing in
  `data/station/airlock.json`) once its nose is 400 m from them, lets go once its tail is 3 m past their plane, and goes back
  to its pool (`docked`) when they have shut; an undocking ship waits in the void until they stand open, turning with the drum
  (M7-T61: a lane's hold that asks for a turn keeps the roll; the brake stopped it, and the Narn transport's 46 m span, left
  25 degrees askew, met the doorway's edge), and lets go once wholly out; a freighter in the hold at the bay has its cargo carried (`FreighterCargo`, `freighter_unloading` or
  `freighter_loading`) and, when the bots are done, flies its lane's last leg (a new lane from where it holds); a lane that
  ended leaves through the gate (`TrafficPlaces.departure_route`: at 120 m/s, a heavy hull no faster than its side thrusters turn it onto the
  gate's axis from, `outbound_mps`, 67 m/s for a Saturn 8 tanker; asking the gate's traffic control as a group of one, M10-T116)
  or 12 km straight on, then the ship is released (`undocked`, `freighter_left`). `raid(n, scramble)` acquires raiders with the
  station as objective, out of the gate when there is one (the raid one arrival, out of one opening). **The run (M7-T56)**
  runs while the `EncounterDirector` is on with `station_run` (or `traffic auto
  on`): `lane_ships` (5) civilians on their way between the gate and the station, placed along the line from a lane's first
  point to the gate when it starts (arriving and leaving by turns), then one more (through the gate to the docking bay or a
  Saturn to the cargo bay, or undocking) whenever one has docked or left, at least `lane_spacing_s` (40 s) apart, one freighter
  at the bay at a time, no undocking while a ship is in the bay's void or tunnel. Arrivals keep 600 m to one side of the run's
  line and departures to the other (`RUN_SIDE_M`; on their own side from 8 km off the gate, `AXIS_RUN_M`, since a ship that comes out at 200 m/s cannot
  get there sooner), so they never meet head on; an arrival flies in on a lane-style route (kept to its legs) that slows into an entry point 3 km out on its lane's
  axis before the lane takes over (before M7-T56 a ship from the gate crossed the axis at 120 m/s, overshot the lane's first
  point and rammed the drum beside the mouth, every time). The docking bay takes one ship at a time: arrivals wait at their own
  points along its axis (700 m apart, one past every docking ship still on its way in) and take the lane only when no ship is on
  it, in the tunnel or in the void, docking or undocking. A ship sent on after a lane gets a new route
  that starts at its first waypoint (`BehaviourFollowPath.attach` resets on a different route, `AiPilot` restarts the native
  slot): before M7-T56 a departing ship took its lane's end for its departure route's and was let go 5 km out.
  A lane's first point has no leg to be steered along: a ship flies at it with its nose on the change of velocity (as a civilian back from a
  flee does), so a freighter stops its drift with its main engines and does not circle the point.
- **Liners (M10-T53, Q85; `LinerTraffic`, numbers in `data/station/traffic.json` `liner`).** An Asimov liner's call is a
  `LinerVisit` (liner_visit.gd) that `StationTraffic` steps with its own ships: phases `gate`, `inbound`, `holding`, `outbound`.
  - **The liner** is a `CapitalShip` built when the gate's arrival vortex is open (asked of the gate's traffic control,
    `bring_through`), out of the low-attention tier for its visit and flown by its helm's orders (`CapitalShip.set_course`),
    which `LinerTraffic` gives twice a second: at traffic cruise (120 m/s) toward its **standoff spot**, slowing by
    `sqrt(2 a d)` with `brake_mps2` 0.2 (the hull's retros give 0.3), its bow turned at the docking bay's waiting points for
    the last 600 m, then holding there. The two spots are 2.5 km to the gate's side of the docking lane, 1.5 km above and below
    its axis and 3 km out from the mouth (station frame `[2500, +-1500, -6500]`): off the sphere, between the run's two sides
    and clear of both lanes. About 11.5 min from the gate to the spot. Both ways it keeps to the big ships' lane, 1.5 km
    above or below the small ships' (`BigLane`, whichever side its spot is on), and off whoever is in its way (`HullRoom`);
    leaving, the gate's traffic control flies it from 10 km out and through. While the control
    holds it (an arrival has the gate and it can still stop) it holds short: stopped on the axis, or where it is off it
    (M10-T116); one the vortex did not take is let go 1.5 km past it. A pair comes out of the gate one at a time (3 km apart) and
    leaves 8 km apart, and no liner comes out while another flies out toward the gate (the two ways share its axis). A lost liner's
    wreck stays until the player is 20 km off (`FleetRelease.drop_far_hulks`); the next liner takes the other spot.
  - **The shuttles** are the hangar's own two (`CapitalHangar`, its `auto` off: `launch`, `recall`). Let go ahead of the bay
    a craft gets a `civilian` pilot (`AiPilotDriver.brain`) and joins the docking bay's queue as any docking ship
    (`StationTraffic.adopt_docking`: a waiting point, the lane in its turn, fighters first). Behind the shut inner doors it is
    not released but kept inside (`shuttle_inside`: no collision, clamped, `inside_station`, held 400 m behind the void in the
    hull, where no ship in the void meets it) for `inside_s`, then sent out as an undocking ship (`send_out`) once the bay is
    free; at its lane's end `StationTraffic._leave` hands it back (`LinerShuttles.take_home`): a route to a point 500 m ahead of the liner's
    bow, where the hangar takes it in (its entry stays on the traffic's list as kind `shuttle` until then). Two trips each
    (unload, load), `aboard_s` between them; no trip starts once the stay is over, while Control shelters the civilians or
    while the station has no power. With one inside as the power goes, it is let out off the bow at once and leaves (`TrafficFlow.let_out`). Both shuttles' two trips take about 19 min, so a stay at the short end of its range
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
  - **Cargo** is the break-up chunks named `pod*` and `tank*` (`FreighterCargo.is_cargo`): a Saturn 3's three boxes, a
    Saturn 4's four boxes or two tanks, a Saturn 8's eight or four; the arms holding them are the ship's and stay on it. The
    hull is hidden while its cargo is off; the other chunks ride the ship; a pod on the hull is the ship's child, a carried one is
    in the station's frame (with the bots, physics interpolated, stepped after the fleet, `PRIORITY` 50).
  - **`CargoFerryPlan.for_freighter`** (station frame, from the chunks' boxes and the collision shapes not inside a cargo box):
    pods come off nearest the bay first (unloading; loading is the reverse). A pod longer than `LONG_POD_M` (60 m) has two bots,
    at the end toward the bay and the far end, else one; each holds `STANDOFF_M` (8 m) off its end. The pod slides aft clear of
    mounts in its front (a Saturn 3's pylons), a tank backs out of a socket round its end (a Saturn 8 tanker's junction,
    `SOCKET_M`: the fore tanks forward, the aft ones aft), easing `SLIDE_EASE_M` outboard on the way; it lifts outboard (the
    first of `LIFTS_M` whose aft sweep keeps `SWEEP_CLEAR_M` from the boxes and the pods still on), slides aft past the stern, eases onto the bay's middle and goes in until wholly behind the
    back wall; it stops at the corners off the hull. A bot whose end is boxed in on the hull (`GRAB_CLEAR_M`) takes hold after the
    lift. A tank turns 90 degrees onto its side over `ROLL_LENGTH_M`, done `ROLL_DONE_M` before its leading face reaches the
    mouth, so it fits the 26.7 m opening. Empty bots come out of the wall on their lanes, behind the stern, and in from the side
    (stepping outboard until the way clears the boxes by `BOT_CLEAR_M`, the last leg as clear as the hold).
  - **`CargoFerryJob`**: a convoy of up to `CONVOY_MAX` (8) `CargoPodMotion`s in the station's `CargoPodFleet`, a crew a block. `FerryPod` moves only while every bot it needs
    there holds it (they hold `GRAB_S` first); bots holding it sit at their fixed offsets. Loading lets go of a bot at its grab
    point and the last on the hull, then the bots fly home empty; the hull mesh comes back when the last pod is on.
  - **Blocks that hang together leave together** (`CargoFormation`). The rule names no hull: two blocks may go as one formation when
    every cargo pod can fly to its hold and wait there with both still on the ship, and they lift without closing on each other. So
    all the boxes or tanks of each Saturn go together, and the Bokmai's, off one spindle, never do. Boxes hung end to end (a Saturn
    4's or 8's) are held by their outboard sides, since no pod fits between their ends. Nothing leaves the hull until every
    block of the formation is held. They fly as they hung: level where their ways keep apart (`abreast`), nose to tail in line, at
    least `FILE_GAP_M` (5 m, plus the pods at the ends) apart. A block brakes with the one ahead (`FerryPod.follow_m`); braking as if
    that one stood still would leave 100 m between them at cruise. Behind the doors neighbors in line share a lane as far as
    its length holds them. Loading is the reverse, the fore blocks first. Blocks that may not go together keep the single file, `GAP_M`
    apart. Every block stays its own: an abort, a raid or a partial load is settled block by block.
    Cargo pods on one lane follow each other `CargoDoorGate.QUEUE_M` apart and wait in line at the doors; one that let go in a raid
    joins its lane home only behind a block still being carried in on it.
  - **Crews are not in step to the tick** (`CargoCrewHand`, every number there). The blocks of a formation come free of the ship one
    after another, 1.2 to 2.3 s from the first to the last, in another order each visit, hang 0.2 to 1 s and draw away; onto the
    ship the same. A pod steadies 0.1 to 1.4 s before it grips, and one in 14 needs a second try (2.6 s more). Under way a block
    wanders up to 1.1 m in height, 0.5 m to the side and about 1.6 m along (`FerryPod.sway`, `pace`), none of it near the ship or
    the bay's mouth; the first ones off hold back for the last, and those behind fly up to 16 % faster until they are back in place.
    Each value is a hash of the job's seed, the block and the step, and the seed a hash of `scenario_seed` and the number of the
    visit (`CargoPodFleet.next_crew_seed`); `CargoLoadTime` runs seed 0. The Bokmai's blocks, one after another off a spindle, keep
    their exact timing.
  - The plan is made anew where the freighter lies once it is at rest (`TrafficCargo`): it glides 8 m on after it reaches its hold
    point, and a block taken from anywhere else would jump by that much as it comes free.
  - **Fighting** (the fleet's alarm, `bots hide`): with the pod's leading face more than `DROP_SHORT_M` short of the mouth its bots
    let go and hurry home (the far bot over the pod), it waits where it is, and after the quiet they come back along the same way
    and carry on; nearer the bay they carry it on inside (unloading) or back inside (loading). An empty bot turns back as before.
  - **Clearance** (`test_cargo_carry_clearance`, every pod of the five hulls, against the station frame's and the Saturn's chunk
    meshes): bots 8 m from the hull and 5 m from the Saturn and from a pod they let go of; a carried pod 5 m from the Saturn after
    its lift and 8 m from the hull outside the bay, 4 m in the bay's mouth (17.2 m of pod in a 26.7 m opening).
  - **To watch it** (`traffic freighter <type> show`): the Saturn starts 300 m short of the hold point backing in, the bots leave
    the wall at once (`FreighterCargo.start(early)`: the pods wait, `FerryPod.berthed`), and when it holds `berth` plans the job
    again from exactly where it stopped (`CargoFerryJob.replan`, the bots go on along the same lanes); the player is put beside the
    lane (`TrafficPlaces.view_cargo_bay`). The first pod is taken about 75 s after the command.
  - Ambient as the bots: no body, target or row; GDScript (a pod and two bots a tick).
- **Cargo pods carry it (T34, maintainer 2026-11-14; accepted live).** The carriers above are cargo pods (T33's 6 m craft), not
  maintenance bots; the bots are the repair crew only (T35). `CargoPodFleet` (the station's child beside `Bots`) holds the
  `CargoPodCraft`s (`CargoPodRig` on a node following its `CargoPodMotion`, T30's `BotFerryMotion` renamed; `CargoPodScene` is T11's
  cargo scene, `pods cargo` or `bots cargo`), on the frame, launching from the cargo bay's back wall and landing there; it reads the
  crew's `BotAlert` log and clock, so fighting stops both alike (`pods hide` holds the pods in). A pod holds an end face (or a side, above) at its centre,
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

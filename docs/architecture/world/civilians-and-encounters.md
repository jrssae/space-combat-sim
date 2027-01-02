# Architecture: civilians, encounters and asteroids

Part of [World and long-term architecture](../world.md): civilian ships in the game (§18.11, §18.14), free-flight encounters
(§18.12), generated asteroids and belts (§18.13) and rock rams (§18.16).

### §18.11 Civilian ships in the game as built (T16, D58, D59, Q24, Q25, Q30, Q31)

```
data/factions.json               + narn, centauri, brakiri (hostile to raiders, neutral to everyone else; Q24)
assets/ships/<civilian>.tres     a ShipSpec per hull: mass and inertia from its hardpoints, heavy and slow, no cannon
src/game/ship_catalog.gd         the nine types, each its people's faction; civilian_types, is_civilian (the role), read from data/ships/catalogue.json (M10-T61)
src/ship/cargo_pods.gd           CargoPods: the Bokmai's 0-3 pods (mass and inertia it is flown by, Jolt shapes, hit volumes, far dot, debris)
src/ship/cargo_hull.gd           CargoHull: which boxes are on a Saturn; its weight, shapes, hit volumes, wireframe and wreck follow box by box
src/ship/cargo_weights.gd        CargoWeights: one box's weight per hull (data/ships/cargo_weights.json), and a Saturn's mass by the boxes on it
native/src/rows.rs               the role column (ROLE_COMBAT, ROLE_CIVILIAN), fed from SimCore.set_civilian, kept in the tier
native/src/civilian.rs           the civilian flight: kin, shelter, group, alarm; engine-free, tests in civilian/tests.rs
native/src/brain_behaviours.rs   the retreat runs the civilian flight for a civilian row; Field marks the fleeing civilians
data/scenarios/ship_showcase.json   the ship line-up beside Babylon 5 (M10-T64): every finalized hull parked and held still, a row per faction (alphabetical, civilians then military, T92), placed by scripts/showcase_layout.py; the rows climb away from the sun so no ship shades another; the stations and armed platforms hang in one line above Babylon 5, behind the beacon `STATIONS`; and all its factions are at peace (a parked fighter turns to a hostile hull)
tests/fixtures/civilian_row.json     the old civilian showcase (civilians parked, they flee a raider) kept for test_civilian_ships.gd
tests/integration/test_civilian_flight.gd, test_civilian_ships.gd, test_turret_balance.gd (GUT_SLOW)
```

- **Role, not faction (Q24).** A civilian hull flies for its people (`earth_alliance` for the Saturns and the Skylark,
  `narn`, `centauri`, `brakiri`); `civilian` is a role. `ShipPool.prepare` builds a catalog civilian with
  `ShipAssembly`'s `civilian` option, which calls `SimCore.set_civilian` (T21's turret set). The core reads the role with a
  body's other attributes (on activation and on touch; `set_civilian` touches the body), into `Rows.roles`; a tier row
  takes it at `tier_add`. Rows built without the column (tests) are combat rows (`Rows.role`). No per-tick gather.
- **The flight (`civilian.rs`, in the AI job).** The retreat keeps M3's rule for every other ship and for a civilian with
  nobody to run to (bit for bit). A civilian that sees a hostile in range runs to the nearest ship of its own faction among
  its contacts, of any kind: to a warship's far side from the nearest threat (a standoff of three radii of the larger hull,
  at least 150 m, slowing over 10 s and matching the warship there; behind a capital three of its own radii beyond the circle the
  capital's ends turn in), or to a freighter (swinging off the threat's side; once
  together, on away); with its people's other fleeing civilians it closes up (a pull toward their centre beyond a group's
  gap, half the run's speed at most). Panic (Q25): before its pass the job marks, from every brain's last think, which
  civilian rows are fleeing (retreat or evade) and which are alarmed (fleeing a threat they see, or dodging fire); a
  civilian with an alarmed kin within 5 km scores retreat at the threat level and runs with it for 20 s after the last
  alarm it heard. The alarm is one hop (only a civilian that sees a threat raises it), so two panicked ships never keep
  each other running. Every query walks the ship's own contacts; the marks are one pass over the brains a tick, sequential
  inside the job, so one thread and six, `threaded` and `delayed`, give the same bits (`test_civilian_flight`).
- **Fleeing that reads (M7-T55, m5-054: "I didn't see the civilians flee at all").** Four things held a civilian where it
  was. (1) The retreat faced the velocity it wanted and burned only within the main engine's 12 degree cone, so a freighter
  already moving (on its lane, at 100 m/s) turned its nose to the new heading and never lit its main engine: its thrusters
  alone changed its velocity by a few m/s in half a minute. A civilian now turns its nose onto the change of velocity and
  uses every thruster while it turns (`RetreatState::burn`). (2) It ran only while a hostile was within 3 km, so a raider
  swinging out for its next pass sent it back onto its route; it now keeps running `PANIC_HOLD_S` after a hostile was last
  within 3 km or a hostile bolt or beam last hit it, while a hostile is in sight. Within a station's raised alert (M10-T160, Q178:
  `StationAlert`, 40 km) a civilian that fled keeps running or sheltering until the station's all clear instead: the alert's
  stations and radii reach the brains through `set_station_alerts`, the job puts them on their rows (`Field.alert_zones`),
  and with no threat or alarm in sight the held civilian runs as from the last threat it saw (`RetreatState.last_threat_u`)
  or, with nobody to run to, stops where it is. (3) A hit forced a fighter's jink (the evade, its
  weight 1 in the `civilian` profile), which held a 0.3 g hull in place while it was shot; the profile's evade is now 0, so a
  hit makes it run, and its idle brakes (`idle_hold`) so a route-less civilian stops after a flight instead of drifting.
  (4) Babylon 5 was no shelter (its rows are big hulls, not ships). A station of the civilian's own people, or a neutral
  port, within `STATION_SIGHT_M` (20 km) of its skin is now a shelter beside its warships and freighters, nearest by skin
  (Babylon 5 is a neutral port, the maintainer's decision of 2026-11-16: it shelters every civilian, Earth Alliance, Narn,
  Centauri or Brakiri, its own people's armed warships and stations staying shelters too, a capital within the same 20 km of its skin.
  Only a station's hull and its turning sections count as a station (`civilian::of_station`): a liner, or a capital with no gun left,
  is company as a freighter is, beside which it flees on, and a wreck or a disabled hull is nothing to it; `Station` marks both its surfaces with
  `ScsSimCore.set_surface_owner`, which sets `Surface.port` and `Surface.named_by`, the drum going by the station's name in
  the `ai` readout's `goal`): the civilian
  runs (round the hull, `detour`) to a point `STATION_STANDOFF_M` (1.5 km) off the skin on the far side from the threat,
  matching the station, slowing no faster than its retro can stop it (every shelter now); on an alarm it runs there from
  the alarmed ship. A station comes before a fellow civilian, and no shelter or kin that lies beyond the threat (farther
  than it, the straight way there closing on it to within `PASS_CLEAR_M`, 800 m) is run to, so a freighter never runs past
  its attacker. Within `STATION_COVER_M` (1 km) of that skin it is under the guns and keeps its course against raiders
  (a docking lane is no place to turn), a friend's close fire still frightening it. Turrets are unchanged: they fire in
  self-defense while it runs. The showcase's hulls fly the `civilian` pilot (they had none), and an encounter raid drawn for
  a civilian also finds the station run's traffic between the gate and the station. A lone Saturn now runs tail-on from
  raiders it cannot outrun, so its turrets see less of them (the hull hides a chase from astern, Q33): two raiders won
  0, 0, 1, 1, 1 of 10 (Saturn 3, 4 transport, 4 tanker, 8 transport, 8 tanker; 2, 1, 3, 1, 1 before), three none; the
  Saturn 4 transport's hull 450 → 540 brings it back to 1 of 10 (three: none); the Saturn 3 stays at 0 (1000 hull still 0:
  with two turrets and the chase astern, hull alone does not do it). The maintainer accepted that band (2026-11-16): a
  lone fleeing Saturn rarely beats two raiders (0 to 2 of 10) and never three; it survives by reaching shelter. Tests:
  `brain_behaviours/tests/civilians.rs`, `civilian/tests.rs`, `test_civilian_flight`, `test_civilian_flee_station`,
  `test_civilian_ships`, `test_turret_balance`.
- **Fire from a ship that is not an enemy (M7-T29).** A bolt cannot land on a friendly or neutral hull (D31), so a civilian
  hears no hit from the player. Its think therefore also takes any side's bolt but its own that passes within its radius
  plus `CLOSE_FIRE_M` (15 m) in the incoming-fire horizon (`contact::close_fire_from`): the shooter, when among the contacts,
  not hostile and not a big hull (the station's grid fire is aimed past its traffic; M7-T40), is kept `PANIC_HOLD_S` as a threat (`RetreatState.scare`) and fled from by the rules above, never run to
  (`civilian::View.shun`); the civilian counts as alarmed. If the shooter had the civilian selected, the job reports the
  pair (`PickJob.provoked`) and the main thread notes it at the join (`Memory.note_provoked`): that civilian's own turrets
  may then pick the shooter though it is a friend, and `HitResolver` lets that civilian's bolts land on that shooter alone
  (`ScsSimCore.provoked_pair`, asked only while `provoked_count` is above 0). Stray fire is fled from with the turrets
  silent. Civilian rows only, so every other row's maths and every recording is unchanged.
- **A big hull for what it is.** Against a civilian target the attack brain and the slashing pass measure their ranges to
  its skin (centre distance less its radius) and widen the miss gate by half the radius; the attack's pick ranks a civilian
  by its skin distance. Avoidance gives a civilian contact the rocks' horizon (time for a sideways burn to clear its reach).
  A turret defends a civilian (by role or by its memory's flag) within 2 km of skin. The tier demotes and promotes a
  civilian by its surface distance. Every other row's maths is unchanged, so the brains' parity tests hold.
- **Specs (Q30).** Turning is torque only (no pod torque about pitch or roll, `test_civilian_ships`); zero damping. The
  Saturn 4 and 8 variants share the Saturn 4 transport's engine and thrusters, their mass and inertia their own, so they
  accelerate 0.304, 0.204, 0.168 and 0.106 g; the Saturn 3 keeps its own engine (0.31 g). `rate_max` is three seconds of
  each hull's angular acceleration (the same rule sized the smaller hulls' torque from a rate of about 950 / length deg/s).
  No hull has a cannon; each has its turrets (T21). `damage_layout` is none, so a civilian bursts into its chunks.
- **The Bokmai's pods (D59).** `CargoPods` builds every mount's pod mesh and Jolt shapes once with the ship (pooled with it)
  and `set_count` mounts the first n: the ship's mass and inertia (point masses about the hull's centre of mass), the shapes
  enabled, the `Damageable`'s hit volumes rebuilt (`set_volumes`, the hull kept), the core touched for the new radius. A
  pool hand-out mounts all three; a spawn's `cargo_pods` (0-3) sets it. The far dot hides them with the hull; the pod mesh
  switches LOD with it. A destroyed Bokmai sheds its mounted pods as one-shot debris chunks beside its hull's chunk set.
  The flight model's assist reads the spec's mass, so a laden Bokmai answers a little slower than the assist expects.
- **Turrets and balance (Q31, Q32, Q33).** Every Saturn's command disc carries two flank turrets (`flank_l`, `flank_r` on
  posts at the rim's widest point, up ±x outboard, 200 degrees) instead of Q19's hub turret; the cargo sections keep their
  dorsal one, so a Saturn 3 has 2 and the others 3. The own hull blocks their fire (§18.10): a Saturn 4 transport's blind
  spot lies near its axis astern and a little below (its wide flanks see past the narrow cargo hull elsewhere). Each
  Saturn alone beat two raiders in 1 to 3 of 10 seeds and three raiders in none until M7-T55; since then it flees tail-on
  and rarely beats two (0 to 2 of 10, the band the maintainer accepted) and never three (`test_turret_balance`, behind
  `GUT_BALANCE`): the light turret 6 damage every 2.4 s with 0.4 degree spread (0.9 since M10-T90; the counts here are from before), hulls per variant (Saturn 3 640, Saturn 4
  transport 540, Saturn 4 tanker 440, Saturn 8 transport 715, Saturn 8 tanker 380); the counts are in M5's T16 Done block,
  and M7-T16's (the raider rebuilt to its model) retune in M7's. **M7-T16 retune** (Q31's order: the turret first, then the
  hulls; never the raiders' specs or AI): with the raider's new hull the same fights came out within noise of before (turret
  hits 32 % of shots against 31 %, the same loss times and raider hull left), but three variants fell to 0 wins against two
  raiders and the Saturn 8 transport won one of ten against three. The spread at 0.4 degrees (0.5 before) brings the Saturn 3
  to 2 wins and the Saturn 4 tanker to 3; the Saturn 8 tanker needs 380 (330: 0 wins); the Saturn 8 transport sits in a
  narrow window, 715 (1150 before): its one win against two raiders (seed 8) ends with about 700 points taken, and its
  three-raider seed 3 kills them all after about 725 taken, so 700 and below wins none against two and 725 and above wins one
  against three. The turrets finish a 15 % raider in every seed of `test_turret_defense`.

- **Stopped ships (Q464, Q465).** Raiders shoot a ship's engines out and leave it (`docs/architecture/capital-ships/brain.md` "Raiders' runs").
  - **A small craft's parts (`CraftParts`).** A Saturn, a shuttle or an Imperial freighter is one hull, so every civilian the player does not fly gets a drive (`section_damage.craft.engine_share`, 0.25 of its
    hull points) and points for each turret (`gun_share`, 0.05). They work as a big ship's do: a bolt within `reach_m` (15 m, less on a small shuttle: `CraftParts.INBOARD_SHARE`) of a nozzle or a turret takes it from the part, and the hull takes the part's
    share of it. A dead drive leaves the craft adrift (`ShipBody.adrift`, `FlightModel.Drive.DEAD`: no force and no torque), a dead turret is quiet; a dead part shields the hull still. Beams and missiles do not look for parts.
  - **It drifts (Q724).** With its engines out a civilian does nothing by itself, small craft and liner alike: it goes on as it went and turns on as it turned, and gets out of nobody's way,
    a rock's or the station's neither. Its pilot's command is empty (`think.rs`, `Tick::is_adrift`) and its drive gives nothing, near and far. A big ship the player flies keeps its thrusters
    (`CapitalPropulsion.THRUSTERS_ALONE`), and so does a warship.
  - **What the player sees.** Its bracket and the target menu say DISABLED, ADRIFT once it is lost, then REPAIRED and IN TOW (`StoppedShips.word_of`), and it says so once on the comms (`StoppedShips`, lines in `data/encounters/stopped_ships.json`, from within `heard_m`):
    engines out, or a wreck, whichever it is, and once more when its engines run again.
  - **What it counts as.** `StoppedShips` is the one place for the rule: a civilian that has not been able to move for `lost_after_s` (60 s) with a raider within `near_m` (5 km) is lost, to
    `MissionFacts.civilians_lost` and to a mission's `destroyed` trigger, as a destroyed one is, and stays stopped for good. With none near for `freed_after_s` (30 s) before that its crew brings the
    drive back to `engines_back` (half) and it flies on. A lost ship has lost its crew (`CraftParts.crew_lost`, `CapitalShip.crew_lost`): mended, it still lies there, and only a tender's tow moves it
    ([§15.18](../combat/tender-welder.md)). In free flight a lost small craft goes back to its pool once the player is `far_m` (20 km) from it, or `aside_m` (9 km) while more than
    `kept_most` (2) lie about; a lost liner is freed as a wreck is. A mended one stays until the player is 60 km off (`MENDED_FAR_M`). Console: `status stopped`.

### §18.12 Free-flight encounters as built (T17, D58, Q3, Q9, Q12)

```
src/encounters/encounter_plan.gd       RefCounted, pure: the schedule and each event's draws, hashed from (seed, index, salt)
src/encounters/encounter_event.gd      RefCounted, pure: one event's kind, ships, offsets, velocities, routes, pods
src/encounters/encounter_director.gd   node under Main (pausable): pools, starts, the cap, releases; `encounter_placer.gd` places a ship, `encounter_pools.gd` reads the pools file
src/encounters/encounter_ships.gd      the director's own ships in play, and the release check that gives them back
src/encounters/encounter_console.gd    command and provider `encounters`
src/encounters/free_flight_events.gd   the one owner of the event in progress (`free_flight_event.gd`); `encounter_watch.gd` says when a raid is over
src/encounters/free_flight_objectives.gd  its objectives (`event_objective.gd`, `capital_event_objective.gd`); `civilian_watch.gd` says when a civilian is lost or safe
src/encounters/free_flight_calls.gd    Control's radio calls: the welcome, every raid and its end, the player's loss (words in `data/encounters/free_flight_calls.json`); `free_flight_tally.gd` counts for the pause menu
src/encounters/capital_encounters.gd   warships in free flight, on a clock of their own (docs/missions/fleets.md "Capital encounters"); `capital_event_data.gd`, `capital_event_places.gd`, `capital_event_spot.gd`, `capital_leavers.gd`
data/encounters/free_flight.json       the pools built when encounters turn on, and the kinds' weights
tests/unit/test_encounter_plan.gd, tests/integration/test_encounters.gd, tests/fixtures/encounters/small.json
```

- **One event at a time** (Q605). A raid, a capital encounter with a fight or a part for the player, or a raid on the station starts only while `FreeFlightEvents` has none in
  progress; one that comes due meanwhile is dropped. The wait for the next begins when the event is over: its raiders are beaten, gone,
  or adrift; the ship it was about is safe or lost; or its time is up (raid 7 minutes, raid on the station 10, a capital
  encounter its `stay_s` and 3 minutes for a fleet that never comes). Then one is drawn, a capital encounter that is due first. Civilian traffic, a
  patrol, and warships that only pass or stand by are no events: they come during one, and leave no pause (Q678). The console may force one during another, and says so.
- **Events as objectives** (Q604, `FreeFlightObjectives`). A civilian's call for help ("PROTECT <ship>"), a raid on Babylon 5 ("DEFEND BABYLON 5",
  with a call from Control), and each capital encounter whose data has an `objective` show as a mission's objectives do: the target menu, the
  HUD's list, and the pause menu read one `ObjectiveSource` (`GameServices.objectives`), which the mission or free flight fills. One
  comes with its radio call, the nearest first, at most three; when it ends the HUD's status line says `OBJECTIVE COMPLETE` or `FAILED`
  for 6 s. None is for a side hostile to the player or to a friend of his. A call for help with no event in progress is an event of its own,
  over when the ship is lost, safe, or unhurt for 30 s, at most 4 minutes, and then without a word. A ship or station that came through counts as
  done only when the player took part (`EventObjective.joined`: within 6 km (`CapitalEventData.NEAR_M`) of the ship or a raider, or he hit an enemy); the ship then thanks him. A capital encounter's enemies count as raiders do.
- **Every raid is called** (`FreeFlightCalls`). Control says that raiders come for the player and how far off, or which civilian they are after
  ("PROTECT <ship>" is then the objective; a raid on the player alone is a call only), and how it ended. A raid that has destroyed
  the player's ship goes on, for its raiders wait for the next one; it is over once they are gone, and lost. Babylon 5 counts as under attack only while a raid
  on it is open (`FreeFlightEvents.station_attacked`), and nobody asks the player to join in against those who are after him (`FreeFlightEvent.hunts`). Control also welcomes him once he has the controls and tells him how to call a wing (no waypoint is set for him, Q723), and says
  that a replacement launches when his ship is lost; the HUD's status line names what destroyed it.
- **A raid's size follows the player's hull** (Q679, Q686, `RaidWaves`): the pools file's `raid_size` gives least and most by hull, a capital's own
  row (`ea_omega` and `ea_warlock`, 16 to 20) before the `capital` row (8 to 12), for every raid, one on the station too when its own number is
  smaller; other hulls meet what the plan drew. The row of a hull raiders fear holds for a raid on the station alone. The cap and the free raiders of the pool limit it. A strike carrier racks 18, the rest fly out of
  her point beside her; out of the gate more than 12 come in rows above each other (`EncounterPlacer.gate_place`), all inside its mouth. A player
  who changes during a raid to a hull with a larger size meets the rest of that number once: the raid's carrier launches them if she has free
  racks for the least, or else they come out of the jumpgate when it is within `GATE_REACH_M`, or of a jump point. They belong to the same event,
  which has its full time again (`EncounterWatch`, signal `grew`). Changing back does nothing.
- **Raiders run from a ship that outclasses them** (Q691, `RaidFear`, free flight only). The pools file's `raiders_fear` names the hulls and how near
  raiders let one come: `ea_omega` 10 km, `ea_warlock` 11 km, which is the reach of their longest gun from the bow (torpedoes are for capitals) and
  at least 2 km to turn in (`test_raiders_run`). A raid never goes at a player who flies one: drawn with neither the station nor a civilian in
  reach it gives its turn to another kind, or to the next draw. A raid on somebody else runs, all of it and for good, once such a ship on the
  other side, flown by the player or the game, is that near to any of its raiders or their carrier, or once the player changes to one, but
  not in the first 8 s, when Control calls the raid (`EncounterWatch.NOTICE_S`); then no more come. The event is over at once as `won`, with its own line from Control (`over.ran`, `over.ran_other`), and the player whose ship it was has
  taken part in it (`FreeFlightEvent.ran_from_him`). The raiders hold their fire. Those whose way to their carrier is clear of the ship they fear
  fly home to her, as many as she has racks for, and she launches nobody and leaves by the gate or her own point (`CarrierRun.rout`); the others go back through the jumpgate when it is within 25 km
  and their way to it clear, or else straight away until they are released.
  One with a fighter behind him dodges on his way, for his way out stands in for a wing's lead (`AiContext.leash_m`). No mission, escort, fleet, or balance fight has a `RaidFear`.
- **Defenders find the raid** (`RaidDefense`). The wing scrambled for Babylon 5 has the raider nearest the station as its guard post, moved once a
  second while the raid is on: from its bays it does not see raiders at the station's other end. Raiders that run are chased only within
  `defenders_chase_m` (20 km, the pools file) of the station, the gate, and the traffic's run between them (a straight line from one to the other). Farther out
  a wing's fighter goes to a place of its own off the station and is free again there, and a patrol goes back to its route, free again 2 km inside the
  limit or once no raider runs. One that is hit out there fights back first. The player's wing, one under other orders, and one that is docking are left alone (`test_raid_defense`).
- **Calls from the comms menu.** In free flight Babylon 5's commands are an entry of the wing's or the big ship's ring without
  selecting the station (`StationCommands.on_call`); a Starfury or Thunderbolt pilot in a wing's livery is offered that wing to launch (`launch_entry`), nobody else any.
- **The player's own wing, in parts** (Q678). LAUNCH <WING> opens a ring of 1, 2, 3, 5, 7, and ALL (`StationCommands.number_entry`), numbers above
  what is left dimmed (an entry's `off`); so does the wing's place in Babylon 5's LAUNCH WING ring. They launch, form up on the player, and more may
  follow while any are left (`LaunchWings.left`; one lost has a successor aboard). `LaunchRackWing` hangs a picture on the arm for each one
  aboard and puts each that launches on the carriage of its number (`places`). A raid on the station scrambles another wing.
- **Plan.** Event `i` is due `interval * (1 + 0.5 * (2u - 1))` of encounter time (sim seconds with encounters on) after event
  `i - 1` started, or was over when it was an event that others wait for (event 0: after encounters turn on), so gaps run from half to one and a half intervals (60-180 s at the default
  120) whatever held an event back (M7-T56: an absolute slot let one held event bunch the next ones up behind it). The first is a raid, 60 s after the pilot has the controls (`wait_of`, `scheduled`), and what only passes takes no raid's turn: the next
  event is due at most 20 s after it. Its kind (weights raid 0.6, patrol 0.3, traffic 0.1 from the pools file), sizes, directions (within 30 degrees of the horizontal plane), ranges and hulls are each `hash([seed, i,
  salt])`: an event never depends on what was drawn before it. Raids: 2-6 raiders (5-8 at the station) around one jump point 6-12 km from their target,
  flying at it at 120 m/s plus the target's velocity; half of them go for an encounter civilian within 20 km of the player when
  there is one (picked by the event's draw), else for the player. Patrols (2, 4 or 6 Starfuries, 220 m/s, passing 0.5-5 km out)
  and traffic (1-3 hulls of any of the nine, 120 m/s, passing 2-10 km out, a Bokmai with 0-3 pods) start 26-30 km out at
  cruise on straight, parallel routes that end as far out on the other side.
- **Director.** A Main whose scenario has `data/encounters/<scenario_id>.json` (free flight) gets one, off. `Main.encounters` (set
  by `Game.finish_loading` from the request) turns it on at load, behind the loading screen; anything else stays off until
  `encounters on`, which builds the pools then (a hitch, a debug path; D58 had it refuse). Pools are grown with
  `Main.ensure_pool`. Whoever has the pool build a ship (this, a hangar, a carrier's complement, a ship that grows its fighters), it
  tells so (`ShipPool.built`), and `GameServices.look_after_pool` has it heard, broken up and watched, once. One taken out of the pool
  flies for its type's own people until its new owner says otherwise, whoever it flew for last. Ships come from the existing paths: `ShipPool.acquire`, `BrainFactory` (`raider` with the target as
  objective; `ally_starfury` engaging; `civilian`), a `Route` (`pace` none, no loop; a patrol's yields to attacks) through
  `BehaviourFollowPath`, raiders through the director's own `JumpPointPool` (4 points, built with the director; M6-T19 replaced `JumpArrivalPool`). Encounter
  civilians broadcast 15 km (a transponder) so others hear them (a raid finds the ship it was sent at anyway); the range is cleared when they leave.
- **Cap.** `encounter_max_ships` (60, 4 to 80, live; Q692) counts the director's ships in play near the player and those waiting for the gate.
  A ship in the low-attention tier (a cheap native row), a raider docked aboard its carrier, or one flown off beyond 20 km
  (`FLOWN_OFF_M`, going home before its release at 40 km) holds no slot, and civilians that joined the station's run do not count (they are bounded by their
  pools, 27 in free flight; maintainer, 2026-11-21: the schedule stalled behind them). A due event that would pass the cap starts
  with the ships that still fit when that is at least `EncounterPlan.MIN_PARTIAL` (3); otherwise, or when its pool is spent
  (raids and patrols need their own type free), it gives way to the same index drawn as another kind, traffic last
  (`EncounterPlan.substitutes`), and waits only when none fits; one bigger than the whole cap is
  trimmed to it once nothing else is in play. At 60 it cuts no raid of free flight short: its
  pools hold 32 raiders and 24 Starfuries, the station's own among them, and a raid is 20 at most (`test_raid_waves`). A larger number needs larger pools.
  Worst case in free flight: 56 flying encounter ships, 27 run civilians, 3 carriers, 48 wing fighters, and the player's wing, about
  140 ships (the M4 benchmark holds 300). A settings file from before the change holds the old default, 24, as every value: it loads as 60
  (`SettingsSchema.OLD_DEFAULTS`). A traffic hull whose pool is spent gives way to the next civilian hull with a free ship.
- **The station's run (M7-T56, m5-056).** A pools file with `station_run` (free flight) sends traffic events along the run
  between the jumpgate and Babylon 5 (`StationTraffic.lane_event`: an arriving convoy, 800 m apart, joining the run 22-40 km
  from the station and moved toward the gate until it is past the player's radar; a Saturn to the cargo bay when it is free,
  every other hull in one that fits the docking tunnel), keeps `StationTraffic`'s own run going while encounters are on, and
  builds its pools on top of what the station keeps for its raids and wings (`StationTraffic.reserved_count`; the shipped file:
  20 raiders and 12 Starfuries beside the station's 12 of each, five of each tunnel hull, two of every other civilian hull, 87
  ships). `station_raid_share` (0.3 shipped) draws that share of raids for the station (`EncounterEvent.at_station`), honoured
  while the player is within 25 km of it: the raiders come out 11-17 km from its centre with it as their objective and its
  wings are scrambled (`scramble_for_raid`).
- **Releases.** Once a second, over its own ships only (`check_work` = their number, whatever else is in play): a ship 40 km
  from the player (its tier row's position when tiered) or at its route's end goes back to its pool, then the engine voices are
  re-ranked once. A destroyed ship leaves the count at once (`ship_destroyed`). Encounter ships are pooled, never freed, so
  `AudioDirector.unwatch_ship` is not needed; a parked ship drops out of the core's rows by itself (T28).
- **Console.** `encounters [status|on|off|next|force|clear] [raid|patrol|traffic]`: `force` draws from indices from 1 000 000 up,
  so the schedule is untouched; `next` takes the next scheduled event now (another kind standing in, or waiting when none
  fits) and times the one after from it.
- **Settings.** `encounters_civilian`, `encounters_allied`, `encounters_enemy` (bools, true; M8-T28: neutral ships and the station's
  run, allied patrols, raids; the Free flight page and free flight's pause menu keep the player's toggles there, any combination works, all off is an empty sky;
  an old saved `encounters` loads into all three via `SettingsSchema.SPLIT`), `encounter_interval_s` (120, read when encounters first turn on), `encounter_max_ships` (60). The front end gives each
  free flight it starts a fresh seed (`FrontEnd.session_seed`); Restart keeps it.

### §18.13 Generated asteroids and belts as built (T29, D63, Q38)

- **The rocks.** `tools/procgen/assets/asteroids.py` writes 16 shapes from twelve kinds (`KINDS`): potato, fragment, peanut,
  shard, boulder, slab, cratered, rubble, half, banana, spindle and pitted; every kind once, then four again with other draws.
  A shape is an icosphere whose radius along each direction comes from its kind (an ellipsoid, or fused lobes through a soft
  maximum for the peanut and the rubble pile), roughened by five octaves of value noise, pressed with craters, clipped by
  fracture planes (fragments, shards, boulders, slabs, the half rock), then bent or tapered along its long axis. It is
  authored at about 4 m (`AUTHOR_RADIUS_M`, so the fine mesh's detail lies inside the normal map's 0.12 m transfer reach) and
  written as M4's textured mesh: a 5 120-triangle render mesh whose normal map carries an 81 920-triangle fine mesh, painted
  through a `rock` style with no plating, rivets, streaks or bare metal: a grey, brown or cold-grey family per shape, soft
  grime, darker regolith in crater floors, fresher rock on fracture faces. Godot's importer builds the mesh levels.
  `shapes.json` (and the manifest) lists each shape's kind, mesh section, bounding radius and collision spheres: one for a
  round rock, two or three spaced along a long one (its principal axis), each the mean distance of its stretch of surface.
- **The layout.** `BeltLayout.place(belt, shape_count)` (pure) scatters a belt's rocks through its box: sizes drawn as
  `min * (max / min) ^ (u ^ 3)` so small rocks outnumber large ones, placed largest first by rejection against a hash grid so
  no two are closer than `min_gap_m` plus their radii and every rock lies inside the box; seeded (`RandomNumberGenerator`),
  so a scenario's belt is the same every run. A count that cannot fit places what fits and reports the `shortfall`, which `Main` warns about.
- **In the game.** A scenario's `asteroid_belts[]` (`{centre, size, count, radius_m: [min, max], seed, min_gap_m}`, the
  radius a rock's bounding radius) comes out of `ScenarioLoader` as `belts`; `MainWorldSetup._spawn_belts` spawns an `AsteroidBelt` per
  belt from `UniversePos` and connects the world's `rebased`. The belt draws one `MultiMeshInstance3D` per shape (2 km cells
  were tried and measured: more draw calls, no fewer triangles), and makes each collision sphere a static body by RID registered in `StaticRows` (kind `STATIC`, neutral), as M4's
  `AsteroidField` does, so the scan, the hit sweep, rams and avoidance see the rocks with no node per rock and nothing walked
  per tick; it releases bodies and rows when it leaves the tree. Provider `belts` (count, rocks, spheres, draw_groups).
  Since M7-T48 the bench's rock slab is built by the same code (`build_rocks`, a shape and turn per rock from its own hash,
  `seeded_look`); M4's `AsteroidField` is gone.

### §18.14 Civilian colours and hull sheen as built (T39)

- **Colours.** The civilian schemes were read off lit screen captures, so `capture_albedo` (`tools/procgen/core/color.py`)
  turns a scheme colour into paint: a measured grey ramp (key star 1.5 at 45 degrees, ambient 0.3, filmic) inverted so a lit
  face shows the capture's colour, then halved (`PAINT_DARKEN`, the maintainer's pick), hue kept. Emission is not touched. The
  Brakiri pods are painted #C8CCB4 directly. Re-measure with a probe if the key light, the ambient default or the tonemap change.
- **Ambient.** `settings.ambient_level` defaults to 0.1 (was 0.3): darker shadow sides, as in the show.
- **Sheen.** `settings.hull_sheen` (0.25, live): `MeshAssets` gives every hull's paint a clear coat (roughness 0.35;
  the hull shaders' `sheen`), and `SpaceEnvironment` turns on the sky's reflection
  (radiance 128) while it is above 0. Glass and rocks take none; 0 is the old flat paint.
- **Calm edge-on.** Against a low sun the clear coat and smooth paint seen edge-on flared white with bloom. Every hull shader
  includes `hull_edge_on.gdshaderinc`: as a face turns edge-on its coat fades and its skin roughens. A hull that names no material
  of its own wears `HullPaintMaterial` (`hull_paint.gdshader`), the standard material's look plus this; props, halls, glass, and rocks
  keep the standard one.
- **Plating.** The civilians paint no generic staggered grid (seams, tint patchwork, hatches, rivets); T40 draws their
  surfaces per part (§18.30). The fighters keep the grid.

### §18.16 Rock rams by the speed into the rock (T41)

A rock is a sphere nothing moves, so the swept ram rule charged a ship its whole speed. `RamMath.head_on` (`RamResolver.head_on` forwards) now keeps only the
part of the ship's velocity along the rock's outward normal at the contact point (`RamMath.closing_speed`): head-on hits are as
before, a glancing scrape costs its slow closing speed, and Jolt still deflects the ship. Ship-to-ship rams keep the momentum split
of their full relative speed.

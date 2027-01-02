# Architecture: A carrier's wings

Part of [Factions and capital ships](../capital-ships.md). The hangar that launches and recovers them is §22.11
([Carriers launch and recover](carrier-launch.md)); the player's own capital is §22.18
([A capital the player flies](flown-capital.md)).

## 22.19 A carrier's fighters fly as wings that take orders

```
src/capital/carrier_wings.gd   CarrierWings (`CapitalHangar.wings`): every wing, the orders, what the pilots are told
src/capital/carrier_wing.gd    CarrierWing: one wing's callsign, order, strength and the fighters it has out, over a `Wing`
src/capital/carrier_places.gd  CarrierPlaces, pure: the wings' places round the hull
src/capital/carrier_leave.gd   CarrierLeave: leaving a fight with them (§22.20)
src/capital/sinking_clock.gd   SinkingClock: how long a ship has at its present rate of loss
native/src/brain_behaviours/   the pilots' side: `Context.carrier_wing` in think.rs, steer.rs, tick.rs, formation.rs; the limit in reach.rs,
                               keeping clear of a hull that swings round in sweep.rs
```

- **What a wing is.** The fighters a carrier launches as one group (12 of a Nova, 8 of an Omega, 6 of a Hyperion) under the
  callsign they always had. The first out leads, the rest take the slots of a finger-four (`Formation`). A loss closes the wing
  up and the lowest slot takes a lost lead. A fighter under 20 % of its hull leaves the formation and goes home by itself.
  Craft the console launches by type belong to no wing and stay lone pilots.
- **Orders** (`CarrierWings.give(index or -1, order, target)`, which returns `{ok, line}`). A new one replaces the last at once.

  | Order | Pilots fly | Ends |
  |---|---|---|
  | ATTACK | at the target, up to 10 km from the hull, and at nothing else | never: it follows its target, waits beside the ship while that is farther off, and defends the ship while there is none |
  | FORM_UP | in their places beside the ship; they attack nothing | with the next order |
  | AT_WILL | at whatever each sees within 4 km of the hull, in their places beside the ship otherwise | with the next order |
  | DEFEND | at hostiles within 2 km of the hull, back at 3 km from it; in their places otherwise | with the next order |
  | RECALL | home to a bay | aboard |

  ATTACK, AT_WILL and DEFEND also launch the wing's fighters that are aboard; FORM_UP and RECALL are refused with none out. A
  recall calls off its wing's launches still waiting. A new order turns a wing on its way home back, but for a craft that
  traffic control has cleared in: that one docks, and goes out again if the order launches.
- **LAUNCH** (the comms menu, `launch`) is offered while any wing has fighters aboard that are ready (`state(index).ready`: not queued, not resting), also while
  others of the same wing are out or in line to dock. It calls off that wing's recall, so the whole wing defends the ship. A console recall also reaches craft of no wing, the
  Asimov's shuttles.
- **Who decides.** An AI carrier's hangar launches and recalls as §22.11 says and an ally's orders work through it; its wings
  fight at will until told otherwise. A carrier that flies `by_order` (`fly_by_order(source)`, the player's) launches and recalls
  nothing by itself; its wings defend it until told otherwise, and ATTACK follows `source`, the player's selected hostile. A hurt
  fighter that came home rests aboard until its whole wing is back. A lost wing takes no more orders. A respawn fills the hangar
  again; a change of ship takes the fighters out of play with it.
- **Places** (`CarrierPlaces.deal`). Four sides round the hull, by the number of wings out beside it:

  | Wings out | Starboard | Port | Above | Below |
  |---|---|---|---|---|
  | 1 | up to four | up to four | half of what is left | the other half |
  | 2 | first | second | | |
  | 3 | first | second | half the third | the other half |
  | 4 | first | second | third | fourth |

  A fifth wing and more double up on starboard and port in turn.
  - **How far off.** Beside the hull 350 m clear of its widest point and 150 m above its level (below it where a bay's way out is
    above); above and below 450 m clear and half a half-length ahead of its middle. Nobody stands farther off than just outside the
    circle the hull makes. That is the room a Starfury's 15 m/s2 needs: level and 150 m off, a hull at full rate is there in 2 s.
    A hull so small that its turn reaches no place (a White Star, the raiders' strike carrier) may have them farther aft instead.
  - **Kept clear.** A box round every bay's way out (600 m ahead of the mouth, 200 m to each side, 250 m up) and the line of the
    guns locked ahead at the bow. Guns that turn can still fire past a wing: nowhere beside a hull is out of their arcs.
  - **Dealt again** when a wing launches, docks, is sent at a target or loses a fighter (`CarrierWings`). Launches that wait count as
    out. A fighter keeps the place it has if that is still dealt, else it takes the nearest free one of its wing.
- **Round the hull, never through it.** A pilot goes round the hull to its place (`detour_round`), 200 m farther out than round any
  other hull and at 130 m/s at most, faster only while it is still on its way there from farther off. All those bound for the far side
  go round the same way, so two wings that change sides never meet head-on. To a place astern, as their ship leaves (§22.20), they take
  the shortest way.
- **Clear of the turn** (`sweep.rs`). The places turn with the hull (its own spin, not the bend of its way). Once that takes more than
  half of a fighter's side thrust, the fighter lets its place go: it follows the hull's turn 6 s ahead against the hull's real
  surface, five times a second, and flies the way out of 27 (still, or full thrust along its own axes) that keeps it clear, its nose
  held. If none does, it takes the one that buys the most time. It goes back at a quarter of its side thrust. The hull's turn is never
  slowed for its fighters.
- **After a swing** nobody crosses over who need not (Q387). Once the hull is steady, two wings dealt opposite places (starboard and port, above and
  below) trade them if that is nearer for both together (`CarrierWings._trade_sides`), and each wing's places are given out again by who is nearest. The wings keep the
  traded sides until all of them are away from the ship.
- **Coming home through a turn** (T225). A recall goes on whenever the ship turns, and the turn is not slowed for it either. The rules hold
  for bays and pads alike (`CarrierDock`).
  - **What the hull carries counts as hull** (`carrier_spare.gd`). A hull that swings passes through the fighters standing off beside it, its turrets
    and other turning parts too (bodies of their own); so do the craft in its dock's hands (drawn in, launched, on a lift), which ride round with it at up to 100 m/s. No fighter could get out of
    their way: 0.2 s into its turn an Omega moves its lanes sideways at 60 m/s, 20 m from one another. It begins with a turn that is about to be too
    fast (`HangarMotion.sweeping`: the growing spin half a second on, or a mouth pushed aside harder than a Starfury can follow, 15 m/s²: an Omega's bow reaches a
    fighter at its mouth before the turn counts as a swing) and ends for each craft once it is docked or let go.
  - **In only from before the lane** (`BayHolds.before`). After half a turn everybody is on the other side of the hull from their bay. A fighter is
    cleared in at its place to wait, or near its approach point on that side of the hull; until then it flies round to its place at a distance
    from the hull that is its own, so the two sides pass one outside the other. When a swing ends those still out get these distances anew, from the
    nearest on (`HangarBays._after_swing`): a last one never takes the wide way it was given among many.
  - **A limit:** half a turn takes a bay to the other side, and a fighter needs some 25 s of steady hull to come round it. A carrier that is steady for less between its
    turns without end keeps some outside until it stops.
  - **Pads are dealt again** (`HangarTraffic.nearest_pads`) once the hull has steadied: each flies to the nearest, nobody across the hull. On
    their way they keep 60 m from one another (a raider fighter is 35 m across), 22 m on their own lane, and fly round at distances of their own.
- **Told not to touch, never a ram.** The ram resolver's swept test, which decides above some 60 m/s between two fighters, heeds collision
  exceptions as Jolt does (`RamResolver._pass_each_other`).
- **Distances count from the hull.** The brain measures the 2 km and the 3 km of a defended ship to the carrier's surface
  (`Tick.within_hull`), not to its center.
- **Under a prow.** A fighter that traffic control clears in from below or beside a hull that reaches out past the bay's approach point
  (the Nova's split bow) flies out past that first, then closes on its lane (`prow_m` of its `carrier_launch` entry, `dock_kernels.rs`).
- **Reach.** A wing keeps within 4 km of its carrier's hull, one sent at a target within 10 km (Q209; `wing_reach_m`,
  `ordered_reach_m` and `reach_margin_m` of `carrier_launch` in `data/capitals/capitals.json`; 0 for no limit, and a hull may have
  its own). The native brain keeps it every think (`brain_behaviours/reach.rs`, `AiContext.keep_near`): a fighter past the limit
  attacks nothing, evades toward the ship and flies to its place, until it is the margin (500 m) back inside. A new hostile is
  gone for only when it is that margin inside the limit too, and let go past the limit, so nobody turns to and fro at the edge.
  At speed a fighter needs a few hundred meters past the limit to turn round.
  - With nothing to attack in reach every fighter waits in its place beside the ship.
  - A wing sent at a target farther than 10 km waits there, defending; it goes once the target is within 9.5 km. The order stands
    and `state(index).waiting` says so.
  - A strike carrier's own fighters (`CarrierComplement`) keep the 4 km and wait beside it in wings of six.
  - No limit: a carrier that is lost, a hulk or dark; fighters leaving with their ship (§22.20) or left behind by it; a raid's
    raiders (`CarrierJumps`), which are the raid's and fly at its target, 8 to 9 km off on the civilian escort.
- **Any range.** A pilot of a carrier's wing finds its leader and its ordered target on the rows beyond its 5 km sensors
  (`Tick.far_row`); it flies to such a target as to an objective and fights it by its own sensors once near.
- **Room for each other.** With up to 24 out together, a pilot of a carrier's wing keeps off its friends in every behavior the way
  any wingman does in formation (`avoid_keeping_off`): in a fight too it never closes on one it could not stop short of.
- **In full play.** A carrier with a wing beside it (forming up, defending, ordered home) never parks in the low-attention tier,
  wherever the player is (`CapitalBody.tier_held`): parked, it could neither lead the wing nor take it in. While its wings fight
  at will, as an AI carrier's do unless ordered, it parks as any capital, and an order it gets there waits until it is back in play.
- **Not the player's wing.** The wings are the hangar's, never in `WingDirector.wings`, and their `Wing.of_carrier` mark keeps
  `player_wing()` off them: the roster, FORM ON ME and the gate jump do not reach them. In a carrier the player flies the wing keys
  are theirs ([flown-capital.md](flown-capital.md) §22.18 "Wings").
- **Calls for the menus and a jump.** `give`, `launch(index or -1)`, `state(index)` (callsign, order, target, waiting, left, aboard,
  launching, out, lost, resting) and `formed_up(within_m)` (fighters in their places, of those out).
- **Cost.** The pilots are told only when an order, a target or the wing itself changes, looked at 10 times a second while
  somebody is out. The flying is the native brain's, which these fighters had before.
- **Console.** `hangar order <wing|all> <attack|form|will|defend|recall|launch> [target]`; provider `hangars`, keys `orders`,
  `formed_up` and `farthest_m`.
- **Tests.** Rust `brain_behaviours/tests/carrier_wing.rs`; GUT `test_carrier_wing`, `test_carrier_places` (unit),
  `test_carrier_wings` (three hulls, orders over and over, no ram), `test_carrier_wings_reach` (the limits, the edge, waiting, a lost carrier, a strike carrier), `test_flown_carrier_wings` (the player's own),
  `test_carrier_wings_threads` (1 and 6 threads, threaded and delayed), `test_carrier_turns` (an Omega, a Nova and a Sharlin half round
  at full rate every way, nobody lost), `test_carrier_turns_threads`, `test_flown_carrier_turns` (the player at the stick), `test_dock_turns`
  (a Hyperion and a strike carrier turn at one moment after another of a recall, the Hyperion also again and again), `test_dock_turns_big` (full run: Omega, Nova, Sharlin, G'Quan),
  `test_dock_turns_threads`, `test_carrier_spare` (unit).

## 22.20 A carrier leaves a fight with its fighters

Q205. `CapitalBrains` runs a `CarrierLeave` for every AI capital that withdraws, `CarrierManeuvers` one for a raid's strike
carrier; a flown carrier calls the same steps. All of it is decided twice a second on the main thread; the flying is the native
brain's.

- **Called up** (`call_up`). With a hostile within the hangar's launch reach (a raid: attacked, or an enemy ship within `watch_m`) nobody
  docks: the wings FORM UP, those coming home turn back, no new wing starts. Else they dock first, and form up if a fight starts
  or `wait_s` is up: those not aboard yet come along.
- **When it goes** (`verdict`). `SinkingClock` divides what is left (hull to its hulk share, the reactor) by the loss of the last
  10 s. The last fighter's way to its place and the ship's way out take their time. Less left than both and 5 s: it goes at once
  (`sinking`). Every fighter within 500 m of its place: it goes (`formed`). `wait_s` (90 s) passed: it goes (`late`).
  To a gate or a friend's point it waits for those in a bay's hands: they fly in ahead of its bow, where the vortex would form on them.
- **The way out.** Ahead of its own bow, the fighters close up astern as it goes. To a gate or a friendly ship's point, which it has
  to fly to, the wings defend it on the way and close up for the last 35 s. It gets into line with a friend's point as it flies
  (`CapitalWithdraw.way_in`): round the opener's hull, then onto the axis, so that its own hull goes in clear of the rim.
  Into any point it steers for a place `FAR_M` off, never for the funnel's end: a helm brakes for a place it comes to, and a hull
  with weak retros turns end for end to brake, which swings the places astern to the far side of the mouth.
- **Its fighters count wherever they are.** A hangar's and a cradle carrier's fighters stay out of the low-attention tier while they
  are out: parked there they are hidden, and `crew()` would leave them out. From the call to form up neither launches anybody more.
- **In the funnel already.** One still closing on its place as the ship is taken down may coast through the open mouth before its turn.
  It is taken on down from there (`PointRoute.start_z`), not sent out and round to the front.
- **Its way out is lost** (`CapitalBrains._on_lost`, `exits_lost`). The point it flies to is gone, open yet or not, because the friend
  was destroyed, disabled or strayed, or went through too long before it: it takes another way out at once with its fighters, or fights on with none left.
- **Who goes first.** The ship. It is taken down the funnel in 6 s (`VortexTransit.MAX_TRANSIT_S`), and the fighters, trailing
  it in a cluster as narrow as its mouth (`let_near` lets them near the open point), turn in up to 4 s before it crosses and fly
  so that none is in the mouth before it is out: the death of the ship would close the point on them. Its own point takes them
  in for as long as its drive holds it (20 to 30 s by hull, `jump_hold_s`) or 8 s after the ship, whichever is longer (§19.16); a gate for `GateJump.FOLLOW_WINDOW_S` (20 s)
  past its crossing, and a friend's point the same. A friend's point must be wide enough for the ship's half diagonal, and open
  long enough: one whose opener is leaving through it is taken only when the ship is through before it closes. Each has
  a lane of its own across the mouth; they pass beside a friendly opener's hull, fire at nobody, and one being chased jinks
  toward the mouth.
- **Left behind.** One that cannot reach the mouth in time stays and flies on with its own pilot; the close spares it.
- **Gone, not lost.** Those through go back to their pool as the docked ones do: no `ship_destroyed`, no kill, no loss in
  `MissionFacts`. A mission's `destroyed` trigger means out of play, so it counts them as down, as it does raiders gone home docked.
- **For a flown carrier.** `CapitalBrains.call_up(ship)` returns its `CarrierLeave`: `count()` (close enough, out), `last_s()`,
  `verdict`, `go()`, then `CapitalWithdraw.send` or `follow_point` as it crosses the mouth; `call_off(ship)` gives the wings their
  earlier orders back; `leave_of(ship)`. The player's own point (`OwnJumpPoint`, [§22.18](flown-capital.md)) sets `comes_back`: the fighters stay the
  hangar's all the way, those docking are ordered home once (`call_home`) and nobody is given up for being late, since the pilot
  leaves when they like; `pending()` lists those still on their way in.
- **Console.** Provider `hangars`: `leaving`, `followed`, `left_behind`; `carriers`: the same for raids.
- **Tests.** `test_carrier_leave` (unit: the verdicts, the clock, the lanes; integration: Nova, Omega and Hyperion slowly hurt, about
  to be lost, with nothing hostile, through a friendly point, a pilot's calls), `test_carrier_followers` (a strike carrier's twelve, through its own point and a gate), `test_point_approach` (the ways in),
  `test_strike_carrier_flight` (a raid), `test_carrier_wings_threads` (1 and 6 threads, threaded and delayed).

## 22.21 A capital's guns hold for friends

Q210, Q212. With `friendly_fire` on, no capital's gun, beam or launcher that fires by itself fires a shot that would meet a friendly craft,
capital or station (`native/src/friend_lane.rs`): an AI's, and the turrets of the player's own ship. What the player fires by hand is never held.

- **The rule** is the pilots' own (`kernels/pilot.rs`, `fire_lane`): any ship its side does not hold hostile, as the capital perceives it, is spared, a civilian of no side too (a people that `hunts` holds those hostile and spares only its friends), by
  its bounding sphere, 5 m of clearance and the bolt's radius. The craft is led over the bolt's flight, with room to swerve at
  30 m/s2 meanwhile. One past a small target counts for 300 m more, where a miss would soon reach it; a big hull stops the bolt, and
  a beam's line runs to where it stops.
- **Big hulls** (capitals, stations, freighters with a surface) count by their real surface and their turning parts, led but not swerving, so a long
  ship beside the line silences nobody. A gun standing within the clearance of one is held only by a line into the hull itself. The
  firing ship's own hull is `own_hull_blocks`' business, a wreck nobody's.
- **Guns.** Asked only when a gun is about to fire: its barrel's own line must be clear, and so must each bolt as this tick's spread
  would throw it. A gun that turns and is blocked takes the best live target with a clear line (its order, its rank and its arc
  as ever) and passes over blocked ones for 3 s; with none it stays laid and fires on the first clear tick. A fixed gun, one locked
  ahead just wait. A burst that cannot go on ends as it does for any other reason (§22.7).
- **Beams.** One about to charge holds or takes another target; one charged waits; a sustained one goes off while a craft is in it
  and is on again when the line is clear, with the time it had left.
- **The ship's own bay.** Where beams can swing across the way in and out (the Sharlin: `beam_lane_m` of its `carrier_launch` entry), a straight lane
  before the mouth is shut to every beam of the ship, a pilot's too and with friendly fire off, while a craft flies in it or is about to
  (`BayBeamLane`, `beam_kernels::bay_lane`): one whose line crosses it waits as for a friend. The hangar and the dock in turn let nobody through until
  no beam has burned there for 0.2 s. Traffic goes first, so neither waits long.
- **Launchers** hold while a friend, where it is now, stands on the round's way out as it turns or on the line from there to the target (a round
  that speeds up on a wide bend, asked piece by piece along it). They
  take another target as a gun does.
- **Not held.** Interceptors, whose pulses hit no hull; far capitals' rolls, which land on their target alone.
- **Fleets.** A mount whose every line runs through a friend stays silent while they stand so: an Omega's missile cells beside a ship
  450 m abreast. A captain whose guns are mostly held moves for a clear line ([§22.23](clear-shot.md)).
- **Cost.** A side's friends are listed once a tick, on the first shot that asks, and each question walks that list.
- **Console.** Providers `capital_guns` and `beams`, key `friend_waits`.
- **Tests.** Rust `friend_lane/tests.rs`, `capital_gun_kernels/tests/friends.rs`, and in the beams' own; GUT
  `test_guns_spare_friends` (a parked wing, a wall of shuttles of no side, of another people and of its own, the Shadows', a capital across the
  line and beside it, friendly fire off, 1 and 6 threads, threaded and delayed). By hand,
  `scripts/measure_friend_fire.gd -- carrier|fleet` reports the hits, the damage and the time held.

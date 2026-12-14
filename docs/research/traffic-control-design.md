# Traffic control for gates and docking: design (M10-T115)

Investigation and design for [M10-T115](../milestones/m10/T115.md) (Q140, Q141), checked against HEAD `d23e3580` on `m10`.
No code changed. The later users are [T116](../milestones/m10/T116.md) (the other gate users) and
[T117](../milestones/m10/T117.md) (the other bays). The gate breaks come from [M9.6-T20](../milestones/m9.6/T20.md) and
[M9.6-T21](../milestones/m9.6/T21.md); the crossing rules (Q10, Q12, Q14) come from [M9.6-T14](../milestones/m9.6/T14.md).

## 1. Inventory

**Gates.** Every caller registers one ship with `Jumpgate.send_departure` or one placing Callable with `request_arrival`.
Nothing groups the ships. The order lives in `jumpgate.gd` (598 of 600 lines): `arrival_first` (:411), `_hold_back` (:428),
`GateDepartureOrder.departure_first` (Q12) and `GateWingJump`'s pacing. The gate also flies every departing AI ship itself
(`_fly_in` :365: the pilot is set aside with `in_passage`, then `GateLineUp`/`GateFacing` set its `FlightCommand`).
"Busy" means the vortex is open the other way, or an arrival is asked for. The player's own arrival wins (`wins`, :222).

| Caller | file:line | What it does | Who waits where | Player's case |
|---|---|---|---|---|
| Player's jump | `jumpgate_host.gd:341`, `:363` | registers the player at the run-in; asks the return arrival with `wins` | nobody waits: the player is never held, and an arrival in progress only delays the vortex | its autopilot (`GateAutopilot`) flies itself |
| Player's wing | `gate_wing_jump.gd:87-109` | members within `FOLLOW_RANGE_M` (3 km) at the run-in are paced in on lanes, 3 s behind, 1.5 s apart; the hold lasts at most 20 s (`gate_jump.gd:62`) | the rest are `_let_go` (:236), but **`leader_away` is not set**: they stay under FORM ON ME on a hidden leader parked 3 km *behind* the gate (`jumpgate_host.gd:392`) | the play-test break |
| Traffic out | `traffic_ships.gd:188` | one unpaced departure per ship | the gate flies each one; `_hold_back` gives it back to its pilot during an arrival | - |
| Traffic, raids in | `traffic_flow.gd:261`, `station_raids.gd:54` | one arrival per ship; those asked together share the opening (:296) | placed once the vortex is open | the raiders in the play-test |
| Encounters | `encounter_placer.gd:88`, `:103` | as traffic; tier-exempt by hand | as traffic | - |
| Missions | `mission_arrivals.gd:137`, `:164` (`:161` uses a carrier's point) | as traffic | as traffic | scripted |
| Transit console | `transit_console.gd:64`, `:99` | debug arrival and departure | - | - |
| Capital withdraw | `capital_withdraw.gd:33` (`:25`, `:29` use points) | registers a native capital; the gate never flies it | it flies bow first to the centre and stops; Q14 may never open for it (T116) | - |
| Fleeing carrier | `carrier_maneuvers.gd:160` | its helm flies `GateFacing.helm_course`; takes only docked craft | fighters not aboard after `wait_s` are left behind (:112-125) | - |
| Liner | `liner_traffic.gd:308`, `:351` | `_fly_out` (:357) never asks `arrival_first` | does not hold short for an arrival (T21) | - |
| Carrier's own point | `carrier_jumps.gd:232` | the same watch for a point a capable ship holds | the point is held open with no limit while a ship flies in | - |

Arrival groups made together already share one opening. Strung-out departure groups get separate openings, because the
vortex closes once no departure is near (:347-352). A departure that the low-attention tier parks is dropped, since its ship
is invisible (:323).

**The play-test break, unconfirmed (to reproduce first).** The raiders' arrival had the gate, and the wing was scattered
more than 3 km away. At the run-in those members were let go but never detached. With `wing.jumping` still set, they
held fire and flew FORM ON ME toward the hidden player 3 km behind the gate, round or through the arms, so they came back
into view from the gate's far side, away from the player's opening. `_watch_hold` (:187) also calls the hold off when one
follower dies in the fight, and that lets the rest go the same way.

**Bays.** Each bay keeps its own line:

| Place | file:line | Queue and "busy" | Who waits where | Player's case |
|---|---|---|---|---|
| B5 docking bay, traffic | `traffic_ships.gd:115` (`queue_slot`), `:124` (`lane_busy`); `station_traffic.gd:371` | the lane, tunnel and void take one ship at a time; `TrafficBay.bay_busy` (:30) is a committed civilian (on the last stretch, `commit_out_m`) or one undocking | entry points spaced `QUEUE_SPACING_M`; ships that `yield_lane` (:54) stand beside the lane on their own side, then `requeue` (:80) | fighters first: a civilian that is not committed yields |
| B5 docking bay, fighters | `docking_passage.gd:101` (`bay_taken`), `:92` (`player_goes_first`), `:271` (undock); `docking_director.gd:166` (`claims_bay`, within `claim_within_m`) | a committed civilian, or another fighter in LANE, INSIDE or UNDOCK | the player waits beside the lane (`docking_player_leg.gd:130`, `:188`); wingmen wait at entry points (`docking_wingmen.gd:132`) | the player goes before its wingmen; it is held only by a committed occupant |
| Liner shuttles | `liner_shuttles.gd:190` | adopted as docking traffic (`adopt_docking`) | the traffic's line | - |
| B5 cargo bay (T101, Q138) | `cargo_queue.gd:39`, `:44`; `cargo_bay_host.gd:158`; `station_traffic.gd:377` | one ship on the cargo lane at a time | the waiting spot beside the lane (`CargoQueue.spot`) | **Q138**: if the pods are working, the player queues; if the occupant is only positioning, it gives way |
| Asimov collars and berths | `ship_dock.gd:120` (`is_taken`), `:168` | one visitor per place, and the door takes one at a time | refused, no line | the player is refused (`refusal`) |
| Capital hangars (Omega, Nova) | `hangar_bays.gd:117` (`_visitor_passing`), `:125` (`_pump`), `:211` (`_may_enter`), `:228` | a launch queue per bay, the door, the lift, and a returning craft near (`_returning_near`) | recalled craft at the approach point | - |
| Carrier cradles | `carrier_dock.gd:72` (`_queue`), `:146`, `:173`, `:279` | launches spaced by `launch_gap_s`; recall per cradle (native `dock_kernels`) | the cradle's approach point | - |

## 2. The design

**One `TrafficControl` per guarded place** (a new `traffic` folder under `src`), with a `TrafficRules` object that the
place supplies. The control holds the queue, the grants and the instructions, and nothing specific to a gate or a bay.

- `ask(group: TrafficGroup, kind, on_through: Callable) -> TrafficTicket`. A group is its leader plus its members; a lone
  ship is a group of one. `kind` is the place's own (gate: `DEPART`, `ARRIVE`; bay: `IN`, `OUT`). An arrival's group holds
  its placing Callables.
- `instruction(ship) -> TrafficInstruction`, one of: `HOLD` (a hold point and a facing), `LINE_UP` (lane, axis, reverse),
  `CLEARED` (lane, pace time `at_mouth_s`, window `[opens_s, closes_s]`), `STAY` (out of the group's window: veer off and
  rejoin), `DONE`.
- `release(ticket)` (through or docked), `abort(ticket, why)` (dead, order changed, mission cancelled), and
  `drop_member(ticket, ship)`.
- Per tick: `rules.order(queue)` decides who goes next, `rules.can_grant(head)` checks whether the place is free, and
  `rules.window(grant)` gives the open time. For each ship, `rules.state(ship, ticket)` reports lined up, due, committed,
  crossed or missed. The control applies all of this and the place keeps its mechanics: the gate the vortex, mouth, swallow
  and `missed`; the bay the doors, lane and void.

**Gate rules (`GateTraffic`).** The order is: (1) a departure that can no longer stop short of the plane
(`GateDepartureOrder._commits`, moved here); (2) arrivals; (3) departures in the order asked. The player's group is not put
ahead. The player's return in the black keeps its exemption (round 4). Group window (Q11): a member is in the grant when its
time to the mouth, at its own run-in speed, is within `follow_window_s` (20 s) of the leader's crossing. The opening is held
at most 20 s past the leader's crossing; members outside the window get `STAY`, the wing sets `leader_away`, and none of
them may ask on its own while the leader is away. Q14: only the open time is bounded. `CLEARED` is issued only to a ship
that is in line (within 5°, latched on its lane) and due (`GateFacing.due_to_open`); getting into line has no bound. A
crossing that has not been cleared is a miss, and the miss rule stays as it is today. Held ships wait at gate hold points
(open question 3).

**Bay rules (`BayTraffic`)**, for the B5 docking bay in T115. The tunnel (the last stretch, the doors and the void) takes
one group member at a time. A committed occupant keeps it: a civilian past `commit_out_m`, or any ship inside or coming
out. Fighters docking for repair come before civilians that are not committed; those civilians get `HOLD` at the
yield points. Q138 applied to the docking bay: if a committed ship has it, the player's autopilot takes the player to the
next hold point in line; if the occupant is only positioning, the player goes first. A docking group (the player and its
wing) goes in order with no one cutting in (open question 4). T117 adds `CargoTraffic` (Q138 as written, from the
`CargoQueue` phases), `BerthTraffic` (Asimov, a place per berth and one at a time through the door) and `HangarTraffic`
(the launch queue, the door, the lift, recall).

**Pilots keep their own AI.** The control writes the instruction to the pilot's `AiContext` on the main thread, between
flushes (§17.13). The native brain reads it in its next think on the frozen snapshot and flies it one tick behind. Grants
are measured in seconds, so one tick does not matter. `HOLD` is the existing native `follow_path` hold. `LINE_UP` and
`CLEARED` are a new native behaviour, `brain_behaviours/lane_run.rs`, which carries the math of `GateLineUp`, `GateFacing`
and `GateAutopilot.follow_axis`. It flies per ship per tick, so CLAUDE.md's cost rule puts it in Rust; its kernels are
engine-free with unit tests, and a parity test runs against fixtures recorded from today's gate-flown runs. The gate no
longer flies any ship: `_fly_in` and `in_passage` for departures go away. Bays need no new flying: `CLEARED` attaches the
lane route the traffic already flies. Capitals on their own helm (liner, fleeing carrier, native withdraw) read the same
instruction through their helm (T116). The player gets the instruction as HUD and comms text ("HOLD, 2 AHEAD", "CLEARED"),
and the player's autopilots (`GateAutopilot`, `DockAutopilot`) fly to the hold point and stay there until cleared.

**Where it lives.** The control and its rules are GDScript on the main thread: they work per request (a handful of tickets
per place), hold Callables, drive engine nodes (vortex, doors) and detect crossings from engine positions. Only the flying
is native. No randomness; ties break by ask time, then instance id.

**Console and state.** Command `traffic [status|places|queue <place>|ship <name>|grant <place>|hold <place> on|off|abort
<ticket>]`; provider `traffic`, per place: the queue (group, kind, ask time), the grant (members, window, time left), each
ship's instruction, misses, holds and stays. Listed in `info.md`; `gate` and `docking` keep their commands and read from it.

## 3. What it replaces, and the migration order

- **Gate:** `Jumpgate._departures`, `_step_departures`' order, `arrival_first`, `_hold_back`, `_fly_in` and
  `_release_flown` (gate flying), `held_back`; `GateDepartureOrder` (moved into `GateTraffic`); `GateWingJump.on_run_in`,
  `_watch_hold`, `take_rest`, pacing and lanes (into the gate's group grant; `bring_out` stays with the host);
  `follow_range_m` (becomes `follow_window_s`); `CarrierJumps.send_departure`'s unlimited hold (T116).
- **Bays:** `TrafficBay.bay_busy`, `TrafficShips.lane_busy`, `queue_slot` and `fighters_claim`;
  `DockingDirector.claims_bay`; `DockingPassage.bay_taken` and `player_goes_first`; the decisions inside `yield_lane` and
  `requeue` (the flying stays as `HOLD`); then `CargoQueue`'s who-goes-first, `ShipDock`'s door one at a time,
  `HangarBays._may_enter` and its queue, and `CarrierDock._queue` (T117).
- **Order:**
  1. The control and `GateTraffic`. `send_departure` and `request_arrival` become thin wrappers that ask as a group of
     one, so from the first commit every caller goes through one order. `lane_run.rs` replaces `_fly_in` for every AI
     departure.
  2. The player's jump with the wing as one group (window, hold, stay, `leader_away`); the console moves carry the wing.
  3. `BayTraffic` for the B5 docking bay: traffic, fighters, the player, wingmen and shuttles.
  4. T116: real groups for traffic, encounters and missions, carriers and their craft, liners holding short, arriving
     groups, parked departures (a ticket keeps its ship tier-exempt), and the transit console; the wrappers are removed and
     a grep test added.
  5. T117: the cargo bay, the Asimov, the Omega and Nova hangars, and carrier cradles; a test that no bay keeps a queue.

## 4. Reproduction and tests

**Reproduce first, on today's code** (the failing test before the fix), in a new integration file: free flight at B5;
a raid arrives through the gate (`station_raids`), the wing on FORM ON ME spreads 2-6 km fighting it, and the player asks
for the gate jump from 3 km. Record each wingman's plane crossings (`gate_crossing_meter`), `GateWingJump`'s
`followers`/`sent`/`away`, `leader_away` and each member's flight target. Expected today: members cross outside the
player's opening or come out after the player. Then T20's cases: FORM ON ME and FORM UP, HOLD FIRE, asked at rest within
2 km and from 10 km closing fast, and after `goto jumpgate` and `gate approach`.

**Planned tests.**
- Unit, `GateTraffic` order: a committed departure ahead of an arrival, an arrival ahead of departures, two departures in
  the order asked, the player not put ahead, group window membership, the 20 s hold bound.
- Unit, `BayTraffic`: a committed occupant, a positioning occupant (the player first), fighters before civilians, a group
  kept together, undock against dock.
- Native: `lane_run.rs` kernel tests and a parity test against recorded gate-flown fixtures.
- Integration, gate: the play-test; members within the window cross the player's mouth while it is held and come out with
  the player (`carried`), none through another opening; members past the window stay, rejoin, and never open a gate of
  their own; T14's eight probes, the window edge, the 240 m/s case, paced followers, and one hull per turn-rate class, all
  with the pilot flying: every crossing within 5°, `missed == 0`, through within the open time.
- Integration, bay: the player docks while a civilian is in the tunnel (holds, then goes); while one is positioning (goes
  first); the wing docks after the player with nothing between; two visitors, one waits clear and goes after.
- The gate, jump, vortex, docking, traffic and station suites stay green. The line-up in play is the maintainer's `(H)`.

## 5. Decisions (maintainer, 2026-12-13)

All five recommendations approved. The alternatives are kept for the record.

1. **Where the line-up flying lives.** *Approved:* a native pilot behaviour (`lane_run.rs`), which follows the cost rule;
   the player's `GateAutopilot` calls the same kernel through a binding, so the math exists once. The alternative is a
   GDScript driver on the main thread for cleared ships only: faster to build, but it breaks the rule and keeps two copies.
2. **Departures: strict order, or in order among the ready.** *Approved:* departures open in the order asked among
   ships that are in line and due. A ship still turning keeps its place in the queue and is passed for that one opening,
   because Q14 leaves line-up time unbounded and a slow heavy would otherwise hold everyone, the player included. Strict
   FIFO is the alternative.
3. **Gate hold points.** *Approved:* a row beside the departure approach, outside the mouth's ellipse and clear of the
   arrival lane, about 1.5 km in front of the plane and 1.3 km off the axis, ships 300 m apart, each group on the side it
   came from. Alternatively, hold where each ship is when told, which is simpler but leaves ships in the arrival path.
4. **Docking groups.** *Approved:* the player's wing docks as one group: the player first, then each wingman, with no
   civilian in between (today a committed civilian can slip in). Otherwise the wingmen re-queue individually.
5. **Wrappers in the first commit.** *Approved:* route every existing `send_departure` and `request_arrival` caller
   through the control as a group of one from T115's first commit, so there is only one order and one way of flying. T116
   then converts them to real groups. The alternative is to leave the T116 callers on the old gate path until then, which
   means two paths at once.

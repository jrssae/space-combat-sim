# Architecture: Factions and capital ships, the capital brain and helm

Part of [Factions and capital ships](../capital-ships.md): the native brain, its targets and attitudes, and the helm (§22.10).

### §22.10 The capital brain and helm (D12.10; T16, Q70)

```
native/src/capital_helm.rs                 the helm, engine-free: heading, velocity and top to a command; flips a hull with no retros
native/src/capital_brain.rs                the brain, engine-free: states, the course, the stagger (5 Hz), `CapitalJob` in the AI job
native/src/capital_brain/targets.rs        the target (threat x value / time to kill, doctrine weights)
native/src/station_target.rs               a station as a target: the point on it an attacker aims at (its skin, or a gun that hit it)
native/src/capital_brain/aim.rs            the part to aim at: a vital spot in arc with a clear line, else the nearest standing part
native/src/capital_brain/attitude.rs       the attitude that bears the most mount dps, and the heading and top that take it
native/src/capital_brain/steady.rs         in gun range: how fast it may close, and when it holds its bow and brakes on its thrusters
native/src/capital_brain/bystanders.rs     clear of civilians in a fight, its bow and stern too (bystanders.md)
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
  a loop. `CapitalFlight` hands every
  ship's basis and velocity to `capital_helm_commands` once a tick and flies the commands it gives (`cruise_velocity` mirrors the
  helm's velocity for the tier); a disabled hull's is shaped by its wind-down in GDScript. `set_course` is orders: the helm holds
  them and the brain stops steering (Hold) until `release_helm`. A velocity rebase boosts the helms with the rows.
  **Far capitals:** a capital that is a low-attention tier row (§17.14) is steered live too. At its
  demotion `TierDirector` registers its drive as a tier type (`CapitalShip.tier_type`, its flight spec and nozzles) and marks
  the row helmed (`capital_tier_helm`); each tick, before the tier's step, its helm's command is worked out from the row's
  pose (`capital_tier_helms`) and the tier flies it through the flight kernel as it flies a fighter's row; its brain keeps its beat on its row. Back in play, `cruise_velocity` takes the helm's course
  (`test_capital_far_fleet`: about 0.9 us a tick a capital, 1 and 6 threads byte for byte).
- **Handling, one table.** `data/capitals/handling.json` says how every capital, the Panama and the Skylark turn, slide and pull ahead, by size: a hull's
  length, top turn rate, and push ahead and aside in m/s2, as flown. The longer the hull, the longer it takes to its full rate and to lose it: the raider
  carrier's time (1.2 s) by the root of their lengths, 6 s for the Drakh carrier. The White Star, Shadow and Vorlon ships and the Drakh raider have
  their own numbers or a share of the carrier's. `scripts/capital_handling.py` writes them
  into the specs as newtons for their mass and inertia (`--check` compares; a Python test runs it), and `test_capital_handling` flies every
  built hull against the table. How a hull brakes stays its own, its retros' share of the mains or its `gravitic_fraction`, unless its row names its `brake`. The computer's captains close and open the
  range at `approach_mps`, 80 m/s, and fly to a way out at `leave_mps`, 40: faster, their fighters swing wide of the mouth and miss it.
- **The brain.** It thinks in the AI job (`brain_step::think_capitals`, after the fighters' pass) on the job's frozen rows, at 5 Hz:
  each capital on its own beat (its age in flown ticks plus its place at joining, never the core's clock), once a tick at most. Its
  answer (state, target, aim, attitude, course, events) is applied at the join to the entry whose stamp it was thought for (a ship
  that left or joined again meanwhile drops it, `stale`); the helm flies the course from the next tick. No randomness.
  States: **hold** on orders; **withdraw** at hull under 30 %, reactor under 50 % or every main engine lost, or once its captain gives the
  fight up or it is disarmed, running from its enemies until it may open its point ([§22.29](retreat.md)), once its exit is
  found (`EVENT_WITHDRAW`), and from then on until it is repaired or fit to come back ([§22.26](healing.md)); with no way out it fights on, and
  stays if it heals before one opens; **screen** with a charge (the `capital_charge` meta, a body id; one disabled or a wreck binds it no more): 0.8 to 1.2 km off it on the threat's side, matching its motion, bearing on the target; **approach** a target beyond
  1.15 x the hold (1.3 once engaged), bow on at `approach_mps`; **engage** at `engage_share` (0.7) of the main weapon's range, nearer to a stealthy ship it needs its own lock on ([§22.24](stealth.md)) (the
  range whose guns and beams give the most dps, launchers and anti-fighter guns left out: the Omega's pulse cannons, 4 km), the
  range met over `arrive_s`, in the attitude below, opening out at `leave_mps` at most (two that go by each other's speed, one
  backing off and one after it, would speed up without end); **idle** with no target: the course it had before the fight, taken up again
  (after the player's "hold" it has none, and rests where it was held: `capital_forget_course`).
- **In gun range it keeps its bow on its fight** (`steady.rs`, Q386). A hull whose thrusters push back weakly (`weak_retros`: a tenth of its mains) used to turn
  right round to brake. Now it closes no faster than those thrusters stop it at the range it fights from (`pace`): it comes on at full speed, turns about once
  before its guns reach, and is round again when they do. With its target in reach its course is `steady` and the helm never flips; a detour round rocks,
  fields and stations, orders and a withdrawal turn as before. Two cases still turn it about: a hull in its way that the thrusters cannot stop it
  short of, and a foe that stops dead in a chase, which it would run far past; it then finishes braking before it comes round. A foe that comes at it is
  no such case.
- **Targets** (`targets.rs`). Hostile warships (capitals, but no harmless liner ([§22.34](bystanders.md)), and stations' own hulls, as the ship perceives them) within `sensor_m`
  (30 km): `(threat + 1)^threat_w x value^value_w / time_to_kill`, the time to kill its hull points at its own dps plus the time
  to close to its main range; a disabled hull at 5 %, the held target 1.25 x. No capital in reach: no order, and the guns pick
  their own (fighters too, Q77). The **aim** (Q17, `aim.rs`; the maintainer, 2026-11-25): the first available vital spot, else
  the nearest standing section of the hull. Vital, in order: under a cripple doctrine (`centauri`, `drazi`) a withdrawing
  target's engines; outgunned (its dps over 1.5 x its own) its mounts whose arcs cover the ship, strongest first; then its
  reactor, magazine and bridge, nearest first. Available: standing, inside the cone of one of the ship's heavy weapons, on a line
  its own hull does not cross that first meets the target within 5 m of the part's box (at most 8 weapons tried a part). The
  parts are `CapitalBrainSpec.points` (every section by the box round its largest collision volume, since a section's own box
  can be open space, the Omega's two fuel tanks; the engines, the bays), re-picked at each think.
  What is handed on is solid hull in that part ([§22.30](aim-points.md)). The
  anti-capital and dual mounts take the order (`CapitalGuns.set_order_id`), the heavy ones at the aim when their own hull does not
  hide it; the beams sweep at it (`CapitalBeams.set_order_id`). Orders are handed on per change (`capital_take_changes`).
- **Peoples that hunt** (`hunts` in `data/factions.json`: the Shadows and the Drakh) hold everybody hostile they are not listed otherwise with, craft of no side too, and
  attack any craft near them. A warship, or a station that fights, is the target first; with none, or only a wreck, it is the nearest other craft within the hull's
  `hunts_m` (`loadouts.json`: the reach of its own weapons: 8 km for the battlecrabs and the Drakh carrier, 5 km for the Drakh raider, 4 km for the scout), kept 1.25 x. The ship goes for it at no more than its own approach
  speed, launches its fighters at it, and a free-flight event does not call it away while it has one (within the event's `stay_s`). Their fighters take any hostile in sensor range as all do.
- **A station** (`station_target.rs`, Q437). Babylon 5 is one of the targets above, weighed by the distance to its skin; it comes
  after any warship whose fire hit the ship lately (`CapitalJob.struck_by`, the turrets' 30 s memory). The attacker fights a
  point on it, never its middle: the outer end of its vital part, Babylon 5's command section at the bow (`station_target::vital`, the bridge's box in
  `StationDamage.bridge_box`). It comes round to within 3 degrees of straight out from it before it stops (`station_target::front`), and stays there up to 6.
  A station without such a part is fought at the skin nearest the ship (a point of its hull itself, not of the boxes round its pieces;
  kept until another is 300 m nearer), and once the grid has **hit** it
  the nearest grid gun that holds it as its target and shows past the station's own hull, until that gun is knocked out or
  hidden. The point is the ship's `aim`: course, range, attitude, bow, screen and clear lanes all read it through `place`, and
  every weapon (turrets, guns ahead, launchers, beams, the far tier) fires at it. Turrets take a station only on their
  captain's order, after ships in reach, so a ship that passes by leaves it alone.
- **Attitude** (`attitude.rs`). Each mount bears along those of 26 directions (faces, edges, corners of its frame) inside its cone
  whose line its own hull does not cross (worked out once against the hull's own surface volumes); the attitude is the
  direction to hold the target on that bears the most dps (mounts out of reach at a quarter), the held one kept within 10 %; of
  near-equal ones (a flank and its mirror) the one the hull reaches soonest. The hull's chosen axis turns onto the
  target by the shortest way; bow-on and stern-on leave the roll alone.
  With guns locked ahead the bow goes to solid hull near the target's middle, or the ordered part, pitched for guns that hang low ([§22.30](aim-points.md)).
  **Fighting bow-on** (Q197). A hull whose loadout says `fights_bow_on` (the Omega's; `data/capitals/loadouts.json`) keeps its bow
  straight at its target through approach and engage while a gun or beam locked dead ahead (a 0 degree arc, §22.7) still works,
  whatever bears more elsewhere. The helm trails a heading that swings round (it paces its turns to what it can stop), so the
  course leads a crossing target by just that angle (`capital_helm::trails_by`, at most 30 degrees). With the last of those gone it takes the attitude above (the Omega: its target on the aft
  quarter). A hull built with none (the Primus, the G'Quan) keeps its bow on to its last weapon. Orders, screening and withdrawing do not read it.
- **Fighters' runs** (`capital_run.rs`, D12.10). A fighter whose attack target is a capital with a brain sets up `open_m` (3 km)
  off its skin along the direction its arcs cover least (beams weigh 3, anti-fighter guns 1.5, dual 1, the rest 0.5; plus a share
  for the way round and a seeded share per run, so a squadron spreads), re-planned every `replan_s`; runs in on a subsystem (a
  working mount covering the way in, else an interceptor on that side, an engine, a bay; torpedo craft would take the reactor:
  none fly yet) with the attack's own gun run, firing from `fire_from_m` (1.5 km) whenever the
  shot would strike the hull, though never far off the part it runs at (`AttackBrainState.hull_row`); then stays around it,
  `fire_to_m` to `circle_to_m` (350 to 700 m) off its skin, in turns: a dart of `dart_s` (3.6 s)
  with its nose where it burns and its guns silent, each on a new course turned to the side the arcs cover less, then a burst of `burst_s` (0.8 s)
  at a part picked anew from there (Q734). It holds its distance to the skin beside it as that swings (`Tick::velocity_at`), not to the part it
  aims at, which may lie across the hull's middle and go the other way. Where the hull swings by at 80 m/s or may soon (1.2 km from
  the middle on), each course leads back toward the middle, for nobody outruns the bow of a hull kilometers long; and when skin that
  swings would reach it within 5 s it burns clear with its mains. The dart and the burst set how much damage a squadron does, so the capital balance hangs on them: with steady
  fire twelve Starfuries beat a Sharlin. At a station or a base a dart lasts `station_dart_s` (11 s), at an armed ship that is no
  civilian, no capital and too big for a fighter (EAS Jack-in-the-Box, pods open) `hauler_dart_s` (0.4 s); a civilian or a fighter gets steady fire. A fighter already that near when it gets its order runs in at once. A squadron (its flights, or the wing alone)
  that has lost `abort_share` (half) of the most ships it had (`WingDirector.capital_abort_of`) regroups `regroup_m` (5 km) off
  with its fire held, unless its scenario wing says `press` (B10). **Raiders leave warships alone unless one shoots at them**
  (D12.10, Q465): a raider's attack passes over a warship with a brain, so a raid does not wear itself out on a ship it cannot rob, but
  one that shoots at it comes first while it does, `shot_at_s` after its last shot; then the raid goes back to its goal. A shooter out of
  its sensors' sight, or past the reach of its carrier, draws nobody away. A raider sent at something with no leader (`attack` orders: a raid
  on the station) turns on whoever shoots at it in the same way. Stations are fought as ever (Q437).
- **Raiders' runs** (Q464, Q465; `prey.rs`, `capital_run.rs::stop`, `capital_brain.raiders`). A civilian, liner or freighter, gets no pass through its middle: the raider comes round to within
  `astern_deg` (45) of dead astern, or to the side the gun that shoots at it sits on, closes at a speed its own retros can stop from, and holds `hold_m` (400 m) off, firing from `fire_from_m` (550 m: from farther off the bolts fall beside the engine of a ship that is gaining speed)
  at one engine after another, or a gun it goes round to at the distance it is at. Another raider in its line of fire makes it slide aside: a far one keeps clear of nobody. A raider comes in with its bolts alone. A line of fire that would cross the hull holds the fire (`is_clear`, `part_m`). The prey, its drum and doors included, is out of the avoidance filter
  while the raider holds off it. A civilian without an engine to lose is never "stopped". A stopped one still aimed at gets
  shots at its guns only (`leaves_adrift`), and the raid circles it ([ai.md](../ai.md) "Factions as data").
- **Withdraw** (`CapitalWithdraw`, per event). Its own departure point when it can open one, its drive is charged and `CapitalRetreat.refusal` finds the way
  clear (booked with `CarrierJumps.send_through_point`), else a friendly ship's open departure point within 20 km that it can be through in time, else the nearest jumpgate
  its hull fits (`GateFit`), asked of its traffic control; the brain flies for the far end of the point. Through the gate the control
  flies its helm (`CapitalShip.set_course` at the brain's `leave_mps`): round to the gate's axis in front, then in on
  `GateFacing.helm_course` with its bow on the axis (Q14), held short while an arrival has the gate;
  through, the ship leaves play (`CapitalBrains.withdrew`). None: it
  fights on, and looks again once its own drive has charged (`waits_for_drive`).
- **Threads.** The brain on the job's frozen rows, its answers applied at the join; the helm on the main thread from the bodies'
  state: 1 and 6 threads keep every brain, helm and order and every ship's place byte for byte (`test_capital_brain_threads`, four
  Omegas across the seeded battle). The helm matches the recorded GDScript helm (`test_capital_helm_parity`, Q70's recording,
  `tests/fixtures/parity/capital_helm.json`).
- **Cost** (release library, four Omegas in the seeded battle): the brain 21 us a think, 1.8 us a tick
  a capital at 5 Hz; the helm 0.8 us a capital a tick (packing included). The whole capital flight
  for 8 Omegas: median 97 us, 12 us a capital.
- **Console.** `capbrain [info|list|hold|free|withdraw|charge <name|none>]` on the `capital` command's focus; provider
  `capital_brain` (`info.md`).
- **Tests.** Rust `capital_helm::tests`,
  `capital_brain::tests`; GUT `test_capital_brain` (the main scene: two Omegas approach and engage at range bow to bow, one losing
  its pods, orders held, withdraw through its own point, for the gate, or fighting on, a fighter's runs and a raider leaving a
  warship alone, the console),
  `test_capital_brain_threads`, `test_capital_helm_parity`; `test_sim_core`'s guard holds the kernels to the kernels' rules.
- **Scenario capitals** (for mission authors). A scenario's `capitals[]` entry starts on orders, held where it stands with its
  guns free (the line-up); `"helm": "free"` starts it under its brain instead, which fights it (`ScenarioWings.CAPITAL_HELMS`,
  `hold` or `free`). From a script, `set_course` gives a capital orders and `release_helm` hands it back.
- **Known gaps.** The Xill, whose guns all look straight down, holds its belly on its target by the attitude rule but makes no
  pass over it; torpedo craft have
  no reactor runs (none fly); the fighters' abort counts a squadron's losses from its peak, not only those to a capital.

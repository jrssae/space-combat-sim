# Architecture: Factions and capital ships, docking at a ship

Part of [Factions and capital ships](../capital-ships.md): collars, bay berths and the way to them (§22.12).

### §22.12 Docking at a ship (T53, Q84)

```
src/capital/ship_dock.gd            ShipDock (a child of every CapitalShip whose hull has `docking_ports`): the collars, the
                                    visits, the flying, the hold on a mated craft
src/capital/ship_dock_nav.gd        ShipDockNav: the collars' and the shuttle bay's nav points (HOLD X: DOCK)
src/traffic/berth_traffic.gd        BerthTraffic: the dock's traffic rules: who goes, who waits, the waiting spot, the mouth
src/capital/ship_dock_ports.gd      ShipDockPorts (pure): a hull's collars and the mated pose of a craft's own lock on one
src/capital/ship_dock_rules.gd      ShipDockRules (pure): a hull's options, the way round its keep-out boxes, the lane's speeds
src/capital/dock_collars.gd         DockCollars: the collars that hide, and letting craft go when the ship turns, flies or jumps
src/capital/dock_getaway.gd         DockGetaway: how a craft gets clear of a ship that does not wait for it
src/capital/capital_fight.gd        CapitalFight: whether a ship is in a fight (its posed parts ask too)
src/capital/dock_collar_node.gd     DockCollarNode: one hidden collar's sleeves, on a bay door's clock
src/capital/ship_docks.gd           ShipDocks (Main's child): orders by name, a pooled shuttle sent in, the player's docking;
                                    command `shipdock`, provider `ship_docks`
data/capitals/ship_docks.json       `defaults` and a hull's own entry: speeds, the lane, the gap, the keep-out boxes
src/capital/bay_mouth_fit.gd        which craft fit a bay's mouth to its visitors' berth, and how high each flies there
data/scenarios/liner_dock.json      the player in a Starfury 1.5 km off an Asimov's bow, the liner's own shuttles aboard
```

- **What was generalised.** M8-T06's docking pieces were already pure and frame-free (§21.1): `DockKeepOut` routes round
  boxes to a goal in whatever frame its boxes are in, `DockAutopilot` takes World poses and a velocity against the dock, and
  `DockVisit` is a state. `ShipDock` uses all three in a **hull's** frame: the boxes are the hull's (`ship_docks.json`,
  `hulls.<type>.keep_out`), the velocity is against the capital ship, and the dock is found from the hull's hardpoints, not
  from the station. `DockAutopilot.lane` gained a `nose` direction (a craft that mates by its stern backs down the lane with
  its nose out) and `fine` (`fine_seek`: `PilotSteering.seek` has a 1 m/s dead band, too coarse for the last decimetres).
  The station's `DockingDirector` is unchanged: its bay, doors, repair and Cobra-bay relaunch stay its own.
- **Collars are data.** A capital hull's `docking_ports` (`position`, `out`, `up`; the generator's `dock` hardpoint kind,
  written only by a hull that has collars) and a small craft's own `docking_ports` (the crew shuttle's `stern_hatch`) are the
  same contract. `ShipDockPorts.mate` puts the craft's lock on the collar's, the two `out`s opposed, `gap_m` apart. A craft
  without a port cannot mate: the Kestrel only lands in bays (Q93). Any hull that gets `docking_ports` gets a dock; nothing
  names the liner.
- **A visit.** *Approach:* `DockKeepOut.next_target` to the lane's start, `join_out_m` out on the collar's axis, with
  `brake_share` of the mains planned (a heavy shuttle turns for seconds before it brakes, and the hull lies beyond the
  lane's start). *Lane:* within `join_m` and under `join_max_mps` the craft turns as it will lie mated and only then backs
  in (`nose_tol_deg`): `lane_mps`, `final_mps` over the last `final_m`, easing onto the lock. Within `capture_m` and
  `capture_mps` it is taken. *Inside:* placed on the collar every tick with the ship's velocity, a collision exception with
  the ship from the last `final_m` on. *Launching:* out along the lane, let go `release_m` out. An AI craft's pilot is in
  `in_passage` for the whole visit and the dock sets its command; the player's comes from `ShipDocks.step_player` in
  `Main`'s autopilot chain (after the gate's and the station's), with `controls_locked` for the whole visit.
- **The ship holds station (Q84).** `closed_reason`: no visit starts, and a craft on its way in is let go, while the ship
  moves faster than `hold_max_mps` against the place's rest, is a hulk (Q78) or is lost. `hold_station()` (`shipdock hold`)
  has it hold; `is_busy()` says a craft is on its way, mated or leaving, for whoever wants to move the ship (stage 3's
  traffic). A lost ship lets every craft go.
- **Collars that hide** (the White Star's). A port with a `collar` in its entry has a `DockCollarNode` on the hull, not drawn while it is in. It comes out
  when a craft is cleared to it, not for one that waits; no craft moves down the lane before it is all the way out (`DockCollars.is_out`); it goes in
  when the visit is over, with the ship's power or without. A ship that leaves play has it in at once. A ship that dies lets its visitor go as any dock does.
- **A lost collar.** Every collar, hidden or part of the hull (the Asimov's and the mining transport's in `face`, the Hyperion's in `bridge`), is lost while
  its `section` is (`DockCollars.is_lost`): a craft on it or on its lane drifts free, one bound for it goes to another or is told why, the ship waits for
  none of them, and nobody is sent there until the section stands again.
- **A lock on the back.** A craft whose lock looks up, down or aside (`ShipDockPorts.lies_across`: the Minbari Flyer) lies along the hull when mated, so
  only a collar with `across` in its entry takes it. Where no collar takes a craft (`mates`), it goes to its berth, lock or not: the Flyer still
  lands in the Sharlin's hangars.
- **Casting off** (`DockCollars`), one rule for every hull with a collar, flown by its brain, by orders or by the player. As the ship turns faster than
  `turn_max_dps`, gets under way or wants to open a jump point, everything at its collars is sent off at `cast_off_mps`: mated, leaving, or still
  backing in (that one counts as given up).
  - *Unhurried* the ship keeps still (`CapitalShip.stands_open`, `clear_to_jump`) until each is let go: `release_m` out, and as far from the ship's middle
    as its farthest corner, so no turn reaches it.
  - *In a fight* (`CapitalFight`: its brain engages, its pilot fires or it was hit, until `calm_s` of `capitals.json`'s `poses` after the last of them)
    nothing holds it. A craft still coming round the hull within its reach is waved off too. A fight that starts while it waits frees it at once.
- **Getting clear** (`DockGetaway`). A craft cannot outrun a hull that turns (a bow 500 m off sweeps by at 300 m/s, a crew shuttle gains 12 m/s each
  second), so the hull carries it, as it does the craft in the mouth of a swinging bay ([carrier launches](carrier-launch.md)): it is given the hull's
  turn at its place, goes along sideways until it is above the hull's masts, and is pushed ahead when the ship comes after it. In that frame it flies out
  on its own engines, and aside from `VEER_M` on when it is followed. It is let go as above once the ship is steady, or out of the hull's reach.
- **Bays never hold a ship**, calm or in a fight: a visitor in a berth rides along, and craft in the mouth are carried round.
- **The player.** The collars are one `NavPoint` (kind `dock`, in `NavPoint.DOCKS_GROUP`, `home_id` the ship's name): target
  it and hold X within `range_m`. `AutopilotAbort` offers the same hold as ABORT until the craft is mated (`ship_dock`) and
  as UNDOCK once it is (`undock`), since no interaction is offered while the controls are held. Pad X, Shift and Mouse 4 are
  the one action (`InputAdapter.AUTOTRACK`), so the keyboard has it too.
- **Who goes (M10-T117, Q142).** Each dock owns a `TrafficControl` (`traffic`, label `<ship> docking`, on the `atc` console)
  with `BerthTraffic` rules (`src/traffic/berth_traffic.gd`); every visit on its way in holds a ticket. A visit asked for a
  place that is taken (its named collar or berth, every collar, a berth the hangar's own craft need) is not refused: it
  holds at a waiting spot (`BerthTraffic.spot`, 400 m out past its lane's start and 500 m aside, each further waiter 150 m
  further aside) until a place frees, its timeout not running meanwhile; waiting visits go in the order asked. The player
  goes first over an AI visitor still approaching, which goes back to its waiting spot (`BerthTraffic.requeue`), and waits for
  one committed (on the lane, through the mouth or mated), as at Babylon 5's cargo bay (Q138). A visit is refused only when
  it never could dock: no lock and no berth, the ship under way or dark, no such place, or a side its dock does not take
  (`accepts` in `ship_docks.json`: `any`, `not_hostile`, or `allied` for the strike carrier's bay, Q162). Tests: `test_ship_dock`
  (`test_two_shuttles_sent_to_one_collar_one_waits_clear_and_goes_after`,
  `test_the_player_goes_before_an_approaching_shuttle_and_waits_for_one_on_the_lane`).
- **Callers.** `ShipDocks.dock_ship(craft, ship, collar)`, `undock_ship`, `cancel_ship`, `send_craft(dock, type, collar)`;
  missions `m.dock_at(craft, ship, collar)` and `m.undock(craft)` (§21.3's API list); the console's `shipdock`.
- **Cost.** A dock with nobody visiting does not tick. With one visitor 76 us a tick in the debug build (GDScript: one
  `DockKeepOut` lookup or lane command, the hold). At most one craft a collar, so four a liner; if many ships take visitors
  at once this is the loop to move into the dock kernel (as §22.11's rows).
- **The shuttle bay (stage 2, Q96).** A bay whose hardpoint says `visitors` (the Asimov's, `docs/assets-capital.md`) adds
  its berths to the dock's places, after the collars (`ShipDockPorts.add_berths`). A berth
  is one of the hangar's cradles (`BayBerths`, §22.11): its point on the deck, its own lane out of the mouth, the one craft it
  takes. One bay serves two kinds of craft:
  - *the ship's own* (its loadout's `launches`) are the hangar's: pooled, flown on the dock rows, gone back to their pool
    once docked (§22.11, unchanged);
  - *visitors* (the player, a mission's shuttle, `shipdock send`) are `ShipDock`'s: the same visit as at a collar, except
    that the craft needs no lock, rests on its `rest` point nose out (`ShipDockPorts.points_of`), passes through the hull from
    the lane's start (the lane is flown true; `test_ea_asimov.py` holds its clearance), folds its wings before it moves down
    the lane and spreads them when it is let go `bay_release_m` out, and stays in play there.
  The two share the mouth through three calls on `CapitalHangar`: `free_for_visitor(cradle)` (the cradle is free and the
  ship's own craft that it would take, aboard, waiting to launch or out, leave a berth over), `set_visitor(cradle, here, passing)` (the
  cradle is kept; while `passing` the door is open and nothing of the hangar's goes out or in) and
  `mouth_in_use(bay)` (a visitor waits while one of the hangar's craft is in the mouth). One visitor passes at a time
  (`BerthTraffic.mouth_free`).
  Berths side by side (`berth_across_m`: the Primus's, the Warlock's flank bays) give the place of the craft's middle; a visitors' one
  among them gives the point of the deck under the visitor's stern.
  **A berth for visitors alone** (Q284: the Asimov's third, and one in each of the Warlock's flank bays; `visitor` in the hardpoint's `berth_use`) names no craft, so the hangar
  neither counts it as room for its own nor sends them there (`BayBerths.is_visitors`), and the ship's own craft do not reserve it.
  `BayMouthFit` (pure) says who may use it: a craft's collision outline seen from ahead, its wings folded where it has a fold, against
  the mouth's corners (`aperture_outline`), at the height where the frame is farthest from it: 2 m to spare all round, 1 m over the
  deck, at most 37 m wide and 41 m long, so it passes the ship's own craft in their berths. The craft flies in at that height and
  hangs there, its stern over the berth's place (the cradle arm on the hall's back wall). A bigger one is refused for its size.
  A craft whose type has a berth of its own goes there first while that is free; the visitors' berth is what a queue waits for.
  A fanned bay (`berth_fan_deg`, `berth_run_m`, `berth_craft` in the hardpoint) gives each berth its own straight lane
  through the middle of the mouth's sill: `BayBerths._fan`; any other bay is read as before. With no place named, a craft
  without a lock goes to its berth, one with a lock to a collar; `bay` names its berth, a free one first (`place_named`). The player targets the collars or the bay (`ShipDock.nav`, `bay_nav`). A docking called off after the craft is among the hull's walls turns it round: it flies out along its lane and is
  let go there. `WingFoldNode` now turns the wings' hit volumes with the wings (`Ship.turn_collision`): a folded Kestrel
  rests beside another craft, which its spread hit volumes would reach.
- Tests: `tests/unit/test_ship_dock_ports.gd`, `test_ship_dock_rules.gd`, `test_bay_mouth_fit.gd`, `tests/integration/test_ship_dock.gd`,
  `test_ship_dock_visitors.gd`, `test_whitestar_collar.gd`, `test_fixed_collar_loss.gd`; the collars and a crew shuttle swept onto each, both shuttles swept down the bay's lanes, and every
  visiting craft flown to its berth past them, in
  `tools/procgen/tests/test_ea_asimov.py`.

# Architecture: Factions and capital ships, retreat and the jump run

### §22.29 A beaten capital retreats first, then jumps (Q305, Q317)

```
src/capital/capital_retreat.gd              CapitalRetreat: when a captain gives a fight up (`step`), why its ship does not open its point yet (`refusal`)
native/src/capital_brain/retreat.rs         the running: which way, the turn, the course into its own point; whether a ship is disarmed
native/src/capital_brain/stations.rs        `on_way`: a station, a wreck or a gate's arm on a straight way (`capital_way_taken`)
src/props/jump_run.gd                       JumpRun: how long a drive holds its point, and the push that takes the ship through in that time
src/props/carrier_jumps.gd                  applies the push, and shuts the point when the drive gives out
src/capital/jump_party.gd                   JumpParty: a fleet sent away, shared out over as many points as it takes
src/capital/jump_share.gd                   JumpShare: one of those points: its opener, the others' lanes, and their way in
data/capitals/capitals.json                 `retreat`: when it breaks off and opens; `jump_hold_s`: each hull's limit
```

A jump point kills whatever is in it (§19.10), and stands straight ahead of its opener's bow. So a beaten ship turns away and runs before it opens one.

- **Breaking off.** From 35 % (`hurt_share`) of the first thing it cannot lose (hull, bridge, a reactor, a magazine, fuel), a captain gives the fight up once the
  ship would be lost, at the rate it is being hurt, before it could turn, run and be through with `spare_s` to spare. Not when its target is
  being lost too, or would last less than `losing_by` (2.5) times as long, and not with nowhere to go. At 30 % hull it withdraws in any case (§22.10), and so
  does a ship whose weapons against big ships are all gone, those that serve against fighters too among them, way out or none.
- **A Shadow ship has its own rule** ([§22.27](phase-transit.md)): it never breaks off early, opens nothing, waits for none of its fighters, and never runs at `run_mps`. From 30 % hull on
  `PhaseTransit` alone takes it away, and it fades, its fighters with it.
- **Running.** Away from every hostile warship within 20 km, the nearest counting most: the bow comes round to 60 degrees off straight away by
  the shortest turn, then follows the way the ship flies, at up to `run_mps` (150). With no hostile warship near it keeps the speed it has: its fighters may
  be docking. It still keeps off other capitals (§22.28) and goes round stations and wrecks (§22.25).
- **Opening.** Asked twice a second, at the earliest `run_first_s` (20 s) after it wanted out (an ordered jump at once). It waits while: its bow is more
  than 75 degrees off straight away; it turns; another capital, a station, a wreck or a gate's arm lies where the funnel forms or on the way to it, 200 m of room
  included; it would not be through in time with the engines it has left; or it slides past the mouth. `capbrain info` and `capital_brain.focus` name the
  reason (`CapitalBrains.refused`). A ship ordered out asks all of it too, so it may wait after its captain said
  "opening a jump point". With the mouth or the way taken and no hostile warship near, it turns to the nearest heading with room
  (`CapitalRetreat.open_heading`) and opens there; it would lie beside a station for good otherwise.
  **Asteroid fields** (`JumpFields`, Q390): no point opens with its mouth, funnel or the way through it within 200 m of a field's box (`StaticRows.field_boxes`). Leaving, a ship
  turns on the spot to the nearest heading with room, and waits 25 s longer for those that go with it (they lie still within reach of its bow and stern while it turns, and get their lanes after it); in a field it flies out by the shortest way first. With an enemy near it runs, and turns only to a heading off its enemies; a raid's carrier that flees turns off a field too. Arriving (a fleet, a raid's carrier, a
  mission's ship, a ship that comes back), the point and its ships are moved together the shortest way that is clear, two lengths of the ship ahead of the mouth included. A fleet's places go with its points where one lies in a field. A station or a wreck counts only inside the funnel's own shape (`_is_funnel_taken`),
  not beside the ship. A raid's carrier asks only for a clear mouth and way and enough time, wherever the enemy is.
- **The limit.** A drive holds its own point 20 to 30 s once it is open (`jump_hold_s`, by hull, else by class). Then it closes, unless the
  bow is in the mouth and the middle will be within 3 s. A ship shut out flies on with the speed it has, whole, and looks for another way out.
- **The run.** The drive throws its ship forward along the bow, a force on the body, from rest too: through 8 s before the limit, so that the point has
  closed behind it by then. Engines lost push less. Nothing turns it off its way: its own way was clear as it opened. Computer ships, a raid's
  carrier and the player's ship (GO THROUGH) fly it alike.

  | Hull | Limit, s | Mouth from its middle, m | Push, m/s2 | Through, from rest, s | Top speed, m/s |
  |---|---|---|---|---|---|
  | Omega | 30 | 2 281 | 13.2 | 23.1 | 256 |
  | Sharlin | 30 | 2 292 | 13.3 | 23.1 | 260 |
  | Primus | 28 | 2 340 | 17.0 | 21.1 | 297 |
  | Avioki (by the formula) | 26 | 1 641 | 15.4 | 19.2 | 237 |
  | Hyperion | 25 | 1 657 | 17.9 | 18.3 | 253 |
  | Vorchan II | 22 | 1 089 | 19.4 | 15.5 | 219 |
  | White Star (by the formula) | 22 | 769 | 13.7 | 15.5 | 155 |
  | Raiders' strike carrier | 20 | 795 | 21.5 | 13.1 | 201 |

- **Far from the player.** A capital in the low-attention tier that wants out is a real body again from then until it is gone or stays
  (`CapitalInPlay.keep`, called by `CapitalBrains.withdraw`), whatever way out it takes. Parked, its body stands where it was parked while its row flies on: its point would open
  there, nothing would push the ship, and nothing would cross the mouth. Where the checks above ask about other ships, they ask where a parked one's row is.
- **Coming back** (§22.26). Whole again, turning back, or back in play, its breaking off and its run are forgotten (`CapitalBrains.stay`): it runs again only
  when it is losing anew. It is not fit while anything that could make it break off is at 35 % or below: its hull may be sound and its bridge nearly gone.
- **A friend's point** is still a way out, for a ship that can be through before the friend's drive gives out: at the speed it leaves at
  (`leave_mps`) about 25 s from the mouth, 1 km at 40 m/s, and in line with it. From farther off it takes a gate, or fights on.
- **A fleet sent away** (`CapitalBrains.leave_together`, `JumpParty`) is shared out before anybody opens. The longest hull that can opens the first point; as many more
  are opened, the next longest first, as it takes for everybody to be across the mouth 6 s before that opener's drive gives out. Each other ship, and each loose fighter or
  freighter, goes with the nearest point that has room and time for it.
  - **Room.** Lanes across the mouth keep 100 m between hulls, 50 m where the mouth is narrow, and as much from the rim; with none left, a ship goes in behind one ahead of it.
    Two openers whose funnels, or ways to them, would come within 300 m of each other do not both open (`JumpShare.meet`): the later one goes through the first's point, or waits.
  - **Holding.** The opener opens once every one of its ships can be in time, and waits 20 s for that at most (`waits_for_its_fleet`); a wreck, or a ship too far off for it, is
    not waited for. The others gather speed meanwhile, go in as soon as the funnel lets them, and the opener flies in last. The point closes behind the last of them,
    at the drive's limit in any case.
  - **Too late, or its opener lost.** A ship not in the funnel yet is taken off the point before it closes, keeps clear, and is shared out again: another point, its own, or a gate. With no way out
    it stays and asks again once there is one. A fighter or freighter no point has time for takes the gate.
- **Calling the jump** (`JumpCalls`, `CapitalBrains.calls`; Q317, Q355). A ship about to jump calls it once, by its own point or a gate, as it first wants out; a fleet that leaves
  together makes one call. Asked every 2 s while the call stands, friendly warships within 20 km go along: those on their way out already (or that wanted out and found no way), and those
  with no enemy fighter or warship within 20 km of them.
  - **Who stays.** An ally in a fight, one on hold or ordered to attack or escort another, one with a fighter more than 4 km out, a civilian, a ship that fades out, a raid's carrier.
    Freighters and loose fighters are not asked.
  - **Through a point** an ally is a guest of the caller's `JumpParty` (`seat`, `join`): a lane with room and time, or none; the point is no wider for it. An ordered caller waits
    20 s for it at most, one that runs for its life not at all. From rest that means an ally some 2 km from the mouth; one farther off must be coming already.
  - **By its own point** (Q388): with no lane for it, or the caller bound for a gate, an ally that can opens a point of its own if its drive is charged.
  - **Through a gate**, when it can open none, it asks for its own turn, if it can be there within 2 minutes (`GATE_MOST_S`). Else it stays.
  - A call taken back, a caller lost, or a point closed: the allies not in the funnel have their own minds and orders back; one that was running looks for its own way out.
  - **Missions.** Their ships neither call nor answer unless their `capitals` or `fleets` entry says `"jump_call": true`. A raid's scripted exits are as they were.
  - **The player's ship** calls too, by its own point ([§22.18](flown-capital.md)); an ally that went by a point of its own comes out behind it once its drive is charged again
    (`CapitalComeback.went_after`); through a gate only the player's fighters follow
    ([jumpgate and vortex](../world/jumpgate-and-vortex.md)).
  - **Heard** as one spoken comms line from the caller, whoever follows: the player's ship says it at once, any other when it goes (`JumpCalls.jumping`), which is
    as its own point opens or 25 s before it crosses a gate's plane (`jump_call`, `jump_call_gate`, and `jump_call_wings` for a flown carrier at a gate, in
    `data/capitals/orders.json`). `capital_brain.jump_calls` shows the calls that stand, who made them and how many follow.
- **Tests.** Rust `capital_brain::tests::breaking_off`, `stations::tests` (`on_way`, a ship running in is not led off); GUT `test_capital_retreat`, `test_jump_run`,
  `test_jump_run_rules`, `test_carrier_leave`, `test_own_jump_point`, `test_far_exits` (a strike carrier, an Omega, and a White Star with their fighters,
  15 and 40 km from the player, 1 and 6 threads), `test_fleet_jump_points` (fleets, 1 and 6 threads), `test_jump_share`, `test_jump_call` (allies, 1 and 6 threads), `test_own_jump_call` (the player's ship).
- **Known gaps.** Small craft in the way are not looked at. A hull that turns and stops sliding slowly (the Omega) often opens late, at 80 to 150 m/s. When a
  captain gives up is tuned with the balance (M10-T90).

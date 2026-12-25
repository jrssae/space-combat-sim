# Architecture: Factions and capital ships, retreat and the jump run

### §22.29 A beaten capital retreats first, then jumps (Q305, Q317)

```
src/capital/capital_retreat.gd              CapitalRetreat: when a captain gives a fight up (`step`), why its ship does not open its point yet (`refusal`)
native/src/capital_brain/retreat.rs         the running: which way, the turn, the course into its own point; whether a ship is disarmed
native/src/capital_brain/stations.rs        `on_way`: a station or a wreck on a straight way (`capital_way_taken`)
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
  does a ship whose heavy weapons are all gone, way out or none.
- **A Shadow ship has its own rule** ([§22.27](phase-transit.md)): it never breaks off early, opens nothing and does not run at `run_mps`. From 30 % hull on
  `PhaseTransit` alone takes it away, and it fades.
- **Running.** Away from every hostile warship within 20 km, the nearest counting most: the bow comes round to 60 degrees off straight away by
  the shortest turn, then follows the way the ship flies, at up to `run_mps` (150). With no hostile warship near it keeps the speed it has: its fighters may
  be docking. It still keeps off other capitals (§22.28) and goes round stations and wrecks (§22.25).
- **Opening.** Asked twice a second, at the earliest `run_first_s` (20 s) after it wanted out (an ordered jump at once). It waits while: its bow is more
  than 75 degrees off straight away; it turns; another capital, a station or a wreck lies where the funnel forms or on the way to it, 200 m of room
  included; it would not be through in time with the engines it has left; or it slides past the mouth. `capbrain info` and `capital_brain.focus` name the
  reason (`CapitalBrains.refused`). A ship ordered out asks all of it too, so it may wait after its captain said
  "opening a jump point". With the mouth or the way taken and no hostile warship near, it turns to the nearest heading with room
  (`CapitalRetreat.open_heading`) and opens there; it would lie beside a station for good otherwise. A station or a wreck counts only inside the funnel's own shape (`_is_funnel_taken`),
  not beside the ship. A raid's carrier asks only for a clear mouth and way and enough time, wherever the enemy is.
- **The limit.** A drive holds its own point 20 to 30 s once it is open (`jump_hold_s`, by hull, else by class). Then it closes, unless the
  bow is in the mouth and the middle will be within 3 s. A ship shut out flies on with the speed it has, whole, and looks for another way out.
- **The run.** The drive throws its ship forward along the bow, a force on the body, from rest too: through 8 s before the limit, so that the point has
  closed behind it by then. Engines lost push less. Nothing turns it off its way: its own way was clear as it opened. Computer ships, a raid's
  carrier and the player's ship (GO THROUGH) fly it alike.

  | Hull | Limit, s | Mouth from its middle, m | Push, m/s2 | Through, from rest, s | Top speed, m/s |
  |---|---|---|---|---|---|
  | Omega | 30 | 2 286 | 13.2 | 23.1 | 256 |
  | Sharlin | 30 | 2 293 | 13.3 | 23.1 | 260 |
  | Primus | 28 | 2 340 | 16.9 | 21.1 | 297 |
  | Avioki | 26 | 1 641 | 14.1 | 19.7 | 211 |
  | Hyperion | 25 | 1 652 | 17.9 | 18.3 | 253 |
  | Vorchan II | 22 | 1 089 | 19.4 | 15.5 | 219 |
  | White Star (by the formula) | 22 | 768 | 13.7 | 15.5 | 155 |
  | Raiders' strike carrier | 20 | 795 | 21.5 | 13.1 | 201 |

- **Far from the player.** A capital in the low-attention tier that wants out is a real body again from then until it is gone or stays
  (`CapitalBrains._bring_into_play`), whatever way out it takes. Parked, its body stands where it was parked while its row flies on: its point would open
  there, nothing would push the ship, and nothing would cross the mouth. Where the checks above ask about other ships, they ask where a parked one's row is.
- **Coming back** (§22.26). Whole again, turning back, or back in play, its breaking off and its run are forgotten (`CapitalBrains.stay`): it runs again only
  when it is losing anew. It is not fit while anything that could make it break off is at 35 % or below: its hull may be sound and its bridge nearly gone.
- **A friend's point** is still a way out, for a ship that can be through before the friend's drive gives out: at its approach speed
  (`approach_mps`) about 25 s from the mouth, 1 km at 40 m/s, and in line with it. From farther off it takes a gate, or fights on.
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
- **Waits for M10-T206** (a ship calls its jump to its allies, who form up and follow): the call that gives friends without a drive time to be near and in
  line, and the player's wings the same before the ship's own point. Until then the player's fighters are called up as the point opens; those in
  their places in time go along, the others stay behind unhurt, clear of the mouth, and take up the orders they had.
- **Tests.** Rust `capital_brain::tests::breaking_off`, `stations::tests` (`on_way`, a ship running in is not led off); GUT `test_capital_retreat`, `test_jump_run`,
  `test_jump_run_rules`, `test_carrier_leave`, `test_own_jump_point`, `test_far_exits` (a strike carrier, an Omega, and a White Star with their fighters,
  15 and 40 km from the player, 1 and 6 threads), `test_fleet_jump_points` (fleets, 1 and 6 threads), `test_jump_share`.
- **Known gaps.** Small craft in the way are not looked at. A hull that turns and stops sliding slowly (the Omega) often opens late, at 80 to 150 m/s. When a
  captain gives up is tuned with the balance (M10-T90).

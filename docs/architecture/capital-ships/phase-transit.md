# Architecture: Factions and capital ships, fading in and out

Part of [Factions and capital ships](../capital-ships.md): how a Shadow ship leaves normal space and comes into it, with no jump point and no gate (Q223).

### §22.27 Fading in and out (Q223, Q305)

```
src/capital/phase_transit.gd             PhaseTransit: the retreat, the fade out, the fade in; a child of World, made on first use
src/capital/phase_fighters.gd            PhaseFighters, its child: the fighters that fade with their ship, and those left without one
src/capital/leave_at_once.gd             LeaveAtOnce: a ship that waits for none of its craft as it leaves
src/capital/own_fade.gd                  OwnFade: the player's own ship fades out and comes back ([flown capital](flown-capital.md))
src/capital/capital_withdraw.gd          the way out `fade` (`VIA_FADE`) of a hull that fades, before any other
src/capital/capital_brains.gd            `wants_out`, `stay`: an order taken back in time keeps the ship, as does its healing in time
src/capital/capital_comeback.gd          a healed one appears behind the ally that fights ([§22.26](healing.md))
src/rendering/shadow_skin_material.gd    `set_phase`: the skin's ripples and wisps
data/capitals/capitals.json              `phase_transit`: the times and limits below
```

- **Which hulls.** Those whose loadout says `"jump": "shimmer"` (`CapitalData.fades`).
- **When.** A beaten ship (the brain's withdraw), an ordered jump (`Jump out` on an ally's ring), a beaten one healed above half that comes back, and an
  arrival (`PhaseTransit.arrive(ship)`, called right after the ship is spawned where it is to appear), a fleet's too (`FleetSpawner.FADE`).
- **It waits for none of its fighters** (Q514, `LeaveAtOnce`), whoever sends it: its captain, an order, a mission, or the player. Nobody is called up or home,
  and one at its skin holds nothing up. It sends out no more, and those out keep their orders until the fade begins.
- **It gets away first.** Its helm steers straight away from the nearest hostile capital within 20 km. The fade begins once it moves away from that
  ship at 35 m/s (`away_mps`; its helm levels off at 39 on the way out), at the latest after 25 s (`retreat_most_s`); with none near, at once. In shock it waits for the shock's end. Until then an
  order taken back keeps it; the fade itself cannot be stopped.
- **Those near it fade with it** (`PhaseFighters.go_with`): within 1 500 m (`fighters_near_m`) as the fade begins, in step with it, holding their fire, and
  as untouchable as it is from the same moment on, one on its way through the skin too. Then they are aboard, and come back with it. One shot down on the way is whole again for its hull's next life. While it fades nobody leaves or enters it.
- **Those without a ship** (too far off, or their ship destroyed) fight on by themselves. Once no enemy that can fight has been within 10 km
  (`alone_foe_m`) for 10 s (`alone_calm_s`) each fades away: gone, not lost, and not counted as left behind. Fighters a mission or a fleet flies with no carrier of theirs stay.
- **The fade** takes 3 s either way (`out_s`, `in_s`), from whole (phase 1) to 0.15 (`gone_phase`), where the last wisps are dropped.
- **It holds its fire** from the first ripple, and after an arrival until it is whole.
- **It can be hit until it is half faded** (`covered_phase` 0.5: 1.8 s into the fade out, 1.2 s into the fade in). Beyond that it is a sheltered row
  (`SimCore.set_sheltered`) with no collision layer: no shot, beam, ram or blast lands, nobody holds it as a target and no radar shows it.
- **A fading ship is never parked in the low-attention tier**, whose batches cannot fade.
- **Destroyed on the way**, it dies as ever.
- **Not built:** a sound.
- **The player's own** goes by the same rules, from FADE TO HYPERSPACE in the comms menu's "Your ship", and is back where it went a moment later.
- **Tests.** `test_phase_transit`, `test_shadow_fighters`, `test_own_fade`.
- **Console.** `capital fade <out|in>`, provider field `capital.fade`.

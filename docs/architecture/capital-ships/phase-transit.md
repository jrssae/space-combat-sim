# Architecture: Factions and capital ships, fading in and out

Part of [Factions and capital ships](../capital-ships.md): how a Shadow ship leaves normal space and comes into it, with no jump point and no gate (Q223).

### §22.27 Fading in and out (Q223, Q305)

```
src/capital/phase_transit.gd             PhaseTransit: the retreat, the fade out, the fade in; a child of World, made on first use
src/capital/capital_withdraw.gd          the way out `fade` (`VIA_FADE`) of a hull that fades, before any other
src/capital/capital_brains.gd            `wants_out`, `stay`: an order taken back in time keeps the ship, as does its healing in time
src/capital/capital_comeback.gd          a healed one appears behind the ally that fights ([§22.26](healing.md))
src/rendering/shadow_skin_material.gd    `set_phase`: the skin's ripples and wisps
data/capitals/capitals.json              `phase_transit`: the times and limits below
```

- **Which hulls.** Those whose loadout says `"jump": "shimmer"` (`CapitalData.fades`).
- **When.** A beaten ship (the brain's withdraw), an ordered jump (`Jump out` on an ally's ring), a beaten one healed above half that comes back, and an
  arrival (`PhaseTransit.arrive(ship)`, called right after the ship is spawned where it is to appear). A fleet's arrival does not use it yet.
- **It gets away first.** Its helm steers straight away from the nearest hostile capital within 20 km. The fade begins once it moves away from that
  ship at 40 m/s (`away_mps`), at the latest after 25 s (`retreat_most_s`); with none near, at once. In shock it waits for the shock's end. Until then an
  order taken back keeps it; the fade itself cannot be stopped.
- **The fade** takes 3 s either way (`out_s`, `in_s`), from whole (phase 1) to 0.15 (`gone_phase`), where the last wisps are dropped.
- **It holds its fire** from the first ripple, and after an arrival until it is whole.
- **It can be hit until it is half faded** (`covered_phase` 0.5: 1.8 s into the fade out, 1.2 s into the fade in). Beyond that it is a sheltered row
  (`SimCore.set_sheltered`) with no collision layer: no shot, beam, ram or blast lands, nobody holds it as a target and no radar shows it.
- **A fading ship is never parked in the low-attention tier**, whose batches cannot fade.
- **Destroyed on the way**, it dies as ever.
- **Not built:** its fighters going with it (M10-T41), a sound, and the player's own battlecrab leaving by the menu.
- **Console.** `capital fade <out|in>`, provider field `capital.fade`.

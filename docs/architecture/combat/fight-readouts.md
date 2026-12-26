### 15.17 What the HUD tells you in a fight

Part of [architecture.md](../../architecture.md); the HUD itself is in [combat.md](../combat.md) §15.9.

```
src/combat/ship_life.gd            ShipLife: what is left on the shortest way to lose a ship
```

- **One hull bar, honest.** Every hull bar shows `ShipLife.share`: the least of what is left of the hull's points and of each section
  whose loss ends the ship (`ShipLife.ways_of_ship`, `ways_of_station`): the bridge, each reactor, each magazine and fuel section. A
  hit on any other part, a gun, an engine or a bay, moves it only by what the hull loses. A hull without sections has its points alone.
  - While a part and not the hull sets the bar, its name stands beside it (`REACTOR`, `BRIDGE`, `MAGAZINE`, `FUEL`): right of the bar
    under a ship, under the bar on the cockpit's target screen, inside the pilot's own bar there, in the caption of the own bar in the
    chase view, and as the row's label in the target menu.
  - The shares are of each one's own points. A reactor shuts its ship down at a tenth of them, and the hull makes it a hulk below a
    tenth, so the bar is red and short, not empty, at that moment.
  - The pale part that heals by itself (`ShipLife.healable`) reaches as far as the part that sets the bar comes back.
  - `ShipLife.of(body)` is the one rule for every bar: the target's box, screen and menu, the pilot's own, a mission's protected ship
    and the low-hull warning. `SinkingClock` reads the same ways. The AI and the missions' facts still go by the hull's points.

**Tests.** `test_ship_life` (the rule, the words), `test_capital_subsystem_targeting` (an Omega's reactor), `test_hud_text_overlap`.

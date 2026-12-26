# Architecture: Factions and capital ships, a fighter's missiles

### §22.32 Missiles under a fighter's wings (Q256, Q257)

```
native/src/capital_gun_kernels/racks.rs   the racks: the trigger, the brain's seeded choice, the station a round leaves from; engine-free;
                                          Rust tests in capital_gun_kernels/tests/racked.rs
native/src/missile_racks.rs               their shell on ScsCapitalGuns, stepped right after the capitals' launchers
src/capital/missile_racks.gd              MissileRacks (`CapitalGuns.racks`): ships join and leave, the step's launches handed out
src/weapons/missile_rack.gd               MissileRack (a child of the ship): the rounds drawn, the weapon switch, the console
tools/procgen/parts/thunderbolt_missile.py   the round's model
```

- **Who has them.** A `ShipSpec` with a `missile_weapon` on a hull whose hardpoints list `missile_stations`: the Thunderbolt, six `ea_missile`.
- **A capital's missile.** The rounds join the list the capitals' launchers fill (§22.7), so guidance, hits, warheads and interceptors are the same.
- **The pilot.** `MissileRack.take` reads the `CombatCommand` before the guns do. The weapon switch goes on to the missiles after the linked guns and
  passes them by when none is left. A press of the trigger sends one at the selected target (none: straight ahead), 2 s apart at least; the guns
  stay quiet meanwhile, and after the last one until the trigger is let go. The HUD's charge line counts them.
- **Drawn.** One multimesh, a round at each station still full, gone beyond 500 m.
- **Full again.** Only as a new ship (`Combatant.rearm`): a respawn, one out of the pool; the console's `missiles refill` for a test. A repair in a dock brings none (Q486).
- **A brain's ship** weighs a launch every 2 s at its brain's target: 700 to 3 500 m off, within 25 deg of the bow, locked, no friend in the way,
  none of its own still flying. A seeded draw then takes 10 to 35 % of those chances, each ship its own share. The same with any number of threads.
- **Known gaps.** A ship in the low-attention tier launches none and keeps them. No sound at a launch: no missile in the game has one yet.
- **Tests.** Rust `racked.rs`; GUT `test_missile_racks` (all six, empty, the switch, the dock, the HUD, interceptors), `test_missile_rack_threads`.

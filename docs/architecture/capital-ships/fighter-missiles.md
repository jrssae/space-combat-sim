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
  stay quiet meanwhile, and after the last one until the trigger is let go. The HUD's charge line counts them, and its mark stands on a
  target in range ([fight readouts](../combat/fight-readouts.md)).
- **Drawn.** One multimesh, a round at each station still full, gone beyond 500 m.
- **In flight** (`src/weapons/missile_shape.gd`; every guided round, a big ship's too). A weapon with a `plume_color` is drawn as a small finned body, lit by
  the star, and its rocket's plume (`missile_plume.gdshader`): a glow at the nozzle that always faces the eye, a flame and a trail that fades over `trail_m`.
  `plume_color` is a rocket's yellow orange, every people's alike. The body keeps its true size in every view; the glow is never smaller than 5 px in radius on a
  screen 1080 lines high (`least_px`). The trail is no longer than the way flown, so it grows out of the tube. Body and plume are two surfaces of one mesh:
  `BoltMesh` draws all rounds of a look with one multimesh and does nothing a round a frame. Under TAA and FSR 2 a slot's round is told by its id
  (`BoltSlotQuarantine.filter_guided`), since it turns. The plume lasts as long as the round's row: a strike or an
  interceptor ends it in the same tick, else `lifetime_s`, which is longer than the way to `turret_range_m` takes.
- **The strike.** `DestructionDirector.draw_blast` draws the warhead's blast. Its row in `capitals.json` has a `least_px`, the fireball's radius on a screen 1080 lines high
  that it never goes below (missile 14, torpedo 22.5, its rim ragged), so it shows at every range a round strikes at, up to 15 km from the eye (`ExplosionPool.keep_seen`); its light, bits and
  damage keep their true size. A round shot down goes up at 0.7 of that and does no damage. `test_warhead_strikes`.
- **What it flies at.** A ship's middle, or where that is open space, as in a Hyperion's truss, the skin nearest it (`launchers::mark_on`): a round would fly through the gap and on.
- **Full again.** By docking, the player's and a brain's alike, one rule for all (`MissileRack.docked`): Babylon 5's repair, a carrier's cradle (`CarrierPads.put_away`), a ship's
  collar or berth (`ShipDock`). Passing near does nothing. Craft that land in a hangar go back to the pool, and one out of the pool is a new ship (`Combatant.rearm`), as
  after a respawn. The console's `missiles refill` does the same. A capital ship's own tubes never fill again (Q486, [§22.7](weapons.md)).
- **A brain's ship** weighs a launch every 2 s at its brain's target: 700 to 3 500 m off, within 25 deg of the bow, locked, no friend in the way,
  none of its own still flying. A seeded draw then takes 10 to 35 % of those chances, each ship its own share. The same with any number of threads.
- **Known gaps.** A ship in the low-attention tier launches none and keeps them.
- **Tests.** Rust `racked.rs`; GUT `test_missile_racks` (all six, empty, the switch, the dock, the HUD, interceptors),
  `test_missile_shape` (every guided weapon has a plume and is drawn until its end), `test_missile_plume_gpu` (seen from behind, the side and ahead out to its
  range; needs a window), `test_missile_docking` (Babylon 5, a berth, a pad, a recall), `test_missile_rack_threads`.

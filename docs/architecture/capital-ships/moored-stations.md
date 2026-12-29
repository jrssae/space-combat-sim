# Architecture: Factions and capital ships, stations built as capitals

### §22.35 A station on the capital framework

```
src/capital/mooring.gd            Mooring: ties a hull whose loadout says `moored` to the World's anchor, and hands the core its berths
native/src/keep_clear.rs          the berths no shot of the station's own crosses: which a ship is in or docking at, and does a line pass through one
native/src/turret_rows.rs         `set_post`: the station joins the defense grid's weapons-free latch
native/src/capital_targets.rs     `free_against`: a station's mounts take only targets of a side the latch frees
data/capitals/loadouts.json       a hull's `moored` and `berths`
```

A station can be a hull of the capital framework: built, painted, hit, repaired and lit as any `CapitalShip`, with the capitals' weapons on
its mounts. `Station` stays Babylon 5's own class. The first is the Narn Jadul station (`narn_jadul`).

- **Moored.** With `"moored": true` in its loadout entry, `CapitalAssembly` gives the hull a `Mooring`: the body is frozen and anchored to the
  World (it moves with the anchor, as Babylon 5 does), has no brain, no helm and no drive, ignores `set_course`, is never far-ticked
  (`tier_exempt`), and its `Targetable` is a station's, so radar, docking rules and other captains' detours (§22.25) treat it as one.
- **Never first.** Its guns are the capital mounts' (range, arcs, target choice, beams) but use the defense grid's latch: a side becomes a
  target from its first hit on the station, or on a friend within reach of its longest gun, and stays one. Babylon 5's grid and a moored hull in the same
  World share that latch, as they share `ScsSimCore`; not the grid's switch, which stands down Babylon 5's guns alone while no threat is near it.
- **Berths.** Each entry of `berths` is a block where a ship docks: `at` (the block's middle in the hull's frame, m), `out` (the way
  it lies), `up`, and `half_m` (half its length along `out`, half its width, half its height). While a ship is docked, no mount fires a shot, beam or missile
  whose path crosses that block; an empty berth is free to fire through, so it is no shelter. A ship on its way in counts already, so that no
  shot meets it at the last moment: one at 150 m/s or less against the station whose hull, on its way, comes within 50 m of the block in the
  next 30 s, far longer than a gun's shot flies (3 s). A fighter counts too; a ship of a side the guns are free against never does, wherever it is.
  `Mooring.closed_berths()` says how many are closed. This comes on top of the capitals' own rule: no shot through the own hull.
- **Turning parts and doors** work as any capital's: a station's ring is a `CapitalRotor` (`io_transfer_station`) that its `Mooring` turns, as it has no flight step,
  and the small lights on it turn with it (`CapitalRotor.tip_lights`). A bay whose berths are not in use yet says `takes_craft: false` in
  `carrier_launch.hulls`: it gets no hangar, and `capital doors` works its door.
- **Flown round.** A pilot whose way leads into a station goes round it as round any big hull, by the shorter way and on one side until it is past
  (`kernels/round.rs`, [pilot kernels](../native-core/pilot-kernels.md) "Round a big hull"); a way that leads through a ring or into an open bay is not turned.
- **Raided.** Fighters attack a station when they are sent at it (`objective`) or free to attack at will with no ship to fight; an escort stays with its
  ship. A run aims at a grid mount of the station it is sent at, else at its nearest skin.
- **Beaten.** Without its bridge or reactor's power it winds down where it is and stays as a dark hulk (`CapitalShip.advance_hulk`); it does not fall apart in stages.
- **Console.** `capital spawn <type>` puts one ahead of the player, and `capital focus`, `sections`, `damage` and `lights` work on it; `state capital` has
  `free_against`, the sides its guns are free against.
- **Tests.** Rust `keep_clear`, `capital_gun_kernels::tests::berths`, `beam_kernels::tests`, `grid_kernels::tests`; GUT `test_moored_hull` and the stations' own.

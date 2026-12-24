# Architecture: Factions and capital ships, stealth

Part of [Factions and capital ships](../capital-ships.md): who has the lock on a Minbari ship, and what its enemies hear of it. The rule as settled is in
[the design](design.md) (D12.11, Minbari stealth).

### §22.24 The lock on stealthy ships (Q298)

```
native/src/stealth.rs            the rule, engine-free: a ship's level, who has the lock, the locks a side shares, what is heard
native/src/sim_core/stealth.rs   ScsSimCore's methods: the levels by body, the tick's step, the readouts
native/src/rows.rs               `Rows::stealth`: the level per row, the lock distances, the shared locks (`Stealth`, `Lock`)
src/combat/stealth.gd            Stealth: the hulls' levels, the core's rules, what the game asks (`lock_state`, `spotted`, `reach_to`)
src/combat/stealth_console.gd    the `stealth` provider and command
data/capitals/capitals.json      `stealth`: hulls, distances, hold time
```

- **Levels.** 0: none. 1, `SHARED` (the Sharlin): locked from 6 km by a warship and 3 km by a fighter, the lock shared by its enemies. 2, `SMALL` (the
  Nial, the Flyer): 3 km and 1.2 km, each ship for itself. By hull, whoever flies it: `Targetable.set_stealth` at assembly and again when a ship
  comes back from the pool. No Shadow, Vorlon or White Star hull has any.
- **On the rows.** Once a sync has built its rows, near and far, each stealthy ship's level goes to its row by body id. With no stealthy
  ship the column is empty and every test ends at its first line. The AI job reads it from its frozen copy, as the rest.
- **The test:** `stealth::locks(rows, r, j)`, asked only after the caller's own test for an enemy. True for a ship with no stealth, for a disabled one and a
  hulk; else within row `r`'s own distance, center to center, or because its side holds the shared lock. A capital, a station and any hull with a
  radius above 50 m look from the warship's distance, everyone else from the fighter's.
- **The shared lock** (`Locks::step`, on the main thread right after the tick's first sync, `SimCore._sync_in`). Every 15th tick each stealthy ship of level 1
  is held against every working ship with a marker of its own. One in its own range and itself hostile to the target gives the lock to its side and to every
  side that calls it a friend and is hostile to the target as well; a neutral friend gives nothing. The giver stays the giver while it still
  has the target in range; then the nearest takes over, ties to the lower body id. With no one left the side keeps the lock for `hold_s`, counted in
  sim ticks from the last look, with no giver. The target gone, disabled or parked, it ends that tick.
- **The relations** are the turrets' table; the step brings it up to date, since a battle without turrets has no one else to.
- **Silent.** To a ship hostile to it, a stealthy ship broadcasts nothing (`reach_to`: 0), and once that ship has the lock just enough to name it (1 m, so
  never past the sensors). That covers the radar, an AI ship's selection, the brains' broadcasts (native and `ContactScan.broadcasts_for`), the
  target lists and picks (`TargetScan`, `TierTargets`, `Targetable.broadcast_to`), the choice of a part and the far marks
  (`CapitalContacts`): past the sensors such a ship is not there; nearer it is an unknown contact until 5 km or a lock. Friends and neutrals
  hear it as ever.
- **Readouts for the HUD.** `Stealth.lock_state(own body, target marker)`: needed, locked, the giver's body (the ship's own, a friend's, 0 while the lock only
  lasts out its time), and whether this ship is a giver. `Stealth.spotted(body)`: no stealth, hidden, spotted.
- **Not built yet:** no weapon and no brain asks for the lock before it shoots; `missile_home_m` and `close_share` wait in the data for them.

**Not yet confirmed by the maintainer** (built as suggested): a lock names the ship; stations, freighters and big hulls lock at the warship's distance; a
disabled Minbari ship loses its stealth.

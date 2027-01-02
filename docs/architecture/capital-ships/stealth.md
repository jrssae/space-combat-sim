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
- **The relations** are the turrets' hold of the core's table; the step brings it up to date, since a battle without turrets has no one else to.
- **Silent.** To a ship hostile to it, a stealthy ship broadcasts nothing (`reach_to`: 0), and once that ship has the lock just enough to name it (1 m, so
  never past the sensors). That covers the radar, an AI ship's selection, the brains' broadcasts (native and `ContactScan.broadcasts_for`), the
  target lists and picks (`TargetScan`, `TierTargets`, `Targetable.broadcast_to`), the choice of a part and the far marks
  (`CapitalContacts`): past the sensors such a ship is not there; nearer it is an unknown contact until 5 km (10 from a capital the player flies) or a lock.
  The distances of the lock do not grow with that.
  One exception: a raider knows where the ship is it was sent at (`Tick::far_named`); it selects or shoots at nothing else it cannot hear.
  Every other enemy warship is silent by the same code (`QUIET`) with no lock needed, and is told from 7.5 km ([§15.17](../combat/fight-readouts.md)); so is a
  disabled stealthy one. Friends
  hear it as ever, a people that is neither no farther than the sensors see (`STRANGER_M`).
- **Readouts for the HUD.** `Stealth.lock_state(own body, target marker)`: needed, locked, the giver's body (the ship's own, a friend's, 0 while the lock only
  lasts out its time), and whether a friend has it only through this ship: a warship, fighter or station in play within 20 km of the target (`USED_M`) that is
  not near enough for a lock of its own. `Stealth.spotted(body)`: no stealth, hidden, spotted.
- **Who asks before it aims.** Everything that fires at a ship: the capitals' guns, launchers (`capital_gun_kernels`, near and in the far tier's rolls) and beams
  (`beam_kernels::takes`), the turrets (`turret_kernels::pick`, and `hides` in the turrets' step), the stations' grid (but a mount told its one target), and a
  fighter's trigger (`Brain::is_out_of_lock`, which the tier's fire obeys too). A computer-flown ship keeps a target it has no lock on, flies at it and holds
  its fire. A beam that is on when the lock goes runs out its time. Mines, point defense and rams need none.
- **By eye.** The player's guns fire without a lock, but nothing helps them: a barrel with a swing or a crossing line lies as with nothing selected, and
  the HUD shows no lead, closing speed or part; the auto-track rests and no part can be chosen (`TargetReadout.lock`, `TargetingController.selected_capital`). The
  part picked before is held for when the lock is back. `hides` spares a friend's ship, which a pilot may select too.
- **Guided rounds** (`guides`) home while the ship that fired them or its side has the lock, or once within `missile_home_m` (1 km) of the hull's bounding
  sphere. Else they fly straight on and keep their target, so a lock found again in flight turns them. A pilot's launch without a lock leaves along
  the bow.
- **The stand-off** (`stand_off_m`, in `Tuning::stand_range_m`, which the approach, the fight and the move for a clear shot all ask). A capital that needs its own
  lock comes to `close_share` (0.9) of its lock distance when its guns' range is longer: 5.4 km from the Sharlin. Only the ship its side has the lock from
  stays there; the others fight from their own range on its lock. Were all to go back out, they would lose the lock and return, over and over. Once the giver
  is gone the rest come at once. Without a lock it has no part of the target to aim at.

**On the HUD** (`HudLockNote`, fed by `HudFeed`). A target without a lock has its box in dashes and `NO LOCK` where its closing speed was, on the label, the cockpit's
panel, the target menu's preview and the overlay; a flown capital's `MY TARGET` row says it too, in amber, and `AUTO-TRACK` and its lamp go out. Its name or `UNKNOWN`,
range, hull bar and wireframe stay. A lock that is not only the pilot's own names its giver beside the faction and on the panel: `LOCK: ALPHA 2`, or `YOU GIVE THE
LOCK` while a friend has it only through the pilot, so never to one who flies alone or whose wings are all aboard. A small ship's lock is each pilot's own and names no one. A lock just lost stays on the HUD for 0.3 s, or a Nial on the edge of its
distance would flicker; the guns lose it at once. The pilot's own stealthy ship reads `HIDDEN` or, in amber, `SPOTTED` after `HULL`; on the cockpit's screen that
is in the top row, clear of the altitude.

**Confirmed by the maintainer (Q309):** a lock names the ship; stations, freighters and big hulls lock at the warship's distance; a disabled Minbari ship loses its
stealth.

**Tests.** Rust `stealth::tests`, and a `stealth` module or test beside the guns, beams, turrets, grid, fighters' flight and capital brain; GUT `test_stealth_rows`,
`test_stealth_ships` (who has the lock, what is heard), `test_stealth_fights` (an Omega closes and fires, near and far; a scout's lock; a pilot by eye),
`test_stealth_threads` (1 and 6 threads and `delayed` alike); the HUD in `test_hud_lock` (every text and state) and `test_hud_stealth` (a live Nial and Sharlin from
a Starfury and an Omega, the player's own Nial).

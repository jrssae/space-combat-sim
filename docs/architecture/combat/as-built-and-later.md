# Architecture: Combat, as built and later

Part of [Combat](../combat.md): the M2 as-built deviations, the seams M2 left and the post-M2 additions (§15.14b to §15.16).

### §15.14b As built (M2 deviations from §15.1-§15.13)

Details per task are in the as-built notes of `docs/milestones/m2-combat-sandbox.md`. The ones that change the design above:

- `ShipAssembly` wires hardpoint-dependent components on the ship's `ready` signal; console ownership is opt-in
  (`Ship.console_owner`, `ShipConsole.register` flags).
- Guns can converge: `WeaponSpec.convergence_range_m` (0 = parallel). The raider's plasma converges at 700 m; the AI's fire gate is also
  capped by a miss distance (`RaiderTactics.fire_miss_m`).
- Kills count every raider destroyed (the console's `kill` has no shooter). The wave carries on across the player's death.
- The sandbox is the default scenario; free flight has no pool, waves or activity. `Main.scenario_path`, `waves_auto_start` and
  `raider_pool_size` are test overrides.
- `ShipPool` keeps the `spawn` command; `AudioDirector` is `World/Audio` (a `Node3D`); the debris pool and the explosion are built in
  code (no `.tscn` for the chunk); the `scenario` command reloads the scene and the console queue survives it.
- `HudLayout` is pure and agrees with `Camera3D.unproject_position`; the radar sphere is tilted (`RadarModel.TILT_RAD`).
- Sound: manifest `kind` `audio`; engine hum is a child of each ship.

### §15.15 Seams M2 leaves for later

| Seam | Task | Avoids later |
|---|---|---|
| `PilotBrain` / `Perception` / `PilotSteering` / `AiPilotDriver`; brains write only commands | T07 | M3 rewriting how AI ships are driven |
| `InterceptMath` shared by HUD and AI | T01 | Two lead solutions that disagree |
| `Factions` as the one relation query | T01 | Hunting faction string compares when M3/M10 add factions |
| `Combatant` + `ShipAssembly` build player and AI ships the same way | T02 | Special-casing allies, wingmen, the Thunderbolt |
| Hardpoints `chunks[]` via `core/chunks.py` | T04 | Per-asset debris code for every later ship |
| Pools filled at scenario load | T05 | Spawn hitches when missions spawn ships (M5) |
| `ControlProfile` | T11 | HOTAS / keyboard+mouse / menu remapping starting from scratch |


### §15.16 Post-M2 additions

- **Destructible nav buoys.** `NavBuoy` carries a `Damageable` built from its `hardpoints.json` collision list (`Hardpoints.load_collision_only`, a
  prop has no pods or muzzles) with 60 hull points, neutral to every faction but `hit_by_anyone` (`Damageable.can_be_hit_by`: a bolt of its own
  faction still passes). `DestructionDirector.watch_buoy` blows it up (explosion, generic shards, explosion sound) and `NavBuoy.set_destroyed`
  hides and disables it without freeing it (D22); `Main.respawn` restores every buoy.
- **Newtonian invariant.** Every ship, the player's and the AI's, goes through the one `FlightModel`, which only produces nozzle forces and torques.
  Turning (sticks, assist, auto-track, brake-facing) is torque only, so the velocity changes only when pod or RCS nozzles fire (the brake is nozzles
  firing). The only writes to `linear_velocity` in `src/` are pool spawn / release, `reset_to` (respawn) and the 9 999 m/s ceiling clamp.
  Tests: `test_flight_model::test_turning_alone_never_produces_a_net_force`, `test_speed_and_autotrack` (a 180 degree auto-track turn at 250 m/s
  leaves the velocity unchanged to 0.01 m/s).

### §15.19 The player's standing

`Factions` says how the peoples stand to each other; `PlayerStanding` says how each of them stands to the player himself: neutral, warned or
hostile. It is one node per flight (`GameServices.standing`), on in free flight, in a mission only once it asks
(`MissionApi.set_player_standing`), and it ends with the flight.

- **Hostile is a relation.** When somebody turns on him the player gets a side of his own, `player_side` (`FactionTable.stand_apart`): the relations
  and profile of his people, but hostile to whoever `turn_on` names. Every reader of `Factions` follows (radar, target box, brains, turrets, beams,
  mines, station), the core through the matrices it builds again when the table's `revision` grows. A Narn hostile to him leaves other Earth ships
  alone. `PlayerSide` moves his ship, his wing and his carrier's craft over; data kept per people is read through `Factions.people`.
- **What counts** is `StandingRule`'s (pure, `data/standing.json`): attacks by side, accidents by ship. `Damageable.watcher` tells of every hit by
  his ship; `StandingShots` knows for each shot what he had selected when it left (`HitInfo.shot`, `CapitalGuns.trigger_shot`). A shot it does not
  know came from a turret that fires by itself and does not count; rams never do.
- **What follows:** the ship's side and its friends by the table in force turn. With the Earth Alliance among them he is a renegade: his wing says so
  and leaves, Earth capitals take no orders, Babylon 5's grid and fighters attack and its docks are closed to him, and he starts again out of its reach.
- **Another ship in the same body** (`ShipPool.renewed`: a pooled craft, a raid's carrier, a destroyed raider off a Drakh carrier's racks) has
  nothing against him: his hits, accidents and its calls for help are forgotten.
- **Fights that are not his** are `StandingFights`' (pure): once a fight, one call from each side. It asks by sides (`SideShips`): a relation once for two
  sides, and the first pair in reach is a fight, so the look does not grow with the square of the ships. The lines are `data/standing_calls.json`. One that says
  he was warned (`"after": "warning"`) only comes once he has heard a warning of that side, or about that ship. One with an `if` (`StandingCalls.FACTS`)
  only comes while that is true of the ship that says it: it has no gun, its hull is low, it can still move.
- **Fights of his kin**, the people of the ship he flies: they tell him to join in or get clear, against enemies he shares too, Babylon 5 among them
  for Earth. His first hit on the selected enemy makes him their `ally` (`FactionTable.befriend`: friendly to `player_side`) while the fight goes on, and
  that enemy hostile with no warning. Orders, docks and jumps go by his own people (`Factions.people`). Raiders chase him off; Vorlons, Shadows
  and Drakh have no kin (`PlayerStanding.NO_KIN`), nor has a ship with no weapon.
- **Civilians under fire** in hearing call for help (`StandingMaydays`, pure; `mayday_*` in the data). A civilian ship is rude or frightened by the
  seed and its name (`StandingCalls.mood_of`), in every call.

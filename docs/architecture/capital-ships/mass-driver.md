# Architecture: The mass driver

Part of [Factions and capital ships](../capital-ships.md).

### 22.36 A Primus throws rocks at planets

`centauri_primus_driver` carries a mass driver under its bow: two drums of eight lamps, a cradle with a rock, and rails. It fires at planets
and moons only. Numbers: `mass_driver` in `data/capitals/capitals.json`. In sim time throughout, so a pause holds it.

| Code | What |
|---|---|
| `src/capital/mass_driver_rules.gd` | the numbers and the arithmetic, pure |
| `src/capital/mass_driver.gd` | one ship's driver: rock, chase, loading, why it waits |
| `src/capital/mass_drivers.gd` | every driver and every rock under way, a child of `World`; ticks after the ram resolver |
| `src/capital/mass_driver_rock.gd` | a rock's flight and picture |
| `src/capital/mass_driver_look.gd` | lamps, their light, the flash, the rock on the ship |
| `src/world/planet_hits.gd`, `assets/shaders/scaled_planet.gdshader` | the fire where a rock struck |
| `src/capital/mass_driver_console.gd` | provider `mass_driver`, command `driver` |

- **The shot.** The trigger (a press is enough) begins the chase: five of a drum's eight lamps run round, turn after turn in 1.4, 1.0, 0.7,
  0.5, and 0.4 s. All sixteen burn at 3.7 s, and at 4 s the rock leaves in a flash. No lamp blinks more than 2.5 times a second. Shot to shot
  takes 20 s, the chase in it.
- **What it fires at.** The nearest planet or moon the bow's line meets at least 1.5 degrees inside its rim, at most 30,000 km away. No
  aiming help. The shot goes up to 1 degree off, evenly over the cone, by a hash of the session's seed, the ship's name and the shot's number,
  so two ships never land alike and a replay lands the same.
- **What keeps it from firing** (`MassDriver.Wait`, the HUD's MASS DRIVER row says which): no planet ahead, no rock, shot off, no power, a ship
  that is no enemy within 100 m of the line over the first 20 km, a craft on the docking bay's lane. Any of these during the chase breaks it
  off: the lamps wind down in 1 s and the rock stays.
- **Loading: only in an asteroid field.** The ship comes with one rock. The next is pulled in along the rails in 15 s, and sets off only while
  the ship is in a field. **The rule:** its middle is inside a field's box (`StaticRows.field_boxes()`, what every `AsteroidBelt` lists) or
  within 3 km of it (`field_near_m`). A rock already on the rails comes in wherever the ship goes. With no field, the HUD says to fly into one
  and the lamps stay dark.
- **The flight.** 600 m/s, then 3 km/s2 all the way: 26 s for 1,000 km, 51 s for 4,000, 123 s from Babylon 5 down to Epsilon III. A rock's
  place is worked out from the time since the shot, relative to the planet's middle in 64 bits: it leaves with the ship's motion and ends on
  the ground where its line met it. No rebase, boost or tick length moves it. Past 45 km a point of light stands for it.
- **What is in its way** is crushed as in a ram with 190,000 t (`RamResolver.strike_with`), over the first 200 km, for the thrower's account.
  It passes through asteroids, and through ships in the low-attention tier, which have no hull rows.
- **On the ground** it burns for 12 s in the planet's own shader: a white core, a ball of fire growing to 3.5 % of the planet's radius in 3 s,
  a red glow to 8 %. No mark stays. Sixteen on a body at once; the oldest gives way.
- **Shot off.** The driver is a section of its own (3,000 points) and a `fixed` piece of the hull ([posed parts](posed-parts.md)). Lost, it
  drifts off with its rock as wreckage (`CapitalWrecks.take_loose`) and the ship fights on. A ship made whole has it back, loaded.
- **A crew never fires by itself.** A mission or the console orders one shot: `MassDrivers.of(world).order(ship)`. Each ship begins up to 20 s
  later, by its name; `order(ship, true)` at once.
- **For a mission:** the signals `chase_began`, `fired`, `load_began` and `landed` of `MassDrivers`. To try it: `play mass_driver_showcase`.
- **A new ship with one** needs a `mass_driver` block in its `hardpoints.json` (`geometry` in
  `tools/procgen/parts/centauri_primus_driver.py`), and nothing else.

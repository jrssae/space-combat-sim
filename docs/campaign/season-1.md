# Season 1

Milestone M35. Ten missions, about four hours. Titles are working titles. Built and polished in this order. Read
[the campaign page](README.md) first: it says what **(proposed)** and `TODO` mean.

Everything happens around Babylon 5 and Gamma Leporis, but for one simple hyperspace lane between them (mission 6), so season 1 does
not wait for all of M27 and M28, only for the groundwork that mission 6 names.

| # | Mission | Set during | The player | New to the player |
|---|---|---|---|---|
| 1 | Qualification | - | earns a place in the squadron | flying, wing orders |
| 2 | Civilian escort | - | protects a freighter and meets its captain | escort |
| 3 | First Patrol | - | checks traffic and finds the ship that is lying | scanning, unlocks |
| 4 | Thin Cover | Midnight on the Firing Line | guards two freighters with too few fighters | a choice |
| 5 | Pirate trap (was M12) | - | flies the bait ship | a second kind of ship |
| 6 | Low Orbit | - | tows a crippled shuttle and brings it home | towing, hyperspace, the unknown contact |
| 7 | The mining colony (was M18) | - | holds off raider carriers | holding a place against capitals |
| 8 | Left Behind | Signs and Portents | defends the station while the raiders get away | a loss that cannot be stopped |
| 9 | Falling Sky | A Voice in the Wilderness | defends the station, the Hyperion and the shuttles | a three-way defense |
| 10 | Year's End | Chrysalis | intercepts a cargo ship | disabling a ship, the evidence |

## 1. Qualification

Built: the tutorial of M8. It gets the campaign's opening scene and the final-quality pass, so it sets the look the rest must meet.

## 2. Civilian escort

Built in M5 and M8, at Gamma Leporis. Reworked so that the civilian is always the same freighter captain, who returns later (proposed).

## 3. First Patrol (proposed)

A quiet flight with Okafor along the lanes near the station. The player scans passing ships, learns their silhouettes, and one ship's
cargo does not match its papers. Scanning unlocks civilian ships for free flight from here on.

## 4. Thin Cover (proposed)

The squadron is away hunting the raiders' base. The player's flight guards two freighters that drift apart under attack, and cannot
cover both all the time. Which one gets through is recorded: the first choice, never announced as one.

## 5. Pirate trap

The player flies M11's transport with hidden extra turrets, dressed as an ordinary cargo run, along a route the raiders work. When they
attack, the turrets open up. TODO: whether wingmen wait out of sensor range, or there are none.

## 6. Low Orbit

1. A survey shuttle (the Skydancer model) has lost its engines and is falling toward Gamma Leporis II. The player tows it clear before
   it burns up.
2. The player and a wingman escort it home through hyperspace, one lane from gate to gate.
3. On the way an unknown contact shows on the sensors, too far to see: only the outline of a very large ship. One wingman sees it too.
   It is the Shadow battlecrab, never named.
4. **Chasing it fails the mission:** the beacon fades and the player is lost in hyperspace. The warnings come well before that (proposed).
5. Home. The report is filed and nobody believes it. If that wingman later dies, so does the only witness (proposed).

- Built already: the outline-only view of unknown contacts (M10-T166).
- **The largest piece of work in season 1:** no ship can leave one system and arrive in another today (positions of two systems cannot be
  compared, `src/world/universe_pos.gd`), and the player's gate jump is a round trip. TODO: whether that groundwork is done here, or
  M27 and M28 start before mission 6.
- Needs: the battlecrab (M10-T35) or at least its outline, a jumpgate at Gamma Leporis (it has none), towing (the tether of
  architecture §14.7), and the first piece of M28: one lane, one beacon to hold, a way to be lost. A checkpoint at the gate (proposed).

## 7. The mining colony

Defend a mining colony and its mining ship against raider strike carriers. Needs: the colony, a small station built here, and the EA
mining transport (M10-T56, the mining variant of the liner's generator), which is on M10's list of ships that may slip: it must not slip
past this mission. TODO: which system the colony is in, and what it looks like.

## 8. Left Behind

1. The best of the squadron has been drawn away. Raiders attack the station, and the player is among those left to defend it.
2. During the fight a Centauri liner is taken to the raiders' carrier. The player can try to reach it before it docks.
3. **It cannot be saved.** Whoever chases it is ordered back to defend the station. Disobeying fails the mission. Returning means a fight
   that lasts long enough for the carrier to escape.
4. The station stands. The liner is gone.

- Nothing here hints at who later destroys those raiders.
- Fair play (proposed): the recall comes early and is repeated twice before the mission fails, and the liner is never listed as an
  objective that failed. The carrier's distance and jump time must hold even against the best run, so a test flies the chase.

## 9. Falling Sky

Epsilon III is firing at ships that come near and may be about to blow up. While survey shuttles are pulled out, the Varn exiles arrive
to take what is on the planet. The player defends **the station, the Hyperion and the shuttles** against them.

- Needs: the exiles' ship and what it launches, the EA Hyperion (M10-T22), fire from the planet.
- TODO: what the exiles launch (the reference is one ship), how each loss counts, and what ends the fight.

## 10. Year's End

1. An urgent order: the player and a flight of Starfuries intercept an Earth Alliance cargo ship. It opens fire on them.
2. Two ways through, both a success:
   - **Destroy it,** then scan the debris.
   - **Disable it:** knock out its weapons and damage its engines, and the crew radios their surrender. The flight escorts it back. Close to
     Babylon 5 it blows up. The nearest Starfuries are damaged but none is destroyed. Then the debris is scanned.
3. Either way the scan finds parts for jamming broadcasts.
4. The last radio message orders the flight home, in a defeated voice. The president is dead.
5. The closing scene is a muted news broadcast: the president's ship explodes, seen from far away, while the headlines scroll: no
   survivors, a world in mourning, rumors that warnings to the ship were jammed. Our own layout, name and wording (proposed), on a poor
   picture that needs only a simple model.

- Needs: weapons and engines that can be knocked out on a civilian hull, scanning debris, damage that never kills.
- TODO: which hull the cargo ship is, and whether Earthforce takes the evidence in this mission or before season 2 (proposed: at once).

## What season 1 builds besides missions

Towing, one hyperspace lane, a gate at Gamma Leporis, the mining colony, the planet's fire, and the Skydancer,
Varn exile and Earthforce One models.

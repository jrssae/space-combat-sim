# Free flight

Free flight is **exploration**: a reason to play besides the missions. Agreed with the maintainer on 2026-12-23. Read
[the campaign page](README.md) first: it says what **(proposed)** and `TODO` mean.

Today free flight has one place and three kinds of random event (raid, patrol, traffic; `data/encounters/free_flight.json`), and nothing
is kept between flights.

## Which milestone builds what

| Milestone | Part |
|---|---|
| M21, M22 | leaving a system through a gate; hyperspace's lanes and beacons, being lost, the fade. Built during season 1 for its mission 6 |
| M29 System generator | a simple version of every system on the map, with things worth finding |
| M30 Career and star map | the pilot's career in free flight, unlocks, the star map, what a lost trip costs, the sandbox |
| M31 Earth base | the asteroid base as a place to launch from |
| M32 Living space | maydays, encounters, raiders that steal (below) and patrols that react, standing, the wing and fleet AI of M13.5 (T04, T05) |
| M33 Deep hyperspace | creatures, finding the way back, the player's own jump points |
| M34, M35, M50, M65, M95 to M101 | one star system each, made by hand (Vorlon and Shadow space together) |

## A good 45 minutes

```
 0-5    launch from Babylon 5, a base, or near Earth in an Earth Alliance ship
 5-15   a mayday: tow the freighter, fetch a repair ship, or shoot the asteroid it cannot avoid
15-28   through the gate: along the lane, or off it, where contacts may or may not be hostile
28-40   the far side: enemy space, raider space, or an empty place that is simply beautiful
40-45   home, or on, with something new on the map
```

## Raiders steal

The maintainer, 2026-12-26: the raiders' "goal is to **steal, not to destroy**". M10-T237 makes them fight off whoever shoots at them, then shoot out the ship's engines and hold their fire. A later task lets them take something:
the cargo, or the ship itself, brought to their carrier, while the player can still stop them on the way. It is planned with M32, or earlier with the first mission that needs it (M25, "Left Behind", in which a
liner is taken to the raiders' carrier).

## The star map

The reason to start another flight. It fills in with the places, creatures and wrecks the player has found, and shows **who holds each
system at the campaign's date**: in season 3, Narn space is marked as Centauri. The great war shows on it above all. It also shows the
pilot's standing with each faction (proposed), once M32 keeps one. Before the map exists, a gate asks for its destination in a plain
list (M21, proposed).

## Two modes

- **Career:** the campaign's pilot, in any season reached. Only earned ships can be flown.
- **Sandbox (proposed):** today's free flight, every ship open, nothing kept.

## Which ships are open in career

This replaces M11's first rule (a ship opens when the mission that introduces it is won). M13 keeps the list, and M30 brings the career
mode that uses it; until then free flight stays open, as today.

- **From the start:** the Starfury, every Earth Alliance freighter, the Kestrel and the crew shuttle, and perhaps the construction tender.
- **Other civilian ships:** found around Babylon 5 and elsewhere, and opened by scanning them.
- **Military ships:** opened by rank, and by having seen them in a mission.
- **The ship sets the reach (proposed):** a Starfury for local space and short lanes; shuttles and freighters for long lanes, towing and
  repairs; a capital with a jump drive for deep hyperspace and exits of its own.

## Losing

Dying, or staying lost, costs that trip's discoveries. The pilot wakes up at home as if from a bad dream. Discoveries are safe once the
player docks at any friendly port (proposed), so a long trip is a gamble. An optional harsher mode: TODO.

## Hyperspace

- **Lanes and beacons:** along a main lane the beacon holds. Off the lane it fades.
- **Getting lost** can happen, and may be for good. It is an adventure first (proposed): ride a current, follow a faint signal, search a
  wreck for navigation data, call for help.
- **Leaving:** through a gate, or anywhere for a ship large enough to open its own jump point. Choosing your own exit is how the empty,
  beautiful places are found.
- **Creatures:** original designs inspired by deep sea life, jellyfish-like. Wonder first, fear second. Most are huge and take no notice;
  one kind hunts (proposed).
- **Vorlon and Shadow space:** automated defenses kill almost any ship almost at once. The warnings are clear (proposed), and a glimpse
  followed by an escape is a rare entry in the log (proposed).

## Skipping the dull parts

Built with hyperspace (M22), because season 1's mission 6 already crosses it.

Fade to black and back in shortly before the next thing that matters (proposed, over time warp). It works in hyperspace, where M102's fast
warp would not: that needs a coasting ship, and hyperspace's currents mean constant thrust. The next event is already known, since free
flight's events are planned ahead from a seed (`src/encounters/encounter_plan.gd`). Time warp (M102) stays for planets and orbits, later.

## Places

**Made by hand**, each its own milestone (the maintainer, 2026-12-23): the home system of every people we have ships for, and some notable
places. The campaign uses the same systems. One such milestone builds the planets, the sky, the gate and its traffic, the defenses and
the landmarks, and what changes with the campaign's date.

| System | Milestone | First needed by |
|---|---|---|
| Epsilon Eridani, Gamma Leporis | built; better planets and skies in M12, Gamma Leporis' gate in M21 | season 1 |
| Earth | M34 | free flight: Earth Alliance ships launch near it |
| Narn | M35 | season 2, mission 2, and mission 11 under bombardment; **a ring of asteroids round the homeworld**, where the mass drivers load (M10-Q556) |
| Zagros VII, in Sector 801 | M50 | season 3, the Ranger rescue |
| Coriana VI | M65 | season 4, Into the Fire |
| Centauri, Minbari (the Interstellar Alliance shares it), Drazi, Brakiri, Vree, Drakh | M95 to M100 | free flight; built between missions, in any order |
| Vorlon and Shadow space | M101, together | free flight; built when it suits |

**Generated** (M29): everything else, in the feel and variety of the show, and a simple version of each system above until its own
milestone replaces it, so that the star map is whole from M30 on. Vorlon and Shadow space stay closed until M101 (proposed). There is one planet generator and one sky today
(`tools/procgen/assets/planet.py`, `tools/procgen/assets/sky_default.py`). M29 also places **what is worth finding**: wrecks, asteroid fields,
comets, and places that are simply beautiful.

## Open

- [ ] TODO The kinds of mayday and their solutions; which need a repair ship as something the player can call or fly.
- [ ] TODO What a faction's standing changes in play.
- [ ] TODO Whether raider strength, trade and tension react to what the player does (proposed), and whether M13.5-T05's fleet director
  (now in M32) runs it.
- [ ] TODO Which other notable places get a system made by hand.
- [ ] TODO References for landmarks: `references/` has stations only for the Earth asteroid base, Narn and Centauri. The other home
  systems need references from the maintainer, or original designs.
- [ ] TODO Which system the Earth asteroid base is in.
- [ ] TODO The creatures' look sheet.
- [ ] TODO The bases the player can launch from.

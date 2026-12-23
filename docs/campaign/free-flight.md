# Free flight

Milestone M36, after M27 (jumpgate travel) and M28 (hyperspace). Free flight is **exploration**: a reason to play besides the missions.
Agreed with the maintainer on 2026-12-23. Read [the campaign page](README.md) first: it says what **(proposed)** and `TODO` mean.

Today free flight has one place and three kinds of random event (raid, patrol, traffic; `data/encounters/free_flight.json`), and nothing
is kept between flights.

## A good 45 minutes

```
 0-5    launch from Babylon 5, a base, or near Earth in an Earth Alliance ship
 5-15   a mayday: tow the freighter, fetch a repair ship, or shoot the asteroid it cannot avoid
15-28   through the gate: along the lane, or off it, where contacts may or may not be hostile
28-40   the far side: enemy space, raider space, or an empty place that is simply beautiful
40-45   home, or on, with something new on the map
```

## The star map

The reason to start another flight. It fills in with the places, creatures and wrecks the player has found, and shows **who holds each
system at the campaign's date**: in season 3, Narn space is marked as Centauri. The great war shows on it above all. It also shows the
pilot's standing with each faction (proposed).

## Two modes

- **Career:** the campaign's pilot, in any season reached. Only earned ships can be flown.
- **Sandbox (proposed):** today's free flight, every ship open, nothing kept.

## Which ships are open in career

This replaces M11's first rule (a ship opens when the mission that introduces it is won). M34 keeps the list, and M36 brings the career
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

Fade to black and back in shortly before the next thing that matters (proposed, over time warp). It works in hyperspace, where M26's fast
warp would not: that needs a coasting ship, and hyperspace's currents mean constant thrust. The next event is already known, since free
flight's events are planned ahead from a seed (`src/encounters/encounter_plan.gd`). Time warp (M26) stays for planets and orbits, later.

## Places

**Made by hand:** the home system of every people we have ships for, and some notable places. The campaign uses the same systems.

- Built: Babylon 5's system (Epsilon Eridani) and Gamma Leporis.
- Home systems: Earth, Narn, Centauri, Minbari (the Interstellar Alliance shares it), Drazi, Brakiri, Vree, Drakh, Shadow, Vorlon.
- Notable: Zagros VII in Sector 801, Coriana VI. TODO: which others.

**Generated:** everything else, in the feel and variety of the show. There is one planet generator and one sky today
(`tools/procgen/assets/planet.py`, `tools/procgen/assets/sky_default.py`), so varied planets and skies are part of this milestone and of
M27.

## Open

- [ ] TODO The kinds of mayday and their solutions; which need a repair ship as something the player can call or fly.
- [ ] TODO What a faction's standing changes in play.
- [ ] TODO Whether raider strength, trade and tension react to what the player does (proposed), and whether M13.5-T05's fleet director
  runs it.
- [ ] TODO The creatures' look sheet.
- [ ] TODO The bases the player can launch from.

# Fleets

A fleet is a file in `data/fleets/<id>.json`: its warships, their places and the small craft with them. A new hull joins by
naming its catalog id; no code changes. The Fleet sandbox page, the `fleet` console command, a scenario's `fleets` block
and a mission's `m.spawn_fleet` all bring in the same files; free flight's capital encounters may name one too.

```json
{"id": "ea_picket", "name": "EarthForce picket", "faction": "earth_alliance",
 "text": "Two Hyperions on station with their Starfuries, far from help.",
 "capitals": [{"type": "ea_hyperion", "offset": [-900, 0, 0], "fighters": 6}],
 "wings": [{"type": "starfury_ally", "count": 4, "offset": [0, 200, -1300]}]}
```

| Key | Meaning |
|---|---|
| `id` | the file's own name |
| `name`, `text` | what the menu shows: from inside the setting only, never about the show, a season or the game |
| `faction` | the flag it flies; whoever brings it in may name another |
| `capitals[].type` | a warship or freighter of the ship catalog |
| `capitals[].offset` | its place in the fleet, m; the fleet faces -z |
| `capitals[].fighters` | how many fighters it carries; left out (or -1), all its hull takes |
| `capitals[].out_at_once` | only for a carrier of warships (the Drakh carrier): how many of them may be out at once, 1 to all; left out, its hull's own number (5, one wing) |
| `wings[].type`, `count`, `offset` | fighters already flying, and the place of their leader |
| `minefields[]` | minefields it has laid: a scenario's `minefields` entry without `faction`, in the fleet's frame |

Limits (`FleetData`): 8 warships, 48 small craft with those aboard, and no two hulls standing in each other. A strike carrier's
own cradles always count in full. A fleet lays at most 200 mines, none within 100 m of the way of one of its own warships, straight
ahead or astern (`FleetMines`). `tests/unit/test_fleet_data.gd` checks every file.

## How they come

- `placed`: there at once, in formation.
- `jump`: through jump points shared out before anybody comes (`FleetLanes.shares`, `FleetShare`). The biggest hull that opens a
  point opens the first, four times as wide as itself, and holds it for the others, who come out in lanes across that mouth or in a
  row behind; it never grows, and it closes behind the last, 20 to 30 s after it opened at the latest. Whoever has no room or time
  there comes through a point of the next biggest, well clear of the first. Every sandbox fleet needs one. Each ship brakes in time and stops at its place, within about 100 m; a hull with weak retros turns about for
  it. Once all are there their brains take the helm (`FleetGather`), or stand still with `"helm": "hold"`. An enemy in range ends that
  early, and nobody waits for a ship that is 90 s late. A fleet none of whose hulls opens a point takes the gate.
- `gate`: one ship at a time, as the gate's traffic control lets them; each then flies to its place and stops there the same way.
- A ship that knows no jump points (the Shadow vessel) fades in at its place, whatever way was asked for.

Only a fleet that is `placed` has its minefields: one that has only just come in has laid none. They are its side's own mines, so a
fleet under a flag without mines (raiders) lays none, and `"mines": false` in its `fleets` entry leaves them out. Its side sees a
`MINES` mark at the middle of each field within 20 km; everyone else gets the `MINEFIELD` warning with the range once the radar shows a
hostile mine, at 1 km (`MineMarks`).

`FleetSpawner` (a child of `World`) builds and steps them, `FleetGroup` is one that was brought in, `FleetWings` its loose small
craft: a wing's leader goes no more than 8 km from the lead warship, and freighters keep their place by it. A fleet told to leave is shared out
over jump points the same way, its loose craft with it ([§22.29](../architecture/capital-ships/retreat.md)); a ship no point has time for takes the gate, or stays and leaves later. It calls its jump once: allies with no enemy near may go along ("Calling the jump" there).

## Under way

With `"closing": true` in its `fleets` entry a fleet comes in under way toward the enemy (`FleetClosing`); without it, it stands
still until its brains have worked up speed, which takes minutes from afar. Its warships run in together, bows ahead, wings beside
them at the same speed. That speed is what both sides can take off again before the fighting range, in three quarters of the way
there: 20 to 45 m/s from 8 km, about 70 from 15 km and 85 to 100 from 25 km. They slow down together, a hull with no strong
retros in one burn turned about, and near the fighting range the brains take the helm (with `"helm": "hold"` the ships stop there).
Civilians in their way they pass at a distance, the whole line slowing or going aside together ([§22.34](../architecture/capital-ships/bystanders.md)).
Out of a jump point a fleet runs in at that speed at once and opens out from its lanes to its places on the way. With no enemy in
the scene it flies on at 60 m/s. A fleet that comes through the gate gathers at its places first.

Measured on the sandbox page, in seconds from the start (missiles reach furthest, so at 8 km they fly at once):

| Fleets | Arrive | Range | First missile | First gun | First hit by a warship |
|---|---|---|---|---|---|
| EarthForce line, renegades | placed | 8 km | 0 | 3 | 7 |
| | | 15 km | 47 | 59 | 60 |
| | | 25 km | 102 | 115 | 116 |
| | jump | 8 km | 33 | 52 | 55 |
| | | 25 km | 133 | 146 | 147 |
| Centauri squadron, EarthForce picket | placed | 8 km | 0 | 29 | 29 |
| | | 15 km | not noted | 63 | 66 |
| | | 25 km | not noted | 113 | 115 |

## The sandbox

`data/scenarios/fleet_sandbox.json` is the page's default fight; `FleetSandbox.fill` writes the page's choice into it. Both
fleets are closing. Its Mines row leaves both sides' minefields out. The two sides are always enemies there, and the same fleet on both sides flies two flags. Both broadcast who they are
(`relations[].open`); elsewhere renegades pass for EarthForce until they fire. Hostile warships stay at least 20 km from
Babylon 5.

## Capital encounters

In free flight warships come by about every ten minutes (`CapitalEncounters`, on while encounters are on): one passes, a picket stands
by, a carrier hunts the player, two sides fight each other, or one of the stories below happens. They are data: `data/encounters/free_flight.json` names the file
(`capital`), and a new encounter is a new entry of its `events`. `src/encounters/capital_event_data.gd` says what each key means and
checks them.

- **When.** The first after 4 to 6 minutes, then 7 to 13 minutes from the end of the last, drawn from the session's seed. While the player flies a
  capital the file's `capital_pilot` is the pace: a fight after 1 to 2 minutes, then one 3 to 5 minutes from when the last was decided, whoever passes
  between them, and no raid begins in the last `raid_room_s` before it (Q678). Before every second fight, on average, ships that only pass come too; those still
  about when the fight is due leave while it goes on (`CapitalLeavers`), and a call for help the player has not answered ends then. It leaves
  20 s after whatever was last in progress; with the fights switched off ships that pass come at its pace. One at a time,
  and never while a raid is in progress (`FreeFlightEvents`). Each follows one of the page's three switches.
- **Where** (`CapitalEventPlaces`, `CapitalEventSpot`). 12 to 18 km from the player, up to 26 km when nothing nearer is clear. Enemies of EarthForce start at
  least 20 km from Babylon 5, others clear of its hull by 5 km; all keep 5 km from the gate, unless they come through it, and none
  comes near a planet. Strangers who fight each other keep 20 km from Babylon 5 too, and nobody's way crosses the small ships' lanes between the
  gate and the station (3.5 km clear). One through the gate gathers on the big ships' lane above them (`BigLane`). A fleet that is `placed` stands off the player's view. An event with no clear place gives way to another.
- **How much.** At most 3 warships and 24 small craft an event, on top of `encounter_max_ships` (60, the player's setting for
  raids and patrols), which does not count them.
- **The end.** A minute after one side is beaten, or after `stay_s`, whoever is left leaves by its own way out. What is gone, or 40 km
  from the player, is freed; the last two wrecks stay until the player is 20 km off.
- **Building.** The next three events' ships are built behind the loading screen and wait out of play; one more is built as an event
  ends.

**Stories.** Beside `fight`, `pass`, and `stand` a side can `limp` toward the station with damage, `depart` through the gate, or `check` a freighter
(`CapitalEventActs`); pose as somebody else until the player is near; or come only then (`joins`). `calls` say who speaks when: some seconds after the event
starts, a side is there, the player is near, or it ends (`CapitalEventStory`: won, lost, away, over, ignored). To add one, copy the nearest of these:

| Id | What happens | How it can end |
| --- | --- | --- |
| `limping_in` | A damaged cruiser asks for an escort; raiders follow it in | Its captain thanks the escort, reports alone, or is lost |
| `narn_centauri` | A Narn cruiser and a Centauri battlecruiser fight (`feud`: at war while it lasts) | Whoever is beaten |
| `drazi_check` | A Drazi patrol stops a freighter, looks it over, and lets it go | It proceeds; shot at, the patrol fights |
| `liner_escort` | A liner leaves through the gate with fighters; every other time raiders wait | Through, or lost |
| `vorlon_passage` | A Vorlon transport answers nobody; civilians keep 4.5 km off (`clear_m`) | It leaves |
| `false_distress` | A freighter calls for help and is a decoy: raiders jump in when the player is near | Raiders beaten, or the call just stops |

When it is over, a ship that opens its own jump point first turns to where nobody is in the way (`HullRoom.clear_way`), and one that can only leave through the
gate waits for its fighters facing it.

**The player's part.** An encounter in which sides fight, or a ship asks for help, has an `objective` (`{text, side, on, of, until}`): "Support {ship}",
"Escort {ship}". It shows in the target menu, the HUD's list, and the pause menu with the radio call it names (`on`, the event's `call` by default),
and is done or failed as the encounter ends for that `side`. Ships that only pass, stand by, or trade have none, nor has a convoy that no raiders are
after this time. Done counts only when the player took part (near the ship or its enemies, or he hit one), except where he was only to come near;
the ship then thanks him, unless the encounter's own `calls` speak of that end.

**What is said.** One thought a call, to somebody: `All craft: ...` from Control, `Babylon Control, <ship>. ...` to it. Whole kilometers. No jokes.

`encounters force capital <id>` starts one now; `encounters status capital` lists them; `capital_encounters.story` says how the one in play stands.

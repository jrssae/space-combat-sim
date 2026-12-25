# Fleets

A fleet is a file in `data/fleets/<id>.json`: its warships, their places and the small craft with them. A new hull joins by
naming its catalog id; no code changes. The Fleet sandbox page, the `fleet` console command and a scenario's `fleets` block all
bring in the same files.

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
| `wings[].type`, `count`, `offset` | fighters already flying, and the place of their leader |

Limits (`FleetData`): 8 warships, 48 small craft with those aboard, and no two hulls standing in each other. A strike carrier's
own cradles always count in full. `tests/unit/test_fleet_data.gd` checks every file.

## How they come

- `placed`: there at once, in formation.
- `jump`: one jump point for the fleet. The biggest hull that opens a point leads; the others follow in lanes through the same
  mouth (`FleetLanes`), spread out, and form up. A fleet none of whose hulls opens a point takes the gate.
- `gate`: one ship at a time, as the gate's traffic control lets them.

`FleetSpawner` (a child of `World`) builds and steps them, `FleetGroup` is one that was brought in, `FleetWings` its loose small
craft: a wing's leader goes no more than 8 km from the lead warship, and freighters keep their place by it. A fleet told to leave goes by its hulls' own way out, as a hurt warship does, its loose craft after it.

## Under way

With `"closing": true` in its `fleets` entry a fleet comes in under way toward the enemy (`FleetClosing`); without it, it stands
still until its brains have worked up speed, which takes minutes from afar. Its warships run in together, bows ahead, wings beside
them at the same speed. That speed is what both sides can take off again before the fighting range, in three quarters of the way
there: 20 to 45 m/s from 8 km, about 70 from 15 km and 85 to 100 from 25 km. They slow down together, a hull with no strong
retros in one burn turned about, and near the fighting range the brains take the helm (with `"helm": "hold"` the ships stop there).
Out of a jump point a fleet runs in at that speed at once and opens out from its lanes to its places on the way. With no enemy in
the scene it flies on at 60 m/s. A fleet that comes through the gate gathers at rest.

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
fleets are closing. The two sides are always enemies there, and the same fleet on both sides flies two flags. Both broadcast who they are
(`relations[].open`); elsewhere renegades pass for EarthForce until they fire. Hostile warships stay at least 20 km from
Babylon 5.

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

## The sandbox

`data/scenarios/fleet_sandbox.json` is the page's default fight; `FleetSandbox.fill` writes the page's choice into it. The two
sides are always enemies there, and the same fleet on both sides flies two flags. Both broadcast who they are
(`relations[].open`); elsewhere renegades pass for EarthForce until they fire. Hostile warships stay at least 20 km from
Babylon 5.

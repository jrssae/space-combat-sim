# Scenario schema

Every key and word of a scenario file (`data/scenarios/*.json`), by block. Ship ids are in
[../catalogue/ships.md](../catalogue/ships.md). Positions are `[x, y, z]` m in the scenario's axes
(`UniversePos`); any other key fails the load (`KeyCheck`). Types: num, int, bool, str, vec3 (`[x, y, z]`), list, obj.

Where each block is read (`src/game/`): `ScenarioLoader` (root, player, station, hud, mission, relations);
`ScenarioPlaces` (props, jumpgates, routes, belts, minefields); `ScenarioShips` (pools, loop, spawns, waves);
`ScenarioWings` (wings, capitals); `ScenarioFleets` (fleets); `BrainFactory` (`behaviour`); `ScenarioFrame` (`anchor`, `epoch`); `MineFieldPlan`
(a minefield's entry); `ObjectiveBook` and `TriggerSpec`
(`mission.objectives`); `CinematicShot` (`cinematics`); `DialogBook` (the dialog files); `CapitalOrderRule`
(`capital_orders`); `FactionTable.overrides_from` (`relations`).

`scripts/gen_scenario_schema.sh` writes the word lists below; a test fails while a list or table is stale.

## Blocks

### `root`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `scenario_id` | str | required | the scenario's id |
| `title` | str | the id made readable | the name in the Test scenarios list (a mission's title is in its block) |
| `description` | str | none | free text, shown beside the name in the Test scenarios list |
| `system_id` | str | `local` | the star system the positions are in |
| `player` | obj | required | the player's start |
| `props` | list | `[]` | below |
| `jumpgates` | list | `[]` | below |
| `routes` | list | `[]` | below |
| `spawns` | list | `[]` | below |
| `wings` | list | `[]` | below |
| `waves` | list | `[]` | below |
| `capitals` | list | `[]` | below |
| `fleets` | list | `[]` | below |
| `platforms` | list | `[]` | below |
| `minefields` | list | `[]` | below |
| `relations` | list | `[]` | below |
| `pools` | obj | `{}` | ship type (or `random_civilian`) -> how many to build; spawns and waves draw from it, never over |
| `loop` | obj | none | below |
| `mission` | obj | `{}` | below |
| `enemy_objective` | str | none | only without a `mission`: an objective with these words that leads to the nearest enemy ship, done when none is left; it ends nothing |
| `cinematics` | obj | `{}` | below |
| `station` | obj | `{}` | below |
| `hud` | obj | `{}` | below |
| `civilian_names` | obj | `{}` | below |
| `capital_orders` | obj | `{}` | below |
| `asteroid_belts` | list | `[]` | below |
| `anchor` | obj, num or `seeded` | station rail, 0 | where and when, below |
| `epoch` | obj, num or `seeded` | station rail, 0 | where and when, below |

### `player`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `position` | vec3 | required, unless it launches | start point |
| `forward` | vec3 | `[0, 0, -1]` | heading, not zero |
| `velocity` | vec3 | zero | start velocity |
| `home` | str | none | the dock the player belongs to (`babylon5`, `none`) |
| `type` | str | the Starfury | the hull the player flies, a capital too |
| `faction` | str | `earth_alliance` | the player's side |
| `launch_bay` | str | none | start on that Cobra bay's rack (`cobra_bay_<wing>_<door>`) |
| `launch` | obj | none | the same as `{wing, door}` |

### `player.launch`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `wing` | str | required | the Cobra bay's wing |
| `door` | int | required | the door number |

### `props`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `type` | str | required | a prop type (words below) |
| `name` | str | required | unique target name |
| `position` | vec3 | required | where |
| `velocity` | vec3 | zero | drift |
| `forward` | vec3 | `[0, 0, -1]` | the way a buoy faces |
| `asset` | str | required for `display_model` | the model shown |

### `jumpgates`

Placed from `data/star_systems.json` unless a `position` is given.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `name` | str | required | unique target name |
| `position` | vec3 | from the system | explicit place |
| `place` | str | `jumpgate` | the system place it stands on |
| `from` | str | `babylon5` | the place its front faces |
| `station` | vec3 | zero | the station's stand-in, for the bearing fallback |
| `bearing` | vec3 | `[0, 0, -1]` | where it stands from `station` when the system cannot place it |
| `facing` | vec3 | against `bearing` | its front |

### `loop`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `from_wave` | int | 0 | the wave the loop repeats from (1 = first; 0 = no loop) |
| `add_per_loop` | int | 1 | ships added each lap |
| `skill_step` | num | 0 | skill gained each lap, 0-1 |

### `routes`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `name` | str | required | unique; a spawn's `route` names it |
| `cruise_mps` | num | 60 | speed |
| `pace` | str | `player` | `player` waits for the player, `none` does not |
| `loop` | bool | false | closes on itself |
| `waypoints` | list | required | at least one, below |

### `routes.waypoints`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `position` | vec3 | required | the point |
| `demo` | str | none | a manoeuvre flown there |
| `hold_s` | num | 0 | seconds held |

### `spawns`

A wave spawn's keys (also a wing member's, a wave's `spawns[]`), plus the three load-only keys. Ships placed at load must fit `pools`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `type` | str | required | a ship id, or `random_civilian` |
| `name` | str | `""` | target name |
| `anchor` | str | `player` | `player` or `origin`, what `offset` is from |
| `offset` | vec3 | zero | from the anchor |
| `velocity` | vec3 | zero | start velocity |
| `at_s` | num | 0 | seconds into its wave |
| `behaviour` | obj | `{"type": "idle"}` | the brain, below |
| `wing` | str | none | a wing's name; needs an `ai` behaviour |
| `cargo_pods` | int | -1 | pods flown, 0-3; -1 mounts them all |
| `forward` | vec3 | the player's | its heading |
| `home` | str | none | the dock it belongs to |
| `invulnerable` | bool | false | load-only |
| `route` | str | none | load-only: a route it follows; needs an `ai` behaviour |
| `beacon_m` | num | its kind's | load-only: how far off it is heard, and so can be targeted, in m; a civilian's is 15000, an ally's 100000 |

The `m.spawn(entry)` entry of a mission script is a spawn plus these keys (and `invulnerable`):

| Key | Type | Default | Meaning |
|---|---|---|---|
| `arrival` | str | `none` | `none`, `jump` or `gate` (the jumpgate's blue vortex; the ship is null until it is through) |
| `via` | str | its own point | `gate` or `carrier` (out of a jump-capable carrier's jump point) |
| `carrier` | obj | none | the carrier that brings it with `via: carrier`, block below |

### `spawns.carrier`

`m.spawn`'s `carrier` block: these keys and the tactics options below; `CarrierTactics.problem` refuses any other key or word.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `class` | str | the faction's | a carrier class (below) |
| `name` | str | none | an actor a `destroyed` trigger can name |
| `then` | str | `depart` | once its fighters are out: `depart` or `stay` |

### `behaviour`

Which keys apply depends on `type`. Relative points are metres from the spawn's anchor.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `type` | str | required | a behaviour type |
| `hold` | bool | false | `idle`: keeps station |
| `profile` | str | required | `ai`: an AI profile |
| `orders` | str | `engage` | `ai`: its order |
| `skill` | str or num | the profile's | rank or 0-1 |
| `aggression` | str or num | the profile's | level or 0-1 |
| `objective` | str | none | a target's name |
| `guard` | obj | none | below |
| `patrol` | obj | none | below |
| `running_lights` | str | `off` on patrol, else `on` | `on` or `off` |

### `behaviour.patrol`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `waypoints` | list | required | at least two vec3 |
| `cruise_mps` | num | 80 | speed |

### `behaviour.guard`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `post` | vec3 | one of `post` or `ship` | a point to guard |
| `ship` | str | one of `post` or `ship` | a ship to guard |
| `offset` | vec3 | zero | its slot (x right, y up, +z behind) |
| `radius_m` | num | 1500 | how far it strays |

### `waves`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `name` | str | required | label |
| `delay_s` | num | 5 | after the last wave |
| `spawns` | list | required | `spawns` entries (without the load-only keys) |
| `skill` | list | none | `[low, high]` ranges, ranks or 0-1 |
| `aggression` | list | none | `[low, high]` ranges, ranks or 0-1 |

### `wings`

A wing named by a spawn but not declared is a group led by its first ship, engaging at will, in a finger-four.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `name` | str | required | unique |
| `faction` | str | any | every member's faction |
| `leader` | str | its first ship | `player` or a spawn's name |
| `formation` | str | `finger_four` | a formation |
| `order` | str | `cover` (player-led), else `engage` | an order |
| `home` | str | none | the dock its ships belong to |
| `flight` | bool | false | flies as flights of three; the leader must be the player |
| `press` | bool | false | its runs on a capital never abort |
| `members` | list | `[]` | `spawns` entries; `wing` defaults to this one |

### `capitals`

Capital ships parked at load, held still.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `type` | str | required | a capital ship id |
| `name` | str | its class's names | target name |
| `faction` | str | its hull's | its side |
| `offset` | vec3 | zero | from the origin |
| `forward` | vec3 | `[0, 0, -1]` | heading, not zero |
| `hangar` | bool | true | carries the craft in its `data/capitals/loadouts.json` `launches` row and sends wings once a threat is in reach; `false` parks it empty. A shuttle logs a harmless "no muzzles" warning |
| `fighters` | int or str | all | fighters aboard; `chance`: from its `chance_fighters` |
| `out_at_once` | int | its hull's (5) | Drakh carrier only: most raiders out |
| `helm` | str | `hold` | a helm |
| `jump_call` | bool | not in missions | calls and answers jumps |
| `transponder` | bool | false | its enemies know the ship from the start |
| `cutscene_death` | bool | false | it dies as in a cutscene, with the full spray of bits and scraps (`m.set_cutscene_death`) |

### `fleets`

Whole fleets from `data/fleets/` ([fleets.md](fleets.md)).

| Key | Type | Default | Meaning |
|---|---|---|---|
| `fleet` | str | required | a fleet's id |
| `faction` | str | the fleet's | the side it flies for |
| `at` | vec3 | required | where it gathers |
| `forward` | vec3 | `[0, 0, -1]` | heading, not zero |
| `arrive` | str | `placed` | how it comes in |
| `at_s` | num | 0 | when, s after the start |
| `helm` | str | `free` | its warships' helm |
| `closing` | bool | false | under way to the enemy at once, or straight out of its jump point ([fleets.md](fleets.md) "Under way"); not by the gate |
| `jump_call` | bool | not in missions | as a capital's |
| `transponder` | bool | false | as a capital's |
| `mines` | bool | true | a `placed` fleet has laid its file's minefields |
| `anchor` | str | `origin` | `m.spawn_fleet` only: `origin` or `player`, what `at` is from |

### `asteroid_belts`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `centre` | vec3 | required | middle |
| `size` | vec3 | required | box extents, each above 0 |
| `count` | int | required | rocks, at least 1 |
| `radius_m` | list | required | `[min, max]` rock radius |
| `min_gap_m` | num | 0 | space between rocks |
| `seed` | int | 1 | layout seed |
| `lane_m` | num | 0 | clear lane along Z; 0 for none |

### `platforms`

Armed platforms that hold a post: [platforms](../architecture/capital-ships/platforms.md).

| Key | Default |
|---|---|
| `type` | required |
| `faction` | the type's |
| `name` | the type's |
| `count` | 1 |
| `shape` | `mesh` |
| `spacing_m` | 750 |
| `centre` | zero |
| `forward` | `[0, 0, -1]` |

### `minefields`

One `MineFieldPlan` entry; `faction` is the side whose mines these are. Which size keys apply depends on `pattern`: `box`
`size`; `sphere` `radius_m`; `shell` `radius_m`, `thickness_m`; `ring` `radius_m`, `width_m`, `thickness_m`, `axis`;
`line` `from`, `to`, `count`; `points` `points` (`count` ignored). Offsets are from `centre`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `id` | str | `<file>_<n>` | label |
| `faction` | str | required | the layer |
| `kind` | str | `mine_prox` | a mine kind |
| `pattern` | str | `box` | a mine pattern |
| `centre` | vec3 | required | the anchor |
| `count` | int | required, except `points` | 1-5000 |
| `seed` | int | 1 | layout seed |
| `min_gap_m` | num | 0 | space between mines |
| `size` | vec3 | pattern | `box` extents |
| `radius_m` | num | pattern | `sphere`, `shell`, `ring` |
| `thickness_m` | num | 0 | `shell`, `ring` |
| `width_m` | num | 0 | `ring` |
| `axis` | vec3 | `[0, 1, 0]` | `ring` |
| `at` | vec3 | zero | `m.lay_minefield` only: where the field lies |
| `anchor` | str | `origin` | `m.lay_minefield` only: `origin` or `player`, what `at` is from |
| `from` | vec3 | pattern | `line` start |
| `to` | vec3 | pattern | `line` end |
| `points` | list | pattern | `points`: every mine's offset |

`civilian_names` maps a civilian hull to a non-empty list of names a drawn civilian may fly under. `capital_orders` maps a
faction to whether its capitals take the player's orders (`CapitalOrderRule`).

### `station`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `cargo_ferry` | int | 0 | cargo pods on the backed-in ferry, 0-12 |
| `reserve_traffic` | bool | false | build the raids' and wings' ships at load |
| `defense_grid` | str | `season_2` | Babylon 5's defense grid: `season_2`, or `season_1` for a season 1 mission (twin turrets and interceptors only) |

### `hud`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `capital_markers` | bool | `data/hud/capital_markers.json` | far capitals' markers on or off |

### `relations`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `a` | str | required | a faction |
| `b` | str | required | another faction |
| `relation` | str | required | a relation |
| `open` | bool | false | both sides broadcast who they are (renegades pass for EarthForce without it) |

### `anchor`

Exactly one of `place`, `body` or `orbit`. `epoch` (root) is seconds of system time at the start, or `seeded` (drawn from the run's seed, lit and in view).

| Key | Type | Default | Meaning |
|---|---|---|---|
| `place` | str | none | ride that place's rail |
| `at` | vec3 | zero | `place`: where the place stands in the scenario's axes |
| `standin` | bool | true | `place`: put the station's stand-in there |
| `body` | str | none | circle that body |
| `altitude_m` | num | required with `body` | above its surface |
| `phase_deg` | num | 0 | `body`: phase at the epoch |
| `inclination_deg` | num | 0 | `body` |
| `orbit` | obj | none | any orbit, below |

### `anchor.orbit`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `body` | str | required | the body circled |
| `a_m` | num | required | semi-major axis |
| `e` | num | 0 | orbital element |
| `i_deg` | num | 0 | orbital element |
| `node_deg` | num | 0 | orbital element |
| `peri_deg` | num | 0 | orbital element |
| `m0_deg` | num | 0 | orbital element |
| `epoch_s` | num | the scenario's epoch | element epoch |

### `mission`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `title` | str | `""` | Campaign list title |
| `briefing` | str | `""` | briefing text |
| `script` | str | `""` | `res://` path of the `MissionScript` |
| `dialog` | str | `""` | dialog file path |
| `objectives` | list | `[]` | below |
| `closing_lines` | obj | `{}` | result reason, `success` or `failure` -> dialog line id |
| `order` | int | 100 | place in the list, lowest first |

### `mission.objectives`

Triggers are `TriggerSpec` objects: `kind` plus the keys of that kind (word list below).

| Key | Type | Default | Meaning |
|---|---|---|---|
| `id` | str | required | unique |
| `text` | str | `""` | HUD text |
| `primary` | bool | true | counts toward the result |
| `active` | bool | false | shown from the start |
| `subject` | str or list | none | what it leads to in the target menu, a row for each name in play: ships, buoys, the gate, `BABYLON 5` |
| `success` | obj | none | trigger |
| `fail` | obj | none | trigger, checked first |

### `cinematics`

Shot id -> shot: either `keys`, or `takes` (cuts, each take's `t` from its own start). Take length rules: `CinematicShot.MAX_TAKE_S`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `keys` | list | required without `takes` | camera keys |
| `takes` | list | none | list of `{keys}` |
| `loop` | bool | false | restart after the last take |
| `feature` | bool | false | may run longer |
| `smooth` | bool | false | aim, roll, and field of view run on through the keys, without resting at each |

### `cinematics.take`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `keys` | list | required | camera keys |

### `cinematics.key`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `t` | num | required | seconds from the take's start, increasing |
| `position` | obj | required | the camera, a point |
| `look_at` | obj | required | the aim, a point |
| `fov` | num | 70 | degrees |
| `roll` | num | 0 | degrees, clockwise positive |
| `up` | obj | world up | the picture's up, below |

### `cinematics.point`

Exactly one of `actor` or `origin`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `actor` | str | none | an actor's name; the offset is in its frame (-z nose, +y top) |
| `offset` | vec3 | zero | with `actor` |
| `origin` | vec3 | none | metres from the scenario origin |

### `cinematics.up`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `actor` | str | required | whose frame |
| `direction` | vec3 | required | up in that frame |

### `dialog.speakers`

`data/dialog/speakers.json`, `{speakers: [...]}`; a dialog file is `{lines: [...]}`. A line's hold time is `hold_s` or derived from its length.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `id` | str | required | `[a-z0-9_]+` |
| `name` | str | required | for the log |
| `callsign` | str | required | on the comms panel |
| `faction` | str | required | colours it |

### `dialog.lines`

| Key | Type | Default | Meaning |
|---|---|---|---|
| `id` | str | required | unique |
| `speaker` | str | required | a speaker id |
| `text` | str | required | the line |
| `voice` | str | required | voice id, unused until voiced dialog |
| `hold_s` | num | derived | seconds on screen |

## Words

<!-- generated:words -->
- Formations (`wings[].formation`): `finger_four`, `wedge`, `line_abreast`
- Orders (`wings[].order`, `behaviour.orders`): `engage`, `attack`, `form`, `cover`, `form_hold`, `hold`
- Behaviour types (`behaviour.type`): `idle`, `ai`
- AI profiles (`behaviour.profile`): `ally_starfury`, `raider`, `instructor`, `civilian`, `training_drone`, `civilian_armed`, `narn_fighter`, `centauri_fighter`, `minbari_fighter`, `drazi_fighter`, `brakiri_fighter`, `vorlon_fighter`, `shadow_fighter`
- Skill ranks (`behaviour.skill`, `waves[].skill`; or a number 0-1): `rookie`, `regular`, `veteran`, `ace`
- Aggression levels (`behaviour.aggression`, `waves[].aggression`; or a number 0-1): `passive`, `cautious`, `balanced`, `aggressive`, `reckless`
- Factions (`player.faction`, `wings[].faction`, `capitals[].faction`, `fleets[].faction`, `relations[].a` and `b`, `minefields[].faction`): `earth_alliance`, `renegades`, `raiders`, `narn`, `centauri`, `minbari`, `drazi`, `brakiri`, `vree`, `isa`, `shadows`, `vorlons`, `drakh`, `exiles`, `neutral`
- Relations (`relations[].relation`): `friendly`, `neutral`, `hostile`
- Spawn anchors (`spawns[].anchor`): `player`, `origin`
- Prop types (`props[].type`): `nav_buoy`, `display_model`
- Display model assets (`props[].asset`): `cargo_pod_craft`, `maintenance_bot`
- Capital helms (`capitals[].helm`, `fleets[].helm`): `hold`, `free`
- Fleets (`fleets[].fleet`, `data/fleets/`): `brakiri_convoy`, `centauri_squadron`, `ea_line`, `ea_picket`, `ea_renegades`, `minbari_guard`, `raider_band`, `shadow_hunter`
- Fleet arrivals (`fleets[].arrive`): `placed`, `jump`, `gate`
- Defense grid layouts (`station.defense_grid`, `data/station/grid_layouts.json`): `season_2`, `season_1`
- Route paces (`routes[].pace`): `player`, `none`
- Waypoint demos (`routes[].waypoints[].demo`): `roll`, `flip_and_burn`, `strafe_box`, `pod_turn`, `all_stop`
- Mine patterns (`minefields[].pattern`): `box`, `sphere`, `shell`, `ring`, `line`, `points`
- Mine kinds (`minefields[].kind`): `mine_prox`, `mine_energy`
- Arrivals (`m.spawn` in a mission script): `none`, `jump`, `gate`
- Arrival vias (`m.spawn`; none is the ship's own point): `gate`, `carrier`
- Mission facts (`fact` trigger): `gate_jumps`, `hostile_hits`, `starfuries_lost`, `civilians_lost`, `buoys_lost`, `buoys_struck`, `view_switches`, `capitals_destroyed`, `capitals_in_play`, `dock_offers`, `repairs`, `tour_stops`, `player_hull`, `auto_track`, `cockpit_view`, `gate_offer`, `carrier_leaving`, `carrier_point_m`
- Player actions (`input_performed` trigger): `main_left`, `main_right`, `retro_left`, `retro_right`, `pitch_up`, `pitch_down`, `yaw_left`, `yaw_right`, `roll_left`, `roll_right`, `strafe_left`, `strafe_right`, `strafe_up`, `strafe_down`, `brake`, `fire`, `toggle_flight_assist`, `autotrack`, `weapon_next`, `target_next`, `target_prev`, `target_ahead`, `toggle_camera`, `camera_look`, `reset_ship`, `pause`, `wing_attack`, `wing_form`, `wing_engage`, `wing_cover`, `toggle_running_lights`, `comms_menu`, `wing_dock`, `wing_form_hold`, `wing_hold`, `subsystem_next`
- Dialog speakers (`speaker`, `data/dialog/speakers.json`): `control`, `instructor`, `alpha_2`, `alpha_3`, `alpha_4`, `raider_lead`, `civilian`
- Trigger kinds (`kind`, with the keys each reads): `proximity` (actor, to, radius_m), `area` (actor, centre, radius_m), `timer` (seconds), `destroyed` (names, name, all), `dialog_finished` (line), `input_performed` (action), `arrived` (actor, at, radius_m), `fact` (fact, at_least, below), `targeted` (actor)
- Carrier classes (`carrier.class`): `strike_carrier`
- Carrier ends (`carrier.then`): `depart`, `stay`
- Carrier arrivals (`carrier.arrival`): `docked`, `beside`
- Carrier tactics options (`carrier`, with defaults): `arrival` (beside), `standoff_m` (2500.0), `recall_left` (3), `fighter_return_hull` (0.2), `retreat_hull` (0.5), `wait_s` (90.0), `raid_s` (0.0), `flee_mps` (60.0), `grid_margin_m` (2000.0), `wing_keepout_m` (4000.0), `wing_size` (2), `wing_span_m` (1500.0), `watch_m` (15000.0), `weave_mps` (12.0), `weave_period_s` (90.0), `attack_memory_s` (15.0), `danger_weight` (4.0)
<!-- /generated:words -->

class_name ScenarioLoader
extends RefCounted
## Reads a scenario file (`data/scenarios/*.json`) into a validated spawn list; pure, never touches the scene tree.
## The caller spawns every entry through `World.spawn()`; positions stay `UniversePos`, never squeezed through a float32.
## Every block's keys, types and defaults, and the result's shape: `docs/missions/scenario-schema.md`.
## Errors are returned (`{"ok": false, "error": "<source>: <what is wrong>"}`), not pushed: the caller decides how loud.

## The keys each block accepts, one list per block (`ScenarioSchemaDoc` renders them; any other key is an error, `KeyCheck`).
const ROOT_KEYS: Array[StringName] = [&"scenario_id", &"description", &"system_id", &"player", &"props", &"jumpgates", &"pools",
		&"loop", &"routes", &"spawns", &"wings", &"mission", &"cinematics", &"waves", &"asteroid_belts", &"minefields",
		&"civilian_names", &"anchor", &"epoch", &"station", &"hud", &"capitals", &"relations", &"capital_orders"]
const PLAYER_KEYS: Array[StringName] = [&"position", &"forward", &"velocity", &"home", &"type", &"launch_bay", &"launch"]
const LAUNCH_KEYS: Array[StringName] = [&"wing", &"door"]
const PROP_KEYS: Array[StringName] = [&"type", &"name", &"position", &"velocity", &"asset"]
const JUMPGATE_KEYS: Array[StringName] = [&"name", &"position", &"place", &"from", &"station", &"bearing", &"facing"]
const LOOP_KEYS: Array[StringName] = [&"from_wave", &"add_per_loop", &"skill_step"]
const ROUTE_KEYS: Array[StringName] = [&"name", &"cruise_mps", &"pace", &"loop", &"waypoints"]
const WAYPOINT_KEYS: Array[StringName] = [&"position", &"demo", &"hold_s"]
const SPAWN_KEYS: Array[StringName] = [&"type", &"name", &"anchor", &"offset", &"velocity", &"at_s", &"behaviour", &"wing",
		&"cargo_pods", &"forward", &"home"]
## What a `spawns[]` entry adds to a wave spawn's keys.
const LOAD_SPAWN_KEYS: Array[StringName] = [&"invulnerable", &"route"]
## What a mission script's `m.spawn(entry)` adds to a wave spawn's keys.
const MISSION_SPAWN_KEYS: Array[StringName] = [&"arrival", &"via", &"carrier", &"invulnerable"]
const CARRIER_KEYS: Array[StringName] = [&"class", &"name", &"then"]  # a spawn's `carrier` block, with CarrierTactics.DEFAULTS
const WAVE_KEYS: Array[StringName] = [&"name", &"delay_s", &"spawns", &"skill", &"aggression"]
const WING_KEYS: Array[StringName] = [&"name", &"faction", &"leader", &"formation", &"order", &"home", &"flight", &"press",
		&"members"]
const CAPITAL_KEYS: Array[StringName] = [&"type", &"name", &"offset", &"forward", &"standin", &"hangar", &"helm"]
const BELT_KEYS: Array[StringName] = [&"centre", &"size", &"count", &"radius_m", &"min_gap_m", &"seed", &"lane_m"]
const STATION_KEYS: Array[StringName] = [&"cargo_ferry", &"reserve_traffic"]
const HUD_KEYS: Array[StringName] = [&"capital_markers"]
const MISSION_KEYS: Array[StringName] = [&"title", &"briefing", &"script", &"dialog", &"objectives", &"closing_lines", &"order"]
const RELATION_KEYS: Array[StringName] = [&"a", &"b", &"relation"]

## A scenario capital's helm (M10-T16, `capitals[].helm`): held where it stands (its guns still free), or its brain's.
const HELM_HOLD: StringName = &"hold"
const HELM_FREE: StringName = &"free"
const CAPITAL_HELMS: Array[StringName] = [HELM_HOLD, HELM_FREE]
const FREE_FLIGHT_PATH: String = "res://data/scenarios/free_flight.json"
## A launch bay's name begins so (M7-T08): `cobra_bay_<wing>_<door>`.
const LAUNCH_BAY_PREFIX: String = "cobra_bay_"
## Prop types a scenario may spawn (the caller maps each to a scene). Unknown types are an error, not a silent skip.
const PROP_TYPES: Array[StringName] = [&"nav_buoy", &"display_model"]
## A `jumpgates[]` entry's type (M6-T14): placed from `data/star_systems.json` beside the station's stand-in unless it gives a
## position.
const JUMPGATE: StringName = &"jumpgate"
## A mission's place in the New game list when its block gives no `order`.
const MISSION_ORDER: int = 100
const SANDBOX_PATH: String = "res://data/scenarios/combat_sandbox.json"
const ANCHORS: Array[StringName] = [&"player", &"origin"]
## A spawn and pool type that stands for one civilian hull drawn from the run's seed (M5-T30, D62).
const RANDOM_CIVILIAN: StringName = &"random_civilian"
## Where the drawn civilian's name goes in spawn names, objectives, cinematics and dialog lines.
const CIVILIAN_PLACEHOLDER: String = "{civilian}"


## Reads and validates the scenario at `path` (`res://` or `user://`).
static func load(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("%s: cannot open (%s)" % [path, error_string(FileAccess.get_open_error())])
	return parse(file.get_as_text(), path)


## Validates scenario JSON text; `source` names it in error messages.
static func parse(text: String, source: String = "scenario") -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _failure("%s: invalid JSON at line %d: %s" % [source, json.get_error_line(), json.get_error_message()])
	return from_data(json.data, source)


## Validates already parsed JSON data.
static func from_data(data: Variant, source: String = "scenario") -> Dictionary:
	if not (data is Dictionary):
		return _failure("%s: the root must be an object" % source)
	var root: Dictionary = data
	var stray: String = KeyCheck.problem(root, ROOT_KEYS, source)
	if not stray.is_empty():
		return _failure(stray)
	var scenario_id: Variant = root.get("scenario_id")
	if not (scenario_id is String) or (scenario_id as String).is_empty():
		return _failure("%s: scenario_id must be a non-empty string" % source)
	var system_id: Variant = root.get("system_id", "local")
	if not (system_id is String) or (system_id as String).is_empty():
		return _failure("%s: system_id must be a non-empty string" % source)
	var system := StringName(system_id as String)

	var player: Variant = root.get("player")
	if not (player is Dictionary):
		return _failure("%s: player must be an object" % source)
	var player_dict: Dictionary = player
	stray = KeyCheck.problem(player_dict, PLAYER_KEYS, "%s: player" % source)
	if not stray.is_empty():
		return _failure(stray)
	if not (player_dict.get("home", "") is String):
		return _failure("%s: player.home must be a dock's id (\"babylon5\") or \"none\"" % source)
	var player_type: Variant = player_dict.get("type", String(ShipCatalog.PLAYER_TYPE))
	if not (player_type is String) or not _is_ship_type(StringName(player_type as String)):
		return _failure("%s: player.type must be a ship type of the catalogue" % source)
	var launch_bay: Variant = _launch_bay(player_dict, source)
	if launch_bay is Dictionary:
		return launch_bay
	# A start in a launch bay puts the player on the station's rack; its position is only where a respawn without one would go.
	var player_pos: Variant = _universe_pos(player_dict.get("position", [0.0, 0.0, 0.0] if not (launch_bay as String).is_empty()
			else null), system)
	if player_pos == null:
		return _failure("%s: player.position must be [x, y, z] (numbers)" % source)
	var forward: Variant = _vector3(player_dict.get("forward", [0.0, 0.0, -1.0]))
	if forward == null or (forward as Vector3).is_zero_approx():
		return _failure("%s: player.forward must be a non-zero [x, y, z]" % source)
	var forward_unit: Vector3 = (forward as Vector3).normalized()
	var start_velocity: Variant = _vector3(player_dict.get("velocity", [0.0, 0.0, 0.0]))
	if start_velocity == null:
		return _failure("%s: player.velocity must be [x, y, z] (numbers)" % source)

	var props_raw: Variant = root.get("props", [])
	if not (props_raw is Array):
		return _failure("%s: props must be an array" % source)
	var props: Array[Dictionary] = []
	var names: Dictionary = {}
	var index: int = 0
	for raw: Variant in props_raw as Array:
		var where: String = "%s: props[%d]" % [source, index]
		index += 1
		if not (raw is Dictionary):
			return _failure("%s must be an object" % where)
		var entry: Dictionary = raw
		stray = KeyCheck.problem(entry, PROP_KEYS, where)
		if not stray.is_empty():
			return _failure(stray)
		var prop_type: Variant = entry.get("type")
		if not (prop_type is String) or not PROP_TYPES.has(StringName(prop_type as String)):
			return _failure("%s: type must be one of %s, got %s" % [where, PROP_TYPES, JSON.stringify(prop_type)])
		var prop_name: Variant = entry.get("name")
		if not (prop_name is String) or (prop_name as String).strip_edges().is_empty():
			return _failure("%s: name must be a non-empty string" % where)
		var key: String = (prop_name as String).to_lower()
		if names.has(key):
			return _failure("%s: duplicate name '%s' (targets are selected by name)" % [where, prop_name])
		names[key] = true
		var position: Variant = _universe_pos(entry.get("position"), system)
		if position == null:
			return _failure("%s: position must be [x, y, z] (numbers)" % where)
		var velocity: Variant = _vector3(entry.get("velocity", [0.0, 0.0, 0.0]))
		if velocity == null:
			return _failure("%s: velocity must be [x, y, z] (numbers)" % where)
		var prop: Dictionary = {"type": StringName(prop_type as String), "name": prop_name as String,
				"position": position as UniversePos, "velocity": velocity as Vector3}
		if prop["type"] == DisplayModel.TYPE:
			var asset: Variant = entry.get("asset")
			if not (asset is String) or not DisplayModel.ASSETS.has(asset):
				return _failure("%s: asset must be one of %s, got %s" % [where, DisplayModel.ASSETS, JSON.stringify(asset)])
			prop["asset"] = asset as String
		props.append(prop)

	var gates_raw: Variant = root.get("jumpgates", [])
	if not (gates_raw is Array):
		return _failure("%s: jumpgates must be an array" % source)
	var jumpgates: Array[Dictionary] = []
	for i: int in (gates_raw as Array).size():
		var where: String = "%s: jumpgates[%d]" % [source, i]
		var raw: Variant = (gates_raw as Array)[i]
		if not (raw is Dictionary):
			return _failure("%s must be an object" % where)
		stray = KeyCheck.problem(raw as Dictionary, JUMPGATE_KEYS, where)
		if not stray.is_empty():
			return _failure(stray)
		var gate_name: Variant = (raw as Dictionary).get("name")
		if not (gate_name is String) or (gate_name as String).strip_edges().is_empty():
			return _failure("%s: name must be a non-empty string" % where)
		if names.has((gate_name as String).to_lower()):
			return _failure("%s: duplicate name '%s' (targets are selected by name)" % [where, gate_name])
		names[(gate_name as String).to_lower()] = true
		var gate: Variant = _jumpgate(raw as Dictionary, gate_name as String, system, where)
		if gate is String:
			return _failure(gate as String)
		jumpgates.append(gate as Dictionary)

	var pools: Variant = _pools(root.get("pools", {}), source)
	if pools is String:
		return _failure(pools as String)
	var loop: Variant = _loop(root.get("loop", {}), source)
	if loop is String:
		return _failure(loop as String)
	var routes: Variant = _routes(root.get("routes", []), system, source)
	if routes is String:
		return _failure(routes as String)
	var spawns: Variant = _load_spawns(root.get("spawns", []), routes as Array[Route], pools as Dictionary, system, source)
	if spawns is String:
		return _failure(spawns as String)
	var wings: Variant = _wings(root.get("wings", []), spawns as Array[Dictionary], system, source)
	if wings is String:
		return _failure(wings as String)
	var at_load: Dictionary = _type_counts(spawns as Array[Dictionary])
	for type: StringName in at_load:
		if int(at_load[type]) > int((pools as Dictionary).get(type, 0)):
			return _failure("%s: spawns and wings: %d ships of %s at load but pools.%s holds %d" % [source, at_load[type], type,
					type, int((pools as Dictionary).get(type, 0))])
	var mission: Variant = _mission(root.get("mission", {}), system, source)
	if mission is String:
		return _failure(mission as String)
	var cinematics: Variant = root.get("cinematics", {})
	if not (cinematics is Dictionary):
		return _failure("%s: cinematics must be an object (shot id -> shot)" % source)
	for shot_id: Variant in cinematics as Dictionary:
		stray = CinematicShot.key_problem(shot_id, (cinematics as Dictionary)[shot_id])
		if not stray.is_empty():
			return _failure("%s: %s" % [source, stray])
	var waves: Variant = _waves(root.get("waves", []), pools as Dictionary, system, source, at_load)
	if waves is String:
		return _failure(waves as String)
	var wave_list: Array[Dictionary] = waves
	var unfit: String = _wing_hulls(wings as Array[Dictionary], spawns as Array[Dictionary], wave_list,
			StringName(player_type as String), source)
	if not unfit.is_empty():
		return _failure(unfit)
	if (loop as Dictionary)["from_wave"] > wave_list.size():
		return _failure("%s: loop.from_wave %d is beyond the %d waves" % [source, (loop as Dictionary)["from_wave"], wave_list.size()])

	var belts: Variant = _belts(root.get("asteroid_belts", []), system, source)
	if belts is String:
		return _failure(belts as String)
	var minefields: Variant = _minefields(root.get("minefields", []), system, source)
	if minefields is String:
		return _failure(minefields as String)
	var civilian_names: Variant = _civilian_names(root.get("civilian_names", {}), source)
	if civilian_names is String:
		return _failure(civilian_names as String)
	var frame: Variant = ScenarioFrame.parse(root.get("anchor"), root.get("epoch"), source)
	if frame is String:
		return _failure(frame as String)

	var station: Variant = _station(root.get("station", {}), source)
	if station is String:
		return _failure(station as String)
	var hud: Variant = _hud(root.get("hud", {}), source)
	if hud is String:
		return _failure(hud as String)

	var capitals: Variant = _capitals(root.get("capitals", []), source)
	if capitals is String:
		return _failure(capitals as String)

	var relations_raw: Variant = root.get("relations", [])
	if relations_raw is Array:
		for i: int in (relations_raw as Array).size():
			var rel: Variant = (relations_raw as Array)[i]
			if rel is Dictionary:
				stray = KeyCheck.problem(rel, RELATION_KEYS, "%s: relations[%d]" % [source, i])
				if not stray.is_empty():
					return _failure(stray)
	var relations: Variant = Factions.table().overrides_from(root.get("relations", []), "%s: relations" % source)
	if relations is String:
		return _failure(relations as String)

	var capital_orders: Variant = CapitalOrderRule.parse(root.get("capital_orders"), "%s: capital_orders" % source)
	if capital_orders is String:
		return _failure(capital_orders as String)

	var result: Dictionary = _empty()
	result["ok"] = true
	result["relations"] = relations
	result["capital_orders"] = capital_orders
	result["capitals"] = capitals
	result["scenario_id"] = StringName(scenario_id as String)
	result["system_id"] = system
	result["player"] = {"position": player_pos as UniversePos, "forward": forward_unit,
			"basis": basis_facing(forward_unit), "velocity": start_velocity as Vector3, "launch_bay": launch_bay as String,
			"home": home_id(player_dict.get("home", "") as String), "type": StringName(player_type as String)}
	result["props"] = props
	result["jumpgates"] = jumpgates
	result["pools"] = pools
	result["waves"] = wave_list
	result["loop"] = loop
	result["routes"] = routes
	result["spawns"] = spawns
	result["wings"] = wings
	result["mission"] = mission
	result["cinematics"] = cinematics
	result["belts"] = belts
	result["minefields"] = minefields
	result["station"] = station
	result["hud"] = hud
	result["civilian_names"] = civilian_names
	result["frame"] = frame
	return result


## Draws the hull of every `random_civilian` spawn from `seed_value` (M5-T30, D62) before the pools are built, so only that
## hull is pooled and a retry (same seed) flies the same ship. A Bokmai draws 1 to 3 pods from the same seed. The ship's name
## comes from the scenario's `civilian_names` for that hull and replaces `CIVILIAN_PLACEHOLDER` in spawn names, the mission
## block and the cinematics; `placeholders` keeps it for the dialog. Changes `scenario` in place.
static func resolve_random_civilian(scenario: Dictionary, seed_value: int) -> void:
	var pools: Dictionary = scenario.get("pools", {})
	if not pools.has(RANDOM_CIVILIAN):
		return
	var types: Array[StringName] = ShipCatalog.civilian_types()
	var hull: StringName = types[posmod(hash([seed_value, "random_civilian"]), types.size())]
	var names: PackedStringArray = (scenario.get("civilian_names", {}) as Dictionary).get(hull, PackedStringArray())
	var ship_name: String = names[posmod(hash([seed_value, "civilian_name"]), names.size())] if not names.is_empty() \
			else String(hull).replace("_", " ").to_upper()
	pools[hull] = int(pools.get(hull, 0)) + int(pools[RANDOM_CIVILIAN])
	pools.erase(RANDOM_CIVILIAN)
	var fill: Dictionary = {CIVILIAN_PLACEHOLDER: ship_name}
	for spawn: Dictionary in scenario.get("spawns", []):
		if spawn["type"] != RANDOM_CIVILIAN:
			continue
		spawn["type"] = hull
		if hull == &"brakiri_bokmai" and int(spawn.get("cargo_pods", -1)) < 0:
			spawn["cargo_pods"] = 1 + posmod(hash([seed_value, "cargo_pods"]), CargoPods.MAX_PODS)
	for spawn: Dictionary in scenario.get("spawns", []):
		spawn["name"] = fill_placeholders(spawn["name"], fill)
	scenario["mission"] = fill_placeholders(scenario.get("mission", {}), fill)
	scenario["cinematics"] = fill_placeholders(scenario.get("cinematics", {}), fill)
	scenario["placeholders"] = fill


## `value` with every placeholder of `fill` (text -> replacement) replaced in its strings, through arrays and dictionaries.
static func fill_placeholders(value: Variant, fill: Dictionary) -> Variant:
	if value is String:
		var text: String = value
		for key: String in fill:
			text = text.replace(key, String(fill[key]))
		return text
	if value is Array:
		var out: Array = (value as Array).duplicate()
		for i: int in out.size():
			out[i] = fill_placeholders(out[i], fill)
		return out
	if value is Dictionary:
		var out: Dictionary = (value as Dictionary).duplicate()
		for key: Variant in out:
			out[key] = fill_placeholders(out[key], fill)
		return out
	return value


static func _is_ship_type(type: StringName) -> bool:
	return type == RANDOM_CIVILIAN or ShipCatalog.has_type(type)


## `civilian_names` (M5-T30): civilian hull -> the names a drawn civilian of that hull may fly under; or an error string.
static func _civilian_names(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: civilian_names must be an object (civilian hull -> [names])" % source
	var out: Dictionary = {}
	for key: Variant in raw as Dictionary:
		var hull := StringName(str(key))
		if not ShipCatalog.is_civilian(hull):
			return "%s: civilian_names.%s is not a civilian hull (%s)" % [source, key, ShipCatalog.civilian_types()]
		var list: Variant = (raw as Dictionary)[key]
		var names := PackedStringArray()
		if list is Array:
			for n: Variant in list as Array:
				if n is String and not (n as String).strip_edges().is_empty():
					names.append((n as String).strip_edges())
		if names.is_empty() or not (list is Array) or names.size() != (list as Array).size():
			return "%s: civilian_names.%s must be a non-empty list of names" % [source, key]
		out[hull] = names
	return out


## `station` (M7-T12): the station's traffic at the start, `{"cargo_ferry": n}` with n from 0 to 12 (the cargo scene's cargo pods)
## and `{"reserve_traffic": true}` (M7-T13: the raids' and wings' ships are built at load); or an error string.
# The scenario's HUD options (M8-T08): a known key with a bool, or an error.
static func _hud(raw: Variant, source: String) -> Variant:
	if not raw is Dictionary:
		return "%s: hud must be an object" % source
	var stray: String = KeyCheck.problem(raw as Dictionary, HUD_KEYS, "%s: hud" % source)
	if not stray.is_empty():
		return stray
	for key: String in (raw as Dictionary).keys():
		if typeof((raw as Dictionary)[key]) != TYPE_BOOL:
			return "%s: hud.capital_markers must be true or false" % source
	return (raw as Dictionary).duplicate()


static func _station(raw: Variant, source: String) -> Variant:
	if not raw is Dictionary:
		return "%s: station must be an object" % source
	var stray: String = KeyCheck.problem(raw as Dictionary, STATION_KEYS, "%s: station" % source)
	if not stray.is_empty():
		return stray
	var out: Dictionary = {}
	for key: String in (raw as Dictionary).keys():
		var value: Variant = (raw as Dictionary)[key]
		if key == "reserve_traffic":
			if typeof(value) != TYPE_BOOL:
				return "%s: station.reserve_traffic must be true or false" % source
			out[key] = value
			continue
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT or float(value) != floorf(float(value)) or int(value) < 0 \
				or int(value) > CargoPodScene.MAX_PODS:
			return "%s: station.cargo_ferry must be a whole number from 0 to %d" % [source, CargoPodScene.MAX_PODS]
		out["cargo_ferry"] = int(value)
	return out


## `asteroid_belts[]` (M5-T29, D63): each belt's box, rock count and sizes; or an error string.
static func _belts(raw: Variant, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: asteroid_belts must be an array" % source
	var out: Array[Dictionary] = []
	for b: int in (raw as Array).size():
		var where: String = "%s: asteroid_belts[%d]" % [source, b]
		var entry: Variant = (raw as Array)[b]
		if not (entry is Dictionary):
			return "%s must be an object" % where
		var belt: Dictionary = entry
		var stray: String = KeyCheck.problem(belt, BELT_KEYS, where)
		if not stray.is_empty():
			return stray
		var centre: Variant = _universe_pos(belt.get("centre"), system)
		if centre == null:
			return "%s: centre must be [x, y, z] (numbers)" % where
		var size: Variant = _vector3(belt.get("size"))
		if size == null or (size as Vector3).x <= 0.0 or (size as Vector3).y <= 0.0 or (size as Vector3).z <= 0.0:
			return "%s: size must be [x, y, z], each above 0" % where
		var count: Variant = belt.get("count")
		if not (count is float or count is int) or int(count) < 1 or float(count) != floorf(float(count)):
			return "%s: count must be a whole number of at least 1" % where
		var radii: Variant = belt.get("radius_m")
		if not (radii is Array) or (radii as Array).size() != 2 or not ((radii as Array)[0] is float or (radii as Array)[0] is int) \
				or not ((radii as Array)[1] is float or (radii as Array)[1] is int) or float((radii as Array)[0]) <= 0.0 \
				or float((radii as Array)[1]) < float((radii as Array)[0]):
			return "%s: radius_m must be [min, max] with 0 < min <= max" % where
		var gap: Variant = belt.get("min_gap_m", 0.0)
		if not (gap is float or gap is int) or float(gap) < 0.0:
			return "%s: min_gap_m must be a number of at least 0" % where
		var seed_value: Variant = belt.get("seed", 1)
		if not (seed_value is float or seed_value is int):
			return "%s: seed must be a number" % where
		var lane: Variant = belt.get("lane_m", 0.0)
		if not (lane is float or lane is int) or float(lane) < 0.0:
			return "%s: lane_m must be a number of at least 0" % where
		out.append({"centre": centre as UniversePos, "size": size as Vector3, "count": int(count),
				"radius_m": Vector2(float((radii as Array)[0]), float((radii as Array)[1])), "seed": int(seed_value),
				"min_gap_m": float(gap), "lane_m": float(lane)})
	return out


## `minefields[]` (M10-T15, Q20): each field's anchor (`centre`) and its `MineFieldPlan` entry (`faction`, `kind`, `pattern` and
## the pattern's numbers, `seed`, `min_gap_m`); or an error string. The mines lie round the anchor by the entry's own numbers.
static func _minefields(raw: Variant, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: minefields must be an array" % source
	var out: Array[Dictionary] = []
	for m: int in (raw as Array).size():
		var where: String = "%s: minefields[%d]" % [source, m]
		var entry: Variant = (raw as Array)[m]
		if not (entry is Dictionary):
			return "%s must be an object" % where
		var field: Dictionary = (entry as Dictionary).duplicate()
		var stray: String = KeyCheck.problem(field, MineFieldPlan.ENTRY_KEYS, where)
		if not stray.is_empty():
			return stray
		var centre: Variant = _universe_pos(field.get("centre"), system)
		if centre == null:
			return "%s: centre must be [x, y, z] (numbers)" % where
		field["centre"] = [0, 0, 0]
		if not Factions.is_known(StringName(str(field.get("faction", "")))):
			return "%s: faction must be a known faction, got %s" % [where, JSON.stringify(field.get("faction"))]
		var problem: String = MineFieldPlan.problem(field)
		if not problem.is_empty():
			return "%s: %s" % [where, problem]
		field["id"] = str(field.get("id", "%s_%d" % [source.get_file().get_basename(), m]))
		out.append({"anchor": centre as UniversePos, "entry": field})
	return out


## The `mission` block (D51), or an error string: `{}` when absent. Strings are checked for type only (the script and the
## dialog file are loaded by the mission runner), the objectives by `ObjectiveBook.declare`.
static func _mission(raw: Variant, system: StringName, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: mission must be an object" % source
	var block: Dictionary = raw
	if block.is_empty():
		return {}
	var stray: String = KeyCheck.problem(block, MISSION_KEYS, "%s: mission" % source)
	if not stray.is_empty():
		return stray
	var out: Dictionary = {}
	for key: String in ["title", "briefing", "script", "dialog"]:
		var value: Variant = block.get(key, "")
		if not (value is String):
			return "%s: mission.%s must be a string" % [source, key]
		out[key] = (value as String).strip_edges() if key != "briefing" else value as String
	var objectives: Variant = block.get("objectives", [])
	var problem: String = ObjectiveBook.new().declare(objectives, system)
	if not problem.is_empty():
		return "%s: mission.%s" % [source, problem]
	out["objectives"] = objectives
	var closing: Variant = _closing_lines(block.get("closing_lines", {}), source)
	if closing is String:
		return closing
	out["closing_lines"] = closing
	var order: Variant = block.get("order", MISSION_ORDER)
	if not (order is float or order is int):
		return "%s: mission.order must be a number" % source
	out["order"] = int(order)  # its place in the New game list, lowest first (M8 D79: the tutorial leads)
	return out


## A mission's closing lines: the line to say as it ends, by the result's reason or by "success" / "failure"; or an error string.
static func _closing_lines(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: mission.closing_lines must be an object (reason, success or failure -> line id)" % source
	var out: Dictionary = {}
	for key: Variant in raw as Dictionary:
		var line_id: Variant = (raw as Dictionary)[key]
		if not (line_id is String) or (line_id as String).strip_edges().is_empty():
			return "%s: mission.closing_lines.%s must be a line id" % [source, key]
		out[str(key)] = StringName((line_id as String).strip_edges())
	return out


## One spawn by the scenario's rules (a mission's `m.spawn`, M5-T05), or an error string naming `where`.
static func parse_spawn(raw: Variant, where: String, system: StringName) -> Variant:
	return _spawn(raw, where, system, MISSION_SPAWN_KEYS)


## `wings[]` (M3-T10): each wing's declaration, its members appended to `spawns`, or an error string. `leader` is "player",
## a spawn's name, or absent (the first ship leads). `faction`, when given, must be every member's. `formation` is a `Formation.NAMES` word, default
## finger_four; `order` an `AiContext.ORDER_WORDS` word, default cover for a player-led wing, else engage.
static func _wings(raw: Variant, spawns: Array[Dictionary], system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: wings must be an array" % source
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for w: int in (raw as Array).size():
		var where: String = "%s: wings[%d]" % [source, w]
		var entry: Variant = (raw as Array)[w]
		if not (entry is Dictionary):
			return "%s must be an object" % where
		var wing: Dictionary = entry
		var stray: String = KeyCheck.problem(wing, WING_KEYS, where)
		if not stray.is_empty():
			return stray
		var wing_name: Variant = wing.get("name")
		if not (wing_name is String) or (wing_name as String).strip_edges().is_empty():
			return "%s.name must be a non-empty string" % where
		var key: String = (wing_name as String).strip_edges().to_lower()
		if seen.has(key):
			return "%s.name '%s' is declared twice" % [where, wing_name]
		seen[key] = true
		var faction: Variant = wing.get("faction", "")
		if not (faction is String) or (not (faction as String).is_empty() and not Factions.is_known(StringName(faction as String))):
			return "%s.faction must be a known faction, got %s" % [where, JSON.stringify(faction)]
		var shape: Variant = wing.get("formation", String(Formation.NAMES[Formation.Shape.FINGER_FOUR]))
		var shape_value: int = Formation.shape_from_name(shape as String) if shape is String else -1
		if shape_value < 0:
			return "%s.formation must be one of %s, got %s" % [where, ", ".join(PackedStringArray(Formation.NAMES)), JSON.stringify(shape)]
		var leader: Variant = wing.get("leader", "")
		if not (leader is String):
			return "%s.leader must be \"player\" or a spawn's name" % where
		var default_order: AiContext.Order = AiContext.Order.COVER_ME if leader == "player" else AiContext.Order.ENGAGE_AT_WILL
		var order_word: Variant = wing.get("order", String(AiContext.order_word(default_order)))
		var order: int = AiContext.order_from_word(order_word as String) if order_word is String else -1
		if order < 0:
			return "%s.order must be one of %s, got %s" % [where, ", ".join(PackedStringArray(AiContext.ORDER_WORDS)), JSON.stringify(order_word)]
		var wing_home: Variant = wing.get("home", "")
		if not (wing_home is String):
			return "%s.home must be a dock's id (\"babylon5\", a capital ship's name) or \"none\"" % where
		var flight: Variant = wing.get("flight", false)
		if not (flight is bool):
			return "%s.flight must be true or false" % where
		var press: Variant = wing.get("press", false)
		if not (press is bool):
			return "%s.press must be true or false" % where
		if flight and leader != "player" and not (leader as String).is_empty():
			return "%s: a wing of flights names no leader but \"player\": the first ship of each flight leads it" % where
		var members_raw: Variant = wing.get("members", [])
		if not (members_raw is Array):
			return "%s.members must be an array" % where
		var names := PackedStringArray()
		for spawn: Dictionary in spawns:
			names.append(String(spawn["name"]).to_lower())
		for i: int in (members_raw as Array).size():
			var at: String = "%s.members[%d]" % [where, i]
			var member_raw: Variant = (members_raw as Array)[i]
			if member_raw is Dictionary and not (member_raw as Dictionary).has("wing"):
				member_raw = (member_raw as Dictionary).duplicate()
				member_raw["wing"] = wing_name
			var member: Variant = _spawn(member_raw, at, system)
			if member is String:
				return member
			if String((member as Dictionary)["wing"]).to_lower() != key:
				return "%s.wing must be its wing's name (%s) or left out" % [at, wing_name]
			var m: Dictionary = member
			m["invulnerable"] = false
			m["route"] = ""
			if not (faction as String).is_empty() and ShipCatalog.faction_for(m["type"]) != StringName(faction as String):
				return "%s: a %s flies for %s, not the wing's faction %s" % [at, m["type"], ShipCatalog.faction_for(m["type"]), faction]
			spawns.append(m)
			names.append(String(m["name"]).to_lower())
		if leader != "player" and not (leader as String).is_empty() and not names.has((leader as String).to_lower()):
			return "%s.leader '%s' is not a spawn of this scenario (\"player\", or the name of a spawn or member)" % [where, leader]
		out.append({"name": (wing_name as String).strip_edges(), "faction": StringName(faction as String),
				"leader": leader as String, "formation": shape_value, "order": order, "home": home_id(wing_home as String),
				"flight": flight as bool, "press": press as bool})
	return out


## The wing-hull rule (M10 Q120): only Starfuries and Thunderbolts fly in a Starfury wing, so every wing the spawns and waves
## fill holds wing hulls only or none, and a wing the player leads holds wing hulls with the player in one. "" or an error.
static func _wing_hulls(wings: Array[Dictionary], spawns: Array[Dictionary], waves: Array[Dictionary], player_type: StringName,
		source: String) -> String:
	var all: Array[Dictionary] = spawns.duplicate()
	for wave: Dictionary in waves:
		all.append_array(wave["spawns"] as Array[Dictionary])
	var types_by_wing: Dictionary = {}  # lowered wing name -> {"wing": [types], "other": [types]}
	for d: Dictionary in wings:
		if String(d["leader"]) == "player":
			types_by_wing[String(d["name"]).to_lower()] = {"wing": [] as Array[StringName], "other": [] as Array[StringName],
					"player": true}
	for spawn: Dictionary in all:
		var key: String = String(spawn.get("wing", "")).to_lower()
		if key.is_empty():
			continue
		if not types_by_wing.has(key):
			types_by_wing[key] = {"wing": [] as Array[StringName], "other": [] as Array[StringName], "player": false}
		var type: StringName = spawn["type"]
		var side: Array[StringName] = types_by_wing[key]["wing" if ShipCatalog.is_wing_hull(type) else "other"]
		if not side.has(type):
			side.append(type)
	for key: String in types_by_wing:
		var seen: Dictionary = types_by_wing[key]
		var led: bool = seen["player"]
		if led and not ShipCatalog.is_wing_hull(player_type):
			return "%s: wing %s is led by the player in a %s: only a Starfury or a Thunderbolt leads a wing (Q120)" % [source,
					key.to_upper(), player_type]
		if (led or not (seen["wing"] as Array).is_empty()) and not (seen["other"] as Array).is_empty():
			var fliers := PackedStringArray(["the player"] if led else [])
			for type: StringName in seen["wing"]:
				fliers.append(String(type))
			var others := PackedStringArray()
			for type: StringName in seen["other"]:
				others.append(String(type))
			return "%s: wing %s mixes %s with %s: only Starfuries and Thunderbolts fly in a Starfury wing (Q120)" % [source,
					key.to_upper(), ", ".join(others), ", ".join(fliers)]
	return ""


## `pools`: ship type -> count (whole, 0 or more), or an error string. Any `ShipCatalog` type may be named.
static func _pools(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: pools must be an object" % source
	var out: Dictionary = {}
	for key: Variant in (raw as Dictionary).keys():
		var where: String = "%s: pools.%s" % [source, str(key)]
		if not _is_ship_type(StringName(str(key))):
			return "%s: unknown ship type (expected one of %s or %s)" % [where, ShipCatalog.types(), RANDOM_CIVILIAN]
		var count: Variant = (raw as Dictionary)[key]
		if typeof(count) != TYPE_FLOAT and typeof(count) != TYPE_INT or float(count) != floorf(float(count)) or int(count) < 0:
			return "%s must be a whole number, 0 or more" % where
		out[StringName(str(key))] = int(count)
	return out


## `loop`: `{"from_wave": 3, "add_per_loop": 1}`, or an error string. Absent = no loop (`from_wave` 0).
static func _loop(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: loop must be an object" % source
	var loop: Dictionary = raw
	var stray: String = KeyCheck.problem(loop, LOOP_KEYS, "%s: loop" % source)
	if not stray.is_empty():
		return stray
	var from_wave: Variant = loop.get("from_wave", 0)
	if typeof(from_wave) != TYPE_FLOAT and typeof(from_wave) != TYPE_INT or float(from_wave) != floorf(float(from_wave)) or int(from_wave) < 0:
		return "%s: loop.from_wave must be a whole number, 0 or more (1 = the first wave)" % source
	var add: Variant = loop.get("add_per_loop", 1)
	if typeof(add) != TYPE_FLOAT and typeof(add) != TYPE_INT or float(add) != floorf(float(add)) or int(add) < 0:
		return "%s: loop.add_per_loop must be a whole number, 0 or more" % source
	var step: Variant = loop.get("skill_step", 0.0)
	if not _is_number(step) or float(step) < 0.0 or float(step) > 1.0:
		return "%s: loop.skill_step must be a number 0-1" % source
	return {"from_wave": int(from_wave), "add_per_loop": int(add), "skill_step": float(step)}


## A wave's `skill` or `aggression` range (M3-T13): `[low, high]`, each a rank or level name or a number 0-1, low first; absent:
## Vector2(-1, -1). Returns the range or an error string.
static func _temper_range(wave: Dictionary, key: String, where: String) -> Variant:
	if not wave.has(key):
		return Vector2(-1.0, -1.0)
	var raw: Variant = wave[key]
	if not (raw is Array) or (raw as Array).size() != 2:
		return "%s.%s must be [low, high]" % [where, key]
	var parse := AiTemperament.parse_skill if key == "skill" else AiTemperament.parse_aggression
	var lo: float = float(parse.call((raw as Array)[0]))
	var hi: float = float(parse.call((raw as Array)[1]))
	if lo < 0.0 or hi < 0.0 or lo > hi:
		return "%s.%s must be [low, high], names or numbers 0-1 with low <= high, got %s" % [where, key, JSON.stringify(raw)]
	return Vector2(lo, hi)


## `routes[]` as `Route`s, or an error string. The spawner sets `pace_id`.
static func _routes(raw: Variant, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: routes must be an array" % source
	var out: Array[Route] = []
	for r: int in (raw as Array).size():
		var where: String = "%s: routes[%d]" % [source, r]
		var entry: Variant = (raw as Array)[r]
		if not (entry is Dictionary):
			return "%s must be an object" % where
		var data: Dictionary = entry
		var stray: String = KeyCheck.problem(data, ROUTE_KEYS, where)
		if not stray.is_empty():
			return stray
		var route_name: Variant = data.get("name")
		if not (route_name is String) or (route_name as String).strip_edges().is_empty():
			return "%s.name must be a non-empty string" % where
		for other: Route in out:
			if other.name == route_name:
				return "%s.name: duplicate route '%s'" % [where, route_name]
		var cruise: Variant = data.get("cruise_mps", Route.DEFAULT_CRUISE_MPS)
		if not _is_number(cruise) or float(cruise) <= 0.0:
			return "%s.cruise_mps must be a number above 0" % where
		var pace: Variant = data.get("pace", String(Route.PACE_PLAYER))
		if not (pace is String) or not Route.PACE_WORDS.has(StringName(pace as String)):
			return "%s.pace must be one of %s, got %s" % [where, ", ".join(PackedStringArray(Route.PACE_WORDS)), JSON.stringify(pace)]
		var loop: Variant = data.get("loop", false)
		if typeof(loop) != TYPE_BOOL:
			return "%s.loop must be true or false" % where
		var points: Variant = data.get("waypoints")
		if not (points is Array) or (points as Array).is_empty():
			return "%s.waypoints must be a non-empty array" % where
		var route := Route.new()
		route.name = route_name as String
		route.cruise_mps = float(cruise)
		route.pace = StringName(pace as String)
		route.loop = loop as bool
		for i: int in (points as Array).size():
			var at: String = "%s.waypoints[%d]" % [where, i]
			var point: Variant = (points as Array)[i]
			if not (point is Dictionary):
				return "%s must be an object" % at
			stray = KeyCheck.problem(point as Dictionary, WAYPOINT_KEYS, at)
			if not stray.is_empty():
				return stray
			var position: Variant = _universe_pos((point as Dictionary).get("position"), system)
			if position == null:
				return "%s.position must be [x, y, z] (numbers)" % at
			var demo: Variant = (point as Dictionary).get("demo", "")
			if not (demo is String) or (not (demo as String).is_empty() and not Manoeuvres.NAMES.has(StringName(demo as String))):
				return "%s.demo must be one of %s, got %s" % [at, ", ".join(PackedStringArray(Manoeuvres.NAMES)), JSON.stringify(demo)]
			var hold: Variant = (point as Dictionary).get("hold_s", 0.0)
			if not _is_number(hold) or float(hold) < 0.0:
				return "%s.hold_s must be a number, 0 or more" % at
			route.add(position as UniversePos, StringName(demo as String), float(hold))
		out.append(route)
	return out


## `spawns[]`, the ships placed when the scenario loads (a wave spawn's fields, plus `invulnerable` and `route`), or an error
## string. Together they must fit the pools.
static func _load_spawns(raw: Variant, routes: Array[Route], pools: Dictionary, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: spawns must be an array" % source
	var out: Array[Dictionary] = []
	var route_names := PackedStringArray()
	for route: Route in routes:
		route_names.append(route.name)
	for i: int in (raw as Array).size():
		var where: String = "%s: spawns[%d]" % [source, i]
		var spawn: Variant = _spawn((raw as Array)[i], where, system, LOAD_SPAWN_KEYS)
		if spawn is String:
			return spawn
		var entry: Dictionary = (raw as Array)[i]
		var invulnerable: Variant = entry.get("invulnerable", false)
		if typeof(invulnerable) != TYPE_BOOL:
			return "%s.invulnerable must be true or false" % where
		var route: Variant = entry.get("route", "")
		if route == null:
			route = ""
		if not (route is String):
			return "%s.route must be the name of a route" % where
		if not (route as String).is_empty():
			if not route_names.has(route as String):
				return "%s.route '%s' is not a route of this scenario (%s)" % [where, route,
						", ".join(route_names) if not route_names.is_empty() else "none"]
			if str(((spawn as Dictionary)["behaviour"] as Dictionary).get("type", "")) != "ai":
				return "%s.route needs an \"ai\" behaviour (an AiPilot leads it)" % where
		(spawn as Dictionary)["invulnerable"] = invulnerable as bool
		(spawn as Dictionary)["route"] = route as String
		out.append(spawn as Dictionary)
	var counts: Dictionary = _type_counts(out)
	for type: StringName in counts:
		if int(counts[type]) > int(pools.get(type, 0)):
			return "%s: spawns: %d ships of %s but pools.%s holds %d" % [source, counts[type], type, type, int(pools.get(type, 0))]
	return out


## Ship type -> how many of `spawns` take one.
static func _type_counts(spawns: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for spawn: Dictionary in spawns:
		out[spawn["type"]] = int(out.get(spawn["type"], 0)) + 1
	return out


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT


## `waves[]`, or an error string. `at_load` (type -> count) is what the ships placed at load already hold of each pool.
static func _waves(raw: Variant, pools: Dictionary, system: StringName, source: String, at_load: Dictionary = {}) -> Variant:
	if not (raw is Array):
		return "%s: waves must be an array" % source
	var out: Array[Dictionary] = []
	for w: int in (raw as Array).size():
		var where: String = "%s: waves[%d]" % [source, w]
		var wave: Variant = (raw as Array)[w]
		if not (wave is Dictionary):
			return "%s must be an object" % where
		var wave_name: Variant = (wave as Dictionary).get("name")
		if not (wave_name is String) or (wave_name as String).strip_edges().is_empty():
			return "%s: name must be a non-empty string" % where
		var stray: String = KeyCheck.problem(wave as Dictionary, WAVE_KEYS, where)
		if not stray.is_empty():
			return stray
		var delay: Variant = (wave as Dictionary).get("delay_s", 5.0)
		if typeof(delay) != TYPE_FLOAT and typeof(delay) != TYPE_INT or float(delay) < 0.0:
			return "%s: delay_s must be a number, 0 or more" % where
		var spawns_raw: Variant = (wave as Dictionary).get("spawns")
		if not (spawns_raw is Array) or (spawns_raw as Array).is_empty():
			return "%s: spawns must be a non-empty array" % where
		var spawns: Array[Dictionary] = []
		for i: int in (spawns_raw as Array).size():
			var spawn: Variant = _spawn((spawns_raw as Array)[i], "%s.spawns[%d]" % [where, i], system)
			if spawn is String:
				return spawn
			spawns.append(spawn as Dictionary)
		var type_counts: Dictionary = _type_counts(spawns)
		for type: StringName in type_counts:
			var held: int = int(at_load.get(type, 0))
			if int(type_counts[type]) + held > int(pools.get(type, 0)):
				var also: String = " and %d ship%s at load" % [held, "" if held == 1 else "s"] if held > 0 else ""
				return "%s: %d spawns of %s%s but pools.%s holds %d" % [where, type_counts[type], type, also, type,
						int(pools.get(type, 0))]
		var skill: Variant = _temper_range(wave as Dictionary, "skill", where)
		if skill is String:
			return skill
		var aggression: Variant = _temper_range(wave as Dictionary, "aggression", where)
		if aggression is String:
			return aggression
		out.append({"name": wave_name as String, "delay_s": float(delay), "spawns": spawns, "skill": skill as Vector2,
				"aggression": aggression as Vector2})
	return out


## `capitals[]` (M10-T64): capital ships placed at load and held where they stand (the ship line-up), or an error string.
static func _capitals(raw: Variant, source: String) -> Variant:
	if not (raw is Array):
		return "%s: capitals must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: capitals[%d]" % [source, i]
		if not ((raw as Array)[i] is Dictionary):
			return "%s must be an object" % where
		var entry: Dictionary = (raw as Array)[i]
		var stray: String = KeyCheck.problem(entry, CAPITAL_KEYS, where)
		if not stray.is_empty():
			return stray
		var type: Variant = entry.get("type")
		if not (type is String) or ShipCatalog.entry_text(StringName(type as String), "role") != "capital":
			return "%s: type must be a capital in the catalogue, got %s" % [where, JSON.stringify(type)]
		var offset: Variant = _vector3(entry.get("offset", [0.0, 0.0, 0.0]))
		var forward: Variant = _vector3(entry.get("forward", [0.0, 0.0, -1.0]))
		if offset == null or forward == null or (forward as Vector3).is_zero_approx():
			return "%s: offset and forward must be [x, y, z] (numbers), forward not zero" % where
		var helm: Variant = entry.get("helm", String(HELM_HOLD))
		if not (helm is String) or not CAPITAL_HELMS.has(StringName(helm as String)):
			return "%s: helm must be one of %s, got %s" % [where, ", ".join(PackedStringArray(CAPITAL_HELMS)), JSON.stringify(helm)]
		out.append({"type": StringName(type as String), "name": str(entry.get("name", "")),
				"offset": offset as Vector3, "forward": forward as Vector3, "standin": bool(entry.get("standin", false)),
				"hangar": bool(entry.get("hangar", true)), "helm": StringName(helm as String)})
	return out


## One spawn, or an error string. The behaviour is checked by building it once (its own errors are returned with the path).
static func _spawn(raw: Variant, where: String, system: StringName, extra_keys: Array[StringName] = []) -> Variant:
	if not (raw is Dictionary):
		return "%s must be an object" % where
	var entry: Dictionary = raw
	var stray: String = KeyCheck.problem(entry, SPAWN_KEYS + extra_keys, where)
	if not stray.is_empty():
		return stray
	var type: Variant = entry.get("type")
	if not (type is String) or not _is_ship_type(StringName(type as String)):
		return "%s: type must be one of %s or %s, got %s" % [where, ShipCatalog.types(), RANDOM_CIVILIAN, JSON.stringify(type)]
	var anchor: Variant = entry.get("anchor", "player")
	if not (anchor is String) or not ANCHORS.has(StringName(anchor as String)):
		return "%s: anchor must be one of %s, got %s" % [where, ANCHORS, JSON.stringify(anchor)]
	var offset: Variant = _vector3(entry.get("offset", [0.0, 0.0, 0.0]))
	if offset == null:
		return "%s: offset must be [x, y, z] (numbers)" % where
	var velocity: Variant = _vector3(entry.get("velocity", [0.0, 0.0, 0.0]))
	if velocity == null:
		return "%s: velocity must be [x, y, z] (numbers)" % where
	var at_s: Variant = entry.get("at_s", 0.0)
	if typeof(at_s) != TYPE_FLOAT and typeof(at_s) != TYPE_INT or float(at_s) < 0.0:
		return "%s: at_s must be a number, 0 or more" % where
	var behaviour: Variant = entry.get("behaviour", {"type": "idle"})
	var made: Dictionary = BrainFactory.from_behaviour(behaviour, UniversePos.new(0.0, 0.0, 0.0, system), 0)
	if not bool(made["ok"]):
		return "%s: %s" % [where, String(made["error"])]
	var wing: Variant = entry.get("wing", "")
	if not (wing is String):
		return "%s.wing must be a wing's name" % where
	if not (wing as String).strip_edges().is_empty() and not (made["brain"] is AiPilot):
		return "%s.wing needs an \"ai\" behaviour (a wing's members fly an AiPilot)" % where
	var pods: Variant = entry.get("cargo_pods", -1)
	if typeof(pods) != TYPE_FLOAT and typeof(pods) != TYPE_INT or float(pods) != floorf(float(pods)) \
			or int(pods) < -1 or int(pods) > CargoPods.MAX_PODS:
		return "%s: cargo_pods must be a whole number from 0 to %d" % [where, CargoPods.MAX_PODS]
	var forward: Variant = _vector3(entry.get("forward", [0.0, 0.0, 0.0]))
	if forward == null:
		return "%s: forward must be [x, y, z] (numbers)" % where
	var home: Variant = entry.get("home", "")
	if not (home is String):
		return "%s: home must be a dock's id (\"babylon5\", a capital ship's name) or \"none\"" % where
	return {"type": StringName(type as String), "name": str(entry.get("name", "")), "anchor": StringName(anchor as String),
			"offset": offset as Vector3, "velocity": velocity as Vector3, "at_s": float(at_s), "behaviour": behaviour,
			"wing": (wing as String).strip_edges(), "cargo_pods": int(pods), "forward": forward as Vector3,
			"home": home_id(home as String), "home_set": entry.has("home")}


## An orientation whose forward axis (-Z) points along `forward`, up as close to +Y as possible.
static func basis_facing(forward: Vector3) -> Basis:
	var f: Vector3 = forward.normalized()
	var up: Vector3 = Vector3.UP if absf(f.dot(Vector3.UP)) < 0.999 else Vector3.BACK
	return Basis.looking_at(f, up)


# A `jumpgates[]` entry (M6-T14, M6-T09): `position` [x, y, z] puts it there; else `Main` puts it on the rail of the star-system
# place `place` (default "jumpgate") from the ephemeris, its front (-Z, the way its arrivals leave) toward the place `from`
# (default "babylon5") unless `facing` is given. Only when the system cannot place it does it stand `bearing` (default
# [0, 0, -1]) from `station` ([0, 0, 0] unless given) at the data's distance between the two. Returns the entry or why it is
# wrong.
static func _jumpgate(entry: Dictionary, prop_name: String, system: StringName, where: String) -> Variant:
	var position: Variant = null
	if entry.has("position"):
		position = _universe_pos(entry["position"], system)
		if position == null:
			return "%s: position must be [x, y, z] (numbers)" % where
	var station: Variant = _universe_pos(entry.get("station", [0.0, 0.0, 0.0]), system)
	if station == null:
		return "%s: station must be [x, y, z] (numbers)" % where
	var bearing: Variant = _vector3(entry.get("bearing", [0.0, 0.0, -1.0]))
	if bearing == null or (bearing as Vector3).is_zero_approx():
		return "%s: bearing must be a non-zero [x, y, z]" % where
	var facing: Variant = _vector3(entry["facing"]) if entry.has("facing") else -(bearing as Vector3)
	if facing == null or (facing as Vector3).is_zero_approx():
		return "%s: facing must be a non-zero [x, y, z]" % where
	for key: String in ["place", "from"]:
		if entry.has(key) and (not (entry[key] is String) or (entry[key] as String).strip_edges().is_empty()):
			return "%s: %s must be a star-system place id" % [where, key]
	return {"type": JUMPGATE, "name": prop_name, "position": position, "velocity": Vector3.ZERO,
			"place": StringName(str(entry.get("place", "jumpgate"))), "from": StringName(str(entry.get("from", "babylon5"))),
			"station": station, "bearing": (bearing as Vector3).normalized(), "facing": (facing as Vector3).normalized()}


## Three finite numbers -> UniversePos in `system`, or null. Validated here so UniversePos.from_array never errors.
static func _universe_pos(value: Variant, system: StringName) -> Variant:
	var parts: Variant = _numbers3(value)
	if parts == null:
		return null
	var p: PackedFloat64Array = parts
	return UniversePos.new(p[0], p[1], p[2], system)


static func _vector3(value: Variant) -> Variant:
	var parts: Variant = _numbers3(value)
	if parts == null:
		return null
	var p: PackedFloat64Array = parts
	return Vector3(p[0], p[1], p[2])


static func _numbers3(value: Variant) -> Variant:
	if not (value is Array) or (value as Array).size() != 3:
		return null
	var out := PackedFloat64Array()
	for v: Variant in value as Array:
		if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
			return null
		var f: float = float(v)
		if is_nan(f) or is_inf(f):
			return null
		out.append(f)
	return out


## A scenario's `home` as a dock's id (M8-T06): lower case, &"" for none (`""` or `"none"`).
static func home_id(raw: String) -> StringName:
	var word: String = raw.strip_edges().to_lower()
	return &"" if word == "none" else StringName(word)


## The player's launch bay (M7-T08, D76): `player.launch_bay` ("cobra_bay_<wing>_<door>"), or `player.launch` ({"wing", "door"})
## written as that name; "" when the scenario starts in flight, or a failure dictionary.
static func _launch_bay(player: Dictionary, source: String) -> Variant:
	var named: Variant = player.get("launch_bay")
	var parts: Variant = player.get("launch")
	if named != null and parts != null:
		return _failure("%s: player takes launch_bay or launch, not both" % source)
	if named != null:
		if not (named is String) or not (named as String).begins_with(LAUNCH_BAY_PREFIX):
			return _failure("%s: player.launch_bay must name a bay, \"%s<wing>_<door>\"" % [source, LAUNCH_BAY_PREFIX])
		return named
	if parts == null:
		return ""
	if parts is Dictionary:
		var stray: String = KeyCheck.problem(parts, LAUNCH_KEYS, "%s: player.launch" % source)
		if not stray.is_empty():
			return _failure(stray)
	if not (parts is Dictionary) or not ((parts as Dictionary).get("wing") is String) or not _is_door((parts as Dictionary).get("door")):
		return _failure("%s: player.launch must be {\"wing\": \"alpha\", \"door\": 1 to 6}" % source)
	return "%s%s_%d" % [LAUNCH_BAY_PREFIX, ((parts as Dictionary)["wing"] as String).to_lower(), int((parts as Dictionary)["door"])]


# A launch door is a whole number from 1 to the arm's six (JSON numbers arrive as floats, so 3.0 is a 3).
static func _is_door(value: Variant) -> bool:
	return _is_number(value) and is_equal_approx(float(value), roundf(float(value))) and float(value) >= 1.0 and float(value) <= 6.0


static func _empty() -> Dictionary:
	return {"ok": false, "error": "", "scenario_id": &"", "system_id": &"local",
			"player": {"position": UniversePos.new(), "forward": Vector3.FORWARD, "basis": Basis.IDENTITY,
					"velocity": Vector3.ZERO, "launch_bay": "", "home": &""},
			"props": [] as Array[Dictionary], "jumpgates": [] as Array[Dictionary], "pools": {}, "waves": [] as Array[Dictionary],
			"loop": {"from_wave": 0, "add_per_loop": 1}, "routes": [] as Array[Route], "spawns": [] as Array[Dictionary],
			"wings": [] as Array[Dictionary], "mission": {}, "cinematics": {}, "belts": [] as Array[Dictionary],
			"minefields": [] as Array[Dictionary], "civilian_names": {}, "placeholders": {}, "station": {}, "hud": {}, "relations": [] as Array[Dictionary],
			"capitals": [] as Array[Dictionary], "capital_orders": {}}


static func _failure(message: String) -> Dictionary:
	var result: Dictionary = _empty()
	result["error"] = message
	return result

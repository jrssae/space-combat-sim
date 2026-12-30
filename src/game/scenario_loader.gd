class_name ScenarioLoader
extends RefCounted
## Reads a scenario file (`data/scenarios/*.json`) into a validated spawn list; pure, never touches the scene tree.
## The caller spawns every entry through `World.spawn()`; positions stay `UniversePos`, never squeezed through a float32.
## Every block's keys, types and defaults, and the result's shape: `docs/missions/scenario-schema.md`.
## Errors are returned (`{"ok": false, "error": "<source>: <what is wrong>"}`), not pushed: the caller decides how loud.

## The keys each block read here accepts (`ScenarioSchemaDoc` renders them; any other key is an error, `KeyCheck`). The other
## blocks are read, with their keys, by `ScenarioPlaces`, `ScenarioShips`, `ScenarioWings` and `ScenarioFleets`; `ScenarioValues` holds the
## value readers they share.
const ROOT_KEYS: Array[StringName] = [&"scenario_id", &"title", &"description", &"system_id", &"player", &"props", &"jumpgates", &"pools",
		&"loop", &"routes", &"spawns", &"wings", &"mission", &"cinematics", &"waves", &"asteroid_belts", &"minefields",
		&"civilian_names", &"anchor", &"epoch", &"station", &"hud", &"capitals", &"fleets", &"platforms", &"relations", &"capital_orders",
		&"enemy_objective"]
const PLAYER_KEYS: Array[StringName] = [&"position", &"forward", &"velocity", &"home", &"type", &"faction", &"launch_bay", &"launch"]
const LAUNCH_KEYS: Array[StringName] = [&"wing", &"door"]
const STATION_KEYS: Array[StringName] = [&"cargo_ferry", &"reserve_traffic", &"defense_grid"]
const HUD_KEYS: Array[StringName] = [&"capital_markers"]
const MISSION_KEYS: Array[StringName] = [&"title", &"briefing", &"script", &"dialog", &"objectives", &"closing_lines", &"order"]
const RELATION_KEYS: Array[StringName] = [&"a", &"b", &"relation", &"open"]

const FREE_FLIGHT_PATH: String = "res://data/scenarios/free_flight.json"
## A launch bay's name begins so (M7-T08): `cobra_bay_<wing>_<door>`.
const LAUNCH_BAY_PREFIX: String = "cobra_bay_"
## A mission's place in the New game list when its block gives no `order`.
const MISSION_ORDER: int = 100
const SANDBOX_PATH: String = "res://data/scenarios/combat_sandbox.json"
## Where the drawn civilian's name goes in spawn names, objectives, cinematics and dialog lines.
const CIVILIAN_PLACEHOLDER: String = "{civilian}"

## The block readers' constants that code outside the loaders reads by this name.
const RANDOM_CIVILIAN: StringName = ScenarioValues.RANDOM_CIVILIAN
const SPAWN_KEYS: Array[StringName] = ScenarioShips.SPAWN_KEYS
const LOAD_SPAWN_KEYS: Array[StringName] = ScenarioShips.LOAD_SPAWN_KEYS
const MISSION_SPAWN_KEYS: Array[StringName] = ScenarioShips.MISSION_SPAWN_KEYS
const CARRIER_KEYS: Array[StringName] = ScenarioShips.CARRIER_KEYS
const HELM_HOLD: StringName = ScenarioWings.HELM_HOLD
const HELM_FREE: StringName = ScenarioWings.HELM_FREE
const JUMPGATE: StringName = ScenarioPlaces.JUMPGATE


## Reads and validates the scenario at `path` (`res://` or `user://`).
static func load(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("%s: cannot open (%s)" % [path, error_string(FileAccess.get_open_error())])
	return parse(file.get_as_text(), path)


## Validates scenario JSON text; `source` names it in error messages.
static func parse(text: String, source: String = "scenario") -> Dictionary:
	var read: Dictionary = JsonFile.parse(text, source)
	if not read["error"].is_empty():
		return _failure(read["error"])
	return from_data(read["data"], source)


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
	for text_key: String in ["title", "description", "enemy_objective"]:
		if not (root.get(text_key, "") is String):
			return _failure("%s: %s must be a string" % [source, text_key])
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
	if not (player_type is String) or not (ScenarioValues.is_ship_type(StringName(player_type as String)) or ShipCatalog.is_capital(StringName(player_type as String))):
		return _failure("%s: player.type must be a ship type of the catalogue" % source)
	var player_faction: Variant = player_dict.get("faction", String(Factions.EARTH_ALLIANCE))
	if not (player_faction is String) or not Factions.is_known(StringName(player_faction as String)):
		return _failure("%s: player.faction must be a known faction, got %s" % [source, JSON.stringify(player_faction)])
	var launch_bay: Variant = _launch_bay(player_dict, source)
	if launch_bay is Dictionary:
		return launch_bay
	# A start in a launch bay puts the player on the station's rack; its position is only where a respawn without one would go.
	var player_pos: Variant = ScenarioValues.universe_pos(player_dict.get("position", [0.0, 0.0, 0.0] if not (launch_bay as String).is_empty()
			else null), system)
	if player_pos == null:
		return _failure("%s: player.position must be [x, y, z] (numbers)" % source)
	var forward: Variant = ScenarioValues.vector3(player_dict.get("forward", [0.0, 0.0, -1.0]))
	if forward == null or (forward as Vector3).is_zero_approx():
		return _failure("%s: player.forward must be a non-zero [x, y, z]" % source)
	var forward_unit: Vector3 = (forward as Vector3).normalized()
	var start_velocity: Variant = ScenarioValues.vector3(player_dict.get("velocity", [0.0, 0.0, 0.0]))
	if start_velocity == null:
		return _failure("%s: player.velocity must be [x, y, z] (numbers)" % source)

	var names: Dictionary = {}  # every target's lowered name, so none is used twice
	var props: Variant = ScenarioPlaces.props(root.get("props", []), names, system, source)
	if props is String:
		return _failure(props as String)
	var jumpgates: Variant = ScenarioPlaces.jumpgates(root.get("jumpgates", []), names, system, source)
	if jumpgates is String:
		return _failure(jumpgates as String)

	var pools: Variant = ScenarioShips.pools(root.get("pools", {}), source)
	if pools is String:
		return _failure(pools as String)
	var loop: Variant = ScenarioShips.loop(root.get("loop", {}), source)
	if loop is String:
		return _failure(loop as String)
	var routes: Variant = ScenarioPlaces.routes(root.get("routes", []), system, source)
	if routes is String:
		return _failure(routes as String)
	var spawns: Variant = ScenarioShips.load_spawns(root.get("spawns", []), routes as Array[Route], pools as Dictionary, system, source)
	if spawns is String:
		return _failure(spawns as String)
	var wings: Variant = ScenarioWings.wings(root.get("wings", []), spawns as Array[Dictionary], system, source)
	if wings is String:
		return _failure(wings as String)
	var at_load: Dictionary = ScenarioValues.type_counts(spawns as Array[Dictionary])
	for type: StringName in at_load:
		if int(at_load[type]) > int((pools as Dictionary).get(type, 0)):
			return _failure("%s: spawns and wings: %d ships of %s at load but pools.%s holds %d" % [source, at_load[type], type,
					type, int((pools as Dictionary).get(type, 0))])
	var mission: Variant = _mission(root.get("mission", {}), system, source)
	if mission is String:
		return _failure(mission as String)
	if root.get("enemy_objective", "") != "" and not (mission as Dictionary).is_empty():
		return _failure("%s: enemy_objective is for a scenario without a mission (a mission declares its objectives)" % source)
	var cinematics: Variant = root.get("cinematics", {})
	if not (cinematics is Dictionary):
		return _failure("%s: cinematics must be an object (shot id -> shot)" % source)
	for shot_id: Variant in cinematics as Dictionary:
		stray = CinematicShot.key_problem(shot_id, (cinematics as Dictionary)[shot_id])
		if not stray.is_empty():
			return _failure("%s: %s" % [source, stray])
	var waves: Variant = ScenarioShips.waves(root.get("waves", []), pools as Dictionary, system, source, at_load)
	if waves is String:
		return _failure(waves as String)
	var wave_list: Array[Dictionary] = waves
	var unfit: String = ScenarioWings.wing_hulls(wings as Array[Dictionary], spawns as Array[Dictionary], wave_list,
			StringName(player_type as String), source)
	if not unfit.is_empty():
		return _failure(unfit)
	if (loop as Dictionary)["from_wave"] > wave_list.size():
		return _failure("%s: loop.from_wave %d is beyond the %d waves" % [source, (loop as Dictionary)["from_wave"], wave_list.size()])

	var belts: Variant = ScenarioPlaces.belts(root.get("asteroid_belts", []), system, source)
	if belts is String:
		return _failure(belts as String)
	var minefields: Variant = ScenarioPlaces.minefields(root.get("minefields", []), system, source)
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

	var capitals: Variant = ScenarioWings.capitals(root.get("capitals", []), source)
	if capitals is String:
		return _failure(capitals as String)
	var fleets: Variant = ScenarioFleets.read(root.get("fleets", []), system, source)
	if fleets is String:
		return _failure(fleets as String)
	var platforms: Variant = PlatformMesh.read(root.get("platforms", []), system, source)
	if platforms is String:
		return _failure(platforms as String)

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
	result["fleets"] = fleets
	result["platforms"] = platforms
	result["scenario_id"] = StringName(scenario_id as String)
	result["title"] = root.get("title", "")
	result["description"] = root.get("description", "")
	result["system_id"] = system
	result["player"] = {"position": player_pos as UniversePos, "forward": forward_unit,
			"basis": basis_facing(forward_unit), "velocity": start_velocity as Vector3, "launch_bay": launch_bay as String,
			"home": ScenarioValues.home_id(player_dict.get("home", "") as String), "type": StringName(player_type as String),
			"faction": StringName(player_faction as String)}
	result["props"] = props
	result["jumpgates"] = jumpgates
	result["pools"] = pools
	result["waves"] = wave_list
	result["loop"] = loop
	result["routes"] = routes
	result["spawns"] = spawns
	result["wings"] = wings
	result["mission"] = mission
	result["enemy_objective"] = root.get("enemy_objective", "")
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


## `station` (M7-T12): the station's traffic at the start, `{"cargo_ferry": n}` with n from 0 to 12 (the cargo scene's cargo pods)
## and `{"reserve_traffic": true}` (M7-T13: the raids' and wings' ships are built at load),
## and `{"defense_grid": name}`, the layout its defense grid has (`StationGridLayouts`); or an error string.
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
		if key == "defense_grid":
			if not value is String or not StationGridLayouts.has(StringName(value as String)):
				return "%s: station.defense_grid must be one of %s" % [source, ", ".join(StationGridLayouts.names())]
			out[key] = value
			continue
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT or float(value) != floorf(float(value)) or int(value) < 0 \
				or int(value) > CargoPodScene.MAX_PODS:
			return "%s: station.cargo_ferry must be a whole number from 0 to %d" % [source, CargoPodScene.MAX_PODS]
		out["cargo_ferry"] = int(value)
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
	return ScenarioShips.spawn(raw, where, system, ScenarioShips.MISSION_SPAWN_KEYS)


## An orientation whose forward axis (-Z) points along `forward`, up as close to +Y as possible.
static func basis_facing(forward: Vector3) -> Basis:
	var f: Vector3 = forward.normalized()
	var up: Vector3 = Vector3.UP if absf(f.dot(Vector3.UP)) < 0.999 else Vector3.BACK
	return Basis.looking_at(f, up)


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
	return ScenarioValues.is_number(value) and is_equal_approx(float(value), roundf(float(value))) and float(value) >= 1.0 and float(value) <= 6.0


static func _empty() -> Dictionary:
	return {"ok": false, "error": "", "scenario_id": &"", "title": "", "description": "", "system_id": &"local",
			"player": {"position": UniversePos.new(), "forward": Vector3.FORWARD, "basis": Basis.IDENTITY,
					"velocity": Vector3.ZERO, "launch_bay": "", "home": &"", "faction": Factions.EARTH_ALLIANCE},
			"props": [] as Array[Dictionary], "jumpgates": [] as Array[Dictionary], "pools": {}, "waves": [] as Array[Dictionary],
			"loop": {"from_wave": 0, "add_per_loop": 1}, "routes": [] as Array[Route], "spawns": [] as Array[Dictionary],
			"wings": [] as Array[Dictionary], "mission": {}, "cinematics": {}, "belts": [] as Array[Dictionary], "enemy_objective": "",
			"minefields": [] as Array[Dictionary], "civilian_names": {}, "placeholders": {}, "station": {}, "hud": {}, "relations": [] as Array[Dictionary],
			"capitals": [] as Array[Dictionary], "fleets": [] as Array[Dictionary], "platforms": [] as Array[Dictionary], "capital_orders": {}}


static func _failure(message: String) -> Dictionary:
	var result: Dictionary = _empty()
	result["error"] = message
	return result

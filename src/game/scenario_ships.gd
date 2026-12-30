class_name ScenarioShips
extends RefCounted
## Reads a scenario's ships: one spawn by the scenario's rules (also a mission's `m.spawn`), the ships placed at load, the
## pools they come from, the waves and their loop. Pure, static; each reader returns its block or an error string.

const SPAWN_KEYS: Array[StringName] = [&"type", &"name", &"anchor", &"offset", &"velocity", &"at_s", &"behaviour", &"wing",
		&"cargo_pods", &"forward", &"home"]
## What a `spawns[]` entry adds to a wave spawn's keys.
const LOAD_SPAWN_KEYS: Array[StringName] = [&"invulnerable", &"route", &"beacon_m"]
## What a mission script's `m.spawn(entry)` adds to a wave spawn's keys.
const MISSION_SPAWN_KEYS: Array[StringName] = [&"arrival", &"via", &"carrier", &"invulnerable"]
const CARRIER_KEYS: Array[StringName] = [&"class", &"name", &"then"]  # a spawn's `carrier` block, with CarrierTactics.DEFAULTS
const WAVE_KEYS: Array[StringName] = [&"name", &"delay_s", &"spawns", &"skill", &"aggression"]
const LOOP_KEYS: Array[StringName] = [&"from_wave", &"add_per_loop", &"skill_step"]
const ANCHORS: Array[StringName] = [&"player", &"origin"]


## One spawn, or an error string naming `where`; `extra_keys` are the keys its context adds. The behaviour is checked by
## building it once (its own errors are returned with the path).
static func spawn(raw: Variant, where: String, system: StringName, extra_keys: Array[StringName] = []) -> Variant:
	if not (raw is Dictionary):
		return "%s must be an object" % where
	var entry: Dictionary = raw
	var stray: String = KeyCheck.problem(entry, SPAWN_KEYS + extra_keys, where)
	if not stray.is_empty():
		return stray
	var type: Variant = entry.get("type")
	if not (type is String) or not ScenarioValues.is_ship_type(StringName(type as String)):
		return "%s: type must be one of %s or %s, got %s" % [where, ShipCatalog.types(), ScenarioValues.RANDOM_CIVILIAN,
				JSON.stringify(type)]
	var anchor: Variant = entry.get("anchor", "player")
	if not (anchor is String) or not ANCHORS.has(StringName(anchor as String)):
		return "%s: anchor must be one of %s, got %s" % [where, ANCHORS, JSON.stringify(anchor)]
	var offset: Variant = ScenarioValues.vector3(entry.get("offset", [0.0, 0.0, 0.0]))
	if offset == null:
		return "%s: offset must be [x, y, z] (numbers)" % where
	var velocity: Variant = ScenarioValues.vector3(entry.get("velocity", [0.0, 0.0, 0.0]))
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
	var forward: Variant = ScenarioValues.vector3(entry.get("forward", [0.0, 0.0, 0.0]))
	if forward == null:
		return "%s: forward must be [x, y, z] (numbers)" % where
	var home: Variant = entry.get("home", "")
	if not (home is String):
		return "%s: home must be a dock's id (\"babylon5\", a capital ship's name) or \"none\"" % where
	return {"type": StringName(type as String), "name": str(entry.get("name", "")), "anchor": StringName(anchor as String),
			"offset": offset as Vector3, "velocity": velocity as Vector3, "at_s": float(at_s), "behaviour": behaviour,
			"wing": (wing as String).strip_edges(), "cargo_pods": int(pods), "forward": forward as Vector3,
			"home": ScenarioValues.home_id(home as String), "home_set": entry.has("home")}


## `spawns[]`, the ships placed when the scenario loads (a wave spawn's fields, plus `LOAD_SPAWN_KEYS`), or an error string.
## Together they must fit the pools.
static func load_spawns(raw: Variant, routes: Array[Route], pool_sizes: Dictionary, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: spawns must be an array" % source
	var out: Array[Dictionary] = []
	var route_names := PackedStringArray()
	for route: Route in routes:
		route_names.append(route.name)
	for i: int in (raw as Array).size():
		var where: String = "%s: spawns[%d]" % [source, i]
		var made: Variant = spawn((raw as Array)[i], where, system, LOAD_SPAWN_KEYS)
		if made is String:
			return made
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
			if str(((made as Dictionary)["behaviour"] as Dictionary).get("type", "")) != "ai":
				return "%s.route needs an \"ai\" behaviour (an AiPilot leads it)" % where
		var beacon_m: Variant = entry.get("beacon_m", 0.0)
		if typeof(beacon_m) != TYPE_FLOAT and typeof(beacon_m) != TYPE_INT or float(beacon_m) < 0.0:
			return "%s.beacon_m must be a number, 0 or more" % where
		(made as Dictionary)["beacon_m"] = float(beacon_m)
		(made as Dictionary)["invulnerable"] = invulnerable as bool
		(made as Dictionary)["route"] = route as String
		out.append(made as Dictionary)
	var counts: Dictionary = ScenarioValues.type_counts(out)
	for type: StringName in counts:
		if int(counts[type]) > int(pool_sizes.get(type, 0)):
			return "%s: spawns: %d ships of %s but pools.%s holds %d" % [source, counts[type], type, type, int(pool_sizes.get(type, 0))]
	return out


## `pools`: ship type -> count (whole, 0 or more), or an error string. Any `ShipCatalog` type may be named.
static func pools(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: pools must be an object" % source
	var out: Dictionary = {}
	for key: Variant in (raw as Dictionary).keys():
		var where: String = "%s: pools.%s" % [source, str(key)]
		if not ScenarioValues.is_ship_type(StringName(str(key))):
			return "%s: unknown ship type (expected one of %s or %s)" % [where, ShipCatalog.types(), ScenarioValues.RANDOM_CIVILIAN]
		var count: Variant = (raw as Dictionary)[key]
		if typeof(count) != TYPE_FLOAT and typeof(count) != TYPE_INT or float(count) != floorf(float(count)) or int(count) < 0:
			return "%s must be a whole number, 0 or more" % where
		out[StringName(str(key))] = int(count)
	return out


## `loop`: `{"from_wave": 3, "add_per_loop": 1}`, or an error string. Absent = no loop (`from_wave` 0).
static func loop(raw: Variant, source: String) -> Variant:
	if not (raw is Dictionary):
		return "%s: loop must be an object" % source
	var block: Dictionary = raw
	var stray: String = KeyCheck.problem(block, LOOP_KEYS, "%s: loop" % source)
	if not stray.is_empty():
		return stray
	var from_wave: Variant = block.get("from_wave", 0)
	if typeof(from_wave) != TYPE_FLOAT and typeof(from_wave) != TYPE_INT or float(from_wave) != floorf(float(from_wave)) or int(from_wave) < 0:
		return "%s: loop.from_wave must be a whole number, 0 or more (1 = the first wave)" % source
	var add: Variant = block.get("add_per_loop", 1)
	if typeof(add) != TYPE_FLOAT and typeof(add) != TYPE_INT or float(add) != floorf(float(add)) or int(add) < 0:
		return "%s: loop.add_per_loop must be a whole number, 0 or more" % source
	var step: Variant = block.get("skill_step", 0.0)
	if not ScenarioValues.is_number(step) or float(step) < 0.0 or float(step) > 1.0:
		return "%s: loop.skill_step must be a number 0-1" % source
	return {"from_wave": int(from_wave), "add_per_loop": int(add), "skill_step": float(step)}


## `waves[]`, or an error string. `at_load` (type -> count) is what the ships placed at load already hold of each pool.
static func waves(raw: Variant, pool_sizes: Dictionary, system: StringName, source: String, at_load: Dictionary = {}) -> Variant:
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
			var made: Variant = spawn((spawns_raw as Array)[i], "%s.spawns[%d]" % [where, i], system)
			if made is String:
				return made
			spawns.append(made as Dictionary)
		var type_counts: Dictionary = ScenarioValues.type_counts(spawns)
		for type: StringName in type_counts:
			var held: int = int(at_load.get(type, 0))
			if int(type_counts[type]) + held > int(pool_sizes.get(type, 0)):
				var also: String = " and %d ship%s at load" % [held, "" if held == 1 else "s"] if held > 0 else ""
				return "%s: %d spawns of %s%s but pools.%s holds %d" % [where, type_counts[type], type, also, type,
						int(pool_sizes.get(type, 0))]
		var skill: Variant = _temper_range(wave as Dictionary, "skill", where)
		if skill is String:
			return skill
		var aggression: Variant = _temper_range(wave as Dictionary, "aggression", where)
		if aggression is String:
			return aggression
		out.append({"name": wave_name as String, "delay_s": float(delay), "spawns": spawns, "skill": skill as Vector2,
				"aggression": aggression as Vector2})
	return out


# A wave's `skill` or `aggression` range: `[low, high]`, each a rank or level name or a number 0-1, low first; absent:
# Vector2(-1, -1). Returns the range or an error string.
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

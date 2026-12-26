class_name ScenarioPlaces
extends RefCounted
## Reads a scenario's places, things that stand or lie where the scenario puts them: `props`, `jumpgates`, `routes`,
## `asteroid_belts` and `minefields`. Pure, static; each reader returns its block or an error string naming `source`.

const PROP_KEYS: Array[StringName] = [&"type", &"name", &"position", &"velocity", &"forward", &"asset"]
const JUMPGATE_KEYS: Array[StringName] = [&"name", &"position", &"place", &"from", &"station", &"bearing", &"facing"]
const ROUTE_KEYS: Array[StringName] = [&"name", &"cruise_mps", &"pace", &"loop", &"waypoints"]
const WAYPOINT_KEYS: Array[StringName] = [&"position", &"demo", &"hold_s"]
const BELT_KEYS: Array[StringName] = [&"centre", &"size", &"count", &"radius_m", &"min_gap_m", &"seed", &"lane_m"]
## Prop types a scenario may spawn (the caller maps each to a scene). Unknown types are an error, not a silent skip.
const PROP_TYPES: Array[StringName] = [&"nav_buoy", &"display_model"]
## A `jumpgates[]` entry's type: placed from `data/star_systems.json` beside the station's stand-in unless it gives a position.
const JUMPGATE: StringName = &"jumpgate"


## `props[]`, or an error string. `names` (lowered name -> true) collects every target's name, so none is used twice.
static func props(raw: Variant, names: Dictionary, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: props must be an array" % source
	var out: Array[Dictionary] = []
	var index: int = 0
	for item: Variant in raw as Array:
		var where: String = "%s: props[%d]" % [source, index]
		index += 1
		if not (item is Dictionary):
			return "%s must be an object" % where
		var entry: Dictionary = item
		var stray: String = KeyCheck.problem(entry, PROP_KEYS, where)
		if not stray.is_empty():
			return stray
		var prop_type: Variant = entry.get("type")
		if not (prop_type is String) or not PROP_TYPES.has(StringName(prop_type as String)):
			return "%s: type must be one of %s, got %s" % [where, PROP_TYPES, JSON.stringify(prop_type)]
		var prop_name: Variant = entry.get("name")
		if not (prop_name is String) or (prop_name as String).strip_edges().is_empty():
			return "%s: name must be a non-empty string" % where
		var key: String = (prop_name as String).to_lower()
		if names.has(key):
			return "%s: duplicate name '%s' (targets are selected by name)" % [where, prop_name]
		names[key] = true
		var position: Variant = ScenarioValues.universe_pos(entry.get("position"), system)
		if position == null:
			return "%s: position must be [x, y, z] (numbers)" % where
		var velocity: Variant = ScenarioValues.vector3(entry.get("velocity", [0.0, 0.0, 0.0]))
		if velocity == null:
			return "%s: velocity must be [x, y, z] (numbers)" % where
		# Which way it faces: a `goto` puts the player behind it, looking this way.
		var forward: Variant = ScenarioValues.vector3(entry.get("forward", [0.0, 0.0, -1.0]))
		if forward == null or (forward as Vector3).length() < 0.001:
			return "%s: forward must be [x, y, z] (numbers, not all zero)" % where
		var prop: Dictionary = {"type": StringName(prop_type as String), "name": prop_name as String,
				"position": position as UniversePos, "velocity": velocity as Vector3,
				"forward": (forward as Vector3).normalized()}
		if prop["type"] == DisplayModel.TYPE:
			var asset: Variant = entry.get("asset")
			if not (asset is String) or not DisplayModel.ASSETS.has(asset):
				return "%s: asset must be one of %s, got %s" % [where, DisplayModel.ASSETS, JSON.stringify(asset)]
			prop["asset"] = asset as String
		out.append(prop)
	return out


## `jumpgates[]`, or an error string. Their names join `names` (see `props`).
static func jumpgates(raw: Variant, names: Dictionary, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: jumpgates must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: jumpgates[%d]" % [source, i]
		var item: Variant = (raw as Array)[i]
		if not (item is Dictionary):
			return "%s must be an object" % where
		var stray: String = KeyCheck.problem(item as Dictionary, JUMPGATE_KEYS, where)
		if not stray.is_empty():
			return stray
		var gate_name: Variant = (item as Dictionary).get("name")
		if not (gate_name is String) or (gate_name as String).strip_edges().is_empty():
			return "%s: name must be a non-empty string" % where
		if names.has((gate_name as String).to_lower()):
			return "%s: duplicate name '%s' (targets are selected by name)" % [where, gate_name]
		names[(gate_name as String).to_lower()] = true
		var gate: Variant = _jumpgate(item as Dictionary, gate_name as String, system, where)
		if gate is String:
			return gate
		out.append(gate as Dictionary)
	return out


## `routes[]` as `Route`s, or an error string. The spawner sets `pace_id`.
static func routes(raw: Variant, system: StringName, source: String) -> Variant:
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
		if not ScenarioValues.is_number(cruise) or float(cruise) <= 0.0:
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
			var position: Variant = ScenarioValues.universe_pos((point as Dictionary).get("position"), system)
			if position == null:
				return "%s.position must be [x, y, z] (numbers)" % at
			var demo: Variant = (point as Dictionary).get("demo", "")
			if not (demo is String) or (not (demo as String).is_empty() and not Manoeuvres.NAMES.has(StringName(demo as String))):
				return "%s.demo must be one of %s, got %s" % [at, ", ".join(PackedStringArray(Manoeuvres.NAMES)), JSON.stringify(demo)]
			var hold: Variant = (point as Dictionary).get("hold_s", 0.0)
			if not ScenarioValues.is_number(hold) or float(hold) < 0.0:
				return "%s.hold_s must be a number, 0 or more" % at
			route.add(position as UniversePos, StringName(demo as String), float(hold))
		out.append(route)
	return out


## `asteroid_belts[]`: each belt's box, rock count and sizes; or an error string.
static func belts(raw: Variant, system: StringName, source: String) -> Variant:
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
		var centre: Variant = ScenarioValues.universe_pos(belt.get("centre"), system)
		if centre == null:
			return "%s: centre must be [x, y, z] (numbers)" % where
		var size: Variant = ScenarioValues.vector3(belt.get("size"))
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


## `minefields[]`: each field's anchor (`centre`) and its `MineFieldPlan` entry (`faction`, `kind`, `pattern` and the
## pattern's numbers, `seed`, `min_gap_m`); or an error string. The mines lie round the anchor by the entry's own numbers.
static func minefields(raw: Variant, system: StringName, source: String) -> Variant:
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
		var centre: Variant = ScenarioValues.universe_pos(field.get("centre"), system)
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


# A `jumpgates[]` entry: `position` [x, y, z] puts it there; else `Main` puts it on the rail of the star-system place `place`
# (default "jumpgate") from the ephemeris, its front (-Z, the way its arrivals leave) toward the place `from` (default
# "babylon5") unless `facing` is given. Only when the system cannot place it does it stand `bearing` (default [0, 0, -1]) from
# `station` ([0, 0, 0] unless given) at the data's distance between the two. Returns the entry or why it is wrong.
static func _jumpgate(entry: Dictionary, prop_name: String, system: StringName, where: String) -> Variant:
	var position: Variant = null
	if entry.has("position"):
		position = ScenarioValues.universe_pos(entry["position"], system)
		if position == null:
			return "%s: position must be [x, y, z] (numbers)" % where
	var station: Variant = ScenarioValues.universe_pos(entry.get("station", [0.0, 0.0, 0.0]), system)
	if station == null:
		return "%s: station must be [x, y, z] (numbers)" % where
	var bearing: Variant = ScenarioValues.vector3(entry.get("bearing", [0.0, 0.0, -1.0]))
	if bearing == null or (bearing as Vector3).is_zero_approx():
		return "%s: bearing must be a non-zero [x, y, z]" % where
	var facing: Variant = ScenarioValues.vector3(entry["facing"]) if entry.has("facing") else -(bearing as Vector3)
	if facing == null or (facing as Vector3).is_zero_approx():
		return "%s: facing must be a non-zero [x, y, z]" % where
	for key: String in ["place", "from"]:
		if entry.has(key) and (not (entry[key] is String) or (entry[key] as String).strip_edges().is_empty()):
			return "%s: %s must be a star-system place id" % [where, key]
	return {"type": JUMPGATE, "name": prop_name, "position": position, "velocity": Vector3.ZERO,
			"place": StringName(str(entry.get("place", "jumpgate"))), "from": StringName(str(entry.get("from", "babylon5"))),
			"station": station, "bearing": (bearing as Vector3).normalized(), "facing": (facing as Vector3).normalized()}

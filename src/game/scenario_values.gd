class_name ScenarioValues
extends RefCounted
## The value readers every scenario block shares (`ScenarioLoader` and its block readers): positions, vectors, numbers, ship
## types, dock ids. Pure; a reader returns null (or false) when the value is not one, and the block says why.

## A spawn and pool type that stands for one civilian hull drawn from the run's seed (D62).
const RANDOM_CIVILIAN: StringName = &"random_civilian"


## Three finite numbers -> UniversePos in `system`, or null. Validated here so UniversePos.from_array never errors.
static func universe_pos(value: Variant, system: StringName) -> Variant:
	var parts: Variant = _numbers3(value)
	if parts == null:
		return null
	var p: PackedFloat64Array = parts
	return UniversePos.new(p[0], p[1], p[2], system)


## Three finite numbers -> Vector3, or null.
static func vector3(value: Variant) -> Variant:
	var parts: Variant = _numbers3(value)
	if parts == null:
		return null
	var p: PackedFloat64Array = parts
	return Vector3(p[0], p[1], p[2])


static func is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT


## A catalogue ship type, or the drawn civilian.
static func is_ship_type(type: StringName) -> bool:
	return type == RANDOM_CIVILIAN or ShipCatalog.has_type(type)


## A scenario's `home` as a dock's id: lower case, &"" for none (`""` or `"none"`).
static func home_id(raw: String) -> StringName:
	var word: String = raw.strip_edges().to_lower()
	return &"" if word == "none" else StringName(word)


## Ship type -> how many of `spawns` take one.
static func type_counts(spawns: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for spawn: Dictionary in spawns:
		out[spawn["type"]] = int(out.get(spawn["type"], 0)) + 1
	return out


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

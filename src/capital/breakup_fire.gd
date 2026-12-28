class_name BreakupFire
extends RefCounted
## The fire that eats through a hull on its way to coming apart (`breakup.burns` in `capitals.json`, one row a hull): when holes open in
## each section, how far they have grown, when it lets go, and the flames, sprays, and dying lights along the way. For special deaths
## only: a hull with no row has none of this. Pure; its times are the wreck's age, its places the ship's frame, and its draws come from a
## seed of the ship's name.

const DEFAULT_COLOR := Color(1.0, 0.62, 0.22)

## The glowing edges of the holes, and the flames.
var rim: Color = DEFAULT_COLOR
var flame: Color = DEFAULT_COLOR
## What stands over its class's `breakup` numbers.
var numbers: Dictionary = {}

var _sections: Dictionary = {}
var _flames: Array = []
var _next := PackedFloat64Array()  # each flame row's next flame
var _sprays: Array = []
var _sprays_drawn: int = 0
var _lights := Vector2(INF, INF)
var _rng := RandomNumberGenerator.new()


## The fire of `type_id`'s death, drawn from `seed_value`; null for a hull that only comes apart.
static func of(type_id: StringName, seed_value: int) -> BreakupFire:
	var row: Dictionary = (CapitalData.table("breakup").get("burns", {}) as Dictionary).get(String(type_id), {})
	return from_row(row, seed_value) if not row.is_empty() else null


static func from_row(row: Dictionary, seed_value: int) -> BreakupFire:
	var fire := BreakupFire.new()
	fire.rim = _color(row.get("rim"))
	fire.flame = _color(row.get("flame"))
	fire.numbers = row.get("numbers", {})
	fire._sections = row.get("sections", {})
	fire._flames = row.get("flames", [])
	fire._sprays = (row.get("sprays", []) as Array).duplicate()
	fire._sprays.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["at_s"]) < float(b["at_s"]))
	for flames: Dictionary in fire._flames:
		fire._next.append(float(flames["from_s"]))
	if row.has("lights_out_s"):
		fire._lights = Vector2(float(row["lights_out_s"][0]), float(row["lights_out_s"][1]))
	fire._rng.seed = seed_value
	return fire


## When each of the sections `names` lets go, s; empty when the row does not time them all.
func times(names: PackedStringArray) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for section: String in names:
		if not (_sections.get(section, {}) as Dictionary).has("goes_s"):
			return PackedFloat64Array()
		out.append(float(_sections[section]["goes_s"]))
	return out


## How much of section `section` is gone at `age_s`, 0 to 1: nothing until `opens_s`, `held` as it lets go, `most` `loose_s` later.
func eaten(section: String, age_s: float) -> float:
	var row: Dictionary = _sections.get(section, {})
	if row.is_empty():
		return 0.0
	var opens: float = float(row["opens_s"])
	var goes: float = float(row["goes_s"])
	var held: float = float(row["held"])
	if age_s < goes:
		return held * clampf((age_s - opens) / maxf(goes - opens, 0.01), 0.0, 1.0)
	return lerpf(held, float(row["most"]), clampf((age_s - goes) / maxf(float(row["loose_s"]), 0.01), 0.0, 1.0))


## Where section `section`'s fire starts (the ship's frame) and, in w, how far it spreads while it grows, m; 0 for a fire that is everywhere
## at once.
func spreads(section: String) -> Vector4:
	var row: Dictionary = _sections.get(section, {})
	if not row.has("from"):
		return Vector4.ZERO
	var from: Vector3 = JsonFile.vec3(row["from"])
	return Vector4(from.x, from.y, from.z, float(row.get("reach_m", 0.0)))


## How brightly the ship's lights still burn at `age_s`, 0 to 1.
func lights_level(age_s: float) -> float:
	return 1.0 - clampf((age_s - _lights.x) / maxf(_lights.y - _lights.x, 0.01), 0.0, 1.0) if _lights.x < INF else 1.0


## The flames due by `age_s`: `{at, radius_m}` each, at a place drawn in its row's box.
func flames_due(age_s: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i: int in _flames.size():
		var row: Dictionary = _flames[i]
		while _next[i] <= age_s and _next[i] < float(row["to_s"]):
			var low: Vector3 = JsonFile.vec3(row["low"])
			var high: Vector3 = JsonFile.vec3(row["high"])
			out.append({"at": low + (high - low) * Vector3(_rng.randf(), _rng.randf(), _rng.randf()),
					"radius_m": _rng.randf_range(float(row["radius_m"][0]), float(row["radius_m"][1]))})
			_next[i] += float(row["every_s"]) * _rng.randf_range(0.6, 1.4)
	return out


## The sprays of glowing bits due by `age_s`: `{at, way}` each.
func sprays_due(age_s: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	while _sprays_drawn < _sprays.size() and float(_sprays[_sprays_drawn]["at_s"]) <= age_s:
		var row: Dictionary = _sprays[_sprays_drawn]
		out.append({"at": JsonFile.vec3(row["at"]), "way": JsonFile.vec3(row["way"]).normalized()})
		_sprays_drawn += 1
	return out


## Whether every flame and spray has been drawn by `age_s`.
func finished(age_s: float) -> bool:
	if _sprays_drawn < _sprays.size():
		return false
	return _flames.all(func(row: Dictionary) -> bool: return age_s >= float(row["to_s"]))


static func _color(value: Variant) -> Color:
	return Color(float(value[0]), float(value[1]), float(value[2])) if value is Array and (value as Array).size() >= 3 else DEFAULT_COLOR

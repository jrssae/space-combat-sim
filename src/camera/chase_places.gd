class_name ChasePlaces
extends RefCounted
## How far behind each hull its chase camera stands, from `data/camera/chase_places.json`, which `scripts/chase_views.py` works out
## from the drawn hulls so that every ship looks about equally large on screen (docs/architecture/rendering.md, section 8).

const FILE: String = "res://data/camera/chase_places.json"

static var _cache: Dictionary = {}


## Every hull's entry by asset id, read on first use: `distance_m`, `fills`, `held_by` (if any) and `hull_m`.
static func places() -> Dictionary:
	if _cache.is_empty():
		var json := JSON.new()
		var read: bool = json.parse(FileAccess.get_file_as_string(FILE)) == OK and json.data is Dictionary
		var found: Variant = (json.data as Dictionary).get("places") if read else null
		if not found is Dictionary:
			push_error("ChasePlaces: %s has no places" % FILE)
			return {}
		_cache = found
	return _cache


## The camera's distance from the ship's origin at the normal setting, m; 0 for a hull not in the file.
static func distance_m(asset_id: String) -> float:
	var place: Variant = places().get(asset_id)
	return maxf(float((place as Dictionary).get("distance_m", 0.0)), 0.0) if place is Dictionary else 0.0

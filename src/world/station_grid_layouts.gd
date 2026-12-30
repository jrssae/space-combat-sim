class_name StationGridLayouts
extends RefCounted
## The defense grid's layouts by name (`data/station/grid_layouts.json`): each is what it changes of today's mounts
## (`data/station/grid_mounts.json`), so the two never drift apart. A scenario picks one with `station.defense_grid`.

const PATH: String = "res://data/station/grid_layouts.json"
## The layout a station carries unless told otherwise: the mounts' own file as it is.
const DEFAULT: StringName = &"season_2"

static var _layouts: Dictionary = {}


## Every layout's name, in the file's order.
static func names() -> PackedStringArray:
	return PackedStringArray(_read().keys())


static func has(layout: StringName) -> bool:
	return _read().has(String(layout))


## What `layout` changes: `mounts` (each takes the place of the mount it is named after) and `captions` (the tour's, by stop); {}
## for no such layout.
static func changes_of(layout: StringName) -> Dictionary:
	return _read().get(String(layout), {})


static func _read() -> Dictionary:
	if _layouts.is_empty():
		var file: Dictionary = JsonFile.load_checked(PATH)
		if not String(file["error"]).is_empty():
			push_error("StationGridLayouts: %s" % file["error"])
			return {}
		_layouts = (file["data"] as Dictionary).get("layouts", {})
	return _layouts

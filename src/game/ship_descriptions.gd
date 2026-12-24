class_name ShipDescriptions
extends RefCounted
## What the ship list says about each ship, read from `data/ships/descriptions.json`: `about`, what it is, told from inside the
## Babylon 5 universe, and `handling`, how it flies. The texts are reviewed word for word before they go in. Ships that are not
## built yet may have theirs ready. Pure.

const FILE: String = "res://data/ships/descriptions.json"

static var _ships: Dictionary = {}


## What `type` is, "" for a ship with no text.
static func about(type: StringName) -> String:
	return _text(type, "about")


## How `type` flies, "" for a ship with no text.
static func handling(type: StringName) -> String:
	return _text(type, "handling")


## Every ship with a text, in the file's order.
static func types() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: String in _read():
		out.append(StringName(id))
	return out


static func _text(type: StringName, key: String) -> String:
	return String((_read().get(String(type), {}) as Dictionary).get(key, ""))


static func _read() -> Dictionary:
	if _ships.is_empty():
		var root: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE))
		_ships = (root as Dictionary).get("ships", {}) if root is Dictionary else {}
	return _ships

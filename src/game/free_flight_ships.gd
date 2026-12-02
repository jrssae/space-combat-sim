class_name FreeFlightShips
extends RefCounted
## The ships the player may fly in free flight (M10-T98, Q116): the Free flight page's `Ship` row and the pause menu's Change
## ship page step through this list, and the choice is kept in the `free_flight_ship` setting. Adding a ship is one line in
## `SHIPS` (a `ShipCatalog` type and its menu name); `docs/howto-faction-fighter.md` ends with that step. Pure.

const SETTING: StringName = &"free_flight_ship"
## In menu order; the first is the default and the fallback for a saved value that is not (or no longer) in the list.
const SHIPS: Array[Dictionary] = [
	{"type": &"starfury_aurora", "name": "Starfury"},
	{"type": &"ea_shuttle", "name": "EA crew shuttle"},
]


static func types() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in SHIPS:
		out.append(entry["type"])
	return out


static func has(type: StringName) -> bool:
	return _index(type) >= 0


## `value` when it names a choosable ship, else the default (the Starfury).
static func resolve(value: Variant) -> StringName:
	var type := StringName(str(value)) if value is String or value is StringName else &""
	return type if has(type) else SHIPS[0]["type"]


## The ship after `type` in the list, round to the first after the last.
static func next(type: StringName) -> StringName:
	return SHIPS[(maxi(_index(type), 0) + 1) % SHIPS.size()]["type"]


## The menu's name for `type`, or the type itself when it is not in the list.
static func display_name(type: StringName) -> String:
	var i: int = _index(type)
	return String(SHIPS[i]["name"]) if i >= 0 else String(type)


## The ship the setting names now, resolved.
static func chosen() -> StringName:
	return resolve(Settings.get_value(SETTING))


static func _index(type: StringName) -> int:
	for i: int in SHIPS.size():
		if SHIPS[i]["type"] == type:
			return i
	return -1

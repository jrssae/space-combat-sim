class_name FreeFlightShips
extends RefCounted
## The ships the player may fly in free flight (M10-T98, Q116; every fighter and civilian since M10-T100, Q119): the Free
## flight page's `Ship` row and the pause menu's Change ship page step through this list, and the choice is kept in the
## `free_flight_ship` setting. Adding a ship is one line in `SHIPS` (a `ShipCatalog` type and its menu name);
## `docs/howto-faction-fighter.md` ends with that step. Pure.

const SETTING: StringName = &"free_flight_ship"
## In menu order; the first is the default and the fallback for a saved value that is not (or no longer) in the list.
const SHIPS: Array[Dictionary] = [
	{"type": &"starfury_aurora", "name": "Starfury"},
	# The fighters (M10-T100, Q119).
	{"type": &"ea_thunderbolt", "name": "Thunderbolt"},
	{"type": &"raider_fighter", "name": "Delta-V raider"},
	{"type": &"centauri_sentri", "name": "Sentri"},
	{"type": &"minbari_nial", "name": "Nial"},
	{"type": &"narn_frazi", "name": "Frazi"},
	{"type": &"drazi_sky_serpent", "name": "Sky Serpent"},
	# The civilians (M10-T98 the crew shuttle, M10-T100 the rest).
	{"type": &"ea_shuttle", "name": "EA crew shuttle"},
	{"type": &"ea_atmo_shuttle", "name": "EA atmospheric shuttle"},
	{"type": &"ea_panama", "name": "Panama transport"},
	{"type": &"ea_construction_tender", "name": "EA construction tender"},
	{"type": &"saturn_3_freighter", "name": "Saturn 3 freighter"},
	{"type": &"saturn_4_transport", "name": "Saturn 4 transport"},
	{"type": &"saturn_4_tanker", "name": "Saturn 4 tanker"},
	{"type": &"saturn_8_transport", "name": "Saturn 8 transport"},
	{"type": &"saturn_8_tanker", "name": "Saturn 8 tanker"},
	{"type": &"skylark_transport", "name": "Skylark transport"},
	{"type": &"centauri_shuttle", "name": "Centauri shuttle"},
	{"type": &"centauri_brezebel", "name": "Brezebel transport"},
	{"type": &"minbari_flyer", "name": "Minbari Flyer"},
	{"type": &"narn_transport", "name": "Narn transport"},
	{"type": &"brakiri_bokmai", "name": "Bokmai hauler"},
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

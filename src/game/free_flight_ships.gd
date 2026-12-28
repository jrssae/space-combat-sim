class_name FreeFlightShips
extends RefCounted
## The ships the player may fly in free flight: every fighter and civilian (Q119) and every finished capital (Q195). The ship list
## (`ShipListScreen`, Q122) on the Free flight page and the pause menu's Change ship page shows them, and the choice is kept in
## the `free_flight_ship` setting. Adding a ship is one line in `SHIPS` (a `ShipCatalog` type and its menu name);
## `docs/howto-faction-fighter.md` and `docs/howto-capital-ship.md` end with that step. Pure.

const SETTING: StringName = &"free_flight_ship"
## The default, and the fallback for a saved value that is not (or no longer) in the list.
const DEFAULT: StringName = &"starfury_aurora"
## In the list's order (`ShipListModel` groups them by faction, civilians first): the ship line-up's order (M10-T92), a
## faction at a time, alphabetical by faction id.
const SHIPS: Array[Dictionary] = [
	{"type": &"brakiri_bokmai", "name": "Bokmai hauler"},
	{"type": &"brakiri_avioki", "name": "Avioki"},
	{"type": &"brakiri_falkosi", "name": "Falkosi"},
	{"type": &"centauri_brezebel", "name": "Brezebel transport"},
	{"type": &"centauri_shuttle", "name": "Centauri shuttle"},
	{"type": &"centauri_sentri", "name": "Sentri"},
	{"type": &"centauri_vorchan", "name": "Vorchan"},
	{"type": &"centauri_vorchan_ii", "name": "Vorchan II"},
	{"type": &"centauri_primus", "name": "Primus"},
	{"type": &"centauri_primus_driver", "name": "Primus with mass driver"},
	{"type": &"drakh_raider", "name": "Drakh raider"},
	{"type": &"drakh_carrier", "name": "Drakh carrier"},
	{"type": &"drazi_sky_serpent", "name": "Sky Serpent"},
	{"type": &"drazi_sunhawk", "name": "Sunhawk"},
	{"type": &"drazi_stormfalcon", "name": "Stormfalcon"},
	{"type": &"drazi_warbird", "name": "Warbird"},
	{"type": &"saturn_8_transport", "name": "Saturn 8 transport"},
	{"type": &"saturn_8_tanker", "name": "Saturn 8 tanker"},
	{"type": &"saturn_4_transport", "name": "Saturn 4 transport"},
	{"type": &"saturn_4_tanker", "name": "Saturn 4 tanker"},
	{"type": &"saturn_3_freighter", "name": "Saturn 3 freighter"},
	{"type": &"skylark_transport", "name": "Skylark transport"},
	{"type": &"ea_panama", "name": "Panama transport"},
	{"type": &"ea_construction_tender", "name": "EA construction tender"},
	{"type": &"ea_shuttle", "name": "EA crew shuttle"},
	{"type": &"ea_atmo_shuttle", "name": "EA atmospheric shuttle"},
	{"type": &"ea_survey_shuttle", "name": "Survey shuttle"},
	{"type": &"ea_asimov", "name": "Asimov liner"},
	{"type": &"ea_earthforce_one", "name": "Earthforce One"},
	{"type": &"ea_mining_transport", "name": "Mining transport"},
	{"type": &"starfury_aurora", "name": "Starfury"},
	{"type": &"ea_thunderbolt", "name": "Thunderbolt"},
	{"type": &"saturn_4_bait", "name": "EAS Jack-in-the-Box"},
	{"type": &"ea_omega", "name": "Omega"},
	{"type": &"ea_nova", "name": "Nova"},
	{"type": &"ea_hyperion", "name": "Hyperion"},
	{"type": &"ea_warlock", "name": "Warlock"},
	{"type": &"ea_explorer", "name": "Explorer"},
	{"type": &"varn_exile", "name": "Exile warship"},
	{"type": &"isa_whitestar", "name": "White Star"},
	{"type": &"isa_victory", "name": "Victory"},
	{"type": &"minbari_flyer", "name": "Minbari Flyer"},
	{"type": &"minbari_nial", "name": "Nial"},
	{"type": &"minbari_sharlin", "name": "Sharlin"},
	{"type": &"narn_transport", "name": "Narn transport"},
	{"type": &"narn_frazi", "name": "Frazi"},
	{"type": &"narn_gquan", "name": "G'Quan"},
	{"type": &"raider_fighter", "name": "Delta-V raider"},
	{"type": &"raider_strike_carrier", "name": "Strike carrier"},
	{"type": &"shadow_fighter", "name": "Shadow fighter"},
	{"type": &"shadow_scout", "name": "Shadow scout"},
	{"type": &"shadow_battlecrab", "name": "Battlecrab"},
	{"type": &"shadow_battlecrab_1500", "name": "Battlecrab (1 500 m)"},
	{"type": &"shadow_battlecrab_2000", "name": "Battlecrab (2 000 m)"},
	{"type": &"vorlon_fighter", "name": "Vorlon fighter"},
	{"type": &"vorlon_destroyer", "name": "Vorlon transport"},
	{"type": &"vorlon_heavy_cruiser", "name": "Vorlon heavy cruiser"},
	{"type": &"vree_xill", "name": "Xill"},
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
	return type if has(type) else DEFAULT


## The ship after `type` in the list, round to the first after the last; an unknown type steps on from the default.
static func next(type: StringName) -> StringName:
	return SHIPS[(_index(resolve(type)) + 1) % SHIPS.size()]["type"]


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

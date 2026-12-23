class_name ShipListModel
extends RefCounted
## The free-flight ship list's rows and highlight (M10-T98, Q122): every ship in `FreeFlightShips` grouped by faction, the
## factions in the ship line-up's order (alphabetical by id, M10-T92), each faction's civilians before its military, and
## within those `FreeFlightShips.SHIPS`'s order. The highlight is an index into `ships()`; the page and Home/End jumps move it
## and say which row the list must scroll to. Pure: the faction and role of a type and a faction's name are callables.

const HEADER: StringName = &"header"
const SHIP: StringName = &"ship"
## Ships one PageUp or PageDown moves the highlight.
const PAGE: int = 6

## In display order: `{kind: HEADER, faction, text}` or `{kind: SHIP, type, name, faction}`.
var rows: Array[Dictionary] = []
## The highlighted ship, an index into `ships()`.
var highlight: int = 0

var _ships: Array[StringName] = []
var _row_of_ship: Array[int] = []


## `entries` are `FreeFlightShips.SHIPS`-shaped (`type`, `name`); `faction_of` and `role_of` take a type, `faction_name` a
## faction id.
func _init(entries: Array[Dictionary], faction_of: Callable, role_of: Callable, faction_name: Callable) -> void:
	var groups: Dictionary = {}  # faction -> [civilians, military]
	for entry: Dictionary in entries:
		var faction: StringName = StringName(str(faction_of.call(entry["type"])))
		if not groups.has(faction):
			groups[faction] = [[], []]
		var civilian: bool = String(role_of.call(entry["type"])) == "civilian"
		((groups[faction] as Array)[0 if civilian else 1] as Array).append(entry)
	var factions: Array = groups.keys()
	factions.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for faction: StringName in factions:
		rows.append({"kind": HEADER, "faction": faction, "text": String(faction_name.call(faction))})
		for part: Array in groups[faction]:
			for entry: Dictionary in part:
				_row_of_ship.append(rows.size())
				_ships.append(entry["type"])
				rows.append({"kind": SHIP, "type": entry["type"], "name": String(entry["name"]), "faction": faction})


## The list of `FreeFlightShips`, by the catalogue's factions and roles and the faction table's names.
static func from_free_flight() -> ShipListModel:
	var catalogue: ShipCatalogData = ShipCatalog.data()
	return ShipListModel.new(FreeFlightShips.SHIPS, catalogue.faction, func(type: StringName) -> String:
		return "civilian" if catalogue.is_civilian_capital(type) else catalogue.text(type, "role"), Factions.table().display_name)


## The ships in display order.
func ships() -> Array[StringName]:
	return _ships


func highlighted() -> StringName:
	return _ships[highlight] if not _ships.is_empty() else &""


## Puts the highlight on `type`; a type not in the list leaves it on the first ship. Returns the ship index.
func highlight_type(type: StringName) -> int:
	highlight = maxi(_ships.find(type), 0)
	return highlight


## Moves the highlight `step` ships with the shared wrap (`ListWrap.move`, Q177): a page stops at the end first and wraps on the
## next press.
func move(step: int) -> int:
	highlight = maxi(ListWrap.move(highlight, step, _ships.size()), 0)
	return highlight


func page_down() -> int:
	return move(PAGE)


func page_up() -> int:
	return move(-PAGE)


func home() -> int:
	highlight = 0
	return highlight


func end() -> int:
	highlight = maxi(_ships.size() - 1, 0)
	return highlight


## The row of ship `index` in `rows`.
func row_of(index: int) -> int:
	return _row_of_ship[index]


## The row the list scrolls to so ship `index` shows with its faction's name: the header when it is its faction's first ship.
func scroll_row(index: int) -> int:
	var row: int = _row_of_ship[index]
	return row - 1 if row > 0 and rows[row - 1]["kind"] == HEADER else row

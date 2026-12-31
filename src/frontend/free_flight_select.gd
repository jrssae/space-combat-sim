class_name FreeFlightSelect
extends MenuScreen
## The front end's Free flight page (architecture §18, D57): the ship to fly (M10-T98), three switches (civilian traffic,
## allied patrols, enemy encounters), then Start. Each switch starts from its setting (on by default) and keeps the player's
## choice there; any combination works and all off is an empty sky (M8-T28). The right panel shows the chosen ship turning.
## The `Ship` row opens the ship list (`ShipListScreen`, Q122); a ship chosen there is kept in the `free_flight_ship` setting,
## with the livery picked for it (`FreeFlightLivery`).

signal start_requested(encounters: bool)

const SWITCHES: Array[Dictionary] = [
	{"key": &"encounters_civilian", "label": "Civilian traffic"},
	{"key": &"encounters_allied", "label": "Allied patrols"},
	{"key": &"encounters_enemy", "label": "Enemy encounters"},
]
const TEXT: String = "Answer calls for help, call Babylon 5 for fighters and commands, and dock at the station or fly through the jumpgate.\nCivilian traffic: neutral ships, and the station's docking queues and gate runs.\nAllied patrols: Starfuries passing through.\nEnemy encounters: raiders and their carriers.\nAll off is an empty sky."

const LIST_TEXT: String = "The ship to fly in free flight.\nBack keeps the one you had."

## The ship Start flies, kept in the `free_flight_ship` setting.
var ship: StringName = &""
## The right panel's turning wireframe of `ship`.
var view: ShipWireView = null

var _buttons: Dictionary = {}
var _ship_row: Button = null


func setup_free_flight() -> void:
	title = "Free flight"
	compact = true
	wide_right = true
	ship = FreeFlightShips.chosen()
	view = ShipWireView.new()
	view.show_type(ship)
	_ship_row = add_option(_ship_text(), func() -> void: open_ship_list())
	for entry: Dictionary in SWITCHES:
		var key: StringName = entry["key"]
		_buttons[key] = add_option("", func() -> void: _toggle(key))
		_refresh(key)
	add_option("Start", func() -> void: start_requested.emit(any_on()))
	add_back_option()


## Whether any switch is on: the request's `encounters` flag, which tells the scene to start its director.
func any_on() -> bool:
	return any_switch_on()


static func any_switch_on() -> bool:
	return SWITCHES.any(func(entry: Dictionary) -> bool: return bool(Settings.get_value(entry["key"])))


## A switch's row, `on` or not ("Civilian traffic: on"); "" for a setting that is not one of them.
static func switch_text(key: StringName, on: bool = false) -> String:
	for entry: Dictionary in SWITCHES:
		if entry["key"] == key:
			return "%s: %s" % [entry["label"], "on" if on else "off"]
	return ""


## The ship the request carries.
func chosen_ship() -> StringName:
	return ship if not ship.is_empty() else FreeFlightShips.chosen()


## The Ship row's press: the ship list over this page, on the chosen ship. A ship chosen there comes back here.
func open_ship_list() -> ShipListScreen:
	var list := ShipListScreen.new()
	list.setup_ship_list("Ship", chosen_ship(), LIST_TEXT, &"", true)
	list.chosen.connect(func(type: StringName) -> void:
		FreeFlightLivery.store(type, list.picked_livery())
		choose(type)
		list.back_requested.emit())
	push_requested.emit(list)
	return list


## Makes `type` the ship to fly: kept in the setting, shown in the row and the panel.
func choose(type: StringName) -> void:
	ship = FreeFlightShips.resolve(type)
	Settings.change(FreeFlightShips.SETTING, String(ship))
	if _ship_row != null:
		_ship_row.text = _ship_text()
	if view != null:
		view.show_type(ship)
	info_changed.emit()


## The right panel: the chosen ship turning, and what the switches mean.
func info() -> Dictionary:
	return ShipWireView.panel_content(view, chosen_ship(), TEXT) if view != null else ObjectivesModel.briefing("Free flight", TEXT, "SHIP")


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and view != null and is_instance_valid(view):
		ShipWireView.release(view)


func _ship_text() -> String:
	return "Ship: %s" % FreeFlightShips.display_name(chosen_ship())


func _toggle(key: StringName) -> void:
	Settings.change(key, not bool(Settings.get_value(key)))
	_refresh(key)


func _refresh(key: StringName) -> void:
	(_buttons[key] as Button).text = switch_text(key, bool(Settings.get_value(key)))

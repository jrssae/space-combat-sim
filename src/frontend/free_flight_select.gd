class_name FreeFlightSelect
extends MenuScreen
## The front end's Free flight page (architecture §18, D57): the ship to fly (M10-T98), three switches (civilian traffic,
## allied patrols, enemy encounters), then Start. Each switch starts from its setting (on by default) and keeps the player's
## choice there; any combination works and all off is an empty sky (M8-T28). The right panel shows the chosen ship turning.

signal start_requested(encounters: bool)

const SWITCHES: Array[Dictionary] = [
	{"key": &"encounters_civilian", "label": "Civilian traffic"},
	{"key": &"encounters_allied", "label": "Allied patrols"},
	{"key": &"encounters_enemy", "label": "Enemy encounters"},
]
const TEXT: String = "Fly the nav buoys at your own pace.\nCivilian traffic: neutral ships, and the station's docking queues and gate runs.\nAllied patrols: Starfuries passing through.\nEnemy encounters: raiders and their carriers.\nAll off is an empty sky."

## The ship row and its wireframe, kept in the `free_flight_ship` setting on each press.
var picker: ShipPicker = null

var _buttons: Dictionary = {}


func setup_free_flight() -> void:
	title = "Free flight"
	compact = true
	wide_right = true
	picker = ShipPicker.new(FreeFlightShips.chosen(), true)
	picker.add_row(self)
	for entry: Dictionary in SWITCHES:
		var key: StringName = entry["key"]
		_buttons[key] = add_option("", func() -> void: _toggle(key))
		_refresh(key)
	add_option("Start", func() -> void: start_requested.emit(any_on()))
	add_back_option()


## Whether any switch is on: the request's `encounters` flag, which tells the scene to start its director.
func any_on() -> bool:
	for entry: Dictionary in SWITCHES:
		if bool(Settings.get_value(entry["key"])):
			return true
	return false


## The ship the request carries.
func chosen_ship() -> StringName:
	return picker.type if picker != null else FreeFlightShips.chosen()


## The right panel: the chosen ship turning, and what the switches mean.
func info() -> Dictionary:
	return picker.panel(TEXT) if picker != null else ObjectivesModel.briefing("Free flight", TEXT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and picker != null:
		picker.release()


func _toggle(key: StringName) -> void:
	Settings.set_value(key, not bool(Settings.get_value(key)))
	_refresh(key)


func _refresh(key: StringName) -> void:
	for entry: Dictionary in SWITCHES:
		if entry["key"] == key:
			(_buttons[key] as Button).text = "%s: %s" % [entry["label"], "on" if bool(Settings.get_value(key)) else "off"]

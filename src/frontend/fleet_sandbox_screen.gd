class_name FleetSandboxScreen
extends MenuScreen
## The Fleet sandbox page: your fleet, the enemy's, how far apart they start, how they come in, their minefields and the ship you fly, then Start.
## A steps a row to its next choice, left and right step it either way; the Ship row opens the ship list. The right panel
## shows the ship and what is in both fleets. The last choice is kept while the game runs.

signal start_requested(choice: Dictionary)

const ROWS: Dictionary[StringName, String] = {
	&"own": "Your fleet", &"enemy": "Enemy fleet", &"range_m": "Range", &"arrive": "Arrival", &"mines": "Mines",
}
const ARRIVAL_TEXT: Dictionary[StringName, String] = {
	FleetData.PLACED: "in formation", FleetData.JUMP: "by jump point",
}
const LIST_TEXT: String = "The ship to fly beside your fleet.\nBack keeps the one you had."

## The page's choice when it was last up; empty until then.
static var _last: Dictionary = {}
static var _last_ship: StringName = &""

## The fight Start asks for (`FleetSandbox`).
var choice: Dictionary = {}
var ship: StringName = &""
## The right panel's turning wireframe of `ship`.
var view: ShipWireView = null

var _buttons: Dictionary[StringName, Button] = {}
var _ship_row: Button = null


func setup_fleet_sandbox() -> void:
	title = "Fleet sandbox"
	compact = true
	wide_right = true
	show_pad = false
	choice = _last.duplicate() if FleetSandbox.problem(_last).is_empty() else FleetSandbox.defaults()
	ship = FreeFlightShips.resolve(_last_ship) if not _last_ship.is_empty() else FreeFlightShips.chosen()
	view = ShipWireView.new()
	view.show_type(ship)
	for key: StringName in ROWS:
		var button: Button = add_option("", func() -> void: step(key, 1))
		button.gui_input.connect(_on_row_input.bind(key))
		_buttons[key] = button
		_refresh(key)
	_ship_row = add_option(_ship_text(), func() -> void: open_ship_list())
	add_option("Start", func() -> void: start_requested.emit(choice.duplicate()))
	add_back_option()


## The choices of a row, in the order it steps through them.
static func choices(key: StringName) -> Array:
	match key:
		&"range_m":
			return FleetSandbox.RANGES_M
		&"arrive":
			return FleetSandbox.ARRIVALS
		&"mines":
			return [true, false]
	return FleetData.ids()


## Steps row `key` by `by` choices, wrapping at the ends.
func step(key: StringName, by: int) -> void:
	var all: Array = choices(key)
	choose(key, all[posmod(all.find(choice[String(key)]) + by, all.size())])


## Sets row `key` to `value`. "" or why it cannot.
func choose(key: StringName, value: Variant) -> String:
	var wanted: Dictionary = choice.duplicate()
	wanted[String(key)] = value
	var why: String = FleetSandbox.problem(wanted)
	if not why.is_empty():
		return why
	choice = wanted
	_last = choice.duplicate()
	_refresh(key)
	_refresh(&"mines")  # whether there are any hangs on the other rows
	info_changed.emit()
	return ""


## Makes `type` the ship to fly.
func choose_ship(type: StringName) -> void:
	ship = FreeFlightShips.resolve(type)
	_last_ship = ship
	_ship_row.text = _ship_text()
	view.show_type(ship)
	info_changed.emit()


## The Ship row's press: the ship list over this page, on the chosen ship. A ship chosen there comes back here.
func open_ship_list() -> ShipListScreen:
	var list := ShipListScreen.new()
	list.setup_ship_list("Ship", ship, LIST_TEXT)
	list.chosen.connect(func(type: StringName) -> void:
		choose_ship(type)
		list.back_requested.emit())
	push_requested.emit(list)
	return list


## The right panel: the ship turning, then each fleet, what it is and what is in it.
func info() -> Dictionary:
	var lines: PackedStringArray = []
	for key: StringName in [&"own", &"enemy"]:
		var fleet: Dictionary = FleetData.load_fleet(choice[String(key)])
		lines.append("%s: %s" % [ROWS[key], fleet["name"]])
		lines.append(String(fleet["text"]))
		lines.append(FleetData.roster(fleet))
	return ShipWireView.panel_content(view, ship, "\n".join(lines))


## What the page is set to, in one line (the console's answer).
func describe() -> String:
	var parts: PackedStringArray = []
	for key: StringName in ROWS:
		parts.append(_buttons[key].text)
	parts.append(_ship_text())
	return ", ".join(parts)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and view != null and is_instance_valid(view):
		ShipWireView.release(view)


# Left and right step the row, and never move the focus off it.
func _on_row_input(event: InputEvent, key: StringName) -> void:
	var by: int = 0
	if event.is_action_pressed(&"ui_left", true):
		by = -1
	elif event.is_action_pressed(&"ui_right", true):
		by = 1
	if by == 0:
		return
	_buttons[key].accept_event()
	step(key, by)
	sound_requested.emit(SOUND_MOVE)


func _refresh(key: StringName) -> void:
	_buttons[key].text = "%s: %s" % [ROWS[key], _choice_text(key)]
	if key == &"mines":
		_buttons[key].modulate.a = 1.0 if FleetSandbox.has_mines(choice) else MenuRow.DIM


func _choice_text(key: StringName) -> String:
	match key:
		&"range_m":
			return "%d km" % roundi(float(choice["range_m"]) / 1000.0)
		&"arrive":
			return ARRIVAL_TEXT[choice["arrive"]]
		&"mines":
			return ("laid" if choice["mines"] else "none laid") if FleetSandbox.has_mines(choice) else "neither fleet has any"
	return String(FleetData.load_fleet(choice[String(key)])["name"])


func _ship_text() -> String:
	return "Ship: %s" % FreeFlightShips.display_name(ship)

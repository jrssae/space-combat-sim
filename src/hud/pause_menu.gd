class_name PauseMenu
extends CanvasLayer
## The pause menu (architecture §18, D57, Q15): Start (the `pause` action) in flight opens a `MenuFrame` over the game with
## Resume, Restart, Settings (with Controls inside), Quit to menu and Quit to desktop (after a yes/no); in free flight also
## Change ship (M10-T98) and the three encounter switches of the Free flight page: they say whether more encounters come, and
## nothing in play leaves. The world pauses while it is open; the menu itself keeps running.
##
## `Main` hands it the pause action's edge (`on_pause_action`): it opens the menu, goes back one page, or at the root resumes.
## Esc is that same action, so the pages ignore the key themselves and one press never counts twice.

const GameScript := preload("res://src/autoload/game.gd")

signal opened
signal resumed

const ENTRIES: Array[Dictionary] = [
	{"id": &"resume", "text": "Resume"},
	{"id": &"restart", "text": "Restart"},
	{"id": &"settings", "text": "Settings"},
	{"id": &"quit", "text": "Quit to menu"},
	{"id": &"quit_game", "text": "Quit to desktop"},
]
## The Change ship page's text under the highlighted ship.
const SHIP_CHANGE_TEXT: String = "Choosing a ship swaps it in where you fly: same place, heading and speed, full hull.\nTraffic and encounters carry on."

var game: GameScript = null  ## null: /root/Game
## Plays the menu sounds. Set by `Main` to its `AudioDirector`.
var audio: AudioDirector = null
## A Callable returning the running mission's objectives (`ObjectivesModel`); the mission core plugs its book in here.
var objectives_source: Callable = Callable()
## A Callable returning the flight's tally as lines of text, shown under the objectives (free flight). Unset: none.
var tally_source: Callable = Callable()
## A Callable returning the label of the mission's skip ("Skip training") while it is offered, else ""; `skip_taken` takes it
## and returns "" or why not (M8 D79: the tutorial's training block). Unset: no such entry.
var skip_source: Callable = Callable()
var skip_taken: Callable = Callable()
## A Callable returning the running mission's latest checkpoint (`MissionRunner.checkpoint`), {} for none: Restart from it stands
## above Restart. Unset: no such entry.
var checkpoint_source: Callable = Callable()
## A Callable returning the ship the player flies while a change of ship is offered (free flight, M10-T98), else &"";
## `ship_taken` takes the ship chosen on the Change ship page and its livery ("" for none) and returns "" or
## why not. Unset: no such entry.
var ship_source: Callable = Callable()
var ship_taken: Callable = Callable()
## Told when an encounter switch was turned on, in case encounters never ran in this flight. Unset: nothing more happens.
var encounters_wanted: Callable = Callable()
## Called when Quit to desktop is confirmed. Unset: quits the game.
var quit_game: Callable = Callable()

var _open: bool = false

@onready var _frame: MenuFrame = %Frame


func _ready() -> void:
	visible = false
	if game == null:
		game = get_node_or_null(^"/root/Game") as GameScript
	_frame.closed.connect(_on_frame_closed)
	_frame.request_source = func() -> Dictionary: return game.flow.request if game != null else {}
	DebugConsole.registry.register_provider(&"pause_menu", ConsoleVars.new({
		&"open": {"get": func() -> bool: return _open, "doc": "The pause menu is showing"},
		&"page": {"get": func() -> String: return _frame.current_page().title if _open and _frame.current_page() != null else "",
				"doc": "The title of the page on top: PAUSED, Settings, a settings group or Controls"},
		&"depth": {"get": func() -> int: return _frame.depth() if _open else 0, "doc": "Pages open (1 is the pause list)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _open and get_tree() != null:
		get_tree().paused = false


func is_open() -> bool:
	return _open


func frame() -> MenuFrame:
	return _frame


func open() -> void:
	if _open:
		return
	_open = true
	_frame.audio = audio
	_frame.objectives_source = objectives_source
	_frame.tally_source = tally_source
	_frame.set_root(_list_page())
	visible = true
	get_tree().paused = true
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	# Nothing stays focused or focusable behind the game: a pad press in flight must not press a hidden button.
	var holder: Control = get_viewport().gui_get_focus_owner()
	if holder != null and _frame.is_ancestor_of(holder):
		holder.release_focus()
	_frame.clear()
	visible = false
	get_tree().paused = false
	resumed.emit()


## The pause action's edge: open the menu, or step back out of it (a page, then the menu).
func on_pause_action() -> void:
	if _open:
		_frame.go_back()
	else:
		open()


## The list's entries: the fixed ones, with the mission's skip after Resume while it is offered, the restart from its latest
## checkpoint above the whole one, and Change ship after Restart
## and the encounter switches in free flight.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = ENTRIES.duplicate(true)
	var label: String = String(skip_source.call()) if skip_source.is_valid() else ""
	if not label.is_empty():
		out.insert(1, {"id": &"skip", "text": label})
	var saved: Dictionary = _checkpoint()
	if not saved.is_empty():
		var at: int = _index_of(out, &"restart")
		out[at]["text"] = "Restart whole mission"
		out.insert(at, {"id": &"checkpoint", "text": "Restart from %s" % saved["label"]})
	if not _flying().is_empty():
		var at: int = _index_of(out, &"restart") + 1
		out.insert(at, {"id": &"change_ship", "text": "Change ship"})
		for entry: Dictionary in FreeFlightSelect.SWITCHES:
			at += 1
			out.insert(at, {"id": entry["key"], "text": FreeFlightSelect.switch_text(entry["key"])})
	return out


## Opens the Change ship page over the list (the entry, and the console's `changeship open`): the ship list
## (`ShipListScreen`, Q122), on `start` or, when empty, the ship flying. Returns the page, or null when no change is offered.
func open_ship_change(start: StringName = &"") -> ShipListScreen:
	if _flying().is_empty() or not _open:
		return null
	var page := ShipListScreen.new()
	page.setup_ship_list("Change ship", _flying(), SHIP_CHANGE_TEXT, start, true)
	page.chosen.connect(func(type: StringName) -> void: _on_ship_confirmed(type, page.picked_livery()))
	_push(page)
	return page


func _list_page() -> MenuScreen:
	var page := ChoiceListScreen.new()
	page.setup("PAUSED", entries())
	page.cancel_ignores_keys = true
	page.compact = true
	page.chosen.connect(_on_chosen)
	return page


# B (or Start) on the list: leave the menu, with the back sound.
func _on_frame_closed() -> void:
	if audio != null:
		audio.play_ui(MenuFrame.SOUND_BACK)
	close()


func _on_chosen(id: StringName) -> void:
	match id:
		&"resume":
			close()
		&"skip":
			var problem: String = String(skip_taken.call()) if skip_taken.is_valid() else "nothing to skip"
			if problem.is_empty():
				close()
			else:
				_frame.show_message(problem)
		&"restart":
			_ask_game(func() -> String: return game.restart())
		&"checkpoint":
			_ask_game(func() -> String: return game.restart(_checkpoint()))
		&"change_ship":
			open_ship_change()
		&"settings":
			_push(MenuScreens.settings())
		&"quit":
			if game != null:
				game.show_front_end()
		&"quit_game":
			var confirm := ConfirmScreen.new()
			confirm.setup_confirm("Quit to desktop?")
			confirm.confirmed.connect(_quit_to_desktop)
			_push(confirm)
		_:
			if not FreeFlightSelect.switch_text(id).is_empty():
				_flip_encounters(id)


# One of the encounter switches: the setting, its row, and the run's request, which the right panel reads and a restart repeats.
func _flip_encounters(key: StringName) -> void:
	Settings.change(key, not bool(Settings.get_value(key)))
	(_frame.current_page() as ChoiceListScreen).button_of(key).text = FreeFlightSelect.switch_text(key)
	if bool(Settings.get_value(key)) and encounters_wanted.is_valid():
		encounters_wanted.call()
	if game != null and not game.flow.request.is_empty():
		game.flow.request["encounters"] = FreeFlightSelect.any_switch_on()
	_frame.refresh_panel()


# A ship chosen on the Change ship page: the swap happens behind the menu, which closes onto the new ship.
func _on_ship_confirmed(type: StringName, livery: String) -> void:
	var problem: String = String(ship_taken.call(type, livery)) if ship_taken.is_valid() else "ships cannot be changed here"
	if problem.is_empty():
		close()
	else:
		_frame.show_message(problem)


func _checkpoint() -> Dictionary:
	return checkpoint_source.call() if checkpoint_source.is_valid() else {}


func _flying() -> StringName:
	return StringName(ship_source.call()) if ship_source.is_valid() else &""


static func _index_of(list: Array[Dictionary], id: StringName) -> int:
	for i: int in list.size():
		if list[i]["id"] == id:
			return i
	return list.size() - 1


# The yes on the confirm page: leave the game for good.
func _quit_to_desktop() -> void:
	if quit_game.is_valid():
		quit_game.call()
	else:
		AppQuit.request()


func _push(page: MenuScreen) -> void:
	page.cancel_ignores_keys = true
	_frame.push_screen(page)


# Runs a Game call that answers with why it was refused, and shows that.
func _ask_game(ask: Callable) -> void:
	if game == null:
		_frame.show_message("There is no Game to restart with.")
		return
	var problem: String = ask.call()
	if not problem.is_empty():
		_frame.show_message(problem)

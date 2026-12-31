class_name RadialMenuDirector
extends Node
## Runs a radial menu in flight: a thin node around its pure pages and a `RadialMenuView`. Open, it pauses the game and has the pad
## (`InputAdapter.sample_radial`) until a pick, B out of the first ring, or Start, which hands over to the pause menu; the pick is
## carried out once the game runs again. Closed, it does nothing per tick: `step` is only called while it is open. A menu calls
## `_start` in its `_ready`, opens its pages in `open` and then calls `_take_over`, and says in `_carry_out` what a pick does.
##
## Console: `<title without the space> open|pick <entry>|highlight <entry>|back|close`, and a provider.

const ACTIONS: Array[StringName] = [&"open", &"pick", &"highlight", &"back", &"close"]
const HINT_GAP: String = "      "

var services: GameServices = null
var view: RadialMenuView = null
## What the last pick did; "" before the first.
var last_pick: String = ""

var _pages: RadialMenuPages = null
## "comms menu": the node, the console command and the provider are named after it.
var _title: String = ""
## What a ship is needed for ("to give orders from").
var _purpose: String = ""
var _paused_before: bool = false


func _start(title: String, purpose: String, pages: RadialMenuPages) -> void:
	_title = title
	_purpose = purpose
	_pages = pages
	name = title.to_pascal_case()
	process_mode = Node.PROCESS_MODE_ALWAYS
	view = RadialMenuView.new()
	view.name = title.to_pascal_case() + "View"
	view.menu = pages.radial
	add_child(view)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if is_open() and get_tree() != null:
		get_tree().paused = _paused_before


func is_open() -> bool:
	return _pages.is_open()


## Why the menu cannot open now, or "" when it can.
func why_not() -> String:
	if is_open():
		return "the %s is already open" % _title
	if services == null or services.ship == null or not services.player_alive:
		return "there is no ship %s" % _purpose
	if services.pause_menu != null and services.pause_menu.is_open():
		return "the pause menu is open"
	for other: RadialMenuDirector in [services.comms, services.target_menu]:
		if other != null and other != self and other.is_open():
			return "the %s is open" % other._title
	if services.controls_locked() or services.camera_rig.is_playing_shot():
		return "the controls are held (a cinematic or the mission)"
	return ""


## Opens the menu and pauses the game. Returns "" or why it did not open.
func open() -> String:
	return why_not()


# The first page is open: the game pauses behind it and the pad is the menu's.
func _take_over() -> void:
	_paused_before = get_tree().paused
	get_tree().paused = true
	services.adapter.begin_radial(services.input_source)
	view.pointer = Vector2.ZERO
	_show_page()
	view.set_showing(true)


## One tick of the open menu, from `InputAdapter.sample_radial`, `delta` s long.
func step(ui: UiCommand, delta: float = 1.0 / 60.0) -> void:
	if not is_open():
		return
	if ui.pause:
		close(&"pause")
		services.pause_menu.on_pause_action()
		return
	_step_page(ui, delta)


# One tick of the page that shows: a ring's.
func _step_page(ui: UiCommand, _delta: float) -> void:
	if not ui.radial_point.is_zero_approx():
		view.pointer = ui.radial_point
		_pages.radial.point(ui.radial_point)
	if ui.radial_back:
		back()
	elif ui.radial_select:
		select()
	elif _pages.radial.has_entry(ui.radial_entry):
		# The D-pad or a numbered key: that entry, as if pointed at and selected.
		_pages.radial.set_highlight(ui.radial_entry)
		select()
	if is_open():
		_refresh()


## A on the highlighted entry: opens its page, or carries out the pick once the game runs again.
func select() -> void:
	var picked: Dictionary = _pages.select()
	if is_open():
		view.pointer = Vector2.ZERO
		_show_page()
		return
	_resume()
	if not picked.is_empty():
		_carry_out(picked)


## B: back a page, or out of the menu.
func back() -> void:
	if _pages.back():
		_show_page()
	else:
		_resume()


func close(reason: StringName = &"close") -> void:
	if not is_open():
		return
	_pages.close(reason)
	_resume()


# The game resumes as it was, with nothing held over from the menu.
func _resume() -> void:
	view.set_showing(false)
	get_tree().paused = _paused_before
	services.adapter.end_radial(services.input_source)


# Another page shows.
func _show_page() -> void:
	view.hint = _hint()
	view.refresh()


# The same page shows, perhaps with another highlight or on another device.
func _refresh() -> void:
	view.hint = _hint()
	view.refresh()


# The line under the page: what select and back do on it.
func _hint() -> String:
	return ""


# `ENTER / LMB: TARGET      BACKSPACE / RMB: BACK`: the controls as the pilot's own device has them now, and what they do.
func _hint_line(select_does: String, back_does: String, pages: bool = false) -> String:
	var parts := PackedStringArray(["%s: %s" % [services.control_name(InputAdapter.RADIAL_SELECT), select_does], "%s: %s" % [services.control_name(InputAdapter.RADIAL_BACK), back_does]])
	if pages:
		parts.append("%s, %s: PAGE" % [services.control_name(InputAdapter.RADIAL_PAGE_UP), services.control_name(InputAdapter.RADIAL_PAGE_DOWN)])
	return HINT_GAP.join(parts)


# Makes the pick real. The game is running again by now.
func _carry_out(_picked: Dictionary) -> void:
	pass


# --- console -----------------------------------------------------------------------------------------------------


# `vars` are the menu's own beside those of every menu; `help` says which entries it has.
func _register_console(vars: Dictionary, help: String) -> void:
	var shared: Dictionary = {
		&"open": {"get": is_open, "doc": "The %s is showing (the game is paused behind it)" % _title},
		&"entries": {"get": _console_entries, "doc": "The entries showing: a ring's clockwise from the top, a list's in order"},
		&"closed_by": {"get": func() -> String: return String(_pages.radial.closed_by),
				"doc": "Why it last closed: pick, back, pause or close"},
		&"focus": {"get": view.focus_amount, "doc": "The focus pull on the view behind the menu, 0 sharp to 1 full"},
	}
	DebugConsole.registry.register_provider(StringName(_title.to_snake_case()), ConsoleVars.new(shared.merged(vars)), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(StringName(_command()),
			"The %s: open (pauses the game), pick <entry> (its index in page order, 0 at the top and clockwise, or its label: %s), " % [_title, help]
			+ "highlight <entry> (points at it without picking), back, close",
			[ConsoleArg.enum_required(&"action", ACTIONS), ConsoleArg.string_optional(&"entry", "").with_suggestions(_console_entries)]),
			_run_command, self)


func _command() -> String:
	return _title.replace(" ", "")


# The entries of the page that shows.
func _slots() -> Array[Dictionary]:
	return _pages.radial.slots()


func _set_highlight(index: int) -> void:
	_pages.radial.set_highlight(index)


func _console_entries() -> PackedStringArray:
	var out := PackedStringArray()
	for slot: Dictionary in _slots():
		out.append(str(slot.get("label", "-")).to_lower())
	return out


func _run_command(args: Dictionary) -> ConsoleResult:
	var action := StringName(args[&"action"])
	var entry: String = String(args[&"entry"]).strip_edges()
	if not entry.is_empty() and action != &"pick" and action != &"highlight":
		return ConsoleResult.failure("%s %s takes no entry (only %s pick or highlight <entry>)" % [_command(), action, _command()])
	if action == &"open":
		var why: String = open()
		return ConsoleResult.failure(why) if not why.is_empty() else _describe()
	if not is_open():
		return ConsoleResult.failure("the %s is not open (%s open)" % [_title, _command()])
	match action:
		&"pick", &"highlight":
			var index: int = _entry_index(entry)
			if index < 0:
				return ConsoleResult.failure("no entry '%s' on this ring (it has: %s)" % [entry, ", ".join(_console_entries())])
			_set_highlight(index)
			if action == &"pick":
				select()
			else:
				_refresh()
		&"back":
			back()
		&"close":
			close()
	return _describe()


# An entry by its index in page order or its label (the first match, case-insensitive); -1 for none.
func _entry_index(entry: String) -> int:
	var labels: PackedStringArray = _console_entries()
	var index: int = entry.to_int() if entry.is_valid_int() else -1
	if index < 0:
		index = labels.find(entry.to_lower())
	return index if index < labels.size() else -1


# The command's answer: the page that shows, or how the menu closed.
func _describe() -> ConsoleResult:
	return ConsoleResult.line("%s %s" % [_title, "open" if is_open() else "closed"])
